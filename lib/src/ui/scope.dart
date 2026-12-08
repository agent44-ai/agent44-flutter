import 'package:flutter/foundation.dart' show setEquals;

import '../client.dart';
import '../core/exceptions.dart';
import '../core/links.dart';
import '../models/messenger.dart';
import '../theme/agent44_theme.dart';
import 'common.dart' show WebPageWidth;
import 'material.dart';
import 'material_fallback.dart';
import 'motion.dart';
import 'sdk_theme.dart';
import 'strings.dart';

/// What every SDK screen needs: the client, the look, the strings, and how to move
/// between the SDK's features (help → messenger, article links, …).
class Agent44Scope extends InheritedWidget {
  const Agent44Scope({
    super.key,
    required this.client,
    this.theme = const Agent44Theme(),
    this.strings = const Agent44Strings(),
    this.workspaceBrandColor,
    this.settings,
    this.onContactTeam,
    this.onOpenConversation,
    this.deepLinkSchemes = const {},
    this.requestPushPermission,
    required super.child,
  });

  final Agent44Client client;
  final Agent44Theme theme;
  final Agent44Strings strings;
  final String? workspaceBrandColor;

  /// The messenger's settings, when already loaded: the chat's header shows them
  /// right away instead of after a request.
  final MessengerSettings? settings;

  /// Opens the messenger (from the help center's "Talk to the team").
  final void Function(BuildContext context)? onContactTeam;

  /// Opens one conversation (after a chat reply, or a push tap).
  final void Function(BuildContext context, String conversationId)? onOpenConversation;

  /// The app's own URL schemes (`myapp`, lowercase, as `Agent44.configure`'s
  /// `deepLinkSchemes` gives them), which links in messages and help content may use
  /// besides `https`, `http`, `mailto` and `tel` (see [openLink]).
  final Set<String> deepLinkSchemes;

  /// Asks the system for notification permission (`Agent44.configure`'s
  /// `requestPushPermission`), for an in-app message whose button does that.
  final Future<bool> Function()? requestPushPermission;

  static Agent44Scope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<Agent44Scope>();
    if (scope == null) {
      throw FlutterError(
        'No Agent44Scope above this widget. Open SDK screens with Agent44.show…(), '
        'or wrap them in Agent44Scope.',
      );
    }
    return scope;
  }

  static Agent44Scope? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<Agent44Scope>();

  /// [page] inside this scope and the SDK's own theme (never the app's).
  ///
  /// In an app built on `package:material_ui`, [MaterialFallback] gives the page the
  /// `package:flutter/material` localizations and `Material` its widgets need.
  Widget wrap(Widget page) => Agent44Scope(
    client: client,
    theme: theme,
    strings: strings,
    workspaceBrandColor: workspaceBrandColor,
    settings: settings,
    onContactTeam: onContactTeam,
    onOpenConversation: onOpenConversation,
    deepLinkSchemes: deepLinkSchemes,
    requestPushPermission: requestPushPermission,
    child: MaterialFallback(
      material: true,
      child: Builder(
        builder: (context) => SdkTheme(
          data: theme.resolve(context, workspaceBrandColor: workspaceBrandColor),
          child: page,
        ),
      ),
    ),
  );

  /// Pushes an SDK screen, in from the end edge ([Agent44PageRoute]). Routes live under the app's navigator, so they're wrapped again.
  Future<T?> push<T>(BuildContext context, Widget page, {bool fullscreenDialog = false}) => Navigator.of(context).push(
    Agent44PageRoute<T>(
      builder: (_) => wrap(WebPageWidth(child: page)),
      fullscreenDialog: fullscreenDialog,
    ),
  );

  /// Opens a link from a message, an attachment or help content outside the app: an
  /// `https://`, `http://`, `mailto:` or `tel:` link, or a deep link with one of
  /// [deepLinkSchemes]. Anything else (`intent:`, `javascript:`, `file:`, another app's
  /// scheme…) is refused and logged. Returns whether the link was opened.
  Future<bool> openLink(String url) => openContentLink(url, deepLinkSchemes);

  /// A short, user-facing sentence for an error.
  String describe(Object error) {
    if (error is Agent44Exception) return error.isNetworkError ? strings.offline : error.message;
    return strings.somethingWentWrong;
  }

  @override
  bool updateShouldNotify(Agent44Scope oldWidget) =>
      client != oldWidget.client ||
      theme != oldWidget.theme ||
      strings != oldWidget.strings ||
      workspaceBrandColor != oldWidget.workspaceBrandColor ||
      settings != oldWidget.settings ||
      !setEquals(deepLinkSchemes, oldWidget.deepLinkSchemes);
}
