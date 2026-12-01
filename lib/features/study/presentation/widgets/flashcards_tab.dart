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
    with TickerProviderStateMixin {
  late List<FlashcardModel> _deck;
  late final AnimationController _flipController;
  late final Animation<double> _flipAnim;
  late final AnimationController _dragController;

  int _index = 0;
  bool _showBack = false;
  bool _vibrantStyle = true;
  double _dragOffset = 0;
  double _dragStartOffset = 0;
  double _dragEndOffset = 0;
  final Set<String> _knownIds = <String>{};

  @override
  void initState() {
    super.initState();
    _deck = widget.flashcards.toList();
    _flipController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 480),
    );
    _flipAnim = CurvedAnimation(
      parent: _flipController,
      curve: Curves.easeInOutCubic,
    );
    _dragController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(() {
        final t = Curves.easeOutCubic.transform(_dragController.value);
        setState(() {
          _dragOffset = _dragStartOffset + (_dragEndOffset - _dragStartOffset) * t;
        });
      });
  }

  @override
  void didUpdateWidget(covariant FlashcardsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.flashcards != widget.flashcards) {
      _deck = widget.flashcards.toList();
      _index = 0;
      _showBack = false;
      _dragOffset = 0;
      _flipController.reset();
      _dragController.reset();
    }
  }

  @override
  void dispose() {
    _flipController.dispose();
    _dragController.dispose();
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
      _dragOffset = 0;
      _flipController.reset();
      _dragController.reset();
    });
  }

  void _goTo(int nextIndex) {
    if (_deck.isEmpty) return;
    setState(() {
      _index = nextIndex.clamp(0, _deck.length - 1);
      _showBack = false;
      _dragOffset = 0;
      _flipController.reset();
      _dragController.reset();
    });
  }

  void _toggleKnown(String id) {
    setState(() {
      if (!_knownIds.remove(id)) {
        _knownIds.add(id);
      }
    });
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (_dragController.isAnimating) _dragController.stop();
    setState(() {
      _dragOffset += details.delta.dx;
    });
  }

  Future<void> _handleDragEnd(DragEndDetails details) async {
    final velocity = details.primaryVelocity ?? 0;
    final shouldAdvance = _dragOffset.abs() > 90 || velocity.abs() > 450;

    if (!shouldAdvance) {
      _dragStartOffset = _dragOffset;
      _dragEndOffset = 0;
      await _dragController.forward(from: 0);
      return;
    }

    final swipedRight = _dragOffset > 0 || velocity > 450;
    final currentCard = _deck[_index];

    _dragStartOffset = _dragOffset;
    _dragEndOffset = swipedRight ? 420 : -420;
    await _dragController.forward(from: 0);
    if (!mounted) return;

    setState(() {
      if (swipedRight) {
        _knownIds.add(currentCard.id);
      } else {
        _knownIds.remove(currentCard.id);
      }
      if (_index < _deck.length - 1) {
        _index++;
      } else if (!swipedRight && _index > 0) {
        _index--;
      }
      _showBack = false;
      _dragOffset = 0;
      _flipController.reset();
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
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                if (_index + 2 < _deck.length)
                  Transform.translate(
                    offset: const Offset(0, 18),
                    child: Transform.scale(
                      scale: 0.88,
                      child: _DeckBackdropCard(isDark: isDark, depth: 2),
                    ),
                  ),
                if (_index + 1 < _deck.length)
                  Transform.translate(
                    offset: const Offset(0, 10),
                    child: Transform.scale(
                      scale: 0.94,
                      child: _DeckBackdropCard(isDark: isDark, depth: 1),
                    ),
                  ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0.06, 0),
                        end: Offset.zero,
                      ).animate(anim),
                      child: child,
                    ),
                  ),
                  child: GestureDetector(
                    key: ValueKey(card.id),
                    behavior: HitTestBehavior.opaque,
                    onTap: _toggleFlip,
                    onHorizontalDragUpdate: _handleDragUpdate,
                    onHorizontalDragEnd: _handleDragEnd,
                    child: Transform.translate(
                      offset: Offset(_dragOffset, 0),
                      child: Transform.rotate(
                        angle: _dragOffset * 0.0006,
                        child: Stack(
                          children: [
                            AnimatedBuilder(
                              animation: _flipAnim,
                              builder: (context, _) {
                                final angle = _flipAnim.value * pi;
                                final isBackFace = angle >= pi / 2;
                                final midFlipScale = 1.0 - 0.04 * sin(angle);

                                return Transform(
                                  alignment: Alignment.center,
                                  transform: Matrix4.identity()
                                    ..setEntry(3, 2, 0.0018)
                                    ..scaleByDouble(
                                      midFlipScale,
                                      midFlipScale,
                                      1.0,
                                      1.0,
                                    )
                                    ..rotateY(angle),
                                  child: isBackFace
                                      ? Transform(
                                          alignment: Alignment.center,
                                          transform: Matrix4.identity()
                                            ..rotateY(pi),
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
                            if (_dragOffset > 24)
                              Positioned(
                                top: 20,
                                left: 20,
                                child: _SwipeStamp(
                                  label: 'KNOWN',
                                  color: AppTheme.statusReady,
                                  opacity: (_dragOffset / 110).clamp(0.0, 1.0),
                                ),
                              ),
                            if (_dragOffset < -24)
                              Positioned(
                                top: 20,
                                right: 20,
                                child: _SwipeStamp(
                                  label: 'REVIEW AGAIN',
                                  color: AppTheme.proAmber,
                                  opacity:
                                      (-_dragOffset / 110).clamp(0.0, 1.0),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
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

class _DeckBackdropCard extends StatelessWidget {
  const _DeckBackdropCard({required this.isDark, required this.depth});

  final bool isDark;
  final int depth;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      height: double.infinity,
      decoration: BoxDecoration(
        color: isDark
            ? (depth == 1 ? const Color(0xFF1A2136) : const Color(0xFF14192A))
            : (depth == 1 ? const Color(0xFFEAE8FF) : const Color(0xFFF3F2FF)),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: scheme.outline.withValues(alpha: depth == 1 ? 0.8 : 0.5),
        ),
      ),
    );
  }
}

class _SwipeStamp extends StatelessWidget {
  const _SwipeStamp({
    required this.label,
    required this.color,
    required this.opacity,
  });

  final String label;
  final Color color;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: opacity,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color, width: 2),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w800,
            fontSize: 13,
            letterSpacing: 0.8,
          ),
        ),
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
    late final Color textColor;
    late final Color hintColor;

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
      textColor = scheme.onSurface;
      hintColor = scheme.onSurfaceVariant;
    } else if (isBack) {
      gradientColors = const [Color(0xFF059669), Color(0xFF0D9488)];
      borderColor = const Color(0xFF34D399);
      badgeBg = Colors.white.withValues(alpha: 0.2);
      badgeFg = Colors.white;
      textColor = Colors.white;
      hintColor = Colors.white.withValues(alpha: 0.85);
    } else {
      gradientColors = const [Color(0xFF4F46E5), Color(0xFF7C3AED)];
      borderColor = const Color(0xFFA78BFA);
      badgeBg = Colors.white.withValues(alpha: 0.2);
      badgeFg = Colors.white;
      textColor = Colors.white;
      hintColor = Colors.white.withValues(alpha: 0.85);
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
            color: (vibrantStyle ? gradientColors.first : borderColor)
                .withValues(alpha: isDark ? 0.35 : 0.26),
            blurRadius: 22,
            offset: const Offset(0, 10),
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
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Icon(
                Icons.cached_rounded,
                size: 18,
                color: hintColor,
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
                    ? theme.textTheme.titleLarge?.copyWith(
                        color: textColor,
                        height: 1.35,
                      )
                    : theme.textTheme.headlineSmall?.copyWith(
                        color: textColor,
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
                color: hintColor,
              ),
              const SizedBox(width: 6),
              Text(
                'Tap to flip • Swipe for next',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: hintColor,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
