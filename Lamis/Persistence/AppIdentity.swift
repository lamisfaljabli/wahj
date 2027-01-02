//
//  AppIdentity.swift
//  Shared
//
//  Who the app's personal data belongs to.
//
//  The Wahj account is the user's Apple ID (Sign in with Apple) or Google Account (Sign in
//  with Google). Each provider gives a stable, opaque user identifier (the same on all of the
//  user's devices for that provider), and the data is kept under "apple-<identifier>" or
//  "google-<identifier>". Signing out of Wahj only ends the Wahj session: the data stays on
//  the device and in the user's iCloud under that identifier, and comes back when the same
//  account signs in again. Apple and Google are separate identities on purpose, even for the
//  same person — never matched or merged by email — so signing in with the other provider
//  opens a different, separate Wahj account. Signing out of Wahj never signs the user out of
//  iCloud or Google.
//
//  Without signing in, Wahj can be used on the device only ("local").
//
//  Data stored on the device before Sign in with Apple (the iCloud-based identity
//  "icloud-<recordName>", "local", or an old Firebase account) is adopted once, by the
//  first Apple ID that signs in on this device. Backups are written first; the old data
//  is kept.
//
//  Personal data syncs through the iPhone's iCloud account (private CloudKit database),
//  and Friends use the iCloud identity (CloudKit sharing needs it), see iCloudRecordName().
//

import Foundation
import CloudKit
import AuthenticationServices
import GoogleSignIn

@MainActor
enum AppIdentity {
    static let localOwner = "local"
    // Apple's own documented way to detect a process launched as a test host (set by Xcode on
    // the test runner's environment, never on a real launch from the Home Screen or TestFlight).
    static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    // Device-level session, read by ContentView with @AppStorage.
    static let appleUserKey = "signedInAppleUserID"
    static let googleUserKey = "signedInGoogleUserID"
    static let withoutAccountKey = "usesWahjWithoutAccount"
    private static let adoptedKey = "legacyDataAdopted"

    static func owner(forAppleUser id: String) -> String { "apple-" + id }

    // Google's own stable, opaque user ID — never the email address. Apple and Google are
    // deliberately separate identities, even for the same person: nothing here ever matches
    // or merges accounts by email, and a Google sign-in never adopts an Apple account's data.
    static func owner(forGoogleUser id: String) -> String { "google-" + id }

    // Whether an owner string is a real account (Apple or Google), as opposed to the guest
    // owner ("local") or a legacy pre-Sign-in-with-Apple identity ("icloud-…").
    static func isAccountOwner(_ owner: String) -> Bool {
        owner.hasPrefix("apple-") || owner.hasPrefix("google-")
    }

    // The owner whose data to open now, or nil when signed out (welcome screen).
    // A saved Apple sign-in is checked with Apple: revoked (the user stopped using
    // Sign in with Apple for Wahj in Settings) or not found ends the session. When
    // Apple can't answer (offline) the session stays. A saved Google sign-in is checked the
    // same way with Google (restorePreviousSignIn); only a definite "no saved grant" (signed
    // out or revoked from the Google account itself) ends the session.
    // B3 (final work order): WahjTests is a hosted test bundle (TEST_HOST = Wahj.app), so the
    // real app's own `@main` entry point actually runs live in the same process as the test
    // run. Without this guard, ContentView's own `.task { await openIdentity() }` genuinely
    // raced against WahjTests/GoogleAuthIdentityTests.swift and WahjTests/LaunchIntroTests.swift
    // — both touch the exact same real UserDefaults.standard keys this function reads/writes,
    // and this function's own real Apple/Google network round-trips (await points) gave the
    // live app's identity check real windows to interleave mid-test. Confirmed the actual cause
    // (not the suspected cross-suite scheduling race from the previous round): the console log's
    // own `#expect` diagnostic showed the same property read two different values microseconds
    // apart, and the failures persisted even with each suite's tests fully serialized
    // (@Suite(.serialized)), which would have fixed a scheduling race but did not — the only
    // other live code touching these keys is this function, running for real because of how the
    // test target is hosted.
    static func signedInOwner() async -> String? {
        guard !isRunningTests else { return nil }
        if let id = UserDefaults.standard.string(forKey: appleUserKey) {
            let state = try? await ASAuthorizationAppleIDProvider().credentialState(forUserID: id)
            if state == .revoked || state == .notFound {
                signOut()
                return nil
            }
            return owner(forAppleUser: id)
        }
        if let id = UserDefaults.standard.string(forKey: googleUserKey) {
            let (user, error): (GIDGoogleUser?, Error?) = await withCheckedContinuation { continuation in
                GIDSignIn.sharedInstance.restorePreviousSignIn { user, error in
                    continuation.resume(returning: (user, error))
                }
            }
            if user != nil { return owner(forGoogleUser: id) }
            if let gidError = error as? GIDSignInError, gidError.code == .hasNoAuthInKeychain {
                signOut()
                return nil
            }
            // Offline or another transient failure: keep the session, like Apple above.
            return owner(forGoogleUser: id)
        }
        return UserDefaults.standard.bool(forKey: withoutAccountKey) ? localOwner : nil
    }

