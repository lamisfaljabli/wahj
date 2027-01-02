//
//  SharedJourneys.swift
//  Shared
//
//  Habit journeys shared between friends, stored in Cloud Firestore (Firebase, Spark/free
//  plan — Phase 2 of the Firebase migration, 2026-12-27). Previously this stored everything in
//  iCloud (CloudKit): that required every Friends user to have an iCloud account, which Google
//  Sign-In users never do. Firestore has no such requirement — any signed-in Wahj account
//  (Apple or Google), authenticated through FirebaseIdentity.swift, can use Friends.
//
//  Firestore layout:
//    journeys/{journeyId}                       habit title/icon/days, constellation, creator, deleted
//    journeys/{journeyId}/members/{uid}         display name, role, streak, active, joined/left dates
//    journeys/{journeyId}/completions/{uid_day} one per member per day (the id itself prevents duplicates)
//    journeys/{journeyId}/cheers/{day_from_to}  one encouragement per sender/recipient/day
//    invites/{code}                              random code, journey summary, expiry, revoked
//    users/{uid}/journeys/{journeyId}            the user's own index (which journeys to listen to)
//  See firebase/firestore.rules for the authorization rules on every path above.
//
//  Only the shared habit, members' display names, streaks and completed days are shared.
//  Personal habits, and anything from the account's private CloudKit storage, never are —
//  this file never reads PersonalStore or imports CloudKit.
//
//  Unlike the CloudKit version, there is no zone-sharing or "directory of links" to discover
//  members: Firestore's security rules let every member read the one shared journey document
//  directly, which is simpler and removes an entire category of CloudKit-only plumbing (manual
//  rate-limit backoff, share-link retry, a public "directory" of per-member share URLs).
//
//  Known, deliberate limitation (documented to Lamis, not silently dropped): encouragement
//  ("cheer") no longer has a true background push. The CloudKit version used a CKSubscription to
//  wake the app (or show a visible system notification) even when Wahj wasn't running. Firestore
//  listeners only deliver updates while the app's process is alive; genuine background/terminated
//  delivery needs a server trigger (Cloud Functions), which requires Firebase's paid Blaze plan —
//  explicitly out of scope. In practice: encouragement still appears instantly while Wahj is open
//  (Firestore's realtime listeners are if anything faster than the old 60-second poll), but a
//  friend's cheer sent while you have Wahj closed will only show the next time you open it.
//

import Foundation
import FirebaseFirestore
import UserNotifications
import os
#if canImport(UIKit)
import UIKit   // whether Wahj is open on screen (encouragement notifications)
#endif

// Step-by-step log for the friends feature: ids, counts and error codes only.
let journeyLog = Logger(subsystem: "com.ghalaalshreef.wahj", category: "journeys")

// Logs a friends-feature step (ids, counts, error codes; never names or emails).
// Debug builds also print it, so it shows in the device console.
func journeyTrace(_ message: String) {
    journeyLog.notice("\(message, privacy: .public)")
    #if DEBUG
    print("[Journeys] \(message)")
    #endif
}

// MARK: - Invite codes

enum InviteCode {
    // Crockford base32: no I, L, O, U, so codes are easy to read and type.
    nonisolated private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    nonisolated static let length = 20                 // 20 × 5 bits = 100 random bits
    static let lifetime: TimeInterval = 7 * 24 * 60 * 60
    // The old invite page's address; links shared before are still recognized.
    static let legacyWebHost = "wahj-ad44b.web.app"
    // The invite web page (wahj.link, on GitHub Pages from the Ghhaidaa/wahj-site repository).
    // Its /.well-known/apple-app-site-association lets iOS open https://<webHost>/i/CODE straight
    // in Wahj (Universal Link, tappable in WhatsApp); without Wahj the page shows the code and how
    // to join. Must match the applinks: entry in Wahj.entitlements.
    static let webHost = "wahj.link"
    // The invite page before (Netlify, netlify/site); links shared from earlier builds.
    static let netlifyWebHost = "wahj-app.netlify.app"

    static func make() -> String {
        var bytes = [UInt8](repeating: 0, count: length)
        let status = SecRandomCopyBytes(kSecRandomDefault, length, &bytes)
        precondition(status == errSecSuccess, "No secure random bytes")
        // 256 is a multiple of 32, so `% 32` has no bias.
        return String(bytes.map { alphabet[Int($0) % alphabet.count] })
    }

    // Accepts what people paste or type: lower case, spaces, dashes, O/I/L look-alikes.
    nonisolated static func normalize(_ input: String) -> String? {
        var code = input.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        code = String(code.map { $0 == "O" ? "0" : ($0 == "I" || $0 == "L") ? "1" : $0 })
        guard code.count == length, code.allSatisfy(alphabet.contains) else { return nil }
        return code
    }

    static func formatted(_ code: String) -> String {
        stride(from: 0, to: code.count, by: 5).map { start in
            let from = code.index(code.startIndex, offsetBy: start)
            let to = code.index(from, offsetBy: min(5, code.count - start))
            return String(code[from..<to])
        }.joined(separator: "-")
    }

    static func appLink(for code: String) -> URL { URL(string: "wahj://invite/\(code)")! }

    // The link that's shared: https://<webHost>/i/CODE
    static func webLink(for code: String) -> URL { URL(string: "https://\(webHost)/i/\(code)")! }

    // https://<webHost>/i/CODE, wahj://invite/CODE (invites sent before), or an older
    // https://wahj-app.netlify.app/i/CODE, or
    // https://wahj-ad44b.web.app/i/CODE link
    static func from(url: URL) -> String? {
        let parts = url.pathComponents.filter { $0 != "/" }
        if url.scheme == "wahj", url.host == "invite" {
            return parts.first.flatMap(normalize)
        }
        let webHosts = [webHost, netlifyWebHost, legacyWebHost, "wahj-ad44b.firebaseapp.com"]
        if url.scheme == "https", let host = url.host, webHosts.contains(host),
           parts.count == 2, parts[0] == "i" {
            return normalize(parts[1])
        }
        return nil
    }
}

// An invite opened before signing in (or before onboarding) waits here on this
// device; RootView picks it up once the account is ready. It holds only the code.
@Observable
final class InviteInbox {
    private static let key = "pendingInviteCode"
    private(set) var code: String? = UserDefaults.standard.string(forKey: InviteInbox.key)

    func receive(_ code: String) {
        self.code = code
        UserDefaults.standard.set(code, forKey: Self.key)
    }

    func clear() {
        code = nil
        UserDefaults.standard.removeObject(forKey: Self.key)
    }
}

// MARK: - Models

struct SharedJourney: Identifiable, Equatable {
    let id: String
    var habitTitle: String
    var habitIcon: String
    var habitDays: [Int]
    var constellationIndex: Int
    var createdBy: String
    var createdAt: Date?
    // Set by the owner only, on the one shared journey document (Lamis/FriendsOrbitView.swift
    // "Delete Journey"): every member's listener sees it directly (there's only one copy of this
    // document in Firestore, unlike CloudKit's one-per-member zone), and drops it from both
    // `states` and `pastStates` on their next update.
    var deleted: Bool = false
}

struct JourneyMember: Identifiable, Equatable {
    let id: String          // the member's Firebase UID (see FirebaseIdentity.swift)
    var displayName: String
    var role: String        // "owner" or "member"
    var streak: Int
    var active: Bool
    var joinedAt: Date?
    // When they left (set alongside active = false); nil while active.
    var leftAt: Date? = nil
    // The invite code they joined with (saved on their member record when accepting).
    var inviteCode: String? = nil
}

struct JourneyCompletion: Equatable {
    let uid: String
    let day: String
    // When it was done (counts on its Riyadh date, Lamis/SharedStarScore.swift).
    var recordedAt: Date? = nil
}

struct JourneyState: Identifiable, Equatable {
    var journey: SharedJourney
    var members: [JourneyMember]
    var completions: [JourneyCompletion]

    var id: String { journey.id }

