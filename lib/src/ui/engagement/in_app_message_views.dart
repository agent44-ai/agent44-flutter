import 'dart:async';

import '../../client.dart';
import '../../content/doc_view.dart';
import '../../core/exceptions.dart';
import '../../core/links.dart' show isAllowedCampaignLink, isAllowedContentLink;
import '../../core/log.dart';
import '../../engagement/store_link.dart';
import '../../models/engagement.dart';
import '../common.dart';
import '../glyphs.dart';
import '../help/article_screen.dart';
import '../material.dart';
import '../material_fallback.dart';
import '../messenger/conversation_screen.dart';
import '../messenger/messenger_style.dart';
import '../scope.dart';
import 'changelog_screen.dart';

/// Reports what the viewer did with a message.
typedef InAppMessageEventSink = void Function(InAppMessageEvent event);

/// Shows [message] the way its kind and style ask for, under [navigator].
///
/// Force updates are full screen with no way back; recommended updates, What's New and
/// announcements are a bottom sheet, a modal or a top banner, as their style says; chats
/// are a card from a teammate with a reply box. Each is drawn on the page grey with the
/// brand gradient in its top end corner. Completes once it's closed.
///
/// A force update needs [storeLink] (see `resolveStoreLink`): without one it isn't
/// shown, so the user is never stuck on a screen whose button goes nowhere. Under its
/// button, "Contact support" opens the chat over it (the scope's `onContactTeam`), for
/// someone who can't update, and closing the chat comes back to it. It never
/// closes: if the app's own navigation takes it away (`pushAndRemoveUntil` after a
/// splash, `pushReplacement`, a router replacing its pages), it's put straight back. It
/// completes only when [navigator] goes away.
///
/// A sheet or a modal that isn't dismissible stays until its button is pressed: the
/// system's back button and back gesture don't close it. A message only ever closes its
/// own route, never one of the app's.
Future<void> presentInAppMessage(
  NavigatorState navigator,
  Agent44Scope scope,
  InAppMessage message,
  InAppMessageEventSink onEvent, {
  Uri? storeLink,
}) async {
  if (message.kind == InAppMessageKind.forceUpdate && storeLink == null) return;
  onEvent(InAppMessageEvent.shown);
  final context = navigator.context;
  switch (message.kind) {
    case InAppMessageKind.forceUpdate:
      while (navigator.mounted) {
        final route = _ForceUpdateRoute(scope.wrap(_ForceUpdateScreen(message: message, storeLink: storeLink!, onEvent: onEvent)));
        unawaited(navigator.push(route));
        await route.gone;
      }
    case InAppMessageKind.chat:
      await showSdkDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierColor: _barrier,
        builder: (_) => scope.wrap(_ChatMessageDialog(message: message, onEvent: onEvent)),
      ).then((_) {}, onError: (Object _) {});
    case InAppMessageKind.survey:
      // A question needs room for its answer: a bottom sheet, or a modal when asked for.
      var acted = false;
      void sink(InAppMessageEvent e) {
        acted = true;
        onEvent(e);
      }

      if (message.style == InAppMessageStyle.modal) {
        await showSdkDialog<void>(
          context: context,
          barrierDismissible: message.dismissible,
          barrierColor: _barrier,
          builder: (_) => scope.wrap(
            _CardDialog(
              maxWidth: _modalMaxWidth,
              child: _SurveyCard(message: message, onEvent: sink),
            ),
          ),
        );
      } else {
        await showSdkModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          isDismissible: message.dismissible,
          enableDrag: message.dismissible,
          showDragHandle: false,
          backgroundColor: Colors.transparent,
          elevation: 0,
          constraints: const BoxConstraints(maxWidth: _sheetMaxWidth),
          barrierColor: _barrier,
          builder: (_) => scope.wrap(_SurveyCard(message: message, onEvent: sink, sheet: true)),
        );
      }
      if (!acted && message.dismissible) onEvent(InAppMessageEvent.dismissed);
    case InAppMessageKind.recommendedUpdate || InAppMessageKind.whatsNew || InAppMessageKind.announcement:
      switch (message.style) {
        case InAppMessageStyle.banner:
          _showBanner(navigator, scope, message, onEvent);
        case InAppMessageStyle.sheet:
          var acted = false;
          await showSdkModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            isDismissible: message.dismissible,
            enableDrag: message.dismissible,
            // The card draws its own handle, on its gradient.
            showDragHandle: false,
            backgroundColor: Colors.transparent,
            elevation: 0,
            constraints: const BoxConstraints(maxWidth: _sheetMaxWidth),
            barrierColor: _barrier,
            builder: (_) => scope.wrap(
              _MessageCard(
                message: message,
                onEvent: (e) {
                  acted = true;
                  onEvent(e);
                },
                sheet: true,
              ),
            ),
          );
          if (!acted && message.dismissible) onEvent(InAppMessageEvent.dismissed);
        case InAppMessageStyle.modal:
          var acted = false;
          await showSdkDialog<void>(
            context: context,
            barrierDismissible: message.dismissible,
            barrierColor: _barrier,
            builder: (_) => scope.wrap(
              _CardDialog(
                maxWidth: _modalMaxWidth,
                child: _MessageCard(
                  message: message,
                  onEvent: (e) {
                    acted = true;
                    onEvent(e);
                  },
                ),
              ),
            ),
          );
          if (!acted && message.dismissible) onEvent(InAppMessageEvent.dismissed);
      }
  }
}

