<a id="top"></a>

<p align="center">

[![← Home](https://img.shields.io/badge/%E2%86%90_Home-33203F?style=for-the-badge)](../../README.md) [![← Phase 6](https://img.shields.io/badge/%E2%86%90_Phase_6-5A3670?style=for-the-badge)](../Phase%206/README.md)

</p>

# Phase 7 — Update 2 & Wahj Pro (Roadmap)

> **This is a planning document only.** Nothing in this phase is implemented, scheduled, or approved for work. It records the intended scope of a future Update 2 and a future Wahj Pro subscription so the decisions aren't lost, and so future work can be checked against them. **Do not implement StoreKit, subscriptions, paywalls, premium restrictions, or Firebase changes from this document** — that requires its own explicit approval, separate from writing this page.
>
> Recorded 31 December 2026, alongside [Phase 6 — Update 1](../Phase%206/README.md), which must ship first.

## Planned Free experience

- Core personal habits and My Sky.
- Friends/shared journeys remain free.
- Two active shared journeys per user.
- Three members per shared journey.
- Two streak restores per month.
- Light and dark appearance modes.
- One small and one rectangular widget.
- Themes remain free.

## Planned Pro experience

- All additional widget types.
- Shared-journey widget.
- Five streak restores per month.
- More than two active shared journeys.
- Premium app icons.

**Important distinction:** shared journeys themselves stay free for everyone. Only the *shared-journey widget* is a Pro feature — starting a habit with friends is never paywalled.

## Planned pricing

| Plan | Price |
|---|---|
| Monthly | SAR 14.99 |
| Yearly | SAR 119.99 |

## Verify against the actual code before implementing anything above

This roadmap was written from product intent, not from the current codebase, and `app-store`'s code is moving fast (see [Phase 6](../Phase%206/README.md)). Two things already found while documenting Phase 6 affect these assumptions and must be re-checked when this phase is actually picked up:

- **Streak restores are already being changed to 2/month in Update 1's in-progress work** (`Lamis/MissedHabitView.swift`, `Lamis/StreakCard.swift` — see Phase 6). If that ships before Phase 7 starts, "two streak restores per month" is already the Free baseline, not new work — only the Pro tier's "five per month" and the actual limit-enforcement/entitlement-gating logic would be new.
- **Update 1's in-progress widget work already adds a `.systemMedium` family** alongside `.systemSmall` (see Phase 6), which may already satisfy "one small and one rectangular widget" for Free before Phase 7 begins — re-check what's actually shipped, not what's planned here, before scoping widget-restriction work.
- **No shared-journey count limit, member-count enforcement tied to a subscription, or streak-restore monthly cap tied to a subscription exists in the code today** — the current three-member-per-journey limit (`Lamis/JourneyCapacity.swift`, mentioned in project memory) is a flat app-level rule, not a Free/Pro split. Confirm this is still accurate before assuming any limit "already" distinguishes Free from Pro.
- **No StoreKit integration, no App Store Connect subscription products, and no entitlement/paywall code exist in the repository today.** Every item in the list below starts from zero.

## Future implementation work to document (not to build yet)

Each of these is a distinct, non-trivial piece of future work. None should be started without its own approval, and each needs its own scoping pass against the code at the time, not just this list:

1. **StoreKit subscription integration** — product setup, `Transaction` listening, purchase flow plumbing.
2. **Pro paywall and subscription purchase flow** — UI, upsell points, purchase/restore UX.
3. **Subscription entitlement checks and restoration** — a single source of truth for "is this user Pro right now," used everywhere a limit applies; `Transaction.currentEntitlements` / restore flow.
4. **Free and Pro feature restrictions** — the actual gating logic for each limit below, not just the UI that shows them.
5. **Widget access based on subscription status** — which widget families/configurations are selectable depending on entitlement; must account for whatever Phase 6's widget work has actually shipped by then.
6. **Streak restore limits** — enforcing 2/month (Free) vs. 5/month (Pro) in the restore logic itself, not just in copy.
7. **Active shared-journey limits** — enforcing 2 (Free) vs. more-than-2 (Pro) active journeys, **and a safe, non-destructive plan for existing users who already exceed the Free limit when this ships** (e.g. grandfathering existing journeys rather than force-ending them).
8. **Premium app icons** — Pro-only icon set and the picker/entitlement check gating it.
9. **Subscription testing, App Store Connect configuration, and release preparation** — StoreKit Testing configuration, sandbox testing, subscription group/pricing setup in App Store Connect, App Review notes for a paid feature.

## Scope boundary

Phase 7 exists to make sure Update 2 / Pro work has a clear, written starting point — it is explicitly **not** authorization to start any of the above. Work on this phase only begins when you say so, starting from a fresh check of what Phase 6 actually shipped.

<p align="right"><a href="#top">↑ Back to top</a></p>

---

<p align="center">

[![← Home](https://img.shields.io/badge/%E2%86%90_Home-33203F?style=for-the-badge)](../../README.md) [![← Phase 6](https://img.shields.io/badge/%E2%86%90_Phase_6-5A3670?style=for-the-badge)](../Phase%206/README.md)

</p>
