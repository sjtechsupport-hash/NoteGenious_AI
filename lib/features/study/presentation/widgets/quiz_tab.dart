import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../notes/domain/note_model.dart';

class QuizTab extends StatefulWidget {
  const QuizTab({super.key, required this.questions});

  final List<QuizQuestionModel> questions;

  @override
  State<QuizTab> createState() => _QuizTabState();
}

class _QuizTabState extends State<QuizTab> {
  int _index = 0;
  int? _selectedOption;
  bool _checked = false;
  int _score = 0;
  bool _completed = false;

  @override
  void didUpdateWidget(covariant QuizTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.questions != widget.questions) {
      _restart();
    }
  }

  void _restart() {
    setState(() {
      _index = 0;
      _selectedOption = null;
      _checked = false;
      _score = 0;
      _completed = false;
    });
  }

  void _checkAnswer(QuizQuestionModel q) {
    if (_selectedOption == null || _checked) return;
    setState(() {
      _checked = true;
      if (_selectedOption == q.correctOptionIndex) {
        _score++;
      }
    });
  }

  void _nextQuestion() {
    if (_index + 1 >= widget.questions.length) {
      setState(() => _completed = true);
    } else {
      setState(() {
        _index++;
        _selectedOption = null;
        _checked = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (widget.questions.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No quiz questions available for this note.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    if (_completed) {
      final total = widget.questions.length;
      final pct = ((_score / total) * 100).round();
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    pct >= 70
                        ? Icons.emoji_events_rounded
                        : Icons.school_rounded,
                    size: 54,
                    color: pct >= 70 ? AppTheme.proAmber : scheme.primary,
                  ),
                  const SizedBox(height: 14),
                  Text('Quiz Complete!', style: theme.textTheme.headlineSmall),
                  const SizedBox(height: 8),
                  Text(
                    'You scored $_score out of $total ($pct%)',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _restart,
                    icon: const Icon(Icons.replay_rounded),
                    label: const Text('Restart Quiz'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final q = widget.questions[_index];
    final progress = (_index + 1) / widget.questions.length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 5,
            backgroundColor: scheme.outlineVariant,
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'QUESTION ${_index + 1} OF ${widget.questions.length}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  q.question,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 18),
                for (var i = 0; i < q.options.length; i++) ...[
                  _OptionTile(
                    letter: String.fromCharCode(65 + i),
                    text: q.options[i],
                    selected: _selectedOption == i,
                    checked: _checked,
                    isCorrect: i == q.correctOptionIndex,
                    onTap: _checked
                        ? null
                        : () => setState(() => _selectedOption = i),
                  ),
                  if (i < q.options.length - 1) const SizedBox(height: 10),
                ],
                if (_checked && q.explanation.trim().isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: (_selectedOption == q.correctOptionIndex
                              ? AppTheme.statusReady
                              : AppTheme.statusFailed)
                          .withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _selectedOption == q.correctOptionIndex
                              ? 'Correct!'
                              : 'Incorrect',
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: _selectedOption == q.correctOptionIndex
                                ? AppTheme.statusReady
                                : AppTheme.statusFailed,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(q.explanation, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Icon(
              Icons.check_circle_outline_rounded,
              size: 18,
              color: AppTheme.statusReady,
            ),
            const SizedBox(width: 6),
            Text(
              'Score: $_score',
              style: theme.textTheme.titleSmall,
            ),
            const Spacer(),
            if (!_checked)
              FilledButton.icon(
                onPressed:
                    _selectedOption == null ? null : () => _checkAnswer(q),
                icon: const Icon(Icons.check_rounded),
                label: const Text('Check Answer'),
              )
            else
              FilledButton.icon(
                onPressed: _nextQuestion,
                icon: const Icon(Icons.arrow_forward_rounded),
                label: Text(
                  _index + 1 >= widget.questions.length
                      ? 'See Results'
                      : 'Next Question',
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.letter,
    required this.text,
    required this.selected,
    required this.checked,
    required this.isCorrect,
    this.onTap,
  });

  final String letter;
  final String text;
  final bool selected;
  final bool checked;
  final bool isCorrect;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    Color borderColor = scheme.outline;
    Color? fillColor;
    if (checked) {
      if (isCorrect) {
        borderColor = AppTheme.statusReady;
        fillColor = AppTheme.statusReady.withValues(alpha: 0.12);
      } else if (selected) {
        borderColor = AppTheme.statusFailed;
        fillColor = AppTheme.statusFailed.withValues(alpha: 0.12);
      }
    } else if (selected) {
      borderColor = scheme.primary;
      fillColor = scheme.primaryContainer.withValues(alpha: 0.45);
    }

    return Material(
      color: fillColor ?? Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: borderColor, width: selected ? 1.5 : 1),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: selected
                    ? scheme.primary
                    : scheme.surfaceContainerHighest,
                child: Text(
                  letter,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(text, style: theme.textTheme.bodyMedium),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
