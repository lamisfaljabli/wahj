<a id="top"></a>

<p align="center">

[![← Home](https://img.shields.io/badge/%E2%86%90_Home-33203F?style=for-the-badge)](../../README.md) [![← Phase 4](https://img.shields.io/badge/%E2%86%90_Phase_4-5A3670?style=for-the-badge)](../Phase%204/README.md)  [![Phase 6 →](https://img.shields.io/badge/Phase_6_%E2%86%92-5A3670?style=for-the-badge)](../Phase%206/README.md)

</p>

# Phase 5: App Store preparation and launch

| | |
|---|---|
| **Goal** | Everything App Review needs, and launch preparation |
| **Dates** | From 12 Dec 2026 · submission build 1.0 (12) uploaded 13 Dec 2026 |
| **Status** | Completed: Wahj is published on the App Store |
| **Outcome** | Wahj 1.0 released; the current version is on the [home page](../../README.md) |

| # | On this page |
|:-:|---|
| 1 | [Highlights](#highlights) |
| 2 | [Left open](#left-open) |
| 3 | [Full record](#full-record) |

## Highlights

- Tracked release readiness with two weighted checklists: development progress and App Store readiness.
- Archived, checked and uploaded release builds 1.0 (9) to 1.0 (12) to App Store Connect. 1.0 (12) was the submission build.
- Published the privacy policy at [wahj.link/privacy](https://wahj.link/privacy), with in-app Privacy Policy and Terms, a privacy manifest and export compliance.
- Prepared the store listing: age rating 4+, and App Store screenshots in Arabic and English.
- Final fixes before submission: constellation points now go to the star chosen now, daily morning and evening greetings, and a new app icon.

<p align="right"><a href="#top">↑ Back to top</a></p>

## Left open

- At the time of this record: Friends with two Apple Accounts, a full English device pass, App Privacy answers, the rest of the store listing, and a final device regression on the submission build.

<p align="right"><a href="#top">↑ Back to top</a></p>

## Full record

*This record is kept as it was written in the project README in December 2026. Statuses and numbers are from that time.*

<details>
<summary><b>Phase summary</b></summary>

| | |
|---|---|
| **Purpose** | Everything App Review needs (see [Readiness Checklists](#full-record)) and launch preparation ([Phase 5 Plan](#full-record)) |
| **Completed** | Account deletion, Sign in with Apple and its revocation, Production schema checked once, invite links on the Netlify domain |
| **Remaining** | Next TestFlight build with the follow-up changes (gender-question fix, Friends pending-invite fix, duration selector without + / −, approved in-app legal pages), then targeted device checks; Friends with two Apple Accounts; remaining group feedback and regression checks; publish the web privacy policy; everything else in App Store Readiness; App Store submission |
| **Status** | **In Progress** (since 2026-12-12) |
| **Dependencies / blockers** | The next TestFlight build |

</details>

<details>
<summary><b>Readiness checklists</b></summary>

How it's calculated: each checklist below gives every item a weight (importance and effort, 100 in total). An item counts only when it is **implemented and validated** (tested, and checked on a device where that matters). Implemented-but-unverified, unknown and not-started items count as 0. Update the numbers only when a milestone is genuinely completed.

#### Development Progress (79 of 100)

| Category | Weight | Done | Status | Remaining work |
|---|---:|---:|---|---|
| Habits: create, edit, complete, points, streaks, monthly restore, reminders | 20 | 18 | Done, unit-tested and used daily on TestFlight; times a day now chosen from a wheel (1.0 (11), not yet checked on a device) | Reminder timing rules are provisional (awaiting a decision) |
| Constellations and My Sky (ten constellations) | 10 | 10 | Done, used on device; 1.0 (11) adds lines to الثريا and new drawings for المرزم and السماك | Look at the three drawings on a device |
| Account and data: Sign in with Apple, iCloud sync, restore, deletion and revocation | 20 | 20 | Done, validated in Phase 1 | None |
| Friends: create a journey and invite (one account) | 5 | 5 | Done, checked with one account | None |
| Friends: join, see each other's progress, encouragement (two accounts) | 10 | 0 | **NOT VERIFIED** | Two-account device test |
| Arabic (RTL) | 5 | 5 | Done, used daily | None |
| English (LTR) | 3 | 0 | Implemented; fixes in Phases 3–4 (Settings and Language back button, RTL-safe iCloud note); not fully checked on a device | A full English device pass |
| Language mixing on the missed-day screen | 2 | 0 | Fixed in Phase 3 and unit-tested; redesigned in Phase 4 (shared orbit, clouded stars); device check pending | Device check (next TestFlight build) |
| Themes and appearance: Purple, light and dark | 5 | 4 | Purple only (Navy removed, safe fallback); Khuzama accent (Phase 4); dark mode used daily before the palette change | Light and dark device pass with the Khuzama palette |
| Onboarding and first use | 10 | 10 | Passed on 1.0 (11) (2026-12-12): ذكر / أنثى first step, skip on star selection and the first habit, Home navigation. Fix after the test: Home asked for ذكر / أنثى again after onboarding; fixed, and Lamis confirmed Home no longer asks (2026-12-12); not in build 11 | Check the fix on the next TestFlight build (Phase 5) |
| Settings | 5 | 2 | Four sections with explanations, own back button; Look: System / Light / Dark; Account: name and ذكر / أنثى; About Wahj: intro replay, Contact Us (email with the fixed subject «وهج \| Wahj»), Privacy Policy and Terms of Use pages inside Wahj, version (1.0 (11)) | Device check on 1.0 (11) |
| Invite links and hosting | 5 | 5 | Done: Netlify invite site live; dev app opens links on a device; fallback page checked in Safari (Phase 2) | None |

#### App Store Readiness (56 of 100)

| Category | Weight | Done | Status | Remaining work |
|---|---:|---:|---|---|
| Release build that uploads to App Store Connect | 10 | 10 | Done: TestFlight 1.0 (11) with the final Phases 1–4 round uploaded on 2026-12-12 (1.0 (10) earlier the same day) | None (each later build: archive, export, upload when approved) |
| CloudKit Production schema | 10 | 8 | Checked read-only on 2026-12-06 | Re-check for changes before submission |
| Account deletion with Sign in with Apple revocation (Guideline 5.1.1(v)) | 10 | 10 | Done and checked on a device | None |
| Revocation backend live | 5 | 5 | Done | None |
| Privacy policy: URL, and a link inside the app | 10 | 5 | Live at **https://wahj.link/privacy** (checked 2026-12-13; Arabic, the approved text; support email `wahj.support@gmail.com`, also linked from https://wahj.link). In-app Privacy Policy and Terms (`Lamis/LegalPages.swift`, Arabic and English) are in the release build | English web version of the policy; device check of the in-app pages on the release build |
| Privacy manifest (`PrivacyInfo.xcprivacy`) | 5 | 5 | Done: UserDefaults reason CA92.1, no tracking, no collected data; in build 1.0 (9) | None |
| App Privacy answers in App Store Connect | 5 | 0 | Unknown | Fill in |
| Store listing: name, subtitle, description, keywords, category, age rating, support URL | 10 | 3 | Set in App Store Connect by Lamis (2026-12-13): age-rating questionnaire completed (calculated rating **4+**); Content Rights answered; Apple's standard License Agreement (EULA) selected | Name, subtitle, description, keywords, category, support URL (Arabic and English) |
| App Store screenshots | 10 | 7 | **Prepared and approved, not uploaded** (2026-12-13): 4 Arabic and 4 English screenshots (Home, My Sky, Friends, Choose your star), real app captures in a Khuzama-themed iPhone mockup; dark mode. Exported at 1320 × 2868 (6.9″) and **1206 × 2622** (iPhone with Dynamic Island, medium display), JPEG, RGB, no transparency. Files are kept outside the repository (`~/Desktop/WahjBuilds/app-store-previews/final-1206/ar` and `/en`) | Upload each set to its localization in App Store Connect |
| Export compliance (`ITSAppUsesNonExemptEncryption`) | 2 | 2 | Done: set to `NO` in Info.plist; in build 1.0 (9) | None |
| Final device regression on the release build with Production data | 10 | 3 | Production restore checked on Build 8 (2026-12-06); Phase 1 tests ran on the development build | Full pass on the submission build |
| Friends with two Apple Accounts | 5 | 0 | **NOT VERIFIED** | Two-account test |
| Universal Links on the release domain | 5 | 3 | Netlify site and Apple's CDN serve the AASA for both apps; checked on a device with the dev build | Check with the release app (new build) |
| Notes for App Review | 3 | 0 | Drafted (2026-12-13): access without a demo account, core flow, Friends (iCloud, invite link or code, a second Apple Account to join; only the shared habit and its progress are shared), account deletion | Enter in App Store Connect |

</details>

<details>
<summary><b>TestFlight</b></summary>

*Latest: Wahj **1.0 (12)**, the **version 1.0 App Store submission build**, uploaded 2026-12-13 ("Upload succeeded"; App Store Connect confirmed build 12 and was processing it). Attaching it to version 1.0, submitting for App Review (manual release) and TestFlight testers are done by Lamis in App Store Connect.*

| | |
|---|---|
| Build | Wahj **1.0 (12)**, from commit `c747177` (adds to build 11: gender-question fix, accepted-invite fix, duration selector without + / −, approved legal pages, constellation points fix, daily morning and evening greetings, new app icon), production app `com.Lamis-AlJabli.wahj` |
| Archive | Release, from a clean checkout of `c747177` (minimum iOS **17.0**; no local `.dev` configuration): `~/Desktop/WahjBuilds/Wahj-app-store-c747177.xcarchive` |
| Checked before upload | bundle ID `com.Lamis-AlJabli.wahj`, version 1.0, display name «وهج» (no «وهج Dev»), `ITSAppUsesNonExemptEncryption` false, privacy manifest present, signature valid |
| Upload | 2026-12-13 through Xcode's account (`xcodebuild -exportArchive`, App Store Connect distribution, team 34W2334MUR); "Upload succeeded"; build 12 confirmed in the upload log. Distribution signing: push `production`, iCloud `Production` |
| Tests | Full unit suite on the release source (iOS 17 project): 226 tests, 224 passed. 2 checks in `Phase4VisualTests.habitsLeftWording` failed because the test simulator's Wahj language was English (the Arabic wording then gets Western digits); the app itself always uses one language for both. Not a release blocker |
| Verification | Not yet checked on a device |

*Build 11 (internal testing, 2026-12-12):*

| | |
|---|---|
| Build | Wahj **1.0 (11)**, from commit `30d0c20` (final Phases 1–4 round: ذكر / أنثى and masculine/feminine Arabic, onboarding skips, sign-in opens Home, times-a-day wheel, warmer notifications, constellation drawings, in-app Privacy Policy and Terms, Contact Us email, «» removed), production app `com.Lamis-AlJabli.wahj` |
| Archive | Release, from a clean checkout of `30d0c20` (no local `.dev` configuration or preview files): `~/Desktop/WahjBuilds/Wahj-app-store-30d0c20.xcarchive` |
| Checked before upload | bundle ID `com.Lamis-AlJabli.wahj`, version 1.0, display name «وهج» (no «وهج Dev» anywhere in the app), export compliance `NO`, privacy manifest present, signature valid |
| Upload | 2026-12-12 through Xcode's account (`xcodebuild -exportArchive`, App Store Connect distribution, team 34W2334MUR); result "Upload succeeded"; the upload log confirms build 11 (previous build 10) |
| Warnings | One compiler warning, not new: a main-actor call in `Lamis/LamisView.swift:101`. It doesn't block the build |
| Tests | Not run for this build (Lamis runs tests and device checks). Two test files were updated for the new Settings rows and constellation drawings |
| CloudKit | No new iCloud record types or fields, so the Production schema needs no change. The ذكر / أنثى choice is saved on the iPhone only |
| Verification | Not yet checked on a device: see the device checks in [Pending Items](https://github.com/Lamisfaljabli/wahj/blob/74132de/README.md#pending-items) |

*Previous: 1.0 (10), uploaded 2026-12-12 from `8869136`; 1.0 (9), uploaded 2026-12-11 from `2ca0e93`.*

</details>

<details>
<summary><b>Phase 5 plan</b></summary>

*In progress since Lamis's device test of build 1.0 (11) (2026-12-12). Added 2026-12-11.*

- **Next TestFlight build** with the follow-up changes made after build 11 (none of them is in build 11):

  <details><summary>Details</summary>

  the gender-question fix, the Friends pending-invite fix, the duration selector without + / −, and the approved in-app Privacy Policy and Terms. Then targeted device checks of those changes.

  </details>

- **Follow-up validation** carried over from Phases 3 and 4: Friends with two Apple Accounts (**not verified**), remaining group feedback, Settings, the missed-day screen, light and dark with the Khuzama palette, a full English pass, and a regression pass on the release build.
- **Web privacy policy:** review and publish `netlify/drafts/privacy.html` (not published).
- **Done on 2026-12-13:**
  - **Constellation points fix:** a completion now gives its 5 points to the constellation chosen now, not the one chosen when the habit was created (the chosen star, e.g.

    <details><summary>Details</summary>

    العقرب, had stopped lighting up). Tested across all ten constellations (`WahjTests/StarProgressionTests.swift`).

    </details>

  - **Daily greetings:** good morning at 9:00 and good evening at 8 PM every day, with or without habits; one of each per day; the user's reminders keep priority within iOS's limit (`WahjTests/DailyGreetingTests.swift`).
  - **Release build 1.0 for App Store submission** archived from the final commit and uploaded (see [TestFlight](#full-record)).
  - **New app icon** (approved by Lamis) in the project: `AppIcon` (light, dark and a grayscale tinted version), the Mac sizes, `InviteIcon` (shared with invites) and `docs/app-icon.png`.

    <details><summary>Details</summary>

    Not yet in a TestFlight build. The supplied source was a 748 × 748 JPEG, resampled to the required 1024 × 1024 without other changes; a higher-resolution original export would replace it without any other change.

    </details>

  - **App Store screenshots prepared** (not uploaded), Arabic and English, see [Readiness Checklists](#full-record).
  - **App Store Connect:** age rating 4+, Content Rights, and the standard Apple License Agreement set by Lamis.
- The App Store requirements in [Readiness Checklists](#full-record), then App Store submission.
- Create a Wahj LinkedIn presence as part of launch preparation.
- Google sign-in: **future consideration only**, not to be implemented now.

</details>

<p align="right"><a href="#top">↑ Back to top</a></p>

---

<p align="center">

[![← Home](https://img.shields.io/badge/%E2%86%90_Home-33203F?style=for-the-badge)](../../README.md) [![← Phase 4](https://img.shields.io/badge/%E2%86%90_Phase_4-5A3670?style=for-the-badge)](../Phase%204/README.md)  [![Phase 6 →](https://img.shields.io/badge/Phase_6_%E2%86%92-5A3670?style=for-the-badge)](../Phase%206/README.md)

</p>
