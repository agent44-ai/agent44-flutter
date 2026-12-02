# agent44 Flutter SDK: Pre-Launch Checklist

| | |
|---|---|
| **Project** | `agent44` Flutter package (pub.dev SDK for iOS and Android), version `0.2.0` + Unreleased changes |
| **Audited** | 2026-11-21, commit `fbf8073` on `claude/magical-cori-50cbtw` |
| **Scope** | `lib/` (57 Dart files, ~7,000 lines), `test/`, `example/`, `README.md`, `CHANGELOG.md`, `doc/api-additions.md`, `pubspec.yaml`, CI workflow |
| **Out of scope** | The agent44 backend (`api.agent44.ai`) and dashboard. They are not in this repository. Items that depend on them are marked **[Verify]**. |

> **How to use this document:** work top to bottom through the [main checklist](#2-launch-checklist). Change the **Status** cell as you go (`Not Started` → `In Progress` → `Completed` / `Not Applicable`) and tick the box in the [launch blocker tracker](#3-launch-blockers).

---

## Progress update (2026-11-21, later the same day)

Eighteen items were worked on, each by a separate subagent. The SDK changes are merged on `claude/magical-cori-50cbtw`, and format, analyze and **all 141 tests** pass on the merged code (up from 77). The backend (`harithwick/agent44-nextjs`) was checked read-only; nothing was changed there.

| Result | Items |
|---|---|
| **Completed** | LR-05 (now **0.3.0**; nothing was ever published), LR-08, LR-13, LR-15, LR-16, LR-17, LR-18, LR-22, LR-32, LR-41, LR-42, LR-44 (coverage 80.8 % → 86.8 %) |
| **In progress** | LR-09 (SDK done; the dashboard still lets force updates go live with no store link, now LR-51) · LR-14 (Flutter floor raised to 3.38.1 and verified on a real 3.38.1 SDK; raising `environment.sdk` to `^3.10.0` changes the formatter style, so do it as a separate commit) · LR-21 (help reads fixed; the rest needs the server changes in LR-52) · LR-30 (migrating now would drop Flutter 3.38–3.46 and change public types; a plan exists, and it led to LR-47) |
| **Checked, failing** | LR-01 (most of the 0.2.0 server additions are missing) · LR-02 (identity verification doesn't exist on the server) · LR-03 (limits are per contact only, and contacts are free to create) |
| **New findings** | LR-47 to LR-54, three of them launch blockers: LR-47, LR-48, LR-50 |

### Second round (same day)

Ten more items, again one subagent per group. The SDK work is merged on `claude/magical-cori-50cbtw`, where format, analyze, **all 167 tests**, the example's analyze, the new `test_material_ui` package (13 tests) and the publish dry-run (0 warnings) pass.

| Result | Items |
|---|---|
| **Completed (SDK)** | LR-11 (`configure()` never stops the app in release builds), LR-12 (the chat opens at once; no duplicate screens), LR-19 (README: data the SDK collects), LR-24 (Android and iOS builds of the example in CI; Android built for real here), LR-28 (`SecureIdentityStorage`, opt-in, plus backup rules), LR-30 (stay on `flutter/material`, as decided; weekly job on Flutter beta and master), LR-35 (refused attachments explained), LR-47 (works in `material_ui` apps) |
| **Done on a backend branch, not merged or deployed** (both since merged to main; LR-53 confirmed live in the fifth round) | LR-51 and LR-53, on `claude/pre-launch-fixes` in `agent44-nextjs` (typecheck, 492 unit tests and the build pass; the new form fields haven't been checked in a browser) |
| **Completed (packaging)** | LR-14 (`environment.sdk: ^3.10.0`, the tall-style reformat, and the `minimum` CI job fixed: analyze, test and the format check all pass on Flutter 3.38.1) |

### Third round (backend High items)

LR-04, LR-49 and LR-10 were worked on in `agent44-nextjs`, merged together on branch `claude/backend-high-items` (typecheck, 633 unit tests and the build pass). It is not merged to main or deployed. The backend repo's own `PRE_LAUNCH_CHECKLIST.md` tracks them as SEC-20, LR-49, OPS-01/04/06/08 and SEC-08.

- **LR-04:** PDF and text uploads are checked byte by byte; PDFs and text are served as downloads with cleaned file names; every attachment write goes through `saveAttachment()`. No malware scanning at launch, with the reasoning written down. Still to do: check in a browser.
- **LR-49:** push sign-out, in-app message events and chat replies are limited to the key's own app. Cross-app conversation access is unchanged and written up as an open decision; the recommended fix is identity verification (LR-02). (Decided in the fifth round: keep cross-app access; LR-02 closes it.)
- **LR-10:** push credentials are confirmed encrypted and never exposed. Added `/health` and `/health/deep` for uptime monitors, request log lines for 401/403/429/5xx and slow responses, and a runbook (`docs/features/operations.md`). **The Supabase organization is on the Free plan: no restorable backups or point-in-time recovery.** The other manual steps are in the runbook.

### Fourth round (LR-03, LR-06, LR-07, LR-48)

- **SDK, on main:** LR-06 (Ask AI never leaks a stream error; failed state with "Try again") and LR-07 (a reply tap that launched the app opens its conversation) are completed. 186 tests pass.
- **LR-48, on backend main (`0b53b1c`):** fixed. An email set through the SDK or messenger no longer decides where inbound mail goes; mail and imports only join email-channel or imported contacts; the API never returns email conversations; identify can't change the email of a contact with email conversations. No migration. Left: a browser check of the contact panel ("Email given by the app, not verified", "Same email") and an end-to-end test with a real `.eml`.
- **LR-03, on backend main (`0df217a`):** mostly fixed by the other session; this round added rate limits to three write routes (plus a test that fails if any public write route skips one), the 10-a-day conversation cap on in-app chat replies, capped upload body reads, and a 200-key cap on contact attributes. The attribute-cap migration `20261121210000_contact_attribute_cap.sql` is **applied to the live project** (checked against its file's MD5 and recorded under its file version). Still open: an upload quota and cleanup of unclaimed uploads (ABU-06), a per-IP daily AI quota and a per-org/platform AI spend cap, and limits on the help feedback/event functions (ABU-07).

### Fifth round (LR-45, LR-49, LR-52, LR-53)

One subagent per item.

- **LR-45, SDK (`3cfbea1`):** completed. Every public call's dartdoc says what it throws; README has an "Error handling" section. Format, analyze and 186 tests pass on Flutter 3.38.1. New finding: **LR-55** (a non-JSON 200 throws `FormatException`, not `Agent44Exception`).
- **LR-53:** completed. The heartbeat is on backend main and live: a production Ask AI request got `{"status":"thinking"}` as its first line after 0.98 s.
- **LR-52, backend (`27b149f`):** help routes read `X-A44-User-Id`, and `DELETE /v1/push/devices` takes the token in a JSON body; old forms still work. Typecheck, 802 unit tests and the build pass. Merged to main and deployed the same day (production `DELETE /v1/push/devices` answers), so LR-52 is completed and LR-21 is unblocked.
- **LR-49:** completed. Decision: keep cross-app conversation access and close the gap with identity verification (LR-02). Written into the backend docs.

### Sixth round (all Low items)

Five SDK subagents in separate worktrees, then one each for the server and SDK halves of LR-38. Merged on `claude/youthful-cray-nv4vhh`: format, analyze and **220 tests** pass.

- **Completed:** LR-31, LR-33, LR-34, LR-36, LR-37, LR-39 (new `deepLinkSchemes` option), LR-40, LR-43, LR-54.
- **LR-38:** completed. SDK done; the server half (`before`/`before_id` paging, `has_more`) is on backend main (`3fcd60c`, after merging main: typecheck, 829 unit tests and the build pass). Older servers keep the old behaviour.
- **LR-46:** support channels and version policy written; a status page doesn't exist yet.
- **New:** LR-56, the repository is private, so pub.dev's links and the issue tracker are dead.

**Updated assessment: 60 / 100.** The SDK is in much better shape than this morning. The overall score drops because the three backend items that couldn't be checked before have now been checked, and they fail. LR-02 and LR-48 together mean that anyone who has an app's public key can read a user's support history, given that user's id or just their email address. **Don't launch until the backend blockers (LR-01, LR-02, LR-03, LR-48, LR-50) are fixed.** Four SDK blockers remain: LR-06 and LR-07 weren't in this round, LR-47 is new, and LR-09 still needs its dashboard half.

Findings now: 4 Critical, 12 High, 23 Medium, 17 Low (56 in total); 13 Must Have, 23 Should Have, 20 Nice to Have.

### Seventh round (2026-11-23: backend verification, polling, contact buttons)

- **LR-02 and LR-50, re-checked against `agent44-nextjs` main and the live database.** Identity verification is implemented: `checkUserHash()` (`lib/identity/server.ts`) and `verifiedIdentity()` (`lib/inbox/contact.ts`) check `X-A44-User-Hash` / `user_hash` on every user-scoped route, including `POST` and `DELETE /v1/push/devices` (through `messengerContext()`), and refuse with 401 once an app's mode is Enforce. Migration `20261122120000_identity_verification` is applied to the live project and `app_identity_settings` exists. **But none of the 4 apps has a secret or Enforce turned on**, so in production user ids are still trusted as sent, and a device can still be registered under someone else's id. The protection is built; it is off until each app enforces it. Status: SDK and server done; turning on Enforce is a per-app launch step.
- **LR-10, re-checked.** The Supabase organization is still on the **Free plan**: no restorable backups or point-in-time recovery.
- Also found: the live database is 2 migrations behind backend main (`20261124140000_inbox_metrics_and_sla`, `20261124141000_inbox_reports` aren't applied). They're inbox features, not the SDK's API.
- **Chat polling (LR-26, partly).** `GET /v1/conversations/<id>` now sends `X-A44-Poll-After` (`lib/inbox/poll-hint.ts` in the backend; `doc/api-additions.md` §9). The chat follows it (2–60 s), never overlaps checks, backs off after failures, and pauses in hidden tabs. An idle open chat costs a request every 15 s instead of every 4. The load test itself is still to do.
- **Contact buttons** ("Talk to the team", "Contact us", Ask AI, a force update's "Contact support") open the chat, as the README says, not the messenger's home.
- **`ConversationScreen.isOpen`** is true only while the chat is visible, so a foreground push for a covered or hidden chat shows its notification.

### Eighth round (2026-11-24: in-app message routes, attachments, links, screenshots)

Four subagents in separate worktrees, merged on `claude/keen-mendel-rmnguk`.

- **In-app messages never close the app's screens.** `runPrimaryAction` no longer pops the navigator; a sheet, modal or chat message closes only its own route (`_closeOwnRoute`), the primary button runs one press at a time, and a non-dismissible sheet or modal has `PopScope(canPop: false)`. A banner with `open_changelog` used to pop the app's top route. Not checked on a device: Android's predictive back.
- **Attachments:** a picked file's size is read before its bytes (`PlatformFile.length()`, `XFile.length()`), and the read itself stops at 10 MB. On Android `file_picker` still copies the picked file to the app's cache before the SDK sees it.
- **Store links** from the server must be `https://` (`isAllowedStoreLink`); anything else falls back to the SDK's own store lookup.
- **Article web view (Android):** `setAllowFileAccess(false)` and `setAllowContentAccess(false)`; `webview_flutter_android` is a direct dependency.
- **LR-40, screenshots:** seven in `screenshots/`, listed in `pubspec.yaml`, four in the README. They're the SDK's screens drawn by the Flutter test engine with demo data (Roboto, no device frame). README images show on pub.dev only once the repository is public (LR-56).

---

## 1. Summary

### What this project is

This is a **client SDK**, not an app. "Launch" here means three things:

1. Publishing to pub.dev.
2. Customer apps integrating the SDK and shipping it to the App Store and Google Play.
3. The SDK talking to the production agent44 API at scale.

Some audit areas don't apply directly to a client library: payments, SEO, database rules, server backups. Their server-side counterparts are flagged for manual verification instead.

### Readiness score: **72 / 100**

The SDK is well built. The engineering basics are in good shape, and every check below was run during this audit:

- `dart format` and `flutter analyze` are clean, for the package and for the example app.
- All **77 tests pass**, with **80.8 % line coverage**. Tests also pass against the *lowest* allowed dependency versions (`pub downgrade`).
- `flutter pub publish --dry-run` reports **0 warnings**.
- JSON parsing is defensive throughout (`lib/src/core/json.dart`), so unknown or malformed server fields never crash an app.
- No secrets in the repository or its git history. The only key-shaped string is the fake test key in `test/support/fake_api.dart`.
- Writes never retry, so messages can't be sent twice. GETs use ETag caching and backoff.

The score is held back by two things:

- **A small number of real bugs on common failure paths.** These are network drops during Ask AI, sign-out while offline, push taps from a killed app, and a force update with no store URL. Probe tests confirmed three of them.
- **Launch-critical server-side guarantees that this repo can't prove.** These are the 0.2.0 API additions being live, identity-verification enforcement, and abuse limits on endpoints reachable with a public key.

### Findings at a glance

| Priority | Count | | Requirement | Count |
|---|---|---|---|---|
| 🔴 Critical | 3 | | Must Have | 10 |
| 🟠 High | 9 | | Should Have | 17 |
| 🟡 Medium | 18 | | Nice to Have | 19 |
| ⚪ Low | 16 | | **Total** | **46** |

Evidence labels used in the checklist:

- **[Confirmed]**: verified in code, or reproduced with a probe test.
- **[Potential]**: a plausible risk read from code, not reproduced.
- **[Verify]**: can't be checked from this repository. Needs manual or server-side verification.

### The five most important things to address

1. **Confirm the backend is ready for 0.2.x** (LR-01, LR-02, LR-03). The 0.2.0 endpoints must be deployed, identity verification must be enforced on *every* user-scoped endpoint, and abuse and cost limits must exist for public-key traffic, especially Ask AI.
2. **Fix the Ask AI stream error path** (LR-06). A dropped connection mid-answer escapes as an uncaught `ClientException` (reproduced). It lands in customers' crash reporters as an SDK crash and leaves the screen stuck on "answering".
3. **Make `Agent44.logout()` never throw** (LR-08). Offline sign-out currently throws after the local reset (reproduced). That breaks the host app's sign-out flow and skips the rest of the cleanup.
4. **Open conversations from cold-start push taps** (LR-07). The README's recipe handles `getInitialMessage()` before `runApp`, when no navigator exists, so the tap is silently dropped.
5. **Settle the release version** (LR-05). `pubspec.yaml` and `version.dart` say `0.2.0`, but the CHANGELOG has a large "Unreleased" section. pub.dev versions are immutable, so get this right before publishing.

### Recommendation

**Do not launch in the current state, but it is close.** The SDK-side Must Haves are all **Small** effort, roughly 2–3 developer-days in total. Once those are fixed and the four **[Verify]** backend items are confirmed, the SDK is in good shape to launch. The Should Haves can follow in the first patch releases.

---

## 2. Launch Checklist

Sorted by priority, then by requirement. File references are `path:line` at commit `fbf8073`.

| ID | Category | Checklist Item | Reasoning | Priority | Requirement | Effort | Risk if Ignored | Status |
|---|---|---|---|---|---|---|---|---|
| LR-01 | Backend / Release | **[Confirmed: missing]** Verified against `agent44-nextjs`: segments, events, bot scenarios, message `content`/`reply_to`/`choice`, `user_hash` and `team.avatars` are not implemented; of the profile fields only `email` and `name` are stored. Make production `api.agent44.ai` serve everything in `doc/api-additions.md` before publishing 0.2.x: `user_hash` and the profile fields on `/v1/identify`, `POST /v1/segments`, `POST /v1/events`, `content`/`reply_to`/`choice` on messages, `POST /v1/bot-scenarios/{id}/run`, `team.avatars` and `messenger.position`. | `CHANGELOG.md` says 0.2.0 "needs the server additions". Without them, `setSegments`, `trackEvent` and `runBotScenario` fail with 404s, bot pickers don't advance, and the `X-A44-User-Hash` header may be silently ignored. Customers would ship a broken SDK version they can't easily roll back from user devices. | 🔴 Critical | Must Have | Small | Critical | Not Started |
| LR-02 | Security | **[Confirmed: not implemented]** Verified against `agent44-nextjs`: no code reads `X-A44-User-Hash` or `user_hash`, there is no identity secret or enforce setting, and `lib/inbox/contact.ts:12-14` trusts ids as sent. Implement identity verification on the server. (a) `X-A44-User-Hash` is checked on **every** user-scoped endpoint, including the help endpoints, where the SDK *also* sends `user_id` as a query parameter (`lib/src/api/help_api.dart:17-21`, `:64`, `:76`). (b) A query `user_id` is never trusted without a valid hash. (c) The compare is constant-time. (d) Enforced mode returns 401. Also consider a dashboard warning while enforcement is off. | The public key ships in every app binary. Without enforcement, anyone with the key and a user id can read that user's conversations; the README says so itself. Verification is **off by default**, so most early workspaces will be exposed unless onboarding pushes them to turn it on. | 🔴 Critical | Must Have | Medium | Critical | Not Started |
| LR-03 | Security / Cost | **[Confirmed: inadequate]** Verified against `agent44-nextjs`: the only limits are per-contact SQL counts, so a new anonymous id resets them; there are no IP, key or workspace limits; uploads have no quota; the Ask AI allowance (500 a day per help center) is shared with the inbox AI agent and doesn't count failed calls. Add server-side abuse limits for everything reachable with a public key: conversation creation, messages, `POST /v1/attachments`, `POST /v1/help/ask` (LLM cost), `/v1/identify` and `/v1/events`. Limit per workspace and per IP as well as per anonymous id, and set a workspace AI-spend cap. | Anonymous ids are generated on the client (`lib/src/core/identity.dart:96-99`), so per-id limits are trivially bypassed. The public key can be pulled from any app build. Ask AI is a direct cost vector, and spammed conversations flood customers' inboxes. | 🔴 Critical | Must Have | Medium | Critical | In Progress |
| LR-04 | Security | **[Verify]** Confirm attachment safety on the server: sniff content type from the file bytes rather than trusting the client's `Content-Type`; enforce the 10 MB and 10-file limits; decide a malware-scanning policy; make signed URLs expire (about 2 h, per `lib/src/models/conversation.dart:145`); serve with `Content-Disposition: attachment` and never as inline HTML. | The client-side type and size check (`lib/src/api/conversations_api.dart:76-79`) is easy to bypass. Uploaded files are shown to your customers' support agents, which makes them an attack surface for the dashboard. | 🟠 High | Must Have | Medium | High | In Progress |
| LR-05 | Release | **[Confirmed]** Settle the release version. `pubspec.yaml` and `lib/src/version.dart` say `0.2.0`, but `CHANGELOG.md` has a large "Unreleased" section (new messenger home, theme isolation, new `Agent44Strings` fields). Pick the version (likely `0.3.0`, or fold into 0.2.0 if it was never published) and update `pubspec.yaml`, `version.dart` and the CHANGELOG heading together. | pub.dev versions are immutable. Publishing these changes as the wrong version, or with a stale `sdk_version` attribute, can't be undone. The server's SDK-version gating and support debugging rely on `sdkVersion` being accurate. | 🟠 High | Must Have | Small | High | Completed |
| LR-06 | Reliability | **[Confirmed]** Handle stream errors in Ask AI. In `HelpApi.ask` (`lib/src/api/help_api.dart:86-96`), turn *any* error into `AskFailed`, not just `Agent44Exception`. In `AskAiScreen` (`lib/src/ui/help/ask_ai_screen.dart:56`), add `onError` and `onDone` (a stream that ends without `AskDone` should land in the failed state). | Reproduced with a probe: a connection reset after the first delta escapes as a raw `ClientException`. The listener has no `onError`, so it's an uncaught async error, reported to the host app's Crashlytics or Sentry as a crash, and the UI stays on "answering" with no retry. Mid-stream drops are routine on mobile. | 🟠 High | Must Have | Small | High | Completed |
| LR-07 | Push | **[Confirmed]** Open conversations from cold-start push taps. `handlePushTap` returns `false` when `navigatorKey` has no context yet (`lib/src/agent44.dart:355-356`), and the README recipe (`README.md:326-349`) calls `getInitialMessage()` right after `configure()` in `main()`, before `runApp`. Queue the pending conversation id and open it after the first frame. Also fix the README order. | Replies often arrive hours later, when the app has been killed. Tapping the notification opens the app but not the conversation, which defeats the purpose of reply notifications. It fails silently; the return value is easy to ignore. | 🟠 High | Must Have | Small | High | Completed |
| LR-08 | Auth / Privacy | **[Confirmed]** Make `Agent44.logout()` never throw and always finish its local cleanup. `Agent44Client.logout()` resets the identity, then `await ping()` (`lib/src/client.dart:191-196`). When offline, that throws, so `Agent44.logout()` (`lib/src/agent44.dart:217-230`) skips `unreadCount.value = 0` and the push re-sync. Catch the error and run the ping in the background. | Reproduced with a probe: the identity is cleared, then `Agent44Exception` is thrown. Host apps that `await Agent44.logout()`, as the README shows, have their sign-out flow throw when offline. The previous user's unread badge stays visible, and their push token stays attached to them until the next successful sync. | 🟠 High | Must Have | Small | High | Completed |
| LR-09 | Engagement | **[Confirmed]** Make force updates always actionable. With no `store_url`, the iOS fallback opens `apps.apple.com/search?term=<bundleId>` (`lib/src/ui/engagement/in_app_message_views.dart:112-115`). App Store search doesn't reliably match bundle ids **[Verify]**. With no URL and no bundle id, the button does nothing. Require a store URL for force updates in the dashboard, and skip or fall back in the SDK when there's no target. | A force update can't be dismissed: `PopScope(canPop: false)`, no close button. If the store link is wrong, users are stuck on a dead screen and have to uninstall. That's the worst outcome for a launch-week incident. | 🟠 High | Must Have | Small | High | In Progress |
| LR-10 | Backend / Ops | **[Verify]** Confirm production readiness of the backend the SDK depends on. Backups and point-in-time recovery for conversations, monitoring and alerting on `api.agent44.ai` and the media host (error rate, latency, 401/429 rates), an on-call path, and encrypted storage of customers' APNs `.p8` keys and Firebase service-account keys. | The SDK has no offline mode for messaging. Every customer's support channel goes down with the API. The push credentials are high-value secrets that belong to your customers. | 🟠 High | Must Have | Medium | High | In Progress |
| LR-11 | Startup | **[Confirmed]** Don't let `configure()` take down the host app. It throws `ArgumentError` for a missing or malformed key (`lib/src/agent44.dart:136-138`, `lib/src/client.dart:48-50`) and lets storage errors through. The README awaits it before `runApp()`, so a throw means a blank screen or crash at launch. The example passes `String.fromEnvironment(...)`, which is `''` when the define is missing. The client-side key regex `^a44_pub_[0-9a-f]{48}$` (`lib/src/client.dart:36`) would also reject every key in deployed apps if the key format ever changed. Assert in debug; in release, log and run disabled. Or at least document wrapping it in try/catch. | An SDK should never stop a customer's app from starting. A typo'd key or a flaky platform channel would become a customer's P0 incident. | 🟠 High | Should Have | Small | High | Completed |
| LR-12 | UX / Performance | **[Confirmed]** Show something immediately when the user opens the chat. `openChat()` awaits `conversations.list()` (30 s timeout × 3 attempts plus backoff; `lib/src/core/http.dart:26-27`) and up to 2 s of settings (`lib/src/agent44.dart:432`) before pushing any screen (`:236-246`). Push `ConversationScreen` straight away and resolve the conversation inside it, or cap the lookup at about 2 s. Also guard against double taps; each tap currently pushes another chat. | On a slow network, tapping the launcher does nothing visible for tens of seconds. Users tap again and end up with stacked chats, or decide support is broken. This is the SDK's primary entry point. | 🟠 High | Should Have | Medium | Medium | Completed |
| LR-13 | Reliability | **[Confirmed]** Add an idle or overall timeout to the NDJSON stream. `postNdjson` times out only the response headers (`lib/src/core/http.dart:122`); the body stream can stall forever. Ship it with LR-06. | A stalled AI answer spins forever with no error and no retry. | 🟡 Medium | Should Have | Small | Medium | Completed |
| LR-14 | Packaging / Compatibility | **[Confirmed]** Fix the declared environment. `pubspec.yaml` declares `sdk: ^3.6.0` and `flutter: ">=3.27.0"`, but `package_info_plus ^10.2.0`, `device_info_plus ^13.3.0` and `file_picker ^13.4.0` need Dart ≥ 3.10 and Flutter ≥ 3.38 (the resolved `shared_preferences` and `image_picker` need ≥ 3.41). Raise the floor to the real minimum and add a CI job on that Flutter version. | pub.dev advertises compatibility the package doesn't have. Teams on Flutter 3.27–3.37 get confusing version-solving errors. The `lib/src/ui/material.dart` comment ("so apps on older Flutter versions work") suggests older versions matter to you. | 🟡 Medium | Should Have | Small | Medium | Completed |
| LR-15 | Docs | **[Confirmed]** Move the Android `INTERNET` permission from Troubleshooting (`README.md:395-400`) into Quick start step 2, and add it to `example/android/app/src/main/AndroidManifest.xml`. It's missing there, so the example's release build can't reach the API. | Flutter's template declares `INTERNET` only in the debug and profile manifests. Integrators who test in debug find out in production: "works in debug, nothing loads in release". | 🟡 Medium | Should Have | Small | Medium | Completed |
| LR-16 | Docs | **[Potential]** Document `navigatorKey` setup for `MaterialApp.router`, go_router (`GoRouter(navigatorKey: …)`) and auto_route. The README only shows `MaterialApp(navigatorKey:)`. | Most production apps use a router. Without the key, in-app messages (`lib/src/engagement/in_app_message_coordinator.dart:51-52`) and push taps silently do nothing, which turns into "force update doesn't work" support tickets. | 🟡 Medium | Should Have | Small | Medium | Completed |
| LR-17 | Engagement | **[Potential]** Make force updates hard to bypass. (a) The force-update route is an ordinary route pushed at the first frame (`lib/src/ui/engagement/in_app_message_views.dart:27`), so a host app doing `pushAndRemoveUntil` after splash or auth can remove it. (b) If the launch fetch fails (offline), `_checked` is already true (`lib/src/engagement/in_app_message_coordinator.dart:41`), so nothing is retried that launch. Test with a real app's splash-then-auth flow, and re-check force updates on resume. | Force updates are used when old versions stop working, sometimes for security or API breaks. A routine navigation pattern defeats them. | 🟡 Medium | Should Have | Medium | Medium | Completed |
| LR-18 | Auth | **[Confirmed]** Handle a failed `identify()` cleanly. The user id and hash are persisted *before* the `/v1/identify` call (`lib/src/client.dart:178-184`). A probe confirmed that when the call fails, the new user id stays stored, the profile is never sent, `identityChanges` doesn't fire and push isn't re-synced. Either persist after success or retry on next launch. Document that `identify` throws on network errors. | Half-applied identity shows the team a nameless contact and can leave screens on stale data. Apps that don't catch the exception break their own sign-in flow. | 🟡 Medium | Should Have | Small | Medium | Completed |
| LR-19 | Privacy | **[Confirmed]** Add a "Data the SDK collects" section to the README for App Store privacy labels and Google Play Data safety. It should cover: device model, OS version, locale, app version and build, bundle id (`lib/src/core/device_context.dart:37-46`), the anonymous id, profile fields, attachments, push token, timeline events, and where data is stored and processed. Link agent44's privacy policy and DPA. | Every integrating app has to declare this data at submission. Without guidance, customers either guess (and risk rejection) or delay adoption. | 🟡 Medium | Should Have | Small | Medium | Completed |
| LR-20 | Privacy / Compliance | **[Confirmed]** Offer a consent-friendly start. `configure()` immediately POSTs `/v1/identify` with device attributes (`lib/src/agent44.dart:162-163`), and there's no option to defer that. At a minimum, document "call `configure` after consent" for GDPR and ePrivacy apps; better, add a flag that defers the launch ping. | EU customers with consent-management platforms need to control when identifiers and device data leave the device. | 🟡 Medium | Should Have | Medium | Medium | Not Started |
| LR-21 | Privacy | **[Confirmed]** Stop putting identifiers in URLs. `user_id` goes as a query parameter on all help endpoints (`lib/src/api/help_api.dart:17-21`, `:64`, `:76`) even though it's already in the `X-A44-User-Id` header. The push token is in the DELETE path (`lib/src/api/devices_api.dart:32`). Remove them, or confirm the server and CDN scrub them from access logs **[Verify]**. | URLs end up in CDN, proxy and server access logs, which are usually kept longer and secured less carefully than application data. | 🟡 Medium | Should Have | Small | Medium **Unblocked:** the server change (LR-52) is live, so the SDK can now send the user id in `X-A44-User-Id` and the push token in the `DELETE /v1/push/devices` body. | In Progress |
| LR-22 | i18n | **[Confirmed]** Route all user-visible text through `Agent44Strings`. `shortTime()` hardcodes `'now'`, `'Yesterday'`, `'m'`, `'h'` and English month names (`lib/src/ui/common.dart:127-137`). Tooltips and labels `'$i of 5'` (`conversation_screen.dart:424`), `'Play $label video'` (`doc_view.dart:260`), `'GIF'` (`content_views.dart:285`) and `'source $n'` (`ask_ai_screen.dart:188`) do the same. | Apps that translate every string still show English times and screen-reader labels in every conversation list and chat. | 🟡 Medium | Should Have | Small | Medium | Completed |
| LR-23 | Accessibility | **[Verify]** Test manually at 200 % text scale, with TalkBack and VoiceOver, on a small phone (iPhone SE) and a tablet. Watch the fixed-size layouts: carousel cards (220 px wide with a `Spacer`), the chat header, the composer's fixed `fontSize: 15`, and the messenger home's hero and overlapping start card. | No golden tests or text-scale tests exist. Overflow at large text sizes is the most common Flutter accessibility failure, and it shows up as yellow-and-black overflow stripes in customers' apps. | 🟡 Medium | Should Have | Medium | Medium | Not Started |
| LR-24 | CI | **[Confirmed]** Build the example app natively in CI: `flutter build apk --debug` on Linux and `flutter build ios --no-codesign` on a macOS runner. CI only runs `flutter analyze` on the example (`.github/workflows/ci.yml:20-24`). | Plugin version bumps (file_picker, image_picker, device_info_plus) often break Gradle, CocoaPods or the minimum iOS version. Analysis doesn't catch any of that; customers do. | 🟡 Medium | Should Have | Small | Medium | Completed |
| LR-25 | Testing | **[Confirmed]** Run `test/live/live_api_test.dart` against a staging workspace, on a schedule and before each release (add `A44_LIVE_URL` and `A44_LIVE_KEY` as CI secrets). At the moment it always skips. | It's the only contract test against a real server. All the other tests use `FakeApi`, which can drift from the backend without anything failing. LR-01 is exactly that kind of risk. | 🟡 Medium | Should Have | Small | Medium | Not Started |
| LR-26 | Backend / Performance | **[Verify]** Load-test the polling path. Each open `ConversationScreen` polls every 4 s (`lib/src/ui/messenger/conversation_screen.dart:27`, `:92`), and every app resume calls `GET /v1/conversations`. Confirm the 304/ETag path is cheap at your expected number of concurrent open chats. | Polling load grows with every open chat and every customer. A busy launch day or a large customer can turn this into an outage. | 🟡 Medium | Should Have | Medium | Medium | Not Started |
| LR-27 | Release | **[Verify]** Before the first publish: claim the `agent44` package name on pub.dev under a **verified publisher** (agent44.ai), and set up automated publishing from GitHub Actions (OIDC) triggered by protected tags. | Moving a package from a personal uploader to a publisher later is possible but messy. A verified publisher is a trust signal for an SDK that handles user data. Publishing from CI makes releases reproducible. | 🟡 Medium | Should Have | Small | Medium | Not Started |
| LR-28 | Security | **[Confirmed]** Protect the identity hash. `X-A44-User-Hash` never expires, and together with the public key it's enough to act as that user. It's stored in plain `SharedPreferences` (`lib/src/core/identity.dart:74-75`, `lib/src/core/storage.dart`), which is included in Android auto-backup by default. Document a secure `Agent44Storage` (for example with flutter_secure_storage) and the backup exclusion. Consider offering a secure default later. | Low likelihood (it needs device or backup access), but the impact is per-user account takeover, and the only fix is rotating the workspace secret for every user. | 🟡 Medium | Nice to Have | Medium | Medium | Completed |
| LR-29 | Observability | **[Confirmed]** Give integrators visibility into SDK failures. Errors are swallowed (`catch (_) {}`, for example `lib/src/agent44.dart:417`) or sent to `debugPrint`. Add an optional `onError` or logger hook, and consider lightweight SDK health telemetry (version, error class). | After launch, neither you nor your customers can tell why "the chat doesn't load" for some users. Support will rely on reproductions. | 🟡 Medium | Nice to Have | Medium | Medium | Not Started |
| LR-30 | Compatibility | **[Confirmed]** Plan the move off `package:flutter/material.dart`. The SDK imports it with `// ignore: deprecated_member_use` (`lib/src/ui/material.dart`), because Material moved to `package:material_ui` in Flutter 3.47. Track the removal timeline and prepare a release that supports both. | When Flutter removes the deprecated export, every app using the SDK stops compiling on that Flutter version, and the fix needs a new SDK release. | 🟡 Medium | Nice to Have | Medium | Medium | Completed |
| LR-31 | Bug | **[Confirmed]** Fix the order in `_send` for a new conversation. `thread.messages.lastWhere(..., orElse: () => thread.messages.last)` runs *before* the `isNotEmpty` guard (`lib/src/ui/messenger/conversation_screen.dart:182-183`). An empty `messages` array throws `StateError` after the conversation has already been created. **Fixed:** `_send` picks the sent message only if one exists; with empty `messages` it reloads the thread, shows no error and clears the draft. Test in `test/chatbox_test.dart`. | The user sees "Something went wrong" for a message that was actually sent, and may send it again. This is rare and depends on the server's response. | ⚪ Low | Nice to Have | Small | Low | Completed |
| LR-32 | Bug | **[Confirmed]** Use `Uri.tryParse` in tap handlers. `Uri.parse(source.url)` and `Uri.parse(attachment.url)` (`lib/src/ui/messenger/chatbox/bubbles.dart:379`, `:395`) throw on malformed URLs. The rest of the code already uses `tryParse`. | A bad URL from the server becomes an exception in a tap handler, which shows up as noise in the host's error reporting. | ⚪ Low | Nice to Have | Small | Low | Completed |
| LR-33 | Bug | **[Confirmed]** Handle image load errors everywhere. `Avatar`'s `NetworkImage` (`lib/src/ui/common.dart:119`) has no `onForegroundImageError`, and `_ImageViewer` (`lib/src/content/doc_view.dart:429`) has no `errorBuilder`. **Fixed:** `Avatar` keeps the initial on a failed load, and `_ImageViewer` shows a broken-image icon; every other network image already had a fallback. Nothing reaches `FlutterError.onError` (`test/image_loading_test.dart`). | A failed load goes to `FlutterError.onError`, so expired avatar or teammate URLs flood customers' crash dashboards with SDK "errors". | ⚪ Low | Nice to Have | Small | Low | Completed |
| LR-34 | UX | **[Confirmed]** Give the changelog its own empty-state text. An empty changelog shows "No articles match", because it uses `strings.noResults` (`lib/src/ui/engagement/changelog_screen.dart:65`). **Fixed:** new `Agent44Strings.changelogEmpty` ("No updates yet"). | Wrong copy on a screen customers will open on day one. | ⚪ Low | Nice to Have | Small | Low | Completed |
| LR-35 | UX | **[Confirmed]** Tell the user when an attachment is refused. Picker errors such as denied photo permission are swallowed, and an 11th attachment is silently dropped (`lib/src/ui/messenger/chatbox/composer.dart:52-58`). | Users think the attach button is broken. | ⚪ Low | Nice to Have | Small | Low | Completed |
| LR-36 | Performance | **[Confirmed]** Decode chat images at display size. Attachments (up to 2560 px) are decoded at full resolution for 180 px previews (`bubbles.dart:407`), and carousel and GIF images the same way (`content_views.dart:236`, `:282`). Add `cacheWidth` / `ResizeImage`. **Fixed:** attachment previews (180 px tall), GIFs (160 px) and carousel images (220 px wide) decode at display size times the pixel ratio (`decodeSize()` in `common.dart`); the full-screen viewer still loads full resolution. | Memory pressure and jank in long, image-heavy threads on low-end Android phones. | ⚪ Low | Nice to Have | Small | Low | Completed |
| LR-37 | Performance | **[Confirmed]** Pause chat polling while another SDK screen (help search, history) covers the chat. The timer only checks app foreground state (`conversation_screen.dart:92-94`). **Fixed:** each poll tick also checks `ModalRoute.isCurrentOf(context)`, so polling pauses under any pushed route, sheet or dialog, and checks once when the chat is back on top. No `RouteObserver` needed. | Unnecessary requests and battery use. Adds a little to LR-26. | ⚪ Low | Nice to Have | Small | Low | Completed |
| LR-38 | UX | **[Confirmed]** Load older history. Only the latest 200 messages of a conversation load (`lib/src/api/conversations_api.dart:42-47`), and there's no way to see earlier ones. **SDK done (`b7a9251`):** scrolling to the top loads the page before the oldest message (`ConversationsApi.get(id, before:, beforeId:, limit:)`, `ConversationThread.hasMore`), merged by id with the scroll position kept. **Server done (`fd53a68`, on backend main as `3fcd60c`, which Workers Builds deploys):** `before`/`before_id`/`limit` and `has_more` on `GET /v1/conversations/<id>`. Old servers send no `has_more`, so the chat shows the latest 200 as before. The live deploy wasn't checked from here: confirming it needs a public SDK key. | Long-running conversations lose their visible history. Few will reach 200 at launch. | ⚪ Low | Nice to Have | Medium | Low | Completed |
| LR-39 | Security | **[Confirmed]** Restrict the schemes a push campaign link can open. `handlePushTap` opens any scheme (`lib/src/agent44.dart:364-372`), including `http:`, `tel:` and `intent:`, though the docs promise "https or your app's deep link". Restrict to `https` and the app's scheme, or confirm the dashboard validates links **[Verify]**. **Fixed:** `handlePushTap` opens only `https://` links with a host and schemes listed in the new `Agent44.configure(deepLinkSchemes: [...])`; refused links are logged in debug and never reach `onOpenUrl`. The dashboard already blocks `http:` and `tel:` but allows any other `scheme://`. Not changed: in-app message buttons, store links and chat/help content links still open any scheme (no docs promise covers them; the backend only stores https for buttons). | A compromised dashboard account or a typo could push arbitrary intents to every user. Defence in depth. | ⚪ Low | Nice to Have | Small | Low | Completed |
| LR-40 | Packaging | **[Confirmed]** Complete the package metadata. Add `issue_tracker`, `documentation` and `screenshots` to `pubspec.yaml`. Consider a `.pubignore` for `doc/api-additions.md`, which is an internal server spec ("compare in constant time", enforcement behaviour) that ships to pub.dev with the package. **Fixed:** `issue_tracker` and `documentation` in `pubspec.yaml`; `.pubignore` leaves out `doc/api-additions.md` and this checklist. Publish dry run: 0 warnings, 186 KB. No `screenshots:` (there are no screenshots yet). See LR-56: the repository is private, so these links are dead on pub.dev until it is public. | Better pub.dev listing and discoverability. Avoids publishing internal implementation notes. | ⚪ Low | Nice to Have | Small | Low | Completed |
| LR-41 | Release | **[Confirmed]** Add a test that checks `sdkVersion` in `lib/src/version.dart` matches the `pubspec.yaml` version. The comment says "keep in step", but nothing enforces it. | Prevents LR-05 happening again on every future release. | ⚪ Low | Nice to Have | Small | Low | Completed |
| LR-42 | i18n | **[Potential]** Check right-to-left layouts. The code uses physical `EdgeInsets.fromLTRB`, `Alignment.centerRight` and left/right margins, for example `ask_ai_screen.dart:92-96`. Check Arabic and Hebrew layouts, and use directional variants where needed. | Mirrored-wrong bubbles in RTL apps. Only matters if you have RTL customers at launch. | ⚪ Low | Nice to Have | Medium | Low | Completed |
| LR-43 | Logging | **[Confirmed]** Silence `debugPrint` in release builds, or route it through the LR-29 hook. It runs in release and writes to logcat, including campaign URLs and event names (`lib/src/agent44.dart:371`, `lib/src/api/users_api.dart:42`). **Fixed:** every log line goes through `sdkLog()` (`lib/src/core/log.dart`), which is silent when `kReleaseMode`; a test fails on any direct `debugPrint`/`print` in `lib/`. | Minor log hygiene. Some customers have strict "no third-party logging in release" policies. | ⚪ Low | Nice to Have | Small | Low | Completed |
| LR-44 | Testing | **[Confirmed]** Fill the coverage gaps: `post_screen.dart` 0 %, `attachment_picker.dart` 0 %, `changelog_screen.dart` 1.4 % (pagination and reset untested), and the composer's upload-failure paths (60 %). | These flows are customer-visible and untested. Overall coverage (80.8 %) is otherwise good. | ⚪ Low | Nice to Have | Medium | Low | Completed |
| LR-45 | Docs | **[Confirmed]** Document which calls throw and which never do. `identify`, `setAttributes`, `setSegments` and `logout` throw on network errors; `trackEvent` and `engagement.track` never do. Also note that `trackEvent` throws `ArgumentError` *synchronously* for an invalid name (`lib/src/api/users_api.dart:32-36`), despite the "never throws" note. **Done (`3cfbea1`):** every public method's dartdoc says what it throws or that it never throws; README has an "Error handling" table. Since LR-08, `logout` no longer throws on network errors. Found LR-55 on the way. | Integrators write the wrong error handling, which feeds directly into LR-08 and LR-18. | ⚪ Low | Nice to Have | Small | Low | Completed |
| LR-46 | Ops | **[Verify]** Get support ready for SDK customers: a public issue tracker or support channel, a versioning and deprecation policy (which SDK versions the API supports, and for how long), and a status page link in the README. **Mostly done:** `SUPPORT.md` and a README Support section (GitHub issues, `support@agent44.ai`, semver, each minor version supported for at least 12 months after the next, 90 days' notice). Left: a status page (none exists; `status.agent44.ai` is "To do" in the backend's operations runbook), and the issue tracker needs the repository to be public (LR-56). | Customers can't update apps already on users' devices quickly. They need to know how long each SDK version will keep working. | ⚪ Low | Nice to Have | Small | Low | In Progress |
| LR-47 | Compatibility | **[Confirmed]** Make the SDK's screens work inside apps built on `package:material_ui`, which `flutter create` uses by default since Flutter 3.50. There, the SDK's `AppBar`, `TextField`, dialogs and sheets throw "No MaterialLocalizations found", and `Agent44Launcher`/`InkWell` in the app's tree find no `Material` ancestor. Fix: in `Agent44Scope.wrap` (`lib/src/ui/scope.dart:59`), add `Localizations.override(delegates: [DefaultMaterialLocalizations.delegate])` when the app provides none, and give the launcher its own transparent `Material`. Until then, tell apps in the README to add `MaterialUiCompatibilityBridge`. | Every app created on the current Flutter stable crashes when it opens the chat or help center. Found while researching LR-30 and reproduced in a scratch project. | 🟠 High | Must Have | Small | High | Completed |
| LR-48 | Security (backend) | **[Confirmed]** Close the email-channel takeover. `/v1/identify` lets an *anonymous* contact set any email, and inbound email is routed to the most recently seen contact with that address (`lib/inbox/email.ts:286-310`). With just the public key and a victim's email, an attacker receives the victim's next support emails and replies. Don't let unverified contacts claim an email, or don't use their emails for inbound matching. Identity verification (LR-02) alone doesn't fix this. | Account-level data exposure that needs no user id at all. Affects every workspace with the email channel on. | 🔴 Critical | Must Have | Medium | Critical | In Progress |
| LR-49 | Security (backend) | **[Confirmed]** Scope public keys to their app. A key resolves to its whole workspace (`lib/api-keys.ts:31-57`), so the web-messenger key in a site's HTML can read iOS and Android users' data too. **Decided 2026-11-21: keep cross-app access** (one contact, one set of conversations across apps). Identified requests will be protected by identity verification (LR-02), not per-app filters, since mobile keys can be extracted anyway. Until LR-02 ships, any of a workspace's public keys plus a user id reads that user's conversations from every app. Recorded in the backend's `docs/features/messenger-and-conversation-api.md`. | Widens the reach of every LR-02 and LR-48 attack to every app in the workspace. | 🟠 High | Should Have | Medium | High | Completed |
| LR-50 | Security (backend) | **[Confirmed]** Protect push device routes. `POST /v1/push/devices` registers any token to whatever user id is sent, so an attacker can get a victim's reply pushes (the first 180 characters of each reply). `DELETE /v1/push/devices/{token}` needs no identity at all. Require verified identity for both (with LR-02), and cap registrations per contact more tightly. | Leaks reply contents. Lets anyone switch off a user's notifications. | 🟠 High | Must Have | Small | High | Not Started |
| LR-51 | Engagement (dashboard) | **[Confirmed]** Stop force updates from going live without a store link for each targeted platform, and allow one store link per platform. The "Store link" field is optional (`message-form.tsx`). A typed link applies to every platform, so a force update aimed at iOS and Android with an App Store link sends Android users to the App Store. iOS has no link unless App Store Connect is connected. | Since LR-09 the SDK skips a force update it can't act on, so a misconfigured one silently doesn't enforce anything. | 🟡 Medium | Should Have | Small | Medium | In Progress |
| LR-52 | Privacy (backend) | **[Confirmed]** Finish LR-21 on the server. In `lib/help/sdk.ts:37`, read the user id from `X-A44-User-Id`, with the query string as a fallback for released SDKs. Add a `DELETE /v1/push/devices` that takes the token in a JSON body, keeping the path form for old SDKs. Then the SDK can drop `user_id` from search, Ask AI, feedback and events, and the token from the URL. **Done and live (`27b149f`, on backend main and deployed 2026-11-21; production `DELETE /v1/push/devices` answers):** every `/v1/help/*` route reads `X-A44-User-Id` (header wins, `?user_id=` still accepted); new `DELETE /v1/push/devices` with `{"token": "…"}` in a JSON body (204, 400 for web keys or a bad token, shared rate limit); the path form still works. Typecheck, 802 unit tests and the build pass. The SDK side is now LR-21. | The rest of LR-21 can't be done client-side until the server accepts the identifiers another way. | 🟡 Medium | Should Have | Small | Medium | Completed |
| LR-53 | Reliability (backend) | **[Potential]** Send a heartbeat line early from `/v1/help/ask`. The server sends nothing before its first line, which waits on rate limiting, retrieval and the model's first token. The SDK now ends a silent stream after 30 seconds (LR-13), and already ignores lines it doesn't recognise. **Confirmed live:** on main since `7016cb7` (`{"status":"thinking"}` first, then every 10 s of silence); a production request got it as the first line 0.98 s in. | A slow answer could hit the SDK's timeout and show as a failure. | 🟡 Medium | Should Have | Small | Medium | Completed |
| LR-54 | UX | **[Confirmed]** Show changelog failures after the first page. A failed "Load more" or pull-to-refresh is silent (`lib/src/ui/engagement/changelog_screen.dart:50`, `:60`, `:68`). Also clear the composer's upload error when the failed attachment is removed (`chatbox/composer.dart:71`, `:165`). Both found while writing the LR-44 tests. **Fixed:** a failed "Load more" shows the error and "Try again" at the end of the list; a failed refresh keeps the list and shows a snack bar with "Try again". The composer half was already fixed (`bb5996c`); a test now guards it. | Users can't tell anything went wrong. A stale error stays on screen. | ⚪ Low | Nice to Have | Small | Low | Completed |
| LR-55 | Bug | **[Confirmed]** A success response that isn't JSON (a 200 with an HTML body, as a captive portal sends) throws `FormatException` instead of `Agent44Exception` (`lib/src/core/http.dart`, `_decode`); reproduced against `identify` and `conversations.list`. Also, a value `setAttributes` can't encode as JSON (a `DateTime`) throws `Agent44Exception` with `isNetworkError == true`, so apps retry something that can never succeed. Both found during LR-45. | Apps that catch only `Agent44Exception`, as the docs recommend, crash or show a generic error on hotel and airport Wi-Fi. | 🟡 Medium | Should Have | Small | Medium | Not Started |
| LR-56 | Release | **[Confirmed]** The GitHub repository `harithwick/agent44-flutter` is private. pub.dev's repository, issue tracker and documentation links, the README's relative links (pub.dev resolves them through the repository URL) and SUPPORT.md's "open a GitHub issue" route are all dead until it is public, or until they point somewhere else. Found during LR-40. | The first thing an integrator clicks on pub.dev is a 404, and bug reports have nowhere to go. | 🟡 Medium | Should Have | Small | Medium | Not Started |

---

## 3. Launch Blockers

Everything that must be resolved before going live: all 10 Must Have items. Tick them off as they close.

| ✓ | ID | Item | Owner area | Effort |
|---|---|---|---|---|
| ☐ | LR-01 | 0.2.0 API additions live in production (**checked: most are missing**) | Backend | Large |
| ☐ | LR-02 | Identity verification enforced on every user-scoped endpoint (**checked: not implemented**) | Backend / Security | Large |
| ☐ | LR-03 | Abuse and cost limits for public-key endpoints (**checked: inadequate**) | Backend / Security | Medium |
| ☐ | LR-04 | Server-side attachment validation and safe serving | Backend / Security | Medium |
| ☑ | LR-05 | Settle the version: pubspec, `version.dart` and CHANGELOG in step | SDK | Small |
| ☑ | LR-06 | Ask AI: no uncaught stream errors; failed state on a dropped connection | SDK | Small |
| ☑ | LR-07 | Cold-start push taps open the conversation | SDK + README | Small |
| ☑ | LR-08 | `logout()` never throws; cleanup always completes | SDK | Small |
| ◐ | LR-09 | Force updates always have a working store target (SDK done; dashboard part is LR-51) | SDK + Dashboard | Small |
| ☐ | LR-10 | Backend backups, monitoring, alerting and push-credential storage confirmed | Backend / Ops | Medium |
| ☑ | LR-47 | SDK screens work in apps built on `material_ui` (the Flutter 3.50 default) | SDK | Small |
| ☐ | LR-48 | Close the email-channel takeover through `/v1/identify` | Backend / Security | Medium |
| ☐ | LR-50 | Push device routes require verified identity | Backend / Security | Small |

If push notifications or force updates are **not** advertised at launch, LR-07 and LR-09 can drop to Should Have.

---

## 4. Quick Wins

Small changes, each well under a day, that improve quality noticeably:

| ID | Change | Why it's worth it |
|---|---|---|
| LR-06 + LR-13 | Map every Ask AI stream error to `AskFailed`; add `onError`, `onDone` and an idle timeout | Removes a reproducible "SDK crash" from customers' crash reporters |
| LR-08 | Wrap the post-reset ping in `logout()`; always reset the badge | Sign-out never throws |
| LR-07 | Queue the push tap until the navigator exists; fix the README order | Reply notifications actually open the reply |
| LR-15 | Put `INTERNET` in the Quick start and the example manifest | Prevents the #1 "works in debug only" ticket |
| LR-14 | Correct the `sdk` and `flutter` floors in `pubspec.yaml` | Honest compatibility on pub.dev |
| LR-11 | Make `configure()` assert in debug and degrade in release | The SDK can't brick an app at launch |
| LR-22 | Move `shortTime` and the leftover labels into `Agent44Strings` | Fully translatable UI |
| LR-31, LR-32, LR-33 | `orElse` order fix, `Uri.tryParse`, image error handlers | Less noise in customers' crash dashboards |
| LR-34 | A changelog empty-state string | Completed |
| LR-41 | A version-sync test | Stops version drift for good |
| LR-24 | Two native build steps in CI | Catches plugin build breaks before customers do |

---

## 5. Post-Launch Improvements

These can safely wait until after launch, in rough order of value:

1. **Observability hook and SDK telemetry** (LR-29, LR-43). Become able to answer "why doesn't it load for this user?".
2. **Secure identity storage by default** (LR-28). Keychain/Keystore for the user hash; exclude it from backups.
3. **Material import migration** (LR-30). Do it before Flutter removes the deprecated export.
4. **Performance polish** (LR-36, LR-37). Image decode sizing, pausing polls under covering routes.
5. **Older message history** (LR-38) and **RTL** (LR-42), once customers need them.
6. **Test coverage** for changelog pagination, posts and attachments (LR-44).
7. **Package metadata and pub.dev listing** (LR-40). Screenshots help adoption.
8. **Consider a 1.0.0** once the API has held steady for a release or two. A `0.x` version tells adopters to expect breaking changes; 0.2.0 already had one in `identify`.
9. **Longer term:** real-time delivery (WebSocket or SSE) to replace 4-second polling, which would cut server load (LR-26) and make replies feel instant.

---

## 6. Potentially Overlooked Issues

Things SDK and app launches commonly miss, and how this project stands on each:

| Area | Status in this project |
|---|---|
| **Offline and flaky networks** | The happy paths are well handled. The *failure* paths cause most of the bugs found here: Ask AI (LR-06), logout (LR-08), identify (LR-18) and openChat (LR-12). Test the whole SDK in airplane mode and on a throttled 3G profile before launch. |
| **App Store and Play privacy declarations** | Not documented (LR-19). Every customer has to fill these in at submission. |
| **Release-build-only failures** | Android `INTERNET` (LR-15). The SDK uses no reflection or code generation, so R8/ProGuard shrinking should be safe. **[Verify]** with a real `--release` build of the example. |
| **Router-based apps** | Not documented (LR-16). This is how most production apps are built. |
| **Shared devices and account switching** | Logout correctly rotates the anonymous id (`identity.dart:80-87`), which is good. Calling `identify(B)` without `logout()` after `identify(A)` keeps the same anonymous id: **[Verify]** that the server doesn't merge B's anonymous history into A, or A's into B. |
| **Cold-start paths** | Push taps (LR-07) and in-app messages pushed before the app's real home route (LR-17). |
| **SDK can break host apps** | Throwing from `configure()` (LR-11), the deprecated Material import (LR-30), and image errors reaching host crash reporters (LR-33). An SDK's bar is "never the reason the app is broken". |
| **Minimum versions** | The declared floors are wrong (LR-14). The example targets iOS 15.0 and Android `flutter.minSdkVersion`. **[Verify]** and document the real minimum iOS and Android versions; device_info_plus needs iOS ≥ 12 and Android ≥ 21. |
| **Cost exposure through public keys** | Ask AI behind a public key (LR-03). This is the most common way AI-backed SDKs run up surprise bills. |
| **Version immutability** | pub.dev versions can't be replaced. Run `flutter pub publish --dry-run` from a clean checkout of the release tag (LR-05, LR-27). |
| **Backward compatibility with future servers** | Handled well. Unknown message types, in-app message kinds and doc nodes are skipped rather than crashing (`message_content.dart:17-27`, `engagement.dart:175-176`, `doc_view.dart:167-170`), and `sdk_version` is sent so the server can gate old versions. |
| **Support for old SDK versions in the wild** | No deprecation policy yet (LR-46). Apps embedding 0.2.x will be calling your API for years. |

---

## 7. Audit Coverage and Method

| Area | Covered | Notes |
|---|---|---|
| Architecture and code quality | ✅ | Clean layering: `core/` HTTP and identity → `api/` → `models/` → `ui/`, with a headless `Agent44Client`. No refactoring recommended. |
| Authentication and authorisation | ✅ | Identity, signature handling, logout. Server enforcement: **[Verify]** (LR-02). |
| Database and data integrity | ➖ | No database in this repo. On-device storage is reviewed (LR-28). Server data: **[Verify]** (LR-10). |
| API and backend | ✅ / ➖ | Every SDK API client reviewed. Server behaviour: **[Verify]** (LR-01, 03, 04, 26). |
| Error handling and edge cases | ✅ | Three issues reproduced with probe tests (LR-06, LR-08, LR-18). |
| Security and privacy | ✅ | Secrets scan of history, URL handling, storage, PII in URLs. |
| Performance and scalability | ✅ | Polling, image decoding, startup work. |
| UX and UI consistency | ✅ | Reviewed in code; no device runs. Visual QA at large text scale: **[Verify]** (LR-23). |
| Payments and subscriptions | N/A | None in the SDK. The RevenueCat mention is an attribute only. |
| Third-party dependencies | ✅ | All direct dependencies at their latest versions (`flutter pub outdated`). The declared floors are wrong (LR-14). |
| Logging, monitoring, analytics | ✅ | `Agent44.events` is a good host-analytics hook. There's no error observability (LR-29). |
| Testing and CI | ✅ | 77 tests, 80.8 % coverage. Gaps: LR-24, LR-25, LR-44. |
| Deployment and configuration | ✅ | Publish dry-run: 0 warnings. Release process: LR-05, LR-27. |
| Environment variables and secrets | ✅ | Only the public key is needed (passed by the host app). No secrets committed. The example uses `--dart-define`. |
| SEO and discoverability | ✅ | pub.dev listing: the description length is valid and topics are set; LR-40 covers the rest. |
| Accessibility and responsiveness | ✅ / ➖ | Semantics labels and a tablet layout exist. Manual checks: LR-23, LR-42. |
| Backup and disaster recovery | ➖ | Backend only: **[Verify]** (LR-10). |

**Commands run during this audit** (Flutter 3.50.1 stable):

- `dart format --set-exit-if-changed -l 140 lib test`: 0 changed
- `flutter analyze` (package and example): no issues
- `flutter test --coverage`: 77 passed, 1 skipped (live), 80.8 % line coverage
- `flutter pub downgrade && flutter analyze && flutter test`: passes at the lowest allowed dependency versions
- `flutter pub outdated`: all direct dependencies up to date
- `flutter pub publish --dry-run`: 0 warnings, 141 KB archive
- Probe tests, run on a scratch copy outside the repo: confirmed LR-06, LR-08 and LR-18
- `git log -p --all` secrets scan: only the fake test key

No source files in the repository were changed during this audit.