/// Behind sheets, modals and chat messages: the app, dimmed a little.
const _barrier = Color(0x66000000);

/// The widest a sheet, a modal and a chat message get (on tablets).
const _sheetMaxWidth = 640.0;
const _modalMaxWidth = 520.0;
const _chatMaxWidth = 480.0;

/// Whether to use the tablet layout: larger text and more room around it.
bool _wide(BuildContext context) => MediaQuery.sizeOf(context).width >= 600;

/// Runs the primary button's action. Returns true when the message should close, which
/// is its caller's to do: this never pops [navigator], whose top route may be the app's.
///
/// [ownRoute] is the route the message is shown in (a sheet or a modal; a banner is an
/// overlay entry and has none). A changelog entry opens in its place: the route is
/// closed first, and the entry's screen is pushed on [navigator].
Future<bool> runPrimaryAction(NavigatorState navigator, Agent44Scope scope, InAppMessage message, {Route<Object?>? ownRoute}) async {
  switch (message.primary.action) {
    case InAppMessageAction.dismiss:
      return true;
    case InAppMessageAction.url:
      final link = message.primary.url;
      if (link != null) {
        final url = Uri.tryParse(link);
        // The same links as everywhere else in the SDK's screens (see Agent44Scope.openLink).
        if (url != null && isAllowedContentLink(url, scope.deepLinkSchemes)) {
          await launchExternal(url);
        } else {
          sdkLog('agent44: ignored the link of in-app message ${message.id}: $link');
        }
      }
      return true;
    case InAppMessageAction.deepLink:
      final link = message.primary.url;
      final url = link == null ? null : Uri.tryParse(link);
      // Only the app's own schemes (and https): never whatever a message names.
      if (url != null && isAllowedCampaignLink(url, scope.deepLinkSchemes)) {
        await launchExternal(url);
      } else {
        sdkLog('agent44: ignored the deep link of in-app message ${message.id}: only the deepLinkSchemes given to configure are opened.');
      }
      return true;
    case InAppMessageAction.requestPush:
      final ask = scope.requestPushPermission;
      if (ask != null) {
        try {
          await ask();
        } catch (e, stack) {
          sdkError(Agent44ErrorContext.inAppMessages, e, stack, 'agent44: asking for notification permission failed: $e');
        }
      }
      return true;
    case InAppMessageAction.openStore:
      await openStore(scope.client, message.storeUrl);
      return message.kind != InAppMessageKind.forceUpdate;
    case InAppMessageAction.openChat:
      // A new chat, as the messenger's "New message": the first message opens the conversation.
      _closeOwnRoute(ownRoute);
      await navigator.push(MaterialPageRoute<void>(builder: (_) => scope.wrap(const ConversationScreen())));
      return false;
    case InAppMessageAction.openChangelog:
      final entry = message.entry;
      if (entry == null) return true;
      _closeOwnRoute(ownRoute);
      await navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => scope.wrap(ChangelogEntryScreen(entryId: entry.id, title: entry.title)),
        ),
      );
      return false;
  }
}

/// Whether [route] is on its navigator and not on its way out.
bool _isOpen(Route<Object?>? route) => route?.isActive ?? false;

/// Closes [route], a route the SDK itself pushed (a sheet, a modal, a chat message), if
/// it's still on its navigator: with its closing animation when it's the top route, else
/// taken out from under whatever was opened over it.
///
/// Does nothing once the route is gone or on its way out (closed by the user while an
/// action was running, or by an earlier tap), so it never pops a route of the app's, which
/// a bare `Navigator.pop()` would: that pops whatever is on top by then.
void _closeOwnRoute(Route<Object?>? route) {
  final navigator = route?.navigator;
  if (route == null || navigator == null || !_isOpen(route)) return;
  if (route.isCurrent) {
    navigator.pop();
  } else {
    navigator.removeRoute(route);
  }
}

/// Opens the app's store page (see `resolveStoreLink`). Returns false when there's
/// none or it couldn't be opened.
Future<bool> openStore(Agent44Client client, String? storeUrl) async {
  Uri? target;
  try {
    target = await resolveStoreLink(client, storeUrl);
  } catch (e) {
    sdkLog('agent44: finding the store page failed: $e');
  }
  return target != null && await launchExternal(target);
}

