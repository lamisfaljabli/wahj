//
//  FirebaseIdentity.swift
//  Wahj
//
//  Phase 1 of the shared-journeys migration (2026-12-27): the Wahj backend identity for
//  Firestore, established by exchanging the SAME native Apple/Google credentials already
//  used for personal data (Lamis/Persistence/AppIdentity.swift) — never a second, separate
//  sign-in screen. This is entirely independent of AppIdentity's "apple-<id>"/"google-<id>"
//  owner strings, which keep driving personal habits exactly as before; nothing here reads
//  or writes that system.
//
//  Firebase Auth verifies the Apple/Google ID token's signature itself (this app never
//  trusts a client-supplied provider ID), and settles on one stable Firebase UID per
//  (provider, subject) pair — Apple and Google are never merged by email, matching
//  AppIdentity's own long-standing rule for personal data.
//

import Foundation
import FirebaseCore
import FirebaseAuth
import CryptoKit

enum FirebaseIdentity {
    // Configures Firebase once, only if a real GoogleService-Info.plist is present for this
    // bundle ID. It isn't yet (see the project's pending Firebase Console step) — calling this
    // without one is a deliberate no-op, never a crash, so the app keeps working exactly as
    // before until that manual setup is done.
    static func configureIfNeeded() {
        guard FirebaseApp.app() == nil else { return }
        guard Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil else { return }
        FirebaseApp.configure()
    }

    static var isConfigured: Bool { FirebaseApp.app() != nil }

    // The signed-in Wahj backend identity for shared journeys, or nil before a credential
    // exchange has run (or without Firebase configured yet).
    static var currentUID: String? { isConfigured ? Auth.auth().currentUser?.uid : nil }

    enum ExchangeError: LocalizedError {
        case notConfigured
        case notSignedIn
        // The other provider's credential already belongs to a different Firebase user. Linking
        // never merges two existing accounts (that would silently combine two people's journeys);
        // it only ever attaches a second provider to the account you're already using.
        case alreadyLinkedToAnotherAccount

        var errorDescription: String? {
            switch self {
            case .notConfigured: return "Firebase isn't set up for this build yet."
            case .notSignedIn: return "No Firebase session to link the other provider to."
            case .alreadyLinkedToAnotherAccount: return "هذا الحساب مرتبط بحساب وهج ثاني."
            }
        }
    }

    // Exchanges a native Sign in with Apple result for a Firebase session. `rawNonce` must be
    // the exact, unhashed value whose SHA256 digest was set on the authorization request
    // (Apple's own requirement: this is what stops a captured Apple token from being replayed
    // in a different sign-in attempt).
    @discardableResult
    static func signIn(appleIDToken: String, rawNonce: String) async throws -> String {
        guard isConfigured else { throw ExchangeError.notConfigured }
        let credential = OAuthProvider.credential(providerID: .apple, idToken: appleIDToken, rawNonce: rawNonce)
        let result = try await Auth.auth().signIn(with: credential)
        return result.user.uid
    }

    // Exchanges a native Sign in with Google result for a Firebase session.
    @discardableResult
    static func signIn(googleIDToken: String, accessToken: String) async throws -> String {
        guard isConfigured else { throw ExchangeError.notConfigured }
        let credential = GoogleAuthProvider.credential(withIDToken: googleIDToken, accessToken: accessToken)
        let result = try await Auth.auth().signIn(with: credential)
        return result.user.uid
    }

    // MARK: - Linking a second provider to the SAME Friends identity (explicit only)
    //
    // Apple and Google stay separate Firebase users by default — exactly like AppIdentity's own
    // personal-data rule above. Nothing here ever merges two existing accounts automatically, and
    // nothing matches people by email: the only way two providers end up on one Friends identity
    // is the person being already signed in with the first provider and explicitly choosing to
    // add the second one. `Auth.auth().currentUser!.link(with:)` attaches the new credential to
    // the CURRENT signed-in user; it never creates a new user or touches any other account.
    //
    // If that credential already belongs to a different Firebase user (they'd signed in with the
    // other provider separately before), Firebase refuses with `.credentialAlreadyInUse` rather
    // than silently combining the two accounts' journeys — surfaced here as
    // `.alreadyLinkedToAnotherAccount` so the caller can tell the person plainly, not merge
    // anything behind their back.

