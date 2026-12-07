// Every agent44 feature in one app. Run with your app's public SDK keys:
//
//   flutter run --dart-define=A44_KEY_IOS=a44_pub_… --dart-define=A44_KEY_ANDROID=a44_pub_…
//   flutter run -d chrome --dart-define=A44_KEY_WEB=a44_pub_…   (a Web app's key)
//
// Push notifications need firebase_messaging; see the README's recipe.
import 'dart:async';

import 'package:agent44/agent44.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

final navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Agent44.configure(
    publicKeyIos: const String.fromEnvironment('A44_KEY_IOS'),
    publicKeyAndroid: const String.fromEnvironment('A44_KEY_ANDROID'),
    // A Web app's key from Settings › Apps, for `flutter run -d chrome`.
    publicKeyWeb: const String.fromEnvironment('A44_KEY_WEB'),
    navigatorKey: navigatorKey,
    apiBaseUrl: const bool.hasEnvironment('A44_API_URL') ? Uri.parse(const String.fromEnvironment('A44_API_URL')) : null,
    // Opens every new chat: a greeting, then a question with buttons.
    welcomeMessages: const [
      TextContent('Hi there 👋 What can we help you with?'),
      PickerContent(id: 'topic', text: '', choices: [
        PickerChoice(value: 'billing', label: 'Billing & payments', icon: '💳'),
        PickerChoice(value: 'bug', label: 'Something isn\'t working', icon: '🐞'),
        PickerChoice(value: 'other', label: 'Something else', icon: '💬'),
      ]),
    ],
  );
  runApp(const ExampleApp());
}

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'agent44 example',
        navigatorKey: navigatorKey,
        theme: ThemeData(colorSchemeSeed: const Color(0xFF2F6BFF)),
        darkTheme: ThemeData(colorSchemeSeed: const Color(0xFF2F6BFF), brightness: Brightness.dark),
        home: const HomeScreen(),
      );
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _userId = TextEditingController(text: 'demo-user-1');
  final _log = <String>[];
  StreamSubscription<Agent44Event>? _events;

  @override
  void initState() {
    super.initState();
    // Everything the SDK reports, newest first.
    _events = Agent44.events.listen((event) {
      final line = switch (event) {
        SessionLoaded(:final userId) => 'Session loaded${userId == null ? '' : ' for $userId'}',
        ChatOpened(:final conversationId) => 'Chat opened ${conversationId ?? '(new)'}',
        ChatClosed() => 'Chat closed',
        MessageSent(:final message) => 'Sent "${message.body}"',
        MessageReceived(:final message) => 'Reply: "${message.body}"',
        PushReceived() => 'Push received',
        PickerAnswered(:final pickerId, :final label) => 'Picked "$label" for $pickerId',
        FieldSubmitted(:final fieldId, :final value) => 'Answered $fieldId: $value',
      };
      setState(() => _log.insert(0, line));
    });
  }

  @override
  void dispose() {
    _events?.cancel();
    _userId.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } on Agent44Exception catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: const Agent44Launcher(),
      floatingActionButtonLocation: Agent44Launcher.location,
      appBar: AppBar(
        title: const Text('agent44 example'),
        actions: [
          ValueListenableBuilder<int>(
            valueListenable: Agent44.unreadCount,
            builder: (context, unread, _) => IconButton(
              tooltip: 'Messages',
              onPressed: () => Agent44.showMessenger(context),
              icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.chat_bubble_outline)),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Support', style: Theme.of(context).textTheme.titleMedium),
          ListTile(leading: const Icon(Icons.chat_bubble_outline), title: const Text('Chat'), onTap: () => Agent44.openChat(context)),
          ListTile(leading: const Icon(Icons.forum_outlined), title: const Text('Messenger'), onTap: () => Agent44.showMessenger(context)),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('New conversation'),
            onTap: () => Agent44.showNewConversation(context, message: 'Hi! I need help with…'),
          ),
          ListTile(
              leading: const Icon(Icons.menu_book_outlined),
              title: const Text('Help center'),
              onTap: () => Agent44.showHelpCenter(context)),
          ListTile(leading: const Icon(Icons.search), title: const Text('Search help'), onTap: () => Agent44.showHelpSearch(context)),
          ListTile(leading: const Icon(Icons.auto_awesome_outlined), title: const Text('Ask AI'), onTap: () => Agent44.showAskAi(context)),
          const Divider(height: 32),
          Text('Engagement', style: Theme.of(context).textTheme.titleMedium),
          ListTile(
              leading: const Icon(Icons.campaign_outlined), title: const Text('What\'s new'), onTap: () => Agent44.showChangelog(context)),
          ListTile(
            leading: const Icon(Icons.notifications_active_outlined),
            title: const Text('Check in-app messages again'),
            onTap: () => _run(() async {
              final shown = await Agent44.checkInAppMessages(force: true);
              if (shown == null) throw const Agent44Exception('No in-app message for this app version');
            }, 'Shown'),
          ),
          const Divider(height: 32),
          Text('In the chat', style: Theme.of(context).textTheme.titleMedium),
          ListTile(
            leading: const Icon(Icons.add_comment_outlined),
            title: const Text('Show a local message'),
            subtitle: const Text('A question with a text box, on this device only'),
            onTap: () {
              Agent44.showMessage(const FieldContent(id: 'order', text: 'What\'s your order number?', explain: 'e.g. A-1234'));
              Agent44.openChat(context);
            },
          ),
          ListTile(
            leading: const Icon(Icons.smart_toy_outlined),
            title: const Text('Run a workflow'),
            subtitle: const Text('Workflow id "onboarding" from AI agent › Workflows'),
            onTap: () => _run(() => Agent44.runWorkflow('onboarding', context: context), 'Workflow started'),
          ),
          const Divider(height: 32),
          Text('User', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          TextField(controller: _userId, decoration: const InputDecoration(labelText: 'Your app\'s user id', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: () => _run(
                  () => Agent44.identify(Agent44User(
                    userId: _userId.text,
                    name: 'Demo User',
                    email: 'demo@example.com',
                    phone: '+44 20 7946 0000',
                    company: const Agent44Company(
                      name: 'Acme',
                      url: 'https://acme.example',
                      employment: Agent44Employment(title: 'CTO', role: 'Engineering'),
                      geolocation: Agent44Geolocation(city: 'London', country: 'GB'),
                    ),
                    // With identity verification on, get this HMAC from your server.
                    signature: const String.fromEnvironment('A44_USER_HASH').isEmpty ? null : const String.fromEnvironment('A44_USER_HASH'),
                    attributes: const {'plan': 'pro'},
                  )),
                  'Signed in as ${_userId.text}',
                ),
                child: const Text('Identify'),
              ),
              OutlinedButton(
                onPressed: () => _run(() => Agent44.setAttributes({'last_screen': 'example_home'}), 'Attributes saved'),
                child: const Text('Set attribute'),
              ),
              OutlinedButton(
                onPressed: () => _run(() => Agent44.setSegments(['beta', 'vip']), 'Segments set'),
                child: const Text('Set segments'),
              ),
              OutlinedButton(
                onPressed: () => _run(
                    () => Agent44.trackEvent('Checkout failed', data: {'cart_items': 3}, color: Agent44EventColor.red), 'Event tracked'),
                child: const Text('Track event'),
              ),
              OutlinedButton(onPressed: () => _run(Agent44.logout, 'Signed out'), child: const Text('Log out')),
            ],
          ),
          const Divider(height: 32),
          Text('Events', style: Theme.of(context).textTheme.titleMedium),
          if (_log.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Nothing yet')),
          for (final line in _log.take(20)) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text(line)),
          const SizedBox(height: 80),
        ],
      ),
    );
  }
}