/// The force update's full-screen route. [gone] completes once it's off the navigator,
/// however it left: popped, removed or replaced (each completes the route), or disposed
/// with its navigator.
class _ForceUpdateRoute extends PageRouteBuilder<void> {
  _ForceUpdateRoute(Widget page) : super(opaque: true, fullscreenDialog: true, pageBuilder: (_, _, _) => page);

  final _gone = Completer<void>();
  Future<void> get gone => _gone.future;

  @override
  void didComplete(void result) {
    super.didComplete(result);
    if (!_gone.isCompleted) _gone.complete();
  }

  @override
  void dispose() {
    if (!_gone.isCompleted) _gone.complete();
    super.dispose();
  }
}

// ---- Shared pieces --------------------------------------------------------------------

/// A rounded card on the page grey (a dark grey in dark mode) with the brand gradient in its top end corner: what
/// every in-app message is drawn on.
class _GradientCard extends StatelessWidget {
  const _GradientCard({required this.child, this.radius = const BorderRadius.all(Radius.circular(28)), this.dots = false});

  final Widget child;
  final BorderRadius radius;

  /// Scatter [BrandDots] over the gradient (chat messages).
  final bool dots;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    // In dark mode the page grey is as dark as the dimmed app: the card is a step
    // lighter, with a hairline edge, so it doesn't sink into what's behind it.
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: dark ? palette.card : palette.page,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: dark ? BorderSide(color: palette.border) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          const Positioned.fill(child: BrandGradient()),
          if (dots) const Positioned.fill(child: BrandDots()),
          child,
        ],
      ),
    );
  }
}

/// A dialog that's only [child], up to [maxWidth] wide, flat on the dimmed app.
class _CardDialog extends StatelessWidget {
  const _CardDialog({required this.maxWidth, required this.child, this.dots = false});
  final double maxWidth;
  final Widget child;

  /// See [_GradientCard.dots].
  final bool dots;

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    shadowColor: Colors.transparent,
    elevation: 0,
    insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: _GradientCard(dots: dots, child: child),
    ),
  );
}

/// The message's [title] in near-black over its [body] in grey, at the same large
/// size: one sentence that reads on from the other.
class _Headline extends StatelessWidget {
  const _Headline({required this.title, required this.body, required this.size});
  final String title;
  final String body;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    final base = Theme.of(
      context,
    ).textTheme.headlineSmall?.copyWith(fontSize: size, height: 1.22, letterSpacing: -0.02 * size, fontWeight: FontWeight.w600);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title.isNotEmpty)
          Semantics(
            header: true,
            child: Text(title, style: base?.copyWith(color: palette.text)),
          ),
        if (body.isNotEmpty)
          Text(
            body,
            style: base?.copyWith(color: title.isEmpty ? palette.text : palette.muted, fontWeight: FontWeight.w500),
          ),
      ],
    );
  }
}

/// A small label on the faint brand colour: "Version 2.4".
class _Pill extends StatelessWidget {
  const _Pill(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => LabelPill(label: label, kind: 'new');
}

/// The near-black pill: [label], then [glyph].
///
/// It runs one press at a time: a tap while [onPressed] is still at work (a double tap,
/// or another try while the store page is being looked up) does nothing, so an action
/// never runs twice over itself.
class _PrimaryButton extends StatefulWidget {
  const _PrimaryButton({required this.label, required this.glyph, required this.onPressed});
  final String label;
  final Glyph glyph;
  final Future<void> Function() onPressed;

  @override
  State<_PrimaryButton> createState() => _PrimaryButtonState();
}

class _PrimaryButtonState extends State<_PrimaryButton> {
  bool _running = false;

  Future<void> _press() async {
    if (_running) return;
    _running = true;
    try {
      await widget.onPressed();
    } finally {
      _running = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    return FilledButton(
      onPressed: _press,
      style: FilledButton.styleFrom(
        backgroundColor: palette.strong,
        foregroundColor: palette.onStrong,
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        shape: const StadiumBorder(),
        textStyle: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text(widget.label, maxLines: 1, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 12),
          GlyphIcon(widget.glyph, size: 20, strokeWidth: 2),
        ],
      ),
    );
  }
}

/// "Not now": near-black text, no background.
class _SecondaryButton extends StatelessWidget {
  const _SecondaryButton({required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      foregroundColor: MessengerPalette.of(context).text,
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      shape: const StadiumBorder(),
      textStyle: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
    ),
    child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
  );
}

/// The round grey close button.
class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    return SizedBox.square(
      dimension: 44,
      child: IconButton(
        tooltip: Agent44Scope.of(context).strings.close,
        style: IconButton.styleFrom(backgroundColor: palette.chip, foregroundColor: palette.text, shape: const CircleBorder()),
        icon: const GlyphIcon(Glyphs.close, size: 20),
        onPressed: onPressed,
      ),
    );
  }
}