    // The sender's invites that nobody has joined with yet.
    func unaccepted(_ invites: [InviteSummary]) -> [InviteSummary] {
        let used = Set(members.compactMap(\.inviteCode))
        return invites.filter { !used.contains($0.code) }
    }

    // +5 per completion, capped at 100; deductions are off for now (Lamis/SharedStarScore.swift).
    var points: Int {
        SharedStarScore.points(habitDays: journey.habitDays, members: members, completions: completions)
    }

    // The shared star is full (Lamis/JourneyActiveLimit.swift): stays visible in مدار الأصدقاء,
    // glowing, and stops counting toward the four-active-journey limit — but membership is
    // unchanged, so this is independent of `states` vs `pastStates` (which track who's still in
    // the journey, not whether its star is full).
    var isCompleted: Bool { points >= HabitProgress.pointsPerConstellation }

    // How many points are left before the shared star is full (never negative).
    var pointsRemaining: Int { max(0, HabitProgress.pointsPerConstellation - points) }

    func contribution(of uid: String) -> Int {
        completions.filter { $0.uid == uid }.count * HabitProgress.pointsPerCompletion
    }

    // The member completed the shared habit today.
    func didCompleteToday(_ uid: String, now: Date = .now) -> Bool {
        let today = DayKey.key(for: now)
        return completions.contains { $0.uid == uid && $0.day == today }
    }

    // Today is one of the shared habit's days and this member hasn't completed it yet:
    // the moment a friend's encouragement helps most.
    func isWaitingToday(_ uid: String, now: Date = .now) -> Bool {
        guard journey.habitDays.contains(DayKey.weekdayIndex(of: now)) else { return false }
        let today = DayKey.key(for: now)
        return !completions.contains { $0.uid == uid && $0.day == today }
    }
}

// nonisolated: a plain value type (all Sendable stored properties), embedded in InviteLookup
// below — both need to be nonisolated together for #expect's own macro-generated code (which
// runs in a nonisolated context) to compare them directly.
nonisolated struct InviteSummary: Identifiable, Equatable {
    let code: String
    let journeyId: String
    let inviterUid: String
    let inviterName: String
    let habitTitle: String
    let habitIcon: String
    let habitDays: [Int]
    let constellationIndex: Int
    let expiresAt: Date
    let revoked: Bool

    var id: String { code }
    var isExpired: Bool { expiresAt < .now }
}

nonisolated enum InviteLookup: Equatable {
    case ready(InviteSummary)
    case invalid
    case expired
    case revoked
    case alreadyMember(journeyId: String)
    // Three people are already in it (Lamis/JourneyCapacity.swift).
    case full
    // Accepting would put the person over their own four-active-journey limit
    // (Lamis/JourneyActiveLimit.swift) — about the person looking at the invite, not the journey.
    case tooManyActive
}

enum InviteAcceptResult: Equatable {
    case joined(journeyId: String)
    case alreadyMember(journeyId: String)
    case invalid, expired, revoked, full, tooManyActive
}

enum JourneyError: LocalizedError {
    case notSignedIn
    case invalid, expired, revoked
    case full
    case tooManyActive

    var errorDescription: String? {
        switch self {
        // Honest temporary wording while Firebase isn't configured/operational yet (this fires
        // before any Firestore request — see FirebaseIdentity.isConfigured): never blames the
        // user's connection for what is actually a backend-not-ready state.
        case .notSignedIn: return String(localized: "الأصدقاء مو متاح حالياً. جرب مرة ثانية بعدين.")
        case .invalid: return String(localized: "رمز الدعوة غير صحيح.")
        case .expired: return String(localized: "هذي الدعوة انتهت صلاحيتها.")
        case .revoked: return String(localized: "هذي الدعوة انلغت.")
        case .full: return JourneyCapacity.fullText
        case .tooManyActive: return JourneyActiveLimit.limitText
        }
    }
}

// MARK: - Firestore layout

// No stored state at all — every member is a pure function of its parameters (building a
// CollectionReference/DocumentReference from a Firestore handle and some IDs). nonisolated so it
// can be called from any context without an actor hop, including acceptTransaction's own
// nonisolated block below (Firestore calls that on its own queue, not the main actor).
nonisolated enum FirestorePaths {
    static func journeys(_ db: Firestore) -> CollectionReference { db.collection("journeys") }
    static func journey(_ db: Firestore, _ id: String) -> DocumentReference { journeys(db).document(id) }
    static func members(_ db: Firestore, _ id: String) -> CollectionReference { journey(db, id).collection("members") }
    static func member(_ db: Firestore, _ id: String, _ uid: String) -> DocumentReference { members(db, id).document(uid) }
    static func completions(_ db: Firestore, _ id: String) -> CollectionReference { journey(db, id).collection("completions") }
    static func completion(_ db: Firestore, _ id: String, uid: String, day: String) -> DocumentReference {
        completions(db, id).document(completionID(uid: uid, day: day))
    }
    static func completionID(uid: String, day: String) -> String { "\(uid)_\(day)" }
    static func cheers(_ db: Firestore, _ id: String) -> CollectionReference { journey(db, id).collection("cheers") }
    static func cheerID(day: String, from: String, to: String) -> String { "\(day)_\(from)_\(to)" }
    static func invites(_ db: Firestore) -> CollectionReference { db.collection("invites") }
    static func invite(_ db: Firestore, _ code: String) -> DocumentReference { invites(db).document(code) }
    static func userIndex(_ db: Firestore, _ uid: String) -> CollectionReference {
        db.collection("users").document(uid).collection("journeys")
    }
}

// An encouragement one member sent another, shared (unlike CloudKit) in the one journey
// document every member can read directly.
private struct Cheer: Equatable {
    var from: String
    var to: String
    var day: String
    var sentAt: Date
}

// MARK: - Service

@Observable
final class JourneyService {
    // The signed-in Firebase UID (see FirebaseIdentity.swift), or nil without one. Unlike the
    // CloudKit version this never depends on the device's iCloud account.
    private(set) var accountID: String?
    private(set) var states: [JourneyState] = []
    // Ended shared journeys («رحلات سابقة», read-only): a friend had joined, and now either I left
    // or no friend is still in it. Nothing is deleted; every member's data stays in Firestore.
    private(set) var pastStates: [JourneyState] = []
    private(set) var syncError: String?
    // False until the first fetch after activating has finished: until then an empty `states`
    // means "not loaded yet", not "no journeys" (see FriendsTab).
    private(set) var hasLoadedJourneys = false
    // True while the app checks whether this Wahj account has a Firebase session (ContentView):
    // Friends shows its loading state then, not the "no journeys yet" introduction.
    private(set) var isCheckingAccount = false
    // The Firebase credential exchange hasn't finished yet (FirebaseAccountCheck retries): Friends
    // isn't connected yet, but it isn't "signed out" either.
    private(set) var isAccountUnknown = false
    // "journeyId|memberId" for friends the user already encouraged today.
    private(set) var cheeredToday: Set<String> = []
    // Encouragement sent from this device ("day|journeyId|memberId"), kept in memory so a listener
    // update that arrives just before the write confirms can't make the button usable again.
    @ObservationIgnored private var sentCheers: Set<String> = []
    // Encouragement being sent right now ("journeyId|memberId"): a second tap meanwhile does nothing.
    @ObservationIgnored private var sendingCheers: Set<String> = []
    // journeyId -> names of the friends who encouraged the user today (shown in the journey page).
    private(set) var cheersReceivedToday: [String: [String]] = [:]

    // The service in use (kept for parity with the CloudKit version's API; nothing external pushes
    // into this any more, see the header note on background delivery).
    @ObservationIgnored static weak var active: JourneyService?
    // When Wahj was last opened by tapping a remote encouragement push. There is no such push any
    // more on Firestore's free plan (see the header note), so nothing ever sets this now; kept so
    // HabitStore's existing notification-response handling keeps compiling unchanged.
    static var cheersPushOpenedAt: Date?
    // Always false now: a remote, system-level "visible encouragement" push needs a server trigger
    // (Cloud Functions), which needs Firebase's paid Blaze plan — out of scope (Lamis, Phase 2).
    // Kept only so HabitStore's existing call site keeps compiling.
    nonisolated static func isCheersPush(_ userInfo: [AnyHashable: Any]) -> Bool { false }

