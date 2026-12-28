//
//  JourneyCelebrationSeenTests.swift
//  WahjTests
//
//  The "fire once, remember locally" rule behind Friends' shared-journey completion celebration
//  (Lamis/JourneyCelebrationOverlay.swift, UX audit finding #5, 2026-12-28): a device-local record
//  of which journeys it has already celebrated, independent per journey and never touching any
//  other journey's own flag.
//

import Foundation
import Testing
@testable import Wahj

struct JourneyCelebrationSeenTests {
    private func freshDefaults() -> UserDefaults {
        UserDefaults(suiteName: "wahj.tests.journeycelebration.\(UUID().uuidString)")!
    }

    @Test func aJourneyIsNotCelebratedUntilMarked() {
        let defaults = freshDefaults()
        #expect(!JourneyCelebrationSeen.hasCelebrated("journey-1", defaults: defaults))
    }

    @Test func markingCelebratedSticks() {
        let defaults = freshDefaults()
        JourneyCelebrationSeen.markCelebrated("journey-1", defaults: defaults)
        #expect(JourneyCelebrationSeen.hasCelebrated("journey-1", defaults: defaults))
    }

    @Test func journeysAreTrackedIndependently() {
        let defaults = freshDefaults()
        JourneyCelebrationSeen.markCelebrated("journey-1", defaults: defaults)
        #expect(!JourneyCelebrationSeen.hasCelebrated("journey-2", defaults: defaults))
    }

    @Test func markingTwiceIsHarmless() {
        let defaults = freshDefaults()
        JourneyCelebrationSeen.markCelebrated("journey-1", defaults: defaults)
        JourneyCelebrationSeen.markCelebrated("journey-1", defaults: defaults)
        #expect(JourneyCelebrationSeen.hasCelebrated("journey-1", defaults: defaults))
    }
}