/// A rounded square of the brand colour holding [child] (a glyph or an initial).
class _BrandTile extends StatelessWidget {
  const _BrandTile({required this.child, this.imageUrl, this.size = 36});
  final Widget child;
  final String? imageUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = Center(
      child: IconTheme(
        data: IconThemeData(color: scheme.onPrimary, size: size * 0.55),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: scheme.onPrimary, fontSize: size * 0.47, fontWeight: FontWeight.w700),
          child: child,
        ),
      ),
    );
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(size * 0.28)),
        child: imageUrl == null
            ? fallback
            : Image.network(imageUrl!, fit: BoxFit.cover, cacheWidth: decodeSize(context, size), errorBuilder: (_, _, _) => fallback),
      ),
    );
  }
}

/// The glyph after a button's label: what pressing it does.
Glyph _actionGlyph(InAppMessageAction action) => switch (action) {
  InAppMessageAction.openStore => Glyphs.download,
  InAppMessageAction.dismiss || InAppMessageAction.requestPush => Glyphs.check,
  InAppMessageAction.url ||
  InAppMessageAction.openChangelog ||
  InAppMessageAction.deepLink ||
  InAppMessageAction.openChat => Glyphs.arrowRight,
};

// ---- Sheet and modal ------------------------------------------------------------------

/// A recommended update, What's New or an announcement, as a bottom sheet ([sheet])
/// or a modal: labels, the title over the body, then the buttons.
///
/// Its buttons close the route it's shown in and no other, and do nothing once that route
/// is closing. When the message isn't dismissible, neither does the system's back.
class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.message, required this.onEvent, this.sheet = false});

  final InAppMessage message;
  final InAppMessageEventSink onEvent;
  final bool sheet;

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    final palette = MessengerPalette.of(context);
    final wide = _wide(context);
    // The sheet's or the modal's own route: the only one this card may close.
    final route = ModalRoute.of(context);
    final entry = message.kind == InAppMessageKind.whatsNew ? message.entry : null;
    final pills = <Widget>[
      if (message.kind == InAppMessageKind.recommendedUpdate && message.latestVersion != null)
        _Pill(scope.strings.versionLabel(message.latestVersion!)),
      if (entry != null) ...[
        for (final label in entry.labels) LabelPill(label: scope.strings.changelogLabel(label), kind: label, neutral: palette.card),
        if (entry.labels.isEmpty && entry.version != null) _Pill(scope.strings.versionLabel(entry.version!)),
      ],
    ];
    // The entry's body shows here only when the button doesn't open it.
    final showDoc = entry != null && !entry.doc.isEmpty && message.primary.action != InAppMessageAction.openChangelog;
    final gutter = wide ? 32.0 : 20.0;
    final bottomInset = sheet ? MediaQuery.paddingOf(context).bottom : 0.0;
    final content = Padding(
      padding: sheet
          ? EdgeInsets.fromLTRB(gutter, wide ? 44 : 36, gutter, (wide ? 40 : 28) + bottomInset)
          : EdgeInsets.fromLTRB(gutter, wide ? 40 : 28, gutter, wide ? 28 : 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (message.imageUrl != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.network(
                  message.imageUrl!,
                  fit: BoxFit.cover,
                  height: wide ? 220 : 180,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          if (pills.isNotEmpty) ...[Wrap(spacing: 8, runSpacing: 8, children: pills), const SizedBox(height: 16)],
          _Headline(title: message.title, body: message.body, size: wide ? 30 : 24),
          if (showDoc) ...[
            const SizedBox(height: 16),
            DocView(
              doc: entry.doc,
              media: message.media,
              baseUrl: entry.url,
              onOpenArticle: (id) => scope.push(context, ArticleScreen(articleId: id)),
            ),
          ],
          SizedBox(height: wide ? 32 : 28),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _PrimaryButton(
                label: message.primary.label,
                glyph: _actionGlyph(message.primary.action),
                onPressed: () async {
                  // A tap that lands while the message is closing isn't a click.
                  if (!_isOpen(route)) return;
                  onEvent(InAppMessageEvent.clicked);
                  // The action can take a while (finding the store page, on iOS), and the
                  // user can close the message meanwhile: afterwards only this route
                  // closes, if it's still there.
                  if (await runPrimaryAction(Navigator.of(context), scope, message, ownRoute: route)) _closeOwnRoute(route);
                },
              ),
              if (message.secondary != null && message.dismissible)
                _SecondaryButton(
                  label: message.secondary!.label,
                  onPressed: () {
                    if (!_isOpen(route)) return;
                    onEvent(InAppMessageEvent.dismissed);
                    _closeOwnRoute(route);
                  },
                ),
            ],
          ),
        ],
      ),
    );
    final scrollable = ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
      child: SingleChildScrollView(child: content),
    );
    // The system's back button and back gesture close a message only when the barrier
    // and the drag do too. Its own buttons still close one that isn't dismissible:
    // Navigator.pop doesn't ask PopScope.
    return PopScope<Object?>(
      canPop: message.dismissible,
      child: !sheet
          ? scrollable
          : _GradientCard(
              radius: const BorderRadius.vertical(top: Radius.circular(28)),
              child: Stack(
                children: [
                  scrollable,
                  if (message.dismissible) const Positioned(top: 12, left: 0, right: 0, child: Center(child: _DragHandle())),
                ],
              ),
            ),
    );
  }
}

