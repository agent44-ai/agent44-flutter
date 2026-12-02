import '../../../models/messenger.dart';
import '../../common.dart';
import '../../glyphs.dart';
import '../../material.dart';
import '../../scope.dart';
import '../messenger_style.dart';

/// The chat's top bar: a round button that closes the chat (when there's somewhere to
/// go back to), then [actions] at the end.
class ChatTopBar extends StatelessWidget {
  const ChatTopBar({super.key, this.actions = const []});

  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: SizedBox(
          height: 44,
          child: Row(
            children: [
              if (canPop)
                MessengerRoundButton(
                  glyph: Glyphs.chevronDown,
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              const Spacer(),
              for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(width: 8), actions[i]],
            ],
          ),
        ),
      ),
    );
  }
}

/// A card at the top of the chat: the workspace's logo and name, when the team
/// replies, and an "Online" label while the team (or the AI agent) answers now.
class TeamCard extends StatelessWidget {
  const TeamCard({super.key, required this.settings});

  /// Null while the messenger's settings load (or when they fail): the card then shows
  /// the generic title.
  final MessengerSettings? settings;

  @override
  Widget build(BuildContext context) {
    final strings = Agent44Scope.of(context).strings;
    final palette = MessengerPalette.of(context);
    final textTheme = Theme.of(context).textTheme;
    final s = settings;
    final name = s == null || s.name.trim().isEmpty ? strings.chatTitle : s.name.trim();
    final available = s != null && (s.teamOnline || s.aiAgentName != null);
    final status = s == null
        ? ''
        : s.aiAgentName != null && !s.teamOnline
        ? strings.aiAnswersNow(s.aiAgentName!)
        : s.expectedReply;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          if (s != null) MessengerLogoTile(settings: s, size: 40) else _LogoPlaceholder(color: palette.brand),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleMedium?.copyWith(
                      color: palette.text,
                      fontSize: 16,
                      height: 22 / 16,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.16,
                    ),
                  ),
                ),
                if (status.isNotEmpty)
                  Text(
                    status,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(color: palette.muted, fontSize: 12, height: 16 / 12),
                  ),
              ],
            ),
          ),
          if (available) ...[const SizedBox(width: 12), OnlinePill(label: strings.online)],
        ],
      ),
    );
  }
}

/// The brand colour's square with a dot, while the workspace's logo is unknown.
class _LogoPlaceholder extends StatelessWidget {
  const _LogoPlaceholder({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
    child: Center(child: GlyphIcon(Glyphs.dot, size: 18, color: Theme.of(context).colorScheme.onPrimary)),
  );
}

/// A green dot and [label] on the faint brand colour: the team answers now.
class OnlinePill extends StatelessWidget {
  const OnlinePill({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = MessengerPalette.of(context);
    // At least 24 high; large text makes it taller.
    return Container(
      constraints: const BoxConstraints(minHeight: 24),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: palette.brandTint, borderRadius: BorderRadius.circular(12)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            // Green, as on the home: the brand colour can be red, which reads as offline.
            decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF2FD072)),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.labelMedium?.copyWith(color: palette.onBrandTint, fontSize: 12, height: 1.25, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// Up to three overlapping faces: the team's, else the workspace's logo.
class TeamAvatars extends StatelessWidget {
  const TeamAvatars({super.key, required this.settings, this.size = 40, this.border, this.ringWidth = 2});

  final MessengerSettings? settings;
  final double size;

  /// The ring around each face, usually the colour behind them.
  final Color? border;
  final double ringWidth;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final people = <({String name, String? url})>[if (s != null) ...s.team.map((m) => (name: m.name, url: m.avatarUrl))];
    if (people.isEmpty) {
      final fallback = s?.aiAgentName ?? (s == null || s.name.isEmpty ? Agent44Scope.of(context).strings.support : s.name);
      people.add((name: fallback, url: s?.logoUrl));
    }
    final ring = border ?? Theme.of(context).colorScheme.primary;
    const overlap = 0.7;
    final width = size + (people.length - 1) * size * overlap;
    return SizedBox(
      width: width + 2 * ringWidth,
      height: size + 2 * ringWidth,
      child: Stack(
        children: [
          for (var i = people.length - 1; i >= 0; i--)
            PositionedDirectional(
              start: i * size * overlap,
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: ring, width: ringWidth),
                ),
                child: Avatar(url: people[i].url, name: people[i].name, size: size),
              ),
            ),
        ],
      ),
    );
  }
}
