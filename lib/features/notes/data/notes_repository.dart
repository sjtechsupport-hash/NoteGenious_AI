import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/hive_cache_service.dart';
import '../../../core/services/supabase_client_provider.dart';
import '../domain/note_model.dart';

/// Manages reading, offline Hive caching (`notes_box`), and deleting notes.
class NotesRepository {
  NotesRepository({required this.supabase});

  static const int defaultPageSize = 50;
  static const int maxCachedNotes = 50;

  final SupabaseClient supabase;

  /// Reads cached notes sorted newest-first from Hive `notes_box`.
  List<NoteModel> readCachedNotes() {
    try {
      final raw = HiveCacheService.notesBox.get(AppConstants.cachedNotesListKey);
      if (raw is! List) return const [];
      final notes = raw
          .whereType<Map>()
          .map((e) => NoteModel.fromJson(Map<String, dynamic>.from(e)))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return notes;
    } catch (e) {
      debugPrint('[NotesRepository] Failed reading cached notes: $e');
      return const [];
    }
  }

  Future<void> writeCachedNotes(List<NoteModel> notes) async {
    try {
      final bounded = notes.take(maxCachedNotes).toList();
      await HiveCacheService.notesBox.put(
        AppConstants.cachedNotesListKey,
        bounded.map((n) => n.toJson()).toList(),
      );
    } catch (e) {
      debugPrint('[NotesRepository] Failed writing cached notes: $e');
    }
  }

  /// Fetches a bounded page of user notes ordered by `created_at DESC` and
  /// updates the offline cache when loading the first page (`offset == 0`).
  Future<List<NoteModel>> fetchNotes({
    int offset = 0,
    int limit = defaultPageSize,
  }) async {
    final user = supabase.auth.currentUser;
    if (user == null) return const [];

    final safeOffset = offset < 0 ? 0 : offset;
    final safeLimit = limit <= 0 ? defaultPageSize : limit;

    final rows = await supabase
        .from('notes')
        .select()
        .eq('user_id', user.id)
        .order('created_at', ascending: false)
        .range(safeOffset, safeOffset + safeLimit - 1);

    final notes = (rows as List<dynamic>)
        .whereType<Map>()
        .map((e) => NoteModel.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    if (safeOffset == 0) {
      await writeCachedNotes(notes);
    }
    return notes;
  }

  /// Deletes a note from `public.notes`, removes private storage media,
  /// wipes per-note chat history in `chat_history_box`, and updates `notes_box`.
  Future<void> deleteNote(NoteModel note) async {
    await supabase
        .from('notes')
        .delete()
        .eq('id', note.id)
        .eq('user_id', note.userId);

    final bucket = note.storageBucket;
    final path = note.storageObjectPath;
    if (bucket != null && path != null && path.isNotEmpty) {
      try {
        await supabase.storage.from(bucket).remove([path]);
      } catch (e) {
        debugPrint('[NotesRepository] Storage cleanup warning ($bucket/$path): $e');
      }
    }

    try {
      await HiveCacheService.chatHistoryBox.delete(note.id);
    } catch (_) {}

    final cached = readCachedNotes().where((n) => n.id != note.id).toList();
    await writeCachedNotes(cached);
  }

  /// Updates ONLY the `title` column on `public.notes` (never touches `translations`,
  /// which is protected by `trg_protect_notes_translations`).
  Future<NoteModel> renameNoteTitle(NoteModel note, String newTitle) async {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return note;

    await supabase
        .from('notes')
        .update(<String, dynamic>{'title': trimmed})
        .eq('id', note.id)
        .eq('user_id', note.userId);

    final updated = note.copyWith(title: trimmed);
    await upsertCachedNote(updated);
    return updated;
  }

  /// Persists action item completion state via `action_items` column only.
  Future<NoteModel> updateActionItems(
    NoteModel note,
    List<ActionItemModel> updatedItems,
  ) async {
    await supabase
        .from('notes')
        .update(<String, dynamic>{
          'action_items': updatedItems.map((e) => e.toJson()).toList(),
        })
        .eq('id', note.id)
        .eq('user_id', note.userId);

    final updated = note.copyWith(actionItems: updatedItems);
    await upsertCachedNote(updated);
    return updated;
  }

  Future<void> upsertCachedNote(NoteModel note) async {
    final cached = readCachedNotes().toList();
    final idx = cached.indexWhere((n) => n.id == note.id);
    if (idx >= 0) {
      cached[idx] = note;
    } else {
      cached.insert(0, note);
    }
    await writeCachedNotes(cached);
  }
}

final notesRepositoryProvider = Provider<NotesRepository>((ref) {
  return NotesRepository(supabase: ref.watch(supabaseClientProvider));
});