class _DragHandle extends StatelessWidget {
  const _DragHandle();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 36,
      height: 4,
      decoration: BoxDecoration(color: MessengerPalette.of(context).border, borderRadius: BorderRadius.circular(2)),
    ),
  );
}

// ---- Force update ---------------------------------------------------------------------

class _ForceUpdateScreen extends StatelessWidget {
  const _ForceUpdateScreen({required this.message, required this.storeLink, required this.onEvent});

  final InAppMessage message;
  final Uri storeLink;
  final InAppMessageEventSink onEvent;

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    final palette = MessengerPalette.of(context);
    final wide = _wide(context);
    final appName = scope.settings?.name.trim() ?? '';
    final gutter = wide ? 64.0 : 20.0;

    final header = Row(
      children: [
        const _BrandTile(child: GlyphIcon(Glyphs.download, strokeWidth: 2)),
        if (appName.isNotEmpty) ...[
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              appName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(color: palette.text, fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ],
    );
    final image = message.imageUrl == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.network(message.imageUrl!, height: 200, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
            ),
          );
    final headline = _Headline(title: message.title, body: message.body, size: wide ? 44 : 28);
    final button = _PrimaryButton(
      label: message.primary.label.isEmpty ? scope.strings.updateNow : message.primary.label,
      glyph: Glyphs.arrowRight,
      onPressed: () async {
        onEvent(InAppMessageEvent.clicked);
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (!await launchExternal(storeLink)) {
          messenger?.showSnackBar(SnackBar(content: Text(scope.strings.somethingWentWrong)));
        }
      },
    );

    // A way out for someone who can't update (their system is too old for the new build,
    // or their store doesn't offer it): the chat, over this screen. Closing it comes back
    // here, since the chat is pushed above the force update's route, which stays.
    final contact = scope.onContactTeam;
    final support = contact == null
        ? null
        : TextButton(
            onPressed: () => contact(context),
            style: TextButton.styleFrom(
              foregroundColor: palette.muted,
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              shape: const StadiumBorder(),
              textStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 14, fontWeight: FontWeight.w500),
            ),
            child: Text(scope.strings.contactSupport, maxLines: 1, overflow: TextOverflow.ellipsis),
          );

