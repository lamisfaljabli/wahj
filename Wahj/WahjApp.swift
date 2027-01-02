import SwiftUI
import UIKit
import GoogleSignIn

class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions:
            [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Lets iCloud wake the app (silently) when friends' progress or encouragement changes.
        application.registerForRemoteNotifications()
        return true
    }

    // Friends moved from CloudKit to Firestore (Phase 2/3, 2026-12-27): there's no more silent
    // iCloud push to wake Wahj for friends' changes or encouragement — Firestore's free Spark plan
    // has no server trigger for that without Cloud Functions (paid Blaze), which is out of scope.
    // Personal data's own iCloud sync is unaffected: SwiftData handles its pushes separately and
    // never depended on this method returning `.newData`.
    nonisolated func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any]
    ) async -> UIBackgroundFetchResult {
        .noData
    }
}

@main
struct WahjApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self)
    var delegate

    // مصدر بيانات واحد للعادات تستخدمه كل الصفحات.
    @State private var habitStore = HabitStore()
    // الرحلات المشتركة مع الأصدقاء (iCloud) والدعوات اللي وصلت.
    @State private var journeyService = JourneyService()
    @State private var inviteInbox = InviteInbox()
    // فاتح / داكن / حسب الجهاز — من صفحة المظهر في البداية أو الإعدادات.
    @AppStorage("appearance") private var appearance = Appearance.dark
    // لغة وهج نفسها (عربي افتراضيًا، مستقلة عن لغة الجوال). من البداية أو الإعدادات.
    @AppStorage(AppLanguage.storageKey) private var language = AppLanguage.arabic
    // لون وهج: بنفسجي (الأصلي) أو كحلي. من البداية أو الإعدادات.
    @AppStorage(ColorTheme.storageKey) private var colorTheme = ColorTheme.purple

    init() {
        AppLanguage.current.activate()
        // Phase 1 (2026-12-27): was a no-op until the real GoogleService-Info.plist for this
        // bundle ID was added (2026-12-30, project wahj-a5a66) — this now actually configures
        // Firebase on every launch (see FirebaseIdentity.swift).
        FirebaseIdentity.configureIfNeeded()
        // Pays PersonalStore's one-time CloudKit container setup cost here, off the main actor,
        // as early as launch allows — instead of paying it later, synchronously, inside
        // HabitStore.activate() during ContentView's sign-in check, which used to land squarely
        // in the launch intro's first seconds (2026-12-29 fix, see PersonalStore.prewarm()).
        Task.detached(priority: .userInitiated) { PersonalStore.prewarm() }
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                // تغيير اللغة يحدّث التطبيق كله: النصوص والاتجاه (يمين/يسار). The screens
                // are redrawn in the new language with a soft cross-fade; the open tab and
                // Settings are kept (SceneStorage), and the user's data isn't touched.
                ContentView()
                    .environment(\.locale, language.locale)
                    .environment(\.layoutDirection, language.layoutDirection)
                    // The color theme too (only Purple since Phase 4): some views (backgrounds
                    // drawn with shapes or Canvas) don't always re-read colors in place.
                    // Redrawing every screen with a soft cross-fade is reliable; the open tab
                    // and Settings are kept (SceneStorage) and the user's data isn't touched.
                    .id("\(language.rawValue)-\(colorTheme.rawValue)")
                    .transition(.opacity)

                // Launch intro (Step 4, UX audit): a thin, self-contained host — all its
                // state and logic live in Lamis/LaunchIntro.swift. Reads the environment
                // objects already injected below; touches nothing else in this file.
                LaunchIntroHost()
            }
            .animation(.easeInOut(duration: 0.3), value: language)
            .animation(.easeInOut(duration: 0.35), value: colorTheme)
            // The theme trait (Lamis/ColorThemeTrait.swift) for views that resolve colors in place.
            .environment(\.wahjColorTheme, colorTheme)
                .environment(habitStore)
                .environment(journeyService)
                .environment(inviteInbox)
                .preferredColorScheme(appearance.colorScheme)
                .onChange(of: language) { _, newValue in
                    newValue.activate()
                }
                // Chosen on this device just now: the synced profile mustn't put the old value back.
                // (A value the synced profile itself just put here isn't a choice: PersonalStore.)
                .onChange(of: colorTheme) { _, newValue in
                    PersonalStore.recordDeviceChoice(ColorTheme.storageKey, value: newValue.rawValue)
                }
                .onChange(of: appearance) { _, newValue in
                    PersonalStore.recordDeviceChoice("appearance", value: newValue.rawValue)
                }
                // wahj://invite/CODE (والروابط القديمة https://wahj-ad44b.web.app/i/CODE)
                // تنحفظ الدعوة وتفتح بعد تسجيل الدخول والتهيئة. رابط عودة تسجيل الدخول بـ
                // Google يُفحص أولًا؛ أي رابط ثاني يكمل لفحص الدعوة كالمعتاد.
                .onOpenURL { url in
                    if GIDSignIn.sharedInstance.handle(url) { return }
                    if let code = InviteCode.from(url: url) { inviteInbox.receive(code) }
                }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL, let code = InviteCode.from(url: url) {
                        inviteInbox.receive(code)
                    }
                }
        }
    }
}
