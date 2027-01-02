//
//  EncourageDeduplicationTests.swift
//  WahjTests
//
//  Encouragement ("Encourage") must never reach a friend twice for the same day: not from two
//  quick taps on this device, and not from a retry or a second device that doesn't know the other
//  tried. JourneyService.cheer(_:in:) (Shared/SharedJourneys.swift) can't be called directly here:
//  it needs a signed-in Firebase account and a live Firestore connection, neither of which exists
//  in a test. The project has no Firestore mock; the closest existing coverage,
//  JourneySyncReliabilityTests, takes the same two-part approach used below for exactly this
//  reason: a source check for the Firestore-facing half, plus a fake that mirrors the real
//  in-memory guard for the concurrency half.
//
//  Phase 2 (2026-12-27): rewritten for the Firestore cheer document (journeys/{id}/cheers/{id}),
//  replacing the CloudKit CKRecord version. The dedup id is now FirestorePaths.cheerID(day:from:to:),
//  and the "never overwrite an existing day" guarantee is a Firestore transaction (read, then only
//  write if nothing is there yet) instead of CloudKit's .ifServerRecordUnchanged save policy.
//

import Foundation
import Testing
@testable import Wahj

@MainActor
struct EncourageDeduplicationTests {
    // MARK: Same Firestore document, however the duplicate is attempted (two near-simultaneous
    // taps, a retry, or a second device). FirestorePaths.cheerID(day:from:to:) is real production
    // code, not a copy, and is what cheer(_:in:) names its document with (confirmed below).

    @Test func twoAttemptsForTheSameFriendAndDayNameTheIdenticalDocument() {
        let first = FirestorePaths.cheerID(day: "2026-12-19", from: "me", to: "friend-1")
        let second = FirestorePaths.cheerID(day: "2026-12-19", from: "me", to: "friend-1")
        #expect(first == second)
    }

    @Test func aDifferentDayFriendOrSenderNamesADifferentDocument() {
        let base = FirestorePaths.cheerID(day: "2026-12-19", from: "me", to: "friend-1")
        #expect(FirestorePaths.cheerID(day: "2026-12-20", from: "me", to: "friend-1") != base)     // tomorrow: allowed again
        #expect(FirestorePaths.cheerID(day: "2026-12-19", from: "me", to: "friend-2") != base)     // a different friend
        #expect(FirestorePaths.cheerID(day: "2026-12-19", from: "someone-else", to: "friend-1") != base)
    }

    // MARK: Source check: cheer(_:in:) actually uses that identical id, inside a transaction that
    // reads first and only writes if nothing is there yet — so a second writer (a retry, or
    // another device) can never overwrite today's document — and the in-memory guard for two
    // quick taps on this device, checked before any network call.

    @Test func cheerNeverOverwritesAnExistingDayAndChecksInsideATransaction() throws {
        let source = try String(contentsOfFile: #filePath.replacingOccurrences(
            of: "WahjTests/EncourageDeduplicationTests.swift", with: "Shared/SharedJourneys.swift"), encoding: .utf8)
        // Named with the same deterministic scheme checked above, not a fresh id per attempt.
        #expect(source.contains("FirestorePaths.cheerID(day: day, from: me, to: memberID)"))
        // A single atomic round-trip: read, then only write if it doesn't already exist.
        #expect(source.contains("db.runTransaction"))
        #expect(source.contains("if try transaction.getDocument(ref).exists { return nil }"))
        // The in-memory guard for two quick taps on this device, checked before any network call.
        #expect(source.contains("sendingCheers.insert(key).inserted"))
        #expect(source.contains("!hasCheered(memberID, in: journeyId)"))
    }

    @Test func theResultingNotificationIsAlsoDedupedPerDayAndPersistsAcrossRelaunches() throws {
        let source = try String(contentsOfFile: #filePath.replacingOccurrences(
            of: "WahjTests/EncourageDeduplicationTests.swift", with: "Shared/SharedJourneys.swift"), encoding: .utf8)
        // Keyed the same way (journey|friend|day) and persisted (UserDefaults, not in-memory), so
        // the one document above can never turn into two notifications, even across app relaunches
        // (a true "second device" case has its own, separate seen-set: it can only ever see the
        // one document Firestore itself kept, per the checks above).
        #expect(source.contains("\"journeys.cheersSeen.\\(me)\""))
        #expect(source.contains("seen.insert(id).inserted"))
    }

    // MARK: The in-memory guard for two near-simultaneous taps, exercised concurrently.
    //
    // cheer(_:in:) itself can't run here, so this fake reproduces its exact guard shape: an
    // in-flight send blocks a second one for the same key, checked synchronously before anything
    // resembling the network call, then driven with two genuinely concurrent Tasks — the same
    // race two quick taps on "Encourage" would create. The actor gives Swift's own concurrency
    // checker a real interleaving point (the simulated network delay) without a data race.
    private actor FakeCheerGate {
        private var sendingCheers: Set<String> = []
        private(set) var sentCount: [String: Int] = [:]

        func attempt(_ key: String) async -> Bool {
            guard sendingCheers.insert(key).inserted else { return false }
            defer { sendingCheers.remove(key) }
            try? await Task.sleep(for: .milliseconds(20))   // stands in for the Firestore round-trip
            sentCount[key, default: 0] += 1
            return true
        }
    }

    @Test func nearSimultaneousTapsSendExactlyOnce() async {
        let gate = FakeCheerGate()
        async let first = gate.attempt("J1|friend-1")
        async let second = gate.attempt("J1|friend-1")
        let results = await [first, second]
        #expect(results.filter { $0 }.count == 1)             // only one of the two proceeded
        #expect(await gate.sentCount["J1|friend-1"] == 1)      // and only one send happened
    }

    @Test func differentFriendsAreNotBlockedByEachOther() async {
        let gate = FakeCheerGate()
        async let a = gate.attempt("J1|friend-1")
        async let b = gate.attempt("J1|friend-2")
        let results = await [a, b]
        #expect(results == [true, true])
        #expect(await gate.sentCount["J1|friend-1"] == 1)
        #expect(await gate.sentCount["J1|friend-2"] == 1)
    }
}
