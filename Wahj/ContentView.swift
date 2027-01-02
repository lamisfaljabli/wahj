import SwiftUI
import AuthenticationServices
import GoogleSignIn
import CloudKit

struct ContentView: View {
    @Environment(\.colorScheme) private var colorScheme
    // لغة وهج: تنختار من أول شاشة (عربي افتراضيًا)
    @AppStorage(AppLanguage.storageKey, store: .standard) private var language = AppLanguage.arabic

    @State private var appleError: String?
    @State private var googleError: String?

    @State private var signedIn = false
    @State private var checkingSession = true

    // Whose data is open: the Apple ID signed in with Sign in with Apple ("apple-…"), the
    // Google Account signed in with Sign in with Google ("google-…"), or "local" when using
    // Wahj without an account. See Lamis/Persistence/AppIdentity.swift.
    @State private var accountID: String?
    // The Wahj session on this device (set by signing in, cleared by signing out in Settings).
    @AppStorage(AppIdentity.appleUserKey, store: .standard) private var appleUserID = ""
    @AppStorage(AppIdentity.googleUserKey, store: .standard) private var googleUserID = ""
    @AppStorage(AppIdentity.withoutAccountKey, store: .standard) private var withoutAccount = false
    // Set right after the account was deleted (Lamis/AccountDeletion.swift): confirm it once.
    @AppStorage(AccountDeletion.justDeletedKey, store: .standard) private var accountJustDeleted = false
    // The open tab and Settings (RootView, AccountMenu): reset on signing out, so signing in
    // again opens Home instead of the Settings page the person signed out from.
    @SceneStorage("wahj.selectedTab") private var selectedTab = 0
    @SceneStorage("wahj.settingsOpen") private var settingsOpen = false
    // Once per app launch (not per redraw): see `.task` below.
    @MainActor private static var launchTabReset = false
    // Friends' iCloud account check (see `friendsAccountCheck`), kept across redraws.
    @MainActor private static var sharedAccountCheck: FriendsAccountCheck?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(HabitStore.self) private var habitStore
    @Environment(JourneyService.self) private var journeyService

    private let secondaryText = AppTheme.textSecondary

