<a id="top"></a>

<p align="center">

[![← Home](https://img.shields.io/badge/%E2%86%90_Home-33203F?style=for-the-badge)](../../README.md) [![← Phase 1](https://img.shields.io/badge/%E2%86%90_Phase_1-5A3670?style=for-the-badge)](../Phase%201/README.md) [![Phase 3: UX and first-use experience →](https://img.shields.io/badge/Phase_3%3A_UX_and_first--use_experience_%E2%86%92-744793?style=for-the-badge)](../Phase%203/README.md)

</p>

# Phase 2: Invite hosting and privacy policy

| | |
|---|---|
| **Goal** | Invite pages with a fallback for people without Wahj, Universal Links, and a privacy policy draft |
| **Dates** | Closed 10 Dec 2026 |
| **Status** | Closed |
| **Outcome** | Invite links open Wahj directly, or a fallback page for people without the app |

| # | On this page |
|:-:|---|
| 1 | [Highlights](#highlights) |
| 2 | [Left open](#left-open) |
| 3 | [Full record](#full-record) |

## Highlights

- Launched the invite site on Netlify: each invite link opens Wahj directly, or a fallback page for people who don't have the app yet.
- Set up Universal Links with Apple's association file for both the main and the development app, plus strict security headers.
- Deployed with the Netlify CLI and recorded the previous deploy, so it could be rolled back in one step.
- Verified with 15 of 15 backend and site tests, 176 of 176 app tests, live checks of every page, and two device checks: a link in Notes opened the app, and in Safari it showed the fallback page.
- Prepared the privacy policy draft.

<p align="right"><a href="#top">↑ Back to top</a></p>

## Left open

- The release app opening a Netlify link needed a new build to verify.
- Publishing the privacy policy after Lamis's review.

<p align="right"><a href="#top">↑ Back to top</a></p>

## Full record

*This record is kept as it was written in the project README in December 2026. Statuses and numbers are from that time.*

<details>
<summary><b>Phase summary</b></summary>

| | |
|---|---|
| **Purpose** | Invite pages with a fallback for people without Wahj, the AASA file and Universal Links on the Netlify domain (no paid domain), plus preparing the privacy policy |
| **Completed** | Invite site live on `wahj-app.netlify.app`; app shares links there and still opened the old GitHub Pages links at the time; both device checks passed; privacy policy draft prepared (not published) |
| **Remaining** | Publish the privacy policy after Lamis reviews it (and adds the contact email) |
| **Status** | **CLOSED** (2026-12-10) |
| **Dependencies / blockers** | Lamis's review of the policy text |

</details>

<details>
<summary><b>Phase 2 record</b></summary>

*Closed 2026-12-10.*

- **Site:** `netlify/site/`
  - `/i/CODE` serves the invite page with HTTP 200 (GitHub Pages returned 404 for it)
  - the AASA file lists `com.Lamis-AlJabli.wahj` and `.dev` for `/i/*`
  - a not-found page
  - security headers: strict content security policy, `no-referrer`, `noindex` on invites
  - configured in `netlify.toml`; the revocation function is unchanged
- **App:**
  - `InviteCode.webHost` is now `wahj-app.netlify.app`; the old GitHub Pages links were still accepted at the time
  - `Wahj.entitlements` lists both domains
- **Deploy:** Netlify CLI, deploy `6b19df55f16f39a5963cf599` (its files match commit `dccdd69`). Apple's AASA CDN serves the new file.
- **Rollback:**
  - publish the previous deploy `6b198d147ac262e5b14eb974` in Netlify (Deploys, then Publish deploy)
  - the app change is one host string plus one entitlement line
  - the GitHub Pages site (`invite-site/`) was not touched, so old links keep working
- **Tests:** backend and site 15/15. App: 176/176 on the iPhone 17 simulator, including the new Netlify host test.
- **Live checks** (no Apple contact), all PASS:
  - AASA (200, JSON, both apps)
  - invite page (200, headers)
  - bad code (not-found message)
  - unknown page (404)
  - function GET (405) and empty POST (400)
  - Apple CDN copy of the AASA
- **Device checks:** PASS, tapping the link in Notes opens the dev app; PASS, the link in Safari shows the fallback page.
- **Not verified:**
  - the main (release) app opening a Netlify link: needs a new build, since TestFlight Build 8 still shares GitHub Pages links
  - an old GitHub Pages link opening the new build: the dev app isn't in that site's AASA

</details>

<details>
<summary><b>Invite site notes</b></summary>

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

### Backend safety rules

- Keep backend changes on `phase1/apple-token-revocation`; it is merged into `app-store` only with Lamis's explicit approval.
- Never put the Apple private key, other credentials or secret values in the repository or a chat. Lamis creates the key in her Apple Developer account and enters the values in Netlify's settings herself.
- Deploy the function, change Netlify site settings, or perform a real Apple account revocation only with Lamis's explicit approval.
- Don't change CloudKit schemas, containers, entitlements or bundle identifiers as part of backend work, and don't delete Firebase resources or user data.

### Backend testing requirements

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

[![← Home](https://img.shields.io/badge/%E2%86%90_Home-33203F?style=for-the-badge)](../../README.md) [![← Phase 1](https://img.shields.io/badge/%E2%86%90_Phase_1-5A3670?style=for-the-badge)](../Phase%201/README.md) [![Phase 3: UX and first-use experience →](https://img.shields.io/badge/Phase_3%3A_UX_and_first--use_experience_%E2%86%92-744793?style=for-the-badge)](../Phase%203/README.md)

</p>
