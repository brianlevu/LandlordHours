# Agent connector, phase 0: Brian's console steps

_Written 2026-12-12 for `docs/specs/agent-connector-spec.md` (sections 3.3 to 3.5, 4.1, 7.3, 7.4, 9 phase 0, Q1). Each fact is marked **[observed]** (seen today in a doc, the repo or a read-only `asc`, `dig` or Railway call) or **[inferred]** (a judgment, not checked). Sources are listed at the end._

## Read this first

- These steps need your hands. Agents can't sign in to these consoles for you.
- **Never paste a secret into chat or git.** Secrets are the two kinds of Apple `.p8` files and the Google web client secrets. Save each one as a file in `~/.config/dormer-connect/` with the exact command given. Agents copy them into Railway without printing them.
- **Send back only the IDs listed under "Send back".** IDs such as client IDs and key IDs are not secret on their own.
- Steps are in the order that unblocks the phase 0 spike soonest. Steps 1 and 2 unblock the spike. Steps 3 to 6 unblock phase 1. Step 7 can wait until the privacy page is updated.

## Values used everywhere

| Item | Value | Source |
|---|---|---|
| Apple Team ID | `G68NLC3DA3` | [observed] `project.yml`, `fastlane/Appfile`, and the `seedId` from `asc bundle-ids list`. `U6UK26UGZD` is a distribution **certificate** ID, not the team. |
| App bundle ID (primary App ID) | `com.openclaw.landlordhours` | [observed] `project.yml` line 88; App ID resource `FHMM5QB4KN`, named "XC com openclaw landlordhours" (Xcode-managed) |
| App Store ID | `6759508794` | [observed] `asc apps list` |
| iCloud container | `iCloud.com.openclaw.landlordhours` | [observed] `LandlordHours.entitlements` |
| Staging host | `dormer-connect-staging.altaiventures.co` | Chosen below |
| Production host | `dormer-connect.altaiventures.co` | Chosen below |
| Staging Services ID | `com.openclaw.landlordhours.connect.staging` | Chosen |
| Production Services ID | `com.openclaw.landlordhours.connect` | Chosen |
| Railway project | `dormer-connect` (staging and production environments, service `dormer-connect`, no domains yet) | [observed] Railway, 2026-12-12 |
| Privacy policy | `https://altaiventures.co/products/dormer/privacy/` (returns 200) | [observed] `metadata/` and `curl` |

### Why these host names

- `altaiventures.co` DNS is on Cloudflare (`izabella` and `thomas.ns.cloudflare.com`). [observed: `dig NS`]
- Railway says that behind Cloudflare's proxy you can't use a host deeper than one level below the domain without a paid Cloudflare add-on. [observed: Railway docs] So `connect.dormer.altaiventures.co` is out. A one-level host such as `dormer-connect.altaiventures.co` works either way.
- We set the records to **DNS only (grey cloud)**. Railway then issues the certificate itself. The orange cloud would make us switch the whole zone's SSL mode to "Full", which also touches the marketing site. [observed: Railway docs say Full, not Full (strict), when proxied] [inferred: zone-wide effect]
- The same domain already holds the privacy policy, which Google's brand check needs. [observed]

### What the App ID already has (no change needed)

`asc bundle-ids capabilities list` for `com.openclaw.landlordhours` shows [observed]:
`IN_APP_PURCHASE`, `PUSH_NOTIFICATIONS`, `PRIVATE_CLOUD_COMPUTE`, `APPLE_ID_AUTH` (Sign in with Apple, set as **primary** App ID consent), `ICLOUD`, `APP_GROUPS`.

So Push Notifications and Sign in with Apple are **already on the App ID**. Only the app's entitlements file lacks them (no `aps-environment`, no `com.apple.developer.applesignin`). [observed] The project uses automatic signing, and the `release` lane passes `-allowProvisioningUpdates`. So the build makes the new profiles itself. You don't need to make profiles by hand. [observed: `project.yml` `CODE_SIGN_STYLE: Automatic`; `fastlane/Fastfile` lines 8 and 56] [inferred: Xcode regenerates the managed profile when the entitlement appears]