    nonisolated static let cheerPushTitleKey = "وصلك تشجيع"
    nonisolated static let cheerPushBodyKey = "أحد أصدقائك في وهج يشجعك. كملوا نجمتكم سوا!"
    // In Wahj's language (AppLanguage). Used for the local notification posted while Wahj is open
    // and a listener sees a new cheer (there is no remote push to carry this text any more).
    static var cheerPushText: (title: String, body: String) {
        (String(localized: "وصلك تشجيع"), String(localized: "أحد أصدقائك في وهج يشجعك. كملوا نجمتكم سوا!"))
    }

    @ObservationIgnored private weak var store: HabitStore?
    @ObservationIgnored private var journeys: [String: SharedJourney] = [:]
    @ObservationIgnored private var members: [String: [JourneyMember]] = [:]
    @ObservationIgnored private var completions: [String: [JourneyCompletion]] = [:]
    @ObservationIgnored private var cheers: [String: [Cheer]] = [:]
    @ObservationIgnored private var indexListener: ListenerRegistration?
    @ObservationIgnored private var listeners: [String: [ListenerRegistration]] = [:]
    @ObservationIgnored private var reconcileTask: Task<Void, Never>?
    // Completion requests of one journey run in tap order (Lamis/OrderedTasks.swift).
    @ObservationIgnored private let completionRequests = OrderedTasks()
    // Habit taps made before the journeys were known (the app opens before the account check and
    // the first fetch end). Dropping them lost today's shared completion; they're sent after.
    @ObservationIgnored private var earlyCompletions: [(habit: Habit, day: String, done: Bool)] = []
    @ObservationIgnored private var journeysKnown = false
    // An active membership with no linked habit on this device, and since when, see
    // checkForOrphanedMemberships().
    @ObservationIgnored private var missingHabitSince: [String: Date] = [:]
    @ObservationIgnored private var generation = 0

    // How long an active membership may go without a linked local habit before it's treated as
    // orphaned (the habit was deleted directly, bypassing Leave) and left automatically.
    static let orphanedMembershipGrace: TimeInterval = 10 * 60

    // Pure so it's unit-testable: true once a membership has been missing its local habit for
    // longer than the grace period (nil: not missing, or just linked again).
    static func isOrphanedMembership(missingHabitSince: Date?, now: Date = .now) -> Bool {
        guard let missingHabitSince else { return false }
        return now.timeIntervalSince(missingHabitSince) > orphanedMembershipGrace
    }

    private var db: Firestore { Firestore.firestore() }

    // Called whenever the signed-in Firebase account changes (nil: no Firebase session).
    func activate(account uid: String?, store: HabitStore) {
        guard uid != accountID else { return }
        stopListening()
        accountID = uid
        self.store = store
        store.completionObserver = nil
        store.sharedHabitDeletionObserver = nil
        guard let uid else { return }
        Self.active = self

        store.completionObserver = { [weak self] habit, day, done in
            self?.syncCompletion(of: habit, day: day, done: done)
        }
        store.sharedHabitDeletionObserver = { [weak self] habit in
            guard let journeyId = habit.sharedJourneyID else { return }
            Task { try? await self?.leave(journeyId) }
        }
        listenToIndex(uid: uid)
        // Firestore's listeners keep progress live; this periodic pass only catches up anything
        // the listeners can't (offline writes made before Firestore reconnects, the streak and
        // display name, and orphaned memberships) — the same purpose CloudKit's reconcile() had.
        let generation = generation
        reconcileTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, generation == self.generation else { return }
                await self.reconcile()
                await self.checkForOrphanedMemberships()
                await self.sweepExpiredInvites()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    // The app checks whether this Wahj account has a Firebase session (ContentView). Until it's
    // known, habit taps are held.
    func beginAccountCheck(store: HabitStore) {
        isCheckingAccount = true
        guard accountID == nil else { return }
        self.store = store
        store.completionObserver = { [weak self] habit, day, done in
            guard habit.sharedJourneyID != nil else { return }
            self?.earlyCompletions.append((habit, day, done))
        }
    }

    // The check ended (after `activate` for a known account). Unknown: held taps stay held until a
    // later check knows the account. Confirmed without a Firebase session: they're dropped, as
    // before (Friends only works with an account). With an account, they're sent after the first fetch.
    func endAccountCheck(_ result: AppIdentity.ICloudAccount) {
        isCheckingAccount = false
        guard accountID == nil else { isAccountUnknown = false; return }
        if result == .unknown {
            isAccountUnknown = true
            return
        }
        isAccountUnknown = false
        store?.completionObserver = nil
        earlyCompletions = []
    }

    // How many habit taps are held (tests).
    var heldCompletionCount: Int { earlyCompletions.count }

    // Signed out of Wahj: whatever was held for that session goes (past days still catch up later).
    func cancelAccountCheck() {
        isCheckingAccount = false
        isAccountUnknown = false
        guard accountID == nil else { return }
        store?.completionObserver = nil
        earlyCompletions = []
    }

    func state(for journeyId: String) -> JourneyState? {
        states.first { $0.id == journeyId }
    }

    private var displayName: String {
        let name = store?.displayName.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? byGender(male: String(localized: "صديق"), female: String(localized: "صديقة")) : name
    }

    private func isActiveMember(_ journeyId: String) -> Bool {
        guard let me = accountID else { return false }
        return members[journeyId]?.first(where: { $0.id == me })?.active == true
    }

    // MARK: Listening

    private func stopListening() {
        generation += 1
        indexListener?.remove(); indexListener = nil
        listeners.values.flatMap { $0 }.forEach { $0.remove() }
        listeners = [:]
        reconcileTask?.cancel(); reconcileTask = nil
        journeys = [:]; members = [:]; completions = [:]; cheers = [:]
        journeysKnown = false
        earlyCompletions = []
        missingHabitSince = [:]
        states = []; pastStates = []
        syncError = nil
        hasLoadedJourneys = false
    }

    // A manual "try again" (pull to refresh, or after changing the display name): Firestore's own
    // listeners already keep data live, so this just pushes any locally-pending catch-up now
    // instead of waiting for the next periodic pass.
    func refresh(userInitiated: Bool = false) {
        Task { await reconcile() }
    }

    func refreshNow() async {
        await reconcile()
    }

    private func listenToIndex(uid: String) {
        indexListener = FirestorePaths.userIndex(db, uid).addSnapshotListener { [weak self] snapshot, error in
            guard let self else { return }
            if let error {
                journeyTrace("journey index listener failed: \(Self.describe(error))")
                self.syncError = friendsErrorMessage(error)
                return
            }
            let ids = Set(snapshot?.documents.map(\.documentID) ?? [])
            self.updateJourneyListeners(to: ids, me: uid)
        }
    }

    private func updateJourneyListeners(to ids: Set<String>, me: String) {
        for gone in Set(listeners.keys).subtracting(ids) {
            listeners[gone]?.forEach { $0.remove() }
            listeners[gone] = nil
            journeys[gone] = nil; members[gone] = nil; completions[gone] = nil; cheers[gone] = nil
        }
        for journeyId in ids where listeners[journeyId] == nil {
            listeners[journeyId] = [
                FirestorePaths.journey(db, journeyId).addSnapshotListener { [weak self] snapshot, _ in
                    guard let self, let snapshot, let journey = Self.journey(from: snapshot) else { return }
                    self.journeys[journeyId] = journey
                    self.publish()
                },
                FirestorePaths.members(db, journeyId).addSnapshotListener { [weak self] snapshot, _ in
                    guard let self else { return }
                    self.members[journeyId] = snapshot?.documents.map(Self.member(from:)) ?? []
                    self.publish()
                    Task { await self.checkForEndedJourney(journeyId) }
                },
                FirestorePaths.completions(db, journeyId).addSnapshotListener { [weak self] snapshot, _ in
                    guard let self else { return }
                    self.completions[journeyId] = snapshot?.documents.compactMap(Self.completion(from:)) ?? []
                    self.publish()
                },
                FirestorePaths.cheers(db, journeyId).addSnapshotListener { [weak self] snapshot, _ in
                    guard let self else { return }
                    self.cheers[journeyId] = snapshot?.documents.compactMap(Self.cheer(from:)) ?? []
                    self.publish()
                    self.deliverFreshCheers(journeyId: journeyId, me: me)
                }
            ]
        }
        if !hasLoadedJourneys { hasLoadedJourneys = true }
        journeysKnown = true
        // Taps made before the journeys were known, in tap order.
        let early = earlyCompletions
        earlyCompletions = []
        for tap in early { syncCompletion(of: tap.habit, day: tap.day, done: tap.done) }
    }

    private func publish() {
        guard let me = accountID else { states = []; pastStates = []; cheeredToday = []; cheersReceivedToday = [:]; return }
        let today = DayKey.key(for: .now)
        cheeredToday = Set(cheers.flatMap { journeyId, list in
            list.filter { $0.from == me && $0.day == today }.map { "\(journeyId)|\($0.to)" }
        })
        cheeredToday.formUnion(sentCheers.filter { $0.hasPrefix(today + "|") }.map { String($0.dropFirst(today.count + 1)) })
        cheersReceivedToday = Dictionary(uniqueKeysWithValues: journeys.keys.compactMap { journeyId -> (String, [String])? in
            let names = (cheers[journeyId] ?? [])
                .filter { $0.to == me && $0.day == today }
                .compactMap { cheer in members[journeyId]?.first { $0.id == cheer.from }?.displayName }
                .sorted()
            return names.isEmpty ? nil : (journeyId, names)
        })

        var active: [JourneyState] = []
        var past: [JourneyState] = []
        for (journeyId, journey) in journeys {
            // The owner deleted it for everyone (Lamis/FriendsOrbitView.swift "Delete Journey").
            guard !journey.deleted else { continue }
            let memberList = members[journeyId] ?? []
            guard let ownMember = memberList.first(where: { $0.id == me }) else { continue }
            let state = JourneyState(
                journey: journey,
                members: memberList.sorted { ($0.joinedAt ?? .distantPast) < ($1.joinedAt ?? .distantPast) },
                completions: (completions[journeyId] ?? []).sorted { ($0.day, $0.uid) < ($1.day, $1.uid) }
            )
            let hadFriend = memberList.contains { $0.id != me }
            if ownMember.active && !Self.hasEnded(friends: memberList.filter { $0.id != me }) {
                active.append(state)
            } else if hadFriend {
                past.append(state)   // left by me, or ended because every friend left
            }
        }
        let newestFirst: (JourneyState, JourneyState) -> Bool = {
            ($0.journey.createdAt ?? .distantPast) > ($1.journey.createdAt ?? .distantPast)
        }
        states = active.sorted(by: newestFirst)
        pastStates = past.sorted(by: newestFirst)
    }

    // A friend had joined and nobody else is active any more.
    static func hasEnded(friends: [JourneyMember]) -> Bool {
        !friends.isEmpty && friends.allSatisfy { !$0.active }
    }

    // Checked after every members update: a journey I'm still (recorded as) active in, but whose
    // other members have all left, ends for me too — mirrors the CloudKit version's behavior.
    private func checkForEndedJourney(_ journeyId: String) async {
        guard let me = accountID, generation == self.generation else { return }
        let memberList = members[journeyId] ?? []
        guard let own = memberList.first(where: { $0.id == me }), own.active,
              Self.hasEnded(friends: memberList.filter { $0.id != me }) else { return }
        await endJourney(journeyId)
    }

    // Ends a journey for me: cancels my open invites to it (so nobody can join it later), then
    // leaves it like «مغادرة الرحلة». Points, completions and every member's records stay as they are.
    private func endJourney(_ journeyId: String) async {
        // publish() has already moved the journey to «رحلات سابقة» by the time this runs.
        let (habit, names) = Self.endingDetails(of: journeyId, active: states, past: pastStates, me: accountID)
        if let invites = try? await activeInvites(for: journeyId) {
            for invite in invites { try? await revokeInvite(invite.code) }
        }
        do {
            try await leave(journeyId)
            journeyTrace("journey ended (no friend left): \(journeyId)")
            await notifyJourneyEnded(journeyId, habit: habit, friends: names)
        } catch {
            journeyTrace("ending journey failed: \(Self.describe(error))")
        }
    }

    // Tells the person that the journey ended. A local notification, shown when Wahj notices the
    // ending (there's no background wake for this any more — see the header note). Once per journey.
    private func notifyJourneyEnded(_ journeyId: String, habit: String, friends: [String]) async {
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus != .notDetermined else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "انتهت الرحلة")
        content.body = Self.journeyEndedText(habit: habit, friends: friends)
        content.sound = .default
        content.threadIdentifier = "wahj.cheers"
        try? await center.add(UNNotificationRequest(identifier: "wahj.ended.\(journeyId)", content: content, trigger: nil))
    }

