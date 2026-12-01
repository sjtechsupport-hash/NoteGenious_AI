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
/// NotoSansDevanagari fonts and structured Markdown widget rendering.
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

      final isSupportedScript =
          (rune >= 0x0020 && rune <= 0x052F) ||
          (rune >= 0x0900 && rune <= 0x097F) ||
          (rune >= 0x2000 && rune <= 0x206F && rune != 0x200D) ||
          (rune >= 0x20A0 && rune <= 0x20CF) ||
          (rune >= 0x2190 && rune <= 0x22FF);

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

  /// Parses inline Markdown (`**bold**`, `*italic*`, `` `code` ``) into styled
  /// `pw.TextSpan`s so raw syntax never leaks into exported PDFs.
  static List<pw.TextSpan> parseInlineSpans(
    String rawText, {
    required pw.TextStyle baseStyle,
    required bool asciiOnly,
  }) {
    final text = sanitizeForPdf(rawText, asciiOnly: asciiOnly);
    if (text.isEmpty) return const [];

    final tokenRegex = RegExp(
      r'(\*\*(.+?)\*\*|__(.+?)__|`([^`]+?)`|\*([^*]+?)\*)',
    );
    final spans = <pw.TextSpan>[];
    var cursor = 0;

    for (final match in tokenRegex.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(
          pw.TextSpan(
            text: text.substring(cursor, match.start),
            style: baseStyle,
          ),
        );
      }

      final boldGroup = match.group(2) ?? match.group(3);
      final codeGroup = match.group(4);
      final italicGroup = match.group(5);

      if (boldGroup != null) {
        spans.add(
          pw.TextSpan(
            text: boldGroup,
            style: baseStyle.copyWith(fontWeight: pw.FontWeight.bold),
          ),
        );
      } else if (codeGroup != null) {
        spans.add(
          pw.TextSpan(
            text: codeGroup,
            style: baseStyle.copyWith(
              color: PdfColors.indigo800,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        );
      } else if (italicGroup != null) {
        spans.add(
          pw.TextSpan(
            text: italicGroup,
            style: baseStyle.copyWith(fontStyle: pw.FontStyle.italic),
          ),
        );
      }
      cursor = match.end;
    }

    if (cursor < text.length) {
      spans.add(
        pw.TextSpan(
          text: text.substring(cursor),
          style: baseStyle,
        ),
      );
    }

    if (spans.isEmpty) {
      spans.add(pw.TextSpan(text: text, style: baseStyle));
    }
    return spans;
  }

  /// Converts block-level Markdown into page-breakable `pw.Widget`s.
  static List<pw.Widget> buildMarkdownWidgets(
    String markdown, {
    required bool asciiOnly,
  }) {
    final lines = markdown.replaceAll('\r\n', '\n').split('\n');
    final widgets = <pw.Widget>[];
    const bodyStyle = pw.TextStyle(fontSize: 10.5, lineSpacing: 3);

    var i = 0;
    while (i < lines.length) {
      final line = lines[i].trimRight();
      final trimmed = line.trim();

      if (trimmed.isEmpty) {
        i++;
        continue;
      }

      // Fenced code blocks
      if (trimmed.startsWith('```')) {
        i++;
        final codeLines = <String>[];
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          codeLines.add(sanitizeForPdf(lines[i], asciiOnly: asciiOnly));
          i++;
        }
        if (i < lines.length) i++;
        if (codeLines.isNotEmpty) {
          for (var c = 0; c < codeLines.length; c += 20) {
            final chunk = codeLines
                .sublist(c, (c + 20).clamp(0, codeLines.length))
                .join('\n');
            widgets.add(
              pw.Container(
                width: double.infinity,
                margin: const pw.EdgeInsets.only(bottom: 6),
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  color: PdfColors.grey100,
                  borderRadius: pw.BorderRadius.circular(4),
                  border: pw.Border.all(color: PdfColors.grey300, width: 0.6),
                ),
                child: pw.Text(
                  chunk,
                  style: const pw.TextStyle(
                    fontSize: 9.5,
                    color: PdfColors.grey900,
                  ),
                ),
              ),
            );
          }
        }
        continue;
      }

      // Markdown tables
      if (trimmed.startsWith('|') &&
          trimmed.endsWith('|') &&
          i + 1 < lines.length &&
          RegExp(r'^\|[\s:|-]+\|$').hasMatch(lines[i + 1].trim())) {
        final headers = _splitTableRow(trimmed, asciiOnly: asciiOnly);
        i += 2;
        final rows = <List<String>>[];
        while (i < lines.length &&
            lines[i].trim().startsWith('|') &&
            lines[i].trim().endsWith('|')) {
          final row = _splitTableRow(lines[i].trim(), asciiOnly: asciiOnly);
          while (row.length < headers.length) {
            row.add('');
          }
          rows.add(row.take(headers.length).toList());
          i++;
        }
        widgets.add(
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 8),
            child: pw.TableHelper.fromTextArray(
              headers: headers,
              data: rows,
              headerStyle: pw.TextStyle(
                fontSize: 9.5,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.indigo900,
              ),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.indigo50,
              ),
              cellStyle: const pw.TextStyle(fontSize: 9.5),
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 4,
              ),
            ),
          ),
        );
        continue;
      }

      // Headings (#, ##, ###)
      final headingMatch = RegExp(r'^(#{1,4})\s+(.*)$').firstMatch(trimmed);
      if (headingMatch != null) {
        final level = headingMatch.group(1)!.length;
        final headingText = headingMatch.group(2)!;
        final fontSize = level == 1
            ? 14.0
            : level == 2
                ? 12.5
                : 11.2;
        widgets.add(
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 6, bottom: 4),
            child: pw.RichText(
              text: pw.TextSpan(
                children: parseInlineSpans(
                  headingText,
                  baseStyle: pw.TextStyle(
                    fontSize: fontSize,
                    fontWeight: pw.FontWeight.bold,
                    color: level <= 2 ? PdfColors.indigo800 : PdfColors.grey900,
                  ),
                  asciiOnly: asciiOnly,
                ),
              ),
            ),
          ),
        );
        i++;
        continue;
      }

      // Unordered bullets (- , * , • )
      final bulletMatch = RegExp(r'^[-*•]\s+(.*)$').firstMatch(trimmed);
      if (bulletMatch != null) {
        widgets.add(
          pw.Padding(
            padding: const pw.EdgeInsets.only(left: 8, bottom: 3),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  '* ',
                  style: pw.TextStyle(
                    fontSize: 10.5,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.indigo700,
                  ),
                ),
                pw.Expanded(
                  child: pw.RichText(
                    text: pw.TextSpan(
                      children: parseInlineSpans(
                        bulletMatch.group(1)!,
                        baseStyle: bodyStyle,
                        asciiOnly: asciiOnly,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        i++;
        continue;
      }

      // Ordered lists (1. , 2. )
      final orderedMatch =
          RegExp(r'^(\d+\.)\s+(.*)$').firstMatch(trimmed);
      if (orderedMatch != null) {
        widgets.add(
          pw.Padding(
            padding: const pw.EdgeInsets.only(left: 8, bottom: 3),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  '${orderedMatch.group(1)} ',
                  style: pw.TextStyle(
                    fontSize: 10.5,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.indigo700,
                  ),
                ),
                pw.Expanded(
                  child: pw.RichText(
                    text: pw.TextSpan(
                      children: parseInlineSpans(
                        orderedMatch.group(2)!,
                        baseStyle: bodyStyle,
                        asciiOnly: asciiOnly,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        i++;
        continue;
      }

      // Standard paragraph (split if ultra-long so MultiPage never overflows)
      final para = sanitizeForPdf(trimmed, asciiOnly: asciiOnly);
      if (para.isNotEmpty) {
        for (final chunk in _chunkText(para, maxChars: 1400)) {
          widgets.add(
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 5),
              child: pw.RichText(
                text: pw.TextSpan(
                  children: parseInlineSpans(
                    chunk,
                    baseStyle: bodyStyle,
                    asciiOnly: asciiOnly,
                  ),
                ),
              ),
            ),
          );
        }
      }
      i++;
    }

    return widgets;
  }

  static List<String> _splitTableRow(String row, {required bool asciiOnly}) {
    final inner = row.substring(1, row.length - 1);
    return inner
        .split('|')
        .map((c) => sanitizeForPdf(c.trim(), asciiOnly: asciiOnly))
        .toList();
  }

  static List<String> _chunkText(String text, {required int maxChars}) {
    if (text.length <= maxChars) return [text];
    final chunks = <String>[];
    var start = 0;
    while (start < text.length) {
      var end = (start + maxChars).clamp(0, text.length);
      if (end < text.length) {
        final spaceIdx = text.lastIndexOf(' ', end);
        if (spaceIdx > start + (maxChars ~/ 2)) {
          end = spaceIdx;
        }
      }
      chunks.add(text.substring(start, end).trim());
      start = end;
    }
    return chunks.where((c) => c.isNotEmpty).toList();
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
              italic: fonts.base,
              boldItalic: fonts.bold,
              fontFallback: fonts.fallback,
            )
          : null,
    );

    final dateStr =
        DateFormat.yMMMd().format(view.note.createdAt.toLocal());
    final langLabel = view.activeLangCode ?? view.note.targetLanguage;
    final title = sanitizeForPdf(view.title, asciiOnly: asciiOnly);
    final displayTitle =
        title.isEmpty ? 'NoteGenius AI Study Pack' : title;

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(32, 34, 32, 34),
        header: (context) {
          if (context.pageNumber == 1) return pw.SizedBox();
          return pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 10),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'NoteGenius AI',
                  style: pw.TextStyle(
                    fontSize: 8.5,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.indigo600,
                  ),
                ),
                pw.Text(
                  displayTitle,
                  style: const pw.TextStyle(
                    fontSize: 8.5,
                    color: PdfColors.grey600,
                  ),
                ),
              ],
            ),
          );
        },
        footer: (context) => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 10),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'Generated by NoteGenius AI',
                style: const pw.TextStyle(
                  fontSize: 8.5,
                  color: PdfColors.grey600,
                ),
              ),
              pw.Text(
                'Page ${context.pageNumber} of ${context.pagesCount}',
                style: const pw.TextStyle(
                  fontSize: 8.5,
                  color: PdfColors.grey600,
                ),
              ),
            ],
          ),
        ),
        build: (context) {
          final widgets = <pw.Widget>[
            pw.Container(
              padding: const pw.EdgeInsets.all(14),
              decoration: pw.BoxDecoration(
                color: PdfColors.indigo50,
                borderRadius: pw.BorderRadius.circular(8),
                border: pw.Border.all(color: PdfColors.indigo200, width: 0.8),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'NOTEGENIUS AI STUDY PACK',
                    style: pw.TextStyle(
                      fontSize: 8.5,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.indigo700,
                      letterSpacing: 0.8,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    displayTitle,
                    style: pw.TextStyle(
                      fontSize: 18,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.grey900,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    sanitizeForPdf(
                      'Source: ${view.note.sourceType.label} | Date: $dateStr | Language: $langLabel',
                      asciiOnly: asciiOnly,
                    ),
                    style: const pw.TextStyle(
                      fontSize: 9.5,
                      color: PdfColors.grey700,
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 14),
          ];

          if (view.summaryMarkdown.trim().isNotEmpty) {
            widgets.add(_sectionHeader('Executive Summary'));
            widgets.addAll(
              buildMarkdownWidgets(view.summaryMarkdown, asciiOnly: asciiOnly),
            );
            widgets.add(pw.SizedBox(height: 12));
          }

          if (view.keyTakeaways.isNotEmpty) {
            widgets.add(_sectionHeader('Key Takeaways'));
            for (final t in view.keyTakeaways) {
              final clean = t.trim();
              if (clean.isEmpty) continue;
              widgets.add(
                pw.Container(
                  margin: const pw.EdgeInsets.only(bottom: 5),
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.grey50,
                    borderRadius: pw.BorderRadius.circular(4),
                    border: pw.Border.all(color: PdfColors.grey300, width: 0.6),
                  ),
                  child: pw.RichText(
                    text: pw.TextSpan(
                      children: parseInlineSpans(
                        clean,
                        baseStyle: const pw.TextStyle(fontSize: 10.5),
                        asciiOnly: asciiOnly,
                      ),
                    ),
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
              final line =
                  '$box ${item.text}${extra.isNotEmpty ? ' ($extra)' : ''}';
              widgets.add(
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 4),
                  child: pw.RichText(
                    text: pw.TextSpan(
                      children: parseInlineSpans(
                        line,
                        baseStyle: const pw.TextStyle(fontSize: 10.5),
                        asciiOnly: asciiOnly,
                      ),
                    ),
                  ),
                ),
              );
            }
            widgets.add(pw.SizedBox(height: 12));
          }

          if ((view.cheatSheetMarkdown ?? '').trim().isNotEmpty) {
            widgets.add(_sectionHeader('Exam Cheat Sheet'));
            widgets.addAll(
              buildMarkdownWidgets(
                view.cheatSheetMarkdown!,
                asciiOnly: asciiOnly,
              ),
            );
            widgets.add(pw.SizedBox(height: 12));
          }

          if (view.flashcards.isNotEmpty) {
            widgets.add(_sectionHeader('Flashcards'));
            for (var i = 0; i < view.flashcards.length; i++) {
              final c = view.flashcards[i];
              widgets.add(
                pw.Container(
                  margin: const pw.EdgeInsets.only(bottom: 7),
                  padding: const pw.EdgeInsets.all(9),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey300, width: 0.7),
                    borderRadius: pw.BorderRadius.circular(5),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.RichText(
                        text: pw.TextSpan(
                          children: parseInlineSpans(
                            'Q${i + 1}: ${c.front}',
                            baseStyle: pw.TextStyle(
                              fontSize: 10.5,
                              fontWeight: pw.FontWeight.bold,
                            ),
                            asciiOnly: asciiOnly,
                          ),
                        ),
                      ),
                      pw.SizedBox(height: 3),
                      pw.RichText(
                        text: pw.TextSpan(
                          children: parseInlineSpans(
                            'A: ${c.back}',
                            baseStyle: const pw.TextStyle(fontSize: 10),
                            asciiOnly: asciiOnly,
                          ),
                        ),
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
                pw.Container(
                  margin: const pw.EdgeInsets.only(bottom: 8),
                  padding: const pw.EdgeInsets.all(9),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey300, width: 0.7),
                    borderRadius: pw.BorderRadius.circular(5),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.RichText(
                        text: pw.TextSpan(
                          children: parseInlineSpans(
                            '${i + 1}. ${q.question}',
                            baseStyle: pw.TextStyle(
                              fontSize: 10.5,
                              fontWeight: pw.FontWeight.bold,
                            ),
                            asciiOnly: asciiOnly,
                          ),
                        ),
                      ),
                      for (var optIdx = 0;
                          optIdx < q.options.length;
                          optIdx++)
                        pw.Padding(
                          padding: const pw.EdgeInsets.only(left: 10, top: 2),
                          child: pw.RichText(
                            text: pw.TextSpan(
                              children: parseInlineSpans(
                                '${String.fromCharCode(65 + optIdx)}) ${q.options[optIdx]}',
                                baseStyle: const pw.TextStyle(fontSize: 10),
                                asciiOnly: asciiOnly,
                              ),
                            ),
                          ),
                        ),
                      if (q.options.isNotEmpty)
                        pw.Padding(
                          padding: const pw.EdgeInsets.only(left: 10, top: 4),
                          child: pw.RichText(
                            text: pw.TextSpan(
                              children: parseInlineSpans(
                                'Answer: ${String.fromCharCode(65 + q.correctOptionIndex)} - ${q.explanation}',
                                baseStyle: const pw.TextStyle(
                                  fontSize: 9.5,
                                  color: PdfColors.grey700,
                                ),
                                asciiOnly: asciiOnly,
                              ),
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
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(
              fontSize: 13.5,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.indigo800,
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Divider(color: PdfColors.indigo100, height: 4),
        ],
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