    final Widget body;
    if (wide) {
      // The logo at the top; the message and its button together in the middle.
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(padding: const EdgeInsets.only(top: 40), child: header),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ?image,
                        headline,
                        const SizedBox(height: 36),
                        button,
                        if (support != null) ...[const SizedBox(height: 8), support],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    } else {
      // The logo and the message at the top; the button at the bottom, in reach.
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 20, bottom: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [header, const SizedBox(height: 28), ?image, headline],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(bottom: support == null ? 20 : 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(child: button),
                if (support != null) ...[const SizedBox(height: 4), support],
              ],
            ),
          ),
        ],
      );
    }

    return PopScope(
      canPop: false,
      child: AnnotatedRegion(
        value: palette.overlay,
        child: Scaffold(
          backgroundColor: palette.page,
          body: Stack(
            children: [
              Positioned.fill(child: BrandGradient(reach: wide ? 760 : 420)),
              SafeArea(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  child: body,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- Chat -----------------------------------------------------------------------------

class _ChatMessageDialog extends StatefulWidget {
  const _ChatMessageDialog({required this.message, required this.onEvent});

  final InAppMessage message;
  final InAppMessageEventSink onEvent;

  @override
  State<_ChatMessageDialog> createState() => _ChatMessageDialogState();
}

class _ChatMessageDialogState extends State<_ChatMessageDialog> {
  final _reply = TextEditingController();
  bool _sending = false;
  bool _replied = false;
  String? _error;

  /// The dialog's own route: the only one this may close.
  Route<Object?>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    if (!_replied) widget.onEvent(InAppMessageEvent.dismissed);
    _reply.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final scope = Agent44Scope.of(context);
    final body = _reply.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final thread = await scope.client.engagement.replyToChat(widget.message.id, body);
      _replied = true; // the server records the click
      if (!mounted) return;
      final navigator = Navigator.of(context);
      // Still mounted while it animates out, if the user closed it as the reply was on
      // its way: popping then would take the app's screen with it.
      _closeOwnRoute(_route);
      scope.onOpenConversation?.call(navigator.context, thread.conversation.id);
    } catch (e) {
      if (mounted) setState(() => _error = scope.describe(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    final theme = Theme.of(context);
    final palette = MessengerPalette.of(context);
    final wide = _wide(context);
    final sender = widget.message.sender;
    final name = sender == null || sender.name.trim().isEmpty ? scope.strings.support : sender.name.trim();
    final workspace = scope.settings?.name.trim() ?? '';
    final nameStyle = theme.textTheme.titleMedium?.copyWith(fontSize: 16, color: palette.text, fontWeight: FontWeight.w600);
    final initial = RegExp(r'[\p{L}\p{N}]', unicode: true).firstMatch(name)?.group(0)?.toUpperCase() ?? '?';
    final inset = wide ? 20.0 : 16.0;

    final header = Row(
      children: [
        _BrandTile(imageUrl: sender?.avatarUrl, size: wide ? 40 : 36, child: Text(initial)),
        const SizedBox(width: 12),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: name),
                if (workspace.isNotEmpty)
                  TextSpan(
                    text: ' ${scope.strings.fromWorkspaceLabel(workspace)}',
                    style: TextStyle(color: palette.muted, fontWeight: FontWeight.w500),
                  ),
              ],
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: nameStyle,
          ),
        ),
        const SizedBox(width: 8),
        _CloseButton(onPressed: () => _closeOwnRoute(_route)),
      ],
    );

    final field = Container(
      decoration: ShapeDecoration(
        color: palette.card,
        shape: StadiumBorder(side: BorderSide(color: palette.muted.withValues(alpha: 0.55), width: 1.2)),
      ),
      padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 4, 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              contextMenuBuilder: sdkTextFieldContextMenu,
              controller: _reply,
              minLines: 1,
              maxLines: 4,
              maxLength: 10000,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.send,
              style: theme.textTheme.bodyLarge?.copyWith(fontSize: 17, color: palette.text),
              decoration: InputDecoration(
                hintText: scope.strings.replyHint,
                hintStyle: TextStyle(color: palette.muted),
                counterText: '',
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
              onSubmitted: (_) => _send(),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox.square(
            dimension: 44,
            child: IconButton(
              tooltip: scope.strings.reply,
              style: IconButton.styleFrom(
                backgroundColor: palette.strong,
                foregroundColor: palette.onStrong,
                disabledBackgroundColor: palette.strong,
                shape: const CircleBorder(),
              ),
              onPressed: _sending ? null : _send,
              icon: _sending
                  ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: palette.onStrong))
                  : const GlyphIcon(Glyphs.send, size: 20),
            ),
          ),
        ],
      ),
    );

    return _CardDialog(
      maxWidth: _chatMaxWidth,
      dots: true,
      child: Padding(
        padding: EdgeInsets.fromLTRB(inset, inset, inset, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            // The message scrolls when it doesn't fit (large text on a small phone, or
            // the keyboard up), so the reply field and the close button stay on screen.
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(4, wide ? 28 : 24, 4, wide ? 28 : 24),
                child: _Headline(title: widget.message.title, body: widget.message.body, size: wide ? 30 : 24),
              ),
            ),
            field,
            if (_error != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(top: 8, start: 20),
                child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ),
            SizedBox(height: wide ? 10 : 8),
            PoweredByAgent44(small: !wide),
          ],
        ),
      ),
    );
  }
}

// ---- Survey ---------------------------------------------------------------------------

/// The store page with the review form open, where the store has one: the App Store's
/// `action=write-review`. Other links are returned as they are.
Uri storeReviewLink(Uri store) => store.host == 'apps.apple.com' || store.host == 'itunes.apple.com'
    ? store.replace(queryParameters: {...store.queryParameters, 'action': 'write-review'})
    : store;

/// A survey: the question, its answer (a 0 to 10 scale, stars, options or a text box),
/// an optional comment, and Send. The answer goes to agent44 before the card closes; a
/// failure stays on the card with the error, to try again. After a rating at or above
/// the survey's `storeThreshold`, the card offers the app's store page instead of closing.
class _SurveyCard extends StatefulWidget {
  const _SurveyCard({required this.message, required this.onEvent, this.sheet = false});

  final InAppMessage message;
  final InAppMessageEventSink onEvent;
  final bool sheet;

  @override
  State<_SurveyCard> createState() => _SurveyCardState();
}

class _SurveyCardState extends State<_SurveyCard> {
  final _comment = TextEditingController();
  int? _score;
  int? _choice;
  String? _error;
  bool _sending = false;

  /// Set once the answer is in and the store page is on offer.
  Uri? _storeLink;

  InAppSurvey get _survey => widget.message.survey!;

