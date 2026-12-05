/// agent44 for Flutter: in-app support chat, a native help center with AI answers,
/// in-app messages, force updates, What's New and push notifications.
///
/// Start with [Agent44.configure]; see the README for each feature.
library;

export 'src/agent44.dart' show Agent44;
export 'src/api/conversations_api.dart' show ConversationsApi;
export 'src/api/devices_api.dart' show DevicesApi;
export 'src/api/engagement_api.dart' show EngagementApi;
export 'src/api/help_api.dart' show HelpApi;
export 'src/api/users_api.dart' show UsersApi;
export 'src/client.dart' show Agent44Client, LocalMessage;
export 'src/content/doc.dart';
export 'src/core/device_context.dart' show DeviceContext, compareVersions;
export 'src/core/exceptions.dart';
export 'src/core/log.dart' show Agent44ErrorContext, Agent44ErrorHandler;
export 'src/core/storage.dart';
export 'src/messenger/outbox.dart';
export 'src/models/conversation.dart' hide senderKindFromJson;
export 'src/models/engagement.dart';
export 'src/models/events.dart';
export 'src/models/help.dart';
export 'src/models/message_content.dart';
export 'src/models/messenger.dart';
export 'src/models/user.dart' hide isHttpUrl;
export 'src/engagement/in_app_message_coordinator.dart' show InAppMessageHandler;
export 'src/theme/agent44_theme.dart';
export 'src/ui/engagement/changelog_screen.dart' show ChangelogScreen, ChangelogView, ChangelogEntryScreen;
export 'src/ui/engagement/post_screen.dart' show PostScreen;
export 'src/ui/help/article_screen.dart' show ArticleScreen;
export 'src/ui/help/ask_ai_screen.dart' show AskAiScreen;
export 'src/ui/help/help_center_screen.dart' show HelpCenterScreen, HelpCenterView, CollectionScreen;
export 'src/ui/help/search_screen.dart' show HelpSearchScreen;
export 'src/ui/messenger/chatbox/launcher.dart' show Agent44Launcher;
export 'src/ui/messenger/conversation_screen.dart' show ConversationScreen;
export 'src/ui/motion.dart' show Agent44Motion;
export 'src/ui/messenger/messenger_screen.dart' show MessengerScreen, MessengerTab, ConversationListScreen, ConversationListView;
export 'src/ui/scope.dart' show Agent44Scope;
export 'src/ui/strings.dart';
export 'src/content/doc_view.dart' show DocView, DocViewState;
export 'src/version.dart' show sdkVersion;
