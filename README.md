# agent44 for Flutter

agent44 is in-app customer support for Flutter apps. Add it in a few minutes: a chat with your team and AI agent, a help center, "update your app" screens and What's New. You manage all of it from your [agent44](https://agent44.ai) dashboard.

Works on **iOS, Android and the web** (Flutter web): see [Flutter web](#flutter-web) for what's different in a browser.

Other platforms: [iOS (Swift)](https://github.com/agent44-ai/agent44-ios), [Android (Kotlin)](https://github.com/agent44-ai/agent44-android) and [React Native](https://github.com/agent44-ai/agent44-react-native) have their own SDKs, with the same screens and talking to agent44 in the same way.

<p>
  <img src="screenshots/messenger_home.png" width="180" alt="The messenger's home: a greeting, a button to start a conversation, the latest reply, popular help articles and news">
  <img src="screenshots/conversation.png" width="180" alt="A conversation: the AI agent answers with a help article, then a teammate replies">
  <img src="screenshots/help_center.png" width="180" alt="The help center: search, tabs, collections and articles">
  <img src="screenshots/force_update.png" width="180" alt="A force update: a full-screen message with an Update now button">
</p>

**Guides:** [agent44 for Flutter](https://agent44.ai/platforms/flutter) · [Add support chat to a Flutter app](https://agent44.ai/blog/flutter-support-chat) · [Force an app update in Flutter](https://agent44.ai/blog/force-update-flutter) · [Show a What's New screen](https://agent44.ai/blog/whats-new-screen) · [developer docs](https://agent44.ai/help-center/developers)

---

## Quick start

### 1. Get your SDK key

In agent44, open **Settings › Apps**, pick your app (or **Add app**) and click **Create SDK key**. Copy it: it starts with `a44_pub_` and is shown only once.

> Your app is on both stores? Add it once for iOS and once for Android. You'll get one key for each.
>
> Building for the web too? Add a **Web** app for it and create its key as well (see [Flutter web](#flutter-web)).

### 2. Install the package

```sh
flutter pub add agent44
```

It needs Flutter 3.38.1 or newer, and your app must target **Android API 24** (Android 7.0) **and iOS 15** or newer:

- Android: `webview_flutter`, `url_launcher`, `shared_preferences` and `image_picker` need API 24. Set `minSdk = 24` in `android/app/build.gradle.kts` if your app targets less (`flutter.minSdkVersion` is 24 on Flutter 3.50).
- iOS: `image_picker` needs iOS 15 on Flutter 3.47 and newer (its iOS 13 releases are only picked on older Flutter versions, where `file_picker` still needs iOS 14). Set `IPHONEOS_DEPLOYMENT_TARGET = 15.0` in Xcode and, if your `ios/Podfile` has one, `platform :ios, '15.0'`.

**iOS:** so users can attach photos, add this to `ios/Runner/Info.plist` (inside `<dict>`):

```xml
<key>NSPhotoLibraryUsageDescription</key>
<string>Attach photos to your messages to support.</string>
```

**Android:** so release builds can reach agent44, add this to `android/app/src/main/AndroidManifest.xml`, above `<application>`. Flutter's template only adds it to debug builds, so without it everything works in debug and nothing loads in release.

```xml
<uses-permission android:name="android.permission.INTERNET"/>
```

### 3. Start the SDK

Replace your `main()` with this, using your keys from step 1:

```dart
import 'package:agent44/agent44.dart';
import 'package:flutter/material.dart';

final navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Agent44.configure(
    publicKeyIos: 'a44_pub_YOUR_IOS_KEY',
    publicKeyAndroid: 'a44_pub_YOUR_ANDROID_KEY',
    // publicKeyWeb: 'a44_pub_YOUR_WEB_KEY', // only if you build for the web
    navigatorKey: navigatorKey,
  );

  runApp(MaterialApp(
    navigatorKey: navigatorKey, // the same key as above
    home: const HomeScreen(),
  ));
}
```

The `navigatorKey` lets the SDK show update prompts and in-app messages, and open the chat from a notification. Without it they quietly don't appear.

**Using a router?** Give your router the same key:

```dart
// go_router, with MaterialApp.router
final navigatorKey = GlobalKey<NavigatorState>();
final router = GoRouter(navigatorKey: navigatorKey, routes: […]);

await Agent44.configure(…, navigatorKey: navigatorKey);
runApp(MaterialApp.router(routerConfig: router));
```

```dart
// auto_route: use the router's own root key
final appRouter = AppRouter();

await Agent44.configure(…, navigatorKey: appRouter.navigatorKey);
runApp(MaterialApp.router(routerConfig: appRouter.config()));
```

### 4. Add a chat button

Put the round chat button in the corner of any screen. It shows the unread count, and a tap opens the chat:

```dart
Scaffold(
  floatingActionButton: const Agent44Launcher(),
  floatingActionButtonLocation: Agent44Launcher.onLeft // left or right, as set in agent44
      ? FloatingActionButtonLocation.startFloat
      : FloatingActionButtonLocation.endFloat,
  body: …,
)
```

This works whether your app imports `package:flutter/material.dart` or `package:material_ui/material_ui.dart` (what `flutter create` uses since Flutter 3.50). In a `flutter/material` app, `floatingActionButtonLocation: Agent44Launcher.location` does the same in one line.

You can also open it from your own button:

```dart
ElevatedButton(
  onPressed: () => Agent44.openChat(context),
  child: const Text('Chat with us'),
)
```

**That's it.** Run your app, tap the button and send a message. It appears in your agent44 inbox, and the "Install the SDK" step in your dashboard's setup checklist ticks itself off.

**Check it worked.** Open the chat: you should see your workspace's name and greeting. If the key is wrong or missing, a setup screen says what's wrong with it instead, and the debug console logs `agent44: showing the key problem in place of a screen: …`.

The chat looks like a modern support widget:
- a card at the top with your logo, your name, when the team replies and whether it's online
- grouped bubbles: the user's on a faint tint of your brand colour, your team's on white cards under their name
- a message box with buttons to attach a file or a photo, and a "Send" button

Before you submit to the App Store or Google Play, see [Data the SDK collects](#data-the-sdk-collects) for the privacy labels and Data safety form.

---

## Tell agent44 who your users are

Call this after your user signs in, so your team knows who they're talking to and the user sees their conversations on every device:

```dart
await Agent44.identify(Agent44User(
  userId: user.id,       // your app's own user id
  email: user.email,     // everything else is optional
  name: user.name,
  phone: user.phone,
  avatarUrl: user.photoUrl,
  company: const Agent44Company(
    name: 'Acme',
    url: 'https://acme.com',
    employment: Agent44Employment(title: 'CTO'),
    geolocation: Agent44Geolocation(city: 'London', country: 'GB'),
  ),
  signature: user.agent44Hash, // see "Verify your users" below
));
```

And when they sign out:

```dart
await Agent44.logout();
```

`identify` throws an `Agent44Exception` when agent44 can't be reached. Catch it and try again later: the previous identity stays in place until it works. `logout` never throws for network errors, so it's safe to await in your sign-out flow. [Error handling](#error-handling) lists what every call throws.

People can chat before they sign in too. Their conversations move to their account when you call `identify`.

### Verify your users

Without verification, agent44 trusts the id you send. Anyone with your app's key and a user's id could then read that user's conversations. Identity verification stops that, and **new workspaces start with it enforced**: until your server signs user ids, `identify` is refused (401) and signed-in screens show their error state, while people who haven't signed in chat as usual.

1. In agent44, open **Settings › Identity verification** and click **Generate secret**. The secret starts with `a44_idv_` and is shown only once: copy it into your server's configuration. It belongs on your server only. One secret covers every app in the workspace (iOS, Android and web).
2. When your app signs in, have your server compute the HMAC-SHA256 of the user's id, keyed with the whole secret (the `a44_idv_` included). Return it as lowercase hex.
3. Pass it as `signature` to `Agent44.identify`. The SDK sends it with every request.
4. If Enforce is off in your workspace, click **Turn on Enforce** once your app version with signatures is live.

```js
// Node, on your server
crypto.createHmac('sha256', process.env.AGENT44_IDENTITY_SECRET).update(user.id).digest('hex');
```

While Enforce is off, nothing is refused: a missing or wrong signature is ignored and the id is trusted as sent, so you can ship the app version that sends signatures first. While it's on, a user id with a missing or wrong signature gets a 401: `identify` throws an `Agent44Exception` with `statusCode` 401 (and nothing is saved), and the screens show their error state. People who haven't signed in are unaffected. If your app has no server that could sign ids, an admin can turn Enforce off in the same place; use ids that can't be guessed then.

Enforce is per workspace: every app's key in it is checked against the same secret, because a user's conversations are shared across your apps.

**Rotate secret** replaces the secret at once, and signatures made with the old one stop matching. With Enforce on, update your server straight after rotating (or turn Enforce off, rotate, deploy, and turn it back on).

Either way, use ids that can't be guessed: your database id or a UUID, not an email address or a number like `42`.

### Verify with your sign-in provider instead

If your app signs people in with Firebase Auth, Supabase Auth or an OpenID Connect provider (Auth0, Clerk, Cognito…), connect it in **Settings › Identity verification** and pass the user's sign-in token instead of a signature: no server code needed. The token's `sub` must be the `userId` you pass. Either a signature or a token proves the user; sending both is fine.

```dart
final user = FirebaseAuth.instance.currentUser!;
await Agent44.identify(Agent44User(userId: user.uid, token: await user.getIdToken()));

// Keep it fresh: most requests then never meet an expired token.
FirebaseAuth.instance.idTokenChanges().listen((user) async {
  if (user != null) await Agent44.updateUserToken(await user.getIdToken());
});
```

Tokens expire (an hour, for Firebase). When agent44 answers that the token has expired, the SDK calls `configure`'s `onTokenExpired` once for every request refused at that moment, stores what it returns and sends each request again, once:

```dart
await Agent44.configure(
  publicKey: '…',
  onTokenExpired: () async => FirebaseAuth.instance.currentUser?.getIdToken(true),
);
```

Returning null (nobody is signed in to your provider any more) leaves the request refused. The token is kept like the signature, so the same advice on backups applies.

### Keep the signature out of backups (recommended with verification)

The SDK keeps the signature on the device so the user stays signed in. With your app's key, the user id and signature are enough to act as that user, and the signature doesn't expire until you rotate the secret. By default it's in SharedPreferences, which are plain files that Android's auto-backup and iOS device backups copy, so a backup restored to another phone carries it.

To keep it in the iOS Keychain and the Android Keystore instead, add [flutter_secure_storage](https://pub.dev/packages/flutter_secure_storage) (`flutter pub add flutter_secure_storage`, version 11 or later), copy this adapter into your app, and wrap it in `SecureIdentityStorage`:

```dart
import 'package:agent44/agent44.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// agent44's secure values in the iOS Keychain and the Android Keystore.
class FlutterSecureStorageAdapter implements Agent44Storage {
  static const _storage = FlutterSecureStorage(
    // Readable after the first unlock (so background launches from a push work),
    // and never copied to another device by a backup.
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  @override
  Future<String?> read(String key) => _storage.read(key: 'agent44.$key');

  @override
  Future<void> write(String key, String? value) => _storage.write(key: 'agent44.$key', value: value); // null deletes
}

await Agent44.configure(
  publicKey: 'a44_pub_…',
  storage: SecureIdentityStorage(secure: FlutterSecureStorageAdapter()),
);
```

`SecureIdentityStorage` puts only the user id and signature in the secure store. Everything else (the anonymous id, the last app version, which messages were seen) stays in SharedPreferences.

- **Existing installs keep working.** A user signed in by an earlier version is moved to the secure store on the next launch and stays signed in.
- **A reinstall starts signed out.** Keychain items outlive the app on iOS, so the SDK ignores what it finds there until this install has written it. Pass the adapter as `storage:` directly and everything, the anonymous id included, would come back after a reinstall.
- **`logout()` clears both stores.** If the secure store can't delete, the SDK ignores what's left from then on.
- **If you stop using it**, the user is signed out on the next launch (their id stays in the secure store), so call `identify` again after sign-in as usual.

On Android, a restored backup of flutter_secure_storage's files can't be decrypted on the new phone (the Keystore key isn't backed up). flutter_secure_storage then deletes all of its values, yours included. Leave its two files out of backups. Add `android/app/src/main/res/xml/backup_rules.xml` (Android 11 and lower):

```xml
<?xml version="1.0" encoding="utf-8"?>
<full-backup-content>
  <exclude domain="sharedpref" path="FlutterSecureStorage.xml" />
  <exclude domain="sharedpref" path="FlutterSecureKeyStorage.xml" />
</full-backup-content>
```

and `android/app/src/main/res/xml/data_extraction_rules.xml` (Android 12 and later):

```xml
<?xml version="1.0" encoding="utf-8"?>
<data-extraction-rules>
  <cloud-backup>
    <exclude domain="sharedpref" path="FlutterSecureStorage.xml" />
    <exclude domain="sharedpref" path="FlutterSecureKeyStorage.xml" />
  </cloud-backup>
  <device-transfer>
    <exclude domain="sharedpref" path="FlutterSecureStorage.xml" />
    <exclude domain="sharedpref" path="FlutterSecureKeyStorage.xml" />
  </device-transfer>
</data-extraction-rules>
```

then point your `AndroidManifest.xml` at both:

```xml
<application
    android:fullBackupContent="@xml/backup_rules"
    android:dataExtractionRules="@xml/data_extraction_rules"
    ...>
```

Excluding only some files keeps the rest of your app's backup. If you already have rules files, add these lines to them.

**Without a secure store**, you can still keep the signature out of Android backups: exclude `FlutterSharedPreferences.xml` (the file `SharedPreferences.getInstance()` writes, where the SDK's values are under keys starting with `flutter.agent44.`) in the same two files. That leaves out every value your app keeps with `SharedPreferences.getInstance()` too, so its settings won't come back on a new phone; values saved with `SharedPreferencesAsync` or `SharedPreferencesWithCache` are in DataStore by default and aren't affected. iOS has no way to leave SharedPreferences out of backups, so there the secure store is the only fix.

---

## Everything you can open

Each of these is one line, called from any button or menu:

| What | Code |
|---|---|
| The chat (latest open conversation, or a new one) | `Agent44.openChat(context)` |
| Messenger (home, messages, help and updates tabs) | `Agent44.showMessenger(context)` |
| Start a new message | `Agent44.showNewConversation(context)` |
| Help center | `Agent44.showHelpCenter(context)` |
| Search help | `Agent44.showHelpSearch(context)` |
| Ask AI a question | `Agent44.showAskAi(context)` |
| One help article | `Agent44.showArticle(context, 'abc123def4')` |
| What's new (changelog) | `Agent44.showChangelog(context)` |

The article id is the 10 characters after `/articles/` in the article's web address.

---

## Common tasks

### Show an unread messages badge

```dart
ValueListenableBuilder<int>(
  valueListenable: Agent44.unreadCount,
  builder: (context, unread, child) => Badge(
    isLabelVisible: unread > 0,
    label: Text('$unread'),
    child: IconButton(
      icon: const Icon(Icons.chat_bubble_outline),
      onPressed: () => Agent44.showMessenger(context),
    ),
  ),
)
```

### React to what happens in the chat

`Agent44.events` reports these events:
- the session loading
- chats opening and closing
- messages sent and received
- pushes arriving while the app is open
- answers to pickers and fields

```dart
Agent44.events.listen((event) {
  switch (event) {
    case MessageReceived(:final message): analytics.log('support_reply', {'id': message.id});
    case PickerAnswered(:final pickerId, :final value): analytics.log('picked', {pickerId: value});
    case ChatClosed(): Agent44.refreshUnreadCount();
    default:
  }
});
```

`MessageSent` fires once agent44 has the message. The chat shows a message the moment the user presses Send and sends it in the background, so there's a short gap between the two (longer when the phone is offline).

`Agent44.sessionId` is this device's session id. It changes on `logout`.

### Tag users and log what they do

Segments tag users. In agent44 they're **SDK segments**, shown on the user's profile: your team can filter Users by them and save that filter as a segment, which a push campaign or an in-app message (all but force updates) can target. A user can have up to 50; a segment that isn't 1–64 of `a-z`, `0-9`, `-` and `_` throws an `ArgumentError`, and going past 50 throws an `Agent44Exception` (422).

```dart
await Agent44.setSegments(['vip', 'beta']);              // adds
await Agent44.setSegments(['free'], overwrite: true);    // replaces
```

Timeline events appear on the user's **Timeline**, in the inbox's contact panel and on their profile, so your team sees what happened before they wrote in. agent44 keeps each user's newest 500 and takes up to 60 a minute per user; `trackEvent` is best effort and drops what's refused:

```dart
Agent44.trackEvent('Checkout failed', data: {'cart_items': 3}, color: Agent44EventColor.red);
```

### Show messages in the chat

`showMessage` adds a message from your team to the chat. It stays on the user's device and is never sent to agent44.

It can be text, a file, a GIF, audio, a picker (buttons), a field (a text box) or a carousel (cards). The user's answer to a picker or field is sent as their reply, and is reported on `Agent44.events`.

```dart
Agent44.showMessage(const PickerContent(
  id: 'topic',
  text: 'What is it about?',
  choices: [
    PickerChoice(value: 'billing', label: 'Billing', icon: '💳'),
    PickerChoice(value: 'bug', label: 'Something isn\'t working', icon: '🐞'),
  ],
));
```

To open every new chat with a greeting, pass `welcomeMessages` to `configure`:

```dart
await Agent44.configure(
  …,
  welcomeMessages: const [TextContent('Hi there 👋 What can we help you with?')],
);
```

### Workflows

Workflows you build in agent44 (**AI agent › Workflows**) are scripted conversations: messages, questions with choices, branches, then a handoff to the AI agent or your team. agent44 runs them; the chat only draws them, so there's nothing to set up for most of it:

- **A workflow that starts new chats** shows its greeting and question as soon as the user opens a new chat, with the question's choices as quick replies over the message box. Nothing is stored until the user taps one or types; then the conversation opens with the workflow's messages, and it goes on from their answer.
- **Quick replies** show for the newest question only, until it's answered. Typing a choice's label counts as tapping it, and typing anything else takes the workflow's "something else" path.
- **An Email question** (a field with `format: "email"`, `FieldContent.isEmail`) opens the email keyboard. The address is saved on the user's profile, and agent44 emails it a link to confirm it.
- **Who's speaking:** a workflow speaks either as your AI agent (its face and the AI label) or under your workspace's name (an initials tile, never the AI label), as you set it in the workflow (`Message.senderKind`).

A workflow whose trigger is **Started by your app** runs when you call it with its **Id**, set in the workflow, for example at the end of onboarding:

```dart
await Agent44.runWorkflow('onboarding'); // opens the chat on it
```

It runs in the user's open conversation, or a new one. Its pickers, fields and carousels use the same widgets as `showMessage`. An unknown id, a workflow that's turned off or one your plan doesn't include throws an `Agent44Exception` with `statusCode` 404 (`isNotFound`); a conversation that's already in a workflow, 409.

### Show your team useful details about the user

Anything you add here appears next to their conversations in the inbox, and you can filter users by it:

```dart
await Agent44.setAttributes({'plan': 'pro', 'seats': 3});
await Agent44.setAttributes({'trial': null}); // null removes an attribute
```

You don't need to send the platform, app version, build, OS version, device model or language: the SDK does that for you.

Using RevenueCat? If its App User ID isn't the same as your user id, send `'revenuecat_app_user_id': yourRevenueCatId` so your team sees the user's subscriptions in the inbox.

### Start a message with some text already typed

```dart
Agent44.showNewConversation(context, message: 'I have a problem with my order…');
```

### Match your app's look

The screens have their own theme, made from the brand colour in your agent44 settings, and follow your app's light or dark mode. They don't use the rest of your app's theme (its font, button and list styles), so nothing in it can break their layout. To pick a different colour or font, change the chat's style or change the wording, add these to `configure`:

```dart
await Agent44.configure(
  publicKeyIos: '…',
  publicKeyAndroid: '…',
  navigatorKey: navigatorKey,
  theme: const Agent44Theme(
    brandColor: Color(0xFF2F6BFF),
    fontFamily: 'Inter', // a font from your app's assets; default: the platform's
    chatStyle: Agent44ChatStyle(bubbleRadius: 14, showTeamAvatars: true),
  ),
  strings: const Agent44Strings(messengerTitle: 'Support', newConversation: 'Ask us anything'),
);
```

### Translate the screens

The SDK ships its text in English only. Every word its screens show (titles, buttons, hints, what screen readers say) is a field of `Agent44Strings`, so you supply your own translations: give `configure` the strings for the user's language, and call `Agent44.setStrings` when it changes.

```dart
Agent44Strings agent44StringsFor(Locale locale) => switch (locale.languageCode) {
  'de' => const Agent44Strings(
    messengerTitle: 'Nachrichten',
    newConversation: 'Schreib uns',
    composerHint: 'Nachricht schreiben…',
    send: 'Senden',
    articleCount: '{n} Artikel',
    articleCountOne: '1 Artikel',
    // …every field you want in German; the rest stay English.
  ),
  _ => const Agent44Strings(),
};

await Agent44.configure(
  publicKey: '…',
  strings: agent44StringsFor(PlatformDispatcher.instance.locale),
);

// Later, when the user picks another language in your app:
Agent44.setStrings(agent44StringsFor(newLocale));
```

- Placeholders in braces (`{n}`, `{name}`, `{version}`…) are filled in by the SDK: keep them in your text. Each field's documentation says which it takes.
- Counts have a field for one and one for the rest (`articleCountOne` and `articleCount`). For a language with more plural forms, extend `Agent44Strings` and override the matching `…Label` method (`articleCountLabel`, `unreadConversationsLabel`, `minutesAgoLabel`, `hoursAgoLabel`):

  ```dart
  class RussianStrings extends Agent44Strings {
    const RussianStrings() : super(messengerTitle: 'Сообщения');

    @override
    String articleCountLabel(int n) => switch ((n % 10, n % 100)) {
      (1, != 11) => '$n статья',
      (2 || 3 || 4, < 12 || > 14) => '$n статьи',
      _ => '$n статей',
    };
  }
  ```
- Month names (`monthsShort`) and the date patterns (`dayMonth`, `dayMonthYear`) are strings too.
- What your team, the AI agent and your help articles write comes from agent44 as they wrote it: the SDK doesn't translate it.
- The key setup steps (`keySetup…`) only show in debug builds, for your developers; translating them is optional.

### Links in messages and articles

Messages come from your team, the AI agent and workflows, so the SDK only opens links that are safe to follow from them: `https://` and `http://` pages (in the browser), `mailto:` and `tel:`, and your app's own deep links once you list their scheme in `Agent44.configure(…, deepLinkSchemes: ['myapp'])`. That goes for links and files in chat messages, help articles (and their web pages), changelog updates, posts and in-app message buttons. Anything else (`intent:`, `javascript:`, `file:`, `data:`, `sms:`, another app's scheme) does nothing when tapped, and debug builds log `agent44: ignored the link …`. An update's "Update now" is stricter: it opens only an `https://` store link, and falls back to your app's store page for anything else.

A help article's web page can have a "Contact us" link (Settings › Help center › Links in agent44). In the app, tapping it opens the chat instead of the page or the browser, and every article has "Talk to the team" under it.

### Put the help center inside a tab of your app

```dart
Agent44.embed(const HelpCenterScreen())
```

---

### Actions Ana asks the user to confirm

When a workspace lets Ana, the AI agent, take an action for a signed-in user (an AI data lookup marked "Changes something", such as cancelling a subscription), she never runs it by herself. She sends a confirm card in the chat, and the action runs only when the user taps Confirm. Typing "yes" never counts. The SDK's chat draws these cards for you and says it can, so there's nothing to do. Ana only offers actions to users proven by identity verification.

If you draw your own chat, declare the capability and answer the card yourself:

```dart
Agent44.client.conversations.capabilities.add('confirm_card');
await Agent44.client.conversations.confirm(conversationId, messageId, confirm: true);
```

A 409 means the card was already answered, expired, or a teammate took over; `ConversationsApi.confirmRefusal(error)` gives you the card as it now stands.

### Start a chat from an in-app message

An in-app message's button (a modal, a banner or What's New) can be set to **Start a chat** in Engagement. Tapping it opens the chat on a new conversation, where Ana answers first while she's on for chat. The SDK handles it; there's nothing to set up.

## Update prompts and What's New

No extra code needed. Create these in agent44 under **Engagement**, and the SDK shows them when the app opens:

- **Force update**: a full screen the user can't close until they update. Use it when an old version stops working. Under its button, **Contact support** opens the chat over it, so someone who can't update can still reach you; closing the chat comes back to the force update.
- **Recommended update**: a sheet asking them to update, which they can skip.
- **What's New**: shown once after the user updates, with your changelog entry.
- **Announcements, banners and chat messages**: for news and offers.

Only the most important one shows each time the app opens.

**Users who can't install the update don't see it.** Give a force or recommended update a **Minimum system** in agent44 (the oldest iOS version and Android API level the new build installs on; filled in from App Store Connect and Google Play when they're connected). The SDK sends the device's OS version, and on Android its API level, with each check, so a phone too old for the new build keeps using the app instead of being locked out. Without a minimum, everyone on an older app version sees it, as before.

**Send a message to some users only.** Every in-app message except a force update can have an **Audience**: a saved segment from Users (built on attributes, SDK segments from `setSegments`, versions…). It shows only to users who match it, so call `identify` and `setSegments` before the check runs (or check later with `showInAppMessages: false`). A fresh install agent44 hasn't seen yet matches no segment. Force updates can't be limited to a segment: they go to everyone on an older version.

**Surveys.** A survey from **Engagement** asks one question in a sheet: a 0 to 10 score (NPS), a star rating, a choice from your options, or a written answer, with an optional comment. The SDK sends the answer and the results show on the campaign's page. A star rating can offer your store page afterwards to people who rated 4 or 5 and up (on iOS it opens on the review form); lower ratings stay with your team.

**Show a message when something happens.** Give a modal, banner or survey a trigger event in the dashboard and it waits for your app to track that event, instead of showing at launch:

```dart
await Agent44.trackEvent('order_placed'); // a message waiting for "order_placed" shows now
```

Names are compared without case, and each triggered message shows at most once per launch.

**Buttons that open a screen of your app.** A message's button can carry a deep link (`myapp://sale/42`). agent44 only sends such a message to an app that lists the scheme: `Agent44.configure(…, deepLinkSchemes: ['myapp'])`.

**Ask for notification permission at a good moment.** Pass `requestPushPermission` and a message's button can be "Turn on notifications": the SDK calls your callback when it's tapped. Users who already allow notifications don't get the message.

```dart
await Agent44.configure(
  …,
  requestPushPermission: () async {
    final permission = await FirebaseMessaging.instance.requestPermission();
    final allowed = permission.authorizationStatus != AuthorizationStatus.denied;
    await sendToken(); // see Push notifications below
    return allowed;
  },
);
```

**Want to choose when they show?** Turn off the automatic check and call it yourself, for example after your onboarding:

```dart
await Agent44.configure(
  publicKeyIos: '…',
  publicKeyAndroid: '…',
  navigatorKey: navigatorKey,
  showInAppMessages: false,
);

// later:
await Agent44.checkInAppMessages();
```

---

## Push notifications (optional)

With push, users get a notification when your team or the AI agent replies (tapping it opens the conversation), and you can send push campaigns from agent44's **Engagement**. Without push, users with an email address still get replies by email.

agent44 sends straight to Apple (APNs) for iOS and through Firebase Cloud Messaging for Android. There's no push on the web: in a Flutter web build `setPushToken` does nothing, and users with an email address get replies by email.

**1. In agent44:** open **Settings › Apps**, pick each app and set up **Push notifications**:

- **iOS app:** your APNs key (the `.p8` file from Apple Developer › Keys, with its Key ID and your Team ID). One key works for all your iOS apps.
- **Android app:** your Firebase service account key (Firebase console › Project settings › Service accounts › Generate new private key).

**2. In your app:** the example uses [`firebase_messaging`](https://pub.dev/packages/firebase_messaging) (run `flutter pub add firebase_messaging`, and [add Firebase to your app](https://firebase.google.com/docs/flutter/setup) if it isn't there yet). Add this after `Agent44.configure(...)`:

```dart
import 'dart:io' show Platform;
import 'package:firebase_messaging/firebase_messaging.dart';

final messaging = FirebaseMessaging.instance;
final permission = await messaging.requestPermission();
final allowed = permission.authorizationStatus != AuthorizationStatus.denied;

// Give agent44 this phone's push token.
// iOS: the Apple (APNs) token. Android: the Firebase token.
Future<void> sendToken() async {
  final token = Platform.isIOS ? await messaging.getAPNSToken() : await messaging.getToken();
  if (token != null) await Agent44.setPushToken(token, enabled: allowed);
}
await sendToken();
messaging.onTokenRefresh.listen((_) => sendToken());

// When a notification is tapped: a reply opens its conversation,
// a campaign opens its link (if it has one).
FirebaseMessaging.onMessageOpenedApp.listen((m) => Agent44.handlePushTap(m.data));
// The tap that launched the app. Fine before runApp: the conversation opens once the app is up.
final initial = await messaging.getInitialMessage();
if (initial != null) Agent44.handlePushTap(initial.data);

// While the app is open: keeps the unread badge and open conversation up to date
FirebaseMessaging.onMessage.listen((m) => Agent44.handleForegroundPush(m.data));
```

Good to know:

- Opening a conversation needs the `navigatorKey` from [step 3](#3-start-the-sdk), the one your `MaterialApp` or `GoRouter(navigatorKey: …)` has. A tap that launched the app waits for that navigator, so `getInitialMessage()` works in `main()` before `runApp` or later in your first screen. It's dropped if the navigator isn't up within 30 seconds, or if the user signs out first.
- On iOS, `getAPNSToken()` can return `null` for a moment on first launch. Calling `sendToken()` again when the app comes back to the foreground covers it.
- Campaign links can be an `https://` page or your app's own deep link (`myapp://…`). Deep links open only when you list their scheme: `Agent44.configure(…, deepLinkSchemes: ['myapp'])`. Without it only `https://` links open; anything else (`http:`, `tel:`, `intent:`, another app's scheme) is ignored, and `onOpenUrl` only gets links the SDK would open. To send deep links through your router instead of the system, pass `onOpenUrl`: `Agent44.handlePushTap(m.data, onOpenUrl: (url) => router.go(url.path))`.
- Using a different push plugin? Any works: on iOS pass the raw APNs device token (hex), on Android the FCM token, and pass each notification's data to `handlePushTap` / `handleForegroundPush`.
- **Images in campaigns.** A campaign's image arrives as the notification's image (and as `a44_image` in its data). Android shows it by itself. iOS only shows it when your app has a notification service extension that downloads it: follow [Firebase's guide](https://firebase.google.com/docs/cloud-messaging/ios/send-image), or in your own extension attach the image at `a44_image`. `Agent44.pushImageUrl(data)` gives you that address (`https://` only, else null) when you build notifications yourself.
- **Sending at each user's local time.** The SDK registers the phone's offset from UTC with its token, so a campaign set to "9:00 in each person's time zone" arrives at their 9:00. Dart can't name the time zone, so only the offset is sent (the other SDKs send both): if the clocks change between the device's last registration and the send, it can arrive an hour early or late. Devices registered by an older SDK version get the campaign's fallback time zone.
- `Agent44.logout()` stops that user's notifications on the phone.
- Campaign links are stricter than links in messages and articles (below): no `http:`, `mailto:` or `tel:`.

---

## Flutter web

The same package runs in a browser: chat, the help center and Ask AI, Updates and news, in-app messages, surveys and What's New all work as on a phone.

<p>
  <img src="screenshots/web_messenger_home.png" width="420" alt="The messenger in a desktop browser: the home in a centred column, the brand gradient and dots across the window, the close button in its corner and the tabs in a floating bar at the bottom">
  <img src="screenshots/web_messenger_home_dark.png" width="420" alt="The same messenger home in dark mode">
</p>
<p>
  <img src="screenshots/web_conversation.png" width="276" alt="A conversation in a desktop browser">
  <img src="screenshots/web_help_center.png" width="276" alt="The help tab in a desktop browser: search, collections and Talk to the team">
  <img src="screenshots/web_article.png" width="276" alt="A help article drawn in the app, with Was this helpful? under it">
</p>

**1. Add a Web app in agent44.** In **Settings › Apps**, click **Add app**, pick **Web**, and create its SDK key. A web build uses its own key, so your team sees these users on the web, and help articles and in-app messages can target the web on their own.

**2. Pass it as `publicKeyWeb`:**

```dart
await Agent44.configure(
  publicKeyIos: 'a44_pub_YOUR_IOS_KEY',
  publicKeyAndroid: 'a44_pub_YOUR_ANDROID_KEY',
  publicKeyWeb: 'a44_pub_YOUR_WEB_KEY',
  navigatorKey: navigatorKey,
);
```

The SDK takes the key for the platform it runs on, else `publicKey`.

**What's different in a browser**

- **Help articles** are drawn in your app from the article's content, with "Was this helpful?" under them, instead of in a web view. Links to other articles open in the app, your help center's contact link opens the chat, and other links open in a new tab.
- **Wide windows:** the SDK's screens are held to 640 px and centred; the brand gradient, the dots and the close button span the window, and the messenger's tabs float in a rounded bar at the bottom.
- **No push notifications:** `setPushToken` does nothing, and in-app messages never offer to turn notifications on.
- **No update prompts:** a website has no store page, so agent44 sends no force or recommended update to a Web app. What's New still shows after your app's version changes (from `version` in `pubspec.yaml`, which Flutter writes to `version.json`).
- **Device details:** the platform is `web`, and the device model is the browser and its OS (`Chrome 131 on macOS`). There's no OS version.
- **Storage:** the anonymous id, the signed-in user and the outbox are kept in the browser's `localStorage` for your site (`shared_preferences`). A `storage` built on `flutter_secure_storage` works on the web too, but anything a page's scripts can read can be read by a script injected into it, so keep the user's signature short-lived where you can.
- **Content Security Policy:** if your site sets one, allow `https://api.agent44.ai` in `connect-src`, and your help center's media host (`https://<your subdomain>.agent44.ai`) in `img-src`.

Your SDK key is in the page's JavaScript, as it is in an app's binary: that's what public keys are for. Turn on [identity verification](#verify-your-users) so nobody can act as your signed-in users.

## Data the SDK collects

The SDK writes nothing to the device log in release builds. Debug and profile builds log failures with `debugPrint`. To collect failures in release builds, hand them to your own crash reporter with `onError` ([Reporting SDK errors](#reporting-sdk-errors)): it only calls your handler, and sends nothing anywhere itself.

Use this when you fill in the App Store's privacy labels and Google Play's Data safety form. It covers what the SDK itself sends. What your app passes to `identify`, `setAttributes` and `trackEvent` is up to you, so add that too. This is a guide, not legal advice.

**Sent automatically**

- **An anonymous id:** random, made on the device the first time the SDK runs, and sent with every request. `logout()` replaces it with a new one.
- **Device and app:** platform (iOS, Android or web), app version and build, OS version (not on the web), device model (on the web, the browser), the device's language and region (like `en-GB`), and the SDK's version. Sent at each launch, so your team sees them and the right help articles, in-app messages and updates are shown.
- **OS version and, on Android, its API level** with each check for in-app messages (`/v1/prompts`), so an update this device can't install can be left out. They're read for that check and not saved to the user's profile.
- **What the user does in the SDK's screens:** help articles they open, taps on "Talk to the team" in the help center, and in-app messages shown, tapped or dismissed.

The SDK doesn't read an advertising id, location, contacts or the camera, sends no crash or performance data, and doesn't track users across other companies' apps.

**Only when your app provides it**

- **Your user id** from `identify` (and its signature, with identity verification).
- **Profile:** email, name, phone, avatar URL and company (name, website, description, job title and role, city and country), if you pass them.
- **Attributes, segments and timeline events** from `setAttributes`, `setSegments` and `trackEvent`.
- **The push token** from `setPushToken`, with whether notifications are on, the app version and the language.

**What the user types or attaches**

- Chat messages, answers to pickers and fields (a field can ask for anything, like an email or an order number), and replies to in-app chat messages.
- Attachments they choose: photos from their library (re-encoded as JPEG), and PDFs, text files and images from their files, up to 10 MB each. The SDK only opens the picker when the user taps attach.
- An email address, if they leave one on the "Get the reply by email" card. The card shows at the end of a conversation that's waiting on your team when agent44 has no address for the user, so the team's reply reaches them after they've left (`Conversation.askEmail`; turn it off in agent44's Settings › Inbox › Email for chat visitors). agent44 emails the address a link to confirm it.
- Conversation ratings and their comments.
- Help center searches and Ask AI questions in the SDK's own screens.
- What they do on a help article's page (searches, Ask AI, "Was this helpful?"): see "Help articles open your help center's web page" below.

**Stored on the device** (in SharedPreferences, keys starting with `agent44.`, unless you pass your own `storage` to `configure`)

- The anonymous id, and the user id and signature until `logout()`.
- The app version of the last launch, for What's New.
- The push token, whether notifications are on, and who it was last registered for.
- The ids of in-app messages already seen or tapped, so they aren't shown again.
- Chat messages the user sent that haven't reached agent44 yet (their text and the ids of files already uploaded, not the files), until they're sent or deleted. `logout()` removes them.

Messages you add with `showMessage` stay in memory and are never sent.

**Where it goes**

Everything the SDK sends goes over HTTPS to agent44 (`api.agent44.ai`), into your workspace, where your team sees it. Ids and tokens go in headers or the request body, never in URLs, so they stay out of CDN and access logs. Before `identify` it's tied to the anonymous id; after, it's linked to the user id you gave, and what they did anonymously on that device moves to them. agent44 processes it on your behalf: see the [privacy policy](https://agent44.ai/privacy) and the [Data Processing Agreement](https://agent44.ai/dpa).

Two exceptions. Help articles load your help center's web page (below). And on iOS, when an update prompt has no store link, "Update now" asks Apple's public lookup (`itunes.apple.com`) for your App Store page, with your bundle id and the user's region. Nothing about the user goes with it.

**Help articles open your help center's web page**

On iOS and Android an article opens in a web view on your help center's public site (the article's `url`: `<your subdomain>.agent44.ai/help-center/…`). The page is served by agent44 and gets no user id, profile or SDK id: to it, the reader is an anonymous visitor, as in a browser. What happens there:

- **Storage:** the page keeps its own random visitor id in the web view's storage (`localStorage`, `a44-help-visitor`), made the first time the reader rates an article or asks AI; a per-session note of articles already counted (`sessionStorage`); and, if your help center shows the theme toggle and the reader uses it, an `a44-theme` cookie. This is the platform web view's own storage for your app, kept across launches. `logout()` doesn't clear it, and it isn't linked to the anonymous id or the user id.
- **"Was this helpful?"** answers and their optional comment ("What were you looking for?") go to agent44 with the page's visitor id, into your help center's analytics. They aren't tied to the SDK user. The page also counts its own article views and contact-link taps there, with no id.
- **Search and Ask AI on the page** go to agent44 the same way: Ask AI questions with the page's visitor id, searches with no id.
- **Embeds:** articles can embed YouTube, Vimeo and Loom videos. Those load from the provider (YouTube's `youtube-nocookie.com`, Vimeo with Do Not Track) when the article is opened, and the provider then sees the device's IP address and its own cookies. Images, fonts and scripts come from agent44 only.
- No analytics or advertising scripts run on help center pages.
- Links that leave the help center open outside the app, and its contact link opens the SDK's chat.

On the web there's no web view: the article is drawn in your app from the API, so none of the above applies, and "Was this helpful?" answers go to agent44 with the SDK's anonymous id, like article views.

**App Store privacy labels.** Declare at least these as linked to the user, used for App Functionality, and not used for tracking:

| Category | Data type | What it is |
|---|---|---|
| Identifiers | Device ID | The anonymous id and the push token |
| Identifiers | User ID | Your user id, if you call `identify` |
| Contact Info | Name, Email Address, Phone Number | What you pass to `identify`, an email left on the chat's email card, or a field asks for |
| User Content | Customer Support | Chat messages and ratings ("Was this helpful?" answers on an article's page are collected too, but not linked to the user) |
| User Content | Photos or Videos, Other User Content | Attachments |
| Search History | Search History | Help center searches and Ask AI questions |
| Usage Data | Product Interaction | Articles opened, in-app messages shown and tapped, your `trackEvent` events |

Diagnostics: the SDK sends no crash or performance data. Device model and OS version have no type of their own; some apps list them as Other Diagnostic Data.

If your articles embed videos, what YouTube, Vimeo or Loom collect when one loads is theirs to describe: check their policies and declare what applies to your app.

**Google Play Data safety.** The data is collected (it leaves the device), encrypted in transit, and processed by agent44 for you, which Google doesn't count as sharing. Declare at least, for App functionality:

| Category | Data type | What it is |
|---|---|---|
| Device or other IDs | Device or other IDs | The anonymous id, the push token, and the help page's visitor id |
| Personal info | User IDs, Name, Email address, Phone number | What you pass to `identify`, or a field asks for |
| Messages | Other in-app messages | Chat messages |
| Photos and videos | Photos | Photo attachments |
| Files and docs | Files and docs | File attachments |
| App activity | App interactions | Articles opened, in-app messages shown and tapped, your `trackEvent` events |
| App activity | In-app search history | Help center searches and Ask AI questions |
| App activity | Other user-generated content | Ratings, their comments, and "Was this helpful?" answers and comments |

Chat, attachments, searches and ratings are optional (the user chooses to send them); the ids and app activity are collected whenever the SDK runs. If you send push campaigns, add Developer communications as a purpose.

---

## Coming from crisp_chat?

Most calls have a direct equivalent:

| crisp_chat | agent44 |
|---|---|
| `FlutterCrispChat.openCrispChat(config: …)` | `Agent44.openChat(context)`, after `configure` and `identify` |
| `CrispConfig(user: User(…, company: Company(…)))` | `Agent44.identify(Agent44User(…, company: Agent44Company(…)))` |
| `User.signature` | `Agent44User.signature` |
| `setSessionString` / `setSessionInt` | `Agent44.setAttributes({'key': value})` |
| `setSessionSegments(segments:, overwrite:)` | `Agent44.setSegments(segments, overwrite:)` |
| `pushSessionEvent(name:, color:)` | `Agent44.trackEvent(name, color:)` |
| `showMessage(CrispPickerContent(…))` | `Agent44.showMessage(PickerContent(…))` |
| `CrispConfig.localMessages` | `configure(welcomeMessages: […])` |
| `runBotScenario(scenarioId:)` | `Agent44.runWorkflow(id)`, for a workflow started by your app |
| `getSessionIdentifier()` | `Agent44.sessionId` |
| `resetCrispChatSession()` | `Agent44.logout()` |
| `onCrispEvent` | `Agent44.events` |
| `getUnreadMessageCount(…)` | `Agent44.unreadCount` (no secret key needed) |
| `openHelpdesk` / `openHelpdeskArticle` | `Agent44.showHelpCenter(context)` / `Agent44.showArticle(context, id)` |

---

## Error handling

Calls that need an answer from agent44 throw an `Agent44Exception` when it can't be reached or refuses. Best-effort calls never throw for network errors: they log the failure and carry on.

| Call | Network or server error | Bad argument |
|---|---|---|
| `Agent44.identify` | Throws `Agent44Exception` (the previous identity stays) | `ArgumentError` for a malformed profile or an attribute that can't be encoded as JSON |
| `Agent44.setAttributes` | Throws `Agent44Exception` | `ArgumentError` for a value that can't be encoded as JSON (a `DateTime`: send `toIso8601String()`) |
| `Agent44.setSegments` | Throws `Agent44Exception` | `ArgumentError` for a segment that isn't 1–64 of `a-z`, `0-9`, `-` and `_` |
| `Agent44.runWorkflow` | Throws `Agent44Exception` | `ArgumentError` for a blank id |
| `Agent44.trackEvent` | Never throws (logged) | `ArgumentError` for an invalid name (below); `data` that can't be encoded as JSON is logged, not thrown |
| `Agent44.logout` | Never throws (the user is signed out on the device anyway) | |
| `Agent44.setPushToken` | Never throws (logged, and registered again later) | |
| `Agent44.checkInAppMessages` | Never throws (returns null) | |
| `Agent44.refreshUnreadCount` | Never throws (keeps the last count) | |
| `Agent44.handlePushTap`, `handleForegroundPush`, `isAgent44Push` | Never throw | |
| `Agent44.openChat`, `show…`, `embed`, `showMessage` | Never throw (screens show their own error) | |
| `Agent44.client.…` (your own screens) | Throws `Agent44Exception`, except `engagement.track`, `help.trackView` and `help.trackContactClick`, which never throw, and `help.ask`, whose stream ends with an `AskFailed` instead | `ArgumentError` from `users.trackEvent`, `users.setSegments`, `conversations.rate`, `conversations.get` (`since` with `before`, `beforeId` without `before`, or a `limit` outside 1–200), `runWorkflow`, and `identify` and `setAttributes` for an attribute that can't be encoded as JSON |

The exceptions:
- `Agent44Exception`: anything about talking to agent44. `isNetworkError` is true when no answer came (offline, a timeout); otherwise `statusCode` is the HTTP status (`isRateLimited` for 429, `isNotFound` for 404, `isTokenExpired` for an expired sign-in token that `onTokenExpired` couldn't replace) and `code` the server's reason when it gave one. A reply that isn't agent44's JSON, such as a hotel or airport Wi-Fi login page, is `Unexpected response` with its status, not a network error. Its `message` is safe to show to users.
- `ArgumentError`: a mistake in the call, including an attribute that can't be encoded as JSON (`identify`, `setAttributes`). Nothing is sent, and retrying won't help: fix it in your code rather than catching it.
- `Agent44NotConfiguredError` (a `StateError`): the SDK was used before `configure` finished. Debug builds only (release builds skip the call; profile builds also log it), except `Agent44.client`, which throws it in every build while `Agent44.isConfigured` is false.

**Event names.** After trimming, a `trackEvent` name is 1–100 characters: ASCII letters, digits, spaces, `_`, `.`, `:` and `-`, starting with a letter or digit. `'Checkout failed'` and `'plan:upgraded'` work; `''`, `'Café'`, `'Paid!'` and `'#promo'` throw. `Agent44.trackEvent` throws through its future, so without `await` an invalid name is an uncaught error. `Agent44.client.users.trackEvent` throws synchronously, before it returns a future, and so do `Agent44.client.conversations.rate` for a rating outside 1–5 and `conversations.get` for a bad paging combination.

```dart
try {
  await Agent44.identify(Agent44User(userId: user.id, email: user.email));
} on Agent44Exception catch (e) {
  // Offline or refused: the previous identity stays. Try again at the next launch.
  debugPrint('agent44 sign-in failed: $e');
}

await Agent44.logout();                 // no try/catch needed
Agent44.trackEvent('Checkout failed');  // fire and forget: a valid name never throws
```

### Reporting SDK errors

Best-effort work fails quietly: the SDK logs it (debug and profile builds only) and carries on. To see those failures in every build, release included, pass `onError` to `configure` and forward them to Crashlytics, Sentry or your own logs:

```dart
await Agent44.configure(
  publicKeyIos: 'a44_pub_…',
  publicKeyAndroid: 'a44_pub_…',
  onError: (error, stackTrace, context) {
    // Offline isn't a bug: skip network errors if they're noise for you.
    if (error is Agent44Exception && error.isNetworkError) return;
    FirebaseCrashlytics.instance.recordError(error, stackTrace, reason: 'agent44 ${context.name}');
    // Sentry: Sentry.captureException(error, stackTrace: stackTrace, withScope: (s) => s.setTag('agent44', context.name));
  },
);
```

`context` says where it happened. Its `name` is short and stable, so it works as a tag:

| `context.name` | What failed |
|---|---|
| `configure` | `configure` failed (a bad key in every build; unreadable storage in release builds, which debug builds throw instead): the SDK is off for this launch. |
| `ping` | Telling agent44 about the device at launch, or after `logout` |
| `push_token` | Registering the push token, or removing it on `logout` |
| `settings` | Loading the messenger's settings (name, brand colour, team) |
| `unread_count` | Refreshing `Agent44.unreadCount` |
| `in_app_messages` | Checking for this launch's in-app message, or finding a force update's store page |
| `tracking` | `trackEvent`, in-app message events, help article views and contact taps |
| `storage` | Reading, moving or deleting the user in a `SecureIdentityStorage` |
| `ask_ai` | An Ask AI answer that failed or was cut off |

Good to know:

- It's only for failures the SDK recovers from. Expected states aren't reported: a workspace without a help center, Ask AI over the help center's limits, a cancelled picker, a link the SDK doesn't open. Errors a call throws to you (`identify`, `setAttributes`…) aren't reported either: you catch those.
- `error` is usually an `Agent44Exception`. Reports never carry message contents, push tokens or signatures.
- Network errors are reported too (`isNetworkError`), so you can tell an outage from a bad key (401) or a server error (5xx).
- Set it in `configure`, so even a failed `configure` is reported. Whatever the callback throws, at once or from its own futures, is dropped (and logged in debug builds): it can't break the SDK.
- Later versions may add contexts: compare with the constants (`context == Agent44ErrorContext.pushToken`) instead of assuming you've seen them all.

---

## Troubleshooting

**"is not a public SDK key" (or "is empty", "is a secret key") when the app starts**
The key is missing or mistyped. It must be the public SDK key from **Settings › Apps**, starting with `a44_pub_` (never an `a44_sec_` secret key). Check the iOS key is in `publicKeyIos` and the Android key in `publicKeyAndroid`, and that any `--dart-define` you read it from is set for this build.
- **Every build:** `configure` doesn't throw over the key, so a bad key can't stop your app from starting. It's reported to `onError`, and opening any SDK screen shows "agent44 isn't set up" with what's wrong; debug builds also list the steps to get a key. A key agent44 refuses (401) at launch shows the same screen.
- **Release and profile builds:** Profile builds log `agent44: configure failed, so the SDK is off for this launch` (release builds print nothing) and the SDK stays off: `Agent44.isConfigured` is false, the screens don't open, `Agent44Launcher` hides, and calls like `identify`, `logout`, `setPushToken` and `trackEvent` do nothing. The same goes for a device whose storage can't be read.

**"Call Agent44.configure() before using the agent44 SDK"**
`Agent44.configure(...)` has to finish before you open any screen. Call it in `main()` with `await`, as in step 3. Debug builds throw this error; release builds skip the call (profile builds log it). `Agent44.client` throws it in every build, so check `Agent44.isConfigured` before using the client directly.

**Works in debug, but nothing loads in an Android release build**
The app is missing the internet permission. Add it to `AndroidManifest.xml` as in [step 2](#2-install-the-package).

**Update prompts or What's New never appear**
- Pass the same `navigatorKey` to `Agent44.configure` and to your `MaterialApp`. With go_router or auto_route, pass your router's root key instead ([step 3](#3-start-the-sdk)).
- Check the message is **Live** in agent44 and aimed at this platform and app version.
- An update prompt only shows when the app's version is older than the "latest version" you set.
- What's New only shows after an update, not on a fresh install.

**The help center is empty**
Only published articles show, and only the ones meant for this platform and app version. Check the help center isn't set to Private.

**Notifications don't arrive**
- Test on a real phone: the iOS simulator doesn't receive push.
- In agent44, **Settings › Apps** › your app › Push notifications should say **On** (not **Needs attention**). **Send test push** there sends to one of the devices that registered most recently.
- Make sure the user allowed notifications and `setPushToken` ran.
- iOS: pass the APNs token (`getAPNSToken()`), not the Firebase token. Builds run from Xcode use Apple's sandbox, which the SDK assumes for debug builds; for a release build signed for development, pass `sandbox: true`.

**Showing errors to users**
Errors are `Agent44Exception`s. Their `message` is a plain sentence that's safe to show, such as "You're sending messages too fast. Wait a moment."

**`pumpAndSettle` times out in your widget tests**
The SDK's screens move a little (messages rising in, the typing dots, Ana's eyes, loading placeholders), and a loop like the typing dots never settles. Set `Agent44Motion.animate = false` (from `package:agent44/agent44.dart`) in your test setup to still them all. The launcher's eyes blink three times after it appears and then stay still, so a launcher alone never keeps a test from settling. When the device asks for less motion (Reduce Motion on iOS, Remove animations on Android), nothing moves or scales and entrances are a short fade.

**Your app uses `package:material_ui` (new apps since Flutter 3.50)**
The SDK's screens work as they are, with no `MaterialUiCompatibilityBridge` needed. Two things differ, because the SDK still uses Flutter's own Material library, whose types are separate from material_ui's:
- `Agent44Launcher.location` doesn't fit your `Scaffold` ("The argument type 'FloatingActionButtonLocation' can't be assigned…"). Use `Agent44Launcher.onLeft`, as in [step 4](#4-add-a-chat-button).
- The screens follow the phone's light or dark mode, not your app's `themeMode`. To follow your app exactly, wrap it in `MaterialUiCompatibilityBridge` (in `MaterialApp.builder`).

---

## Try the example app

The `example` folder has every feature on one screen:

```sh
cd example
flutter run --dart-define=A44_KEY_IOS=a44_pub_… --dart-define=A44_KEY_ANDROID=a44_pub_…
flutter run -d chrome --dart-define=A44_KEY_WEB=a44_pub_…   # a Web app's key
```

---

## Advanced: build your own screens

Everything the built-in screens do is available without UI on `Agent44.client`:

```dart
final conversations = await Agent44.client.conversations.list();
final articles = await Agent44.client.help.search('refund');
final messages = await Agent44.client.engagement.inAppMessages();

await for (final event in Agent44.client.help.ask('Can I change my plan?')) {
  switch (event) {
    case AskDelta(:final text): print(text);          // the answer, as it's written
    case AskSources(:final sources): print(sources);  // the articles it's based on
    case AskDone(:final answered): print(answered);
    case AskFailed(:final message): print(message);
  }
}
```

`thread.conversation.typing` says who is writing a reply right now (the AI agent, while it works on an answer; null otherwise): read it with each `conversations.get` and show a typing indicator, labelled as AI when `typing.isAgent`.

A conversation comes with its latest 200 messages. While `thread.hasMore` is true, page back with `conversations.get(id, before: oldest.createdAtRaw, beforeId: oldest.id)` and merge by message id (needs the agent44 server with conversation paging; the built-in chat does this as the user scrolls up).

**Sending.** Give each message an id of its own and it's safe to send again when no answer comes:

```dart
final clientId = ConversationsApi.newClientId();   // one per message, kept for every retry of it
final message = await Agent44.client.conversations.send(id, body: 'Hello', clientId: clientId);
```

agent44 stores one message per `clientId` and answers a repeat with the stored one, so a retry after a timeout never sends it twice (`conversations.create` takes one too, and a repeat gets the conversation the first attempt opened). `message.clientId` is that id on every message you sent with one, from `send` and from `get`: use it to swap the bubble you showed while it was on its way. Retry by yourself only when `(await conversations.settings()).idempotentSends` is true; an agent44 server that doesn't store client ids yet answers false, and a repeat there could send twice.

Or let the SDK do it. `Agent44.client.outbox` is what the built-in chat uses: `outbox.add(conversationId, body: …)` returns at once and sends in the background, one message at a time per conversation, retrying on its own. Listen to `outbox.changes` and show `outbox.items(conversationId)` (each is `sending` or `failed`, with `retry` and `discard`) under the stored messages; `outbox.sent` gives you each stored message. For a chat with no conversation yet, use `outbox.newThread` as the name: the first message opens the conversation. Unsent messages are kept on the device and go out when the app next starts.

To show a help article, changelog entry or post in your own screen, use `DocView(doc: …, media: …)`.

---

## Support

- **SDK bugs and feature requests:** [GitHub issues](https://github.com/agent44-ai/agent44-flutter/issues). Leave your SDK key and user ids out, since issues are public.
- **Your account, workspace or a security problem:** [support@agent44.ai](mailto:support@agent44.ai).

### Versions and deprecation

The SDK uses semantic versioning. From 1.0, minor (1.0 → 1.1) and patch (1.0.0 → 1.0.1) releases never break your code; only a major release (1.x → 2.0) may. `^1.0.0` gets every safe update.

Every released minor version keeps working against the agent44 API for **at least 12 months after the next minor version ships**, so apps already on people's phones don't break when you update. A version is marked deprecated in the [CHANGELOG](CHANGELOG.md) and here at least 90 days before it stops being supported. Fixes go into the latest minor version.

The full policy is in [SUPPORT.md](SUPPORT.md).

---

## Contributing

```sh
flutter test      # unit and widget tests
flutter analyze
```

`test_material_ui/` is a separate package that runs the screens inside a `package:material_ui` app (Flutter 3.47 or newer): `cd test_material_ui && flutter test`.

`test/live` runs against a real agent44 API when `A44_LIVE_URL` and `A44_LIVE_KEY` are set. Point it at a local or test workspace: it creates users and conversations.

## License

MIT, see [LICENSE](LICENSE).
