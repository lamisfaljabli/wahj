<a id="top"></a>

<p align="center">

[![← Home](https://img.shields.io/badge/%E2%86%90_Home-33203F?style=for-the-badge)](../../README.md) [![← Phase 0](https://img.shields.io/badge/%E2%86%90_Phase_0-5A3670?style=for-the-badge)](../Phase%200/README.md) [![Phase 2: Invite hosting and privacy policy →](https://img.shields.io/badge/Phase_2%3A_Invite_hosting_and_privacy_policy_%E2%86%92-744793?style=for-the-badge)](../Phase%202/README.md)

</p>

# Phase 1: Backend and account reliability

| | |
|---|---|
| **Goal** | Everything the account needs before release |
| **Dates** | Migration finished 30 Nov 2026 · Phase closed 10 Dec 2026 |
| **Status** | Closed |
| **Outcome** | Accounts can be deleted safely, with Sign in with Apple revoked on a server |

| # | On this page |
|:-:|---|
| 1 | [Highlights](#highlights) |
| 2 | [Left open](#left-open) |
| 3 | [Full record](#full-record) |

## Highlights

- Moved Wahj from Firebase to Apple's platform: SwiftData, private iCloud sync, Sign in with Apple, and Friends on CloudKit. Firebase was removed from the app on 30 Nov 2026.
- Built a Netlify serverless function that revokes Sign in with Apple when someone deletes their account, so deletion revokes Apple access first.
- The function never stores secrets in the code: it reads them from environment variables, only accepts allowed app IDs, and keeps tokens out of logs and error messages.
- Fixed account restore, including first launch on a new iPhone and keeping a theme chosen during restore.
- Verified with 175 app tests, 11 backend tests (with Apple's servers mocked) and a Release build check.

<p align="right"><a href="#top">↑ Back to top</a></p>

## Left open

- Friends with two Apple Accounts was **not verified**: no second usable Apple Account was available.

<p align="right"><a href="#top">↑ Back to top</a></p>

## Full record

*This record is kept as it was written in the project README in December 2026. Statuses and numbers are from that time.*

<details>
<summary><b>Migration (Firebase to Apple): phase summary</b></summary>

| | |
|---|---|
| **Purpose** | Move data, identity and Friends to Apple's platform |
| **Completed** | SwiftData, private iCloud sync, Sign in with Apple, Friends on CloudKit, encouragement; Firebase removed from the app (2026-11-30). iCloud sync checked on an iPhone |
| **Remaining** | Friends with two Apple Accounts (see Phase 1) |
| **Status** | Completed with Deferred Validation |
| **Dependencies / blockers** | A second Apple Account |

</details>

<details>
<summary><b>Phase 1: phase summary</b></summary>

| | |
|---|---|
| **Purpose** | Everything the account needs before release |
| **Completed** | Sign in with Apple revocation (Netlify function, deployed and checked); account deletion revokes first; restore keeps a theme chosen during restore (T4); first-launch restore (T3, T3b, T5); 175 app tests and 11 backend tests; Release build check |
| **Remaining** | Friends two-account test: **NOT VERIFIED** (no second usable Apple Account available) |
| **Status** | **CLOSED** (2026-12-10) |
| **Dependencies / blockers** | A second Apple Account, for the deferred test only |

</details>

<details>
<summary><b>Backend work: Apple token revocation</b></summary>

The purpose of `phase1/apple-token-revocation` is to implement and locally test the server-side Apple Sign in token-revocation workflow needed by account deletion. Lamis develops it herself; no other contributor is involved.

The backend:

- Is a Netlify serverless function that receives the fresh Apple authorization code and the app's client ID:

  <details><summary>Details</summary>

  `POST /.netlify/functions/revoke-apple` with `{"authorizationCode": "...", "clientID": "..."}` (the contract the app already uses in `Lamis/AppleTokenRevocation.swift`; only a 200 means revoked).

  </details>

- Generates the Apple client-secret JWT (ES256) and makes Apple's token exchange and revocation requests.
- Validates input and allowed client IDs.
- Handles Apple/API errors safely without exposing tokens, private keys, authorization codes, or other secrets in logs or responses.
- Has automated tests using mocked network responses.
- Documents the required environment variable names and setup steps without real secret values (`netlify/README.md`).

The backend implementation is expected to use these environment variable names:

- `APPLE_TEAM_ID`
- `APPLE_KEY_ID`
- `APPLE_PRIVATE_KEY`
- `APPLE_CLIENT_IDS`

The allowed client IDs must be checked against an explicit `APPLE_CLIENT_IDS` allowlist. Do not hardcode private credentials or commit secret values.

#### Invite site (Phase 2, closed 2026-12-10)

- `netlify/site/` is the invite site on `wahj-app.netlify.app`:

  <details><summary>Details</summary>

  `/i/CODE` invite page with a fallback for people without Wahj, and `/.well-known/apple-app-site-association` for Universal Links (main and `.dev` app). `netlify.toml` configures it alongside the revocation function.

  </details>

- The app shares `https://wahj-app.netlify.app/i/CODE` (`InviteCode.webHost`) and still accepts the old GitHub Pages links.

  <details><summary>Details</summary>

  `invite-site/` holds the retired GitHub Pages invite files; that old host is no longer published and is no longer accepted by the app. Current invites use `wahj.link`.

  </details>

- The privacy policy draft is `netlify/drafts/privacy.html`. It isn't published until Lamis approves its text.
- Same rules as the function: deploy only with the Netlify CLI and Lamis's approval; record the previous deploy ID for rollback.

#### Backend safety rules

- Keep backend changes on `phase1/apple-token-revocation`; it is merged into `app-store` only with Lamis's explicit approval.
- Never put the Apple private key, other credentials or secret values in the repository or a chat. Lamis creates the key in her Apple Developer account and enters the values in Netlify's settings herself.
- Deploy the function, change Netlify site settings, or perform a real Apple account revocation only with Lamis's explicit approval.
- Don't change CloudKit schemas, containers, entitlements or bundle identifiers as part of backend work, and don't delete Firebase resources or user data.

#### Backend testing requirements

- Use Node.js 22 LTS and Node's built-in test runner where practical.
- Tests must mock network requests; they must not revoke a real Apple account.
- Test valid and invalid input, client ID allowlisting, missing environment variables, JWT claims/signature behavior, token exchange and revocation request order, refresh-token and access-token handling, Apple error responses, and secret redaction.
- Run the complete backend test suite locally and report the exact command and result.
- State clearly that mocked tests do not prove a successful live Apple integration.
- Do not claim the function is deployed or production-verified.

</details>

<p align="right"><a href="#top">↑ Back to top</a></p>

---

<p align="center">

[![← Home](https://img.shields.io/badge/%E2%86%90_Home-33203F?style=for-the-badge)](../../README.md) [![← Phase 0](https://img.shields.io/badge/%E2%86%90_Phase_0-5A3670?style=for-the-badge)](../Phase%200/README.md) [![Phase 2: Invite hosting and privacy policy →](https://img.shields.io/badge/Phase_2%3A_Invite_hosting_and_privacy_policy_%E2%86%92-744793?style=for-the-badge)](../Phase%202/README.md)

</p>
