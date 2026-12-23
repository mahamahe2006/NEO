import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/neo_colors.dart';

/// Lightweight Gemini-style Markdown renderer for NEO AI assistant replies.
/// Supports bold headings, bullet/numbered lists, inline formatting (`**bold**`,
/// `*italic*`, `` `code` ``), Markdown tables, and fenced code blocks with a copy button.
class NeoMarkdownText extends StatelessWidget {
  const NeoMarkdownText({
    super.key,
    required this.data,
    this.baseStyle,
  });

  final String data;
  final TextStyle? baseStyle;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final TextStyle effectiveBase = (baseStyle ??
            textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurface,
              height: 1.48,
            )) ??
        TextStyle(color: colorScheme.onSurface, fontSize: 14, height: 1.48);

    final List<_MdBlock> blocks = _parseBlocks(data);
    if (blocks.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (int i = 0; i < blocks.length; i++) ...<Widget>[
          _buildBlock(context, blocks[i], effectiveBase),
          if (i < blocks.length - 1)
            SizedBox(
              height: blocks[i].kind == _MdBlockKind.heading ? 6 : 8,
            ),
        ],
      ],
    );
  }

  Widget _buildBlock(
    BuildContext context,
    _MdBlock block,
    TextStyle effectiveBase,
  ) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accentText = NeoColors.accentTextFor(context);

    switch (block.kind) {
      case _MdBlockKind.heading:
        final double sizeDelta = switch (block.level) {
          1 => 4.5,
          2 => 3.0,
          3 => 1.5,
          _ => 0.5,
        };
        final TextStyle headingStyle = effectiveBase.copyWith(
          fontSize: (effectiveBase.fontSize ?? 14) + sizeDelta,
          fontWeight: FontWeight.w700,
          height: 1.32,
          color: colorScheme.onSurface,
        );
        return SelectableText.rich(
          _buildInlineSpan(
            block.text,
            headingStyle,
            colorScheme: colorScheme,
            isDark: isDark,
          ),
        );

      case _MdBlockKind.bulletList:
      case _MdBlockKind.numberedList:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (int i = 0; i < block.items.length; i++)
              Padding(
                padding: EdgeInsets.only(
                  bottom: i < block.items.length - 1 ? 5 : 0,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SizedBox(
                      width: block.kind == _MdBlockKind.numberedList ? 22 : 16,
                      child: Text(
                        block.kind == _MdBlockKind.numberedList
                            ? '${i + 1}.'
                            : '•',
                        style: effectiveBase.copyWith(
                          fontWeight: FontWeight.w700,
                          color: accentText,
                        ),
                      ),
                    ),
                    Expanded(
                      child: SelectableText.rich(
                        _buildInlineSpan(
                          block.items[i],
                          effectiveBase,
                          colorScheme: colorScheme,
                          isDark: isDark,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );

      case _MdBlockKind.codeBlock:
        return _NeoCodeBlockCard(
          code: block.text,
          language: block.language,
        );

      case _MdBlockKind.table:
        return _NeoMarkdownTable(
          headers: block.tableHeaders,
          rows: block.tableRows,
          baseStyle: effectiveBase,
        );

      case _MdBlockKind.paragraph:
        return SelectableText.rich(
          _buildInlineSpan(
            block.text,
            effectiveBase,
            colorScheme: colorScheme,
            isDark: isDark,
          ),
        );
    }
  }
}

enum _MdBlockKind {
  heading,
  paragraph,
  bulletList,
  numberedList,
  codeBlock,
  table,
}

class _MdBlock {
  const _MdBlock({
    required this.kind,
    this.text = '',
    this.level = 1,
    this.language = '',
    this.items = const <String>[],
    this.tableHeaders = const <String>[],
    this.tableRows = const <List<String>>[],
  });

  final _MdBlockKind kind;
  final String text;
  final int level;
  final String language;
  final List<String> items;
  final List<String> tableHeaders;
  final List<List<String>> tableRows;
}

List<_MdBlock> _parseBlocks(String input) {
  final String normalized = input.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final List<String> lines = normalized.split('\n');
  final List<_MdBlock> blocks = <_MdBlock>[];

  int i = 0;
  while (i < lines.length) {
    final String line = lines[i];
    final String trimmed = line.trim();

    if (trimmed.isEmpty) {
      i++;
      continue;
    }

    // Fenced code block ```lang
    if (trimmed.startsWith('```')) {
      final String lang = trimmed.substring(3).trim();
      final List<String> codeLines = <String>[];
      i++;
      while (i < lines.length && !lines[i].trim().startsWith('```')) {
        codeLines.add(lines[i]);
        i++;
      }
      if (i < lines.length && lines[i].trim().startsWith('```')) {
        i++;
      }
      blocks.add(
        _MdBlock(
          kind: _MdBlockKind.codeBlock,
          language: lang,
          text: codeLines.join('\n'),
        ),
      );
      continue;
    }

    // Headings # .. ####
    final RegExpMatch? headingMatch =
        RegExp(r'^(#{1,4})\s+(.+)$').firstMatch(trimmed);
    if (headingMatch != null) {
      blocks.add(
        _MdBlock(
          kind: _MdBlockKind.heading,
          level: headingMatch.group(1)!.length,
          text: headingMatch.group(2)!.trim(),
        ),
      );
      i++;
      continue;
    }

    // Markdown table: | a | b | followed by | --- | --- |
    if (_looksLikeTableRow(trimmed) &&
        i + 1 < lines.length &&
        _looksLikeTableSeparator(lines[i + 1].trim())) {
      final List<String> headers = _splitTableCells(trimmed);
      i += 2;
      final List<List<String>> rows = <List<String>>[];
      while (i < lines.length && _looksLikeTableRow(lines[i].trim())) {
        rows.add(_splitTableCells(lines[i].trim()));
        i++;
      }
      blocks.add(
        _MdBlock(
          kind: _MdBlockKind.table,
          tableHeaders: headers,
          tableRows: rows,
        ),
      );
      continue;
    }

    // Bullet list
    if (_isBulletLine(trimmed)) {
      final List<String> items = <String>[];
      while (i < lines.length && _isBulletLine(lines[i].trim())) {
        items.add(lines[i].trim().replaceFirst(RegExp(r'^[-*+]\s+'), '').trim());
        i++;
      }
      blocks.add(_MdBlock(kind: _MdBlockKind.bulletList, items: items));
      continue;
    }

    // Numbered list
    if (_isNumberedLine(trimmed)) {
      final List<String> items = <String>[];
      while (i < lines.length && _isNumberedLine(lines[i].trim())) {
        items.add(
          lines[i].trim().replaceFirst(RegExp(r'^\d+[.)]\s+'), '').trim(),
        );
        i++;
      }
      blocks.add(_MdBlock(kind: _MdBlockKind.numberedList, items: items));
      continue;
    }

    // Paragraph (gather contiguous regular lines)
    final List<String> paraLines = <String>[trimmed];
    i++;
    while (i < lines.length) {
      final String nextTrimmed = lines[i].trim();
      if (nextTrimmed.isEmpty ||
          nextTrimmed.startsWith('```') ||
          RegExp(r'^#{1,4}\s+').hasMatch(nextTrimmed) ||
          _isBulletLine(nextTrimmed) ||
          _isNumberedLine(nextTrimmed) ||
          (_looksLikeTableRow(nextTrimmed) &&
              i + 1 < lines.length &&
              _looksLikeTableSeparator(lines[i + 1].trim()))) {
        break;
      }
      paraLines.add(nextTrimmed);
      i++;
    }
    blocks.add(
      _MdBlock(
        kind: _MdBlockKind.paragraph,
        text: paraLines.join('\n'),
      ),
    );
  }

  return blocks;
}

bool _isBulletLine(String trimmed) => RegExp(r'^[-*+]\s+.+').hasMatch(trimmed);

bool _isNumberedLine(String trimmed) =>
    RegExp(r'^\d+[.)]\s+.+').hasMatch(trimmed);

bool _looksLikeTableRow(String trimmed) =>
    trimmed.contains('|') && trimmed.replaceAll('|', '').trim().isNotEmpty;

bool _looksLikeTableSeparator(String trimmed) =>
    trimmed.contains('|') &&
    RegExp(r'^\|?[\s:\-|\+]+\|?$').hasMatch(trimmed) &&
    trimmed.contains('-');

List<String> _splitTableCells(String row) {
  String cleaned = row.trim();
  if (cleaned.startsWith('|')) {
    cleaned = cleaned.substring(1);
  }
  if (cleaned.endsWith('|')) {
    cleaned = cleaned.substring(0, cleaned.length - 1);
  }
  return cleaned.split('|').map((String c) => c.trim()).toList();
}

TextSpan _buildInlineSpan(
  String text,
  TextStyle baseStyle, {
  required ColorScheme colorScheme,
  required bool isDark,
}) {
  final RegExp tokenRegex = RegExp(r'(\*\*[^*]+\*\*|`[^`]+`|\*[^*\n]+\*)');
  final List<InlineSpan> spans = <InlineSpan>[];
  int lastIndex = 0;

  for (final RegExpMatch match in tokenRegex.allMatches(text)) {
    if (match.start > lastIndex) {
      spans.add(TextSpan(text: text.substring(lastIndex, match.start)));
    }
    final String raw = match.group(0)!;
    if (raw.startsWith('**') && raw.endsWith('**') && raw.length > 4) {
      spans.add(
        TextSpan(
          text: raw.substring(2, raw.length - 2),
          style: baseStyle.copyWith(fontWeight: FontWeight.w700),
        ),
      );
    } else if (raw.startsWith('`') && raw.endsWith('`') && raw.length > 2) {
      spans.add(
        TextSpan(
          text: raw.substring(1, raw.length - 1),
          style: baseStyle.copyWith(
            fontFamily: 'monospace',
            fontSize: (baseStyle.fontSize ?? 14) - 1,
            backgroundColor: isDark
                ? NeoColors.darkSurfaceHigh
                : colorScheme.surfaceContainerHigh,
          ),
        ),
      );
    } else if (raw.startsWith('*') && raw.endsWith('*') && raw.length > 2) {
      spans.add(
        TextSpan(
          text: raw.substring(1, raw.length - 1),
          style: baseStyle.copyWith(fontStyle: FontStyle.italic),
        ),
      );
    } else {
      spans.add(TextSpan(text: raw));
    }
    lastIndex = match.end;
  }

  if (lastIndex < text.length) {
    spans.add(TextSpan(text: text.substring(lastIndex)));
  }

  if (spans.length == 1) {
    final InlineSpan only = spans.first;
    if (only is TextSpan && only.style == null) {
      return TextSpan(text: only.text, style: baseStyle);
    }
  }

  return TextSpan(style: baseStyle, children: spans);
}

class _NeoCodeBlockCard extends StatefulWidget {
  const _NeoCodeBlockCard({
    required this.code,
    required this.language,
  });

  final String code;
  final String language;

  @override
  State<_NeoCodeBlockCard> createState() => _NeoCodeBlockCardState();
}

class _NeoCodeBlockCardState extends State<_NeoCodeBlockCard> {
  bool _copied = false;

  Future<void> _copyCode() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) {
      return;
    }
    setState(() => _copied = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() => _copied = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color containerColor = isDark
        ? NeoColors.darkSurfaceLow
        : colorScheme.surfaceContainerLow;
    final Color headerColor = isDark
        ? NeoColors.darkSurfaceHigh
        : colorScheme.surfaceContainerHigh;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: containerColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: headerColor,
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    widget.language.isEmpty
                        ? 'code'
                        : widget.language.toLowerCase(),
                    style: textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                InkWell(
                  onTap: _copyCode,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          _copied
                              ? Icons.check_rounded
                              : Icons.copy_rounded,
                          size: 14,
                          color: _copied
                              ? NeoColors.accentTextFor(context)
                              : colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _copied ? 'Copied' : 'Copy',
                          style: textTheme.labelSmall?.copyWith(
                            color: _copied
                                ? NeoColors.accentTextFor(context)
                                : colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(12),
            child: SelectableText(
              widget.code,
              style: textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                color: colorScheme.onSurface,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NeoMarkdownTable extends StatelessWidget {
  const _NeoMarkdownTable({
    required this.headers,
    required this.rows,
    required this.baseStyle,
  });

  final List<String> headers;
  final List<List<String>> rows;
  final TextStyle baseStyle;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final int colCount = headers.length;
    if (colCount == 0) {
      return const SizedBox.shrink();
    }

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.75),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          border: TableBorder.symmetric(
            inside: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.45),
            ),
          ),
          children: <TableRow>[
            TableRow(
              decoration: BoxDecoration(
                color: isDark
                    ? NeoColors.darkSurfaceHigh
                    : colorScheme.surfaceContainerHigh,
              ),
              children: <Widget>[
                for (final String h in headers)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: Text(
                      h,
                      style: baseStyle.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
            ),
            for (final List<String> row in rows)
              TableRow(
                children: <Widget>[
                  for (int c = 0; c < colCount; c++)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      child: Text(
                        c < row.length ? row[c] : '',
                        style: baseStyle,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
