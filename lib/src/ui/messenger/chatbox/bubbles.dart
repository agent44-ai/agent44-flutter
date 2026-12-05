import 'dart:math' as math;
import 'dart:typed_data';

import '../../../client.dart' show LocalMessage;
import '../../../core/links.dart' show openContentLink;
import '../../../messenger/outbox.dart';
import '../../../models/conversation.dart';
import '../../../models/help.dart' show publicArticleId;
import '../../../models/message_content.dart';
import '../../../models/messenger.dart' show WorkflowStarter;
import '../../common.dart';
import '../../glyphs.dart';
import '../../horizon.dart';
import '../../help/article_screen.dart';
import '../../material.dart';
import '../../material_fallback.dart';
import '../../motion.dart';
import '../../scope.dart';
import '../../strings.dart';
import '../messenger_style.dart';
import 'content_views.dart';

/// Opens [url] outside the app, when it's a link the SDK opens ([Agent44Scope.openLink]):
/// messages come from teammates, the AI agent and bots.
void _launch(BuildContext context, String url) => (Agent44Scope.maybeOf(context)?.openLink(url) ?? openContentLink(url, const {})).ignore();

/// One line of the chat, from the server or shown locally by the app.
class ChatEntry {
  const ChatEntry({
    required this.id,
    required this.author,
    this.authorName,
    this.avatarUrl,
    this.senderKind,
    required this.body,
    this.attachments = const [],
    this.sources = const [],
    this.content,
    required this.createdAt,
    this.isLocal = false,
    this.clientId,
    this.outgoing,
    this.localImages = const {},
  });

  /// The server message's id, the local message's (`local_…`), or an unsent one's (`outgoing_…`).
  final String id;
  final MessageAuthor author;
  final String? authorName;
  final String? avatarUrl;

  /// For the team's side: the AI agent or a workflow ([Message.senderKind]).
  final SenderKind? senderKind;
  final String body;
  final List<Attachment> attachments;
  final List<MessageSource> sources;
  final MessageContent? content;
  final DateTime createdAt;

  /// Shown by the app on this device ([LocalMessage]), never sent to agent44.
  final bool isLocal;

  /// The id the user's own message was sent with ([Message.clientId]).
  final String? clientId;

  /// Set while this is the user's message and agent44 doesn't have it yet: on its way,
  /// or not sent ([MessageOutbox]).
  final OutgoingMessage? outgoing;

  /// Pictures the user just sent, by attachment id, as they are on this device: drawn
  /// instead of fetching the server's copy, before and after the message is in.
  final Map<String, Uint8List> localImages;

  bool get mine => author == MessageAuthor.user;

  /// The AI agent wrote it: its face and the AI label. Never a workflow's message.
  bool get isAiAgent => author == MessageAuthor.agent && senderKind != SenderKind.workflow;

  /// From the messenger's starter, drawn before the conversation exists ([starter]).
  bool get isStarter => id.startsWith(starterPrefix);

  static const starterPrefix = 'starter_';

  /// What tells this line apart in the thread. The user's own message keeps it from
  /// "sending" to stored, so its bubble stays where it is.
  String get key => mine && clientId != null ? 'sent-$clientId' : id;

  factory ChatEntry.fromMessage(Message m, {MessageContent? content, Map<String, Uint8List> localImages = const {}}) {
    final c = content ?? m.content;
    return ChatEntry(
      id: m.id,
      author: m.author,
      authorName: m.authorName,
      avatarUrl: m.authorAvatarUrl,
      senderKind: m.senderKind,
      // A quick-reply question's body also lists its choices, for apps that can't draw
      // them: the chips do that here, so the bubble shows the question alone.
      // A confirm card's body repeats its title and details as text: the card draws them.
      body: c is ConfirmContent
          ? ''
          : c is PickerContent && c.isQuickReplies
          ? c.text
          : (m.body.isNotEmpty ? m.body : contentText(c)),
      attachments: m.attachments,
      sources: m.sources,
      content: c,
      createdAt: m.createdAt,
      clientId: m.clientId,
      localImages: localImages,
    );
  }

