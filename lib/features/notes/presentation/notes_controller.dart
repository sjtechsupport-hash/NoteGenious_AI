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

class NotesPaginationState {
  const NotesPaginationState({
    this.hasMore = false,
    this.isLoadingMore = false,
  });

  final bool hasMore;
  final bool isLoadingMore;
}

class NotesPaginationNotifier extends Notifier<NotesPaginationState> {
  @override
  NotesPaginationState build() => const NotesPaginationState();

  void update({bool? hasMore, bool? isLoadingMore}) {
    state = NotesPaginationState(
      hasMore: hasMore ?? state.hasMore,
      isLoadingMore: isLoadingMore ?? state.isLoadingMore,
    );
  }
}

final notesPaginationProvider =
    NotifierProvider<NotesPaginationNotifier, NotesPaginationState>(
  NotesPaginationNotifier.new,
);

/// Offline-first, bounded-paginated notes list controller.
class NotesController extends AsyncNotifier<List<NoteModel>> {
  @override
  Future<List<NoteModel>> build() async {
    final user = ref.watch(supabaseClientProvider).auth.currentUser;
    if (user == null) {
      ref.read(notesPaginationProvider.notifier).update(
            hasMore: false,
            isLoadingMore: false,
          );
      return const [];
    }

    final repo = ref.watch(notesRepositoryProvider);
    final cached = repo.readCachedNotes();

    try {
      final page = await repo.fetchNotes(
        offset: 0,
        limit: NotesRepository.defaultPageSize,
      );
      ref.read(notesPaginationProvider.notifier).update(
            hasMore: page.length >= NotesRepository.defaultPageSize,
            isLoadingMore: false,
          );
      return page;
    } catch (e) {
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
  }

  Future<void> refresh() async {
    final repo = ref.read(notesRepositoryProvider);
    final previous = state.asData?.value ?? repo.readCachedNotes();
    try {
      final fresh = await repo.fetchNotes(
        offset: 0,
        limit: NotesRepository.defaultPageSize,
      );
      ref.read(notesPaginationProvider.notifier).update(
            hasMore: fresh.length >= NotesRepository.defaultPageSize,
            isLoadingMore: false,
          );
      state = AsyncData(fresh);
    } catch (e, st) {
      if (previous.isNotEmpty) {
        state = AsyncData(previous);
      } else {
        state = AsyncError(e, st);
      }
    }
  }

  Future<void> loadMore() async {
    final pagination = ref.read(notesPaginationProvider);
    if (pagination.isLoadingMore || !pagination.hasMore) return;

    final current = state.asData?.value ?? const <NoteModel>[];
    ref.read(notesPaginationProvider.notifier).update(isLoadingMore: true);

    try {
      final nextPage = await ref.read(notesRepositoryProvider).fetchNotes(
            offset: current.length,
            limit: NotesRepository.defaultPageSize,
          );
      final existingIds = current.map((n) => n.id).toSet();
      final merged = [
        ...current,
        ...nextPage.where((n) => !existingIds.contains(n.id)),
      ];
      state = AsyncData(merged);
      ref.read(notesPaginationProvider.notifier).update(
            hasMore: nextPage.length >= NotesRepository.defaultPageSize,
            isLoadingMore: false,
          );
    } catch (_) {
      ref.read(notesPaginationProvider.notifier).update(isLoadingMore: false);
    }
  }

  Future<void> deleteNote(NoteModel note) async {
    final previous = state.asData?.value ?? const <NoteModel>[];
    state = AsyncData(previous.where((n) => n.id != note.id).toList());
    try {
      await ref.read(notesRepositoryProvider).deleteNote(note);
    } catch (e) {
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