  @override
  void initState() {
    super.initState();
    _comment.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  bool get _answered => switch (_survey.kind) {
    InAppSurveyKind.nps || InAppSurveyKind.rating => _score != null,
    InAppSurveyKind.choice => _choice != null,
    InAppSurveyKind.text => _comment.text.trim().isNotEmpty,
  };

  Future<void> _send(Route<Object?>? route) async {
    if (_sending || !_answered || !_isOpen(route)) return;
    final scope = Agent44Scope.of(context);
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await scope.client.engagement.respondToSurvey(widget.message.id, score: _score, choice: _choice, comment: _comment.text);
    } catch (e, stack) {
      if (e is! Agent44Exception || !e.isNetworkError) {
        sdkError(Agent44ErrorContext.inAppMessages, e, stack, 'agent44: sending the answer to survey ${widget.message.id} failed: $e');
      }
      if (mounted) {
        setState(() {
          _sending = false;
          _error = scope.describe(e);
        });
      }
      return;
    }
    widget.onEvent(InAppMessageEvent.clicked);
    // A happy rating is offered the store page; anything lower stays with the team.
    final threshold = _survey.storeThreshold;
    Uri? store;
    if (threshold != null && _score != null && _score! >= threshold) {
      try {
        store = await resolveStoreLink(scope.client, widget.message.storeUrl);
      } catch (e) {
        sdkLog('agent44: finding the store page after survey ${widget.message.id} failed: $e');
      }
    }
    if (!mounted) return;
    if (store == null) {
      _closeOwnRoute(route);
    } else {
      setState(() {
        _sending = false;
        _storeLink = storeReviewLink(store!);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    final palette = MessengerPalette.of(context);
    final theme = Theme.of(context);
    final wide = _wide(context);
    final route = ModalRoute.of(context);
    final message = widget.message;
    final store = _storeLink;
    final gutter = wide ? 32.0 : 20.0;
    final bottomInset = widget.sheet ? MediaQuery.paddingOf(context).bottom + MediaQuery.viewInsetsOf(context).bottom : 0.0;

    InputDecoration box(String hint) => InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: palette.muted),
      filled: true,
      fillColor: palette.card,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: palette.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: palette.border),
      ),
    );

    final children = store != null
        ? <Widget>[
            _Headline(title: scope.strings.surveyStoreTitle, body: scope.strings.surveyStoreBody, size: wide ? 30 : 24),
            SizedBox(height: wide ? 32 : 28),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _PrimaryButton(
                  label: scope.strings.surveyRateOnStore,
                  glyph: Glyphs.star,
                  onPressed: () async {
                    if (!_isOpen(route)) return;
                    await launchExternal(store);
                    _closeOwnRoute(route);
                  },
                ),
                _SecondaryButton(label: scope.strings.notNow, onPressed: () => _closeOwnRoute(route)),
              ],
            ),
          ]
        : <Widget>[
            _Headline(title: message.title, body: message.body, size: wide ? 30 : 24),
            const SizedBox(height: 20),
            switch (_survey.kind) {
              InAppSurveyKind.nps => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (var n = 0; n <= 10; n++)
                        _ScoreButton(
                          label: '$n',
                          semanticLabel: scope.strings.surveyScoreLabel(n, 10),
                          selected: _score == n,
                          onPressed: () => setState(() => _score = n),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          '0: ${scope.strings.surveyNotLikely}',
                          style: theme.textTheme.bodySmall?.copyWith(color: palette.muted),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(
                          '10: ${scope.strings.surveyVeryLikely}',
                          textAlign: TextAlign.end,
                          style: theme.textTheme.bodySmall?.copyWith(color: palette.muted),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              InAppSurveyKind.rating => Row(
                children: [
                  for (var n = 1; n <= 5; n++)
                    SizedBox.square(
                      dimension: 48,
                      child: IconButton(
                        tooltip: scope.strings.ratingStarLabel(n),
                        isSelected: _score != null && n <= _score!,
                        onPressed: () => setState(() => _score = n),
                        icon: GlyphIcon(
                          _score != null && n <= _score! ? Glyphs.starFilled : Glyphs.star,
                          size: 30,
                          color: _score != null && n <= _score! ? theme.colorScheme.primary : palette.muted,
                        ),
                      ),
                    ),
                ],
              ),
              InAppSurveyKind.choice => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, option) in _survey.options.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _OptionButton(label: option, selected: _choice == i, onPressed: () => setState(() => _choice = i)),
                    ),
                ],
              ),
              InAppSurveyKind.text => TextField(
                controller: _comment,
                minLines: 3,
                maxLines: 6,
                maxLength: 1000,
                textCapitalization: TextCapitalization.sentences,
                decoration: box(scope.strings.surveyAnswerHint).copyWith(counterText: ''),
              ),
            },
            if (_survey.comment && _survey.kind != InAppSurveyKind.text) ...[
              const SizedBox(height: 14),
              TextField(
                controller: _comment,
                minLines: 1,
                maxLines: 4,
                maxLength: 1000,
                textCapitalization: TextCapitalization.sentences,
                decoration: box(scope.strings.surveyCommentHint).copyWith(counterText: ''),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(_error!, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error)),
              ),
            ],
            SizedBox(height: wide ? 28 : 24),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Opacity(
                  opacity: _answered && !_sending ? 1 : 0.45,
                  child: _PrimaryButton(label: message.primary.label, glyph: Glyphs.send, onPressed: () => _send(route)),
                ),
                if (message.secondary != null && message.dismissible)
                  _SecondaryButton(
                    label: message.secondary!.label,
                    onPressed: () {
                      if (!_isOpen(route)) return;
                      widget.onEvent(InAppMessageEvent.dismissed);
                      _closeOwnRoute(route);
                    },
                  ),
              ],
            ),
          ];

    final content = Padding(
      padding: widget.sheet
          ? EdgeInsets.fromLTRB(gutter, wide ? 44 : 36, gutter, (wide ? 40 : 28) + bottomInset)
          : EdgeInsets.fromLTRB(gutter, wide ? 40 : 28, gutter, wide ? 28 : 20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
    final scrollable = ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
      child: SingleChildScrollView(child: content),
    );
    return PopScope<Object?>(
      canPop: message.dismissible || store != null,
      child: !widget.sheet
          ? scrollable
          : _GradientCard(
              radius: const BorderRadius.vertical(top: Radius.circular(28)),
              child: Stack(
                children: [
                  scrollable,
                  if (message.dismissible) const Positioned(top: 12, left: 0, right: 0, child: Center(child: _DragHandle())),
                ],
              ),
            ),
    );
  }
}