    @discardableResult
    static func linkAppleCredential(idToken: String, rawNonce: String) async throws -> String {
        guard isConfigured else { throw ExchangeError.notConfigured }
        guard let user = Auth.auth().currentUser else { throw ExchangeError.notSignedIn }
        let credential = OAuthProvider.credential(providerID: .apple, idToken: idToken, rawNonce: rawNonce)
        do {
            let result = try await user.link(with: credential)
            return result.user.uid
        } catch let error as NSError where AuthErrorCode(rawValue: error.code) == .credentialAlreadyInUse {
            throw ExchangeError.alreadyLinkedToAnotherAccount
        }
    }

    @discardableResult
    static func linkGoogleCredential(idToken: String, accessToken: String) async throws -> String {
        guard isConfigured else { throw ExchangeError.notConfigured }
        guard let user = Auth.auth().currentUser else { throw ExchangeError.notSignedIn }
        let credential = GoogleAuthProvider.credential(withIDToken: idToken, accessToken: accessToken)
        do {
            let result = try await user.link(with: credential)
            return result.user.uid
        } catch let error as NSError where AuthErrorCode(rawValue: error.code) == .credentialAlreadyInUse {
            throw ExchangeError.alreadyLinkedToAnotherAccount
        }
    }

    // The providers already attached to the current Firebase user (e.g. ["apple.com"], or
    // ["apple.com", "google.com"] once linked) — lets a future Settings screen show "Google is
    // already linked" instead of offering to link it again.
    static var linkedProviderIDs: [String] {
        guard isConfigured else { return [] }
        return Auth.auth().currentUser?.providerData.map(\.providerID) ?? []
    }

    // Ends the Firebase session only — the same scope as AppIdentity.signOut(): the Wahj
    // session ends, the underlying Apple/Google account itself is untouched.
    static func signOut() {
        guard isConfigured else { return }
        try? Auth.auth().signOut()
    }

    // Phase 3 (2026-12-27): what FriendsAccountCheck polls instead of the device's iCloud account
    // (AppIdentity.iCloudAccount) — Friends now needs a Firebase session, not iCloud, for either
    // Apple or Google sign-in. `.none` only when there's definitely no way to get one right now
    // (Firebase isn't configured for this build yet, see configureIfNeeded); `.unknown` while the
    // credential exchange from signInWithApple/signInWithGoogle is still in flight — the same
    // "ask again shortly" state iCloud's accountStatus() used to produce while it was starting up,
    // reusing FriendsAccountCheck's existing retry/backoff for it.
    static func currentAccount() -> AppIdentity.ICloudAccount {
        guard isConfigured else { return .none }
        guard let uid = currentUID else { return .unknown }
        return .signedIn(uid)
    }
}

// MARK: - Apple's nonce requirement

enum AppleNonce {
    // A fresh random value for one Sign in with Apple attempt. Uniform over the charset (no
    // modulo bias): bytes that don't map cleanly onto the charset are discarded and redrawn,
    // the same way Shared/SharedJourneys.swift's InviteCode avoids bias for its own alphabet.
    static func random(length: Int = 32) -> String {
        precondition(length > 0)
        let charset: [Character] = Array(
            "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._"
        )
        var result = ""
        while result.count < length {
            var bytes = [UInt8](repeating: 0, count: 16)
            let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
            precondition(status == errSecSuccess, "No secure random bytes")
            for byte in bytes where result.count < length {
                if byte < charset.count { result.append(charset[Int(byte)]) }
            }
        }
        return result
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
