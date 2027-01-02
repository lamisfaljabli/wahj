<a id="top"></a>

<p align="center">

[![← Home](https://img.shields.io/badge/%E2%86%90_Home-33203F?style=for-the-badge)](../../README.md) [![← Phase 2](https://img.shields.io/badge/%E2%86%90_Phase_2-5A3670?style=for-the-badge)](../Phase%202/README.md) [![Phase 4: Visual polish and final experience →](https://img.shields.io/badge/Phase_4%3A_Visual_polish_and_final_experience_%E2%86%92-744793?style=for-the-badge)](../Phase%204/README.md)

</p>

# Phase 3: UX and first-use experience

| | |
|---|---|
| **Goal** | UX audit, first-use experience, personalization and a Settings audit, keeping the visual identity |
| **Dates** | 11 – 12 Dec 2026 |
| **Status** | Done, checked on Lamis's device (build 1.0 (11)) |
| **Outcome** | A clearer first use, App Store privacy requirements met, and team feedback addressed |

| # | On this page |
|:-:|---|
| 1 | [Highlights](#highlights) |
| 2 | [Left open](#left-open) |
| 3 | [Full record](#full-record) |

## Highlights

- Acted on five points of team feedback: adding a habit after unlocking a star became optional, tab changes became smoother, notification wording was improved, and content hidden behind the floating tab bar was fixed (measured in Arabic and English, including the largest text size).
- Met App Store requirements: privacy manifest, export compliance, and a short explanation before iOS asks for notification permission.
- Built a guided onboarding, then, at Lamis's request, brought back the original onboarding with a constellation step indicator, keeping the tips and first-habit suggestions.
- Reorganized Settings into four sections, with in-app Privacy Policy, Terms and a Contact Us email.
- Final round (build 1.0 (11)): a ذكر / أنثى choice with masculine and feminine Arabic, skips during onboarding, and a times-a-day wheel.

<p align="right"><a href="#top">↑ Back to top</a></p>

## Left open

- Remaining device checks moved to Phase 5.

<p align="right"><a href="#top">↑ Back to top</a></p>

## Full record

*This record is kept as it was written in the project README in December 2026. Statuses and numbers are from that time.*

<details>
<summary><b>Phase summary</b></summary>

| | |
|---|---|
| **Purpose** | UX audit, first-use experience, personalization, Settings audit, keeping the visual identity |
| **Completed** | Implemented (2026-12-11 to 2026-12-12): team feedback 1–5 (incl. the floating tab bar fix), Stage A (except the privacy link), the original onboarding restored at Lamis's request with the constellation step indicator, tips and habit ideas, Settings (four sections, own back button), notifications (persistent "Not now"), missed-day screen, English layout fixes. Final round (2026-12-12, build 1.0 (11)): ذكر / أنثى choice with masculine/feminine Arabic, skip on star selection and the first habit, signing in again opens Home, times-a-day wheel, in-app Privacy Policy and Terms, Contact Us email with a fixed subject, decorative «» removed. Last automated run: 217 tests passed (before the final round; not re-run since) |
| **Remaining** | None. Follow-up validation (post-build-11 fixes, remaining device checks) moves to Phase 5 and [Pending Items](https://github.com/Lamisfaljabli/wahj/blob/74132de/README.md#pending-items) |
| **Status** | **DONE** (2026-12-12; build 1.0 (11) checked on Lamis's device) |
| **Dependencies / blockers** | None |

</details>

<details>
<summary><b>Phase 3 plan</b></summary>

*DONE (2026-12-12; implemented 2026-12-11 to 2026-12-12, build 1.0 (11) checked on Lamis's device).

<details><summary>Details</summary>

Follow-up validation is tracked under Phase 5 and [Pending Items](https://github.com/Lamisfaljabli/wahj/blob/74132de/README.md#pending-items). Stage B's guided onboarding and Stage C's finishing moment and intro replay were later stopped at Lamis's request: the original onboarding is back with the constellation step indicator (see [Phase 4 Plan](../Phase%204/README.md#full-record)).*

</details>

#### Team feedback (added 2026-12-11)

1. **Unlocking a new star seems to force adding a habit.** Check the current implementation first; if it's still there, make adding a habit optional. Details in [the issue below](#full-record).
   *Status (2026-12-11): the issue was still present; implemented and unit-tested, device check pending.*
2. **Navigation between pages feels stiff.** Make the transitions smoother.
   *Status (2026-12-11): tab switches now drift about 20 points in the tapped tab's direction while fading (0.15 s, mirrored for English) with one still tab bar in RootView; device check passed (all seven checks).

<details><summary>Details</summary>

Add and Edit Habit open as the native bottom sheet everywhere (close button, swipe-down blocked while there are unsaved changes, with a leave prompt); device check deferred. The onboarding fade is kept as is, since onboarding will be replaced.*

</details>

3. **Notification messages need better wording.**
   *Status (2026-12-11): 9 of 20 texts reworded (Arabic number agreement for points and days, a misspelling, consistent «تضوي», less repetition), with English updated. 2026-12-12: four more lines made natural («مساء الخير» instead of the reply form «مساء النور», «صار لك ٣ أيام تضوي…», «خلص «…» وتضوي جزء جديد من نجمتك», «…مشتاقة لك، ارجع ضويها»). Device check pending.*
4. **Prioritized habits:** either present them differently or give them more points. **Future consideration** (decided 2026-12-11): no new scoring system; points still come only from the completion log, 5 per day.
5. **Content hidden behind the floating tab bar** (added 2026-12-11; a usability fix, not polish). Every scrollable screen needs enough bottom space for every row and control to be reached, especially Settings, Home and Friends.
   *Investigated 2026-12-11 on the iPhone 17 simulator (402×874; the bar spans y 757 to 832):*
   - **Home:** at full scroll the last habit row (744 to 809) is about 52 pt under the bar and can't be tapped (the tap lands on a tab)
   - **My Habits:** the last card (738 to 824) is about 67 pt under the bar; its ⋯ button can't be tapped
   - **Friends** (without iCloud, one page, no scrolling) and **My Star** (no scrolling): bottom controls clear the bar by 9 and 14 pt and work
   - **Settings:** not measured yet (the simulator session ended); it needs the same check
   - **Cause:** on Home and My Habits the scroll content ends at the bar's bottom edge, so nothing reserves the floating bar's height (about 75 pt) at the end of the list, although the bar sits in a `safeAreaInset` in `Lamis/RootView.swift`
   - **Cause found:** a `NavigationStack` (Home, My Habits, Friends, and Settings pushed from Home) doesn't pass the bar's `safeAreaInset` (or `safeAreaPadding`) on to its scroll views
   - *Fixed 2026-12-11 (approved), uncommitted:* `Lamis/RootView.swift` measures the bar and gives the pages' scroll content its height plus 12 pt as a bottom `contentMargins` (none on My Star, which gets the inset directly, or while a pushed screen hides the bar).

     <details><summary>Details</summary>

     Sheets and covers that scroll and open from a page reset it with `.withoutTabBarRoom()` (`Lamis/TabSwitchTransition.swift`, applied in Add/Edit Habit and the intro replay). No teammates' screen files changed.

     </details>

   - *Verified on the simulator (Arabic and English, default and XXXL text):* last row clears the bar by about 43 pt on Home, 28 on My Habits, 42 on Settings, 38 to 41 on Friends (intro page, no iCloud); all tappable.

     <details><summary>Details</summary>

     My Star unchanged (14 pt; at XXXL its card ends about 2 pt above the bar, not covered). Add Habit's bottom gap is normal (42 pt). Tab labels don't clip at XXXL. 208/208 tests.

     </details>

   - *Still to check on the iPhone:* Friends with iCloud (journeys, waiting lists, invite button) at full scroll

#### Deferred device checks (not done; repeat with Lamis's screen recording)

- **First star:** unlocking the next star from My Sky shows "Done" and doesn't require a habit. Couldn't be tested yet, because reaching it needs a completed first star.
- **Add/Edit Habit sheet:**
  1. the sheet's look and the space for the form
  2. swipe down closes when nothing changed
  3. swipe down is blocked with unsaved changes
  4. the close button asks before leaving
  5. the tab bar stays still behind the sheet
- **Notification wording on the device:** shows only when a reminder fires.

#### Stages

- **A, release requirements and quick wins:**
  - privacy manifest (`PrivacyInfo.xcprivacy`): *implemented 2026-12-11, `Wahj/PrivacyInfo.xcprivacy`, in the built app; no tracking, no collected data, UserDefaults reason CA92.1*
  - export compliance (`ITSAppUsesNonExemptEncryption`): *implemented 2026-12-11, `NO` in `Config/Info.plist` (only Apple's standard HTTPS and iCloud encryption)*
  - privacy policy, terms and support links in the app (sign-in screen and Settings)
  - explaining notifications before iOS asks: *implemented 2026-12-11 (`Lamis/NotificationExplanation.swift`).

    <details><summary>Details</summary>

    Nujaima explains, then iOS asks only after "Allow". It appears only when saving a habit with its reminder on, or starting or joining a journey; "Not now" is remembered (changed 2026-12-11, approved, uncommitted): after it, new habits and journeys don't show the explanation again; only turning a habit's reminder on or tapping «الإشعارات» in Settings does (Settings opens the iPhone's notification settings once iOS has asked). Background scheduling and arriving encouragements no longer ask. Unit-tested; device check pending.*

    </details>

  - the missed-day screen fix (language mixing, cut-off names, plural): *implemented 2026-12-11: one name per line, a count-aware title (عادة / عادتين / ٣ عادات / ١١ عادة), and nothing is cut off; unit-tested, visual check pending*
  - an English layout pass
  - **optional habit after unlocking a star** (see [the issue below](#full-record))
  - invite-code fix: *done and committed 2026-12-11 (`Lamis/InviteValidity.swift`, `Shared/SharedJourneys.swift`).

    <details><summary>Details</summary>

    Missing, cancelled or expired codes are refused before any journey data is read; cancelling deletes the public invite; the inviter's refresh removes their own cancelled or expired public invites. Limitation: enforced by the app, not a server. Private-sharing redesign recorded for later. Unit-tested; device check pending.*

    </details>

- **B, guided onboarding:** constellation progress indicator, an interactive "light your first star", first-habit suggestions.
  *2026-12-12, changed by Lamis: the guided onboarding is no longer used; the original onboarding (`OnboardingView` → `WelcomeView` → star screen → Add Habit) is back, with the constellation indicator (`Lamis/OnboardingProgress.swift`) in place of its page dots. The first-habit suggestions stay. `Lamis/GuidedOnboarding.swift` is kept in the project, unused.*
  *Implemented and committed 2026-12-11: the new guided flow `Lamis/GuidedOnboarding.swift` replaces the old onboarding (welcome, theme unchanged, name, light your first star, choose your star, first habit); constellation progress indicator `Lamis/OnboardingProgress.swift`; suggestion chips in Add Habit (`Lamis/HabitSuggestions.swift`).

<details><summary>Details</summary>

The old `OnboardingView` and `WelcomeView` are kept unused (Ghala's files; removing them is Lamis's decision). Unit-tested; device check pending.*

</details>

- **C, discovery:** short tips after onboarding (TipKit), a finishing moment and Replay intro.
  *2026-12-12, changed by Lamis: the finishing moment belonged to the guided onboarding and is no longer used (`Lamis/OnboardingFinish.swift` kept, unused); the first habit ends with the original "Habit saved" message again.

<details><summary>Details</summary>

The two tips stay. The Settings intro replay was first removed with the guided onboarding (in build 1.0 (10)), then restored at Lamis's request on 2026-12-12 for the original intro: Settings → About Wahj → «شوف التعريف مرة ثانية» opens `WelcomeView` in replay mode (Najima's welcome and how stars work, with the constellation indicator; Skip and «تم» return to Settings; no look, name, star or first-habit steps; nothing is reset or saved). Not yet in a TestFlight build.*

</details>

  *Implemented and committed 2026-12-11: finishing moment after the first habit (`Lamis/OnboardingFinish.swift`; later habits keep the saved alert); two tips (`Lamis/WahjTips.swift`), the + button first, then the tab bar after + has been used (never together); "See the intro again" in Settings replays the welcome and first-star steps without changing anything. Unit-tested; device check pending.*
- **D, Settings:** reorganized sections with one-line explanations.
  *Implemented and committed 2026-12-11: four sections with explanations: Look (color and light/dark, unchanged), Account, Notifications and language, About Wahj (replay the intro, contact wahj.support@gmail.com, Terms = Apple's standard licence agreement, version). The privacy policy link waits for the policy's approval and publishing. Unit-tested; device check pending.*
- **Deferred:**
  - value pages before sign-in (#10)
  - masculine/feminine Arabic forms of address (#11)
  - any "takes under a minute" wording, until onboarding duration has been measured

#### Open UX issue: optional habit after unlocking a star

*Implemented and committed 2026-12-11: from My Sky the main button is now "Done" and adding a habit is optional; onboarding still asks for the first habit. Unit tests pass; device check pending.*

*Current behavior:*
- After a constellation is completed, "choose the next star" in `Lujain/MySkyView.swift` opens `Wahj/StarSelectionView.swift` as a sheet.
- Tapping a star selects it right away, but the screen's only main button is "أضف عاداتك" (Add your habits), which opens `AddHabitView`. There's a back button, but nothing says "Continue" or "Done".
- The same screen is used in onboarding, where adding the first habit is required.
- No commit has addressed this, and no test covers this flow (`NewConstellationsTests` covers unlocking only).

*Acceptance criteria:*
- Completing a star unlocks the next one exactly as now (points, rewards and constellation logic unchanged).
- When choosing the next star from My Sky, a clear "Done" or "Continue" action saves the choice and closes the screen without adding a habit.
- Adding a habit stays available as an optional action.
- Onboarding still asks for the first habit.
- Works in Arabic (RTL) and English (LTR).

*Tests:*
- unit tests showing that choosing a star outside onboarding needs no new habit, and that onboarding still requires one
- the existing constellation tests still pass
- a device check of the celebration, choosing the next star, and closing without adding a habit

</details>

<p align="right"><a href="#top">↑ Back to top</a></p>

---

<p align="center">

[![← Home](https://img.shields.io/badge/%E2%86%90_Home-33203F?style=for-the-badge)](../../README.md) [![← Phase 2](https://img.shields.io/badge/%E2%86%90_Phase_2-5A3670?style=for-the-badge)](../Phase%202/README.md) [![Phase 4: Visual polish and final experience →](https://img.shields.io/badge/Phase_4%3A_Visual_polish_and_final_experience_%E2%86%92-744793?style=for-the-badge)](../Phase%204/README.md)

</p>
