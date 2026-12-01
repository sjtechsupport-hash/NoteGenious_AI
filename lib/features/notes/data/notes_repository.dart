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
      await HiveCacheService.notesBox.put(
        AppConstants.cachedNotesListKey,
        notes.map((n) => n.toJson()).toList(),
      );
    } catch (e) {
      debugPrint('[NotesRepository] Failed writing cached notes: $e');
    }
  }

  /// Fetches user's notes ordered by `created_at DESC` and updates offline cache.
  Future<List<NoteModel>> fetchNotes() async {
    final user = supabase.auth.currentUser;
    if (user == null) return const [];

    final rows = await supabase
        .from('notes')
        .select()
        .eq('user_id', user.id)
        .order('created_at', ascending: false);

    final notes = (rows as List<dynamic>)
        .whereType<Map>()
        .map((e) => NoteModel.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    await writeCachedNotes(notes);
    return notes;
  }

  /// Deletes a note from `public.notes` and cleans up its private storage
  /// object (if any), then updates the local Hive cache.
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

    final cached = readCachedNotes().where((n) => n.id != note.id).toList();
    await writeCachedNotes(cached);
  }
}

final notesRepositoryProvider = Provider<NotesRepository>((ref) {
  return NotesRepository(supabase: ref.watch(supabaseClientProvider));
});