/// One number of a survey's scale: a 44pt square, near-black when picked.
class _ScoreButton extends StatelessWidget {
  const _ScoreButton({required this.label, required this.semanticLabel, required this.selected, required this.onPressed});
  final String label;
  final String semanticLabel;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      excludeSemantics: true,
      child: Material(
        color: selected ? palette.strong : palette.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: selected ? palette.strong : palette.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: selected ? palette.onStrong : palette.text,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One option of a survey with choices: a full-width row, near-black when picked.
class _OptionButton extends StatelessWidget {
  const _OptionButton({required this.label, required this.selected, required this.onPressed});
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? palette.strong : palette.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: selected ? palette.strong : palette.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: selected ? palette.onStrong : palette.text,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---- Banner ---------------------------------------------------------------------------

void _showBanner(NavigatorState navigator, Agent44Scope scope, InAppMessage message, InAppMessageEventSink onEvent) {
  final overlay = navigator.overlay;
  if (overlay == null) return;
  late OverlayEntry entry;
  var closed = false;
  void close(InAppMessageEvent? event) {
    if (closed) return;
    closed = true;
    if (event != null) onEvent(event);
    entry.remove();
  }

  entry = OverlayEntry(
    builder: (_) => Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: scope.wrap(
        Builder(
          builder: (context) {
            final theme = Theme.of(context);
            final palette = MessengerPalette.of(context);
            final wide = _wide(context);
            final size = wide ? 17.0 : 16.0;
            const radius = BorderRadius.all(Radius.circular(24));
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(12, wide ? 12 : 8, 12, 8),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: _modalMaxWidth),
                    child: Dismissible(
                      key: ValueKey(message.id),
                      direction: message.dismissible ? DismissDirection.up : DismissDirection.none,
                      onDismissed: (_) => close(InAppMessageEvent.dismissed),
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          borderRadius: radius,
                          boxShadow: [BoxShadow(color: Color(0x1F000000), blurRadius: 32, offset: Offset(0, 12))],
                        ),
                        child: Material(
                          color: palette.card,
                          shape: RoundedRectangleBorder(
                            borderRadius: radius,
                            side: BorderSide(color: palette.border),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(
                            children: [
                              const Positioned.fill(child: BrandGradient(reach: 280)),
                              InkWell(
                                onTap: () async {
                                  if (closed) return;
                                  close(InAppMessageEvent.clicked);
                                  // A banner is an entry in the overlay, not a route: its
                                  // action has nothing to close, and what's under it is
                                  // the app's.
                                  if (message.primary.action != InAppMessageAction.dismiss && navigator.mounted) {
                                    await runPrimaryAction(navigator, scope, message);
                                  }
                                },
                                child: Padding(
                                  padding: EdgeInsetsDirectional.fromSTEB(wide ? 20 : 18, 16, 8, 16),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              message.title,
                                              style: theme.textTheme.titleMedium?.copyWith(
                                                color: palette.text,
                                                fontSize: size,
                                                height: 1.3,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            if (message.body.isNotEmpty)
                                              Text(
                                                message.body,
                                                maxLines: 3,
                                                overflow: TextOverflow.ellipsis,
                                                style: theme.textTheme.bodyLarge?.copyWith(
                                                  color: palette.muted,
                                                  fontSize: size,
                                                  height: 1.35,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      if (message.dismissible) ...[
                                        const SizedBox(width: 12),
                                        _CloseButton(onPressed: () => close(InAppMessageEvent.dismissed)),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
  overlay.insert(entry);
}
