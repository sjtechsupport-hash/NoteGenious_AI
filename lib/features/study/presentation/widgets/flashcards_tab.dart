import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../notes/domain/note_model.dart';

class FlashcardsTab extends StatefulWidget {
  const FlashcardsTab({super.key, required this.flashcards});

  final List<FlashcardModel> flashcards;

  @override
  State<FlashcardsTab> createState() => _FlashcardsTabState();
}

class _FlashcardsTabState extends State<FlashcardsTab>
    with SingleTickerProviderStateMixin {
  late List<FlashcardModel> _deck;
  late final AnimationController _flipController;
  late final Animation<double> _flipAnim;

  int _index = 0;
  bool _showBack = false;
  bool _vibrantStyle = true;
  final Set<String> _knownIds = <String>{};

  @override
  void initState() {
    super.initState();
    _deck = widget.flashcards.toList();
    _flipController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _flipAnim = CurvedAnimation(
      parent: _flipController,
      curve: Curves.easeInOutCubic,
    );
  }

  @override
  void didUpdateWidget(covariant FlashcardsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.flashcards != widget.flashcards) {
      _deck = widget.flashcards.toList();
      _index = 0;
      _showBack = false;
      _flipController.reset();
    }
  }

  @override
  void dispose() {
    _flipController.dispose();
    super.dispose();
  }

  void _toggleFlip() {
    if (_flipController.isAnimating) return;
    setState(() => _showBack = !_showBack);
    if (_showBack) {
      _flipController.forward();
    } else {
      _flipController.reverse();
    }
  }

  void _shuffle() {
    setState(() {
      _deck.shuffle(Random());
      _index = 0;
      _showBack = false;
      _flipController.reset();
    });
  }

  void _goTo(int nextIndex) {
    if (_deck.isEmpty) return;
    setState(() {
      _index = nextIndex.clamp(0, _deck.length - 1);
      _showBack = false;
      _flipController.reset();
    });
  }

  void _toggleKnown(String id) {
    setState(() {
      if (!_knownIds.remove(id)) {
        _knownIds.add(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    if (_deck.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No flashcards available for this note.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    final card = _deck[_index];
    final isKnown = _knownIds.contains(card.id);
    final progress = (_index + 1) / _deck.length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 5,
              backgroundColor: scheme.outlineVariant,
              valueColor: AlwaysStoppedAnimation<Color>(scheme.primary),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: scheme.outline),
                ),
                child: Text(
                  'Card ${_index + 1} of ${_deck.length}',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (_knownIds.isNotEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppTheme.statusReady.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.check_circle_rounded,
                        size: 14,
                        color: AppTheme.statusReady,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${_knownIds.length} known',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: AppTheme.statusReady,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              const Spacer(),
              IconButton(
                tooltip: _vibrantStyle
                    ? 'Switch to minimal card style'
                    : 'Switch to vibrant card style',
                onPressed: () => setState(() => _vibrantStyle = !_vibrantStyle),
                icon: Icon(
                  Icons.palette_outlined,
                  color: _vibrantStyle ? scheme.primary : scheme.onSurfaceVariant,
                ),
              ),
              IconButton(
                tooltip: 'Shuffle deck',
                onPressed: _shuffle,
                icon: const Icon(Icons.shuffle_rounded),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: GestureDetector(
              onTap: _toggleFlip,
              onHorizontalDragEnd: (details) {
                final v = details.primaryVelocity ?? 0;
                if (v < -250 && _index < _deck.length - 1) {
                  _goTo(_index + 1);
                } else if (v > 250 && _index > 0) {
                  _goTo(_index - 1);
                }
              },
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: AnimatedBuilder(
                  key: ValueKey(card.id),
                  animation: _flipAnim,
                  builder: (context, _) {
                    final angle = _flipAnim.value * pi;
                    final isBackFace = angle >= pi / 2;

                    return Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.001)
                        ..rotateY(angle),
                      child: isBackFace
                          ? Transform(
                              alignment: Alignment.center,
                              transform: Matrix4.identity()..rotateY(pi),
                              child: _FlashcardFace(
                                isBack: true,
                                isDark: isDark,
                                vibrantStyle: _vibrantStyle,
                                text: card.back,
                              ),
                            )
                          : _FlashcardFace(
                              isBack: false,
                              isDark: isDark,
                              vibrantStyle: _vibrantStyle,
                              text: card.front,
                            ),
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              IconButton.outlined(
                tooltip: 'Previous card',
                onPressed: _index > 0 ? () => _goTo(_index - 1) : null,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: isKnown
                        ? AppTheme.statusReady
                        : scheme.onSurface,
                    backgroundColor: isKnown
                        ? AppTheme.statusReady.withValues(alpha: 0.12)
                        : null,
                    side: BorderSide(
                      color: isKnown
                          ? AppTheme.statusReady.withValues(alpha: 0.65)
                          : scheme.outline,
                    ),
                  ),
                  onPressed: () => _toggleKnown(card.id),
                  icon: Icon(
                    isKnown
                        ? Icons.check_circle_rounded
                        : Icons.star_outline_rounded,
                  ),
                  label: Text(isKnown ? 'Known' : 'Still Learning'),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                onPressed:
                    _index < _deck.length - 1 ? () => _goTo(_index + 1) : null,
                icon: const Icon(Icons.arrow_forward_rounded),
                label: const Text('Next'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FlashcardFace extends StatelessWidget {
  const _FlashcardFace({
    required this.isBack,
    required this.isDark,
    required this.vibrantStyle,
    required this.text,
  });

  final bool isBack;
  final bool isDark;
  final bool vibrantStyle;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    late final List<Color> gradientColors;
    late final Color borderColor;
    late final Color badgeBg;
    late final Color badgeFg;

    if (!vibrantStyle) {
      gradientColors = [
        theme.cardTheme.color ?? scheme.surface,
        theme.cardTheme.color ?? scheme.surface,
      ];
      borderColor = isBack
          ? AppTheme.statusReady.withValues(alpha: 0.65)
          : scheme.outline;
      badgeBg = isBack
          ? AppTheme.statusReady.withValues(alpha: 0.14)
          : scheme.primaryContainer;
      badgeFg = isBack ? AppTheme.statusReady : scheme.primary;
    } else if (isBack) {
      gradientColors = isDark
          ? const [Color(0xFF0E2C29), Color(0xFF132238)]
          : const [Color(0xFFECFDF5), Color(0xFFF0FDFA)];
      borderColor = isDark
          ? const Color(0xFF10B981).withValues(alpha: 0.65)
          : const Color(0xFF34D399);
      badgeBg = AppTheme.statusReady.withValues(alpha: isDark ? 0.2 : 0.14);
      badgeFg = isDark ? const Color(0xFF34D399) : const Color(0xFF059669);
    } else {
      gradientColors = isDark
          ? const [Color(0xFF0F293A), Color(0xFF132035)]
          : const [Color(0xFFF6F3FF), Color(0xFFFFFFFF)];
      borderColor = isDark
          ? const Color(0xFF2288A8).withValues(alpha: 0.65)
          : const Color(0xFFC4B5FD);
      badgeBg = isDark
          ? const Color(0xFF0EA5E9).withValues(alpha: 0.18)
          : const Color(0xFFEDE9FE);
      badgeFg = isDark ? const Color(0xFF38BDF8) : AppTheme.primaryIndigo;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: gradientColors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: borderColor, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: borderColor.withValues(alpha: isDark ? 0.14 : 0.18),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isBack
                          ? Icons.auto_awesome_rounded
                          : Icons.lightbulb_outline_rounded,
                      size: 13,
                      color: badgeFg,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      isBack ? 'ANSWER' : 'QUESTION',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: badgeFg,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Icon(
                Icons.cached_rounded,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
          const Spacer(),
          Flexible(
            flex: 4,
            child: SingleChildScrollView(
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: isBack
                    ? theme.textTheme.titleLarge?.copyWith(height: 1.35)
                    : theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                      ),
              ),
            ),
          ),
          const Spacer(),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.touch_app_outlined,
                size: 14,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                'Tap to flip • Swipe for next',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
