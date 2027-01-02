//
//  FirebaseIdentityTests.swift
//  WahjTests
//
//  Phase 4 (2026-12-30): `Wahj/GoogleService-Info.plist` now exists (project wahj-a5a66), so
//  Firebase configures itself for real in every test run here — the pure nonce/hash logic Apple's
//  Sign in with Apple + Firebase pairing requires, plus the "not signed in" guard behavior, which
//  no longer needs a live network round-trip to exercise (Auth.auth().currentUser is a local,
//  synchronous read). The live credential exchange itself still needs real Apple/Google tokens
//  from an actual sign-in, so it still isn't covered here — a garbage token would either hang on
//  the network or send a bogus request to the real wahj-a5a66 project, neither of which belongs
//  in a unit test.
//

import Testing
@testable import Wahj

// FirebaseIdentity's static methods inherit the project's default MainActor isolation (no
// explicit annotation of their own); tests that call them need the same isolation, the same
// established pattern already used by HabitCompletionSavingTests/SharedHabitCreationTests etc.
@MainActor
struct FirebaseIdentityTests {
    @Test func nonceHasTheRequestedLength() {
        #expect(AppleNonce.random(length: 32).count == 32)
        #expect(AppleNonce.random(length: 1).count == 1)
        #expect(AppleNonce.random(length: 64).count == 64)
    }

    @Test func nonceOnlyUsesItsOwnCharset() {
        let allowed = Set("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._")
        let nonce = AppleNonce.random(length: 200)
        #expect(nonce.allSatisfy { allowed.contains($0) })
    }

    @Test func nonceIsRandomEachTime() {
        // Not a proof of randomness, just that two draws aren't trivially identical.
        let a = AppleNonce.random()
        let b = AppleNonce.random()
        #expect(a != b)
    }

    @Test func sha256MatchesTheKnownDigestOfAnEmptyString() {
        // A standard, publicly known test vector: SHA256("") is always this exact digest.
        #expect(AppleNonce.sha256("") == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }

    @Test func sha256MatchesTheKnownDigestOfAbc() {
        // Another standard test vector: SHA256("abc").
        #expect(AppleNonce.sha256("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test func sha256IsDeterministic() {
        let nonce = AppleNonce.random()
        #expect(AppleNonce.sha256(nonce) == AppleNonce.sha256(nonce))
    }

    @Test func sha256IsSixtyFourHexCharacters() {
        let digest = AppleNonce.sha256(AppleNonce.random())
        #expect(digest.count == 64)
        #expect(digest.allSatisfy { $0.isHexDigit })
    }

    // The real, current state of this build: `Wahj/GoogleService-Info.plist` is in place for
    // wahj-a5a66, so Firebase configures itself on the first call, same as at launch
    // (WahjApp.init). Nobody has signed in during this test run, so currentUID stays nil and
    // signing out is still a safe no-op.
    @Test func configuredFirebaseProjectStartsSignedOut() {
        FirebaseIdentity.configureIfNeeded()
        #expect(FirebaseIdentity.isConfigured == true)
        #expect(FirebaseIdentity.currentUID == nil)

        // Never throws, even with nobody signed in.
        FirebaseIdentity.signOut()
    }

    // Linking never creates a second signed-in identity by itself. With Firebase configured but
    // nobody signed in (this test run never completed a real Apple/Google sign-in), both link
    // functions fail safely with `.notSignedIn` before attempting any network request — the same
    // guard order as signIn's own `.notConfigured` check, just the next one down.
    @Test func linkingWithoutBeingSignedInFailsSafely() async {
        FirebaseIdentity.configureIfNeeded()
        #expect(FirebaseIdentity.linkedProviderIDs.isEmpty)

        do {
            _ = try await FirebaseIdentity.linkAppleCredential(idToken: "x", rawNonce: "y")
            Issue.record("expected FirebaseIdentity.ExchangeError.notSignedIn")
        } catch FirebaseIdentity.ExchangeError.notSignedIn {
            // expected
        } catch {
            Issue.record("expected .notSignedIn, got \(error)")
        }
        do {
            _ = try await FirebaseIdentity.linkGoogleCredential(idToken: "x", accessToken: "y")
            Issue.record("expected FirebaseIdentity.ExchangeError.notSignedIn")
        } catch FirebaseIdentity.ExchangeError.notSignedIn {
            // expected
        } catch {
            Issue.record("expected .notSignedIn, got \(error)")
        }
    }
}