    var body: some View {
        ZStack {
            if checkingSession {
                SpaceBackground()
                ProgressView()
                    .tint(AppTheme.text)
            } else if signedIn, let accountID {
                // كل الصفحات بعد الدخول تقرأ إعداداتها (الاسم، النجمة المختارة...)
                // من بيانات هذا الحساب فقط.
                SignedInRootView(accountID: accountID)
                    .defaultAppStorage(HabitStore.accountDefaults(for: accountID))
                    .id(accountID)
            } else {
                welcomeScreen
            }
        }
        .task {
            // SceneStorage keeps the tab across redraws (theme, language), but iOS also restores it
            // when it relaunches Wahj after ending it in the background, which opened Friends (and its
            // loading state) out of nowhere. A new launch opens Home; redraws keep the open tab.
            if !Self.launchTabReset {
                Self.launchTabReset = true
                selectedTab = 0
            }
            await openIdentity()
        }
        // Signing in or out (here or in Settings) opens the right account's data.
        .onChange(of: appleUserID) { Task { await openIdentity() } }
        .onChange(of: googleUserID) { Task { await openIdentity() } }
        .onChange(of: withoutAccount) { Task { await openIdentity() } }
        // Another iCloud account on the device: Friends follow it (the Wahj account doesn't change).
        .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged)) { _ in
            Task { await openIdentity() }
        }
        // Back in front while iCloud couldn't tell the account: check again now.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, signedIn { friendsAccountCheck.appBecameActive() }
        }
        // The user stopped using Sign in with Apple for Wahj (iPhone Settings): end the session.
        .onReceive(NotificationCenter.default.publisher(for: ASAuthorizationAppleIDProvider.credentialRevokedNotification)) { _ in
            AppIdentity.signOut()
        }
    }

    private func openIdentity() async {
        // B3 (final work order): WahjTests is hosted inside Wahj.app (TEST_HOST) — this view's
        // own real lifecycle (.task/.onChange below) genuinely runs in the same process as the
        // test run. AppIdentity.signedInOwner() itself already guards its real Apple/Google
        // network calls; this second guard, right here, stops this function from touching
        // accountID/signedIn/habitStore/journeyService state at all while hosted for tests —
        // belt and suspenders, since any of that touching HabitStore's own UserDefaults-backed
        // state was a plausible second contact point with WahjTests/GoogleAuthIdentityTests.swift.
        guard !AppIdentity.isRunningTests else { return }
        let owner = await AppIdentity.signedInOwner()
        guard let owner else {
            // Signed out: nothing of the account stays in memory; its data stays saved.
            if accountID != nil {
                selectedTab = 0
                settingsOpen = false
                friendsAccountCheck.stop()
                journeyService.cancelAccountCheck()
                journeyService.activate(account: nil, store: habitStore)
                habitStore.activate(account: nil)
                accountID = nil
            }
            signedIn = false
            checkingSession = false
            return
        }
        if owner != accountID {
            let legacy = await AppIdentity.legacyOwner(for: owner)
            // The background-prefetching cold-launch path (2026-12-29): same result as
            // `activate(owner:adoptingFrom:)`, but reads the data that scales with this
            // account's own history off the main actor first, so that work doesn't block the
            // launch intro. Falls back to the exact original synchronous path on its own for
            // first-ever sign-in or anything else uncommon (see its own comment).
            await habitStore.activateColdLaunch(owner: owner, adoptingFrom: legacy)
            if AppIdentity.isAccountOwner(owner) { AppIdentity.markLegacyAdopted() }
            accountID = owner
        }
        // The habits are ready: open the app now. Only Friends needs the iCloud check below, which
        // can take a few seconds (it retries while iCloud is busy); the whole app used to wait for it.
        signedIn = true
        checkingSession = false

        // Friends must never activate for a guest: it otherwise follows the device's iCloud
        // account regardless of the Wahj-level identity (see JourneyService.activate's own
        // comment), so a guest on a device that's still signed into someone's iCloud account
        // would see that account's journeys. `activate(account: nil, ...)` clears any journeys
        // already loaded from a previous, real account on this device before returning, so
        // switching into guest mode never leaves stale Friends data on screen (2026-12-24 fix).
        guard AppIdentity.isAccountOwner(owner) else {
            friendsAccountCheck.stop()
            journeyService.cancelAccountCheck()
            journeyService.activate(account: nil, store: habitStore)
            return
        }
        // Friends run on a Firebase session (Lamis/FriendsAccountCheck.swift), not the device's
        // iCloud account — unknown/unreachable while the credential exchange is still in flight
        // keeps Friends as they are: turning them off cleared the journeys and showed the empty
        // Friends page until the next check. Checked again later if the answer isn't known yet.
        await friendsAccountCheck.check()
    }

    // One check for the whole app: launch, sign-in changes, iCloud account changes and the retries
    // all go through it, so only one runs at a time.
    private var friendsAccountCheck: FriendsAccountCheck {
        if let check = Self.sharedAccountCheck { return check }
        let journeyService = journeyService
        let habitStore = habitStore
        let check = FriendsAccountCheck(
            lookup: { FirebaseIdentity.currentAccount() },
            begin: { journeyService.beginAccountCheck(store: habitStore) },
            finish: { result in
                switch result {
                case .signedIn(let name): journeyService.activate(account: name, store: habitStore)
                case .none: journeyService.activate(account: nil, store: habitStore)
                case .unknown: break
                }
                journeyService.endAccountCheck(result)
            },
            isConnected: { journeyService.accountID != nil })
        Self.sharedAccountCheck = check
        return check
    }

    private var welcomeScreen: some View {
        ZStack {
            SpaceBackground()

            VStack(spacing: 0) {
                Spacer()

                // نُجيمة جوّا المدار: الحلقة تمر وراها وقدامها
                // 2026-12-30 evaluation: the welcome launch intro draws her own rising Najayma on
                // top of this exact spot (Lamis/LaunchIntroView.swift's `drawNajimaOrbitGrowth`)
                // until she reaches 183pt here — `najimaHandoffReady` flips the instant that
                // happens. No fade here on purpose (2026-12-30 approved pass, item 1): `StarOrbit`'s
                // own orbit phase is a pure function of wall-clock time (Wahj/SpaceBackground.swift),
                // not reset per launch, so the gap between the drawn star's fixed landing point and
                // wherever the real orbit happens to be varies launch to launch — a fade can't close
                // a gap of unknown size, and only made the handoff read as a visible blink. An
                // instant swap at full brightness reads as a clean cut instead.
                StarOrbit {
                    if LaunchIntroCoordinator.shared.najimaHandoffReady {
                        AnimatedStar(
                            imageName: "starCharacter",
                            size: 183
                        )
                    }
                }
                // نفس المكان بالعربي والإنجليزي (ما تنعكس مع اتجاه اللغة)
                .environment(\.layoutDirection, .leftToRight)

                Spacer()
                    .frame(height: 50)

                // Fixed heights: Arabic and English text have different heights,
                // so the star above stays in the same place in both languages.
                Text("وهج")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(
                        AppTheme.text
                    )
                    .frame(height: 52)

                Text("عاداتك اليومية تضوي نجمتك، نجمة بعد نجمة")
                    .font(.system(size: 14))
                    .foregroundStyle(secondaryText)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(height: 40, alignment: .top)
                    .padding(.top, 12)

                VStack(spacing: 14) {
                    // زر Apple الأصلي بدون تعديل على شكله، حسب إرشادات Apple:
                    // أسود على الخلفية الفاتحة، وأبيض على الداكنة.
                    AppleSignInButton { result in
                        signInWithApple(result)
                    }

                    // زر Google الرسمي: نفس مبدأ زر Apple، كل مزوّد بشكله المعتمد.
                    WahjGoogleSignInButton { result in
                        signInWithGoogle(result)
                    }

                    // بدون حساب: العادات تنحفظ على هذا الجهاز فقط
                    Button {
                        AppIdentity.continueWithoutAccount()
                    } label: {
                        Text("المتابعة بدون حساب")
                    }
                    .buttonStyle(GlassCapsuleButtonStyle())
                }
                .padding(.top, 48)

                // أبل وقوقل حسابان منفصلان تمامًا، حتى لو كانا لنفس الشخص: لكل واحد بياناته
                // الخاصة، وما يتدمجان أبدًا. الجملة مكتوبة بصيغة محايدة (بدون تذكير/تأنيث)
                // لأنها تظهر قبل ما يُعرف جنس المستخدم.
                Text("عاداتك ونقاطك ترجع بنفس طريقة تسجيل الدخول")
                    .font(.system(size: 12))
                    .foregroundStyle(secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 14)
                    .padding(.horizontal, 20)

                Spacer()

                Text("بالمتابعة توافق على الشروط والخصوصية")
                    .font(.system(size: 11))
                    .foregroundStyle(secondaryText)
                    .frame(height: 16)
                    .padding(.bottom, 30)
            }
            .padding(.horizontal, 24)

            // اختيار اللغة من البداية: العربي مختار افتراضيًا
            VStack {
                languagePicker
                    .padding(.top, 8)
                Spacer()
            }
        }
        .alert("انحذف حسابك", isPresented: $accountJustDeleted) {
            Button("تمام", role: .cancel) {}
        } message: {
            Text("انحذف حسابك وبياناته نهائيًا. إذا سجّلت دخولك بأبل أو قوقل، تقدر توقف ارتباط وهج من إعدادات حسابك هناك.")
        }
        .alert("ما قدرنا ندخّلك", isPresented: Binding(
            get: { appleError != nil },
            set: { if !$0 { appleError = nil } }
        )) {
            Button("تمام", role: .cancel) {}
        } message: {
            Text(appleError ?? "")
        }
        .alert("ما قدرنا ندخّلك", isPresented: Binding(
            get: { googleError != nil },
            set: { if !$0 { googleError = nil } }
        )) {
            Button("تمام", role: .cancel) {}
        } message: {
            Text(googleError ?? "")
        }
    }

    // كبسولة صغيرة بألوان وهج: العربية | English
    private var languagePicker: some View {
        HStack(spacing: 4) {
            // Same order in both languages (English left, العربية right); switching only
            // moves the selection, never the options.
            ForEach([AppLanguage.english, AppLanguage.arabic]) { option in
                Button {
                    guard option != language else { return }
                    AppLanguage.select(option)
                } label: {
                    Text(option.nativeName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(language == option ? AppTheme.background : AppTheme.text)
                        .padding(.horizontal, 16)
                        .frame(height: 34)
                        .background(language == option ? AppTheme.accent : .clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(language == option ? .isSelected : [])
            }
        }
        .padding(4)
        .background(AppTheme.surface.opacity(0.8), in: Capsule())
        .overlay(Capsule().stroke(AppTheme.border, lineWidth: 1))
        .environment(\.layoutDirection, .leftToRight)
        .animation(.easeInOut(duration: 0.2), value: language)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("اللغة")
    }

    // Sign in with Apple: Apple's stable user identifier for this Apple ID becomes the
    // Wahj account. Apple shares the name only the first time; it fills an empty name.
    // Apple shares the email (real or a private relay address) only the first authorization
    // too, never on later ones — Wahj never reads it out, only requests the scope so Apple's
    // native Share/Hide My Email choice appears (AppleSignInButton.configure).
    private func signInWithApple(_ result: Result<(authorization: ASAuthorization, rawNonce: String), Error>) {
        switch result {
        case .failure(let error):
            // إذا المستخدم قفل النافذة بنفسه ما نعرض خطأ
            if (error as? ASAuthorizationError)?.code == .canceled { return }
            // Diagnostic only (2027-01-01): the message below stays the same generic retry prompt
            // regardless of cause — Apple's own system sheet already shows its own (sometimes
            // network-flavored) error first for transient failures talking to Apple's ID servers,
            // which Wahj can't see or change. This just records which ASAuthorizationError.Code
            // actually came back, so a real pattern (vs. one-off transient failures) would show up
            // in the log instead of being indistinguishable from every other failure.
            if let code = (error as? ASAuthorizationError)?.code {
                journeyTrace("Apple sign-in failed: ASAuthorizationError.Code \(code.rawValue)")
            } else {
                journeyTrace("Apple sign-in failed: \(error)")
            }
            appleError = String(localized: "صار خطأ مع Apple، نحاول مرة ثانية؟")

        case .success(let (authorization, rawNonce)):
            guard let apple = authorization.credential as? ASAuthorizationAppleIDCredential else {
                appleError = String(localized: "صار خطأ مع Apple، نحاول مرة ثانية؟")
                return
            }
            let owner = AppIdentity.owner(forAppleUser: apple.user)
            let defaults = HabitStore.accountDefaults(for: owner)
            if let name = apple.fullName?.givenName, !name.isEmpty,
               (defaults.string(forKey: "displayName") ?? "").isEmpty {
                defaults.set(name, forKey: "displayName")
            }
            AppIdentity.signIn(appleUserID: apple.user)

            // Phase 1 (2026-12-27): additionally exchanges the same credential for a Firebase
            // session, for shared journeys later. Never blocks or affects the sign-in above —
            // a failure here (Firebase not configured yet, offline) is only logged.
            if let tokenData = apple.identityToken, let idToken = String(data: tokenData, encoding: .utf8) {
                Task {
                    do {
                        _ = try await FirebaseIdentity.signIn(appleIDToken: idToken, rawNonce: rawNonce)
                        // Phase 3: Friends was waiting on this (FriendsAccountCheck's own retry
                        // would also catch it within ~15s; this just makes first sign-in instant).
                        await friendsAccountCheck.check()
                    } catch {
                        journeyTrace("Firebase Apple exchange skipped: \(error)")
                    }
                }
            }
        }
    }

    // Sign in with Google: Google's own stable user ID becomes the Wahj account — a separate
    // one from any Apple account, even for the same person (AppIdentity.owner(forGoogleUser:)).
    // Google shares the name on every sign-in (not just the first, unlike Apple); it still only
    // fills an empty name, never overwrites one the person already set in Wahj.
    private func signInWithGoogle(_ result: Result<GIDGoogleUser, Error>) {
        switch result {
        case .failure(let error):
            // A user-initiated cancellation is already filtered out before this ever runs
            // (Lamis/GoogleSignInButton.swift's own `gidError.code == .canceled` check, the same
            // device Apple's own handler below uses) — whatever reaches here is a genuine failure.
            // Diagnostic only, same reasoning as the Apple handler: the message stays the same.
            journeyTrace("Google sign-in failed: \(error)")
            googleError = String(localized: "صار خطأ مع Google، نحاول مرة ثانية؟")

        case .success(let user):
            guard let id = user.userID else {
                googleError = String(localized: "صار خطأ مع Google، نحاول مرة ثانية؟")
                return
            }
            let owner = AppIdentity.owner(forGoogleUser: id)
            let defaults = HabitStore.accountDefaults(for: owner)
            if let name = user.profile?.givenName, !name.isEmpty,
               (defaults.string(forKey: "displayName") ?? "").isEmpty {
                defaults.set(name, forKey: "displayName")
            }
            AppIdentity.signIn(googleUserID: id)

            // Phase 1 (2026-12-27): see signInWithApple's own comment — additive only.
            if let idToken = user.idToken?.tokenString {
                let accessToken = user.accessToken.tokenString
                Task {
                    do {
                        _ = try await FirebaseIdentity.signIn(googleIDToken: idToken, accessToken: accessToken)
                        await friendsAccountCheck.check()
                    } catch {
                        journeyTrace("Firebase Google exchange skipped: \(error)")
                    }
                }
            }
        }
    }
}
