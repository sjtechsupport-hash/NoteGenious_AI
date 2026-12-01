import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/user_error_message.dart';
import '../../../paywall/presentation/paywall_screen.dart';
import '../../../quota/presentation/quota_notifier.dart';
import '../../data/note_chat_service.dart';
import '../../domain/study_models.dart';
import 'summary_and_cheat_sheet_tabs.dart';

class NoteChatTab extends ConsumerStatefulWidget {
  const NoteChatTab({
    super.key,
    required this.noteId,
  });

  final String noteId;

  @override
  ConsumerState<NoteChatTab> createState() => _NoteChatTabState();
}

class _NoteChatTabState extends ConsumerState<NoteChatTab> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  List<NoteChatMessage> _messages = const [];
  bool _sending = false;
  final Set<int> _expandedSources = <int>{};

  @override
  void initState() {
    super.initState();
    _messages = ref.read(noteChatServiceProvider).readHistory(widget.noteId);
  }

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _sendQuestion() async {
    final question = _inputController.text.trim();
    if (question.isEmpty || _sending) return;
    if (question.length > NoteChatService.maxQuestionChars) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Question must be 2,000 characters or fewer.'),
        ),
      );
      return;
    }

    final priorHistory = _messages.toList();
    final userMsg = NoteChatMessage(
      role: 'user',
      content: question,
      createdAt: DateTime.now().toUtc(),
    );

    _inputController.clear();
    setState(() {
      _messages = [..._messages, userMsg];
      _sending = true;
    });
    _scrollToBottom();

    final chatService = ref.read(noteChatServiceProvider);
    await chatService.saveHistory(widget.noteId, _messages);

    try {
      final reply = await chatService.askQuestion(
        noteId: widget.noteId,
        question: question,
        history: priorHistory,
      );
      if (!mounted) return;
      setState(() {
        _messages = [..._messages, reply];
        _sending = false;
      });
      await chatService.saveHistory(widget.noteId, _messages);
      _scrollToBottom();
    } on NoteChatException catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      if (e.kind == NoteChatErrorKind.quotaExceeded) {
        final upgrade = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('AI Credits Exhausted'),
            content: Text(e.message),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Close'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Upgrade to Pro'),
              ),
            ],
          ),
        );
        if (upgrade == true && mounted) {
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const PaywallScreen()),
          );
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message),
            backgroundColor: AppTheme.statusFailed,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(
              e,
              fallback: 'Could not send message. Please try again.',
            ),
          ),
          backgroundColor: AppTheme.statusFailed,
        ),
      );
    } finally {
      if (mounted) {
        await ref.read(quotaNotifierProvider.notifier).refreshQuota();
      }
    }
  }

  Future<void> _clearChat() async {
    await ref.read(noteChatServiceProvider).clearHistory(widget.noteId);
    if (!mounted) return;
    setState(() {
      _messages = const [];
      _expandedSources.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Row(
            children: [
              Icon(Icons.bolt_rounded, size: 16, color: scheme.primary),
              const SizedBox(width: 4),
              Text(
                'Grounded Note Q&A • 1 credit / question',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              if (_messages.isNotEmpty)
                TextButton(
                  onPressed: _sending ? null : _clearChat,
                  child: const Text('Clear'),
                ),
            ],
          ),
        ),
        Expanded(
          child: _messages.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.auto_awesome_rounded,
                          size: 40,
                          color: scheme.primary,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Ask anything about this note',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Answers are grounded strictly in your note and include cited sources.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  itemCount: _messages.length + (_sending ? 1 : 0),
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, index) {
                    if (_sending && index == _messages.length) {
                      return const Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      );
                    }

                    final msg = _messages[index];
                    final isUser = msg.isUser;
                    final showSources = _expandedSources.contains(index);

                    return Align(
                      alignment: isUser
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 340),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: isUser
                                ? scheme.primary
                                : theme.cardTheme.color,
                            borderRadius: BorderRadius.circular(18),
                            border: isUser
                                ? null
                                : Border.all(color: scheme.outline),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (isUser)
                                Text(
                                  msg.content,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: Colors.white,
                                  ),
                                )
                              else
                                MarkdownBody(
                                  data: msg.content,
                                  selectable: true,
                                  styleSheet: buildNoteMarkdownStyle(context),
                                ),
                              if (!isUser && msg.sources.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                InkWell(
                                  onTap: () {
                                    setState(() {
                                      if (!showSources) {
                                        _expandedSources.add(index);
                                      } else {
                                        _expandedSources.remove(index);
                                      }
                                    });
                                  },
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.format_quote_rounded,
                                        size: 15,
                                        color: scheme.primary,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        showSources
                                            ? 'Hide sources (${msg.sources.length})'
                                            : 'View sources (${msg.sources.length})',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                          color: scheme.primary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (showSources) ...[
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      for (final src in msg.sources)
                                        Chip(
                                          label: Text(
                                            src,
                                            maxLines: 3,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                    ],
                                  ),
                                ],
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputController,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _sendQuestion(),
                    decoration: const InputDecoration(
                      hintText: 'Ask a question about this note...',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: _sending ? null : _sendQuestion,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(52, 50),
                    padding: EdgeInsets.zero,
                  ),
                  child: const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