  /// A message of the user's that isn't in yet, drawn as theirs with how it's doing.
  factory ChatEntry.fromOutgoing(OutgoingMessage m) => ChatEntry(
    id: 'outgoing_${m.clientId}',
    author: MessageAuthor.user,
    body: m.body,
    // No link yet: the bubble shows the picture from the device, or the file's name.
    attachments: [for (final a in m.attachments) Attachment(id: a.id, name: a.name, type: a.type, size: a.size, url: '')],
    createdAt: m.createdAt,
    clientId: m.clientId,
    outgoing: m,
    localImages: {
      for (final a in m.attachments)
        if (a.bytes != null) a.id: a.bytes!,
    },
  );

  /// A local message, drawn as if from the team ([name] and [avatarUrl]: the
  /// workspace's, or its AI agent's).
  factory ChatEntry.fromLocal(LocalMessage m, {String? name, String? avatarUrl}) => ChatEntry(
    id: m.id,
    author: MessageAuthor.teammate,
    authorName: name,
    avatarUrl: avatarUrl,
    body: contentText(m.content),
    content: m.content,
    createdAt: m.createdAt,
    isLocal: true,
  );

  /// The messenger starter's messages ([WorkflowStarter]), drawn as if its sender had
  /// written them at [at], until the chat's first message opens the conversation.
  static List<ChatEntry> starter(WorkflowStarter starter, DateTime at) => [
    for (var i = 0; i < starter.messages.length; i++)
      ChatEntry(
        id: '$starterPrefix$i',
        author: MessageAuthor.agent,
        authorName: starter.senderName.isEmpty ? null : starter.senderName,
        senderKind: starter.senderKind,
        body: contentText(starter.messages[i]),
        content: starter.messages[i] is TextContent ? null : starter.messages[i],
        createdAt: at,
      ),
  ];

  /// The text drawn in the bubble for [content] (its question, for a picker or field).
  static String contentText(MessageContent? content) => switch (content) {
    TextContent(:final text) => text,
    PickerContent(:final text) || FieldContent(:final text) || CarouselContent(:final text) => text,
    _ => '',
  };
}

/// Whether [b] continues [a]'s group: same speaker, same day, within five minutes.
bool sameGroup(ChatEntry a, ChatEntry b) =>
    a.author == b.author &&
    a.authorName == b.authorName &&
    a.senderKind == b.senderKind &&
    _sameDay(a.createdAt, b.createdAt) &&
    b.createdAt.difference(a.createdAt).abs() < const Duration(minutes: 5);

bool _sameDay(DateTime a, DateTime b) {
  final x = a.toLocal(), y = b.toLocal();
  return x.year == y.year && x.month == y.month && x.day == y.day;
}

/// The chat, oldest first, drawn bottom-up: [top] (the team's card) above everything,
/// then [header] above the first message, day labels, grouped bubbles, and [footer]
/// (notes, the rating card) under the last.
///
/// While the messages don't fill the screen, [top] stays at the top and the messages
/// at the bottom, by the composer.
class ChatThread extends StatefulWidget {
  const ChatThread({
    super.key,
    required this.entries,
    this.top,
    this.header = const [],
    this.footer = const [],
    this.controller,
    this.onChoose,
    this.onSubmitField,
    this.onConfirm,
    this.busyEntryId,
    this.onRetry,
    this.onDiscard,
  });

  final List<ChatEntry> entries;

  /// Scrolls with the thread, above its oldest message.
  final Widget? top;

  /// Shown above the oldest entry (loading older messages, or its retry).
  final List<Widget> header;
  final List<Widget> footer;
  final ScrollController? controller;
  final void Function(ChatEntry entry, PickerContent picker, PickerChoice choice)? onChoose;
  final void Function(ChatEntry entry, FieldContent field, String value)? onSubmitField;

  /// A tap on a confirm card's Confirm (true) or Cancel (false).
  final void Function(ChatEntry entry, ConfirmContent card, bool confirm)? onConfirm;

  /// The entry whose answer is being sent.
  final String? busyEntryId;

  /// "Try again" and "Delete" on a message that couldn't be sent ([ChatEntry.outgoing]).
  final void Function(ChatEntry entry)? onRetry;
  final void Function(ChatEntry entry)? onDiscard;

  @override
  State<ChatThread> createState() => _ChatThreadState();
}