    // The habit and the friends' names of a journey that is ending, from wherever it is now (active
    // or already past). Empty when the journey isn't known, so the text falls back to the general one.
    static func endingDetails(of journeyId: String, active: [JourneyState], past: [JourneyState],
                              me: String?) -> (habit: String, friends: [String]) {
        guard let state = active.first(where: { $0.id == journeyId }) ?? past.first(where: { $0.id == journeyId }) else {
            return ("", [])
        }
        let names = state.members.filter { $0.id != me }.map(\.displayName).filter { !$0.isEmpty }.sorted()
        return (state.journey.habitTitle, names)
    }

    static func journeyEndedText(habit: String, friends: [String]) -> String {
        let with = friends.joined(separator: appUsesArabic ? "، " : ", ")
        if with.isEmpty || habit.isEmpty {
            return String(localized: "ما بقى أحد في رحلتك المشتركة فانتهت. عادتك ونقاطك باقية، والرحلة محفوظة في رحلاتك السابقة.")
        }
        return String(localized: "انتهت رحلتك مع \(with) في \(habit). عادتك ونقاطك باقية، والرحلة محفوظة في رحلاتك السابقة.")
    }

    // MARK: Creating a journey and invites

    // Creates a brand-new shared journey from a freshly-drafted habit (never an existing personal
    // one — `habit` here is a transient value built only to carry the chosen name/icon/days; it is
    // never added to HabitStore.habits). The user is its first member. Mirrors accept()'s own
    // addSharedHabit() call below exactly, so the creator's local record is independent of their
    // personal habits in the same way a joiner's already is — never linkHabit() on an existing one.
    func createJourney(for habit: Habit, constellationIndex: Int) async throws -> String {
        guard let me = accountID else { throw JourneyError.notSignedIn }
        guard !JourneyActiveLimit.isAtLimit(states) else { throw JourneyError.tooManyActive }
        let ref = FirestorePaths.journeys(db).document()
        let journeyId = ref.documentID
        let now = Date.now
        let journey = SharedJourney(id: journeyId, habitTitle: habit.name, habitIcon: habit.icon,
                                    habitDays: habit.days.sorted(), constellationIndex: constellationIndex,
                                    createdBy: me, createdAt: now)
        let member = JourneyMember(id: me, displayName: displayName, role: "owner",
                                   streak: habit.streak, active: true, joinedAt: now)
        journeyTrace("createJourney: saving \(journeyId)")
        do {
            let batch = db.batch()
            // ownerUid: a single-valued mutex the ownership-transfer rule depends on (see
            // firebase/firestore.rules) — not read anywhere else in the app, only ever repointed
            // atomically alongside a members/{uid} promotion in deleteMyFriendsData() below.
            var journeyFields = Self.fields(of: journey, createdAt: now)
            journeyFields["ownerUid"] = me
            batch.setData(journeyFields, forDocument: ref)
            batch.setData(Self.fields(of: member, joinedAt: now), forDocument: FirestorePaths.member(db, journeyId, me))
            batch.setData(["joinedAt": FieldValue.serverTimestamp()],
                          forDocument: FirestorePaths.userIndex(db, me).document(journeyId))
            try await batch.commit()
        } catch {
            journeyTrace("createJourney failed: \(Self.describe(error))")
            throw error
        }
        journeyTrace("createJourney: done")
        store?.addSharedHabit(title: habit.name, icon: habit.icon, days: habit.days, journeyID: journeyId)
        return journeyId
    }

