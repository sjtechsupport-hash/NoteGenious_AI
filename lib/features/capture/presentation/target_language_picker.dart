import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/target_language.dart';

Future<void> showTargetLanguagePicker(BuildContext context, WidgetRef ref) async {
  final current = ref.read(targetLanguageProvider);
  final selected = await showModalBottomSheet<TargetLanguageOption>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      final scheme = theme.colorScheme;
      return DraggableScrollableSheet(
        initialChildSize: 0.65,
        maxChildSize: 0.9,
        minChildSize: 0.4,
        expand: false,
        builder: (_, scrollController) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Text(
                  'Output Language',
                  style: theme.textTheme.titleLarge,
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.separated(
                  controller: scrollController,
                  itemCount: TargetLanguageOption.all.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, index) {
                    final opt = TargetLanguageOption.all[index];
                    final isSelected = opt.code == current.code;
                    return ListTile(
                      title: Text(opt.label),
                      subtitle: Text(
                        opt.nativeLabel,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      trailing: isSelected
                          ? Icon(Icons.check_circle_rounded, color: scheme.primary)
                          : null,
                      onTap: () => Navigator.of(ctx).pop(opt),
                    );
                  },
                ),
              ),
            ],
          );
        },
      );
    },
  );

  if (selected != null) {
    await ref.read(targetLanguageProvider.notifier).setLanguage(selected);
  }
}