/// Which bubbles animate in (docs/sdk/motion.md, M4 and M5): only entries that appear after
/// the thread first drew its messages, never the first load or older pages. The user's own
/// rise 12 pt; everyone else's fade, rise 8 pt and scale from 0.98, 40 ms apart for a burst.
class _ChatThreadState extends State<ChatThread> {
  Set<String>? _known;
  final _entering = <String, Duration>{};

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    final header = widget.header;
    final footer = widget.footer;
    final onRetry = widget.onRetry;
    final onDiscard = widget.onDiscard;
    final onChoose = widget.onChoose;
    final onSubmitField = widget.onSubmitField;
    final onConfirm = widget.onConfirm;
    final known = _known ??= {for (final e in entries) e.key};
    var burst = 0;
    for (final e in entries) {
      if (known.add(e.key)) {
        _entering[e.key] = e.mine ? Duration.zero : Agent44Motion.messageStagger * math.min(burst++, Agent44Motion.maxStaggerSteps);
      }
    }
    // Once drawn, an entry never plays again, even if it scrolls away and back.
    if (_entering.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _entering.clear());
    final items = <Widget>[...header];
    final lastMine = entries.lastIndexWhere((e) => e.mine);
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      final previous = i > 0 ? entries[i - 1] : null;
      final next = i + 1 < entries.length ? entries[i + 1] : null;
      if (previous == null || !_sameDay(previous.createdAt, entry.createdAt)) {
        items.add(DaySeparator(day: entry.createdAt, key: ValueKey('day-${entry.key}')));
      }
      final entering = _entering[entry.key];
      items.add(
        Agent44Enter(
          key: ValueKey(entry.key),
          animate: entering != null,
          delay: entering ?? Duration.zero,
          kind: entry.mine ? Agent44EnterKind.sent : Agent44EnterKind.message,
          alignment: entry.mine ? AlignmentDirectional.bottomEnd : AlignmentDirectional.bottomStart,
          child: MessageBubble(
            entry: entry,
            first: previous == null || !sameGroup(previous, entry),
            last: next == null || !sameGroup(entry, next),
            // "Sent" or "Sending…" under the thread's last message, when it's the user's.
            showSent: i == lastMine && i == entries.length - 1,
            onRetry: onRetry == null ? null : () => onRetry(entry),
            onDiscard: onDiscard == null ? null : () => onDiscard(entry),
            busy: widget.busyEntryId == entry.id,
            onChoose: onChoose == null ? null : (picker, choice) => onChoose(entry, picker, choice),
            onSubmitField: onSubmitField == null ? null : (field, value) => onSubmitField(entry, field, value),
            onConfirm: onConfirm == null ? null : (card, confirm) => onConfirm(entry, card, confirm),
          ),
        ),
      );
    }
    items.addAll(footer);
    final top = widget.top;
    return CustomScrollView(
      controller: widget.controller,
      reverse: true,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          sliver: SliverList.builder(
            itemCount: items.length,
            itemBuilder: (context, index) => items[items.length - 1 - index],
            // A new entry shifts every index (the list is reversed): keep each bubble's state by its key.
            findChildIndexCallback: (key) {
              final i = items.indexWhere((w) => w.key == key);
              return i < 0 ? null : items.length - 1 - i;
            },
          ),
        ),
        // Above the messages (the list is reversed), as tall as the space they leave.
        if (top != null)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), child: top),
            ),
          ),
      ],
    );
  }
}

/// "Today", "Yesterday" or the date, centred over the day's first message.
class DaySeparator extends StatelessWidget {
  const DaySeparator({super.key, required this.day, this.now});

  final DateTime day;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final strings = Agent44Scope.of(context).strings;
    final local = day.toLocal();
    final today = (now ?? DateTime.now()).toLocal();
    final yesterday = today.subtract(const Duration(days: 1));
    final label = _sameDay(local, today)
        ? strings.today
        : _sameDay(local, yesterday)
        ? strings.yesterday
        : MaterialLocalizations.of(context).formatMediumDate(local);
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 4),
      child: Center(
        child: Semantics(
          header: true,
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: MessengerPalette.of(context).muted,
              fontSize: 12,
              height: 16 / 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// A centred grey line from the system ("We usually reply in a few minutes").
class SystemNote extends StatelessWidget {
  const SystemNote({super.key, required this.text, this.glyph});

  final String text;
  final Glyph? glyph;

  @override
  Widget build(BuildContext context) {
    final color = MessengerPalette.of(context).muted;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 24),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (glyph != null) ...[GlyphIcon(glyph!, size: 14, color: color, strokeWidth: 2), const SizedBox(width: 6)],
          Flexible(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color, fontSize: 12, height: 16 / 12),
            ),
          ),
        ],
      ),
    );
  }
}

