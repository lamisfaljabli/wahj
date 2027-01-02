//
//  JourneyCapacity.swift
//  Wahj
//
//  A Friends journey holds at most three people, its owner included (Lamis, 2026-12-17).
//  Enforced where people join (Shared/SharedJourneys.swift), not only by hiding the invite line:
//  - opening an invite, an existing link included, shows that the journey has no room;
//  - joining checks again, then once more right after taking a place, since two people may join
//    at the same moment. Whoever joined later always sees the earlier one and steps back, so
//    four can never all stay (at worst both step back and can try again);
//  - a full journey can't create invites.
//  Journeys that already had more people before this rule keep everyone; nobody is removed.
//
//  Limitation (like InviteValidity): the app enforces it, not a server, so builds before this
//  rule can still join a full journey.
//

import Foundation

enum JourneyCapacity {
    static let maxMembers = 3

    // A journey with this many active people takes nobody else.
    static func isFull(activeMembers: Int) -> Bool {
        activeMembers >= maxMembers
    }

    static func isFull(_ state: JourneyState) -> Bool {
        isFull(activeMembers: state.members.filter(\.active).count)
    }

    // Everyone who ever joined has a public link (kept when they leave), so fewer links from other
    // people than the limit means the journey can't be full, and nobody's journey data is read.
    static func needsMemberCheck(otherLinks: Int) -> Bool {
        otherLinks >= maxMembers
    }

    // The "once more right after taking a place" half of this file's own header: given every
    // active member right after a join (the new one included), whoever joined LATEST among those
    // over the limit steps back — ties (same instant) broken by id, so two racing clients agree on
    // the same answer without needing to talk to each other. Pure decision logic only: the actual
    // re-fetch and the compensating `leave` live in Shared/SharedJourneys.swift's `accept`, which
    // isn't unit-testable here (it calls the real Firestore SDK).
    static func shouldStepBack(after joining: String, activeMembers: [(id: String, joinedAt: Date)]) -> Bool {
        guard isFull(activeMembers: activeMembers.count) else { return false }
        let keep = activeMembers
            .sorted { $0.joinedAt == $1.joinedAt ? $0.id < $1.id : $0.joinedAt < $1.joinedAt }
            .prefix(maxMembers)
            .map(\.id)
        return !keep.contains(joining)
    }

    // "الرحلة فيها ٣ أشخاص، وهذا أقصى عدد للرحلة."
    static var fullText: String {
        String(localized: "الرحلة فيها \(arabicNumber(maxMembers)) أشخاص، وهذا أقصى عدد للرحلة.")
    }
}
