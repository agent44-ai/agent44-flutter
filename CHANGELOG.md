## 1.2.1

### Changed

- The pub.dev description and the README's opening now say what the package is first: in-app customer support for Flutter apps. No code changes.

## 1.2.0

### Added

- **Get the reply by email.** When a conversation waits on your team and agent44 has no email address for the user, the chat shows a card asking for one, so the team's reply reaches them after they've left (`Conversation.askEmail`, set by agent44; turned off in Settings › Inbox › Email for chat visitors). The address is saved with the new `ConversationsApi.saveEmail`, and agent44 emails it a link to confirm it. "No thanks" hides the card in that conversation until the app restarts. New strings: `emailCaptureTitle`, `emailCaptureBody`, `emailCaptureLabel`, `emailCaptureHint`, `emailCaptureSave`, `emailCaptureDismiss`, `emailCaptureInvalid`, `emailCaptureSaved`, `emailCaptureSavedConfirmed`.
- **Workflow Email questions.** A field with `format: "email"` (`FieldContent.format`, `isEmail`) opens the email keyboard with autofill, and shows `emailCaptureHint` when it has no placeholder of its own.

## 1.1.1

### Fixed

- After a signed-in user's sign-in token expired, the launch ping (`/v1/identify`) failed even when `onTokenExpired` returned a fresh token: the retry sent the old token in the request body, which agent44 reads before the `X-A44-User-Token` header, so it was refused again and reported to `onError` as a 401 "This user couldn't be verified". The stored token now travels only in the header, which the retry rebuilds.

## 1.1.0

### Added

- **Flutter web.** The SDK now runs in a browser. Add a Web app in agent44's Settings › Apps and pass its key as `publicKeyWeb` to `configure` (the SDK takes the key for the platform it runs on, else `publicKey`). Chat, the help center, Ask AI, Updates, posts, in-app messages, surveys and What's New all work. In a browser:
  - help articles are drawn in the app from their content, with "Was this helpful?" under them, since there's no web view;
  - in wide windows the SDK's screens are held to 640 px and centred, while the brand gradient,
    the dots and the close button span the window, and the messenger's tabs float in a rounded
    bar at the bottom instead of a side rail;
  - `setPushToken` does nothing (agent44 sends no web push) and in-app messages never offer to turn notifications on;
  - requests carry `X-A44-Platform: web`, and the device model is the browser and its OS (`Chrome 131 on macOS`).
- `pubspec.yaml` lists `web` among the platforms, and the example app builds for the web (`flutter run -d chrome --dart-define=A44_KEY_WEB=a44_pub_…`).

### Fixed

- On the web, `configure` threw `Unsupported operation: Platform._operatingSystem`: release builds switched the SDK off without a word, and debug builds stopped the app before `runApp`.
- The missing-key message names the argument for the platform the app runs on (`publicKeyIos`, `publicKeyAndroid` or `publicKeyWeb`).

### Changed

- Needs `http` 1.3 or newer, whose browser client streams responses, so Ask AI answers arrive word by word on the web.

## 1.0.0

### Release

- The first stable release, together with the Flutter, React Native, Android and iOS SDKs at the same version. From 1.0 the public API follows semantic versioning: minor and patch releases never break your code.

### Fixed

- A phone held sideways with the keyboard up: the chat and Ask AI drop their top bar so the message box and Send fit above the keyboard (Send was behind the keyboard on Android, and debug builds showed an overflow stripe on iOS).
- Help shows its title bar and close button, inside the safe area, while it first loads (the placeholder rows drew under the status bar).
- A picked photo shows its thumbnail in the message box, and a picker's file name ("image_picker_…") shows as "Photo".
- A push or link for a conversation that no longer exists says so and offers the user's conversations, with no Retry or message box.
- Android: no grey strip behind the status bar on the SDK's screens.
- Tablets: the newest update's picture on Updates is at most 280 high, not most of the screen.
- The conversation list opened from the chat has a back arrow at the start instead of the close button.
- iOS push: with the README's `firebase_messaging` recipe, a tap now opens the conversation and pushes in the foreground reach `handleForegroundPush`. The fix is on agent44's side (its APNs pushes now carry `gcm.message_id`), so apps don't need a new version of the SDK for it.

## 0.8.0

### Added

