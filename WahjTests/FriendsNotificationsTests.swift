//
//  FriendsNotificationsTests.swift
//  WahjTests
//
//  A journey that ends tells the person why, and the Friends page keeps an ended journey on
//  screen instead of switching to another one.
//
//  Phase 2 (2026-12-27): encouragement's CKSubscription-based visible push (shown by iOS even
//  when Wahj was closed) and the iCloud silent push that woke Wahj for friends' changes are both
//  gone now that Friends runs on Firestore (Spark/free plan has no server trigger for either
//  without Cloud Functions/Blaze — see Shared/SharedJourneys.swift's header note). The tests for
//  that machinery (JourneyService.cheersSubscription/friendsSubscription, FriendsSubscriptionSaves,
//  CloudThrottle.isFriendsPush) are removed along with the code, not left testing something that
//  no longer runs. What's still real — the one-banner-one-sound rule (CheerAlert) and the
//  journey-ending wording — stays covered below.
//

import Foundation
import Testing
@testable import Wahj

@MainActor
struct FriendsNotificationsTests {
    @Test func pushTextKeysAreTheCatalogStrings() {
        // The local notification's text comes from these catalog strings, in Wahj's language.
        // In Arabic (the source language) the text is the key; the catalog has the English.
        #expect(JourneyService.cheerPushTitleKey == "وصلك تشجيع")
        #expect(!JourneyService.cheerPushText.title.isEmpty)
        #expect(!JourneyService.cheerPushText.body.isEmpty)
    }

    // MARK: One encouragement, one banner (Lamis/CheerAlert.swift)

    @Test func theDetailedOneIsQuietWhenTheGeneralOneWasSeen() {
        let now = Date()
        // Woken in the background: iOS already showed the general push.
        #expect(CheerAlert.isQuiet(appActive: false, generalShown: false, openedFromPushAt: nil, sentAt: now, now: now))
        // The general push is still in Notification Center.
        #expect(CheerAlert.isQuiet(appActive: true, generalShown: true, openedFromPushAt: nil, sentAt: now, now: now))
        // Wahj was just opened by tapping the general push.
        #expect(CheerAlert.isQuiet(appActive: true, generalShown: false,
                                   openedFromPushAt: now.addingTimeInterval(-30), sentAt: now, now: now))
        // Sent hours ago: its general push came then.
        #expect(CheerAlert.isQuiet(appActive: true, generalShown: false, openedFromPushAt: nil,
                                   sentAt: now.addingTimeInterval(-3 * 3600), now: now))
    }

    @Test func theDetailedOneAlertsWhenNothingWasShown() {
        let now = Date()
        // Wahj open (the general push was hidden in front) and just sent: one banner and sound.
        #expect(!CheerAlert.isQuiet(appActive: true, generalShown: false, openedFromPushAt: nil,
                                    sentAt: now.addingTimeInterval(-10), now: now))
        // An old tap on a general push doesn't silence a new encouragement.
        #expect(!CheerAlert.isQuiet(appActive: true, generalShown: false,
                                    openedFromPushAt: now.addingTimeInterval(-3600), sentAt: now, now: now))
    }

    @Test func onlyTheEncouragementPushIsRecognisedAsOne() {
        // Always false now: there is no remote encouragement push any more to recognise.
        #expect(!JourneyService.isCheersPush([:]))
        #expect(!JourneyService.isCheersPush(["aps": ["alert": "Reminder"]]))
    }

    @Test func journeyEndedTextNamesTheFriendAndHabit() {
        let text = JourneyService.journeyEndedText(habit: "Gym", friends: ["Lolo"])
        #expect(text.contains("Lolo"))
        #expect(text.contains("Gym"))
        let two = JourneyService.journeyEndedText(habit: "Gym", friends: ["Lolo", "Ghaida"])
        #expect(two.contains("Lolo") && two.contains("Ghaida"))
        #expect(!two.contains(" وGhaida"))                                  // no «و» glued to a name
        #expect(!JourneyService.journeyEndedText(habit: "", friends: []).isEmpty)
    }

    // MARK: Journey-ending notification wording

    private func endedJourney(_ id: String, habit: String, friends: [String]) -> JourneyState {
        JourneyState(
            journey: SharedJourney(id: id, habitTitle: habit, habitIcon: "drop", habitDays: Array(0...6),
                                   constellationIndex: 0, createdBy: "me", createdAt: nil),
            members: [JourneyMember(id: "me", displayName: "Lamis", role: "owner", streak: 0, active: false, joinedAt: nil)]
                + friends.map { JourneyMember(id: $0, displayName: $0, role: "member", streak: 0, active: false, joinedAt: nil) },
            completions: [])
    }

    @Test func endingDetailsComeFromThePastJourney() {
        // When the notification is written, the journey is already among the past ones.
        let past = endedJourney("J1", habit: "Gym", friends: ["Lolo"])
        let details = JourneyService.endingDetails(of: "J1", active: [], past: [past], me: "me")
        #expect(details.habit == "Gym")
        #expect(details.friends == ["Lolo"])                                    // not the person themself
        let text = JourneyService.journeyEndedText(habit: details.habit, friends: details.friends)
        #expect(text.contains("Gym") && text.contains("Lolo"))
    }

    @Test func endingDetailsAlsoFoundWhileStillActive() {
        let active = endedJourney("J1", habit: "Read", friends: ["Ghaida"])
        #expect(JourneyService.endingDetails(of: "J1", active: [active], past: [], me: "me").habit == "Read")
    }

    @Test func unknownJourneyFallsBackToTheGeneralWording() {
        let details = JourneyService.endingDetails(of: "Gone", active: [], past: [], me: "me")
        #expect(details.habit.isEmpty && details.friends.isEmpty)
        let general = JourneyService.journeyEndedText(habit: details.habit, friends: details.friends)
        #expect(general == JourneyService.journeyEndedText(habit: "", friends: []))
        #expect(!general.isEmpty)
    }

    // MARK: Friends page

    private func journey(_ id: String) -> JourneyState {
        JourneyState(
            journey: SharedJourney(id: id, habitTitle: id, habitIcon: "drop", habitDays: Array(0...6),
                                   constellationIndex: 0, createdBy: "me", createdAt: nil),
            members: [JourneyMember(id: "me", displayName: "me", role: "owner", streak: 0, active: true, joinedAt: nil)],
            completions: [])
    }

    @Test func anEndedJourneyStaysOnScreen() {
        let gym = journey("Gym"), read = journey("Read")
        // Gym was open and has just ended: it's shown (read-only), not "Read".
        #expect(JourneyMenu.endedWhileOpen(shown: "Gym", active: [read], past: [gym])?.id == "Gym")
    }

    @Test func aJourneyStillActiveIsShownNormally() {
        let gym = journey("Gym")
        #expect(JourneyMenu.endedWhileOpen(shown: "Gym", active: [gym], past: []) == nil)
        #expect(JourneyMenu.endedWhileOpen(shown: nil, active: [gym], past: [gym]) == nil)
        #expect(JourneyMenu.endedWhileOpen(shown: "Gone", active: [], past: []) == nil)
    }
}