---

## Step 0. One-time folder for secrets (1 minute)

**Why:** one private place for the key files, never in git.

Run in Terminal:

```bash
mkdir -p ~/.config/dormer-connect && chmod 700 ~/.config/dormer-connect
```

**Send back:** nothing.

---

## Step 1. Google: staging project and its two clients (15 minutes) — unblocks the spike

**Why:** the spike's sign-in page uses Google. Google's policy **requires separate projects for testing and production**, so staging gets its own project. [observed: Google policy-compliance page] The staging project stays in **Testing** status. It needs no brand check and only listed test users can sign in. [observed: brand-verification page]

Use the Google account you want to own Dormer's Google setup. Use the same account in step 7.

1. Open https://console.cloud.google.com/projectcreate
   - Project name: `Dormer Connect Staging`
   - Organization / location: leave the default.
   - Click **Create**. No billing account is needed for sign-in. [inferred]
2. With that project selected, open **Google Auth Platform** (left menu, or https://console.cloud.google.com/auth/overview). Click **Get started**.
   - **App name:** `Dormer Staging`
   - **User support email:** your email.
   - **Audience:** **External**.
   - **Contact information:** your email.
   - Agree to the Google API Services User Data Policy, then **Create**.
3. **Google Auth Platform › Audience.** Leave **Publishing status: Testing**. Under **Test users**, click **Add users** and add every Google account that will test (yours, Dina's if she tests, any demo account).
4. **Google Auth Platform › Data Access › Add or remove scopes.** Tick only:
   - `openid`
   - `.../auth/userinfo.email`
   - `.../auth/userinfo.profile`
   Click **Update**, then **Save**.
5. **Google Auth Platform › Clients › Create client.**
   - Application type: **Web application**
   - Name: `Dormer Connect Staging Web`
   - Authorized JavaScript origins: leave empty.
   - Authorized redirect URIs: `https://dormer-connect-staging.altaiventures.co/oauth/google/callback`
   - Click **Create**.
   - The secret is shown **once**. [observed: Google Cloud help] Click the copy icon next to **Client secret**, then run in Terminal:
     ```bash
     pbpaste > ~/.config/dormer-connect/google-staging-web-client-secret && chmod 600 ~/.config/dormer-connect/google-staging-web-client-secret && pbcopy < /dev/null
     ```
6. **Clients › Create client** again.
   - Application type: **iOS**
   - Name: `Dormer iOS Staging`
   - Bundle ID: `com.openclaw.landlordhours`
   - App Store ID: `6759508794`
   - Team ID: `G68NLC3DA3`
   - Click **Create**.
   - **Open question:** Google may refuse the same bundle ID in two projects. [inferred, not checked] If it does, stop and tell the agent the exact error text.

**Send back (not secret):**
- Staging project ID (shown on the dashboard, for example `dormer-connect-staging-123456`)
- `GOOGLE_WEB_CLIENT_ID` for staging (ends in `.apps.googleusercontent.com`)
- `GOOGLE_IOS_CLIENT_ID` for staging

**Where it lives:** Railway `staging` variables `GOOGLE_WEB_CLIENT_ID`, `GOOGLE_WEB_CLIENT_SECRET` (from the file), `GOOGLE_IOS_CLIENT_ID`.

**What agents do after:** load the three staging variables into Railway, put the iOS client ID and its reversed URL scheme into the Debug build settings, and start the spike's Google sign-in.

---

## Step 2. DNS for both hosts (10 minutes, after the agent sends the records)

**Why:** each host needs a Railway CNAME and a Railway TXT record. Railway says both are required; without the TXT the host returns 404. [observed: Railway docs]

**Agent first:** the agent adds `dormer-connect-staging.altaiventures.co` to the `staging` environment and `dormer-connect.altaiventures.co` to `production`, then sends you the exact records. The record values are made by Railway at that moment, so they can't be filled in here. [observed: Railway docs say to copy the values from the dashboard]

Then:

1. Open https://dash.cloudflare.com, pick **altaiventures.co**, then **DNS › Records › Add record**.
2. For each host, add the **CNAME** the agent sent:
   - Name: `dormer-connect-staging` (and `dormer-connect` for production)
   - Target: the value the agent sent
   - **Proxy status: DNS only (grey cloud)**
3. Add each **TXT** record the agent sent, exactly as given.
4. Don't change **SSL/TLS** settings, and don't remove the existing `google-site-verification` or `apple-domain-verification` TXT records. [observed: both exist on `altaiventures.co`]

**Send back:** "DNS added."

**What agents do after:** wait for Railway's certificate (Railway says within an hour [observed]), then check `https://dormer-connect-staging.altaiventures.co/healthz`.

---

## Step 3. Apple: two Services IDs for web sign-in (15 minutes)

**Why:** the web sign-in page used by Claude and ChatGPT needs a Services ID. Grouping it with the app's primary App ID gives the same user the same Apple `sub` on the web and in the app. [observed: Apple says grouping means users consent once per group; same `sub` inferred from that] The App ID is already a primary App ID for Sign in with Apple. [observed: `asc`]

Apple lets one Services ID hold up to 100 website URLs for an organization, so one could hold both hosts. [observed] We still use two, so a staging token can never pass the production `aud` check. [inferred: design choice]

Apple no longer asks you to upload a verification file for these domains. [observed: Apple help page]

Do this twice, once per row:

| | Description | Identifier | Domain | Return URL |
|---|---|---|---|---|
| Staging | `Dormer Staging` | `com.openclaw.landlordhours.connect.staging` | `dormer-connect-staging.altaiventures.co` | `https://dormer-connect-staging.altaiventures.co/oauth/apple/callback` |
| Production | `Dormer` | `com.openclaw.landlordhours.connect` | `dormer-connect.altaiventures.co` | `https://dormer-connect.altaiventures.co/oauth/apple/callback` |

1. Open https://developer.apple.com/account/resources/identifiers/list (team **Altai Ventures LLC**, `G68NLC3DA3`).
2. Click **+**, choose **Services IDs**, **Continue**.
3. Enter the **Description** and **Identifier** from the table. **Continue**, then **Register**.
4. Click the new Services ID in the list. Tick **Sign in with Apple**, then **Configure**.
5. **Primary App ID:** choose `com.openclaw.landlordhours` (shown as "XC com openclaw landlordhours"). This is the grouping step.
6. **Domains and Subdomains:** the domain from the table.
7. **Return URLs:** the return URL from the table.
8. **Next**, **Done**, **Continue**, **Save**.

**Send back:** "Services IDs made." (The identifiers are already fixed above.)

**Where it lives:** Railway `staging` `APPLE_SERVICES_ID=com.openclaw.landlordhours.connect.staging`; `production` `APPLE_SERVICES_ID=com.openclaw.landlordhours.connect`. Agents set these; they are not secret.

**What agents do after:** wire the web Apple button on the consent page and its `/oauth/apple/callback` handler.

---

## Step 4. Apple: one Sign in with Apple key (5 minutes)

**Why:** the server signs a short-lived client secret with this key each time it talks to Apple. [observed: Apple says the key signs developer tokens, with its key ID in the header]

**One key for both environments, not two.** Apple ties this key to the primary App ID and its group, and allows at most **two** keys per primary App ID. [observed] Both Services IDs sit in the same group, so a second "staging" key could sign for production anyway. [inferred] Keeping the second slot free lets us rotate without an outage. Before you start, look at the **Keys** list: if an old Sign in with Apple key from the 2.x days exists, tell the agent its name and key ID (don't revoke it yet).

1. Open https://developer.apple.com/account/resources/authkeys/list. Click **+**.
2. **Key Name:** `Dormer Sign in with Apple`
3. Tick **Sign in with Apple** only. Click **Configure**, choose primary App ID `com.openclaw.landlordhours`, **Save**.
4. **Continue**, **Register**.
5. Note the **Key ID** (10 characters). Click **Download**. You can download it **only once**. [observed]
6. Run in Terminal (it moves the newest `AuthKey_*.p8` from Downloads):
   ```bash
   f="$(ls -t ~/Downloads/AuthKey_*.p8 | head -1)" && mv "$f" ~/.config/dormer-connect/apple-signin-key.p8 && chmod 600 ~/.config/dormer-connect/apple-signin-key.p8 && ls -l ~/.config/dormer-connect/apple-signin-key.p8
   ```

**Send back:** the Key ID.

**Where it lives:** both Railway environments: `APPLE_SIGNIN_KEY_P8` (file contents), `APPLE_SIGNIN_KEY_ID`, `APPLE_TEAM_ID=G68NLC3DA3`.

**What agents do after:** load the variables into both environments and test a client-secret exchange on staging.

---

## Step 5. Apple: the notification URL on the App ID (3 minutes)

**Why:** Apple tells us when a user stops using Sign in with Apple with Dormer or deletes their Apple account. [observed: event types `email-disabled`, `email-enabled`, `consent-revoked`, `account-deleted`]

**This URL lives on the primary App ID, not on a Services ID.** Apple allows only **one URL per app group**. [observed: Apple account help and the Sign in with Apple docs] So staging and production can't both receive these at once. We point it at **staging** while we build. Before the public release, step 8 moves it to production.

1. Open https://developer.apple.com/account/resources/identifiers/list and click **XC com openclaw landlordhours** (`com.openclaw.landlordhours`).
2. Scroll to **Sign in with Apple** (already ticked). Click **Edit** or **Configure**.
3. Leave **Enable as a primary App ID** as it is.
4. **Server-to-Server Notification Endpoint:** `https://dormer-connect-staging.altaiventures.co/apple/notifications`
5. **Save**. If Apple warns that the change affects existing users, read it and tell the agent the text before you confirm.

**Send back:** "Notification URL set to staging."

**What agents do after:** build `POST /apple/notifications` on staging and test it by revoking a test user's token, which Apple's forum says sends `consent-revoked`. [observed: Apple forum, not official docs]

---

## Step 6. Apple: push keys (10 minutes)

**Why:** the server wakes the app when an agent item arrives. Apple's push keys now work in **one** environment each (Sandbox or Production), and Apple recommends separate keys per environment. [observed] Debug builds from Xcode use Sandbox. TestFlight and App Store builds use Production. [inferred: standard `aps-environment` behaviour] The spec points Debug and TestFlight-internal builds at staging (4.1). So staging needs **both** environments and production needs only Production.

We use **topic-specific** keys limited to the Dormer bundle ID. Apple allows 200 per environment. Team-scoped keys allow only two per environment for the whole team, and your other apps may already use them. [observed: limits; inferred: other apps' use]

Make three keys. For each one:

| Key name | Environment | Saved as | Railway environment and variables |
|---|---|---|---|
| `Dormer Push Sandbox (staging)` | Sandbox | `~/.config/dormer-connect/apns-sandbox-staging.p8` | `staging`: `APNS_SANDBOX_KEY_P8`, `APNS_SANDBOX_KEY_ID` |
| `Dormer Push Production (staging)` | Production | `~/.config/dormer-connect/apns-production-staging.p8` | `staging`: `APNS_PRODUCTION_KEY_P8`, `APNS_PRODUCTION_KEY_ID` |
| `Dormer Push Production` | Production | `~/.config/dormer-connect/apns-production.p8` | `production`: `APNS_PRODUCTION_KEY_P8`, `APNS_PRODUCTION_KEY_ID` |

1. Open https://developer.apple.com/account/resources/authkeys/list. Click **+**.
2. **Key Name:** from the table.
3. Tick **Apple Push Notifications service (APNs)** only. Click **Configure**.
4. **Environment:** from the table. **Key type:** **Topic Specific**. **Topic:** `com.openclaw.landlordhours`. **Save**.
   - If the page only offers "Sandbox & Production" or "Team Scoped", stop and tell the agent what you see.
5. **Continue**, **Register**, note the **Key ID**, **Download** (only once).
6. Move it with the matching command (run right after each download):
   ```bash
   f="$(ls -t ~/Downloads/AuthKey_*.p8 | head -1)" && mv "$f" ~/.config/dormer-connect/apns-sandbox-staging.p8 && chmod 600 ~/.config/dormer-connect/apns-sandbox-staging.p8
   ```
   ```bash
   f="$(ls -t ~/Downloads/AuthKey_*.p8 | head -1)" && mv "$f" ~/.config/dormer-connect/apns-production-staging.p8 && chmod 600 ~/.config/dormer-connect/apns-production-staging.p8
   ```
   ```bash
   f="$(ls -t ~/Downloads/AuthKey_*.p8 | head -1)" && mv "$f" ~/.config/dormer-connect/apns-production.p8 && chmod 600 ~/.config/dormer-connect/apns-production.p8
   ```

We keep push and Sign in with Apple on **separate** keys. Apple's key page lets you tick several services, but it doesn't say whether the new environment-limited push keys can share with Sign in with Apple. [observed: page is silent] Separate keys also rotate separately. [inferred]

**Push capability on the App ID:** already on. [observed: `PUSH_NOTIFICATIONS` in `asc`] Nothing to tick. Agents add `aps-environment` to `LandlordHours.entitlements` in phase 1; the automatic-signing build makes the new profiles. [observed: automatic signing; inferred: regeneration]

**Send back:** the three Key IDs, each with its key name.

**What agents do after:** load the keys into Railway, set `APNS_TOPIC=com.openclaw.landlordhours` in both environments, and in phase 1 send a silent push from staging to a test device build (phase 1 acceptance 7).

---

## Step 7. Google: production project and brand check (20 minutes, then up to 3 business days)

**Why:** public users need a Published app. A Published External app that shows a name or logo needs brand verification. [observed] Automatic review takes minutes; manual review takes 2 to 3 business days. [observed]

**Wait for one thing first:** the privacy policy must say how Dormer uses Google user data. [observed: brand-verification page] Today's Dormer privacy page predates sign-in. [inferred] The agent will update it in the altaiventures repo and tell you when it's live. You can do 7.1 to 7.6 now and 7.7 after.

1. **Check Search Console ownership.** `altaiventures.co` already has a `google-site-verification` TXT record. [observed: `dig TXT`] Open https://search.google.com/search-console with the Google account from step 1. If the **Domain** property `altaiventures.co` is listed and you are an **Owner**, you are done here. If not, click **Add property › Domain**, enter `altaiventures.co`, add the TXT record it gives in Cloudflare (DNS only, keep the old one), and click **Verify**. Google says to leave the record in place. [observed]
2. Create the project at https://console.cloud.google.com/projectcreate. Name: `Dormer Connect`.
3. **Google Auth Platform › Get started.**
   - App name: `Dormer`
   - User support email: your email
   - Audience: **External**
   - Contact information: your email
4. **Google Auth Platform › Branding.**
   - App logo: the Dormer app icon, 120 × 120 PNG (the agent can export one; ask).
   - Application home page: `https://altaiventures.co/products/dormer/`
   - Application privacy policy link: `https://altaiventures.co/products/dormer/privacy/`
   - Application terms of service link: leave empty (no terms page exists; `/products/dormer/terms/` returns 404). [observed]
   - **Authorized domains:** `altaiventures.co`
   - Developer contact email: your email. **Save**.
5. **Data Access › Add or remove scopes:** `openid`, `.../auth/userinfo.email`, `.../auth/userinfo.profile` only. **Save**.
6. **Clients › Create client** twice:
   - **Web application**, name `Dormer Connect Web`, redirect URI `https://dormer-connect.altaiventures.co/oauth/google/callback`. Copy the secret, then run:
     ```bash
     pbpaste > ~/.config/dormer-connect/google-production-web-client-secret && chmod 600 ~/.config/dormer-connect/google-production-web-client-secret && pbcopy < /dev/null
     ```
   - **iOS**, name `Dormer iOS`, bundle ID `com.openclaw.landlordhours`, App Store ID `6759508794`, Team ID `G68NLC3DA3`.
7. After the agent says the privacy page is live: **Google Auth Platform › Verification Center › Verify branding**. When it passes, go to **Audience** and click **Publish app** within 7 days. A pass is good for 7 days only. [observed]

**Send back:** production project ID, production `GOOGLE_WEB_CLIENT_ID`, production `GOOGLE_IOS_CLIENT_ID`, and the brand-check result (passed, or "manual review").

**Where it lives:** Railway `production` `GOOGLE_WEB_CLIENT_ID`, `GOOGLE_WEB_CLIENT_SECRET` (from the file), `GOOGLE_IOS_CLIENT_ID`.

**What agents do after:** load the production variables and put the production iOS client ID into the Release build settings.

---

## Step 8. Later, before the public release: move the Apple notification URL (2 minutes)

**Why:** only one URL per app group (step 5). Public users' events must reach production.

1. Same place as step 5: **XC com openclaw landlordhours › Sign in with Apple › Edit**.
2. Change the endpoint to `https://dormer-connect.altaiventures.co/apple/notifications`. **Save**.

After this, staging no longer gets Apple notifications. Staging tests of that path use a short switch back, done by you on request. [inferred]

**Send back:** "Notification URL set to production."

---

## How the secrets get into Railway (agents, not you)

Agents pipe each file in over stdin, so the value never appears in a command line or in output, for example:

```bash
railway variable set APPLE_SIGNIN_KEY_P8 --stdin --project 0fe9bd8f-5aa3-4513-8336-d98507f2ad37 --service dormer-connect --environment staging --skip-deploys < ~/.config/dormer-connect/apple-signin-key.p8
```

If you'd rather paste them yourself: Railway › `dormer-connect` › pick the environment › service `dormer-connect` › **Variables** › **New Variable**, using the names in each step.

### Full variable list

| Variable | staging | production | Secret? |
|---|---|---|---|
| `APPLE_TEAM_ID` | `G68NLC3DA3` | `G68NLC3DA3` | no |
| `APPLE_BUNDLE_ID` | `com.openclaw.landlordhours` | same | no |
| `APPLE_SERVICES_ID` | `com.openclaw.landlordhours.connect.staging` | `com.openclaw.landlordhours.connect` | no |
| `APPLE_SIGNIN_KEY_ID` | step 4 | same key | no |
| `APPLE_SIGNIN_KEY_P8` | `apple-signin-key.p8` | same file | **yes** |
| `APNS_TOPIC` | `com.openclaw.landlordhours` | same | no |
| `APNS_SANDBOX_KEY_ID` / `_P8` | step 6 row 1 | not set | P8 **yes** |
| `APNS_PRODUCTION_KEY_ID` / `_P8` | step 6 row 2 | step 6 row 3 | P8 **yes** |
| `GOOGLE_WEB_CLIENT_ID` | step 1 | step 7 | no |
| `GOOGLE_WEB_CLIENT_SECRET` | `google-staging-web-client-secret` | `google-production-web-client-secret` | **yes** |
| `GOOGLE_IOS_CLIENT_ID` | step 1 | step 7 | no |
| `PUBLIC_BASE_URL` | `https://dormer-connect-staging.altaiventures.co` | `https://dormer-connect.altaiventures.co` | no |

Note for builders: when the app sets `GIDServerClientID`, the Google ID token's `aud` may be the **web** client ID, not the iOS one. Accept both IDs of the matching environment. [inferred, check at build]

## Open questions

1. Does Google accept an iOS client with bundle ID `com.openclaw.landlordhours` in both projects? (Step 1.6; unknown until tried.)
2. Is there an old Sign in with Apple key from 2.x in the Keys list? It would use one of the two slots. (Step 4.)
3. Does the push key page offer **Topic Specific** for a single environment, as Apple's docs say? (Step 6.4.)
4. Which Google account owns the existing `altaiventures.co` Search Console verification? (Step 7.1.)

## Spec lines these steps correct

- 3.5: "The Services ID registers `POST /apple/notifications`." Apple: the endpoint "can only be registered on a primary App ID", one URL per app group. Phase 0's "the notification URL on each" is not possible.
- 3.4: "One project with three OAuth clients." Google: "Google's OAuth policies require separate projects for testing and production."
- 3.3, 3.5, 7.3 and phase 1: "adds the Push Notifications capability to the App ID" and "Sign in with Apple capability goes back on the App ID". Both are already on the App ID. Signing is automatic, not manual.
- 3.5 and 7.4: a separate Sign in with Apple key per environment. Apple allows two per primary App ID; one shared key keeps a rotation slot.
- 4.1: `connect.dormer.<domain>` is two levels deep; Cloudflare's proxy can't serve it without a paid add-on. One-level hosts are used instead.

## Sources (read 2026-12-12)

- Apple, Configure Sign in with Apple for the web: https://developer.apple.com/help/account/capabilities/configure-sign-in-with-apple-for-the-web
- Apple, Enabling server-to-server notifications: https://developer.apple.com/help/account/capabilities/enabling-server-to-server-notifications
- Apple, Configuring your environment for Sign in with Apple (two keys per primary app; one notification URL per group): https://developer.apple.com/documentation/signinwithapple/configuring-your-environment-for-sign-in-with-apple
- Apple, Processing changes for Sign in with Apple accounts (event types): https://developer.apple.com/documentation/signinwithapple/processing-changes-for-sign-in-with-apple-accounts
- Apple, Create a private key (download once; environment and scope choice): https://developer.apple.com/help/account/keys/create-a-private-key
- Apple, Establishing a token-based connection to APNs (key environments and limits): https://developer.apple.com/documentation/usernotifications/establishing-a-token-based-connection-to-apns
- Apple forum, revoke triggers `consent-revoked`: https://developer.apple.com/forums/thread/830681
- Google, Brand verification: https://developers.google.com/identity/protocols/oauth2/production-readiness/brand-verification
- Google, Policy compliance (separate projects): https://developers.google.com/identity/protocols/oauth2/production-readiness/policy-compliance
- Google, Manage OAuth clients (secret shown once; redirect rules; iOS fields): https://support.google.com/cloud/answer/15549257
- Google, Sign-In for iOS setup: https://developers.google.com/identity/sign-in/ios/start-integrating
- Google, Search Console verification: https://support.google.com/webmasters/answer/9008080
- Railway, Working with domains (CNAME + TXT, Cloudflare depth and SSL, cert timing, plan limits): https://docs.railway.com/networking/domains/working-with-domains
- Repo: `project.yml`, `fastlane/Appfile`, `fastlane/Fastfile`, `LandlordHours.entitlements`, `metadata/`
- Read-only calls: `asc bundle-ids list`, `asc bundle-ids capabilities list --bundle FHMM5QB4KN`, `asc certificates list`, `asc apps list`, `dig NS/TXT altaiventures.co`, Railway project `dormer-connect` services and domains.