    // A new random invite to an existing journey, valid for 7 days.
    func createInvite(for journeyId: String) async throws -> InviteSummary {
        guard let me = accountID else { throw JourneyError.notSignedIn }
        guard let journey = state(for: journeyId)?.journey ?? journeys[journeyId] else { throw JourneyError.invalid }
        // Three people already: no room for anyone else (Lamis/JourneyCapacity.swift).
        if let state = state(for: journeyId), JourneyCapacity.isFull(state) { throw JourneyError.full }

        let code = InviteCode.make()
        let expires = Date.now.addingTimeInterval(InviteCode.lifetime)
        let invite = InviteSummary(code: code, journeyId: journeyId, inviterUid: me, inviterName: displayName,
                                   habitTitle: journey.habitTitle, habitIcon: journey.habitIcon,
                                   habitDays: journey.habitDays, constellationIndex: journey.constellationIndex,
                                   expiresAt: expires, revoked: false)
        journeyTrace("createInvite: writing invite for journey \(journeyId)")
        try await FirestorePaths.invite(db, code).setData([
            "journeyId": journeyId, "inviterUid": me, "inviterName": displayName,
            "habitTitle": invite.habitTitle, "habitIcon": invite.habitIcon, "habitDays": invite.habitDays,
            "constellationIndex": invite.constellationIndex, "createdAt": FieldValue.serverTimestamp(),
            "expiresAt": Timestamp(date: expires), "revoked": false
        ])
        journeyTrace("createInvite: finished")
        return invite
    }

    // The user's own invites to a journey that can still be used.
    func activeInvites(for journeyId: String) async throws -> [InviteSummary] {
        guard let me = accountID else { return [] }
        let snapshot = try await FirestorePaths.invites(db)
            .whereField("inviterUid", isEqualTo: me)
            .whereField("journeyId", isEqualTo: journeyId)
            .getDocuments()
        return snapshot.documents.compactMap(Self.invite(from:))
            .filter { !$0.revoked && !$0.isExpired }
            .sorted { $0.expiresAt > $1.expiresAt }
    }

    // Deletes the invite document outright (not just marked revoked), so the code can't be opened
    // again even by a hypothetical build that didn't check the `revoked` flag at all.
    func revokeInvite(_ code: String) async throws {
        try await FirestorePaths.invite(db, code).delete()
    }

    // Removes this user's own cancelled or expired public invites — the Firestore-era
    // counterpart of the old CloudKit removeOldPublicInvites(), which this rewrite never ported
    // (InviteValidity.needsCleanup existed but had no caller). Uses exactly the same permission
    // revokeInvite() already has (delete where inviterUid == me); no rule change. Best-effort and
    // silent on failure — called from the periodic reconcile loop, it must never throw and break
    // the rest of Friends over a transient network/quota error on what is, at worst, a stale
    // invite summary (sender name, habit, star, expiry date — never member data).
    private func sweepExpiredInvites() async {
        guard let me = accountID else { return }
        guard let snapshot = try? await FirestorePaths.invites(db)
            .whereField("inviterUid", isEqualTo: me).getDocuments() else { return }
        let stale = snapshot.documents.compactMap(Self.invite(from:)).filter { InviteValidity.needsCleanup($0) }
        guard !stale.isEmpty else { return }
        for invite in stale {
            try? await FirestorePaths.invite(db, invite.code).delete()
        }
        journeyTrace("swept \(stale.count) cancelled/expired invites")
    }

    // MARK: Opening and accepting an invite

    func lookup(_ code: String) async throws -> InviteLookup {
        guard let me = accountID else { throw JourneyError.notSignedIn }
        journeyTrace("lookup invite")
        let snapshot = try await FirestorePaths.invite(db, code).getDocument()
        let parsed = Self.invite(from: snapshot)
        if let blocked = InviteValidity.blocked(parsed) { return blocked }
        guard let invite = parsed else { return .invalid }
        // Checked on the server too: the user may have joined on another of their devices.
        if isActiveMember(invite.journeyId) { return .alreadyMember(journeyId: invite.journeyId) }
        if let memberData = try? await FirestorePaths.member(db, invite.journeyId, me).getDocument(),
           memberData.data()?["active"] as? Bool == true {
            return .alreadyMember(journeyId: invite.journeyId)
        }
        // Three people are in it already: an existing link can't add a fourth. Checked here, not
        // atomically with joining — enforced by the app, not a server (Firestore has no cheap
        // atomic subcollection count without a Cloud Function, which is out of scope on the free
        // plan). `accept` below re-checks once more right after taking a place and steps the later
        // join back, so two people racing for the last place still can't both keep it — just not
        // with the same single-round-trip guarantee a server-side counter would give.
        if await isFull(invite.journeyId) { return .full }
        return .ready(invite)
    }

    private func isFull(_ journeyId: String) async -> Bool {
        guard let snapshot = try? await FirestorePaths.members(db, journeyId).getDocuments() else { return false }
        let active = snapshot.documents.filter { $0.data()["active"] as? Bool ?? true }.count
        return JourneyCapacity.isFull(activeMembers: active)
    }

    // Every active member's id and join date, for JourneyCapacity.shouldStepBack right after a
    // join. Firestore transactions can't run a query (only single-document reads), so this re-read
    // — like the one in `lookup` above — is its own separate round-trip, not atomic with the join
    // itself; it narrows the same race `lookup` already documents, it doesn't fully close it.
    private func activeMembersWithJoinDates(_ journeyId: String) async -> [(id: String, joinedAt: Date)] {
        guard let snapshot = try? await FirestorePaths.members(db, journeyId).getDocuments() else { return [] }
        return snapshot.documents.compactMap { doc in
            guard doc.data()["active"] as? Bool ?? true else { return nil }
            let joinedAt = (doc.data()["joinedAt"] as? Timestamp)?.dateValue() ?? .distantPast
            return (id: doc.documentID, joinedAt: joinedAt)
        }
    }

    // Joining twice (tapping twice, opening the link again, two devices at once, or the inviter
    // opening their own invite) never adds a second membership or races past a revoked/expired
    // invite: the invite's validity and the member document are both re-checked and written in
    // one atomic Firestore transaction (ported from the same guarantee Ghala's original
    // Firestore implementation on `main` had — ask Lamis if you need the reference commit),
    // not a separate read-then-write that two near-simultaneous calls could interleave.
    func accept(_ invite: InviteSummary) async throws -> InviteAcceptResult {
        guard let me = accountID else { throw JourneyError.notSignedIn }
        journeyTrace("accept: checking the invite again")
        switch try await lookup(invite.code) {
        case .alreadyMember(let journeyId): return .alreadyMember(journeyId: journeyId)
        case .invalid: return .invalid
        case .expired: return .expired
        case .revoked: return .revoked
        case .full: return .full
        case .tooManyActive: return .tooManyActive
        case .ready: break
        }
        // Four active journeys at a time; completed ones never count, and someone already a
        // member of this journey is just reopening it, not adding one. (Best-effort, like the
        // capacity check above — not atomic with the join itself; see firebase/firestore.rules.)
        if JourneyActiveLimit.isAtLimit(states), !states.contains(where: { $0.id == invite.journeyId }) {
            return .tooManyActive
        }

        let journeyId = invite.journeyId
        let outcome = try await Self.acceptTransaction(
            db: db, code: invite.code, journeyId: journeyId, uid: me, displayName: displayName
        )
        switch outcome {
        case .joined:
            // The other half of JourneyCapacity's documented design: two people joining the last
            // place at the same moment can both pass the transaction (it only guards against the
            // SAME membership being written twice, not a capacity race between different people).
            // Re-checking right after and stepping back the later join is what actually keeps the
            // journey at three, not just the earlier, non-atomic check in `lookup`.
            let activeMembers = await activeMembersWithJoinDates(journeyId)
            if JourneyCapacity.shouldStepBack(after: me, activeMembers: activeMembers) {
                journeyTrace("accept: stepping back, the journey filled up at the same moment")
                try? await leave(journeyId)
                return .full
            }
            journeyTrace("accept: joined \(journeyId)")
            if store?.habit(forJourney: journeyId) == nil {
                store?.addSharedHabit(title: invite.habitTitle, icon: invite.habitIcon,
                                      days: Set(invite.habitDays), journeyID: journeyId)
            }
            return .joined(journeyId: journeyId)
        case .alreadyMember: return .alreadyMember(journeyId: journeyId)
        case .invalid: return .invalid
        case .expired: return .expired
        case .revoked: return .revoked
        }
    }

