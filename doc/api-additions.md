# API additions for SDK 0.2.0

> **Implemented.** agent44's server has all of this (server branch `claude/launch-integration`).
> Where it deliberately does something different, this spec has been corrected to match:
> a wrong hash is ignored while the workspace doesn't enforce verification, and bot messages come back with `author: "agent"`. The
> developer docs (*Identity and security*, *Users API*, *Bot scenarios*) are the reference now.

The Flutter SDK 0.2.0 calls the endpoints and reads the fields below. Everything here is
additive: SDK 0.1.0 keeps working against a server that has them, and 0.2.0 degrades
gracefully against one that doesn't (except where noted).

All requests carry the usual headers:

- `Authorization: Bearer a44_pub_…`
- `X-A44-Anonymous-Id`
- `X-A44-User-Id`, once identified

Errors use the existing `{"error": "<sentence safe to show>"}` body.

---

## 1. Identity verification

### Header

`X-A44-User-Hash: <hex>` is sent on **every** request while a user is identified and the app
gave a signature.

- **Value:** `hex(HMAC-SHA256(key = the workspace's whole identity secret, a44_idv_… as UTF-8, message = external user id))`, lowercase, 64 characters (the server also accepts upper case).
- **The secret:** per workspace (since 2026-11-25; it was per app before), in *Settings › Identity verification*: **Generate secret** (shown once), **Rotate secret** and **Turn on / off Enforce**. Every app's key in the workspace is checked against it. New workspaces start with Enforce on and no secret, so identified requests are refused until a secret is generated.
- **Not enforced:** a missing or wrong hash is ignored (only logged, without the id or hash) and the user id is trusted as sent, as before verification existed. *(The first draft treated a wrong hash as anonymous; the server doesn't.)*
- **Enforced:**
  - A request with `X-A44-User-Id` and a missing or wrong hash gets `401 {"error": "This user couldn't be verified", "code": "identity_hash_missing"}` (or `identity_hash_invalid`; `identity_secret_missing` while the workspace has no secret). The SDK keys off the status and `error`; `code` is for developers.
  - Nothing is saved, and an anonymous visitor isn't merged into that user.
  - Requests without `X-A44-User-Id` (anonymous) are unaffected.
  - If the server can't read the setting, identified requests get `503` with `Retry-After`.
- Compare in constant time.

### `POST /v1/identify`

Add `user_hash` to the body; it is checked like the header. New optional profile fields:

```json
{
  "anonymous_id": "…",
  "external_user_id": "u_123",
  "user_hash": "9f86d0…",
  "email": "ada@example.com",
  "name": "Ada",
  "phone": "+44 20 7946 0000",
  "avatar_url": "https://example.com/ada.png",
  "company": {
    "name": "Acme",
    "url": "https://acme.com",
    "description": "Rockets",
    "employment": { "title": "CTO", "role": "Engineering" },
    "geolocation": { "city": "London", "country": "GB" }
  },
  "attributes": { "plan": "pro" }
}
```

Every field inside `company` is optional. Show the profile fields in the inbox's user panel.

---

## 2. Segments: `POST /v1/segments`

```json
{ "segments": ["vip", "beta"], "overwrite": false }
```

- **Segments:** 1–64 characters of `[a-z0-9_-]`, starting with a letter or digit. The SDK lowercases and dedupes them.
- **`overwrite: false`:** adds to the user's segments.
- **`overwrite: true`:** replaces them, so an empty list clears them.
- The user is the identified user, else the anonymous one. Their segments move to them on identify, like conversations do.
- **Responses:**
  - `204`
  - `422 {"error": "…"}` for a bad segment
  - more than 50 segments per user is also a `422`
- Stored as **SDK segments** on the user (`contacts.sdk_segments`), shown on their profile, and a filter and segment rule in the Users directory (include, don't include, are set, are empty), so a saved segment built on them can be the audience of a push campaign or an in-app message (all but force updates). *(Not yet: inbox routing rules.)*

---

## 3. Timeline events: `POST /v1/events`

```json
{
  "name": "Checkout failed",
  "color": "red",
  "data": { "cart_items": 3 },
  "occurred_at": "2026-11-21T10:15:00.000Z"
}
```

| Field | Rules |
|---|---|
| `name` | 1–100 characters: letters, digits, spaces and `_ . : -` |
| `color` | One of `black blue brown green grey orange pink purple red yellow`. Default `blue`. |
| `data` | Optional JSON object, at most 4 KB. |
| `occurred_at` | The device's time (UTC). Clamp it to now if it's in the future. |

- **Responses:** `204`, `422` for bad input, `429` past 60 events a minute per user.
- The SDK treats this endpoint as best effort and never retries.
- Shown, coloured, on the user's **Timeline** in the inbox's contact panel and on their profile. The newest 500 are kept per user.

---

## 4. Rich message content

### `Message.content` in responses

Any message (in `GET /v1/conversations/{id}`, `POST /v1/conversations`, …) may carry an
optional `content` object. When it does, `body` holds its plain-text version (the question,
for a picker or field), so older SDKs still show something sensible.

The types:

```json
{ "type": "text", "text": "Hello" }
{ "type": "file", "name": "invoice.pdf", "url": "https://…", "mime_type": "application/pdf" }
{ "type": "animation", "url": "https://…/a.gif", "mime_type": "image/gif" }
{ "type": "audio", "url": "https://…/a.mp3", "mime_type": "audio/mpeg", "duration": 75 }
{ "type": "picker", "id": "plan", "text": "Which plan?", "required": false,
  "choices": [ { "value": "pro", "label": "Pro", "selected": false, "icon": "🚀" } ] }
{ "type": "field", "id": "order", "text": "Your order number?", "explain": "e.g. A-1234",
  "required": true, "value": null }
{ "type": "carousel", "text": "Our plans",
  "targets": [ { "title": "Pro", "description": "For teams", "image": "https://…",
                 "actions": [ { "label": "See", "url": "https://…" } ] } ] }
```

- Unknown types are ignored by the SDK, so new ones can ship without breaking old apps.
- Once answered, a picker's chosen choice has `"selected": true`, and a field's `value` is set.

### Answers: `POST /v1/conversations` and `POST /v1/conversations/{id}/messages`

Both endpoints take two new optional fields:

```json
{
  "body": "Pro",
  "reply_to": "msg_123",
  "choice": { "id": "plan", "value": "pro" }
}
```

- **`reply_to`** is the message that asked. It is absent for local messages, which the server never saw.
- **`choice`** carries the picker's or field's id and the chosen value or typed text.
- **Validation:** when `reply_to` is set, the server checks it is in this conversation and has that content id. It then marks the content answered (`selected` / `value`), and a running bot scenario continues from there.
- Without `reply_to`, the server stores the choice on the message as metadata.
- The inbox shows it as "Answered *plan*: pro".

---

## 5. Bot scenarios: `POST /v1/bot-scenarios/{id}/run`

> **Removed.** Workflows replaced bot scenarios on 2026-12-01: the route is gone, and SDK 0.7.0's `runWorkflow` calls `POST /v1/workflows/{slug}/run` instead (contract in agent44-nextjs, `docs/sdk/workflows.md`). Kept below as history.

```json
{ "conversation_id": "c_123" }
```

- **Body:** optional. Without a body, the scenario runs in the user's newest open conversation, or a new one.
- **Response `200`:** the usual thread, `{"conversation": {…}, "messages": [ … ], "has_more": false}`, with the scenario's first messages (usually with `content`).
- Bot messages have `author: "agent"` (with the bot's sender name in `author_name`), because released SDKs only know `user`, `agent` and `teammate`.
- **`404 {"error": "Bot not found"}`** for an unknown or disabled scenario.
- **`409`** when this conversation is already running a scenario.
- Scenario ids are the bot's **Id** (a slug) set in *Settings › Inbox › Bots*.

---

## 6. Messenger settings: `GET /v1/messenger`

Two optional additions:

```json
{
  "team": {
    "online": true,
    "reply_time": "minutes",
    "expected_reply": "Usually replies in a few minutes",
    "avatars": [ { "name": "Priya", "avatar_url": "https://…" } ]
  },
  "messenger": { "position": "right" }
}
```

- **`team.avatars`:** up to 3 teammates, the most recently active first. The SDK shows their faces in the chat's header.
  - Without it, the header falls back to the workspace's logo.
  - Send only first names and avatars.
- **`messenger.position`:** `left` or `right`, where the app's launcher button sits. Already in the response; the SDK now reads it.

---

## 7. In-app messages: the device's system on `GET /v1/prompts` (0.3.0)

```
GET /v1/prompts?platform=android&app_version=4.2.1&previous_version=4.2.0&os_version=14&os_api_level=34
```

- **`os_version`:** the system version (`UIDevice.systemVersion` on iOS, `17.4.1`; `Build.VERSION.RELEASE` on Android, `14`). Left out when unknown.
- **`os_api_level`:** Android only, `Build.VERSION.SDK_INT` (`34`). Left out on iOS and when unknown.
- A force or recommended update can have a minimum system in the dashboard (iOS version, Android API level). The server leaves it out for a device below it, which couldn't install the build; without the parameters (older SDKs) it's returned as before.
- Messages limited to a saved segment are matched on the server from the identity headers; the response shape doesn't change.

## 8. Identifiers stay out of URLs (0.3.0)

URLs end up in CDN and access logs, so the SDK puts no user id or push token in one (LR-21):

- **Help search, Ask AI, feedback and events** (`/v1/help/search`, `/v1/help/ask`, `/v1/help/articles/{id}/feedback`, `/v1/help/events`) no longer send `?user_id=`. The server reads the user id from `X-A44-User-Id` (it wins over the query, which it still reads for older SDKs).
- **Removing a push token** on sign-out:

  ```
  DELETE /v1/push/devices
  Content-Type: application/json

  {"token": "…"}
  ```

  204 whether or not anything was removed. `DELETE /v1/push/devices/{token}` still works for older SDKs.

---

## 9. Poll hint: `X-A44-Poll-After` on `GET /v1/conversations/{id}` (0.3.0)

> **Implemented** in `agent44-nextjs` (`lib/inbox/poll-hint.ts`).

Every `GET /v1/conversations/{id}` answer, the `200` and the `304`, carries
`X-A44-Poll-After: <whole seconds>`: how long the app should wait before polling that
conversation again.

| Conversation | Seconds |
|---|---|
| Closed | 30 |
| The user wrote in the last 2 minutes and the AI agent is answering (`ai_state = answering`) | 2 |
| Any message in the last 2 minutes | 4 |
| Quiet for 2 to 15 minutes | 8 |
| Quiet for longer | 15 |

- The SDK follows it, clamped to 2–60 s, and polls every `pollInterval` (4 s) when it's missing,
  so it works against older servers. Released SDKs (0.2.x) ignore it and keep polling every 4 s.
- The SDK never overlaps polls and backs off on its own after failures (doubling, up to 60 s).
- A push for the conversation, the app coming back to the foreground, sending a message and the
  chat being uncovered still poll at once, so a slower rate never holds a reply back for long.
- `proxy.ts` exposes the header cross-origin, for the web messenger.

---

## 10. Sending without duplicates: `client_id` and `idempotent_sends`

> **Implemented** in `agent44-nextjs` (`lib/inbox/client-id.ts`, migration
> `20261125110000_message_client_id.sql`). The developer docs (*Conversations API*, "Sending
> without duplicates") are the reference.

The chat shows a message the moment the user presses Send and posts it in the background
(`MessageOutbox`, `lib/src/messenger/outbox.dart`). So that a retry can never send it twice:

- `POST /v1/conversations` and `POST /v1/conversations/{id}/messages` take an optional
  `client_id`: a UUID the SDK makes for the message before the first attempt
  (`ConversationsApi.newClientId()`), and sends again unchanged with every retry.
- The server stores one message per `client_id` in a workspace. A repeat answers `200` with the
  stored message (or, for `POST /v1/conversations`, with the conversation the first attempt
  opened) and nothing is sent, counted or delivered again. A first attempt that didn't go through
  is simply sent, with a `201`.
- A `client_id` that isn't a UUID is a `422`; one that names a different message is a `409`.
- The user's own messages come back with `client_id` (lowercase), from the `POST` and from every
  `GET`; `null` on everyone else's and on messages sent without one. The SDK matches its
  "Sending…" bubble to the stored message by it, also when a poll returns the message before the
  `POST`'s answer does.
- `GET /v1/messenger` has `"idempotent_sends": true` once the server stores client ids. The SDK
  retries a send by itself (twice, after 1 s and 3 s, for a network failure or a `5xx`), and sends
  what an earlier run left unsent, **only** when it's true. Missing or false (an older server),
  nothing is repeated without the user tapping "Try again", exactly as before.
- Everything is additive: SDK 0.3.0 and older send no `client_id` and work as before.

---

## 11. Typing: `typing` on a conversation

> **Implemented** in `agent44-nextjs` (`aiIsAnswering()` in `lib/inbox/poll-hint.ts`).

Every Conversation object has `typing`: who is writing a reply right now.

```json
{ "id": "…", "status": "open", "typing": { "author": "agent", "name": "Ava" } }
```

- `{ "author": "agent", "name": "<the AI agent's name>" }` while the AI agent is working on an
  answer: the conversation is open and the agent's, and the user wrote last, in the last two
  minutes. That is the same moment `X-A44-Poll-After` is 2. `null` otherwise.
- Nothing is stored for it: it's as of the response, so the SDK reads it with every check, and
  checks a second after a message is sent so the indicator shows right after it.
- The SDK draws it as the agent's name, the AI label and three dots under the thread
  (`TypingBubble`), and hides the "we'll get back to you" note meanwhile.
- Other authors may come (a teammate). An author the SDK doesn't know is shown by name, without
  the AI label. Missing (an older server) is nobody.
