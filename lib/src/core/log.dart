import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint, kReleaseMode, visibleForTesting;

/// Tests only: overrides whether this is a release build, for [sdkLog]. Null follows
/// the build mode ([kReleaseMode]).
@visibleForTesting
bool? debugAgent44ReleaseMode;

/// Every line the SDK logs goes through here. Debug and profile builds print it with
/// [debugPrint]; release builds print nothing, so nothing the SDK knows (links, event
/// names, errors) reaches the device's log (logcat, the iOS console).
void sdkLog(String message) {
  if (debugAgent44ReleaseMode ?? kReleaseMode) return;
  debugPrint(message);
}

/// Called by the SDK for a failure it recovered from (see `Agent44.configure`'s
/// `onError`): the error, its stack trace when there is one, and where it happened.
typedef Agent44ErrorHandler = void Function(Object error, StackTrace? stackTrace, Agent44ErrorContext context);

/// Where in the SDK a failure reported to `Agent44.configure(onError: …)` happened.
///
/// [name] is short and stable (`push_token`), so it can go into a crash reporter as a
/// tag or a reason. Later versions may add contexts: compare with the constants
/// (`context == Agent44ErrorContext.pushToken`) rather than expecting only these.
final class Agent44ErrorContext {
  const Agent44ErrorContext._(this.name);

  /// The context's stable name, in snake case.
  final String name;

  /// `Agent44.configure` failed in a release build, so the SDK is off for this launch
  /// (a bad key, or the device's storage couldn't be read). Debug builds throw instead.
  static const configure = Agent44ErrorContext._('configure');

  /// Telling agent44 about this device and session, at launch and after a logout.
  static const ping = Agent44ErrorContext._('ping');

  /// Registering the push token (at launch, `setPushToken` and `identify`) or removing
  /// it (`logout`).
  static const pushToken = Agent44ErrorContext._('push_token');

  /// Loading the messenger's settings (name, brand colour, team) from the dashboard.
  static const settings = Agent44ErrorContext._('settings');

  /// Refreshing `Agent44.unreadCount`.
  static const unreadCount = Agent44ErrorContext._('unread_count');

  /// Checking for this launch's in-app message, or finding a force update's store page.
  static const inAppMessages = Agent44ErrorContext._('in_app_messages');

  /// Best-effort events: `trackEvent`, what the user did with an in-app message, help
  /// article views and taps on "contact us".
  static const tracking = Agent44ErrorContext._('tracking');

  /// Reading, moving or deleting the signed-in user in a `SecureIdentityStorage`.
  static const storage = Agent44ErrorContext._('storage');

  /// An Ask AI answer that failed or was cut off (not one over the help center's limits).
  static const askAi = Agent44ErrorContext._('ask_ai');

  /// The app's `onTokenExpired` threw while the SDK asked it for a fresh sign-in token.
  static const userToken = Agent44ErrorContext._('user_token');

  /// Every context, in no particular order.
  static const values = [configure, ping, pushToken, settings, unreadCount, inAppMessages, tracking, storage, askAi, userToken];

  @override
  String toString() => 'Agent44ErrorContext.$name';
}

Agent44ErrorHandler? _errorHandler;

/// Sets the app's `onError` (null for none). `Agent44.configure` calls it first, so a
/// failed configure is reported too.
void setSdkErrorHandler(Agent44ErrorHandler? handler) => _errorHandler = handler;

/// A failure the SDK recovered from: logs [message] like [sdkLog] (nothing in release
/// builds) and hands [error] to the app's `onError`, in every build.
///
/// [error] goes as it is, so never pass one built from message contents, tokens or
/// signatures; [message] is only logged. The callback can't break the SDK: what it
/// throws, at once or later from its own futures, is logged and dropped.
void sdkError(Agent44ErrorContext context, Object error, StackTrace? stackTrace, String message) {
  sdkLog(message);
  final handler = _errorHandler;
  if (handler == null) return;
  runZonedGuarded(() => handler(error, stackTrace, context), (e, _) => sdkLog('agent44: the onError callback threw: $e'));
}
