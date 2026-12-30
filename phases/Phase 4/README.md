<a id="top"></a>

<p align="center">

[![← Home](https://img.shields.io/badge/%E2%86%90_Home-33203F?style=for-the-badge)](../../README.md) [![← Phase 3](https://img.shields.io/badge/%E2%86%90_Phase_3-5A3670?style=for-the-badge)](../Phase%203/README.md) [![Phase 5: App Store preparation and launch →](https://img.shields.io/badge/Phase_5%3A_App_Store_preparation_and_launch_%E2%86%92-744793?style=for-the-badge)](../Phase%205/README.md)

</p>

# Phase 4: Visual polish and final experience

| | |
|---|---|
| **Goal** | Final visual refinements within the current design direction |
| **Dates** | 11 – 12 Dec 2026 |
| **Status** | Done, checked on Lamis's device (build 1.0 (11)) |
| **Outcome** | One purple theme with a Saudi Khuzama accent, and more natural Arabic throughout |

| # | On this page |
|:-:|---|
| 1 | [Highlights](#highlights) |
| 2 | [Left open](#left-open) |
| 3 | [Full record](#full-record) |

## Highlights

- Replaced the pink accent with Saudi Khuzama (الخزامى), kept the purples, and kept gold for stars and points. Removed the Navy theme, with saved "navy" choices opening in purple.
- Made Najima move along her orbit, and redesigned the missed-day screen with a sad Najima and clouded stars.
- Adjusted Home: a habits-left word beside the streak, a star on each day, and the selected day in Khuzama.
- Reviewed about 30 Arabic texts into everyday Saudi Arabic, and made notifications warmer, using the person's name and gender.
- Added lines to الثريا, and original drawings for المرزم and السماك.
- Hid decorative icons from VoiceOver.

<p align="right"><a href="#top">↑ Back to top</a></p>

## Left open

- The Home redesign is on hold and the guidance restyle was paused, both by Lamis's decision.
- Device checks moved to Phase 5.

<p align="right"><a href="#top">↑ Back to top</a></p>

## Full record

*This record is kept as it was written in the project README in December 2026. Statuses and numbers are from that time.*

<details>
<summary><b>Phase summary</b></summary>

| | |
|---|---|
| **Purpose** | Final visual refinements within the current design direction |
| **Completed** | Implemented (2026-12-11 to 2026-12-12): Navy removed with a safe fallback, pink replaced by Khuzama, Najima moving along her orbit, constellation step indicator, missed-day screen, Home adjustments (Najima's word, day stars, Khuzama selected day), Arabic copy review; final round: warmer morning and evening notifications with the name and gender, الثريا drawn with lines, original drawings for المرزم and السماك |
| **Remaining** | None. Follow-up validation moves to Phase 5 and [Pending Items](https://github.com/Lamisfaljabli/wahj/blob/74132de/README.md#pending-items); Home redesign on hold and guidance identity paused by Lamis's decision ([Phase 4 Plan](#full-record)) |
| **Status** | **DONE** (2026-12-12; build 1.0 (11) checked on Lamis's device) |
| **Dependencies / blockers** | None |

</details>

<details>
<summary><b>Phase 4 plan</b></summary>

*DONE (2026-12-12; implemented 2026-12-11 to 2026-12-12, build 1.0 (11) checked on Lamis's device). Follow-up validation is tracked under Phase 5 and [Pending Items](https://github.com/Lamisfaljabli/wahj/blob/74132de/README.md#pending-items). Within the current design direction (purple foundation, no redesign).*

*Status:*
- *Colours (items 1, 2):* the pink accent is replaced by Saudi Khuzama, the purples stay, gold stays for stars, points and rewards. Values and contrast in [Design and Colors](../../README.md#design). Implemented in the Color Sets; source-checked by a unit test.
- *Najima (item 3):* moves along her orbit wherever she appears inside it: sign-in, onboarding (welcome and name), missed-day screen (built into `StarOrbit`: a small ellipse with the ring's tilt, 14 s, in step with the planet; Reduce Motion keeps her still).
- *Navy removed (item 4):* only Purple is left; a saved or synced "navy" opens in Purple; the look choice is light / dark (Settings) and the original onboarding's own System / Light / Dark cards.
- *Guidance (item 5):* the redesign is paused (Lamis, 2026-12-11: no step-by-step tutorial for adults). At her request the original onboarding is back with one visual change, the constellation step indicator.
- *Home (Lamis's adjustments only):* greeting, constellation card and habit list unchanged; Najima's habits-left word beside the flame streak («باقي لك عادتين» / "2 habits left", today only); a full / half / empty star on each day tile (from that day's habits, display only); the selected day in Khuzama instead of the bright cream.

  <details><summary>Details</summary>

  The Home redesign previews stay on hold and preview-only (not in the repository).

  </details>

- *Missed-day screen:* shared orbit with sad Najima; missed habits as clouded stars instead of a pink list.
- *Arabic copy review:* about 30 strings made natural and consistent (spelling, everyday Saudi instead of formal Arabic, «اختار» and «هذي» throughout, a Friends note that wrongly mentioned studying, the journey-finished alert, notification lines).
- *Accessibility:* decorative icons in the Friends waiting-journey row are hidden from VoiceOver.
- *Device checks:* pending, see [Pending Items](https://github.com/Lamisfaljabli/wahj/blob/74132de/README.md#pending-items).

1. Slightly refine the existing theme so it works better with purple.

   *Also planned for Phase 4 (2026-12-11): the full Arabic copy review in batches, in everyday Saudi Arabic (the approved Sabbah-style voice).*

2. Adjust the pink so it complements the purple instead of competing with it.
3. Improve the home-screen star so it looks integrated with its orbit.
4. **Remove the Navy theme** (decided by Lamis on 2026-12-11; done together with the other theme refinements). A small, contained change:
   - remove the Navy option from theme selection (onboarding and Settings), and the selection path that only exists for it
   - remove the references that become unnecessary: the Navy branch of the color theme (`Lamis/ColorThemeTrait.swift`, `Shared/AppTheme.swift`, `Shared/Theme.swift`) and the `Navy…` color sets in `Wahj/Assets.xcassets`
   - check every other file that mentions Navy (13 app files today, some of them teammates'; their files stay theirs) and the affected tests (`AccountRestorationTests`, `ProfileClockTests`)
   - keep Purple, light and dark, working exactly as they are
   - no migration needed (Wahj isn't published), but a synced profile that still says "navy" must simply open in Purple
5. **Give the guidance a Wahj identity** (added 2026-12-11). Lamis likes the existing guidance (the guided onboarding, the tips and the finishing moment) and wants its structure and usefulness kept.

   <details><summary>Details</summary>

   The problem is only that it doesn't feel like Wahj yet. Restyle it with Wahj's celestial language: stars, constellations and subtle orbital details (for example, tips framed like a small constellation card, the step indicator as a constellation, Najima in her orbit where she appears). Don't remove or rewrite guidance content unless it's necessary, and show it as a preview first, like the other Phase 4 references.

   </details>

</details>

<p align="right"><a href="#top">↑ Back to top</a></p>

---

<p align="center">

[![← Home](https://img.shields.io/badge/%E2%86%90_Home-33203F?style=for-the-badge)](../../README.md) [![← Phase 3](https://img.shields.io/badge/%E2%86%90_Phase_3-5A3670?style=for-the-badge)](../Phase%203/README.md) [![Phase 5: App Store preparation and launch →](https://img.shields.io/badge/Phase_5%3A_App_Store_preparation_and_launch_%E2%86%92-744793?style=for-the-badge)](../Phase%205/README.md)

</p>
