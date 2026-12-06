import '../../models/conversation.dart';
import '../../models/messenger.dart';
import '../common.dart';
import '../glyphs.dart';
import '../material.dart';
import '../scope.dart';
import 'conversation_screen.dart';
import 'messenger_style.dart';

/// All the user's conversations, on a page of their own.
class ConversationListScreen extends StatelessWidget {
  const ConversationListScreen({super.key, this.back = false});

  /// Opened from another SDK screen (the chat): a back arrow at the start instead of the
  /// close button at the end, like a help collection's page.
  final bool back;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: MessengerPalette.of(context).page,
    body: ConversationListView(back: back),
  );
}

/// The messenger's messages tab: the user's conversations, today's then earlier ones,
/// and an "Ask a question" button that starts a new one.
class ConversationListView extends StatefulWidget {
  const ConversationListView({super.key, this.settings, this.revision = 0, this.onChanged, this.back = false});

  /// A back arrow at the start of the title instead of the close button (see [ConversationListScreen.back]).
  final bool back;

  /// The workspace's settings, for its name on conversations without a subject.
  /// Default: the scope's.
  final MessengerSettings? settings;

  /// Change it to load the conversations again.
  final int revision;

  /// After the user comes back from a conversation (which may have changed).
  final VoidCallback? onChanged;

  @override
  State<ConversationListView> createState() => _ConversationListViewState();
}

class _ConversationListViewState extends State<ConversationListView> {
  Future<List<Conversation>>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= Agent44Scope.of(context).client.conversations.list();
  }

  @override
  void didUpdateWidget(ConversationListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision) _reload();
  }

  /// Loads the conversations again. The list on screen stays until they have.
  Future<void> _reload() async {
    final next = Agent44Scope.of(context).client.conversations.list();
    setState(() {
      _future = next;
    });
    await next.then((_) {}, onError: (Object _) {});
  }

  Future<void> _open(BuildContext context, Widget screen) async {
    await Agent44Scope.of(context).push(context, screen);
    if (!mounted) return;
    if (widget.onChanged != null) {
      widget.onChanged!();
    } else {
      await _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Conversation>>(
      future: _future,
      builder: (context, snapshot) {
        final conversations = snapshot.data;
        // Until the list first loads, only a spinner on the backdrop, without the title bar.
        if (conversations == null && !snapshot.hasError) return const BrandBackdrop(child: LoadingView());
        return _page(context, conversations == null ? ErrorView(error: snapshot.error!, onRetry: _reload) : _list(context, conversations));
      },
    );
  }

  Widget _page(BuildContext context, Widget content) {
    final scope = Agent44Scope.of(context);
    return BrandBackdrop(
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            MessengerColumn(
              child: MessengerTitleBar(title: scope.strings.messengerTitle, back: widget.back),
            ),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(child: content),
                  Positioned(
                    left: 16,
                    right: 16,
                    // On tablets it sits over "Powered by", on phones under it.
                    bottom: (MessengerLayout.of(context).wide ? 60 : 16) + MediaQuery.paddingOf(context).bottom,
                    child: Center(
                      child: MessengerSendButton(
                        label: scope.strings.askQuestion,
                        expand: false,
                        onPressed: () => _open(context, const ConversationScreen()),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(BuildContext context, List<Conversation> conversations) {
    final strings = Agent44Scope.of(context).strings;
    final now = DateTime.now();
    bool isToday(Conversation c) {
      final t = c.lastMessageAt.toLocal();
      return t.year == now.year && t.month == now.month && t.day == now.day;
    }

    final today = conversations.where(isToday).toList();
    final earlier = conversations.where((c) => !isToday(c)).toList();
    final groups = [if (today.isNotEmpty) (strings.today, today), if (earlier.isNotEmpty) (strings.earlier, earlier)];
    // Room for the floating button: under the footer on phones, over it on tablets.
    final wide = MessengerLayout.of(context).wide;
    final inset = MediaQuery.paddingOf(context).bottom;
    final bottom = (wide ? 16 : 88) + inset;
    return RefreshIndicator(
      onRefresh: _reload,
      child: CustomScrollView(
        slivers: [
          if (conversations.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: EdgeInsets.only(bottom: bottom),
                child: EmptyView(glyph: Glyphs.chat, message: strings.noConversations),
              ),
            )
          else ...[
            SliverToBoxAdapter(
              child: MessengerColumn(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(MessengerLayout.of(context).gutter, 24, MessengerLayout.of(context).gutter, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < groups.length; i++)
                        Padding(
                          padding: EdgeInsets.only(top: i == 0 ? 0 : 24),
                          child: MessengerSection(
                            label: groups[i].$1,
                            child: MessengerCard(
                              children: [
                                for (final c in groups[i].$2)
                                  ConversationTile(
                                    conversation: c,
                                    settings: widget.settings,
                                    onTap: () => _open(context, ConversationScreen(conversationId: c.id)),
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            SliverFillRemaining(
              hasScrollBody: false,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(padding: EdgeInsets.fromLTRB(16, wide ? 104 : 32, 16, bottom), child: const PoweredByAgent44()),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A conversation in the list: its subject (else the workspace's name), its last
/// message and when it was sent, bold with a dot when unread.
class ConversationTile extends StatelessWidget {
  const ConversationTile({super.key, required this.conversation, this.settings, required this.onTap});

  final Conversation conversation;

  /// For the workspace's name. Default: the scope's.
  final MessengerSettings? settings;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    final theme = Theme.of(context);
    final palette = MessengerPalette.of(context);
    final c = conversation;
    final name = (settings ?? scope.settings)?.name ?? '';
    final preview = c.lastMessagePreview ?? '';
    final who = c.lastMessageAuthor == MessageAuthor.user && preview.isNotEmpty ? '${scope.strings.you}: ' : '';
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              const ConversationIcon(size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            c.subject ?? scope.strings.conversationWithLabel(name),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(color: palette.text, fontSize: 15, fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          shortTime(c.lastMessageAt, scope.strings),
                          style: theme.textTheme.bodySmall?.copyWith(color: palette.muted, fontSize: 13),
                        ),
                      ],
                    ),
                    if (preview.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '$who$preview',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: c.unread ? palette.text : palette.muted,
                                fontSize: 14,
                                fontWeight: c.unread ? FontWeight.w600 : FontWeight.w400,
                              ),
                            ),
                          ),
                          if (c.unread) ...[
                            const SizedBox(width: 8),
                            Semantics(
                              label: scope.strings.unreadReply,
                              child: Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(shape: BoxShape.circle, color: palette.brand),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
