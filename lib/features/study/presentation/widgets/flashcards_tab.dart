import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../../notes/domain/note_model.dart';

class FlashcardsTab extends StatefulWidget {
  const FlashcardsTab({super.key, required this.flashcards});

  final List<FlashcardModel> flashcards;

  @override
  State<FlashcardsTab> createState() => _FlashcardsTabState();
}

class _FlashcardsTabState extends State<FlashcardsTab> {
  late List<FlashcardModel> _deck;
  int _index = 0;
  bool _showBack = false;
  final Set<String> _knownIds = <String>{};

  @override
  void initState() {
    super.initState();
    _deck = widget.flashcards.toList();
  }

  @override
  void didUpdateWidget(covariant FlashcardsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.flashcards != widget.flashcards) {
      _deck = widget.flashcards.toList();
      _index = 0;
      _showBack = false;
    }
  }

  void _shuffle() {
    setState(() {
      _deck.shuffle(Random());
      _index = 0;
      _showBack = false;
    });
  }

  void _goTo(int nextIndex) {
    if (_deck.isEmpty) return;
    setState(() {
      _index = nextIndex.clamp(0, _deck.length - 1);
      _showBack = false;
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
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 5,
              backgroundColor: scheme.outlineVariant,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Chip(
                label: Text('Card ${_index + 1} of ${_deck.length}'),
              ),
              const SizedBox(width: 8),
              if (_knownIds.isNotEmpty)
                Chip(
                  avatar: Icon(
                    Icons.check_circle_rounded,
                    size: 16,
                    color: scheme.primary,
                  ),
                  label: Text('${_knownIds.length} known'),
                ),
              const Spacer(),
              IconButton(
                tooltip: 'Shuffle deck',
                onPressed: _shuffle,
                icon: const Icon(Icons.shuffle_rounded),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _showBack = !_showBack),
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
                child: Container(
                  key: ValueKey('${card.id}_$_showBack'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: theme.cardTheme.color,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: _showBack
                          ? scheme.primary.withValues(alpha: 0.65)
                          : scheme.outline,
                      width: 1.5,
                    ),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.primaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              _showBack ? 'ANSWER' : 'QUESTION',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.7,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Icon(
                            Icons.flip_rounded,
                            size: 18,
                            color: scheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                      const Spacer(),
                      SingleChildScrollView(
                        child: Text(
                          _showBack ? card.back : card.front,
                          textAlign: TextAlign.center,
                          style: _showBack
                              ? theme.textTheme.titleLarge
                              : theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'Tap to flip • Swipe for next',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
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
                  onPressed: () => _toggleKnown(card.id),
                  icon: Icon(
                    isKnown
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                  ),
                  label: Text(isKnown ? 'Known' : 'Mark Known'),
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