    private enum AcceptTransactionOutcome { case joined, alreadyMember, invalid, expired, revoked }

    // Runs off the main actor: Firestore calls the transaction block on its own queue. Re-reads
    // the invite and the member document inside the SAME atomic round-trip that writes them, so
    // a double-tap, a second device, or the inviter opening their own invite can't both commit —
    // whichever transaction reaches Firestore first wins; Firestore retries the other against the
    // now-current data, so it correctly sees "already a member" instead of writing a duplicate.
    nonisolated private static func acceptTransaction(
        db: Firestore, code: String, journeyId: String, uid: String, displayName: String
    ) async throws -> AcceptTransactionOutcome {
        let inviteRef = FirestorePaths.invite(db, code)
        let memberRef = FirestorePaths.member(db, journeyId, uid)
        let userIndexRef = FirestorePaths.userIndex(db, uid).document(journeyId)
        let result = try await db.runTransaction { transaction, errorPointer -> Any? in
            do {
                let inviteSnap = try transaction.getDocument(inviteRef)
                guard inviteSnap.exists, (inviteSnap.get("journeyId") as? String) == journeyId else {
                    return "invalid"
                }
                if inviteSnap.get("revoked") as? Bool ?? true { return "revoked" }
                guard let expires = (inviteSnap.get("expiresAt") as? Timestamp)?.dateValue(),
                      expires > .now else { return "expired" }

                let memberSnap = try transaction.getDocument(memberRef)
                if memberSnap.exists, memberSnap.get("active") as? Bool == true { return "already" }
                // Someone who left and comes back keeps their earlier join date and role.
                let joinedAt = (memberSnap.data()?["joinedAt"] as? Timestamp) ?? Timestamp(date: .now)
                let role = memberSnap.data()?["role"] as? String ?? "member"

                transaction.setData([
                    "displayName": displayName, "role": role, "inviteCode": code,
                    "streak": 0, "active": true, "joinedAt": joinedAt
                ], forDocument: memberRef)
                transaction.setData(["joinedAt": FieldValue.serverTimestamp()], forDocument: userIndexRef)
                return "joined"
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
        switch result as? String ?? "invalid" {
        case "joined": return .joined
        case "already": return .alreadyMember
        case "revoked": return .revoked
        case "expired": return .expired
        default: return .invalid
        }
    }

    // MARK: Leaving

    // The member is marked inactive; their past completions stay in the journey.
    func leave(_ journeyId: String) async throws {
        guard let me = accountID else { throw JourneyError.notSignedIn }
        try await FirestorePaths.member(db, journeyId, me).updateData([
            "active": false, "leftAt": FieldValue.serverTimestamp()
        ])
        if let habit = store?.habit(forJourney: journeyId) {
            store?.linkHabit(habit.id, toJourney: nil)
        }
    }

    // MARK: Deleting (owner only, for everyone)

    // Only the owner can do this, and it's for every member (Lamis/FriendsOrbitView.swift
    // "Delete Journey"): sets `deleted` on the one shared journey document — every member's
    // listener sees it directly on their next update and drops it from both `states` and
    // `pastStates`. The app enforces the owner-only check, not a server (see firebase/firestore.rules
    // for what Firestore itself refuses).
    func deleteJourneyForEveryone(_ journeyId: String) async throws {
        guard let me = accountID else { throw JourneyError.notSignedIn }
        guard members[journeyId]?.first(where: { $0.id == me })?.role == "owner" else { throw JourneyError.invalid }
        try await FirestorePaths.journey(db, journeyId).updateData(["deleted": true])
        if let habit = store?.habit(forJourney: journeyId) {
            store?.linkHabit(habit.id, toJourney: nil)
        }
    }

    // MARK: Syncing progress

    // Mirrors a completion of a shared habit. The document id is uid_day, so syncing again can
    // never count the same day twice.
    private func syncCompletion(of habit: Habit, day: String, done: Bool) {
        guard let me = accountID else { return }
        // Journeys not fetched yet: hold the tap instead of dropping it.
        if !journeysKnown, habit.sharedJourneyID != nil {
            earlyCompletions.append((habit, day, done))
            return
        }
        guard let journeyId = habit.sharedJourneyID, isActiveMember(journeyId) else { return }
        let doneAt = Date.now
        if done {
            removePendingDeletion(journeyId, day)
            ownCompletions.add(journeyId, day, madeAt: doneAt)
        } else {
            addPendingDeletion(journeyId, day)
            ownCompletions.remove(journeyId, day)
        }
        // One after another in tap order: a quick "done" then "undo" can't finish the other way round.
        completionRequests.enqueue(journeyId) { [weak self] in
            guard let self else { return }
            do {
                if done {
                    try await FirestorePaths.completion(self.db, journeyId, uid: me, day: day).setData([
                        "uid": me, "day": day, "recordedAt": Timestamp(date: doneAt)
                    ])
                    self.ownCompletions.uploaded(journeyId, day, madeAt: doneAt)
                } else {
                    try await FirestorePaths.completion(self.db, journeyId, uid: me, day: day).delete()
                    self.removePendingDeletion(journeyId, day)
                }
                try await self.syncStreak(of: habit, journeyId: journeyId, me: me)
            } catch {
                journeyTrace("syncCompletion failed: \(Self.describe(error))")
                self.syncError = friendsErrorMessage(error)
            }
        }
    }

    // Undone completions that couldn't reach Firestore yet (offline), retried on reconcile.
    private var pendingKey: String { "journeys.pendingDeletions.\(accountID ?? "")" }
    private func pendingDeletions() -> Set<String> { Set(UserDefaults.standard.stringArray(forKey: pendingKey) ?? []) }
    private func addPendingDeletion(_ journeyId: String, _ day: String) {
        UserDefaults.standard.set(Array(pendingDeletions().union(["\(journeyId)|\(day)"])), forKey: pendingKey)
    }
    private func removePendingDeletion(_ journeyId: String, _ day: String) {
        UserDefaults.standard.set(Array(pendingDeletions().subtracting(["\(journeyId)|\(day)"])), forKey: pendingKey)
    }

    // Shared completions this device made itself and hasn't uploaded yet (Lamis/OrderedTasks.swift).
    private var ownCompletions: OwnSharedCompletions {
        OwnSharedCompletions(defaults: .standard, key: "journeys.ownCompletions.\(accountID ?? "")")
    }

    // Called when the app comes back to the front.
    func syncStreaks() {
        Task { await reconcile() }
    }

    private func syncStreak(of habit: Habit, journeyId: String, me: String) async throws {
        let current = store?.habits.first { $0.id == habit.id }?.streak ?? habit.streak
        guard members[journeyId]?.first(where: { $0.id == me })?.streak != current else { return }
        try await FirestorePaths.member(db, journeyId, me).updateData(["streak": current])
    }

    // Brings the user's own records up to date with their personal log: completions made offline
    // or on another device, undone ones, the streak and their display name. Also retries undone
    // completions that couldn't reach Firestore yet.
    private func reconcile() async {
        guard let store, let me = accountID else { return }
        for deletion in pendingDeletions() {
            let parts = deletion.split(separator: "|").map(String.init)
            guard parts.count == 2 else { continue }
            try? await FirestorePaths.completion(db, parts[0], uid: me, day: parts[1]).delete()
            removePendingDeletion(parts[0], parts[1])
        }
        let pending = pendingDeletions()
        let calendar = Calendar.current
        let todayKey = DayKey.key(for: .now)
        let own = ownCompletions
        own.removeDays(before: todayKey)

        for habit in store.habits {
            guard let journeyId = habit.sharedJourneyID,
                  let member = members[journeyId]?.first(where: { $0.id == me }), member.active else { continue }
            let myDays = Set((completions[journeyId] ?? []).filter { $0.uid == me }.map(\.day))

            var missing: [(day: String, at: Date)] = []
            var day = calendar.startOfDay(for: member.joinedAt ?? .now)
            let today = calendar.startOfDay(for: .now)
            var steps = 0
            while day <= today, steps < 400 {
                let key = DayKey.key(for: day)
                if JourneyCatchUp.shouldUpload(day: key, today: todayKey,
                                               doneInPersonalLog: store.isCompleted(habit, on: day),
                                               onJourney: myDays.contains(key),
                                               pendingUndo: pending.contains("\(journeyId)|\(key)"),
                                               madeOnThisDevice: own.contains(journeyId, key)) {
                    let doneAt = store.log.records.last { $0.habitID == habit.id && $0.day == key }?.recordedAt
                    missing.append((key, doneAt ?? day))
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next; steps += 1
            }

            var memberFields: [String: Any] = [:]
            if member.streak != habit.streak { memberFields["streak"] = habit.streak }
            if member.displayName != displayName { memberFields["displayName"] = displayName }

            do {
                for (key, at) in missing {
                    try await FirestorePaths.completion(db, journeyId, uid: me, day: key).setData([
                        "uid": me, "day": key, "recordedAt": Timestamp(date: at)
                    ])
                    own.remove(journeyId, key)
                }
                if !memberFields.isEmpty {
                    try await FirestorePaths.member(db, journeyId, me).updateData(memberFields)
                }
                if !missing.isEmpty || !memberFields.isEmpty {
                    journeyTrace("reconcile \(journeyId): \(missing.count) completions, \(memberFields.count) member fields")
                }
            } catch {
                journeyTrace("reconcile failed: \(Self.describe(error))")
            }
        }
    }

    // A membership still marked active here but with no local habit linking to it (the habit was
    // deleted directly, bypassing Leave) is left automatically once the gap has lasted — otherwise
    // the person stays an active member (and keeps being cheered) for a journey Friends shows
    // nothing of.
    private func checkForOrphanedMemberships() async {
        guard let store, let me = accountID else { return }
        for journeyId in journeys.keys {
            guard let own = members[journeyId]?.first(where: { $0.id == me }), own.active else {
                missingHabitSince[journeyId] = nil
                continue
            }
            guard store.habit(forJourney: journeyId) == nil else {
                missingHabitSince[journeyId] = nil
                continue
            }
            guard missingHabitSince[journeyId] != nil else {
                missingHabitSince[journeyId] = .now
                continue
            }
            guard Self.isOrphanedMembership(missingHabitSince: missingHabitSince[journeyId]) else { continue }
            missingHabitSince[journeyId] = nil
            journeyTrace("leaving \(journeyId): active with no linked habit")
            try? await leave(journeyId)
        }
    }

    // MARK: Account deletion

    // Removes everything this user put in Firestore for Friends: their own member documents,
    // completions and cheers in every journey they're in, their own invites, and their journey
    // index. Other members' data in those journeys is never touched.
    func deleteMyFriendsData() async throws {
        guard let me = accountID else { return }
        let indexSnapshot = try await FirestorePaths.userIndex(db, me).getDocuments()
        for doc in indexSnapshot.documents {
            let journeyId = doc.documentID
            // 2026-12-30: every step here used to be `try?`, so a transient failure on any single
            // delete (offline mid-loop, a permission edge case, a quota error) was silently
            // swallowed and this function returned as if it had succeeded — directly contradicting
            // AccountDeletion.swift's own documented contract ("if this fails, no data has been
            // deleted yet"), which depends on this function actually throwing. Now every read and
            // delete propagates, so a real failure correctly surfaces as .friends(error) and stops
            // the deletion before personal data is touched, instead of claiming success while
            // leaving this account's Firestore documents behind.
            let myCompletions = try await FirestorePaths.completions(db, journeyId)
                .whereField("uid", isEqualTo: me).getDocuments()
            for completion in myCompletions.documents { try await completion.reference.delete() }
            let myCheers = try await FirestorePaths.cheers(db, journeyId)
                .whereField("from", isEqualTo: me).getDocuments()
            for cheer in myCheers.documents { try await cheer.reference.delete() }
            // If I'm this journey's owner: before removing my own membership, either hand
            // ownership to another active member (so deleteJourneyForEveryone stays usable for
            // someone) or, if I'm the only active member left, mark the journey deleted myself —
            // both as ONE atomic batch with my own member-doc removal (firebase/firestore.rules'
            // ownership-transfer clause requires this atomicity), so there's never a moment with
            // two owners, zero owners on a non-deleted journey, or a half-finished handoff if
            // this is interrupted and retried.
            let members = try await FirestorePaths.members(db, journeyId).getDocuments()
            let myRole = members.documents.first(where: { $0.documentID == me })?.data()["role"] as? String
            let batch = db.batch()
            if myRole == "owner" {
                let others = members.documents
                    .filter { $0.documentID != me && ($0.data()["active"] as? Bool ?? false) }
                    .sorted { a, b in
                        let at = (a.data()["joinedAt"] as? Timestamp)?.dateValue() ?? .distantPast
                        let bt = (b.data()["joinedAt"] as? Timestamp)?.dateValue() ?? .distantPast
                        return at == bt ? a.documentID < b.documentID : at < bt
                    }
                if let successor = others.first {
                    // Both writes must land in this one commit: the rule requires the journey's
                    // ownerUid to equal exactly this successor's uid after the batch, which is
                    // also what stops a tampered client from pairing the promotion with a
                    // DIFFERENT second promotion instead (only one candidate can ever match a
                    // single-valued field).
                    batch.updateData(["role": "owner"], forDocument: FirestorePaths.member(db, journeyId, successor.documentID))
                    batch.updateData(["ownerUid": successor.documentID], forDocument: FirestorePaths.journey(db, journeyId))
                } else {
                    batch.updateData(["deleted": true], forDocument: FirestorePaths.journey(db, journeyId))
                }
            }
            batch.deleteDocument(FirestorePaths.member(db, journeyId, me))
            try await batch.commit()
            try await doc.reference.delete()
        }
        let ownInvites = try await FirestorePaths.invites(db).whereField("inviterUid", isEqualTo: me).getDocuments()
        for invite in ownInvites.documents { try await invite.reference.delete() }
        journeyTrace("account deletion: \(indexSnapshot.documents.count) journeys, \(ownInvites.documents.count) invites")
        stopListening()
    }

    // MARK: Encouragement

    func hasCheered(_ memberID: String, in journeyId: String) -> Bool {
        cheeredToday.contains("\(journeyId)|\(memberID)")
    }

    // Sends a friend encouragement: once per friend per day, written to the shared journey
    // document. The friend's own listener sees it (almost instantly while their app is open; see
    // the header note for when it isn't).
    func cheer(_ memberID: String, in journeyId: String) async throws {
        guard let me = accountID else { throw JourneyError.notSignedIn }
        let key = "\(journeyId)|\(memberID)"
        guard isActiveMember(journeyId), !hasCheered(memberID, in: journeyId),
              sendingCheers.insert(key).inserted else { return }
        defer { sendingCheers.remove(key) }
        let day = DayKey.key(for: .now)
        let ref = FirestorePaths.cheers(db, journeyId).document(FirestorePaths.cheerID(day: day, from: me, to: memberID))
        // Created only once a day per friend: if today's record already exists (sent from another
        // device, or a retry), it isn't overwritten — a transaction checks first, inside a single
        // atomic round-trip, so two near-simultaneous sends can't both write it.
        _ = try await db.runTransaction { transaction, errorPointer in
            do {
                if try transaction.getDocument(ref).exists { return nil }   // already sent today
                transaction.setData(["from": me, "to": memberID, "day": day, "sentAt": Timestamp(date: .now)], forDocument: ref)
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
        sentCheers.insert("\(day)|\(key)")
        publish()
        journeyTrace("cheer sent in \(journeyId)")
    }

    // Shows a notification for each new encouragement sent to the user (once each; older than two
    // days are only marked as seen). There's no "general" system-level push to coordinate with any
    // more (see the header note), so this is the only notification encouragement gets, and it only
    // fires while Wahj's listener is actually running (i.e. the app is open or was very recently).
    private func deliverFreshCheers(journeyId: String, me: String) {
        let fresh = takeNewCheers(journeyId: journeyId, me: me)
        guard !fresh.isEmpty else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            guard await center.notificationSettings().authorizationStatus != .notDetermined else { return }
            for cheer in fresh {
                let content = UNMutableNotificationContent()
                content.title = String(localized: "تشجيع من \(cheer.from)")
                // Not "\(cheer.from) يشجعك" (a friend's gender is never known).
                content.body = String(localized: "تشجيع من \(cheer.from) على \(cheer.habit). كملوا نجمتكم سوا!")
                content.threadIdentifier = "wahj.cheers"
                // `generalShown`/`openedFromPushAt` are structurally always false/nil now (there's
                // no remote push to compare against); `isQuiet` still usefully distinguishes "just
                // happened while watching" (alerts) from "only now being noticed, e.g. on reconnect
                // after being closed a while" (quiet).
                if CheerAlert.isQuiet(appActive: Self.isAppActive, generalShown: false, openedFromPushAt: nil, sentAt: cheer.sentAt) {
                    content.interruptionLevel = .passive
                } else {
                    content.sound = .default
                }
                try? await center.add(UNNotificationRequest(identifier: "wahj.cheer.\(cheer.id)", content: content, trigger: nil))
            }
            journeyTrace("cheers: \(fresh.count) new")
        }
    }

    // Wahj is open on screen.
    private static var isAppActive: Bool {
        #if canImport(UIKit)
        UIApplication.shared.applicationState == .active
        #else
        true
        #endif
    }

    // Encouragement sent to the user that wasn't shown yet; marks everything as seen.
    private func takeNewCheers(journeyId: String, me: String) -> [(id: String, from: String, habit: String, sentAt: Date)] {
        let key = "journeys.cheersSeen.\(me)"
        let wasSeen = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        var seen = wasSeen
        var fresh: [(id: String, from: String, habit: String, sentAt: Date)] = []
        let habit = journeys[journeyId]?.habitTitle ?? ""
        for cheer in cheers[journeyId] ?? [] where cheer.to == me {
            let id = "\(journeyId)|\(cheer.from)|\(cheer.day)"
            guard seen.insert(id).inserted else { continue }
            if cheer.sentAt > .now.addingTimeInterval(-2 * 24 * 60 * 60) {
                let name = members[journeyId]?.first { $0.id == cheer.from }?.displayName ?? String(localized: "صديق")
                fresh.append((id, name, habit, cheer.sentAt))
            }
        }
        if seen != wasSeen { UserDefaults.standard.set(Array(seen), forKey: key) }
        return fresh
    }

    // MARK: Parsing

    private static func fields(of journey: SharedJourney, createdAt: Date) -> [String: Any] {
        var data: [String: Any] = [
            "habitTitle": journey.habitTitle, "habitIcon": journey.habitIcon,
            "habitDays": journey.habitDays.sorted(), "constellationIndex": journey.constellationIndex,
            "createdBy": journey.createdBy, "createdAt": Timestamp(date: createdAt)
        ]
        if journey.deleted { data["deleted"] = true }
        return data
    }

    private static func fields(of member: JourneyMember, joinedAt: Date) -> [String: Any] {
        [
            "displayName": member.displayName, "role": member.role, "streak": member.streak,
            "active": member.active, "joinedAt": Timestamp(date: joinedAt)
        ]
    }

    // Pure parsing: reads only the passed-in snapshot, touches no actor-isolated state — safe to
    // call from the Firestore SDK's own (non-main-actor) listener/transaction callback threads.
    nonisolated private static func journey(from snapshot: DocumentSnapshot) -> SharedJourney? {
        guard snapshot.exists, let data = snapshot.data(), let title = data["habitTitle"] as? String else { return nil }
        return SharedJourney(
            id: snapshot.documentID,
            habitTitle: title,
            habitIcon: data["habitIcon"] as? String ?? "star",
            habitDays: data["habitDays"] as? [Int] ?? Array(0...6),
            constellationIndex: data["constellationIndex"] as? Int ?? 0,
            createdBy: data["createdBy"] as? String ?? "",
            createdAt: (data["createdAt"] as? Timestamp)?.dateValue(),
            deleted: data["deleted"] as? Bool ?? false
        )
    }

    nonisolated private static func member(from snapshot: QueryDocumentSnapshot) -> JourneyMember {
        let data = snapshot.data()
        let active = data["active"] as? Bool ?? true
        return JourneyMember(
            id: snapshot.documentID,
            // NSLocalizedString, not String(localized:), here specifically: this function is
            // nonisolated (called from Firestore's own listener threads), and String(localized:)
            // is main-actor-isolated in this SDK — NSLocalizedString reads the same String
            // Catalog entry without that isolation requirement.
            displayName: data["displayName"] as? String ?? NSLocalizedString("صديق", comment: ""),
            role: data["role"] as? String ?? "member",
            streak: data["streak"] as? Int ?? 0,
            active: active,
            joinedAt: (data["joinedAt"] as? Timestamp)?.dateValue(),
            leftAt: active ? nil : (data["leftAt"] as? Timestamp)?.dateValue(),
            inviteCode: data["inviteCode"] as? String
        )
    }

    nonisolated private static func completion(from snapshot: QueryDocumentSnapshot) -> JourneyCompletion? {
        let data = snapshot.data()
        guard let uid = data["uid"] as? String, let day = data["day"] as? String else { return nil }
        return JourneyCompletion(uid: uid, day: day, recordedAt: (data["recordedAt"] as? Timestamp)?.dateValue())
    }

    nonisolated private static func cheer(from snapshot: QueryDocumentSnapshot) -> Cheer? {
        let data = snapshot.data()
        guard let from = data["from"] as? String, let to = data["to"] as? String,
              let day = data["day"] as? String else { return nil }
        return Cheer(from: from, to: to, day: day, sentAt: (data["sentAt"] as? Timestamp)?.dateValue() ?? .distantPast)
    }

    nonisolated private static func invite(from snapshot: DocumentSnapshot) -> InviteSummary? {
        guard snapshot.exists, let data = snapshot.data(),
              let journeyId = data["journeyId"] as? String,
              let inviterUid = data["inviterUid"] as? String,
              let expires = (data["expiresAt"] as? Timestamp)?.dateValue() else { return nil }
        return InviteSummary(
            code: snapshot.documentID,
            journeyId: journeyId,
            inviterUid: inviterUid,
            inviterName: data["inviterName"] as? String ?? NSLocalizedString("صديق", comment: ""),
            habitTitle: data["habitTitle"] as? String ?? "",
            habitIcon: data["habitIcon"] as? String ?? "star",
            habitDays: data["habitDays"] as? [Int] ?? Array(0...6),
            constellationIndex: data["constellationIndex"] as? Int ?? 0,
            expiresAt: expires,
            revoked: data["revoked"] as? Bool ?? false
        )
    }

    private static func describe(_ error: Error) -> String {
        let ns = error as NSError
        return "\(ns.domain) \(ns.code)"
    }
}
