import 'dart:io';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../domain/study_models.dart';

/// Generates study pack PDFs safely without throwing `MissingGlyphException`
/// on Unicode/emoji/non-Latin characters when using built-in PDF fonts.
abstract final class NotePdfExporter {
  /// Normalizes common typographic/math symbols and strips unsupported
  /// non-Latin-1 glyphs (such as emojis or unsupported scripts) so the PDF
  /// Helvetica font never throws a `MissingGlyphException`.
  static String sanitizeForPdf(String input) {
    if (input.isEmpty) return '';
    var text = input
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
        .replaceAll('…', '...')
        .replaceAll('²', '^2')
        .replaceAll('³', '^3');

    final buffer = StringBuffer();
    for (final rune in text.runes) {
      // Restrict to printable ASCII + newline/tab so built-in Helvetica never logs Unicode warnings
      if (rune == 0x0A || rune == 0x09 || (rune >= 0x20 && rune <= 0x7E)) {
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

  static String _stripMarkdownNoise(String md) {
    return sanitizeForPdf(
      md
          .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
          .replaceAll('**', '')
          .replaceAll('__', '')
          .replaceAll('`', ''),
    );
  }

  /// Builds PDF bytes (`%PDF-...`) for the given [view].
  static Future<Uint8List> buildPdfBytes(ResolvedStudyView view) async {
    final doc = pw.Document();
    final dateStr =
        DateFormat.yMMMd().format(view.note.createdAt.toLocal());
    final langLabel = view.activeLangCode ?? view.note.targetLanguage;
    final title = sanitizeForPdf(view.title);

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
                _stripMarkdownNoise(view.summaryMarkdown),
                style: const pw.TextStyle(fontSize: 11, lineSpacing: 3),
              ),
              pw.SizedBox(height: 14),
            ]);
          }

          if (view.keyTakeaways.isNotEmpty) {
            widgets.add(_sectionHeader('Key Takeaways'));
            for (final t in view.keyTakeaways) {
              final clean = sanitizeForPdf(t);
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
                _stripMarkdownNoise(view.cheatSheetMarkdown!),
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
                        sanitizeForPdf('Q${i + 1}: ${c.front}'),
                        style: pw.TextStyle(
                          fontSize: 10.5,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        sanitizeForPdf('A: ${c.back}'),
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
                        sanitizeForPdf('${i + 1}. ${q.question}'),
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
