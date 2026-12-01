import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/supabase_client_provider.dart';
import '../data/notes_repository.dart';
import '../domain/note_model.dart';

class NotesFilterState {
  const NotesFilterState({
    this.query = '',
    this.sourceType,
  });

  final String query;
  final NoteSourceType? sourceType;

  NotesFilterState copyWith({
    String? query,
    NoteSourceType? sourceType,
    bool clearSourceType = false,
  }) {
    return NotesFilterState(
      query: query ?? this.query,
      sourceType: clearSourceType ? null : (sourceType ?? this.sourceType),
    );
  }
}

class NotesFilterNotifier extends Notifier<NotesFilterState> {
  @override
  NotesFilterState build() => const NotesFilterState();

  void setQuery(String query) {
    state = state.copyWith(query: query);
  }

  void setSourceType(NoteSourceType? type) {
    if (type == null || state.sourceType == type) {
      state = state.copyWith(clearSourceType: true);
    } else {
      state = state.copyWith(sourceType: type);
    }
  }
}

final notesFilterProvider =
    NotifierProvider<NotesFilterNotifier, NotesFilterState>(
  NotesFilterNotifier.new,
);

/// Offline-first notes list controller.
class NotesController extends AsyncNotifier<List<NoteModel>> {
  @override
  Future<List<NoteModel>> build() async {
    final user = ref.watch(supabaseClientProvider).auth.currentUser;
    if (user == null) return const [];

    final repo = ref.watch(notesRepositoryProvider);
    final cached = repo.readCachedNotes();

    try {
      return await repo.fetchNotes();
    } catch (e) {
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
  }

  Future<void> refresh() async {
    final repo = ref.read(notesRepositoryProvider);
    final previous = state.asData?.value ?? repo.readCachedNotes();
    try {
      final fresh = await repo.fetchNotes();
      state = AsyncData(fresh);
    } catch (e, st) {
      if (previous.isNotEmpty) {
        state = AsyncData(previous);
      } else {
        state = AsyncError(e, st);
      }
    }
  }

  Future<void> deleteNote(NoteModel note) async {
    final previous = state.asData?.value ?? const <NoteModel>[];
    // Optimistic removal
    state = AsyncData(previous.where((n) => n.id != note.id).toList());
    try {
      await ref.read(notesRepositoryProvider).deleteNote(note);
    } catch (e) {
      // Revert on failure
      state = AsyncData(previous);
      rethrow;
    }
  }

  Future<void> upsertLocalNote(NoteModel updated) async {
    final current = state.asData?.value ?? const <NoteModel>[];
    final next = current.toList();
    final idx = next.indexWhere((n) => n.id == updated.id);
    if (idx >= 0) {
      next[idx] = updated;
    } else {
      next.insert(0, updated);
    }
    state = AsyncData(next);
    await ref.read(notesRepositoryProvider).upsertCachedNote(updated);
  }
}

final notesControllerProvider =
    AsyncNotifierProvider<NotesController, List<NoteModel>>(
  NotesController.new,
);

final filteredNotesProvider = Provider<AsyncValue<List<NoteModel>>>((ref) {
  final notesAsync = ref.watch(notesControllerProvider);
  final filter = ref.watch(notesFilterProvider);

  return notesAsync.whenData((notes) {
    final q = filter.query.trim().toLowerCase();
    return notes.where((n) {
      if (filter.sourceType != null && n.sourceType != filter.sourceType) {
        return false;
      }
      if (q.isEmpty) return true;
      return n.title.toLowerCase().contains(q) ||
          n.summaryMarkdown.toLowerCase().contains(q) ||
          n.rawTranscript.toLowerCase().contains(q);
    }).toList();
  });
});