/// One message. The user's sit at the end (the right, or the left in right-to-left
/// languages) on the faint brand colour, with the time under the group's [last]. The
/// team's and AI agent's sit at the start on white cards, under the speaker's face,
/// name and time on the group's [first]. The corner on the speaker's side is tighter,
/// like a tail.
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.entry,
    this.first = true,
    this.last = true,
    this.showSent = false,
    this.busy = false,
    this.onChoose,
    this.onSubmitField,
    this.onConfirm,
    this.onRetry,
    this.onDiscard,
  });

  final ChatEntry entry;
  final bool first;
  final bool last;

  /// "Sent" under the user's latest message, or "Sending…" while it's on its way.
  final bool showSent;
  final bool busy;

  /// For a message that couldn't be sent ([ChatEntry.outgoing]).
  final VoidCallback? onRetry;
  final VoidCallback? onDiscard;
  final void Function(PickerContent picker, PickerChoice choice)? onChoose;
  final void Function(FieldContent field, String value)? onSubmitField;
  final void Function(ConfirmContent card, bool confirm)? onConfirm;

  /// The bubble's corners: round, except on the speaker's side. The user's tail is
  /// the bottom end, and the top end too when it continues a group; the team's is the
  /// top start (under their name), and the bottom start too when the group goes on.
  static BorderRadiusDirectional directionalRadius({
    required bool mine,
    required bool first,
    bool last = true,
    double r = 20,
    double tail = 6,
  }) {
    final round = Radius.circular(r);
    final tight = Radius.circular(tail);
    return mine
        ? BorderRadiusDirectional.only(topStart: round, bottomStart: round, topEnd: first ? round : tight, bottomEnd: tight)
        : BorderRadiusDirectional.only(topEnd: round, bottomEnd: round, topStart: tight, bottomStart: last ? round : tight);
  }

  /// [directionalRadius] in a left-to-right layout.
  static BorderRadius radius({required bool mine, required bool first, bool last = true, double r = 20, double tail = 6}) =>
      directionalRadius(mine: mine, first: first, last: last, r: r, tail: tail).resolve(TextDirection.ltr);

  /// The team's bubbles: the theme's [Agent44ChatStyle.teamBubbleColor], else white
  /// (a dark grey in dark mode).
  static Color teamBubbleColor(BuildContext context) =>
      Agent44Scope.of(context).theme.chatStyle.teamBubbleColor ?? MessengerPalette.of(context).card;

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    final strings = scope.strings;
    final style = scope.theme.chatStyle;
    final theme = Theme.of(context);
    final palette = MessengerPalette.of(context);
    final mine = entry.mine;
    final name = entry.authorName ?? (mine ? strings.you : strings.support);
    final background = mine ? (style.userBubbleColor ?? palette.brandTint) : teamBubbleColor(context);
    final foreground = mine && style.userBubbleColor != null
        ? (background.computeLuminance() > 0.5 ? const Color(0xFF14161A) : Colors.white)
        : palette.text;
    final width = MediaQuery.sizeOf(context).width;
    final maxWidth = (width * 0.75).clamp(0.0, 440.0);
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(entry.createdAt.toLocal()),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final radius = directionalRadius(mine: mine, first: first, last: last, r: style.bubbleRadius, tail: style.tailRadius);
    final border = mine ? null : Border.all(color: palette.border);

    // A photo on its own is framed by the bubble's colour instead of padded like text.
    final photosOnly =
        entry.body.isEmpty && entry.sources.isEmpty && entry.attachments.isNotEmpty && entry.attachments.every((a) => a.isImage);
    final hasBubble = entry.body.isNotEmpty || entry.attachments.isNotEmpty || entry.sources.isNotEmpty;
    final Widget? bubble;
    if (!hasBubble) {
      bubble = null;
    } else if (photosOnly) {
      final inner = BorderRadius.circular(math.max(style.bubbleRadius - 4, 4));
      bubble = Container(
        constraints: BoxConstraints(maxWidth: maxWidth),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: background, borderRadius: radius, border: border),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < entry.attachments.length; i++)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 4),
                child: AttachmentView(
                  attachment: entry.attachments[i],
                  bytes: entry.localImages[entry.attachments[i].id],
                  color: foreground,
                  framed: true,
                  radius: inner,
                ),
              ),
          ],
        ),
      );
    } else {
      bubble = Container(
        constraints: BoxConstraints(maxWidth: maxWidth),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: background, borderRadius: radius, border: border),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (entry.body.isNotEmpty)
              SelectableText(
                entry.body,
                style: TextStyle(color: foreground, height: 1.4, fontSize: 15),
                contextMenuBuilder: sdkSelectableTextContextMenu,
              ),
            for (final attachment in entry.attachments)
              AttachmentView(attachment: attachment, bytes: entry.localImages[attachment.id], color: foreground),
            if (entry.sources.isNotEmpty) ...[const SizedBox(height: 8), _Sources(sources: entry.sources)],
          ],
        ),
      );
    }

    final content = entry.content;
    // Quick replies are chips over the message box (the chat draws them), gone once answered.
    final extra = content == null || content is TextContent || (content is PickerContent && content.isQuickReplies)
        ? null
        : Padding(
            padding: EdgeInsets.only(top: bubble == null ? 0 : 6),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: content is CarouselContent ? width - 32 : maxWidth),
              child: ContentView(content: content, onChoose: onChoose, onSubmitField: onSubmitField, onConfirm: onConfirm, busy: busy),
            ),
          );

    final timeStyle = theme.textTheme.labelSmall?.copyWith(
      color: palette.muted,
      fontSize: 11,
      height: 14 / 11,
      fontWeight: FontWeight.w400,
    );
    final outgoing = entry.outgoing;
    final Widget? caption;
    if (outgoing != null && outgoing.isFailed) {
      // Why it wasn't sent (agent44's own words when it refused it), and what can be done.
      final error = outgoing.error;
      final reason = error != null && !outgoing.retryable ? scope.describe(error) : strings.notSent;
      caption = _NotSent(reason: reason, maxWidth: maxWidth, style: timeStyle, onRetry: onRetry, onDiscard: onDiscard);
    } else if (outgoing != null) {
      caption = showSent
          ? Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: Text(strings.sending, style: timeStyle),
            )
          : null;
    } else {
      caption = mine && (last || showSent)
          ? Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: Text(showSent ? '${strings.sent} · $time' : time, style: timeStyle),
            )
          : null;
    }

    final speaker = first && !mine
        ? Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                entry.isAiAgent ? HorizonAvatar(brand: palette.brand) : _SpeakerFace(url: entry.avatarUrl, name: name),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: palette.text,
                      fontSize: 12,
                      height: 16 / 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (entry.isAiAgent) ...[const SizedBox(width: 6), _AiPill(label: strings.aiLabel)],
                const SizedBox(width: 6),
                Text(time, style: timeStyle),
              ],
            ),
          )
        : null;

    return Padding(
      padding: EdgeInsets.only(top: first ? 10 : 6),
      child: Semantics(
        label: '$name, $time',
        child: Align(
          alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
          child: Column(
            crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ?speaker,
              // While it's on its way the user's bubble sits at 70%, then settles to full (M5).
              if (bubble != null)
                AnimatedOpacity(opacity: outgoing != null && !outgoing.isFailed ? 0.7 : 1, duration: Agent44Motion.micro, child: bubble),
              ?extra,
              if (caption != null)
                Agent44Enter(kind: Agent44EnterKind.fade, animate: outgoing != null && outgoing.isFailed, child: caption),
            ],
          ),
        ),
      ),
    );
  }
}

