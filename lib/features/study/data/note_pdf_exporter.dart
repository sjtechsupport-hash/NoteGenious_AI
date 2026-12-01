import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../domain/study_models.dart';

class PdfFontBundle {
  const PdfFontBundle({
    required this.base,
    required this.bold,
    required this.fallback,
  });

  final pw.Font base;
  final pw.Font bold;
  final List<pw.Font> fallback;
}

/// Generates multilingual-safe study pack PDFs with bundled NotoSans &
/// NotoSansDevanagari fonts so English, accented Latin, and Hindi/Marathi
/// Devanagari text render cleanly without `MissingGlyphException`.
abstract final class NotePdfExporter {
  static PdfFontBundle? _cachedFonts;

  static Future<PdfFontBundle?> _loadFonts() async {
    if (_cachedFonts != null) return _cachedFonts;
    try {
      final regularBytes =
          await rootBundle.load('assets/fonts/NotoSans-Regular.ttf');
      final boldBytes =
          await rootBundle.load('assets/fonts/NotoSans-Bold.ttf');
      final devanagariBytes =
          await rootBundle.load('assets/fonts/NotoSansDevanagari-Regular.ttf');
      _cachedFonts = PdfFontBundle(
        base: pw.Font.ttf(regularBytes),
        bold: pw.Font.ttf(boldBytes),
        fallback: [pw.Font.ttf(devanagariBytes)],
      );
      return _cachedFonts;
    } catch (e, st) {
      debugPrint('NotePdfExporter._loadFonts failed: $e\n$st');
      return null;
    }
  }

  /// Preserves Latin, accented European Latin, Greek/Cyrillic, Devanagari
  /// (`0x0900..0x097F`), and standard punctuation/math operators while stripping
  /// control characters (`\u0000-\u001F` except `\n`/`\t`), zero-width joiners,
  /// and supplementary/emoji codepoints unsupported by bundled TTFs.
  static String sanitizeForPdf(String input, {bool asciiOnly = false}) {
    if (input.isEmpty) return '';
    final normalized = input
        .replaceAll('\r\n', '\n')
        .replaceAll('→', '->')
        .replaceAll('⇒', '=>')
        .replaceAll('←', '<-')
        .replaceAll('≥', '>=')
        .replaceAll('≤', '<=')
        .replaceAll('≠', '!=')
        .replaceAll('≈', '~=')
        .replaceAll('×', 'x')
        .replaceAll('÷', '/')
        .replaceAll('•', '*')
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('‘', "'")
        .replaceAll('’', "'")
        .replaceAll('…', '...');

    final buffer = StringBuffer();
    for (final rune in normalized.runes) {
      if (rune == 0x0A || rune == 0x09) {
        buffer.writeCharCode(rune);
        continue;
      }
      if (asciiOnly) {
        if (rune >= 0x20 && rune <= 0x7E) {
          buffer.writeCharCode(rune);
        } else {
          buffer.write(' ');
        }
        continue;
      }

      // Preserve Basic Latin, Latin-1/Extended, Greek, Cyrillic, Devanagari,
      // and common punctuation/currency/math symbols supported by NotoSans.
      final isSupportedScript =
          (rune >= 0x0020 && rune <= 0x052F) || // Latin, Extended, Greek, Cyrillic
          (rune >= 0x0900 && rune <= 0x097F) || // Devanagari (Hindi, Marathi)
          (rune >= 0x2000 && rune <= 0x206F && rune != 0x200D) || // Punctuation (excluding ZWJ)
          (rune >= 0x20A0 && rune <= 0x20CF) || // Currency (₹, €, etc.)
          (rune >= 0x2190 && rune <= 0x22FF); // Arrows & Math operators

      if (isSupportedScript) {
        buffer.writeCharCode(rune);
      } else {
        buffer.write(' ');
      }
    }

    return buffer
        .toString()
        .replaceAll(RegExp(r' {2,}'), ' ')
        .trim();
  }

  static String _stripMarkdownNoise(String md, {required bool asciiOnly}) {
    return sanitizeForPdf(
      md
          .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
          .replaceAll('**', '')
          .replaceAll('__', '')
          .replaceAll('`', ''),
      asciiOnly: asciiOnly,
    );
  }