- Motion: the screens move a little, on the same timings as every agent44 messenger (agent44's `docs/sdk/motion.md`). New messages rise in (yours from below, the team's and Ana's with a slight fade and scale, a burst 40 ms apart), yours sits at 70% while it sends, the typing dots lift in turn, Ana's eyes scan on a smoother curve, quick replies rise in one after another, the Send button and launcher press and spring back, the launcher's eyes blink three times after it appears and its badge pops in, pushed screens come in from the side (iOS keeps its native push and swipe back), each tab's page rises in, and first loads show placeholder rows after 300 ms instead of a spinner. Under reduced motion nothing moves or scales. `Agent44Motion.animate = false` stills it all for widget tests.

### Fixed

- Tapping a quick reply greyed out every chip; now the tapped one stays and the others fade out.
- The workspace logo showed a solid square while it loaded; it's now a placeholder that fades into the logo.

## 0.7.1

### Release

- The repository, docs and release workflow moved to github.com/agent44-ai.

### Added

- `Agent44Launcher.onLeft`: whether the dashboard put the launcher on the left, as a plain bool, so apps on `package:material_ui` (the `flutter create` default since Flutter 3.50) can place it. The quick start now uses it, so the same code works in every app; `Agent44Launcher.location` is still there for `flutter/material` apps.
- Every request names the SDK, its version and the device's OS in `X-A44-SDK` (`flutter`), `X-A44-SDK-Version` and `X-A44-Platform` (`ios` or `android`), the same three headers every agent44 SDK sends. agent44 shows them as the app's "SDK versions in use" and stores them on the contact (`sdk`, `sdk_version`, `platform`).
- Sign-in tokens: `Agent44User.token` proves the user with the workspace's sign-in provider (Firebase Auth, Supabase Auth, OpenID Connect), sent as `X-A44-User-Token` and `user_token` in `/v1/identify`; either it or `signature` is enough. `Agent44.updateUserToken` replaces it when the provider refreshes it. `configure`'s `onTokenExpired` is asked for a fresh token when agent44 answers 401 `identity_token_expired`: requests refused at the same time share one call, and each is sent again once (a message keeps its `client_id`).
- Confirm cards: the AI agent can ask the user to confirm an action it would take for them (cancel a subscription, change a booking). `ConfirmContent` draws as a card with Confirm and Cancel, then how it went; nothing happens until the user taps. `ConversationsApi.confirm` answers one (`confirmRefusal` reads the card back from a 409), and `ConversationsApi.capabilities` declares `confirm_card`, which `Agent44.configure` sets for the SDK's own chat. Needs agent44 with AI actions.
- `Agent44.setStrings`: replaces the screens' text without configuring again (when the user changes your app's language). The README's new "Translate the screens" explains how to supply translations per language, placeholders, and plural forms (override a `…Label` method).
- `Agent44Strings.supportUnavailable` and `keySetupTitle`, `keySetupHowTo`, `keySetupSteps`, `keySetupDebugOnly`: the key setup screen's text, which was English only. `configure`'s strings now reach it even when the key is missing or malformed.
- `Agent44Exception.code` and `.body`: the server's reason and whole JSON error, when it sent them. `Agent44ErrorContext.userToken` reports an `onTokenExpired` that threw.

### Fixed