/// Someone is writing a reply: their face, name and (for the AI agent) the AI label, as
/// over their messages, then a bubble with three dots that pulse in turn. The dots stand
/// still when the device asks for less motion.
class TypingBubble extends StatefulWidget {
  const TypingBubble({super.key, required this.name, this.isAgent = false, this.avatarUrl});

  final String name;

  /// The AI agent: its name carries the AI label, which is never left out.
  final bool isAgent;
  final String? avatarUrl;

  @override
  State<TypingBubble> createState() => _TypingBubbleState();
}

class _TypingBubbleState extends State<TypingBubble> with SingleTickerProviderStateMixin {
  late final _dots = AnimationController(vsync: this, duration: Agent44Motion.typingLoop);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = Agent44Motion.reduced(context);
    if (still && _dots.isAnimating) {
      _dots.stop();
    } else if (!still && !_dots.isAnimating) {
      _dots.repeat();
    }
  }

  @override
  void dispose() {
    _dots.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    final strings = scope.strings;
    final style = scope.theme.chatStyle;
    final theme = Theme.of(context);
    final palette = MessengerPalette.of(context);
    final label = strings.typingLabel(widget.isAgent ? '${widget.name} (${strings.aiLabel})' : widget.name);
    // The row pops in (fade, scale from 0.96: docs/sdk/motion.md, M6 and M7).
    return Agent44Enter(
      kind: Agent44EnterKind.pop,
      child: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Semantics(
          label: label,
          liveRegion: true,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: ExcludeSemantics(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        widget.isAgent ? HorizonAvatar(brand: palette.brand) : _SpeakerFace(url: widget.avatarUrl, name: widget.name),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            widget.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: palette.text,
                              fontSize: 12,
                              height: 16 / 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (widget.isAgent) ...[const SizedBox(width: 6), _AiPill(label: strings.aiLabel)],
                      ],
                    ),
                  ),
                ),
                Container(
                  padding: widget.isAgent
                      ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8)
                      : const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
                  decoration: BoxDecoration(
                    color: MessageBubble.teamBubbleColor(context),
                    borderRadius: MessageBubble.directionalRadius(mine: false, first: true, r: style.bubbleRadius, tail: style.tailRadius),
                    border: Border.all(color: palette.border),
                  ),
                  // The AI agent's eyes scanning (horizon.dart); three dots for a person.
                  child: widget.isAgent
                      ? HorizonAvatar(brand: palette.brand, size: 24, expression: HorizonExpression.scan)
                      : ExcludeSemantics(
                          child: AnimatedBuilder(
                            animation: _dots,
                            builder: (context, _) => Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (var i = 0; i < 3; i++)
                                  Padding(
                                    padding: EdgeInsetsDirectional.only(start: i == 0 ? 0 : 4),
                                    child: Transform.translate(
                                      offset: Offset(0, -2 * _dotLift(i)),
                                      child: Opacity(
                                        opacity: 0.35 + 0.65 * _dotLift(i),
                                        child: Container(
                                          width: 6,
                                          height: 6,
                                          decoration: BoxDecoration(color: palette.muted, shape: BoxShape.circle),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// How far into its beat dot [i] is (0 resting, 1 brightest and 2 pt up): each dot peaks
  /// at 40% of its turn on the move curve, 200 ms after the one before it, every 1.2 s
  /// (`a44-dot` on the web). Still at 0.5 under reduced motion.
  double _dotLift(int i) {
    if (!_dots.isAnimating) return 0.5;
    final t = (_dots.value - i / 6) % 1.0;
    final wave = t < 0.4 ? t / 0.4 : (1 - t) / 0.6;
    return Agent44Motion.move.transform(wave.clamp(0.0, 1.0));
  }
}

/// Under a message that couldn't be sent: why, in the error colour, with "Try again"
/// and "Delete".
class _NotSent extends StatelessWidget {
  const _NotSent({required this.reason, required this.maxWidth, required this.style, this.onRetry, this.onDiscard});
  final String reason;
  final double maxWidth;
  final TextStyle? style;
  final VoidCallback? onRetry;
  final VoidCallback? onDiscard;

  @override
  Widget build(BuildContext context) {
    final strings = Agent44Scope.of(context).strings;
    final palette = MessengerPalette.of(context);
    final error = Theme.of(context).colorScheme.error;
    Widget action(String label, Color color, VoidCallback? onPressed) => TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: color,
        // Small text, but a full-height target.
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: style?.copyWith(fontSize: 12, fontWeight: FontWeight.w600),
      ),
      child: Text(label),
    );
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: math.max(maxWidth, 240)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GlyphIcon(Glyphs.alert, size: 14, color: error, strokeWidth: 2),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    reason,
                    textAlign: TextAlign.end,
                    style: style?.copyWith(color: error),
                  ),
                ),
              ],
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [action(strings.retry, palette.text, onRetry), action(strings.deleteUnsent, palette.muted, onDiscard)],
          ),
        ],
      ),
    );
  }
}