  /// Builds PDF bytes (`%PDF-...`) for the given [view].
  static Future<Uint8List> buildPdfBytes(ResolvedStudyView view) async {
    final fonts = await _loadFonts();
    final asciiOnly = fonts == null;
    final doc = pw.Document(
      theme: fonts != null
          ? pw.ThemeData.withFont(
              base: fonts.base,
              bold: fonts.bold,
              fontFallback: fonts.fallback,
            )
          : null,
    );

    final dateStr =
        DateFormat.yMMMd().format(view.note.createdAt.toLocal());
    final langLabel = view.activeLangCode ?? view.note.targetLanguage;
    final title = sanitizeForPdf(view.title, asciiOnly: asciiOnly);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (context) {
          final widgets = <pw.Widget>[
            pw.Text(
              title.isEmpty ? 'NoteGenius AI Study Pack' : title,
              style: pw.TextStyle(
                fontSize: 20,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.SizedBox(height: 6),
            pw.Text(
              sanitizeForPdf(
                'Source: ${view.note.sourceType.label} | Date: $dateStr | Language: $langLabel',
                asciiOnly: asciiOnly,
              ),
              style: const pw.TextStyle(
                fontSize: 10,
                color: PdfColors.grey700,
              ),
            ),
            pw.Divider(height: 20),
          ];

          if (view.summaryMarkdown.trim().isNotEmpty) {
            widgets.addAll([
              _sectionHeader('Executive Summary'),
              pw.Text(
                _stripMarkdownNoise(view.summaryMarkdown, asciiOnly: asciiOnly),
                style: const pw.TextStyle(fontSize: 11, lineSpacing: 3),
              ),
              pw.SizedBox(height: 14),
            ]);
          }

          if (view.keyTakeaways.isNotEmpty) {
            widgets.add(_sectionHeader('Key Takeaways'));
            for (final t in view.keyTakeaways) {
              final clean = sanitizeForPdf(t, asciiOnly: asciiOnly);
              if (clean.isEmpty) continue;
              widgets.add(
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 4),
                  child: pw.Bullet(
                    text: clean,
                    style: const pw.TextStyle(fontSize: 11),
                  ),
                ),
              );
            }
            widgets.add(pw.SizedBox(height: 12));
          }

          if (view.actionItems.isNotEmpty) {
            widgets.add(_sectionHeader('Action Items'));
            for (final item in view.actionItems) {
              final box = item.completed ? '[x]' : '[ ]';
              final extra = [
                if (item.assignee != null && item.assignee!.isNotEmpty)
                  'Assignee: ${item.assignee}',
                if (item.dueDate != null && item.dueDate!.isNotEmpty)
                  'Due: ${item.dueDate}',
              ].join(' | ');
              final line = sanitizeForPdf(
                '$box ${item.text}${extra.isNotEmpty ? ' ($extra)' : ''}',
                asciiOnly: asciiOnly,
              );
              widgets.add(
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 4),
                  child: pw.Text(line, style: const pw.TextStyle(fontSize: 11)),
                ),
              );
            }
            widgets.add(pw.SizedBox(height: 12));
          }

          if ((view.cheatSheetMarkdown ?? '').trim().isNotEmpty) {
            widgets.addAll([
              _sectionHeader('Exam Cheat Sheet'),
              pw.Text(
                _stripMarkdownNoise(
                  view.cheatSheetMarkdown!,
                  asciiOnly: asciiOnly,
                ),
                style: const pw.TextStyle(fontSize: 11, lineSpacing: 3),
              ),
              pw.SizedBox(height: 12),
            ]);
          }

          if (view.flashcards.isNotEmpty) {
            widgets.add(_sectionHeader('Flashcards'));
            for (var i = 0; i < view.flashcards.length; i++) {
              final c = view.flashcards[i];
              widgets.add(
                pw.Container(
                  margin: const pw.EdgeInsets.only(bottom: 8),
                  padding: const pw.EdgeInsets.all(8),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey300),
                    borderRadius: pw.BorderRadius.circular(4),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        sanitizeForPdf(
                          'Q${i + 1}: ${c.front}',
                          asciiOnly: asciiOnly,
                        ),
                        style: pw.TextStyle(
                          fontSize: 10.5,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        sanitizeForPdf(
                          'A: ${c.back}',
                          asciiOnly: asciiOnly,
                        ),
                        style: const pw.TextStyle(fontSize: 10.5),
                      ),
                    ],
                  ),
                ),
              );
            }
            widgets.add(pw.SizedBox(height: 10));
          }

          if (view.quizQuestions.isNotEmpty) {
            widgets.add(_sectionHeader('Practice Quiz'));
            for (var i = 0; i < view.quizQuestions.length; i++) {
              final q = view.quizQuestions[i];
              widgets.add(
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 8),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        sanitizeForPdf(
                          '${i + 1}. ${q.question}',
                          asciiOnly: asciiOnly,
                        ),
                        style: pw.TextStyle(
                          fontSize: 11,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      for (var optIdx = 0;
                          optIdx < q.options.length;
                          optIdx++)
                        pw.Padding(
                          padding: const pw.EdgeInsets.only(left: 12, top: 2),
                          child: pw.Text(
                            sanitizeForPdf(
                              '${String.fromCharCode(65 + optIdx)}) ${q.options[optIdx]}',
                              asciiOnly: asciiOnly,
                            ),
                            style: const pw.TextStyle(fontSize: 10),
                          ),
                        ),
                      if (q.options.isNotEmpty)
                        pw.Padding(
                          padding: const pw.EdgeInsets.only(left: 12, top: 3),
                          child: pw.Text(
                            sanitizeForPdf(
                              'Answer: ${String.fromCharCode(65 + q.correctOptionIndex)} - ${q.explanation}',
                              asciiOnly: asciiOnly,
                            ),
                            style: const pw.TextStyle(
                              fontSize: 9.5,
                              color: PdfColors.grey700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            }
          }

          return widgets;
        },
      ),
    );

    return doc.save();
  }

  static pw.Widget _sectionHeader(String title) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 6),
      child: pw.Text(
        title,
        style: pw.TextStyle(
          fontSize: 14,
          fontWeight: pw.FontWeight.bold,
          color: PdfColors.indigo,
        ),
      ),
    );
  }

  static Future<void> exportAndShare(ResolvedStudyView view) async {
    final bytes = await buildPdfBytes(view);
    final dir = await getTemporaryDirectory();
    final safeName = view.title
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    final fileName =
        '${safeName.isEmpty ? 'NoteGenius_Study_Pack' : safeName}.pdf';
    final file = File(p.join(dir.path, fileName));
    await file.writeAsBytes(bytes, flush: true);

    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/pdf')],
          subject: view.title,
        ),
      );
    } finally {
      Future<void>.delayed(const Duration(seconds: 30), () async {
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {}
      });
    }
  }
}