    static func signIn(appleUserID id: String) {
        UserDefaults.standard.set(false, forKey: withoutAccountKey)
        UserDefaults.standard.set(id, forKey: appleUserKey)
    }

    static func signIn(googleUserID id: String) {
        UserDefaults.standard.set(false, forKey: withoutAccountKey)
        UserDefaults.standard.set(id, forKey: googleUserKey)
    }

    static func continueWithoutAccount() {
        UserDefaults.standard.set(true, forKey: withoutAccountKey)
    }

    // Ends the Wahj session only. Nothing is deleted; iCloud (and the Google account, if any)
    // stays signed in. Google's own local session is forgotten too (GIDSignIn.signOut()):
    // like Apple, this never revokes the account's grant, it only clears what's saved here.
    static func signOut() {
        if UserDefaults.standard.string(forKey: googleUserKey) != nil {
            GIDSignIn.sharedInstance.signOut()
        }
        UserDefaults.standard.removeObject(forKey: appleUserKey)
        UserDefaults.standard.removeObject(forKey: googleUserKey)
        UserDefaults.standard.set(false, forKey: withoutAccountKey)
        // Phase 1 (2026-12-27): ends the Firebase session (shared journeys) in step with the
        // Wahj session above — same scope, same "this session only, the account itself stays
        // signed in" rule. A safe no-op when Firebase isn't configured or nobody's signed in.
        FirebaseIdentity.signOut()
    }

    static var isSignedInWithApple: Bool {
        UserDefaults.standard.string(forKey: appleUserKey) != nil
    }

    static var isSignedInWithGoogle: Bool {
        UserDefaults.standard.string(forKey: googleUserKey) != nil
    }

    // The iCloud account on the device, for CloudKit (Friends). Right after the device
    // starts, iCloud can answer "not determined yet"; that's retried for a few seconds
    // instead of being treated as "no iCloud".
    // The device's iCloud account for Friends, telling "no account" apart from "couldn't tell
    // right now" (offline, iCloud busy / HTTP 429, account still loading). Only "none" should
    // turn Friends off; a temporary failure must keep the journeys on screen.
    enum ICloudAccount: Equatable { case signedIn(String), none, unknown }

    static func iCloudAccount() async -> ICloudAccount {
        let container = CKContainer(identifier: PersonalStore.cloudContainerID)
        for attempt in 0..<5 {
            switch try? await container.accountStatus() {
            case .available?:
                if let name = try? await container.userRecordID().recordName { return .signedIn(name) }
                return .unknown
            case .noAccount?, .restricted?:
                return .none
            default:
                if attempt < 4 { try? await Task.sleep(for: .seconds(1)) }
            }
        }
        return .unknown
    }

    static func iCloudRecordName() async -> String? {
        let container = CKContainer(identifier: PersonalStore.cloudContainerID)
        for attempt in 0..<5 {
            switch try? await container.accountStatus() {
            case .available?:
                return try? await container.userRecordID().recordName
            case .couldNotDetermine?, .temporarilyUnavailable?, nil:
                if attempt < 4 { try? await Task.sleep(for: .seconds(1)) }
            default:
                return nil
            }
        }
        return nil
    }

    // The data on this device from before this account existed (guest data, or a legacy iCloud
    // identity), if this is the first real account signing in here — Apple or Google. Later
    // accounts never adopt it (it isn't theirs), and this never crosses between an Apple
    // owner and a Google owner: each provider only adopts guest/legacy data, never the other
    // provider's account.
    static func legacyOwner(for owner: String) async -> String? {
        guard isAccountOwner(owner), !UserDefaults.standard.bool(forKey: adoptedKey) else { return nil }
        let stored = storedAccountIDs().filter { !isAccountOwner($0) }
        if let name = await iCloudRecordName() {
            let icloudOwner = "icloud-" + name
            // On this device, or synced from the user's other devices before Sign in with Apple.
            if stored.contains(icloudOwner) || PersonalStore(owner: icloudOwner)?.isMigrated == true {
                return icloudOwner
            }
        }
        if stored.count == 1 { return stored[0] }
        if stored.contains(localOwner) { return localOwner }
        return nil
    }

    static func markLegacyAdopted() {
        UserDefaults.standard.set(true, forKey: adoptedKey)
    }

    // Accounts that have data on this device (UserDefaults suites "wahj.account.<id>").
    static func storedAccountIDs() -> [String] {
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let preferences = library.appendingPathComponent("Preferences")
        let files = (try? FileManager.default.contentsOfDirectory(atPath: preferences.path)) ?? []
        return files.compactMap { name in
            guard name.hasPrefix("wahj.account."), name.hasSuffix(".plist") else { return nil }
            let id = String(name.dropFirst("wahj.account.".count).dropLast(".plist".count))
            let defaults = UserDefaults(suiteName: "wahj.account.\(id)")
            return defaults?.data(forKey: "savedHabits.v2") != nil ? id : nil
        }
    }
}