- Confirm cards tell screen readers how it went (working on it, done, didn't work, cancelled, expired) when their status changes, and no longer read out every finished card when the chat opens.
- Ask AI answers draw `inline code` without its backticks, and list each cited article once under Sources.
- Picker buttons, quick replies and fields use the chat's ink and card colours, so their labels read at 4.5:1 or more in dark mode whatever the brand colour.
- The messenger's close button uses `Agent44Strings.close` for its tooltip instead of Flutter's own English.
- Section labels ("Popular articles", "Recent message"…) take a second line instead of being cut off when the text is larger than 130%.

## 0.7.0

Workflows replaced bot scenarios in agent44 (AI agent › Workflows). This release needs an agent44 server with workflows (`POST /v1/workflows/<slug>/run`, `starter` on `/v1/messenger`, `sender_kind` on messages); bot scenarios' route is gone, so 0.6.0's `runBotScenario` fails with a 404 against it.

### Breaking

- `Agent44.runBotScenario` and `Agent44Client.runBotScenario` are now `runWorkflow(slug)`, which calls `POST /v1/workflows/<slug>/run` for a workflow whose trigger is "started by your app". 404 for an unknown or turned-off workflow, or one the workspace's plan doesn't run; 409 when the conversation is already in a workflow.

### Added

- The messenger's starter (`MessengerSettings.starter`, `WorkflowStarter`): a new chat shows the workflow's greeting and question before anything is stored, with the question's choices as quick replies. The chat's first message, tapped or typed, carries it back (`ConversationsApi.create`'s `starter`, `StarterAnswer`, kept with the message in the outbox), and the conversation opens with the workflow's messages.
- Quick replies: a picker with `style: quick_replies` (`PickerStyle.quickReplies`) draws its choices as chips over the message box, for the newest message only, until it's answered. The bubble shows the question alone (the message's `body` also lists the choices as text, for apps that can't draw chips).
- `Message.senderKind` (`SenderKind.aiAgent`, `SenderKind.workflow`) and `Message.isFromAiAgent`: a workflow speaking under the workspace's name gets an initials tile, never the AI agent's face or the AI label.

## 0.6.0

### Added

- In-app messages whose button starts a chat (`open_chat`, `InAppMessageAction.openChat`): the button opens a new conversation, where the workspace's AI agent answers first when it's on. The SDK declares the `open_chat` capability, so released SDKs never get these messages.
- `MessengerSettings.showUpdates`: the messenger leaves out its Updates tab when the workspace switches it off in Design studio › Messenger (`show_updates` in `/v1/messenger`). The newest update still shows on the home.

### Changed

- The AI agent has a face, the same as on the web (agent44's Horizon character): a dark planet tinted from the brand colour with two white eyes. It shows beside the AI agent's messages, its typing indicator is the eyes sliding side to side instead of three dots, and `Agent44Launcher` shows the eyes instead of a chat bubble (pass `icon:` to keep an icon). Teammates keep their photo or initial.
- The messenger's Updates tab leads with the newest update, large (its main image, labels and date, title and a two-line summary, with no card around it), then lists the earlier ones under "Earlier" as a title and date on one line.
- The help center's home is laid out like the web messenger's Help tab: a pill-shaped search field, the help center's tabs as pills (near-black when selected), then the tab's collections (name, description, article count) and loose articles as rows on the page instead of inside cards. A collection's screen lists its sub-collections and articles the same way.
- Changelog labels: "New" is in the brand colour and the others are grey on every SDK.
- The Updates list has no "Load more" button: the next page loads by itself as you scroll near the end, with a small spinner until it arrives.
- Screens that are still loading their first content (Updates, Help, Messages) show only a spinner on the backdrop, without the title bar.
- The help center's tab pills are smaller (36 points high, still a 44-point tap area).
- "Powered by agent44" opens `https://agent44.ai/?utm_source=flutter_sdk&utm_medium=referral&utm_campaign=powered_by` in the browser, the same link (with each SDK's own `utm_source`) as the web messenger and the other SDKs.

### Fixed

- Screen readers read out a reply that arrives while the chat is open (who wrote it, then its text), and conversations' unread dots say "Unread reply". New strings: `unreadReply`, `incomingMessage` (`incomingMessageLabel`), `sentAFile`.
- A message waiting for an event (`trigger`) is no longer lost when the app tracks the event before the launch check has its messages, or while another message is on screen: the event waits (up to a minute, the last 10 events) and its message shows once the check lands or the message on screen closes.

## 0.5.0

### Added

- Surveys: an in-app message can ask a 0 to 10 score, a star rating, a choice or a written answer (`InAppMessageKind.survey`, `InAppMessage.survey`, `EngagementApi.respondToSurvey`). A star rating at or above the survey's threshold offers the store's review page afterwards.
- Event triggers: a message with `InAppMessage.triggerEvent` waits for `Agent44.trackEvent` with that name instead of showing at launch.
- Two button actions: `InAppMessageAction.deepLink` (the app's own scheme, opened only when it's in `deepLinkSchemes`) and `InAppMessageAction.requestPush`, which calls the new `Agent44.configure(requestPushPermission:)` callback.
- `/v1/prompts` is sent `caps` (`EngagementApi.capabilities`) so agent44 only returns messages this app can show, and `push=granted` once notifications are allowed.
- Push registration sends `utc_offset_minutes`, for campaigns sent at each user's local time.
- Changelog updates and posts show their main image (`ChangelogEntry.image`, `Post.image`, set in the dashboard's editor) above the title, and on the update cards in place of the first image in the text.
- `Agent44.pushImageUrl(data)` reads a campaign's image (`a44_image`): an `https://` address or null, for your own notifications or a notification service extension.
- The SDK reports changelog updates and posts as seen and opened (`EngagementApi.trackChangelog`, `trackPost`; once each per session, best effort), so the dashboard's Engagement analytics count what happens inside the app.

### Changed

- "Talk to the team" at the bottom of the help center is a full-width button, not a text link.
- An update without an image no longer shows a grey image box on the home.
- While the workspace's logo loads, its tile is neutral instead of a blank square of the brand colour.
- On Android, the tab bar's colour runs on under the system navigation bar instead of a black strip.

### Fixed

- Text and icons on a brand-coloured button (Ask AI, the launcher) are now white whenever white reaches 3:1 on the brand colour, and black only on light colours such as yellow or orange. Before, white needed 4.5:1, so a saturated colour like pure red got black text that was hard to read.

## 0.4.0

### Added

- The home's greeting ends in "!" ("Hi there!") with a waving hand drawn by the SDK itself (wave.svg, bundled), instead of the 👋 emoji, which didn't draw on devices without an emoji font. The greeting, screen titles and the selected tab's label are a step lighter.
- Every SDK screen (home, messages, chat, help center, collections, articles, search, Ask AI, the changelog and posts) now sits on the messenger home's backdrop: a soft wash of the brand colour from the top end corner with twinkling brand-coloured dots. It is one shared component, still under Reduce Motion.
- A missing, malformed or refused public SDK key no longer leaves the app stuck or the screens empty. The SDK's screens show "agent44 isn't set up", what's wrong with the key and, in debug builds, the steps to get one from Settings › Apps. Release builds say only that support isn't available.

### Fixed

- The chat header's "Online" dot is green, as on the home. It took the brand colour, which read as offline when the brand is red.

### Changed

- `configure` with a missing or malformed key no longer throws in debug builds: it reports the problem through `onError` and the logs, and the screens show it, so the app always starts.

### Changed

- Identity verification is the workspace's in agent44 now: one secret (Settings › Identity
  verification) for every app, and new workspaces start with Enforce on. Docs updated; nothing
  changes in the SDK's requests.
- `identify()` with a `signature` while the SDK keeps the user in plain SharedPreferences (the
  default storage) logs a one-time warning in debug and profile builds, pointing to
  `SecureIdentityStorage`: the signature is enough to act as the user and device backups copy
  SharedPreferences. Release builds log nothing.

- The SDK's screens (the messenger, the chat, the help center…) slide up from the bottom edge as
  they open and back down as they close, instead of the platform's page transition, so they're
  already moving while their content loads. In place under reduced motion.
- The brand-coloured dots over the brand gradient on the messenger's home, the chat and chat
  messages now twinkle gently, each group of dots fading on its own beat, like the web messenger.
  Still under reduced motion.
- Sending a chat message feels instant. The message is in the thread the moment the user presses
  Send, with "Sending…" under it, and the composer is empty and ready for the next one; the SDK
  sends it in the background. Messages go out one at a time, in the order written, and a message
  written while a new conversation is still being opened goes into it.
- A message that can't be sent is no longer left in the composer with an error above it. It stays
  in the thread as "Not sent" with the reason, **Try again** and **Delete**. When agent44 couldn't
  be reached (offline, a timeout, a server error) the SDK first tries again by itself, twice.
- Unsent messages are kept on the device (their text and the ids of uploaded files, in the SDK's
  storage) and go out when the app next starts, comes back to the foreground or reaches agent44
  again. `logout()` removes them.
- `MessageSent` now fires when agent44 has stored the message, which can be a moment after the
  user pressed Send.
- A photo the user sends is drawn from the device, so it doesn't reload when the stored message
  arrives.
- After a message is sent the chat checks for a reply a second later instead of at its usual
  pace (unless you set `ConversationScreen.pollInterval` above a minute).

### Added

- Every message the chat sends carries a client id, so a retry can never send it twice: agent44
  stores one message per id and answers a repeat with the stored one. For your own screens:
  `ConversationsApi.newClientId()`, the `clientId` argument of `conversations.send` and
  `conversations.create`, and `Message.clientId`.
- `Agent44.client.outbox` (`MessageOutbox`, with `OutgoingMessage`, `OutgoingAttachment`,
  `OutgoingStatus` and `OutboxSent`): the queue the chat sends through, for apps that build their
  own chat.
- `MessengerSettings.idempotentSends`: whether the agent44 server stores client ids. The SDK
  retries a send by itself, and sends what an earlier run left unsent, only when it's true. Against
  a server that doesn't say so, a failed message waits for the user's "Try again", as before.
- `Agent44Strings.sending`, `notSent` and `deleteUnsent`.
- A typing indicator. While the AI agent is working on an answer, its name, the AI label and three
  pulsing dots show under the thread, from a moment after the user's message until the answer
  arrives (the dots stand still when the device asks for less motion). For your own screens:
  `Conversation.typing` (`ConversationTyping`), read with each `conversations.get`. It's null
  against an agent44 server that doesn't send it. `Agent44Strings.typing` is what a screen reader
  says.

### Fixed

- A reply stored just before the user sent a message could be missing from the thread until it was
  reloaded: the chat asked for news since the message it had just sent. It now asks since the newest
  message a check returned, as the API asks.
- A full reload that was already on its way when a message was sent could take that message off
  the screen until the next check.

## 0.3.0

### Changed

- Needs Flutter 3.38.1 and Dart 3.10 or newer (`environment.sdk: ^3.10.0`). The dependencies already
  did; the pubspec said Flutter 3.27 and Dart 3.6, so pub.dev showed the wrong compatibility.
- The SDK's screens no longer use the app's theme. They get their own Material 3 theme from the
  brand colour, in the app's light or dark mode, with the platform's font, so an app's font,
  component themes (including `ListTileTheme`, button theme and similar widgets above its
  navigator) and theme extensions can't break their layout. `Agent44Theme.fontFamily` sets a
  font; `Agent44Theme.light` and `dark` still replace the theme entirely.
- `Agent44.embed` and `Agent44Launcher` use the SDK's theme too.
- The messenger is redesigned, with tabs along the bottom: **Home**, **Messages**, **Help**
  (when the workspace has a help center) and **Updates** (when the changelog has any).
  - **Home:** the workspace's logo and name with a round close button, a soft brand-colour gradient
    with a scatter of brand-colour dots in the corner, a large two-line greeting (the workspace's greeting over "How can we help?" in
    grey, `Agent44Strings.startCardTitle`; the workspace's intro isn't shown there), a near-black
    "Send us a message" button with when the team replies under it, then the most recent
    conversation, popular help articles, news and the newest changelog update, each in a white
    card, and a "Powered by agent44" footer with a blue dot (`Agent44Strings.poweredBy`).
  - **Messages:** every conversation in white cards, today's then earlier ones, named after its
    subject or "{workspace} support", with a floating "Ask a question" button.
  - **Help:** search, the help center's tabs as filter chips, and its collections with their
    descriptions and article counts. Ask AI is no longer listed there; `Agent44.showAskAi` still
    opens it.
  - **Updates:** the newest update in a large card (its first image, labels, date, title and
    summary), earlier ones listed by title and date; each opens on its own screen.
  - Neutral grey pages, white bordered cards and near-black buttons, with the brand colour for
    accents, in light and dark mode.
  - On tablets (600pt and wider) the tabs move to a navigation rail at the side, under the
    workspace's logo, with the current tab on a faint brand-colour block. The home puts the name
    over the greeting, the button in the first column, and the sections in two columns:
    conversations and news, then popular articles and the newest update (with its image across the
    top). The content is up to 960pt wide. Screens opened on their own stay a centred column up to
    600pt wide.
- Greetings drop emoji, which not every device's fonts draw, ending with a full stop instead:
  "Hi there 👋" shows as "Hi there.", on the home and in an empty chat.
- The chat is redesigned to match the messenger: the grey page with the brand-colour gradient and
  a scatter of brand-colour dots (`BrandDots`) in the corner, white round buttons at the top (close, search help, earlier conversations), and a white
  card with the workspace's logo, name, when the team replies and an "Online" label that scrolls
  with the messages. The user's bubbles are on the faint brand colour with dark text, the team's
  on white cards under the speaker's face, name and time; days are a centred label. The composer
  is a white card with the field on top, paperclip and photo buttons (instead of one button and a
  sheet) and a near-black "Send" button. A photo on its own is framed by its bubble, with a grey
  "Photo" card while it loads. `Agent44ChatStyle` now defaults to `bubbleRadius: 20` and
  `tailRadius: 6`; `headerGradient` is deprecated and does nothing.
- The help search is redesigned: a "Search" title with the close button, a white field that
  takes the brand colour when focused, with a button to clear it, then "Articles · n" in a white
  card, with the words searched for highlighted in titles and passages, and "Can't find it?" over
  a "Send us a message" button (which goes back to the chat when the search was opened from it).
  `HelpSearchScreen` takes `onContactTeam` to change what that button does.
- New strings: `Agent44Strings.attachPhotoTooltip`, `searchTitle`, `clearSearch` and `cantFindIt`.
- In-app messages are redesigned to match the messenger, on phones and tablets. Each is drawn on
  the page grey (white for banners) with a soft gradient of the brand colour (the dashboard's, or
  `Agent44Theme.brandColor`) in the top end corner: the same gradient as the home and the chat.
  The title is large and near-black, with the body under it in grey at the same size; buttons are a
  near-black pill with an icon (a download arrow to update, an arrow to open, a tick to close) and
  a plain "Not now".
  - **Recommended update:** a sheet with a "Version 2.4" label.
  - **What's New:** a sheet with the update's labels ("New", "Improved"…). Its body shows in the
    sheet only when the button doesn't open the update.
  - **Announcements:** a sheet, a card in the middle of the screen, or a white banner at the top
    with a round close button.
  - **Chat:** a card with the brand-colour dots of the home and the chat over its gradient, the sender's face (or initial on the brand colour), "Priya from
    {workspace}", the message, a round reply field with a near-black send button, and "Powered by
    agent44" (smaller on phones).
  - **Force update:** a full screen with the workspace's name beside a download icon on the brand
    colour, the message, and an "Update now" pill: at the bottom on phones, under the message,
    centred on the screen, on tablets.
  - On tablets (600pt and wider) the text is larger, sheets are up to 640pt wide, cards 520pt and
    chat messages 480pt.
  - Cards in the middle of the screen sit flat on the dimmed app, with no shadow.
  - In dark mode cards and sheets are a dark grey with a hairline edge, so they stand out from the
    dimmed app; the gradient, labels and buttons follow the dark palette.
  - A message waits up to 3 seconds for the workspace's settings, so it has the brand colour and
    name even at the first launch.
  - New strings: `Agent44Strings.version` ("Version {version}") and `fromWorkspace` ("from {name}").
- The chat and the help search draw every icon from SVG path data, like the messenger.
- `HelpCenterScreen`, `CollectionScreen`, `ChangelogScreen` and `ConversationListScreen` have the
  same look when opened on their own. The changelog lists updates as cards instead of showing every
  body inline.
- The messenger's tabs and the screens above use the SDK's own line icons (home, messages, help,
  updates, send, close, chevrons, articles, search, Ask AI…), outlines with round ends drawn from
  SVG path data in the package, so they need no icon font or extra dependency.
- Help articles open their page on the help center's website in a web view, under the SDK's
  header, instead of being rendered natively. Links to the help center's other pages stay in the
  view (the back button returns through them); other links open in the browser. A thin bar shows
  progress, and a page that fails says so, with "Try again". "Was this helpful?" is the web page's
  own now. The SDK still records the view. `ArticleScreen` takes the article's `url` when known;
  given only an id, it looks the page up first.
- New dependency: `webview_flutter` (the Flutter team's). Apps need Android API 24 and iOS 15 or
  newer: `webview_flutter`, `url_launcher`, `shared_preferences` and `image_picker` need API 24,
  and `image_picker` needs iOS 15 on Flutter 3.47 and newer (`file_picker` needs iOS 14 before
  that). The README's Quick start says so.
- A help article's web page opens the chat when its contact link (the help center's
  `contact_url`) is tapped, instead of the browser or the web contact page, and counts it as a
  contact tap for that article. The article screen has "Talk to the team" under the page too, as
  the help center's home does (`Agent44Scope.onContactTeam`; neither without one).
- Links in chat messages (written by teammates, the AI agent or bots), attachments, help articles
  and their web pages, changelog updates, posts and in-app message buttons open only when they're
  `https://`, `http://`, `mailto:` or `tel:`, or one of the app's `deepLinkSchemes`. Anything else
  (`intent:`, `javascript:`, `file:`, `data:`, another app's scheme) does nothing and is logged.
  Before, any scheme was handed to the system. Push campaign links keep their stricter rule
  (`https://` and `deepLinkSchemes` only).
- Every piece of text the screens show is translatable. `Agent44Strings` gains `justNow`,
  `minutesAgo`, `hoursAgo`, `monthsShort`, `dayMonth`, `dayMonthYear`, `ratingStar`,
  `playVideo`, `gif`, `citation` and `citationWithTitle`, with English defaults.
- Right-to-left languages: chat bubbles (with their tails and avatars), Ask AI, the headers, the
  messenger home and its tablet layout, the launcher's badge, and quotes and callouts in changelog
  updates and posts mirror correctly.
- Force updates always lead somewhere. Without a store link, iOS finds the app's App Store page
  from its bundle id (Apple's public lookup, sent without the SDK's key or the user's identity)
  and Android opens Google Play. When there's no store page at all, the force update is skipped
  rather than leaving users on a screen they can't close.
- A force update comes back when the app's own navigation removes it (`pushAndRemoveUntil` after
  a splash screen, `pushReplacement`, routers).
- An in-app message check that failed (offline at launch, for example) runs again when the app
  comes back to the foreground or on the next `checkInAppMessages()`. A check that worked still
  runs once per launch.
- Help center reads (collections, articles, one article) no longer put the user id in the URL;
  it's sent only in the `X-A44-User-Id` header.
- Push campaign links open only when they're `https://` or use a scheme you list in the new
  `Agent44.configure(deepLinkSchemes: [...])`. Other links (`http:`, `tel:`, `intent:`, another
  app's scheme) are ignored and not passed to `onOpenUrl`. If you route `myapp://` campaign links
  through `onOpenUrl`, add `deepLinkSchemes: ['myapp']`.
- The SDK writes nothing to the device log in release builds; debug and profile builds log as
  before.
- The chat stops polling for replies while another screen (help search, conversation history, a
  sheet) covers it, and checks once as soon as it's back on top.
- The chat polls at the rate agent44 suggests with each answer (the new `X-A44-Poll-After`
  header, `ConversationThread.pollAfter`): every 2 seconds while the AI agent is answering, then
  slower as the conversation goes quiet, up to every 30 seconds once it's closed, instead of every
  4 seconds throughout. It's kept between 2 and 60 seconds; without the header it polls every
  `pollInterval` (4 seconds) as before. Checks never overlap: a push, a resume or a poll that comes
  while one is under way runs once it's done, so a slow network can't pile requests up. After a
  failed check it waits twice as long each time, up to a minute. Sending a message, a push for the
  conversation and coming back to the foreground still check at once.
- The chat also pauses polling in a hidden tab (an `IndexedStack` that isn't showing it, an
  `Offstage`), and `ConversationScreen.isOpen` is true only while the chat is visible: on top, in a
  tab that's showing, with the app in the foreground. So `Agent44.handleForegroundPush` now asks
  to show a reply's notification while the chat is covered or hidden, where the user wouldn't see
  the reply.
- Chat attachment previews, GIFs and carousel images are decoded at display size, which cuts
  memory use in image-heavy conversations.
- The README's "Data the SDK collects" covers help articles' web pages: they get no user or SDK
  id, keep their own visitor id in the web view's storage (not cleared by `logout()`), send
  "Was this helpful?" answers without tying them to the user, and can embed YouTube, Vimeo and
  Loom videos that load from those providers. It also lists the OS version and Android API level
  sent with in-app message checks, and says `onError` sends nothing anywhere. The pubspec
  description no longer calls the help center native.
- The pub.dev package no longer includes internal notes (`doc/api-additions.md`, the launch
  checklist), and the listing links to the issue tracker and documentation.
- The pub.dev listing and the README show screenshots of the messenger, a conversation, the help
  center, Ask AI, updates and a force update: the SDK's own screens, drawn with demo data
  (`tool/screenshots/generate_test.dart` makes them again).
- The README and API docs for identity verification, segments, timeline events and bot scenarios
  match the agent44 server, which now supports all of them: where each is set up in the dashboard,
  what Enforce refuses, and the limits. Segments target push campaigns and in-app messages (all but
  force updates).
- The messenger's Messages tab, in the bottom bar and on the tablet rail, has a badge with the
  number of conversations with unread replies (read out as "Messages, 2 unread"). The home's
  "Recent message" card shows the newest conversation with an unread reply, else the newest one.
  `Agent44.unreadCount` follows the messenger's own loads too, so the launcher and the badge agree,
  also when the messenger is embedded with `Agent44.embed`.

### Fixed

- In-app messages no longer close one of your app's screens. A banner that opens a changelog
  entry now opens it over the current screen instead of replacing it, and a sheet or modal closes
  only itself, even after a double tap, a slow store lookup, or the user closing it first. Double
  taps on message buttons count as one click and open the store once. Sheets and modals that
  aren't dismissible can no longer be closed with Android's back button.
- Picking a file over 10 MB no longer reads it into memory first: the messenger checks its size
  and refuses it straight away with "Files can be up to 10 MB", so a very large file can't run the
  app out of memory. The same check covers photos, such as long animated GIFs.
- An update prompt's "Update now" opens only `https://` store links. Any other link (`intent:`,
  `market:`, `http:`…) is ignored and logged in debug builds, and the SDK opens the app's Google
  Play or App Store page instead.
- On Android, the help article web view can no longer load `file://` or `content://` URLs.
  `webview_flutter_android` is now a direct dependency (`^4.12.0`, the range `webview_flutter`
  already asked for).
- "Talk to the team" under a help article, an article's "Contact us" link, Ask AI's contact button
  and a force update's "Contact support" open the chat, as documented. They opened the messenger's
  home, and from the messenger's Help tab stacked a second messenger.
- A help article whose page redirects to another host on its first load (the help center's custom
  domain, `www.` to the apex, a login page) stays in the article's web view instead of going blank
  and opening the browser. After that load, its pages and the article's are the help center's;
  links to other sites still open in the browser. An `http://` article or link to the help center
  loads over `https://`, and a page that only works over `http://` isn't loaded in the view.
- A help article's views and contact-link taps are counted once. The web view loads the page with
  `?a44_embed=sdk`, so the help center leaves them to the SDK (recorded against the user's contact)
  and keeps only "Was this helpful?"; other articles opened inside the web view are recorded as
  views too, once each, and a contact tap counts against the article on screen.
- A help article's contact-link tap is counted when the app gives the SDK no `onContactTeam` too.
  The link still opens as before (the browser or the web contact page); until now neither the
  page (which leaves it to the SDK) nor the SDK recorded it.
- A light brand colour (a yellow, a light cyan) is readable as text and icons: the selected tab,
  links, the Online pill, "New" labels and search highlights darken it, keeping its hue, until it
  reads at 4.5:1 (lightening it in dark mode); fills and the gradient keep the colour as set. Text
  on brand-colour buttons is black when white doesn't read and black reads better.
- An empty chat no longer shows when the team replies twice: the note under the intro is
  hidden when the workspace's intro already says it (`MessengerSettings.introMentionsReplyTime`).
- `Agent44.logout()` no longer throws when agent44 can't be reached. The user is always signed
  out on the device, the unread badge resets, and push registers again at the next launch.
- A failed `Agent44.identify()` throws `Agent44Exception` and leaves the previous identity in
  place, so calling it again works. Before, the new user id was kept without the server knowing.
- Ask AI no longer spins forever when the connection stalls: the answer stream fails after 30
  seconds without data (`Agent44Http.streamIdleTimeout`).
- If the store can't be opened from a force update, the screen stays and says so.
- Tapping a source, attachment or link with a malformed URL no longer throws.
- `Agent44.configure` no longer throws in release builds. A missing, secret or malformed key, or
  storage that can't be read, is logged and the SDK stays off for that launch: `isConfigured` is
  false, screens don't open, `Agent44Launcher` hides and other calls do nothing. Debug builds still
  throw. Calls made before `configure` are skipped the same way in release builds.
- The key check accepts any well-formed `a44_pub_` key, so a new key format can't break apps
  already in the stores, and it says when an `a44_sec_` secret key was passed by mistake.
- `Agent44.openChat` opens the chat at once and finds the latest open conversation while it shows
  a spinner (`ConversationScreen(resumeLatest: true)`). Screens no longer wait for the messenger
  settings, and tapping the launcher or calling `openChat` / `show…` again no longer stacks
  duplicate screens.
- The SDK's screens, in-app messages, launcher and `Agent44.embed` work in apps built on
  `package:material_ui` (the default for new apps since Flutter 3.50) without
  `MaterialUiCompatibilityBridge`, and follow the device's dark mode there. Before, they threw
  "No MaterialLocalizations found".
- The message box says why an attachment was refused: photo access denied, the picker failed, a
  file type it can't send, a file over 10 MB, or the 10-file limit (checked before the picker
  opens). Removing a failed attachment clears its message, and failed ones don't count towards the
  limit. New strings: `attachmentLimit`, `attachmentUnsupported`, `attachmentTooLarge`,
  `attachmentPermissionDenied`, `attachmentPickFailed`.
- Ask AI no longer reports an uncaught `ClientException` to the app's crash reporter when the
  connection drops mid-answer, and the screen no longer stays on "answering": it says what went
  wrong, keeps any partial answer and offers "Try again" (not after the question limit).
  `HelpApi.ask` always ends with exactly one `AskDone` or `AskFailed` and never with an error, also
  when the server stops early; `AskFailed.reason` (`AskFailure.rejected`, `network`, `interrupted`,
  `unexpected`) helps screens you build yourself. New string: `Agent44Strings.askAiInterrupted`.
  Invalid UTF-8 in an answer is replaced instead of failing it.
- Tapping a reply notification that launched the app opens its conversation. `handlePushTap` can be
  called before `runApp` or before `configure` finishes; the conversation opens once the
  `navigatorKey`'s navigator is up (within 30 seconds). A later tap replaces it, and `logout()` or
  signing in as another user drops it. It now returns `true` for a reply waiting to open.
- Sending the first message of a new conversation no longer shows an error when the server's
  response leaves out the messages; the message counts as sent and the thread loads to show it.
- Images that fail to load (avatars, the full-screen image viewer) fall back quietly instead
  of reporting errors to your app's crash reporter.
- An empty changelog says "No updates yet" instead of "No articles match"
  (`Agent44Strings.changelogEmpty`).
- The changelog shows when "Load more" fails (the error and "Try again" at the end of the list)
  and when a pull-to-refresh fails (a snack bar with "Try again", keeping the loaded updates).
- Opening the messenger offline no longer reports an uncaught error to the app's crash
  reporting. It still shows Try again.
- A messenger reload that fails (going back to Home, coming back from a conversation, a
  pull-to-refresh, signing in) no longer replaces the whole messenger, tabs included, with an error
  screen. The home stays and a snack bar says why, with "Try again"; the error screen only shows
  when nothing has loaded yet. Tapping Home while it's still reloading no longer starts another load.
- The Updates tab no longer disappears when the changelog fails to load during a reload: the last
  known updates stay.
- A messenger opened on a tab it doesn't have (`initialTab: MessengerTab.updates` with an empty
  changelog) opens on Home and keeps it like any other tab, instead of rebuilding it from scratch
  after the first tab switch.
- The help center, its collections, the help search, the changelog, a changelog update and a post,
  opened on their own, end their lists clear of the iPhone home indicator, and so does the
  messenger home's "Powered by" on tablets.
- Closing the chat while a message is still sending no longer touches the disposed message box
  (in debug builds, a "used after being disposed" assertion, taken for a failed send).
- A reply that isn't JSON (a hotel or airport Wi-Fi login page answering 200, or bytes that aren't
  UTF-8) is now `Agent44Exception('Unexpected response')` with its status, not a `FormatException`,
  and an attribute that can't be encoded as JSON (a `DateTime`) in `identify` or `setAttributes` is
  now an `ArgumentError`, with nothing sent, not a network-error `Agent44Exception` worth retrying.
  `trackEvent` still never throws for its `data`.
- Large text sizes (iOS's accessibility sizes, Android's up to 2×) no longer clip or overflow: the
  title bars, the home's name, the chat's "Online" label, the help center's tab chips, the tablet
  rail's tabs and carousel cards in the chat grow with their text, "Powered by agent44" wraps, and
  a changelog card's version and date go to a line of their own when they don't fit. The look at
  the default size is unchanged.
- Identifiers no longer go in URLs, where CDN and access logs keep them (LR-21): help search, Ask AI,
  "Was this helpful?" and help events stop sending `user_id` in the query (the server reads the
  `X-A44-User-Id` header every request already carries), and `logout` removes the push token with
  `DELETE /v1/push/devices` and `{"token"}` in a JSON body, not in the path.

### Added

- `Agent44.configure(onError:)`: an `Agent44ErrorHandler` called with the error, its stack trace
  and an `Agent44ErrorContext` (`configure`, `ping`, `push_token`, `settings`, `unread_count`,
  `in_app_messages`, `tracking`, `storage`, `ask_ai`) for each failure the SDK recovers from and
  used to only log or drop, in release builds too, to forward to Crashlytics or Sentry. Expected
  states (no help center, Ask AI over its limits) aren't reported, reports never carry message
  contents or push tokens, and a callback that throws can't break the SDK. README: "Reporting SDK
  errors".
- `Agent44Scope.deepLinkSchemes` and `Agent44Scope.openLink`, which open a link under the SDK's
  link rules, for screens you build yourself.
- A force update has a small **Contact support** button under "Update now"
  (`Agent44Strings.contactSupport`). It opens the messenger over the force update (through
  `Agent44Scope.onContactTeam`), and closing it comes back to the force update, so a user who
  can't update can still reach the team. It isn't reported as a click.
- The in-app message check sends the device's system to `/v1/prompts`: `os_version` and, on
  Android, `os_api_level` (`DeviceContext.osApiLevel`, from `Build.VERSION.SDK_INT`, read by
  `DeviceContext.load()`). agent44 leaves out a force or recommended update whose new build needs a
  newer system than the device has, so nobody is locked out by an update they can't install.
  Servers that don't know the parameters ignore them, and updates show as before.
- In-app messages (all but force updates) can be limited to a saved segment in agent44; the server
  matches the user, so nothing changes in the app. Identify the user and set their segments
  before the check runs.
- `MessengerScreen(initialTab:)` and `MessengerTab`, and `HelpCenterView`, `ChangelogView` and
  `ConversationListView`: the tabs' contents, to embed in your own layout.
- New strings: `homeGreeting`, `homeTab`, `updatesTab`, `recentMessage`, `latestUpdates`,
  `earlier`, `askQuestion`, `conversationWith`, `articleCount` and `articleCountOne`, and
  `unreadConversations` for the Messages tab's badge.
- `SecureIdentityStorage` keeps the signed-in user's id and identity-verification signature in a
  secure store you provide (the Keychain and Keystore, through flutter_secure_storage for example)
  and everything else in SharedPreferences. Pass it as `Agent44.configure(storage: …)`. Users
  signed in with an earlier version move across at the next launch and stay signed in.
- README: what data the SDK collects (for the App Store's privacy labels and Google Play's Data
  safety form), and how to keep the identity signature out of backups.
- README: error handling, with a table of which calls throw `Agent44Exception` or `ArgumentError`
  and which never do, and a `try`/`catch` example. Every public method's API docs now say what it
  throws. `trackEvent` no longer claims it never throws: an invalid event name throws
  `ArgumentError` (synchronously from `Agent44.client.users.trackEvent`, through the returned
  future from `Agent44.trackEvent`).
- `SUPPORT.md` and a README Support section: where to get help, how versions are numbered, and how
  long each SDK version keeps working (at least 12 months after the next minor version, with 90
  days' notice before support ends).
- The chat loads older messages as the user scrolls to the top, a page at a time, with a spinner
  while it loads and "Try again" if it fails; it used to show only the latest 200. Needs the agent44
  server with conversation paging; with an older server the chat shows the latest 200 as before.
  For your own screens: `ConversationsApi.get` takes `before`, `beforeId` and `limit`, and
  `ConversationThread.hasMore` says when older messages exist.

## 0.2.0

A chat that looks like a modern support widget, and the features from crisp_chat
that the SDK lacked. Needs server additions (segments, events, rich messages, identity hashes),
which agent44 now supports.

### Breaking

- `Agent44.identify` (and `Agent44Client.identify`) take an `Agent44User` instead of named
  parameters: `identify(Agent44User(userId: …, email: …, name: …))`. A malformed email,
  avatar, company URL or signature throws `ArgumentError`.
- `Agent44Strings.composerHint` defaults to "Compose your message…".
- The conversation and messenger screens are redrawn (below). `MessageBubble` and `Composer`
  are now built from the chat's entries; apps that only open the screens are unaffected.

### New look

- The chat has a brand-colour header with up to three of the team's faces, the workspace's
  name and a green dot with when the team replies. It shrinks as the thread scrolls, with
  buttons for help search and previous conversations.
- Bubbles group by speaker (five minutes, same day) with a tail corner, the avatar by the last
  bubble and the name (and an "AI" pill) above the first. Day separators, a time under each
  group, and "Sent" under the user's last message.
- A flat composer with a paperclip and a brand-colour send button.
- A note under the user's first message with when the team replies.
- A greeting for an empty chat.
- The messenger home has a hero header and a raised "Send us a message" card.
- `Agent44ChatStyle` (`Agent44Theme.chatStyle`) sets bubble radius, tail, header gradient, team
  faces and bubble colours.

### New features

- `Agent44.openChat(context)` opens the latest open conversation, or a new one.
- `Agent44Launcher` is a round chat button with the unread count. `Agent44Launcher.location`
  follows the dashboard's left or right setting.
- `Agent44.events` is a stream of `SessionLoaded`, `ChatOpened`, `ChatClosed`, `MessageSent`,
  `MessageReceived`, `PushReceived`, `PickerAnswered` and `FieldSubmitted`.
- `Agent44.sessionId` gives the device's session id.
- Richer profile: `phone`, `avatarUrl`, and `company` with employment and geolocation.
- **Identity verification:** `Agent44User.signature`, an HMAC-SHA256 of the user id, is sent as
  `X-A44-User-Hash` on every request and cleared on logout.
- `Agent44.setSegments([...], overwrite:)` and `Agent44.trackEvent(name, data:, color:)` for the
  user's timeline.
- **Rich messages** (`MessageContent`): text, file, GIF, audio, picker, field and carousel.
  - `Agent44.showMessage(content)` shows one locally.
  - `configure(welcomeMessages: [...])` opens every new chat with them.
  - Bot messages from the server (`Message.content`) use the same widgets.
  - A picker choice or a field answer is sent as the user's reply, with `reply_to` and `choice`.
- `Agent44.runBotScenario(id)` starts a bot scenario and opens the chat on it.
- `Agent44.settings` (`ValueNotifier<MessengerSettings?>`) holds the messenger settings.
  `Agent44.brandColor` gives the resolved brand colour.
- `MessengerSettings.team` and `position` come from `team.avatars` and `messenger.position`.

## 0.1.0

First release.

- `Agent44.configure` with a public SDK key per platform; `identify`, `setAttributes` (merged; null removes) and `logout`.
- Messenger: home, conversations, polling replies, photo and file attachments, ratings for closed conversations, unread count.
- Help center: tabs, collections, native articles (`DocView`), search, feedback and Ask AI with cited sources.
- In-app messages: force and recommended updates, What's New, announcements (modal, sheet, banner) and chats, once per launch.
- Changelog feed and news posts.
- Push notifications through agent44's push API (`/v1/push/devices`): the APNs token on iOS, the FCM token on Android, `enabled` when the user turns notifications off. `handlePushTap` opens replies' conversations and campaigns' links (reported as opened); `handleForegroundPush` hides a reply whose conversation is on screen.
- Headless `Agent44Client` for every API, for apps that draw their own screens.