/// The speaker's photo, else their initial on a dark rounded square, by their name.
class _SpeakerFace extends StatelessWidget {
  const _SpeakerFace({required this.url, required this.name});
  final String? url;
  final String name;

  static const _size = 20.0;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    final trimmed = name.trim();
    final initial = Center(
      child: Text(
        trimmed.isEmpty ? '?' : trimmed.characters.first.toUpperCase(),
        style: TextStyle(color: palette.onStrong, fontSize: 11, height: 1, fontWeight: FontWeight.w600),
      ),
    );
    return ExcludeSemantics(
      child: Container(
        width: _size,
        height: _size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: palette.strong, borderRadius: BorderRadius.circular(7)),
        child: url == null
            ? initial
            : Image.network(url!, fit: BoxFit.cover, cacheWidth: decodeSize(context, _size), errorBuilder: (_, _, _) => initial),
      ),
    );
  }
}

class _AiPill extends StatelessWidget {
  const _AiPill({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: palette.brandTint, borderRadius: BorderRadius.circular(6)),
      child: Text(
        label,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: palette.onBrandTint, letterSpacing: 0.4),
      ),
    );
  }
}

class _Sources extends StatelessWidget {
  const _Sources({required this.sources});
  final List<MessageSource> sources;

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final source in sources)
          ActionChip(
            visualDensity: VisualDensity.compact,
            avatar: Text('${source.n}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
            label: Text(source.title, overflow: TextOverflow.ellipsis),
            onPressed: () {
              final id = publicArticleId(source.url);
              if (id != null) {
                scope.push(context, ArticleScreen(articleId: id, title: source.title, url: source.url));
              } else {
                _launch(context, source.url);
              }
            },
          ),
      ],
    );
  }
}

