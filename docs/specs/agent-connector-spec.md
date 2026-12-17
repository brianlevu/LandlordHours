# Spec: Dormer agent connector (remote MCP server on Google and Apple sign-in)

Date: 2026-12-12 · Status: draft 8, Inbox source line aligned with the Log time v2 r3 contract (see 6.3); draft 7 folded in phase 0 findings, 2026-12-12 (D1 to D7 decided, D8 reversed, D9 to D12 decided by Brian on 2026-12-12; D4 decided by Brian on 2026-12-12: own server, see section 11) · Author: architect agent · Validation: draft 3 reviewed PASS WITH FIXES; draft 5 reviewed PASS WITH FIXES; drafts 6 and 7 are not re-reviewed yet; the phase 0 skeleton and spike claims passed an independent Opus verifier (section 11 item 1)

How to read this spec:
- **[repo]** = checked in this repo today, with the file named.
- **[source: URL]** = an external requirement, read today at that URL.
- **[inferred]** = my reasoning, not checked against a source.
- **[design choice]** = a number or rule this spec proposes. It is not an external fact.
- **[estimate]** = a rough effort guess.

---

## 1. Summary

**Guideline 4.8 is settled by D1 (Brian, 2026-12-12).** An app that uses Google Sign-In for the primary account must also offer an equivalent privacy-focused login [source: https://developer.apple.com/app-store/review/guidelines/]. Google sign-in is built first, Sign in with Apple follows in the same phase, and both ship before the public release. No hard blocker.

1. A small server (`dormer-connect`) holds a provider-neutral Dormer account. A Google identity, an Apple identity or both can point to it. It is an OAuth 2.1 authorization server and a remote MCP server on one domain.
2. The app signs in with Google (basic scopes only) or with Apple. The same two choices appear on the web consent step. The server checks the identity token once and never stores Google or Apple tokens.
3. Agents call three tools: `log_activity`, `check_hours`, `whats_waiting`.
4. `log_activity` never writes a record. The server holds the item until the app collects it into the Inbox, shown with the source line "From Claude" (plus the time on the day it was sent). Pushes and lock-screen notifications carry fixed text only, never item details.
5. Records stay in the user's private iCloud database. The app, not the server, works out the hours. It sends the server a small totals summary for `check_hours`.
6. Duplicates across devices are prevented by reusing the app's own rule: one stable key per item gives one record ID on every device. One additive iCloud field (`sourceText`, added by Log time v2, 6.7) is the only schema change.
7. The server keeps: email (which can be an Apple private-relay address), Google or Apple ID, device push tokens, connections, items not yet confirmed, one totals summary. Delete account removes all of it.
8. Hosting pick: Railway, Node + TypeScript + Express, PostgreSQL. Gmail and Calendar scopes are a later phase and do not block this.
9. Rough effort: about 40 to 52 agent-days across phases 0 to 3 [estimate], including the directory listings and the phase 0 findings (section 11, item 10).
10. Log time v2 runs in parallel as its own track. The connector reuses its parser and Inbox path (6.7).

---

## 2. Architecture diagram

```mermaid
flowchart LR
  subgraph Agents["Outside agents"]
    C[Claude]
    G[ChatGPT]
    O[Other MCP clients]
  end

  subgraph Server["dormer-connect (Railway, Express, PostgreSQL)"]
    AS["OAuth 2.1 authorization server\n/.well-known, /oauth/*"]
    MCP["MCP endpoint\nPOST /mcp (Streamable HTTP)"]
    API["App API\n/v1/app/*"]
    DB[("PostgreSQL\naccounts, devices, grants,\nagent_entries, summaries")]
    AS --- DB
    MCP --- DB
    API --- DB
  end

  GOOG["Google or Apple\n(sign-in only: ID, email)"]
  APNS["Apple Push (fixed text, no item content)"]

  subgraph Device["Each iPhone / iPad (later: Android)"]
    APP["Dormer app"]
    INBOX["Inbox (local SuggestionStore)"]
    ENG["TaxQualificationEngine\n(hours maths, on device)"]
    APP --- INBOX
    APP --- ENG
  end

  CK[("User's private iCloud database\nTimeEntry, Property, ...")]

  C & G & O -- "1. OAuth (PKCE) then tool calls" --> MCP
  C & G & O -. "sign-in + consent in browser" .-> AS
  AS -. "web sign-in" .-> GOOG
  APP -- "identity token, once" --> API
  APP -. "native sign-in" .-> GOOG
  MCP -- "new item" --> APNS --> APP
  APP -- "2. collect items, report confirm/dismiss" --> API
  APP -- "3. push totals summary" --> API
  INBOX -- "user confirms" --> CK
  CK -- "sync" --> APP
```

The server never talks to iCloud. The only path from an agent to a record goes through the user's tap in the Inbox.

---

## 3. Identity: Google sign-in, then Sign in with Apple

### 3.1 Current state

- There is no account and no server. iCloud is the identity since 2.2. `Sources/Services/Identity/IdentityCoordinator.swift` shows iCloud status states only. `Sources/Views/DeleteAllDataView.swift` line 29 says Sign in with Apple was removed. [repo]
- Records sync to one private CloudKit zone, `LandlordHoursZone`, in container `iCloud.com.openclaw.landlordhours`. Record types are `Property`, `TimeEntry`, `CustomCategory`, goal settings and tax profile. `Sources/Services/CloudKitSyncService.swift` lines 98, 819, 875, 935; `Sources/Services/Identity/ZoneSnapshot.swift` line 121. [repo]
- A household record carries a shared `appUserId` that every device on the iCloud account adopts. `Sources/Services/Identity/ZoneSnapshot.swift` lines 109 and 184. [repo]
- There is no Google SDK or Google OAuth code. The only "google" hit in `Sources/` is a calendar-signal classifier. Google calendars reach the app through EventKit. `Sources/Services/CalendarImportService.swift`. [repo]
- A `gmail` suggestion kind and a `capture-gmail` flag exist as stubs, off by default. `Sources/Models/Suggestion.swift` line 93; `Sources/Services/Capture/CaptureFlags.swift`. [repo]

### 3.2 Principles

1. **Sign-in is optional.** The app keeps working with no account. Only the connector needs one. This also meets guideline 5.1.1(v), which says apps without significant account features must work without a login [source: https://developer.apple.com/app-store/review/guidelines/].
2. **Sign-in proves who you are. It is not data access.** Google scopes are `openid email profile` only. No Gmail, no Calendar. Apple gives an ID and an email, which may be a private-relay address.
3. **The account is provider-neutral on the server.** One `accounts` row, with identities in a separate table. Google is built first and Apple second, in the same phase (D1, decided 2026-12-12). Both work in the app and on the web consent step, and both ship before the public release. The same shape leaves room for Android.
4. **The server never stores Google or Apple tokens.** It reads the identity token once and keeps only the `sub` and the email. Guideline 5.1.1(v) forbids storing social-network tokens off the device [source: https://developer.apple.com/app-store/review/guidelines/]. Google sign-in may not count as a "social network", but we follow the stricter reading. [inferred]

### 3.3 App side

- Use Google's official `GoogleSignIn-iOS` Swift package. It needs an iOS OAuth client ID and its reversed-client-ID URL scheme in `Info.plist`. [source: https://developers.google.com/identity/sign-in/ios/start-integrating, read in phase 0]
- Flow:
  1. The user taps Connect in Settings (section 6.4). The app shows what the server will hold, then opens Google sign-in.
  2. The app sends the Google ID token, a nonce, a device ID and the record-set ID to `POST /v1/auth/google`.
  3. The server returns a Dormer device session: a 1-hour access token and a rotating refresh token [design choice]. The app stores both in the Keychain, not in `UserDefaults`.
  4. The app registers its push token with the server. `Sources/App/AppDelegate.swift` line 11 already calls `registerForRemoteNotifications()`. [repo]
- **Record-set ID.** The app sends `record_set_id` = a version-5 UUID of the household `appUserId`. The raw `appUserId` can be an old `email-<address>` value (`docs/signin-replacement-spec.md`), so it is hashed before it leaves the phone. [repo for the legacy ID format; design choice for the hash]
  - The first device binds the account to its record set.
  - A device with a different record set gets `409 different_records`. The app says the Google account is already connected to other Dormer records and offers Cancel. This stops one agent item landing in two iCloud accounts.
  - With iCloud off, the ID is a local UUID and the account works on that one device.
  - **Rebind.** A device that signed in with iCloud off gets a new record-set ID when iCloud comes on. So the app may call `POST /v1/app/record-set/rebind` with the old and new IDs. The server allows it only while the account's current record set has exactly one device, and that device is the caller. Otherwise it answers `409 different_records`. On a rebind the server drops the stored totals summary and waits for a fresh push.
- **Push capability.** The App ID (`FHMM5QB4KN`, `com.openclaw.landlordhours`, team `G68NLC3DA3`) already has `PUSH_NOTIFICATIONS` and `APPLE_ID_AUTH`. [observed in phase 0: `asc bundle-ids capabilities list`; evidence: `docs/specs/agent-connector-phase0-brian-steps.md`] Only `LandlordHours.entitlements` lacks `aps-environment` and the Sign in with Apple entitlement. [repo] Phase 1 adds both to the entitlements file. Signing is Automatic and builds pass `-allowProvisioningUpdates`, so the managed profiles regenerate on their own. [repo: `project.yml`, `fastlane/Fastfile`; inferred that Xcode regenerates the profile when the entitlement appears] No manual provisioning profiles are made. (`U6UK26UGZD` is a distribution certificate ID, not the team.)
- **Sign out on this device** drops the device session and its push token. Records and Inbox items stay on the phone.

### 3.4 Server side

- `POST /v1/auth/google` verifies the ID token: signature against Google's keys, `iss`, `aud` equal to our iOS (later Android) client ID, `exp`, the nonce, and `email_verified`. [inferred: standard OpenID Connect checks; reference https://developers.google.com/identity/sign-in/ios/backend-auth, to confirm at build]
- It finds or creates the account by Google `sub`. The email is display and support data only. It is never the key, because a Google email can change. [inferred]
- **Accounts are created only from the app.** The web sign-in used by agents (section 5.1) refuses unknown Google accounts with: "Open Dormer on your iPhone and connect an account first." Reasons: the user must see the in-app disclosure first, and no account exists that the app cannot delete.
- **Google Cloud setup** (needs Brian's hands in the console; agents cannot create the project):
  - **Two Google Cloud projects**, one for staging and one for production. Google's policy requires separate projects for testing and production [source: https://developers.google.com/identity/protocols/oauth2/production-readiness/policy-compliance]. Each holds an iOS client and a Web client (for section 5.1); Android later. The staging project stays in Testing status with listed test users and needs no brand verification. Whether Google accepts the same bundle ID in both projects is untested (brian-steps, open question 1).
  - The server accepts both the web and the iOS client ID of its own environment as `aud`, because the ID token's `aud` can be the web client ID when the app sets `GIDServerClientID`. [inferred, check at build]
  - Consent screen: External, Published, scopes `openid email profile`.
  - Brand verification is needed to show the app name and logo. It needs a home page, a privacy policy on the same domain and a verified domain. Review takes minutes when automatic, 2 to 3 business days when manual [source: https://developers.google.com/identity/protocols/oauth2/production-readiness/brand-verification]. The privacy page must describe how Dormer uses Google user data before the brand check is run. A brand-verification pass stays valid for 7 days, so the app must be published within 7 days of it. [source: same page, read in phase 0]
  - These basic scopes are not the sensitive or restricted kind, so no CASA assessment applies to this phase. [inferred from the same page's scope of "brand" verification; the Gmail/CASA facts are in the project learnings file from the 2026-10 research]

### 3.5 Sign in with Apple (phase 1, after Google)

This reverses the 2.2 removal of Sign in with Apple for this one purpose: the optional Dormer account. iCloud stays the identity for records.

- **App.** The Connect screen shows two equal buttons, Google and Apple, each following its own branding rules. Apple uses `ASAuthorizationAppleIDProvider` with a nonce. The app sends the identity token to `POST /v1/auth/apple`. The Sign in with Apple capability is already on the App ID (`APPLE_ID_AUTH`, set as primary App ID); only the entitlements file needs it. [observed in phase 0: `asc`] The managed profile regenerates under automatic signing. [inferred]
- **Server check.** Signature against Apple's keys, `iss` = `https://appleid.apple.com`, `aud` = the app's bundle ID (app) or the Services ID (web), `exp`, nonce. The account key is Apple's `sub`. [inferred: standard checks, to confirm at build]
- **Web consent step (5.1).** The sign-in page offers Google and Apple. Apple on the web needs a Services ID, a registered domain and return URL on the connector host, and a client secret signed with an Apple key. Staging and production each need their own Services ID (`com.openclaw.landlordhours.connect.staging` and `com.openclaw.landlordhours.connect`). Apple no longer asks for a domain verification file for Services IDs. (Brian's hands: developer portal; steps in `docs/specs/agent-connector-phase0-brian-steps.md`.) [source: https://developer.apple.com/help/account/capabilities/configure-sign-in-with-apple-for-the-web]
  - **Same `sub` on the web and in the app.** Each Services ID must be **grouped with the app's primary App ID** in the developer portal. Apple then gives the same user `sub` for the web sign-in and the app sign-in. Without the grouping, a user who made the account in the app would be a stranger on the web step. [inferred from Apple's grouping behaviour; phase 0 sets it and phase 2 acceptance 1 tests it]
  - **The return is a cross-site `form_post`.** Apple posts the result to `/oauth/apple/callback` from Apple's site, so a `SameSite=Lax` cookie is not sent. The server binds `state` and `nonce` with a cookie set as `SameSite=None; Secure; HttpOnly`, limited to the path `/oauth/apple/callback`, short-lived, holding only a random ID for the pending sign-in. The callback checks the posted `state` against it, checks the `nonce` inside the identity token, and clears the cookie. The callback is exempt from the consent form's CSRF token because `state` does that job. [inferred: Apple's `form_post` behaviour, to test in phase 1]
  - **The client secret is a signed JWT that lasts at most 6 months.** [inferred: Apple's limit] The server makes a fresh one from the Apple key on each use (a few minutes of life), so nothing expires on a calendar. The Apple key (`.p8`), key ID and team ID are Railway secrets (7.4). **One Sign in with Apple key serves both environments.** Apple allows at most two such keys per primary App ID, and both Services IDs sit in the same group, so a second "staging" key could sign for production anyway; the second slot is kept free for rotation. [source: https://developer.apple.com/documentation/signinwithapple/configuring-your-environment-for-sign-in-with-apple]
- **Apple server-to-server notifications.** The notification URL is registered on the **primary App ID**, not on a Services ID, and there is **one URL per Sign in with Apple app group** [source: https://developer.apple.com/help/account/capabilities/enabling-server-to-server-notifications]. So only one environment receives notifications at a time: **staging while we build, switched to production before the public release** (release checklist, section 7.3 item 7). The notification's `aud` is the bundle ID, so the two environments cannot be told apart by `aud`. [inferred] The server (`POST /apple/notifications`) checks the signed payload against Apple's keys and its `aud`. The event names are `email-enabled`, `email-disabled`, `consent-revoked` and `account-deleted` [source: https://developer.apple.com/documentation/signinwithapple/processing-changes-for-sign-in-with-apple-accounts]. On `consent-revoked` or `account-deleted` for a `sub`, it unlinks that Apple identity and revokes sessions made with it. If Apple was the account's only login, it deletes the whole account as in 7.1. On the two email events it does nothing, because we send no email.
- **Private-relay email.** Apple may give `…@privaterelay.appleid.com`, and gives the email only on the first sign-in. So:
  - Identities are **never matched by email**. A Google identity and an Apple identity are separate until the user links them.
  - The email is stored as shown, used only to display "signed in as", and may be empty for an Apple identity. The server sends no email, so no relay sender setup is needed.
  - Because Apple gives the email once, the app keeps that first-sign-in email (and nothing else) in the Keychain until the server has accepted the sign-in and answered. Only then does it drop the local copy. A failed or offline first call is retried with the saved email, so it is not lost.
- **Linking.** Settings has "Add a login". It works only from a signed-in device session, so the user proves the first login before adding the second. Rules:
  - If the second identity is new, it is attached to this account.
  - If it already belongs to another account, the server answers `409 login_in_use` and nothing merges. Account merging is out of scope.
  - If a signed-out device signs in with a login that has no account, but its record set is already bound to an account, the server answers `409 records_have_account`. The app says: "These records are connected to another login. Sign in with that one, then add this login in Settings." This stops a second, empty account for the same records.
  - A login can be removed while another one remains.
- **Deletion and revoke.** Apple expects an app to revoke its Sign in with Apple token when the account is deleted. [inferred: Apple account-deletion guidance] To keep the "no provider tokens stored" rule, the delete flow gets a fresh Apple authorization code **first** and sends it **inside** the delete request. The server exchanges and revokes it, then deletes the account, in one call. If the user cancels the Apple sheet, nothing is deleted and the app says so. The web `/account` page does the same with the code from that sign-in. An Apple-side removal still reaches us through the server-to-server notification.
- **Agents.** Nothing changes for Claude or ChatGPT. They only see our consent page and our tokens.

### 3.6 Later phases on the same account (out of scope here)

- **Calendar** (sensitive scope) and **Gmail** (restricted scope, possible CASA assessment) are added later as separate "Connect Calendar" and "Connect Gmail" grants using Google's incremental authorization. They are never requested at sign-in. Nothing in this spec depends on them.

---

## 4. Server design

### 4.1 Hosting pick: Railway, Express, PostgreSQL

| Option | For | Against |
|---|---|---|
| **Railway + Node/TS/Express + PostgreSQL (pick)** | Owner's default stack. The MCP TypeScript SDK ships Express handlers for the OAuth endpoints and bearer checks, but the current split leaves part of the work to us [observed in phase 0: section 11, item 1]. Node's `http2` talks to Apple Push directly. Managed PostgreSQL with backups. `railway up` is already the owner's deploy routine. | A small fixed monthly cost [inferred; backups need a Railway Pro workspace, section 11 item 2]. One region. |
| Cloudflare Workers + D1 | Scales to zero. Cloudflare publishes an OAuth provider library and remote-MCP templates [inferred]. | Not Express. A different runtime for Apple Push and for tests. Two places to run services. |
| Railway + SQLite on a volume | Lightest. | One instance only, so every deploy is a short outage on the token endpoint. Claude fails a connection if discovery or token calls take over 10 seconds [source: https://claude.com/docs/connectors/building/authentication]. Backups are manual. |

Why PostgreSQL and not SQLite, against the "SQLite when light" default: the data is small, but it holds login tokens and user items not yet collected. Those need managed backups and deploys with no downtime.

Repo: a new real folder, `/Users/brian/Projects/dormer-connect`, private GitHub repo. Strict TypeScript, Zod on every input, `{ data, error }` on every JSON API response, `pino` as the logger. OAuth and MCP endpoints follow their own RFC response shapes, not `{ data, error }`.

Environments: `production` and `staging` on Railway, each with its own database, its own Google Cloud project with its own OAuth clients (iOS and Web) and its own host. Debug and TestFlight-internal builds point at staging. Monitoring: uptime and latency alerts on `/oauth/token`, `/.well-known/*` and `/mcp`, because Claude gives up after 10 seconds [source: https://claude.com/docs/connectors/building/authentication].

Domain: one host per environment for everything. **Settled (Q1, phase 0):** staging `https://dormer-connect-staging.altaiventures.co`, production `https://dormer-connect.altaiventures.co`, both DNS-only (grey cloud) records on Cloudflare. DNS for `altaiventures.co` is on Cloudflare, and Railway cannot serve a host two levels below the domain through Cloudflare's proxy without a paid add-on, so `connect.dormer.<domain>` is out. [observed: `dig NS`; source: https://docs.railway.com/networking/domains/working-with-domains] Until the custom domain is added, staging answers at `https://dormer-connect-staging.up.railway.app`. One origin lets `/.well-known/*`, `/oauth/*` and `/mcp` be served together, which Claude's docs name as the simple setup [source: https://claude.com/docs/connectors/building/authentication].

### 4.2 Data model

All tokens are stored as SHA-256 hashes. No table stores a Google or Apple token, and the Apple client secret is made per use and never stored. Times are UTC.

| Table | Columns (main ones) | Notes |
|---|---|---|
| `accounts` | `id` uuid, `email`, `record_set_id` uuid null, `spouse_tracking` bool, `created_at` | One row per household. Hard delete only. |
| `identities` | `account_id`, `provider` ('google' or 'apple'), `subject`, `email` null, `created_at`; unique (`provider`, `subject`) | Provider-neutral. |
| `devices` | `id` uuid, `account_id`, `platform` ('ios', later 'android'), `push_token` null, `app_version`, `last_seen_at` | |
| `device_sessions` | `device_id`, `refresh_hash`, `family_id`, `expires_at` | Rotating refresh, reuse of an old token revokes the family. |
| `oauth_clients` | `client_id`, `kind` ('cimd' or 'dcr'), `client_name`, `redirect_uris` jsonb, `fetched_at` | Dynamically registered clients with no grant are purged after 30 days [design choice]. |
| `oauth_grants` | `id`, `account_id`, `client_id`, `label`, `scopes`, `default_person` ('self' or 'spouse'), `created_at`, `last_used_at` | One row per connected agent. The agent-facing `person` values `me` and `other` are resolved against `default_person` (5.3). `label` is shown in the app. `default_person` is the answer to the consent page's "Whose hours" question (5.1). |
| `personal_keys` | `id`, `account_id`, `key_hash`, `label`, `default_person`, `created_at`, `last_used_at`, `expires_at` null | Private personal key (5.6). At most one per account. Only for accounts with the server-side `personal_key` flag. |
| `oauth_codes` | `code_hash`, `grant_id`, `code_challenge`, `resource`, `redirect_uri`, `expires_at` | 60-second life, single use [design choice]. |
| `oauth_tokens` | `token_hash`, `grant_id`, `kind` ('access' or 'refresh'), `family_id`, `expires_at`, `replaced_at` | Access 1 hour, refresh 90 days sliding [design choice]. Grace window: a refresh token used again within 60 seconds of being replaced is given a **second, new pair in the same family** (at most 3 such sibling pairs per replaced token). Nothing is kept in plain text, so hash-only storage holds. Reuse after 60 seconds revokes the whole family [design choice]. Claude refreshes early and can do so in parallel [source: https://claude.com/docs/connectors/building/authentication for early refresh; parallel refresh is inferred]. |
| `agent_entries` | `id` uuid, `account_id`, `grant_id`, `label`, `idempotency_key` null, `content_hash`, `state`, `text` null, `fields` jsonb null, `received_at`, `first_collected_at`, `resolved_at`, `seq` bigserial | `state`: `pending`, `collected`, `confirmed`, `dismissed`, `expired`. `text` and `fields` are set to null when the item resolves. |
| `summaries` | `account_id` (primary key), `payload` jsonb, `computed_at`, `device_id`, `received_at` | One row per account, overwritten. Schema in 4.4. |

### 4.3 Endpoints

App API (bearer = Dormer device access token; JSON; `{ data, error }`):

| Method and path | Purpose |
|---|---|
| `POST /v1/auth/google`, `POST /v1/auth/apple` | Verify the identity token, create or find the account, start a device session. |
| `POST /v1/app/logins`, `DELETE /v1/app/logins/:provider` | Add a second login to the signed-in account, or remove one while another remains (3.5). |
| `POST /v1/auth/refresh` | Rotate the device session. |
| `POST /v1/auth/signout` | End this device's session and drop its push token. |
| `PUT /v1/app/devices/push-token` | Save or clear the push token. |
| `GET /v1/app/entries?after=<seq>` | Changes since the device's cursor. Pending items come with text and fields. Resolved items come as `{id, state}` only. |
| `POST /v1/app/entries/ack` | Mark items collected (first device wins the timestamp; later calls are no-ops). |
| `POST /v1/app/entries/resolve` | Report `confirmed` or `dismissed` for item IDs. Idempotent. `confirmed` beats `dismissed`. |
| `PUT /v1/app/summary` | Replace the totals summary. |
| `POST /v1/app/record-set/rebind` | Move the account to a new record set, under the one-device rule in 3.3. |
| `GET /v1/app/connections` | List connected agents: label, connected date, last used. |
| `DELETE /v1/app/connections/:id` | Disconnect one agent: revokes its tokens and deletes its unresolved items. |
| `PATCH /v1/app/connections/:id` | Change a connection's default person. |
| `DELETE /v1/app/account` | Delete the account and everything in 7.1. Carries a fresh Apple authorization code when the account has an Apple login; the server revokes it before deleting. |

Web and protocol endpoints:

| Path | Purpose |
|---|---|
| `GET /.well-known/oauth-protected-resource` and `/.well-known/oauth-protected-resource/mcp` | RFC 9728 metadata. |
| `GET /.well-known/oauth-authorization-server` | RFC 8414 metadata. |
| `GET /oauth/authorize`, `GET /oauth/google/callback`, `POST /oauth/apple/callback`, `POST /oauth/consent` | Browser sign-in (Google or Apple) and consent. |
| `POST /apple/notifications` | Apple server-to-server notifications: unlink the Apple identity, or delete the account if Apple was its only login (3.5). The URL is set on the primary App ID, one per app group, so only one environment receives it at a time: staging during the build, production before release. |
| `POST /oauth/token`, `POST /oauth/register`, `POST /oauth/revoke` | Token, dynamic registration, revocation. |
| `POST /mcp` | MCP Streamable HTTP, stateless. |
| `POST /account/personal-key`, `DELETE /account/personal-key` | Make or revoke the personal key from the `/account` web page (flagged accounts only, web session with CSRF token). Shown once. Not reachable from the app. |
| `GET /account` | Web page: sign in with Google or Apple, see connections, delete account. For a lost phone, and for a future Android listing. |
| `POST /v1/key/activities`, `GET /v1/key/waiting` | Personal-key REST endpoints (5.6). `{ data, error }` responses. |
| `GET /.well-known/openai-apps-challenge` | ChatGPT domain verification: returns the challenge token as plain text, not JSON (5.7). Added when OpenAI issues the token. [source: https://developers.openai.com/plugins/deploy/submission] |
| `GET /healthz` | Liveness. |
| `POST /review/send-test-item` | App Review demo path: sends one fixed sample item to the signed-in demo account, so a reviewer sees the Inbox flow with no agent. Works only for accounts flagged as demo. |

### 4.4 Totals summary schema (app to server)

The app computes this with `TaxQualificationEngine` (`Sources/Models/Models.swift` lines 466 to 631) so there is one copy of the tax maths. The server stores and returns it. It never recomputes. [repo]

```json
{
  "schema": 1,
  "computed_at": "2026-12-12T18:04:00Z",
  "time_zone": "America/Los_Angeles",
  "current_tax_year": 2026,
  "spouse_tracking": true,
  "reps_person": "self",
  "inbox_waiting": 3,
  "years": [
    {
      "tax_year": 2026,
      "people": [
        { "person": "self",   "reps_hours": 512.5, "meets_750": false, "more_than_half": "not_entered" },
        { "person": "spouse", "reps_hours": 40.0,  "meets_750": false, "more_than_half": "not_entered" }
      ],
      "material_participation": {
        "grouping_election": false,
        "counted": { "scope": "property", "name": "Lake cabin", "type": "str", "hours": 242.5 },
        "meets_500": false,
        "meets_100": false,
        "test3_other_person_answer": null,
        "properties": [
          { "name": "Oak St", "type": "ltr", "hours": 310.0, "counted": false },
          { "name": "Lake cabin", "type": "str", "hours": 242.5, "counted": true }
        ]
      }
    }
  ]
}
```

Rules, each matching the engine [repo]:

- **Two years at most:** the current tax year and the one before [design choice].
- **`time_zone` and `current_tax_year`.** The engine picks a year with the device calendar (`entriesForYear`, `Calendar.current`). So the device says which zone it used and which year is "this year". The server never works out the year from UTC.
- **REPS hours are per person and never added together.** `meets_750` is `hours > 750`, strictly more (`repsStatus`, line 561).
- **`more_than_half` is sent for one person and one year only.** The app stores one shared other-work-hours number, `nonREWorkHours`, with no person and no year (`Sources/ViewModels/AppViewModel.swift` lines 1120 to 1126; `TaxProfileModels.swift` line 332). So the app sends `met` or `not_met` only for `TaxProfile.repsParticipant` (`TaxProfileModels.swift` line 258) in the current tax year, and `not_entered` for every other person and year. `reps_person` names that person.
- **Material participation is the `materialParticipationOverview` result, not a sum.**
  - With a grouping election, `counted.scope` is `"all_rentals"` and `hours` is the grouped total.
  - Without one, `counted` is the counted property with the most hours. Counted properties are the short-term rentals when the owner has both kinds, otherwise all rentals (`countedProperties`, line 627).
  - `meets_500` is `hours > 500`. `meets_100` is `hours > 100` **and** the user answered that no one else did more (`noOneParticipatedMore == true`).
  - `test3_other_person_answer` is that answer for the year: `null` (not answered), `true` (no one did more), `false` (someone did more).
  - `properties[].hours` are both people together for that property; `counted` says whether the property is in the counted set. There is no cross-property total unless the grouping election is on.
- **Property names only.** No entries, notes, attachments or address fields. A user can name a property by its street address, so a name can itself be an address. See decision D6.

Push rules for the app:
- Push only after a successful iCloud pull in this app session, so a device that was offline for days cannot overwrite a newer summary with old numbers.
- Push after records change (debounced), on foreground, and in the existing background refresh task.
- The server keeps the last write and returns `computed_at` to agents as `as_of`.

### 4.5 Limits and logging

- `log_activity`: 60 calls per hour per connection, 200 per day per account, 100 unresolved items per connection and 200 per account [design choice]. Over the limit returns a plain error the agent can read out.
- Per-IP rate limits on `/oauth/register`, `/oauth/authorize` and `/oauth/token` [design choice: start at 20 registrations and 120 authorize or token calls per IP per hour, tune in staging].
- A `date` more than 1 day ahead of server UTC is refused. The 1 day of slack covers every time zone; the device applies the exact "not in the future" rule in its own zone (6.2).
- Request logs hold method, path, status, account ID and timing. They never hold tool arguments, item text or tokens. Error logs and any error tracker are set to drop request and response bodies and the `Authorization` header. Kept 14 days [design choice].
- Errors to clients are short codes and plain messages. No stack traces.

---

## 5. MCP server

### 5.1 Auth flow

What the clients need today:

| Requirement | Claude | ChatGPT | Our server |
|---|---|---|---|
| Protected resource metadata (RFC 9728), found through a `401` with `WWW-Authenticate: Bearer resource_metadata=...` | Required; a `401` is required to start sign-in; `resource` must equal the URL the user enters [source: https://claude.com/docs/connectors/building/authentication] | Required [source: https://developers.openai.com/apps-sdk/build/auth] | Yes, on every unauthenticated `/mcp` call. |
| Authorization server metadata (RFC 8414 or OpenID discovery) | Required; first `authorization_servers` entry only | Required, with `code_challenge_methods_supported` | RFC 8414 document, one issuer. |
| PKCE S256 | Sent on every request; server must support and advertise it | Must advertise `S256` or the server is unsupported | Required for every client. Plain is refused. |
| Client registration | Uses a Client ID Metadata Document (CIMD) when metadata has `client_id_metadata_document_supported: true` and `none` in `token_endpoint_auth_methods_supported`; otherwise dynamic registration (DCR) | CIMD preferred (`https://chatgpt.com/oauth/client.json`); DCR also works | **Both.** CIMD first, DCR for older clients. |
| Redirect URI | `https://claude.ai/api/mcp/auth_callback`; Claude Code uses loopback on any port for `localhost` and `127.0.0.1` | `https://chatgpt.com/connector_platform_oauth_redirect` when the server sends `iss`; otherwise `https://chatgpt.com/connector/oauth/{callback_id}` | Exact match against the client's registered list; port ignored for loopback only. |
| `resource` parameter (RFC 8707) | Sent | Sent on authorize and token calls; token audience must match | Stored on the code; tokens are bound to `https://<host>/mcp`. |
| Refresh | Refreshes on `401` and up to 5 minutes before expiry; wants rotation for public clients and `invalid_grant` on a dead token; token endpoint must accept form-encoded bodies | Not stated on the page read | Rotating refresh tokens, form-encoded token endpoint. |
| Latency | 10 seconds for discovery, registration and token; 30 for refresh | Not stated | Target under 1 second [design choice]. |

The MCP specification behind these, version 2026-07-28 [source: https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization]:
- MCP servers MUST implement RFC 9728 and MUST check that a token was issued for them.
- Authorization servers MUST implement OAuth 2.1 and SHOULD support CIMD.
- DCR is deprecated as of 2026-07-28 but stays in the spec for at least twelve months [source: https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization/client-registration]. We keep it because Claude falls back to it and older clients need it.
- Authorization servers SHOULD send `iss` in the authorization response (RFC 9207). We send it and advertise `authorization_response_iss_parameter_supported: true`. That also gives ChatGPT its stable redirect URI.
- Claude's docs still cite spec version 2025-11-25. The server must accept both protocol versions. [observed in phase 0: v2 `@modelcontextprotocol/server` 2.5.0 implements 2026-07-28 and still accepts 2025-11-25 and 2025-06-18; the v1 SDK stops at 2025-11-25. Evidence: `/Users/brian/AgentScratch/dormer-connect-spike/2026-12-12/evidence/sdk-source-evidence.txt`]

The flow, step by step:

1. The user adds the connector URL `https://<host>/mcp` in Claude or ChatGPT.
2. The client calls `/mcp` with no token. The server answers `401` with the metadata pointer and `scope="activities.write hours.read"`.
3. The client reads both metadata documents, then identifies itself by CIMD or DCR.
4. The client opens `/oauth/authorize` in the browser with `code_challenge`, `resource`, `state`.
5. The sign-in page offers Google and Apple. Google: web client, authorization-code flow with PKCE, scopes `openid email profile`. Apple: Services ID, `form_post` return to `/oauth/apple/callback`. On return the server checks the identity token, finds the account by provider and `sub`, and discards the provider's tokens.
6. No account: show the "connect in the app first" page (section 3.4). Stop.
7. Consent page: who is asking (client name plus the redirect host, shown clearly), and the two things it can do. Buttons: Allow, Cancel. The form carries a CSRF token.
8. Allow: create the grant, redirect back with `code`, `state` and `iss`.
   - **Whose hours.** When spouse tracking is on, the page asks once: "Whose hours will this assistant log? Me / My spouse." The answer is saved on the grant as `default_person`. To the agent, that person is `me` and the other one is `other` (5.3). Every item from this connection goes to `me` unless the agent sends `other`, and the user can still change the person on the confirm sheet. With spouse tracking off the question is not shown and the default is Me. The user can change the default later in Settings (6.4).
   - **Trust line.** One line under the list: "The AI company sees your chat, including the hours Dormer shows it." This is part of the disclosure guideline 5.1.2(i) asks for before personal data goes to a third-party AI (7.2).
9. The client swaps the code at `/oauth/token` with its verifier. It gets an opaque access token and a refresh token.
10. Every `/mcp` call carries the bearer token. The server checks hash, expiry, audience and scope.

Rules:
- **Scopes:** `activities.write` (log, and see this connection's own waiting items) and `hours.read` (totals). Both are requested by default. `offline_access` is listed in the authorization server metadata only, as the spec asks.
- **The source label is not taken from the client's word.** It comes from the redirect host that actually received the code: `claude.ai` gives "Claude", `chatgpt.com` gives "ChatGPT", loopback gives "Claude Code" only when the CIMD URL is Anthropic's, anything else gives the host name. A DCR client that calls itself "Claude" from another host is shown by its host.
- **Consent is never skipped.** Every DCR client and every CIMD client outside a short allow-list (Anthropic's and OpenAI's published client documents) shows the consent page on every authorization, even when a grant already exists. Allow-listed clients show it at least on first connect.
- **Loopback warning.** When a client's only redirect URIs are loopback addresses, the consent page adds a plain warning that an app on this computer is asking, and names the port. The MCP spec recommends this [source: https://claude.com/docs/connectors/building/authentication, Callback URLs].
- **CIMD fetch safety:** HTTPS only, no private or loopback addresses, resolve the host once and connect to that pinned IP (stops DNS rebinding), no redirects, 5-second timeout, 10 KB cap, cached per HTTP headers, `client_id` in the document must equal the URL [source for the MUSTs: https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization/client-registration; limits are design choices].
- **No static keys, no anonymous tools.** Every tool needs the user's account.
- **ChatGPT extras:** each tool declares `securitySchemes` in `_meta` with `oauth2` and its scope. If a tool call arrives without a valid token, also return the `mcp/www_authenticate` hint ChatGPT uses to show its linking screen [source: https://developers.openai.com/apps-sdk/build/auth].
- **Transport:** Streamable HTTP, stateless, JSON responses. No server-sent stream is needed; no tool runs long.

### 5.2 Server instructions (sent to the agent at connect)

> Dormer keeps a landlord's hours for rental work. Use these tools when the person talks about work on their rental properties or asks about their hours. Anything you log goes to the person's Dormer Inbox. It counts only after they confirm it in the app. Never tell them an activity is saved to their records. Totals come from their phone and carry an "as of" time. Say that time when you report hours. Dormer does not give tax advice.
>
> This connection logs hours for one person: the one you are talking with. In these tools that person is "me". Leave "person" out when they describe their own work. Send "other" only when they say the other person in their household did the work.

The second paragraph is the same for every connection, so it needs no per-user text and survives clients that ignore instructions: the same rule is in the `person` field's description, and every reply names who the item was logged for.

### 5.3 Tool: `log_activity`

Description (shown to the agent):

> Send one rental activity to the person's Dormer Inbox. Use it when they tell you about work they did on a rental property. Write what they did in their own words. Give hours only if they said how long it took. Do not guess hours. The activity waits in the Inbox. It counts only after the person confirms it in the Dormer app. Send each activity once.

Annotations: `readOnlyHint: false`, `destructiveHint: false`, `idempotentHint: false`, `openWorldHint: false`. Scope: `activities.write`.

Input schema:

```json
{
  "type": "object",
  "required": ["text"],
  "additionalProperties": false,
  "properties": {
    "text": {
      "type": "string", "minLength": 1, "maxLength": 1000,
      "description": "What the person did, in their words. Example: fixed the sink at Oak St with the plumber."
    },
    "date": {
      "type": "string", "format": "date",
      "description": "The day the work was done, in the person's own time zone, as YYYY-MM-DD. Leave it out if the person did not say. Never a future day."
    },
    "hours": {
      "type": "number", "exclusiveMinimum": 0, "maximum": 24,
      "description": "How long it took, in hours. Only when the person stated it."
    },
    "property": {
      "type": "string", "maxLength": 120,
      "description": "The property name the person used. Dormer matches it to their list."
    },
    "category": {
      "type": "string",
      "enum": ["repairs", "management", "leasing", "bookkeeping", "legal", "insurance", "travel", "renovations", "investing", "financing", "contract_negotiation"],
      "description": "The kind of work, if it is clear. Leave it out if unsure."
    },
    "person": {
      "type": "string", "enum": ["me", "other"],
      "description": "Leave it out when the person describes their own work. me is the person this connection logs for. Send other only when they say the other person in their household did the work. Hours are kept per person."
    },
    "idempotency_key": {
      "type": "string", "maxLength": 64,
      "description": "Optional. Any text that is the same when you retry the same activity."
    }
  }
}
```

Output schema:

```json
{
  "type": "object",
  "required": ["entry_id", "state", "duplicate", "received_at", "message"],
  "properties": {
    "entry_id": { "type": "string", "format": "uuid" },
    "state": { "type": "string", "enum": ["waiting"] },
    "duplicate": { "type": "boolean", "description": "True when this activity was already sent and nothing new was added." },
    "received_at": { "type": "string", "format": "date-time" },
    "message": { "type": "string" }
  }
}
```

`message` is one of two fixed strings, by who it was logged for (see Person below). The output also has `logged_for`: `"me"` or `"other"`.

Server behaviour:
- **Duplicate guard, two layers.** (1) Same connection and same `idempotency_key`: return the first item, `duplicate: true`. (2) No key: the same connection sending the same normalised text, date, hours, property and **resolved** person (Self or Spouse, after `me` and `other` are worked out) within 10 minutes also returns the first item [design choice]. Agents retry and do not reliably send keys, so the second layer does the real work. [inferred]
- **Person is relative to the connection.** `me`, or no `person`, resolves to the grant's `default_person`. `other` resolves to the other one. So on a connection made with "My spouse", "I fixed the sink" with no `person` is the spouse's work, and `other` is the account holder. The server stores the resolved Self or Spouse. The output adds `logged_for` (`me` or `other`), and `message` says "Sent to the Dormer Inbox for you" or "…for the other person in your household", then "It counts after you confirm it in the app."
- Any item that resolves to Spouse while the summary says spouse tracking is off returns a normal result with `status: "spouse_off"` (no `isError`) and saves nothing. That covers `other` on a Me connection **and** the default on a "My spouse" connection whose spouse tracking was later turned off. The message: "Spouse hours are off in Dormer. Turn them on in Settings, then try again." The personal-key REST API (5.6) still returns `spouse_off` as an HTTP error.
- The category keys map to `ActivityCategory` cases. The three investor kinds stay non-countable; the app already enforces that (`countsForREPS`, `Sources/Models/Models.swift` line 110). [repo]
- **Dates.** An item with no `date` is stored with none. The device sets the day from `received_at` in the device's time zone when it ingests the item (6.2). The server refuses a `date` more than 1 day ahead of UTC and leaves the exact check to the device.
- After saving, the server sends a push to each of the account's devices: a visible one with fixed text, or a silent one once the daily cap is reached (6.2). No push carries item content.

### 5.4 Tool: `check_hours`

Description:

> Read the person's hours for a tax year. It returns each person's hours toward the 750-hour target, the more-than-half check, and the hours for the 100-hour and 500-hour tests. Each target is met only when the hours are more than the number. Totals come from the person's phone and may be a little old. Tell them the "as of" time. Activities still waiting in the Inbox are not counted.

Annotations: `readOnlyHint: true`, `openWorldHint: false`. Scope: `hours.read`.

Input schema:

```json
{
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "tax_year": { "type": "integer", "minimum": 2000, "maximum": 2100, "description": "Leave it out for this year." },
    "person": { "type": "string", "enum": ["me", "other", "both"], "default": "both", "description": "me is the person this connection logs for." }
  }
}
```

Output schema:

```json
{
  "type": "object",
  "required": ["tax_year", "as_of", "time_zone", "people", "material_participation", "waiting_in_inbox"],
  "properties": {
    "tax_year": { "type": "integer" },
    "as_of": { "type": "string", "format": "date-time" },
    "time_zone": { "type": "string", "description": "The zone the phone used to place activities in a year." },
    "people": {
      "type": "array",
      "items": {
        "type": "object",
        "required": ["person", "reps_hours", "reps_target_hours", "meets_750", "reps_hours_to_go", "more_than_half"],
        "properties": {
          "person": { "type": "string", "enum": ["me", "other"] },
          "reps_hours": { "type": "number" },
          "reps_target_hours": { "type": "number", "const": 750 },
          "meets_750": { "type": "boolean", "description": "True only when hours are more than 750." },
          "reps_hours_to_go": { "type": "number", "description": "Hours still needed to reach 750. Zero only shows the count has reached 750; meets_750 says whether it is past it." },
          "more_than_half": { "type": "string", "enum": ["met", "not_met", "not_entered"], "description": "Checked for one person in the current year only. not_entered everywhere else." }
        }
      }
    },
    "material_participation": {
      "type": "object",
      "required": ["grouping_election", "counted", "meets_500", "meets_100", "test3_other_person_answer", "properties"],
      "properties": {
        "grouping_election": { "type": "boolean", "description": "True when all rentals count as one activity." },
        "counted": {
          "type": "object",
          "required": ["scope", "hours"],
          "properties": {
            "scope": { "type": "string", "enum": ["all_rentals", "property"] },
            "name": { "type": "string" },
            "type": { "type": "string", "enum": ["ltr", "str"] },
            "hours": { "type": "number", "description": "Both people together." }
          }
        },
        "meets_500": { "type": "boolean", "description": "True only when counted hours are more than 500." },
        "meets_100": { "type": "boolean", "description": "True only when counted hours are more than 100 and the person said no one else did more." },
        "test3_other_person_answer": { "type": ["boolean", "null"], "description": "Did no one else do more work on it? null means not answered yet." },
        "properties": {
          "type": "array",
          "items": {
            "type": "object",
            "required": ["name", "type", "hours", "counted"],
            "properties": {
              "name": { "type": "string" },
              "type": { "type": "string", "enum": ["ltr", "str"] },
              "hours": { "type": "number", "description": "Both people together, this property only." },
              "counted": { "type": "boolean" }
            }
          }
        }
      }
    },
    "waiting_in_inbox": { "type": "integer" },
    "note": { "type": "string" }
  }
}
```

- `note` is fixed: "Each person's 750 hours are counted on their own. Spouse hours are added together only for the 100-hour and 500-hour tests. Property hours are not added across properties unless all rentals count as one activity."
- `reps_hours_to_go` is `max(0, 750 - reps_hours)`. At exactly 750 it is 0 while `meets_750` is still false, because the engine needs more than 750 (`Sources/Models/Models.swift` line 561). The agent is told to trust `meets_750`. [repo]
- The 750, 500 and 100 targets and their strict "more than" rule come from `REPSRequirements` (line 447) and `materialParticipationStatus` (lines 569 to 592). [repo]
- A tool call with no `tax_year` uses `current_tax_year` from the summary, not the server clock.
- People are relative here too. The summary holds Self and Spouse (4.4); the server maps them to `me` and `other` by the connection's `default_person` before answering. `whats_waiting` does the same.
- Expected states return a normal result (no `isError`) with `status` and `message`: `no_totals_yet` ("Open Dormer once so it can send your totals.") and `year_not_available` (only the two stored years).

### 5.5 Tool: `whats_waiting`

Description:

> See what is waiting for the person to confirm in Dormer. It lists the activities you sent that are not confirmed yet, and how many items are in their Inbox in total. Use it before you log something again, or when they ask what is left to confirm.

Annotations: `readOnlyHint: true`, `openWorldHint: false`. Scope: `activities.write`.

Input schema:

```json
{
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "limit": { "type": "integer", "minimum": 1, "maximum": 50, "default": 20 }
  }
}
```

Output schema:

```json
{
  "type": "object",
  "required": ["sent_by_you", "inbox_total", "as_of"],
  "properties": {
    "sent_by_you": {
      "type": "array",
      "items": {
        "type": "object",
        "required": ["entry_id", "text", "person", "received_at", "state"],
        "properties": {
          "entry_id": { "type": "string", "format": "uuid" },
          "text": { "type": "string" },
          "date": { "type": "string", "format": "date" },
          "hours": { "type": "number" },
          "person": { "type": "string", "enum": ["me", "other"] },
          "received_at": { "type": "string", "format": "date-time" },
          "expires_at": { "type": "string", "format": "date-time", "description": "When Dormer removes it if it is still not confirmed." },
          "state": { "type": "string", "enum": ["not_on_phone_yet", "in_inbox"] }
        }
      }
    },
    "recently_done": {
      "type": "object",
      "properties": { "confirmed": { "type": "integer" }, "dismissed": { "type": "integer" } },
      "description": "Counts for the activities you sent in the last 30 days."
    },
    "inbox_total": { "type": "integer", "description": "All items waiting in the Inbox, from every source." },
    "as_of": { "type": "string", "format": "date-time" }
  }
}
```

- A connection sees the text of **its own** items only. Items from another agent, the calendar or anything else appear only inside `inbox_total`.

### 5.6 Private personal key (Brian's own use, not a public feature)

Decided by Brian on 2026-12-12, for his Muse setup. Email-in waits until users ask for it.

- **What it is.** One API token per account, shown once. It works only on two REST calls: `POST /v1/key/activities` (same input and behaviour as `log_activity`) and `GET /v1/key/waiting` (same output as `whats_waiting`). It cannot read hours, cannot reach `/mcp` and cannot touch the account.
- **Where it is made.** On the `/account` web page only, never in the app. A feature hidden inside the app binary risks guideline 2.3.1 (hidden or undocumented features) [inferred: cited by the reviewer, not re-read today]. The web page shows the row only for accounts with a server-side `personal_key` flag, set by hand for Brian's account. The page shows the label, the made date, the **last-used date** and an **optional expiry**, and has Revoke.
- **How it behaves.** The token is 256 random bits with a `dmr_pk_` prefix, stored hashed, sent as a bearer header, never in a URL. It has a label (for example "Muse") that becomes the source label in the Inbox row's second line, a default person, and the same duplicate guard, limits and caps as a connection. An expired or revoked key gets `401`.
- **Where Muse keeps it.** In `~/.config/dormer/api_key` (file mode 600), the owner's standard place for service keys. Never in the Obsidian vault, a repo or a capture.
- **Same path.** Items it sends go through the same `agent_entries` table, collect flow and Inbox. Nothing skips the confirm step.

### 5.7 Directory listings (D8, reversed on 2026-12-12)

The connector is submitted to **both** the Claude and the ChatGPT directories on the day it passes on TestFlight, after production is deployed and its smoke test passes (phase 3). Adding it by link is for testers only and is never promoted publicly.

Why this matters, from the product review [reported by the independent product review on 2026-12-12, not re-read by the architect]:
- ChatGPT lets users add a custom MCP server by URL only on Business and Enterprise/Edu plans, and only on the web [https://help.openai.com/en/articles/12584461]. Most ChatGPT users can reach Dormer only through the directory.
- Claude allows custom connectors on all plans, with Free limited to one [https://support.claude.com/en/articles/11175166-custom-connectors]. Installing from Claude's mobile app is in beta; web and desktop are the main path [https://support.claude.com/en/articles/11176164].

What each listing needs, read in full in phase 0 [observed 2026-12-12; evidence: `phase0-research-checklists.md` sections A and B in the side-session notes folder]. Nothing was submitted or bought.

**Claude directory** (portal: https://claude.ai/directory/manage, then Submit new, MCP connector; pages: https://claude.com/docs/connectors/building/submission, https://claude.com/docs/connectors/building/review-criteria.md, https://claude.com/docs/connectors/building/authentication.md, https://claude.com/docs/directory/publish.md, https://claude.com/docs/connectors/building/testing.md, https://support.claude.com/en/articles/13145358-anthropic-software-directory-policy):
- **Account.** Submit from a claude.ai account on Pro, Max, Ultra, Team or Enterprise. Free cannot submit. Brian's Ultra qualifies. On Team or Enterprise only an Owner can submit. The listing belongs to the organization that submits, so submit from the one that should own it long term.
- **Server.** A public `https://` URL, Streamable HTTP, a domain that matches the service, first-party APIs only. No ads, no money-moving, no AI media generation.
- **Tools.** Every tool has a `title` and the applicable `readOnlyHint` or `destructiveHint`; the portal flags tools that lack them. Tool names are 64 characters or fewer. Read and write are separate tools. Descriptions are narrow, match behaviour and carry no instructions to Claude. Errors are specific. Responses are sized to the task. No conversation data collected beyond what the tool needs. Re-check `log_activity` against Anthropic's "modify data" wording: it needs at least `readOnlyHint: false`. [inferred]
- **Auth.** `401` with `WWW-Authenticate: Bearer resource_metadata`; protected-resource `resource` equals the MCP URL exactly; PKCE S256 advertised; CIMD used only when the metadata has `client_id_metadata_document_supported: true` and `none` in `token_endpoint_auth_methods_supported`; `/token` accepts form-encoded bodies; refresh tokens rotate and a dead one returns `invalid_grant`; `offline_access` in `scopes_supported`; discovery, registration and token answer in 10 seconds, refresh in 30; no `client_credentials`; the redirect host is shown on the consent page; the authorization server is reachable from Anthropic's egress (no WAF block).
- **Listing fields (portal step 3).** Server name up to 100 characters, one-liner up to 200, description up to 2,000, one to five categories, documentation URL, privacy policy URL, support contact, icon, and a URL slug that is permanent once published. The public docs give no icon size; plan a square 512 px PNG. [inferred] Also: use cases and what users need before connecting, company details, auth type, data handling, confirmation that every tool was run, and seven compliance acknowledgments. No carousel screenshots (those are for MCP Apps with a UI).
- **Privacy, docs, support.** A privacy policy covering collection, use and storage, third-party sharing, retention and contact. Public documentation by publish day. At least three working example prompts. A verified support channel. Notify Anthropic of material changes.
- **Test account.** A Community listing needs none; Anthropic emails for test access only if the listing is escalated to Verified review. Policy section 3D still asks for a standard test account with sample data, so have one ready (the App Review demo path, 4.3).
- **After submit.** A policy scan, then listed as Community. Health badge: Healthy at 2% request errors or less over 30 days, "Worth a look" above 2%, "Degraded" above 5%. No stated uptime SLA. A name change after publication needs re-review. Escalations: mcp-review@anthropic.com.

**ChatGPT directory** (the Apps SDK docs now redirect to "plugins" docs; a submission is a plugin ZIP uploaded at platform.openai.com/plugins, not a form; pages: https://developers.openai.com/plugins/deploy/submission, https://developers.openai.com/plugins/deploy/app-review.md, https://developers.openai.com/plugins/plugin-guidelines, https://developers.openai.com/plugins/build/auth):
- **Account.** Verify identity in the OpenAI Platform dashboard: business verification to publish as "Altai Ventures LLC". The submitter is an org owner or has the Apps Management Write role. The platform project must use global data residency.
- **Package.** The MCP server is named in the first ZIP, with no secrets. `name` is lowercase letters, numbers and single hyphens, 64 characters or fewer. **`displayName` and `shortDescription` are each 30 characters or fewer** (a conflict with a longer listing name; the name must fit 30). `longDescription` up to 4,000. HTTPS `websiteURL`, `supportURL`, `privacyPolicyURL` **and `termsOfServiceURL`** (all required; a terms page does not exist yet, so one is added in phase 3). `logo` and `composerIcon`: square, at least 48 px, up to 5 MiB. Up to three `defaultPrompt` entries of 128 characters or fewer. No pricing, trial or competitor text in descriptions, and no "MCP" or "Plugin" in the name.
- **Domain challenge.** Serve the token as plain text at `/.well-known/openai-apps-challenge` (added to 4.3).
- **Auth.** `auth.type` is `oauth` with client mode `cimd` (ChatGPT's client is `https://chatgpt.com/oauth/client.json` when we send `iss`; otherwise `https://chatgpt.com/oauth/{callback_id}/client.json`). `S256` advertised, `resource` echoed and in the token audience, `iss` on every authorization response including errors, the `issuer` in our metadata equal to the protected-resource `authorization_servers` entry. API keys and fixed bearer tokens are not allowed on a public listing. A tool call without a valid token returns `isError: true` with `_meta["mcp/www_authenticate"]`.
- **Tools.** **Every tool sets all three hints** (`readOnlyHint`, `destructiveHint`, `openWorldHint`) explicitly, and has a `title` and a per-tool `_meta.securitySchemes`. Mapping: `log_activity` is `readOnlyHint: false`, `destructiveHint: false` (it only queues an item the user confirms; say so in the justification), `openWorldHint: false`; `check_hours` and `whats_waiting` are `readOnlyHint: true`, `destructiveHint: false`, `openWorldHint: false`. Tool names are unique plain verbs.
- **Review details (dashboard).** A demo account with sample data that needs **no MFA, no email or SMS code and no magic link**, and works from outside our network (see R16). **Five positive and three negative test cases** (scenario, prompt, expected tools, expected result), re-run before submitting. **A video walkthrough URL.** Release notes for each version.
- **Policy.** The privacy policy covers data categories, purposes, recipients, retention and user controls. Only the minimum data. **No upgrade call-to-action inside the plugin**: it may explain plan requirements as plain information, and may not show plans or link to checkout. With D7 free at launch this costs nothing today, but any later Pro gate must read as information only. Works on desktop and mobile.
- **After approval.** **A change of server host, scheme or port needs a new plugin and a new submission, so Q1 had to be settled first (now done: section 4.1).** Metadata changes need a new ZIP and review. New tools stay off until approved. One active review per plugin.
- **Testing before listing (Q7).** See Q7.

**Both:** a public privacy policy and support page, a listing name, short description and icon, and a reviewer account with sample data on the App Review demo path (4.3), so a reviewer sees items arrive without an iPhone in hand. [inferred for the demo path]

Voice check: none of the description, instruction or message strings above uses the retired words listed in this repo's `CLAUDE.md` (Voice), and the category keys avoid them too. The builder re-runs that check on the final strings.

---

## 6. App changes

### 6.1 What exists and is reused

- **Inbox store.** `SuggestionStore` keeps suggestions in a local file per device (`suggestions.json`). It is not synced. `ingest` dedupes by `sourceKey`. `Sources/Services/Capture/SuggestionStore.swift` lines 134 to 160 and 272. [repo]
- **One record per item across devices.** `CaptureIdentity.entryId(profileId:sourceKey:)` derives the `TimeEntry` ID, which is also the CloudKit record name, from the key. Two devices that confirm the same item write the same record. `Sources/Models/Suggestion.swift` lines 5 to 30. [repo]
- **Reconcile.** `CaptureReconciler.confirmedEntry(for:)` and `SuggestionStore.reconcile(with:)` mark a suggestion confirmed when a synced entry already carries its key. `Sources/Services/Capture/SuggestionStore.swift` lines 17 and 317. [repo]
- **Source fields on the record.** `TimeEntry` already has `importSource`, `sourceDetail`, `sourceKey`, `detectedAt` and `confirmedAt`, and all five already sync. `Sources/Models/Models.swift` lines 348 to 360; `Sources/Services/CloudKitSyncService.swift` lines 863 to 867. The only schema change is one additive, optional `TimeEntry` field, `sourceText` (6.2 step 7). **Log time v2 adds it**, not the connector, and its production iCloud schema deploy is a release prerequisite (6.7). [repo for the existing fields]
- **Unknown sources are mostly safe.** A 2.0 or later build that does not know a stored source shows it as "other", never as hand-entered. **Builds before 2.0 show an agent entry as Manual** (the same accepted gap as other new sources). `Sources/Models/EntrySource.swift` header. [repo]
- **Note reading.** `NoteReaderChain` turns free text into property, category, hours, date and person, with hard rules: hours only when stated, the property only from the user's list, never a future date. `Sources/Services/NoteReading/NoteReading.swift` header. [repo]
- **Background.** `remote-notification` is a declared background mode and a capture refresh task is registered. `Sources/App/Info.plist` lines 5 and 66; `Sources/Services/Capture/Notifications/CaptureNotificationRefresher.swift` line 140. [repo]
- **App Intents** are read-only: Open, "Check my hours", "See what's waiting". `Sources/App/LandlordHoursAppIntents.swift`. They stay as they are. The connector tool names mirror them. [repo]

### 6.2 Collect flow (every device collects; the key prevents doubles)

There is **no elected collector device**. Every signed-in device fetches the same items. This is safe because the item ID is the key.

1. **Trigger.** Silent push, app foreground, the background refresh task, or pull-to-refresh in the Inbox. Silent pushes are best-effort, so foreground fetch is the guarantee. [inferred]
2. **Fetch.** `GET /v1/app/entries?after=<cursor>`. Each device keeps its own cursor.
3. **Ingest.** For each pending item, build a `Suggestion` with:
   - `sourceKey = "agent:<entry_id>"`,
   - new `Suggestion.Kind.agent`,
   - `detectedAt = received_at` from the server (the time the agent sent it),
   - `title` = the agent's text after cleaning (see "Agent text is untrusted" below),
   - the day: the agent's `date` if given, otherwise `received_at` turned into a day in **this device's** time zone,
   - proposed fields from the reader (step 4),
   - new local fields `agentLabel` ("Claude") and `agentEntryId`.
   `SuggestionStore.ingest` drops a key it already has, so a repeat fetch adds nothing.
4. **Read.** Run the existing rules reader over the text, then lay the agent's structured fields on top, each one checked:
   - `property`: matched against the user's names and aliases. No match: left empty. Never a new property.
   - `hours`: kept only if within the app's own limits.
   - `date`: never in the future, judged in the device's time zone. A date the server let through on its 1-day slack but that is still ahead here is dropped, and the item falls back to the received day.
   - `person` (already resolved to Self or Spouse by the server): Spouse with spouse tracking off shows as "Spouse" and cannot be confirmed until the user picks a person. Spouse hours are never silently moved to Self.
5. **Ack.** `POST /v1/app/entries/ack`. The agent's `whats_waiting` now says `in_inbox`.
6. **Notify, with Confirm on the notification, and nothing personal on the lock screen.** The user should not have to open the app, and a locked phone must not show what they did or where.
   - **Fixed text by default.** Every notification for an agent item, local or pushed, has the same fixed title and body: "An activity is waiting to confirm" (with a count when there are several). No activity text, property, hours or person is in the body.
   - **Its own category** with a `hiddenPreviewsBodyPlaceholder` set to the same fixed text, so a phone set to hide previews shows that and nothing else.
   - **Details only when expanded and unlocked.** The fields that will be saved (activity, property, hours, day, person, "From Claude") show in the expanded notification view, drawn by a small notification content extension. [inferred that a content extension is the right tool, confirm at build]
   - **A narrow App Group exception.** The Inbox itself is never in the App Group (`Sources/Services/Capture/SuggestionStore.swift` lines 128 to 131) and that stays true. [repo] The extension gets only a **per-item copy**: one small file per notified agent item, holding just the fields shown, written to the App Group (`Sources/Services/Capture/AppGroup.swift`) when the notification is posted. The copy is deleted when the item resolves (confirmed, dismissed or expired) and when its notification is removed. A sweep on app launch deletes any copy with no pending item.
   - **Protected while locked.** Each copy is saved with `NSFileProtectionComplete`, so the extension cannot read it while the phone is locked, even when previews are set to Always. Locked, the expanded view shows the fixed text only. [inferred: confirm the extension's behaviour on a locked device in phase 2]
   - **Confirm needs the phone unlocked.** The action is registered with `.authenticationRequired`, the same rule the existing capture action follows ("writes a tax record from the lock screen", `Sources/App/NotificationActionRouter.swift` line 23). [repo] It appears only when the item is complete: property matched, hours stated, day set, person allowed. It runs in the background and does exactly step 7. An incomplete item gets a **Review** action that opens the confirm sheet.
   - **Posting.** After ingest the app posts the local notification through the existing notifier, which already enforces a budget and quiet hours (`CaptureNotifier`, `Sources/Services/Capture/CaptureProtocols.swift`). [repo]
   - **Server push.** Silent pushes can be throttled. So the server's push is a visible one with the same fixed text that also wakes the app. When the app wakes it replaces it with the local one (same fixed text, plus the actions and the expanded view). If it does not wake, the user still sees the plain one, and a tap opens the Inbox. The server sends at most 5 visible pushes per account per day and silent ones after that [design choice]. [inferred: iOS delivery behaviour, test on a device in phase 2]
   - A Confirm from the notification is the user's own tap. It writes the same record, with the same source fields, as a confirm in the sheet.
7. **Confirm.** The user confirms in the existing sheet. The entry is written with:
   - `id = CaptureIdentity.entryId(profileId, sourceKey)`,
   - `importSource = "agent"` (new `EntrySource.agent`),
   - `sourceDetail` = the agent label, for example "Claude",
   - `sourceKey = "agent:<entry_id>"`,
   - `detectedAt` = when the agent sent it, `confirmedAt` = now,
   - the agent's original text in `sourceText` (added by Log time v2, 6.7; the connector only fills it), so the trail shows what was sent and what the user approved. It is **never** written into `notes`: `notes` stays the user's own words (`Sources/Models/Models.swift` line 362). `sourceText` is read-only in the app.
8. **Report.** `POST /v1/app/entries/resolve` with `confirmed` or `dismissed`. If offline, the report waits in a small local outbox and retries.
9. **Other devices.**
   - A confirm reaches them twice: the entry through iCloud (reconcile marks the suggestion confirmed) and the state through the next fetch.
   - A dismiss reaches them through the next fetch only, so the device applies `dismissed` states from the server to its local store.
10. **Server clean-up.** On resolve, the server nulls the item's text and fields at once.

**Agent text is untrusted.** It comes from another company's model and may carry text aimed at the user or at our reader.
- Strip control characters and bidirectional-override characters before storing or showing it. Cap at the tool's 1,000 characters.
- Render it only with `Text(verbatim:)`. No Markdown, no links, no attributed strings.
- It goes to the note reader as data. The reader's existing hard rules still decide every field (hours only when stated, property only from the user's list, no future date), whatever the text says.
- It is sent to Private Cloud Compute only under the same user setting and flag as any other note. The builder adds agent-text cases (instructions inside the text, fake field labels) to the reader's eval set.

Edge cases:

| Case | Result |
|---|---|
| App offline for days | Items wait on the server, up to 60 days [design choice]. The agent sees `not_on_phone_yet`. |
| Two devices confirm the same item offline | Same record ID on both. iCloud merges to one record under the existing merge rules (`Sources/Services/Identity/MergeRules.swift`). [repo] |
| One device dismisses, another confirms offline | Confirmed wins on the server. The record exists and syncs. |
| Agent retries a call | Duplicate guard returns the first item (5.3). |
| Agent sends the same real activity twice in different words | Two Inbox items. The existing "might already be logged" check (`CaptureReconciler.mightAlreadyBeLogged`) flags the second. [repo] |
| Item not confirmed or dismissed within 60 days | **Warned first.** At 53 days the Inbox row shows "Removed in 7 days" and the app posts one local notification per batch ("2 activities from Claude will be removed in 7 days"). If the item never reached a phone, the server sends the plain visible push instead. At 60 days the state is `expired`, the server deletes the text, and each device removes the item from its Inbox at its next fetch. The agent sees `expires_at` in `whats_waiting`, then sees the item leave the list. |
| Device offline longer than state rows are kept (90 days [design choice]) | It refetches from zero. Old resolved rows are gone, and reconcile against synced entries still marks confirmed ones. A long-dismissed item may stay pending on that one device until the user dismisses it there. Accepted. |
| User signs out on one device | That device stops collecting. Its Inbox items stay. |
| Summary pushed by a stale device | Blocked: push only after a successful pull (4.4). |

### 6.3 Source line

- **Inbox row (r3 contract, as built by Log time v2):** the source sits in the row's grey second (meta) line. There is no separate `LHTag` for the source; the row keeps its category chip or status tag. On the day the Inbox section names: "From Claude · 3:00". On any other day: "From Claude" only, because the section header names the day. The label is the agent's label (for example "Muse"). No new row type, no button in the row, no brand logos. The row follows `docs/design/DESIGN-STANDARD.md`. [source: `intake-contract.md`, "Source line (r3, as built)", Log time v2 commit `8d6b441b`, source-line code `fd877bf5`]
- **Confirm sheet:** exactly one source line, the header subtitle, with the full date and time, for example "From Claude · Dec 12, 2:04 PM". The older "Sent from" wording is gone. The app formats it (`InboxFormat.rowMeta` and `sourceLine`; strings `inbox.row.from`, `inbox.row.meta` and `confirm.from`, table "Inbox"); the connector supplies only the label (`senderName`, from `sourceLabel`; 6.7). The user can edit every field before confirming.
- **Record detail and reports:** source shows as the agent label with both times. `AuditReportBuilder` and the CSV get the new source value. [repo: `Sources/Services/AuditReportBuilder.swift`, `AuditReportCSV.swift` exist; the mapping change is for the builder to scope]
- **Bulk action:** "Dismiss all from Claude" in the Inbox filter, for a misbehaving agent.
- All strings go through the String Catalog and the copy playbook. The user-facing name for "agent" is open question Q2.
- **Words the user never sees:** "connector", "MCP", "server", "token", and the raw link itself. The app names the product ("Claude", "ChatGPT") and says "assistant" for the general case. This spec keeps the technical words; the app does not.

### 6.4 Settings: connect and disconnect

A new Settings page built on `.lhDetailScreen` with grouped `LHRow`s:

1. **Not connected.** One explainer (what the server holds, in three short lines) and two equal sign-in buttons, Google and Apple. Each provider's button branding rules apply to these two buttons only. [inferred: check both branding pages at build]
2. **Connected.** Rows: the login in use (Google email, or Apple with its email, which can be a relay address); "Add a login"; one row per assistant we are listed with ("Add Dormer in Claude", "Add Dormer in ChatGPT") that opens that directory listing; then one `LHRow.Browse` per connected agent with its last-used date. Each assistant row appears only when its listing is live (a remote flag per assistant). For testers only, behind a flag, a "Copy link for Claude" action copies the address without ever showing it.
   - **Trust line** on this page and on the not-connected explainer: "The AI company sees your chat, including the hours Dormer shows it."
3. **Agent detail.** Connected date, last used, what it can do, "Logs hours for: Me / My spouse" (the connection's default person, editable), and Disconnect (destructive). Disconnect calls `DELETE /v1/app/connections/:id`.
4. **Sign out on this iPhone.** Keeps records and Inbox items.
5. **Delete Dormer account.** See 6.5.

The personal key (5.6) is made and revoked only on the `/account` web page. **Changed 2026-12-16 (Brian: "Add a Muse row in app"):** the AI assistants page lists Muse as a fourth row; its sheet's steps point to that page and its button opens it. `GET /v1/connections` reports OAuth grants only, so the Muse row shows Connect even when a key exists (server gap, not built).

The page needs a look-and-feel prototype and a visual gate before build, per the project rules.

### 6.5 Account deletion

Guideline 5.1.1(v): an app that supports account creation must offer account deletion in the app, and must let the user revoke the social sign-in from inside the app [source: https://developer.apple.com/app-store/review/guidelines/].

- **Settings › Delete Dormer account.** One confirmation that says exactly what goes: the account, every agent connection, items not yet confirmed, the stored totals. It also says what stays: the records on this iPhone and in iCloud.
- Order, so a cancelled step cannot leave a token unrevoked:
  1. If the account has an Apple login, the app first asks Apple for a fresh authorization and gets the code. Cancel here stops the deletion and nothing changes.
  2. The app calls `DELETE /v1/app/account` with that code. The server revokes the Apple token, then deletes the account.
  3. On success the app calls `GIDSignIn.disconnect()` if there is a Google login, then clears the Keychain session. If the Google call fails, the account is already gone on our side; the app retries the disconnect once on next launch.
  [inferred: SDK call names to confirm at build]
- The existing **Delete all data** flow (`Sources/Views/DeleteAllDataView.swift`) gains one step: if signed in, it also deletes the Dormer account. Its on-screen list of what goes gets one more line. [repo]
- The web page `/account` offers the same deletion for a lost phone.
- Server deletion is a hard delete in one transaction (7.1).
- **What stays on the phone:** items already collected stay in this device's Inbox as local copies, and confirmed records stay in the records. The confirmation says so. The user can dismiss them, or use Delete all data.
- **PostHog:** nothing. PostHog holds nothing tied to the Dormer account (see 7.2 and phase 0 finding 12), so deletion has no PostHog step. Analytics stay anonymous.

### 6.6 What does not change

- Manual logging, the timer, calendar capture, iCloud sync and the Pro gate are untouched.
- Nothing an agent sends changes totals until the user confirms.
- The summary push is skipped entirely when the user is not signed in.

### 6.7 Log time v2 runs in parallel (decided 2026-12-12)

Log time v2 ships with a "Log time" App Intent and a share-sheet extension. It is a separate track at full speed, not part of this plan's phases or estimate.

The rule for both tracks: **one parser and one Inbox path.**
- Text from an agent, from the App Intent and from the share sheet all go through the same note reader (`NoteReaderChain`) with the same hard rules, and unconfirmed items all land through `SuggestionStore.ingest`.
- The connector does not fork or copy the parser. It calls one shared intake function: text plus optional fields plus a source, giving a suggestion. Whichever track lands first builds that function; the other adopts it.
- A parser improvement made for Log time v2 therefore improves agent items too, and the agent-text safety rules (6.2) apply to share-sheet text as well.
- Coordination points for the two builders: the intake function's signature, the new `Suggestion.Kind` and `EntrySource` cases each track adds, and the confirm sheet, which both change.

**Agreement reached in phase 0** (evidence: `intake-agreement-connector.md` in the side-session notes folder; the final signature goes to `intake-contract.md` there, with branch and commit):
- Log time v2 builds `CaptureIntake` at `Sources/Services/Capture/Intake/`. `IntakeRequest { text, fields { date, hours, propertyName, category, person }, source, sourceKey, detectedAt }` goes in, `Suggestion?` comes out (`nil` means a duplicate key).
- Inside: clean the untrusted text (control and bidi characters, cap 1,000) for every source, then `NoteReaderChain`, then lay the fields on top under the reader's hard rules, then `SuggestionStore.ingest`. Spouse is never silently moved to Self. A Spouse item with tracking off stays Spouse and cannot be confirmed; that track tests it.
- `IntakeSource` ships with `logTimeIntent` and `shareSheet(appBundleId:)`. **The connector adds `agent(label:entryId:)` and the `.agent` `Kind` and `EntrySource` cases in phase 2.**
- **Log time v2 adds `TimeEntry.sourceText`** (optional, additive, synced; its production schema deploy is a release prerequisite) and the `Kind` and `EntrySource` cases for intent and share sheet. The connector does not add it.
- Source keys: `intent:<uuid>`, `share:<uuid>`, `agent:<uuid>`. They flow into `CaptureIdentity.entryId` unchanged.
- The confirm sheet line is generic, "From <label> · <date and time>", driven by the source (6.3). The Review and Confirm notification actions stay the connector's.

**Landed by Log time v2** [observed: `intake-contract.md` in the side-session notes folder; branch `worktree-agent-ae0dac507276eff31`, commits `9d238cf9` and `abff8114`; **not yet verified or merged**, its verifier is running; file `Sources/Services/Capture/Intake/CaptureIntake.swift`]:
- `submit(_:) -> IntakeOutcome` sits beside `intake(_:)`. `IntakeOutcome` is `.added`, `.duplicate`, `.emptyText` or `.noProfile`. The agent path uses `submit` so it knows why nothing was added.
- `Suggestion.Kind` gains `.intent` and `.share`, and `Kind.isUserSent` is true for both. **The connector adds `.agent` to `isUserSent` in phase 2** (mute rules skip user-sent kinds; the row title is the user's text). `EntrySource` gains `.intent` and `.share`. `TimeEntry.sourceText` is synced. `sourceKey` is unchanged.
- `IntakeSource.label` feeds `Suggestion.sourceLabel`; `.agent(label:)` returns the label, so the row's source line and the sheet line say "Claude" with no UI change.
- `NoteDateResolver` now returns no date for "tomorrow" and "next <weekday|week…>". So future-phrased agent text never sets a date; the item falls back to the received day.
- The connector's agent path adopts this function once `abff8114` lands on `main` (phase 2 acceptance 19).

---

## 7. Privacy and App Store

### 7.1 What the server stores, for how long, and how it is deleted

| Data | Why | Kept | Deleted by |
|---|---|---|---|
| Google and/or Apple account ID (`sub`) and the email each gave us. An Apple email can be a private-relay address, or missing. | Find the account; show which login is connected | Life of the account, or until that login is removed | Remove the login; delete account |
| Device ID, platform, app version, push token | Wake the app when an item arrives | Until sign-out on that device, or 180 days unseen [design choice] | Sign out; delete account |
| Device session tokens (hashed) | Keep the app signed in | Until rotated, signed out or expired | Sign out; delete account |
| Agent connections, their tokens (hashed), each one's default person, and the personal key (hashed) if made | Let Claude or ChatGPT call the tools | Until disconnected; refresh tokens expire after 90 days unused [design choice] | Disconnect; delete account |
| Agent item text and fields | Hold the item until the app collects it and the user decides | Until confirmed or dismissed; at most 60 days [design choice] | Confirm or dismiss; disconnect that agent; delete account |
| Agent item state row (ID, source label, times, state; no text) | Stop duplicates; answer "what's waiting" | 90 days after it resolves [design choice] | Automatic; delete account |
| Totals summary (hours per person and per property name, two years, time zone, Inbox count) | Answer `check_hours` | Overwritten on each push; one copy | Sign out on the last device; delete account |
| Request logs (no content, no tokens) | Operate and debug | 14 days [design choice] | Automatic |
| Database backups | Recovery | **None until Railway Pro is on.** Then 6 days, from Railway's daily schedule (below) | Roll off |

The server **never** stores: time entries, notes, attachments, the address field, the tax profile, other work hours, Google tokens, calendar or email content, or anything about agent conversations beyond the tool arguments.

One caveat for the privacy text: a property **name** is whatever the user typed, and some users name a property by its street address. So the honest sentence is "we store the names you gave your properties", not "we never store addresses".

Deleting the account removes every row above at once. Backups roll off within 6 days. Copies of items already collected stay in the Inbox on the user's devices. The privacy policy must state all three sentences.

**Backups, observed in phase 0** [source: https://docs.railway.com/volumes/backups, https://docs.railway.com/volumes/point-in-time-recovery; evidence: `phase0-research-checklists.md` section C]:
- Railway backups are **not automatic** on our plan. Schedules are daily (kept 6 days), weekly (kept 27 days) and monthly (kept 89 days). Retention per schedule is not configurable. Postgres point-in-time recovery exists, is off by default and keeps about 4 weeks.
- Backups and schedules need a **Railway Pro workspace**. The Altai Ventures workspace is not Pro, so `update-service-backup-schedule DAILY` was refused on both the staging and production Postgres. Both have 0 backups and 0 schedules today. [observed 2026-12-12]
- **Decided by Brian on 2026-12-12: no Railway Pro upgrade for now.** Until Pro is on there are no backups. Brian is asked again, with the exact current price read from https://railway.com/pricing that day, **before the first real user's data reaches the server (before the TestFlight beta)**. That yes is a phase 1 gate item. Nothing was bought. Staging holds test data only. See R17 and section 11, item 2.
- Once Pro is on, enable only the **Daily** schedule. The privacy policy then says: "We keep automatic daily backups of our server database so we can recover from a failure. Each backup is deleted automatically after 6 days. When you delete your account, your data is removed from the live database at once and disappears from the last backup within 6 days." If weekly is also on, "6 days" becomes "27 days".

### 7.2 Who else sees data

- **Google:** learns the user signed in to Dormer. We receive `sub`, email and name. We do not store the name.
- **Apple:** learns the user signed in to Dormer. We receive `sub` and, on the first sign-in only, an email that the user may hide behind Apple's private relay. We store that address as given and never try to find the real one or match it to a Google email. We send no email to it.
- **The agent's maker (Anthropic, OpenAI or another):** sees the chat text, which means what the user tells the agent and what our tools return, under the user's own agreement with them. Guideline 5.1.2(i) asks for clear disclosure and explicit permission before personal data is shared with third parties, including third-party AI [source: https://developer.apple.com/app-store/review/guidelines/]. Our disclosure is the trust line on the in-app connect screen and on the consent page in 5.1 ("The AI company sees your chat, including the hours Dormer shows it."). It names the hours on purpose, because `check_hours` sends totals into the chat; nothing is shared until the user connects an agent themselves.
- **Railway:** hosts the server and database (sub-processor). **Apple:** carries our pushes. Visible ones have one fixed sentence and silent ones have nothing; neither holds item details.
- No analytics events carry item text, emails or totals. PostHog gets counts only (connected, item collected, confirmed, dismissed). No event carries an account ID, email or any other stable account identifier, from the server or the app, so analytics are never linked to a person or an account.

### 7.3 App Store changes

1. **Guideline 4.8 (login services).** Met by offering Sign in with Apple beside Google as an equal option, in the app and on the web step (D1, decided 2026-12-12). Sign in with Apple lets the user keep the email private, which is one of the features 4.8 asks for [source: https://developer.apple.com/app-store/review/guidelines/].
2. **Guideline 5.1.1(v).** Sign-in stays optional; in-app deletion and revoke exist (6.5).
3. **Privacy nutrition label.** Today the manifest declares purchase history only (`Sources/App/PrivacyInfo.xcprivacy`). [repo] Add, all "linked to you", purpose "App Functionality", not used for tracking [inferred: check Apple's data-type definitions when filling the form]:
   - Contact Info › Email Address
   - Identifiers › User ID
   - User Content › Other User Content (agent item text, totals summary)
   - Identifiers › Device ID only if Apple's definition covers a push token; decide when filling the form.
   The same types go into `PrivacyInfo.xcprivacy`. The Google SDK ships its own manifest. The label's email line covers a relay address too. [inferred]
4. **App Review notes.** Explain that sign-in is optional, give a demo Google account and a demo Apple ID path (a reviewer can use Sign in with Apple with their own Apple ID, and the notes say that this makes a test account they can delete in Settings), and give steps to see an item arrive without Claude (a test page or a recorded video), because reviewers may not have an agent subscription. [inferred]
5. **Privacy policy and support pages** on the marketing site (altaiventures repo) need the 7.1 table, the deletion steps and the `/account` link. Google's brand verification also reads that policy (3.4).
6. **Entitlements:** the App ID already has Push Notifications and Sign in with Apple. `LandlordHours.entitlements` has neither `aps-environment` nor the Sign in with Apple entitlement, although `AppDelegate.swift` already calls `registerForRemoteNotifications()`. [repo] Phase 1 adds both entries to the file; the managed profiles regenerate under automatic signing [inferred]. No manual profiles.
7. **Release checklist: switch the Apple notification URL.** Before the public release, move the server-to-server notification URL on the primary App ID from the staging host to the production host (one URL per app group, 3.5).

### 7.4 Security notes for the builder

- Tokens are random 256-bit values, stored hashed, compared in constant time.
- Exact redirect matching; `state` and PKCE on both OAuth legs; `iss` on responses; CSRF token on the consent form; no CORS on token or app endpoints.
- Secrets (Google web client secret, the Apple push keys, the Sign in with Apple key with its key ID and team ID, database URL) live in Railway variables only, separate for staging and production, except the one shared Sign in with Apple key. Brian creates the Apple keys in the developer portal. Push uses **three topic-specific keys** limited to `com.openclaw.landlordhours`, because Apple now limits team-scoped keys per environment: staging Sandbox (`APNS_SANDBOX_KEY_*`), staging Production and production Production (`APNS_PRODUCTION_KEY_*`). [source: https://developer.apple.com/documentation/usernotifications/establishing-a-token-based-connection-to-apns] Push and Sign in with Apple stay on separate keys. The Apple client-secret JWT is generated per use and never stored. The exact variable list is in `docs/specs/agent-connector-phase0-brian-steps.md`.
- **CIMD and registration hardening before production** (verifier findings, section 11 item 1): allowlist `redirect_uri` schemes to `https` and loopback `http` only, and validate with an SDK `SafeUrlSchema`-style refine at both CIMD and DCR registration (HIGH; the template accepts `javascript:`, `data:` and `vbscript:`); add an absolute deadline to the CIMD fetch, since the 5-second timeout covers socket inactivity only; cap the CIMD cache as an LRU and cache failures too; restrict the fetch port to 443 and check `Content-Type`; make the private-address check cover IPv4-compatible IPv6 forms such as `::7f00:1`.
- `/healthz` exposes the build commit SHA, for deploy provenance.
- Own the auth code: vendor the SDK's legacy auth handlers (section 11, item 1) and fix three nits in them: a non-constant-time `client_secret` compare, a raw Zod message in the plain-PKCE error, and `redirect_uri` and client binding left to the provider in the token handler.
- A refresh token reused inside the 60-second grace window gets a second new pair in the same family; later reuse revokes the family (4.2).
- The Apple callback binds `state` and `nonce` with a path-limited `SameSite=None; Secure` cookie; Apple notifications are signature-checked (3.5).
- Consent is never skipped for DCR or unknown CIMD clients; loopback-only clients get a warning; the CIMD fetch pins the resolved IP; OAuth endpoints have per-IP limits (5.1, 4.5).
- A `security-auditor` pass and a fresh `verifier` are required before the server goes live, because it issues tokens.

---

## 8. Risks and open questions

### Risks

| # | Risk | Size | Mitigation |
|---|---|---|---|
| R1 | Two logins for one person. A user signs in with Google on one device and Apple on another and ends up with two accounts, or expects them to merge. Apple's relay email makes matching by email impossible. (The 4.8 rejection risk itself is closed by D1.) | Medium | No email matching; explicit "Add a login" from a signed-in session; the record-set binding refuses a second account for the same records with a plain message (3.5); no merging in this version. |
| R2 | The wrong person gets the hours. REPS is per person, so this matters. | Medium, lower than before | The consent page asks once whose hours this assistant logs and stores it as the connection's default; `other` from the agent switches to the other person; `person` is relative (`me` or `other`), so an agent never has to know who the account holder is; the tool's reply names who it was logged for. Person is shown on the Inbox row and confirm sheet; the tool description says hours are per person; nothing counts until confirmed. |
| R3 | Totals are stale because the phone has not opened. | Medium | `as_of` in every answer; the instructions tell the agent to say it; push on every foreground and background refresh. |
| R4 | We run our own authorization server. A bug there exposes accounts. | Medium | Small surface (two identity providers, two scopes, opaque tokens); SDK handlers where possible; security audit gate; D4 offers a hosted alternative. |
| R5 | Client requirements move. DCR is already deprecated in the spec, and Claude's and ChatGPT's pages differ in detail. | Medium | Support CIMD and DCR; a phase 0 spike against both real clients; a smoke test per client kept in the repo. |
| R6 | A push does not wake the app, so the detailed view and Confirm action arrive late. | Low | The server's push is visible with fixed text, capped at 5 a day, then silent; a tap opens the Inbox; foreground fetch is the guarantee. |
| R13 | A directory review is slow or says no, so public users of that assistant cannot connect. ChatGPT is the sharper case, because add-by-link there needs a Business or Enterprise/Edu plan. | High for reach | Submit both on TestFlight-pass day; each assistant's row in the app is flagged on only when its listing is live; the app release does not wait for either listing. |
| R14 | A Confirm tapped on a notification is quicker and so less considered, and a lock screen could leak details. | Low to medium | Fixed text on the lock screen; details only in the expanded, unlocked view; Confirm needs authentication and appears only on complete items, and the entry can be edited or deleted afterwards like any record. |
| R15 | Two tracks (connector, Log time v2) change the parser path and the confirm sheet at once. | Medium | One shared intake function, agreed first (6.7); separate worktrees; the second track to land rebases on the first. |
| R7 | An agent floods the Inbox, or the text carries instructions aimed at the user or the note reader. | Low to medium | Rate limits; caps per connection and per account; cleaned, verbatim-only display; reader hard rules; per-agent bulk dismiss and disconnect. |
| R8 | The MCP SDK's built-in auth handlers do not cover CIMD, and the authorization-server code now sits in a deprecated package. [observed in phase 0, section 11 item 1] | Medium | Vendor `server-legacy`'s roughly 600 lines so we own them; hand-write the CIMD fetcher (about 95 lines) and the metadata, resource and refresh-rotation parts; add CIMD hardening tests; security-auditor gate. D4 decided 2026-12-12: own server. The CIMD template's production gaps are listed in 7.4 and phase 2 acceptance 9. |
| R11 | Year and day edges. An activity near midnight or on Dec 31 can land in the wrong day or tax year if the server guesses the zone. | Medium | The device sets the day and the year; the summary carries `time_zone` and `current_tax_year`; the server only allows 1 day of slack. |
| R12 | The more-than-half check is stored once, not per person or per year, so an agent could report it for the wrong person. | Medium | Sent for `repsParticipant` in the current year only; `not_entered` elsewhere (4.4). |
| R9 | One Google account used on two different iCloud accounts. | Low | The record-set binding refuses the second (3.3). |
| R16 | ChatGPT's reviewer account must work with no MFA, email or SMS code, but Google sign-in tends to ask a fresh account for a code. [inferred] | Medium, **open** | Candidates: a Sign in with Apple demo Apple ID, or a review-only demo login path on the web sign-in page, flagged to demo accounts only like `/review/send-test-item` (4.3). Not chosen; decide before phase 3. |
| R17 | No database backups until Railway Pro is on (Brian's decision, 2026-12-12). A database failure before then loses every account and unconfirmed item. | Low while only test data exists; **High once real users connect** | Staging and production hold test data only until the gate below passes. Phase 1 gate: Brian's yes to the Pro upgrade, asked with the exact current price, before the TestFlight beta; then enable the Daily schedule and run a restore test. No real user's data reaches the server before then. |
| R10 | Android later needs records outside iCloud. This spec does not solve that. | Known gap | The account, device and item APIs are platform-neutral, and `platform` and `record_set_id` exist. A records backend is its own decision. |

### Open questions (not blocking; my default in brackets)

- **Q1.** Closed in phase 0: staging `dormer-connect-staging.altaiventures.co`, production `dormer-connect.altaiventures.co`, DNS-only records (4.1). Settled before any ChatGPT submission, because a host change there means a new plugin.
- **Q2.** The user-facing word for "agent" in the app. [Default: name the product, "Claude" or "ChatGPT", and call the Settings page "AI assistants". Needs the copy playbook.]
- **Q3. Which plans can add a custom connector by link.** Answered by the product review [reported by the independent product review on 2026-12-12, not re-read by the architect]:
  - ChatGPT: Business and Enterprise/Edu plans only, and on the web only [https://help.openai.com/en/articles/12584461].
  - Claude: all plans, with Free limited to one custom connector [https://support.claude.com/en/articles/11175166-custom-connectors]. Installing from the mobile app is in beta; web and desktop are the main path [https://support.claude.com/en/articles/11176164].
  - So add-by-link reaches Claude users broadly but few ChatGPT users. This is why D8 was reversed.
- **Q4.** Closed by D8: apply to both directories on TestFlight-pass day.
- **Q7.** Testing ChatGPT in phase 0 and phase 2 needs a ChatGPT plan that allows a custom link. **The sources disagree.** The help article says custom MCP servers need Business or Enterprise/Edu, on the web only [source: https://help.openai.com/en/articles/12584461-connecting-custom-mcp-servers-in-chatgpt]. The pricing page shows Developer mode (beta) on Plus and Pro [source: https://chatgpt.com/pricing]. Cheapest documented path: Business at $25 a month, one seat, billed monthly [source: https://chatgpt.com/pricing/?type=team]. Plus at $20 a month has Developer mode, but whether it can add a custom server with write tools is unconfirmed. **Pending Brian's yes; nothing was bought.** If Brian already has Plus, check https://chatgpt.com/plugins for "Add custom MCP server" first. The OpenAI API Playground can test protocol and OAuth without a plan, but it is not a ChatGPT UI test.
- **Q8.** Closed in phase 0: the exact checklists are in 5.7.
- **Q5.** A second Google account for the spouse on the same household. [Default: not in this version; one account per household.]
- **Q6.** Whether an agent may also read back single confirmed entries later. [Default: no. Totals only. It keeps the server small.]

---

## 9. Phased plan

Effort is in agent-days [estimate]. Total for phases 0 to 3: about 40 to 52 (draft 6 said 38 to 49; the changes are in section 11, item 10). Every phase ends with a fresh verifier; UI phases also need the visual gate.

### Phase 0: spike and setup (2 to 3 days, plus Brian's console steps)

- Create **two** Google Cloud projects, staging (Testing status) and production, each with an iOS and a Web client; submit brand verification for production only, after the privacy page describes Google user data use. (Brian's hands: console access.)
- Create the Apple push keys: three topic-specific keys (staging Sandbox, staging Production, production Production). (Brian's hands.)
- Create the Sign in with Apple setup. The capability is already on the App ID. Make a Services ID with the connector domain and return URL for staging and for production, **each grouped with the app's primary App ID** so the web and the app get the same `sub`. Make one shared Sign in with Apple key. Set the **single** notification URL on the primary App ID, pointing at staging for now. (Brian's hands: developer portal; steps in `docs/specs/agent-connector-phase0-brian-steps.md`.)
- Create the Railway project with `staging` and `production` environments.
- Stand up a throwaway MCP server on staging with the real auth flow and one dummy tool.
- Done: Railway backup retention checked (7.1; Pro needed), directory checklists written into 5.7, Claude submitting account confirmed as paid (Brian's Ultra), hosts settled (Q1). Open: ChatGPT testing access (Q7) and the real Claude and ChatGPT connect runs (section 11); the real claude.ai connect needs Brian to add the connector in claude.ai settings.
- Agree the shared intake function with the Log time v2 track (6.7).
- Acceptance:
  1. Claude (web) and ChatGPT each complete sign-in against the spike and call the dummy tool. A screen recording of each is saved.
  2. A written note says which registration path each client used (CIMD or DCR), and whether the MCP SDK handled CIMD and protocol version 2026-07-28 without hand-written code. **Status: the SDK answer is in (CIMD needs hand-written code, section 11 item 1); the scripted flow passed 57 of 57 checks against the Railway spike. The real Claude and ChatGPT runs are not done and stay open: Brian adds the connector in claude.ai settings (agent tools may not change Claude settings).**
  3. **D4 gate:** own server only if item 2 is yes for both. Otherwise the hosted option is reopened with Brian before phase 1. **Status: strictly read, item 2 fails on CIMD. DECIDED by Brian on 2026-12-12: option A, own server, PASS with the named hand-written parts (CIMD fetcher, metadata, `iss` line, root protected-resource route) and the vendored `server-legacy` handlers. The independent verifier confirmed the spike claims.**
  4. (D1 to D8 were decided on 2026-12-12; only the D4 gate above can reopen one.)

### Phase 1: account server, Google sign-in, then Sign in with Apple (13 to 17 days; TestFlight only unless D2 says otherwise)

Order inside the phase: 1a Google end to end (7 to 9 days), then 1b Apple on the same account (6 to 8 days). Both are done before any public release.

- Server: vendor and own the SDK's legacy auth handlers with CIMD hardening tests (section 11 item 1); `accounts`, `identities`, `devices`, sessions, `/v1/auth/*`, record-set bind and rebind, `DELETE /v1/app/account`, `/account` web page, `/healthz`, staging and production deploys, uptime and latency alerts.
- App: Settings page (prototype first), Google sign-in, Keychain session, record-set binding and rebind, sign-out, account deletion, Delete all data update.
- App signing: add `aps-environment` and the Sign in with Apple entitlement to `LandlordHours.entitlements`. The App ID already has both capabilities and signing is automatic, so the profiles regenerate on their own and no manual profile work is needed.
- 1b, Apple: `POST /v1/auth/apple`, the Apple button on the Connect screen, add and remove a login, `409 login_in_use` and `409 records_have_account`, relay-email handling with the first-sign-in email kept on the device until accepted, the per-use client secret, the cross-site callback binding, `POST /apple/notifications` (staging holds the one notification URL until release), revoke inside the delete call. The server pieces for the web step (Services ID return URL, token check) are built here and shown on the consent page in phase 2.
- Acceptance:
  1. Sign-in on two simulators with the same iCloud account gives one account and two device rows.
  2. A device with a different record set gets `409 different_records` and the plain message.
  3. Rebind: a single device that signed in with iCloud off, then turns iCloud on, rebinds and keeps its account. The same call from an account with two devices is refused.
  4. Delete account leaves zero rows for that account in every table (SQL check), revokes the Google grant, and the app returns to the not-connected state.
  5. The app with no sign-in behaves exactly as before: the existing unit and UI test suites pass unchanged.
  6. No Google token appears in any table or log, and a forced server error logs no request body (grep of a database dump and the logs).
  7. A device build receives a silent push from staging (shows the capability and profiles work).
  8. Apple: sign-in with a hidden email creates an account with a relay address and works end to end. If the first server call fails, a retry still delivers the email. A simulated "consent revoked" notification unlinks the Apple login, and deletes the account when it was the only login. Cancelling the Apple sheet during deletion deletes nothing. The same person's Google sign-in does **not** find that account by email.
  9. Linking: "Add a login" attaches the second provider; either login then reaches the same account on a second device. A login that already has its own account returns `login_in_use`. A signed-out device whose records already have an account returns `records_have_account` with the plain message.
  10. Deleting an account that has an Apple login revokes the Apple token (checked against Apple's response) and leaves no Apple or Google token in any table or log.
  11. `standard_lint.py` shows no new violations; the visual gate passes for the new Settings page, with both buttons, in light, dark and the largest text size.
  12. **Gate before TestFlight: Railway Pro upgrade for backups (Brian's yes, with the current price).** Brian is shown the exact price from https://railway.com/pricing and says yes. Then the production Postgres shows a Daily schedule and at least one backup, and a restore test into a new volume succeeds. Until this passes, no TestFlight build points at production and no real user's data reaches the server (R17).

### Phase 2: connector (14 to 17 days)

- Server: OAuth endpoints, CIMD and DCR, the web sign-in page with Google and Apple, consent page with the never-skip and loopback rules, per-IP limits, refresh grace window, `/mcp` with the three tools, `agent_entries`, `summaries`, silent push, item caps, the App Review demo path.
- Also server: the "Whose hours" question and `default_person` on the grant, relative `me` and `other`, the trust line, the personal key with its `/account` web controls and two REST calls, capped visible pushes, the 53-day warning push, `expires_at`.
- Also app: adopt the shared intake function that Log time v2 builds (6.7), the agent-item notification category with fixed text, hidden-preview placeholder and authenticated Confirm, a **new notification content extension target** (its own bundle ID, App Group entitlement and provisioning profile) with the per-item `NSFileProtectionComplete` copy, the Review action, the expiry warning, the default-person row, assistant rows behind per-assistant flags, tester-only "Copy link for Claude", the word rules in 6.3.
- App: `Suggestion.Kind.agent`, `EntrySource.agent`, the `agent(label:entryId:)` intake source, collect, ack, resolve outbox, summary push with `time_zone` and `current_tax_year`, device-side day and year rules, source line, per-agent bulk dismiss, connections list.
- Acceptance:
  1. From Claude and from ChatGPT, once with an account signed in by Google and once by Apple on the web step. The Apple run uses an account **created in the app**, and the web sign-in must land on that same account (same `sub`, which shows the Services ID grouping works). The Apple callback works in Safari and Chrome with the cross-site post. In each run: `log_activity` returns `waiting`; the item appears in the Inbox with the right source in the row's second line and the right full date and time on the confirm sheet; totals do not change until Confirm.
  2. **No doubles.** Two devices on one iCloud account both collect one item, both confirm while offline, then sync: exactly one `TimeEntry` exists and totals rise once. Automated test at the store level plus one two-simulator run.
  3. **Retry.** The same call sent three times, with a key and without, creates one item.
  4. **Offline.** An item sent while every device is offline for a simulated 5 days is collected on next launch, once.
  5. **Dismiss sync.** Dismiss on device A; after device B's next fetch the item is gone there too.
  6. **Spouse and relative person.**
     - On a connection made with "My spouse", a call for "I fixed the sink" with no `person` lands as **Spouse**, and the reply says it was logged for "you".
     - On that connection `person: "other"` lands as Self. On a "Me" connection `other` lands as Spouse.
     - The duplicate guard uses the resolved person: the same text sent with no `person` and with `me` is one item; sent with `other` it is a second item.
     - Changing the default in Settings changes later items only.
     - With spouse tracking off: `other` on a Me connection returns a normal result with `status: "spouse_off"` and saves nothing, and so does a call with no `person` on a "My spouse" connection. The result is not `isError`.
     - `check_hours` on a spouse connection reports the spouse's REPS hours under `me`, with the two people still separate.
  7. **Engine match.** For fixture accounts, `check_hours` equals the app's engine output to 0.01 hours and on every flag. The fixtures cover:
     - exactly 750, 500 and 100 hours (each flag false) and just over (true);
     - over 100 hours with the other-person answer `null`, `true` and `false` (`meets_100` true only for `true`);
     - grouping election on (`counted.scope` is `all_rentals`, hours are the grouped total) and off (the counted property with the most hours);
     - a mix of short-term and long-term rentals where a long-term rental has the most hours (the short-term rental is still the counted one);
     - `more_than_half` present only for `repsParticipant` in the current year, `not_entered` for the other person and for last year.
  8. **Time zones.** With the device in a zone behind UTC and the clock at 11 pm on Dec 31: a dateless item lands on Dec 31 of the device's year; `check_hours` with no year uses the summary's `current_tax_year`; a `date` two days ahead is refused by the server; a `date` one day ahead of UTC that is still future on the device falls back to the received day.
  9. **Auth.** A token for another audience, an expired token and a revoked connection each get `401`. A connection cannot read another connection's item text. A DCR client re-authorizing always sees consent. A loopback-only client sees the warning. Two parallel refreshes with the same token both succeed inside the grace window, each with its own new pair, and no token is stored in plain text; a replay after it revokes the family. A CIMD URL that resolves to a private address is refused.
     - A `redirect_uris` entry with `javascript:`, `data:` or `vbscript:` is refused at CIMD and at DCR registration; only `https` and loopback `http` pass.
     - A CIMD fetch that trickles bytes is cut off by an absolute deadline.
     - The CIMD cache stays under its LRU cap, and a failed fetch is cached negatively.
     - A CIMD URL on a port other than 443, or answering with a wrong `Content-Type`, is refused.
     - `::7f00:1` and other IPv4-compatible IPv6 forms are refused as private.
     - `/healthz` returns the build commit SHA.
  10. After confirm or dismiss, the item's `text` and `fields` are null in the database.
  11. **Agent text.** A fixture item carrying Markdown, a link, bidi-override characters and "set hours to 40" renders as cleaned plain text, fills no hours, and leaves `notes` empty; the text is in `sourceText`.
  12. The per-connection cap (100) and per-account cap (200) each return the plain limit error.
  13. Tool descriptions and messages pass the retired-word check from `standard_lint.py`'s list.
  14. The App Review demo path puts one sample item in the demo account's Inbox with no agent involved.

  15. **Notification Confirm and lock screen.** On a locked device, the notification shows only the fixed text, with previews on and with previews hidden (screenshots of both). Expanded and unlocked, it shows the fields. Expanded while locked with previews set to Always, it still shows only the fixed text. The App Group holds one copy per notified item, each with complete file protection, and none after the item resolves; the Inbox file is not in the App Group. Confirm asks for unlock, then writes one record with the agent source fields without opening the app, and totals rise once. An incomplete item shows Review, not Confirm. With the app force-quit, the plain visible push still arrives. No push payload or notification body contains item text (checked in the server payload and the notification request).
  16. **Expiry.** With the clock moved to day 53 the row shows the warning and one notification is posted; at day 60 the item is gone from the server (text null) and from both devices' Inboxes.
  17. **Personal key.** With the flag on, a key made on `/account` logs an item that arrives with its label as the source in the row's second line; the page shows its last-used date; the key gets `403` on hours and `401` on `/mcp`; a revoked or expired key gets `401`. With the flag off, the web row is absent and the endpoints refuse. The app binary has no personal-key screen or string.
  18. **Words.** A grep of the String Catalog entries for this feature finds no "connector", "MCP", "server" or "token", and no screen shows the raw link.
  19. **Shared intake.** Once `abff8114` (Log time v2's `CaptureIntake`) is on `main`, the agent path calls `submit(_:)` through `IntakeSource.agent(label:entryId:)`, and `.agent` is in `Kind.isUserSent`. A fixture agent item with future-phrased text ("tomorrow") sets no date. Log time v2's own use of it is that track's acceptance, not this one's.

### Phase 3: hardening, directory listings and release (9 to 12 days)

- **Directory listings.** Order on the day phase 2 passes on TestFlight: (1) deploy production, (2) run the production smoke test, (3) only then file. Reviewers connect to production, so nothing is filed against a server that has not passed. Submit to the Claude directory and to ChatGPT's plugin review with the 5.7 checklists (listing copy, icon, privacy, support and terms links, reviewer test account), then answer review questions. ChatGPT-specific items: a terms-of-service page, the `/.well-known/openai-apps-challenge` route, 5 positive and 3 negative test cases, a video walkthrough, a review-friendly demo login that needs no code (R16), a 30-character display name and short description, and all three tool hints on every tool. Each assistant's row in the app is switched on by its flag when its listing goes live. Add-by-link stays tester-only.
- Security audit, load and limit tests, alert thresholds on the token endpoint tuned from staging, backup setting (the Railway Pro upgrade is already a phase 1 gate before TestFlight), the Apple notification URL switch to production (7.3 item 7), privacy label, manifest, review notes with the demo account and demo path, privacy policy update, production deploy.
- Acceptance:
  1. `security-auditor` reports no high findings open.
  2. The privacy policy page shows the 7.1 table, the deletion steps and the confirmed backup retention (link in the hand-off).
  3. A forced outage of the token endpoint on staging raises an alert within 5 minutes [design choice].
  4. Production smoke test: connect from Claude and ChatGPT, log, confirm, check hours, disconnect, delete account.
  5. Both directory submissions are filed after acceptance 4 passes on production, on TestFlight-pass day or the next working day, with their submission IDs or confirmation pages linked in the hand-off. Approval timing is outside our control, so the acceptance is "filed and answered", and each assistant's flag is turned on only after its listing is seen live.
  6. Brian signs off the release and each directory submission (public and irreversible tier).

### Phase 4: later (not sized here)

- **Other-work hours per person and per year** (optional). It would let `more_than_half` be reported for both people and for last year. It needs a tax-profile model change and an iCloud migration, so it is its own piece of work.
- Email-in (send an activity by email), only if users ask for it. Making the personal key a public feature, if wanted.
- Google Calendar scope; Gmail scope with its Google review; Android; a spouse's own account.

---

## 10. Decisions for Brian

All are decided by Brian as of 2026-12-12 (D8 was reversed the same day; D9 to D12 were added). D4 was decided as option A after the phase 0 check; the result is in section 11 item 1. Independent verdict on the spec: PASS WITH FIXES (fixes folded into this draft). The reviewer's notes on single decisions are quoted where they changed one (D1 cost, D4 gate).

### D1. Guideline 4.8: second login. DECIDED 2026-12-12: option B, "Google, then Apple"

Brian's decision: Google sign-in is built first, and Sign in with Apple follows in the same phase. Both sit on the provider-neutral account, both work in the app and on the web consent step, and both ship before the public release. The design is in 3.5; the work is phase 1b (6 to 8 days [estimate], after the second review added the App ID grouping, the cross-site callback, the per-use client secret and Apple's notifications).

| Option | Outcome |
|---|---|
| A. Ship Google only, add a second login if Review rejects | Not chosen. It was the architect's draft pick; the reviewer showed the fallback cost was 4 to 6 days, not 2 to 3. |
| **B. Add Sign in with Apple as the equivalent option (decided)** | Lowest review risk. Costs the 4 to 6 days up front. Brings relay emails and explicit login linking (3.5, R1). On Android later, Apple sign-in runs through the same web step. |
| C. Own email-link sign-in as the second option | Not chosen. |

### D2. Release shape. DECIDED 2026-12-12: option A

| Option | Trade-off |
|---|---|
| **A. Build sign-in first, release it together with the connector (decided 2026-12-12)** | Users and reviewers see a sign-in that does something. Sign-in still lands first in TestFlight. One public review round covers both logins. |
| B. Release sign-in alone first | Matches "ships first" literally and de-risks Review early. But a sign-in with no feature gives users nothing and invites the 5.1.1(v) "no significant account features" objection [inferred]. |

### D3. Hosting. DECIDED 2026-12-12: option A

| Option | Trade-off |
|---|---|
| **A. Railway, Express, PostgreSQL (decided 2026-12-12)** | Your stack and deploy routine; managed backups; small fixed monthly cost. |
| B. Cloudflare Workers and D1 | Scales to zero and has ready OAuth and MCP building blocks [inferred]. A second runtime to learn and operate; not Express. |
| C. Railway, Express, SQLite on a volume | Cheapest and lightest. One instance, short outages on deploy, manual backups for login tokens and uncollected items. |

### D4. Who runs the authorization server. DECIDED 2026-12-12: option A

| Option | Trade-off |
|---|---|
| **A. Our server, using the MCP SDK's handlers (decided 2026-12-12, conditional)** | Email and tokens stay with us; no vendor cost; fewer parties in the privacy policy. We own the security review. **Only if phase 0 shows the SDK handles CIMD and the 2026-07-28 spec version.** Phase 0 result: the SDK handles the version but not CIMD; strictly read, the condition fails. **Brian decided on 2026-12-12 to proceed with option A**: we own the code, with the named hand-written parts and the vendored `server-legacy` handlers (section 11 item 1). |
| B. A hosted identity service with MCP support (for example WorkOS, Stytch or Clerk) | Less security code to get right, quicker to pass client quirks. Adds a sub-processor that holds user emails, a monthly cost at scale, and a dependency in the sign-in path. Not evaluated in depth. **Reopened automatically if the phase 0 check fails.** |

### D5. How long the server holds an agent's item text. DECIDED 2026-12-12: option A

| Option | Trade-off |
|---|---|
| **A. Until the user confirms or dismisses it, at most 60 days (decided 2026-12-12)** | Every device can collect it with no election, the agent can show what is waiting, and Android can use the same path. Text sits on the server for as long as the user leaves it in the Inbox. |
| B. Delete at first collection; carry the pending item between devices in iCloud | Least time on the server. Needs a new CloudKit record type and a production schema change, does not work for Android, and `whats_waiting` can only show counts. |
| C. Keep the text for a year as a server-side history | Better support and debugging. Holds user content we do not need. I advise against it. |

### D6. What the totals summary holds. DECIDED 2026-12-12: option A

| Option | Trade-off |
|---|---|
| **A. Hours per person and per property, with property names (decided 2026-12-12)** | `check_hours` can answer "how am I doing on Oak St". The server holds the names the user typed, not the address field. A name can itself be a street address, so the privacy text must say "property names", not "no addresses". |
| B. Totals only, properties numbered | No property names on the server, so no address can slip in through a name. Answers are vaguer and the agent cannot name a property. |
| C. Totals plus the last few confirmed entries | Richer answers. More user content on the server and a bigger privacy label. I advise against it for now. |

### D7. Free or Pro. DECIDED 2026-12-12: option A

| Option | Trade-off |
|---|---|
| **A. Free for everyone at launch, with the limits in 4.5 (decided 2026-12-12)** | Fits the stated goal of wider adoption; the server needs no purchase check. Gives away a headline feature. Revisit after a month of use data. |
| B. Pro only | Clear upgrade reason and fewer accounts to host. Needs a purchase check on the server (RevenueCat webhook) and cuts reach. |
| C. Logging free, reading hours is Pro | A middle path. Two code paths and a confusing message inside an agent chat. |

### D8. Directory listing. REVERSED 2026-12-12: option B, apply to both directories on TestFlight-pass day

Brian first approved option A, then reversed it the same day after the product review showed how few ChatGPT users can add a link (Q3).

| Option | Outcome |
|---|---|
| A. Launch as add-by-link, apply to the directories after a month | Not chosen. Add-by-link is now for testers only and is never promoted publicly. |
| **B. Submit to Claude's and ChatGPT's directories the day the connector passes on TestFlight (decided 2026-12-12)** | One-tap install and reach on consumer plans. Two outside reviews with their own rules and timing (5.7, R13). The work is in phase 3. |

### D9 to D12. Further decisions by Brian, 2026-12-12 (recorded, not open)

| # | Decision | Where it lands |
|---|---|---|
| D9 | **Spouse.** The Allow page asks once "Whose hours will this assistant log? Me / My spouse." The answer is the connection's default person. To the agent that person is `me`; it sends `other` only when the user names the other person. The user can change the person on the confirm sheet. | 4.2, 5.1, 5.3, 6.4, R2 |
| D10 | **Muse.** A private personal key: a per-account token, made and revoked on the `/account` web page (not in the app), that can only log an activity and see what is waiting, through a small REST endpoint. Brian's own use; not a public feature in phase 2. Email-in waits until users ask. | 5.6, 4.2, 4.3, 6.4 |
| D11 | **Order.** Log time v2 (with a "Log time" App Intent and a share-sheet extension) runs at full speed in parallel as a separate track. The connector reuses the same parser and Inbox path. | 6.7, R15 |
| D12 | **Review items accepted:** Confirm on the notification; a warning before the 60-day expiry; no "connector", "MCP" or raw link in the app, with the link behind "Copy link for Claude"; one trust line: "The AI company sees your chat, including the hours Dormer shows it." Lock-screen notifications show fixed text only. | 6.2, 6.3, 6.4, 5.1, 7.2 |

---

## Sources read on 2026-12-12

Reported by the independent product review on 2026-12-12 and not re-read by the architect: https://help.openai.com/en/articles/12584461 (ChatGPT plans), https://support.claude.com/en/articles/11175166-custom-connectors (Claude plans), https://support.claude.com/en/articles/11176164 (Claude mobile install), https://claude.com/docs/connectors/building/submission (Claude directory submission).

Read by the architect:

- MCP authorization, version 2026-07-28: https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization
- MCP client registration: https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization/client-registration
- Claude, authentication for connectors: https://claude.com/docs/connectors/building/authentication
- ChatGPT Apps SDK, authentication: https://developers.openai.com/apps-sdk/build/auth
- App Store Review Guidelines (4.8, 5.1.1(v), 5.1.2(i)): https://developer.apple.com/app-store/review/guidelines/
- Google OAuth brand verification: https://developers.google.com/identity/protocols/oauth2/production-readiness/brand-verification

Read in phase 0 (section 11): the Claude and ChatGPT directory submission pages, Railway backup docs, the Apple Sign in with Apple and APNs pages, Google's brand-verification and policy pages, and the MCP SDK packages' source.

Still not re-checked, so treat as unverified: Google ID-token backend checks; Apple's privacy-label data-type definitions; Railway pricing beyond the Pro requirement for backups; Gmail and Calendar scope review rules.

---

## 11. Phase 0 findings (2026-12-12)

Each item gives the finding, then its evidence. [observed] means seen in a doc, a source tree, a read-only tool call or a run on 2026-12-12. D1 to D12 are unchanged except where item 1 and item 2 say a decision is pending.

### 1. D4 gate: the MCP SDK and the auth server (DECIDED by Brian, 2026-12-12: option A, own server)

- **The SDK is split.** [observed]
  - v1 `@modelcontextprotocol/sdk` 1.32.2 has a full authorization server, but its protocol stops at 2025-11-25.
  - v2 `@modelcontextprotocol/server` 2.5.0 (with `-express` 2.0.2 and `-node` 2.1.2) implements 2026-07-28 and still accepts 2025-11-25 and 2025-06-18, but has **no authorization server**.
  - The auth handlers live in `@modelcontextprotocol/server-legacy` 2.5.0, which npm describes as deprecated: use "a dedicated OAuth server in production".
- **Out of the box:** DCR, PKCE S256 only, `iss` (complete when the redirect happens inside `provider.authorize`, one line to add otherwise), the audience check, and `401` with `resource_metadata`. [observed]
- **Hand-written:** the CIMD fetcher (about 95 lines; no SDK package has server-side CIMD), the authorization-server metadata object (about 17 lines), the root protected-resource route (about 3), storing `resource` on the code and token (about 10), and refresh rotation (about 25). [observed]
- **Scripted flow:** 57 of 57 checks passed against the Railway spike.
- **Verdict.** Strict reading of phase 0 acceptance 2: **FAIL on CIMD**. Recommendation was **PASS with the named hand-written parts, and vendor `server-legacy`'s roughly 600 lines so we own them.** **Brian chose option A on 2026-12-12 (AskUserQuestion answer).**
- **Independent verdict** (Opus `verifier`, fresh context): skeleton PASS; spike claims PASS. The 57 of 57 flow was reproduced twice and the SDK facts were confirmed from package source. The `server-legacy` deprecation text is verbatim: "frozen copy of v1's SSE transport and OAuth Authorization Server helpers for migration purposes only… Will not receive new features". [observed]
- **Production requirements the verifier found in the CIMD template** (all carried into 7.4 and phase 2 acceptance 9): (HIGH) `redirect_uris` accept any scheme, including `javascript:`, `data:` and `vbscript:`; (warn) the 5-second timeout is socket inactivity only; (warn) the CIMD cache is unbounded; (note) the port is unrestricted and `Content-Type` is unchecked; (note) `isPrivateIp` misses IPv4-compatible IPv6 forms such as `::7f00:1`.
- **Not done, still open.** A real Claude (claude.ai web) connect: Brian must add the connector in claude.ai settings, because agent browser tools may not change Claude settings. A ChatGPT run: blocked on the plan question (Q7). Expected registration path for both is CIMD. Claude web's client ID is `https://claude.ai/oauth/mcp-oauth-client-metadata` (found by probing, not in the docs) [inferred-observed]; Claude Code's is `https://claude.ai/oauth/claude-code-client-metadata`; ChatGPT's is `https://chatgpt.com/oauth/client.json`, which declares `private_key_jwt` but lists no keys. The issuer carries a trailing slash from `issuer.href`; not yet confirmed with real Claude.
- **SDK nits to fix in our code:** a non-constant-time `client_secret` compare (line 437), a raw Zod message in the plain-PKCE error, and the token handler leaving `redirect_uri` and client binding to the provider.
- **Evidence:** `/Users/brian/AgentScratch/dormer-connect-spike/2026-12-12/evidence/flow-transcript-railway.txt` and `/Users/brian/AgentScratch/dormer-connect-spike/2026-12-12/evidence/sdk-source-evidence.txt`. Spec lines updated: R8, D4, 4.1, 5.1, 7.4, phase 0 and phase 1.

### 2. Railway backups need a Pro workspace (decided: not now; asked again before TestFlight)

- Backups are not automatic. Schedules: daily kept 6 days, weekly 27, monthly 89; retention is not configurable. Postgres point-in-time recovery exists, off by default, about 4 weeks. [observed]
- The Altai Ventures workspace is not Pro. `update-service-backup-schedule DAILY` was refused on staging and production Postgres. Both have 0 backups and 0 schedules. [observed]
- **Decided by Brian on 2026-12-12: no Pro upgrade for now.** The upgrade is asked again, with the exact current price from Railway's pricing page, before the first real user's data reaches the server (before the TestFlight beta). It is a phase 1 gate item and risk R17. Spec says "6 days (daily schedule) once Pro is enabled" and the privacy sentence is in 7.1.
- **Evidence:** `phase0-research-checklists.md` section C (side-session notes folder); https://docs.railway.com/volumes/backups; https://docs.railway.com/volumes/point-in-time-recovery.

### 3. Directory checklists (5.7, R16)

- Exact lists for Claude and ChatGPT are in 5.7. New items versus draft 6: ChatGPT display name and short description at 30 characters or fewer; a terms-of-service URL; the domain challenge route (4.3); 5 positive and 3 negative test cases plus a video; a reviewer account that works with no MFA or code (new **R16**, open); all three hints and a `title` on every tool; no upgrade call-to-action in the plugin; a host change means a new submission.
- Claude: a paid plan to submit (Brian's Ultra qualifies), an Owner on Team or Enterprise, `title` and hints, names of 64 characters or fewer, read and write as separate tools, latency 10 and 30 seconds, the listing fields, and the health badge thresholds. A test account is needed only on escalation, but policy section 3D asks for one.
- **Evidence:** `phase0-research-checklists.md` sections A and B.

### 4. Q7: ChatGPT testing plan (pending Brian's yes)

- The help article and the pricing page disagree (Q7). Cheapest documented: Business, $25 a month, one seat, monthly. Plus at $20 a month shows Developer mode, unconfirmed for custom servers with write tools. Nothing was bought.
- **Evidence:** `phase0-research-checklists.md` section B8.

### 5. Apple facts (3.3, 3.5, 4.3, 7.3, 7.4, phase 1)

- The server-to-server notification URL sits on the **primary App ID**, one per Sign in with Apple app group, not on a Services ID. Staging holds it while we build and it moves to production before release (7.3 item 7). The notification `aud` is the bundle ID, so environments cannot be told apart by it. [inferred]
- At most two Sign in with Apple keys per primary App ID: one shared key for both environments, the second slot kept for rotation. Event names: `email-enabled`, `email-disabled`, `consent-revoked`, `account-deleted`. Services IDs no longer need a domain verification file.
- App ID `FHMM5QB4KN` (`com.openclaw.landlordhours`, team `G68NLC3DA3`) already has `PUSH_NOTIFICATIONS` and `APPLE_ID_AUTH`. Only the entitlements file lacks them. Signing is Automatic with `-allowProvisioningUpdates`, so "new provisioning profiles (manual signing)" becomes "profiles regenerate automatically" [inferred]. `U6UK26UGZD` is a distribution certificate ID, not the team.
- APNs: three topic-specific keys (staging Sandbox, staging Production, production Production); variables `APNS_SANDBOX_KEY_*` and `APNS_PRODUCTION_KEY_*`.
- **Evidence:** `docs/specs/agent-connector-phase0-brian-steps.md`; https://developer.apple.com/help/account/capabilities/enabling-server-to-server-notifications; https://developer.apple.com/documentation/usernotifications/establishing-a-token-based-connection-to-apns.

### 6. Google (3.4)

- Separate Cloud projects for testing and production are required by policy. Staging stays in Testing status and needs no brand verification. A brand-verification pass stays valid for 7 days before you must publish. The privacy page must describe Google user data use before the brand check. The server accepts both the web and iOS client IDs as `aud` when the app sets `GIDServerClientID`. [inferred]
- **Evidence:** `docs/specs/agent-connector-phase0-brian-steps.md` steps 1 and 7; https://developers.google.com/identity/protocols/oauth2/production-readiness/policy-compliance; https://developers.google.com/identity/protocols/oauth2/production-readiness/brand-verification.

### 7. Hosts (Q1, 4.1)

- Staging `dormer-connect-staging.altaiventures.co`, production `dormer-connect.altaiventures.co`, DNS-only records, because DNS is on Cloudflare and Railway cannot serve two-level subdomains through the Cloudflare proxy without paid ACM. Until the custom domain is added, staging is `https://dormer-connect-staging.up.railway.app`.
- **Evidence:** `docs/specs/agent-connector-phase0-brian-steps.md` (why these host names).

### 8. Skeleton

- `/Users/brian/Projects/dormer-connect`: local git, commit `117f32f`, not pushed. Railway project `dormer-connect` (`0fe9bd8f-5aa3-4513-8336-d98507f2ad37`) with `staging` and `production` environments. Staging is deployed, `/healthz` returns 200 with the database ok. Production is configured, not deployed. The staging database password was rotated after it appeared in a local transcript. [observed]

### 9. Intake agreement with Log time v2 (6.1, 6.2, 6.3, 6.7, phase 2)

- Log time v2 builds `CaptureIntake` (landed on its branch at `abff8114`, not yet verified or merged; details in 6.7) and adds `TimeEntry.sourceText` (its production schema deploy is a release prerequisite). The connector adds `agent(label:entryId:)` and the `.agent` cases in phase 2, and no longer lists `sourceText` in its own work. The confirm sheet line is generic: "From <label> · <date and time>" (r3 source-line contract, 6.3). Source keys are unchanged. Spouse with tracking off stays Spouse and unconfirmable (that track tests it).
- **Evidence:** `intake-agreement-connector.md` in the side-session notes folder; the final signature will be in `intake-contract.md` there.

### 10. Plan and estimate changes (1, 9)

| Change | Effect |
|---|---|
| Drop the manual-profile work (capabilities already on the App ID; automatic signing) | minus 0.5 day |
| Vendor and own `server-legacy`'s handlers, plus CIMD hardening tests | plus 1 to 2 days |
| ChatGPT listing items in phase 3 (terms page, domain challenge, test cases, video, review-friendly demo login) | plus 1 to 2 days |
| Notification-URL switch added to the release checklist | no change in days |

Net total for phases 0 to 3: **about 40 to 52 agent-days** [estimate].

### 11. Tool results for expected states (5.4, 5.5, 9), 2026-12-13

- **Change:** `check_hours` returns `no_totals_yet` and `year_not_available`, and `log_activity` returns `spouse_off`, as normal results (no `isError`) with `structuredContent {status, message}`. The `outputSchema` of both tools is `anyOf` the spec output or `{status, message}`. Messages are unchanged.
- **Still `isError`:** bad input, `date_in_future`, `text_empty`, `insufficient_scope` and the four `limit_*` codes.
- **Unchanged:** the personal-key REST API still returns `spouse_off` as an HTTP error.
- **Why:** claude.ai showed "Failed" for an expected state. [source: dormer-connect commit `d876555`]

### 12. Analytics never linked to an account (2026-12-14)

- **Decision (Brian, 2026-12-14):** Dormer analytics (PostHog) are never linked to a person or an account. Neither the connector server nor the app sends an account ID, email or any other stable account identifier to PostHog.
- **Sections changed:** 6.5 (the PostHog step in account deletion is now "nothing"), 7.1 (the deletion sentence no longer mentions PostHog; the privacy policy still states three sentences), 7.2 (adds that no event carries an account identifier), and the phase 1 acceptance item for Delete account (no PostHog clause).
- **Why:** Brian's decision, for privacy. With no link, there are no account-linked PostHog properties to clear on deletion.
- **Server state:** the dormer-connect server has no PostHog code. `grep -rniE 'posthog|analytics' src` in dormer-connect returns nothing. [observed 2026-12-14]

### Open after phase 0

- Brian: the ChatGPT plan, adding the connector in claude.ai for the real connect run, and the console steps in `docs/specs/agent-connector-phase0-brian-steps.md`.
- Agents: the real Claude and ChatGPT runs once the connector is added, and a choice for R16.
