//
//  GoogleAuthIdentityTests.swift
//  WahjTests
//
//  Apple and Google are separate Wahj identities on purpose (AppIdentity.swift): a Google
//  sign-in never reuses or merges into an Apple-owned account, and vice versa. These tests
//  cover the pure owner-string logic only — not legacyOwner(for:) or signedInOwner(), which
//  need real CloudKit/Apple/Google network round-trips and aren't suited to a fast unit test.
//

import Foundation
import Testing
@testable import Wahj

// B3 (final work order): the console log's own diagnostic trace proved this — the SAME
// computed property (AppIdentity.isSignedInWithApple) came back with two different values
// microseconds apart within one #expect's own sub-expression breakdown, which only happens
// under genuine concurrent mutation of UserDefaults.standard. The hand-rolled
// SharedIdentityDefaultsLock (a plain NSLock each test takes around its own body) does NOT
// stop Swift Testing's own scheduler from running two of this suite's tests concurrently —
// it only stops two LOCK-TAKING bodies from overlapping each other, and apparently even that
// wasn't holding up the way a manual lock should. `.serialized` is Swift Testing's own,
// built-in way to ask its scheduler never to run this suite's tests in parallel at all,
// which is the actual mechanism needed here. The lock itself is left in place (harmless,
// still documents which keys are shared) but is no longer what's doing the real work.
@Suite(.serialized)
@MainActor
struct GoogleAuthIdentityTests {
    // Saves and restores the real UserDefaults.standard keys this suite touches, so running
    // the tests never changes which account is signed in on the machine that runs them.
    private func withRestoredSession(_ body: () -> Void) {
        SharedIdentityDefaultsLock.lock.lock()
        defer { SharedIdentityDefaultsLock.lock.unlock() }
        let defaults = UserDefaults.standard
        let apple = defaults.string(forKey: AppIdentity.appleUserKey)
        let google = defaults.string(forKey: AppIdentity.googleUserKey)
        let withoutAccount = defaults.bool(forKey: AppIdentity.withoutAccountKey)
        defer {
            if let apple { defaults.set(apple, forKey: AppIdentity.appleUserKey) }
            else { defaults.removeObject(forKey: AppIdentity.appleUserKey) }
            if let google { defaults.set(google, forKey: AppIdentity.googleUserKey) }
            else { defaults.removeObject(forKey: AppIdentity.googleUserKey) }
            defaults.set(withoutAccount, forKey: AppIdentity.withoutAccountKey)
        }
        body()
    }

    @Test func googleAndAppleOwnersAreDistinctForTheSameRawID() {
        let id = "abc123"
        #expect(AppIdentity.owner(forGoogleUser: id) == "google-abc123")
        #expect(AppIdentity.owner(forAppleUser: id) != AppIdentity.owner(forGoogleUser: id))
    }

    @Test func isAccountOwnerRecognizesBothProvidersOnly() {
        #expect(AppIdentity.isAccountOwner("apple-xyz"))
        #expect(AppIdentity.isAccountOwner("google-xyz"))
        #expect(!AppIdentity.isAccountOwner(AppIdentity.localOwner))
        #expect(!AppIdentity.isAccountOwner("icloud-xyz"))
        #expect(!AppIdentity.isAccountOwner(""))
    }

    @Test func signingInWithGoogleNeverTouchesTheAppleKey() {
        withRestoredSession {
            UserDefaults.standard.removeObject(forKey: AppIdentity.appleUserKey)
            AppIdentity.signIn(googleUserID: "google-user-1")
            #expect(AppIdentity.isSignedInWithGoogle)
            #expect(!AppIdentity.isSignedInWithApple)
            #expect(UserDefaults.standard.bool(forKey: AppIdentity.withoutAccountKey) == false)
        }
    }

    @Test func signingInWithAppleNeverTouchesTheGoogleKey() {
        withRestoredSession {
            UserDefaults.standard.removeObject(forKey: AppIdentity.googleUserKey)
            AppIdentity.signIn(appleUserID: "apple-user-1")
            #expect(AppIdentity.isSignedInWithApple)
            #expect(!AppIdentity.isSignedInWithGoogle)
        }
    }

    @Test func signOutClearsBothProvidersAndGuestChoice() {
        withRestoredSession {
            AppIdentity.signIn(googleUserID: "google-user-2")
            UserDefaults.standard.set("apple-user-2", forKey: AppIdentity.appleUserKey)
            AppIdentity.signOut()
            #expect(!AppIdentity.isSignedInWithGoogle)
            #expect(!AppIdentity.isSignedInWithApple)
            #expect(UserDefaults.standard.bool(forKey: AppIdentity.withoutAccountKey) == false)
        }
    }
}