/// An attachment in a bubble: images inline (a grey "Photo" card while they load,
/// their file link if they fail), other files as a link.
class AttachmentView extends StatelessWidget {
  const AttachmentView({super.key, required this.attachment, required this.color, this.framed = false, this.radius, this.bytes});

  final Attachment attachment;
  final Color color;

  /// The picture as it is on this device (one the user just sent): drawn instead of
  /// fetching [Attachment.url].
  final Uint8List? bytes;

  /// A photo on its own in the bubble, which frames it: no space above it.
  final bool framed;

  /// The image's corners. Default: 12.
  final BorderRadius? radius;

  @override
  Widget build(BuildContext context) {
    // A message that isn't in yet has no link to open.
    void open() {
      if (attachment.url.isNotEmpty) _launch(context, attachment.url);
    }

    final chip = FileChip(name: attachment.name, glyph: Glyphs.document, onTap: open, color: color);
    final gap = EdgeInsets.only(top: framed ? 0 : 6);
    final local = bytes;
    if (!attachment.isImage || (local == null && attachment.url.isEmpty)) return Padding(padding: gap, child: chip);
    final corners = radius ?? BorderRadius.circular(12);
    Widget fallback(BuildContext _, Object _, StackTrace? _) =>
        framed ? Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), child: chip) : chip;
    // Decoded at the preview's height (the width follows the aspect ratio), not the upload's 2560 px.
    final height = decodeSize(context, 180);
    return Padding(
      padding: gap,
      child: GestureDetector(
        onTap: open,
        child: ClipRRect(
          borderRadius: corners,
          child: local != null
              ? Image.memory(
                  local,
                  semanticLabel: attachment.name,
                  height: 180,
                  cacheHeight: height,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: fallback,
                )
              : Image.network(
                  attachment.url,
                  semanticLabel: attachment.name,
                  height: 180,
                  cacheHeight: height,
                  fit: BoxFit.cover,
                  frameBuilder: (context, child, frame, synchronous) => synchronous || frame != null ? child : const _PhotoPlaceholder(),
                  errorBuilder: fallback,
                ),
        ),
      ),
    );
  }
}

/// A grey card with a picture icon and "Photo", while a photo loads.
class _PhotoPlaceholder extends StatelessWidget {
  const _PhotoPlaceholder();

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    final label = (Agent44Scope.maybeOf(context)?.strings ?? const Agent44Strings()).attachPhoto;
    return Container(
      width: 208,
      height: 124,
      color: palette.chip,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          GlyphIcon(Glyphs.image, size: 24, color: palette.muted),
          const SizedBox(height: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(color: palette.muted, fontSize: 12, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}
