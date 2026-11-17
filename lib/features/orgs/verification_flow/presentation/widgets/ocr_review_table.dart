import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/app_typography.dart';

/// How a table column is edited and rendered.
enum OcrColumnKind {
  text,
  email,
  phone,
  date,
  gender,
  nationality,
  photo,
  document,
}

class OcrReviewColumn {
  const OcrReviewColumn({
    required this.key,
    required this.label,
    this.kind = OcrColumnKind.text,
    this.required = false,
    this.width = 150,
    this.isSchemaField = false,
  });

  /// Draft key (`full_name`, `dob`, a schema field name, …).
  final String key;
  final String label;
  final OcrColumnKind kind;
  final bool required;
  final double width;
  final bool isSchemaField;

  bool get isImage =>
      kind == OcrColumnKind.photo || kind == OcrColumnKind.document;
}

/// Spreadsheet-style OCR review grid.
///
/// One row per holder, one column per field. The header row and the first
/// (Full name) column stay pinned while the body scrolls in both directions.
/// Rows are addressed by their stable draft id (`holder-<n>`), never by the
/// on-screen position.
class OcrReviewTable extends StatefulWidget {
  const OcrReviewTable({
    super.key,
    required this.rowIds,
    required this.rows,
    required this.frozenColumn,
    required this.columns,
    required this.displayOf,
    required this.issues,
    required this.rowIssueCounts,
    required this.photoOf,
    required this.documentOf,
    required this.onEditCell,
    required this.onImageTap,
    this.busyRowIds = const <String>{},
    this.maxHeight = 440,
    this.frozenWidth,
  });

  /// Stable id of every draft row (index = draft row).
  final List<String> rowIds;

  /// Draft rows to show, in order (after any search / filter). Callbacks
  /// always receive the draft row, never the on-screen position.
  final List<int> rows;
  final OcrReviewColumn frozenColumn;
  final List<OcrReviewColumn> columns;

  /// Display text for a cell (already formatted, e.g. DOB as DD/MM/YYYY).
  final String Function(int row, String key) displayOf;

  /// Validation messages keyed `'<rowId>:<columnKey>'`.
  final Map<String, String> issues;

  /// Issue count per row id (precomputed so rows never scan [issues]).
  final Map<String, int> rowIssueCounts;
  final Uint8List? Function(int row) photoOf;
  final Uint8List? Function(int row) documentOf;
  final void Function(int row, OcrReviewColumn column) onEditCell;
  final void Function(int row, OcrReviewColumn column) onImageTap;

  /// Rows whose document is being read again.
  final Set<String> busyRowIds;
  final double maxHeight;

  /// Overrides the pinned column's width (narrow screens).
  final double? frozenWidth;

  static const double headerHeight = 46;
  static const double rowHeight = 62;

  @override
  State<OcrReviewTable> createState() => OcrReviewTableState();
}

class OcrReviewTableState extends State<OcrReviewTable> {
  final ScrollController _horizontal = ScrollController();
  final ScrollController _frozenVertical = ScrollController();
  final ScrollController _bodyVertical = ScrollController();
  bool _syncing = false;
  String? _flashKey;
  Timer? _flashTimer;

  static const Color _headerBg = Color(0xFFF1F4FA);
  static const Color _zebraBg = Color(0xFFFAFBFD);
  static const Color _invalidBg = Color(0xFFFFF2F2);

  @override
  void initState() {
    super.initState();
    _frozenVertical.addListener(() => _mirror(_frozenVertical, _bodyVertical));
    _bodyVertical.addListener(() => _mirror(_bodyVertical, _frozenVertical));
  }

  void _mirror(ScrollController from, ScrollController to) {
    if (_syncing || !to.hasClients || !from.hasClients) return;
    if ((to.offset - from.offset).abs() < 0.5) return;
    _syncing = true;
    to.jumpTo(from.offset.clamp(0, to.position.maxScrollExtent));
    _syncing = false;
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    _horizontal.dispose();
    _frozenVertical.dispose();
    _bodyVertical.dispose();
    super.dispose();
  }

  double get _bodyWidth => widget.columns.fold<double>(
    0,
    (double sum, OcrReviewColumn c) => sum + c.width,
  );

  /// Scrolls the grid so the given cell is visible and briefly outlines it.
  Future<void> reveal(String rowId, String columnKey) async {
    final int row = widget.rows.indexOf(widget.rowIds.indexOf(rowId));
    if (row < 0) return;
    setState(() => _flashKey = '$rowId:$columnKey');
    _flashTimer?.cancel();
    _flashTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _flashKey = null);
    });
    final List<Future<void>> moves = <Future<void>>[];
    if (_bodyVertical.hasClients) {
      final double target =
          (row * OcrReviewTable.rowHeight - OcrReviewTable.rowHeight).clamp(
            0,
            _bodyVertical.position.maxScrollExtent,
          );
      moves.add(
        _bodyVertical.animateTo(
          target,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        ),
      );
    }
    if (_horizontal.hasClients && columnKey != widget.frozenColumn.key) {
      double x = 0;
      for (final OcrReviewColumn c in widget.columns) {
        if (c.key == columnKey) break;
        x += c.width;
      }
      final double target = (x - 24).clamp(
        0,
        _horizontal.position.maxScrollExtent,
      );
      moves.add(
        _horizontal.animateTo(
          target,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        ),
      );
    }
    await Future.wait(moves);
  }

  @override
  Widget build(BuildContext context) {
    final int rows = widget.rows.length;
    final double height =
        (OcrReviewTable.headerHeight + rows * OcrReviewTable.rowHeight + 2)
            .clamp(0, widget.maxHeight)
            .toDouble();
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withAlpha(8),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _frozenPane(rows),
          Expanded(child: _bodyPane(rows)),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ frozen ---

  Widget _frozenPane(int rows) {
    return AnimatedBuilder(
      animation: _horizontal,
      builder: (BuildContext context, Widget? child) {
        final bool scrolled =
            _horizontal.hasClients && _horizontal.offset > 0.5;
        return Container(
          width: _frozenWidth,
          decoration: BoxDecoration(
            color: Colors.white,
            border: const Border(right: BorderSide(color: AppColors.divider)),
            boxShadow: scrolled
                ? <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withAlpha(22),
                      blurRadius: 10,
                      offset: const Offset(3, 0),
                    ),
                  ]
                : null,
          ),
          child: child,
        );
      },
      child: Column(
        children: <Widget>[
          _headerCell(widget.frozenColumn, leading: '#', width: _frozenWidth),
          Expanded(
            child: ListView.builder(
              controller: _frozenVertical,
              padding: EdgeInsets.zero,
              itemExtent: OcrReviewTable.rowHeight,
              itemCount: rows,
              itemBuilder: (BuildContext context, int i) =>
                  _frozenCell(widget.rows[i], i),
            ),
          ),
        ],
      ),
    );
  }

  double get _frozenWidth => widget.frozenWidth ?? widget.frozenColumn.width;

  /// [row] is the draft row; [position] only drives zebra striping.
  Widget _frozenCell(int row, int position) {
    final String rowId = widget.rowIds[row];
    final OcrReviewColumn column = widget.frozenColumn;
    final String key = '$rowId:${column.key}';
    final String? issue = widget.issues[key];
    final int rowIssues = widget.rowIssueCounts[rowId] ?? 0;
    final String value = widget.displayOf(row, column.key).trim();
    final bool busy = widget.busyRowIds.contains(rowId);
    return _cellShell(
      position: position,
      flash: _flashKey == key,
      invalid: issue != null,
      onTap: () => widget.onEditCell(row, column),
      tooltip: issue,
      child: Row(
        children: <Widget>[
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: rowIssues > 0 ? AppColors.dangerBg : AppColors.blueTint,
              borderRadius: BorderRadius.circular(8),
            ),
            child: busy
                ? const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 1.8),
                  )
                : Text(
                    '${row + 1}',
                    style: AppTypography.caption.copyWith(
                      color: rowIssues > 0
                          ? AppColors.danger
                          : AppColors.brandBlue,
                      fontWeight: FontWeight.w900,
                      fontSize: 11,
                    ),
                  ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  value.isEmpty ? 'Add name' : value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.body2.copyWith(
                    fontSize: 13,
                    color: value.isEmpty
                        ? AppColors.danger
                        : AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontStyle: value.isEmpty
                        ? FontStyle.italic
                        : FontStyle.normal,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  busy
                      ? 'Reading document…'
                      : rowIssues > 0
                      ? '$rowIssues issue${rowIssues == 1 ? '' : 's'}'
                      : 'Ready',
                  style: AppTypography.caption.copyWith(
                    fontSize: 10.5,
                    color: busy
                        ? AppColors.textTertiary
                        : rowIssues > 0
                        ? AppColors.danger
                        : AppColors.success,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------- body ---

  Widget _bodyPane(int rows) {
    return Scrollbar(
      controller: _horizontal,
      thumbVisibility: true,
      child: SingleChildScrollView(
        controller: _horizontal,
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: _bodyWidth,
          child: Column(
            children: <Widget>[
              Row(
                children: <Widget>[
                  for (final OcrReviewColumn c in widget.columns)
                    _headerCell(c),
                ],
              ),
              Expanded(
                child: ListView.builder(
                  controller: _bodyVertical,
                  padding: EdgeInsets.zero,
                  itemExtent: OcrReviewTable.rowHeight,
                  itemCount: rows,
                  itemBuilder: (BuildContext context, int i) => Row(
                    children: <Widget>[
                      for (final OcrReviewColumn c in widget.columns)
                        SizedBox(
                          width: c.width,
                          child: _bodyCell(widget.rows[i], i, c),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _headerCell(OcrReviewColumn column, {String? leading, double? width}) {
    return Container(
      width: width ?? column.width,
      height: OcrReviewTable.headerHeight,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.centerLeft,
      decoration: const BoxDecoration(
        color: _headerBg,
        border: Border(
          bottom: BorderSide(color: AppColors.divider),
          right: BorderSide(color: AppColors.divider, width: 0.6),
        ),
      ),
      child: Text.rich(
        TextSpan(
          children: <InlineSpan>[
            if (leading != null)
              TextSpan(
                text: '$leading   ',
                style: const TextStyle(color: AppColors.textTertiary),
              ),
            TextSpan(text: column.label.toUpperCase()),
            if (column.required)
              const TextSpan(
                text: ' *',
                style: TextStyle(color: AppColors.danger),
              ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.caption.copyWith(
          color: AppColors.textSecondary,
          fontWeight: FontWeight.w800,
          fontSize: 10.5,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _bodyCell(int row, int position, OcrReviewColumn column) {
    final String rowId = widget.rowIds[row];
    final String key = '$rowId:${column.key}';
    final String? issue = widget.issues[key];
    if (column.isImage) {
      final Uint8List? bytes = column.kind == OcrColumnKind.photo
          ? widget.photoOf(row)
          : widget.documentOf(row);
      return _cellShell(
        position: position,
        flash: _flashKey == key,
        invalid: issue != null,
        tooltip: issue,
        onTap: () => widget.onImageTap(row, column),
        child: Center(child: _thumb(bytes, column.kind)),
      );
    }
    final String value = widget.displayOf(row, column.key).trim();
    final IconData? trailing = switch (column.kind) {
      OcrColumnKind.date => Icons.calendar_today_rounded,
      OcrColumnKind.gender ||
      OcrColumnKind.nationality => Icons.expand_more_rounded,
      _ => null,
    };
    return _cellShell(
      position: position,
      flash: _flashKey == key,
      invalid: issue != null,
      tooltip: issue,
      onTap: () => widget.onEditCell(row, column),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              value.isEmpty ? (issue != null ? 'Required' : '—') : value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.caption.copyWith(
                fontSize: 12.5,
                height: 1.3,
                color: value.isEmpty
                    ? (issue != null
                          ? AppColors.danger
                          : AppColors.textTertiary)
                    : AppColors.textPrimary,
                fontWeight: value.isEmpty ? FontWeight.w600 : FontWeight.w500,
                fontStyle: value.isEmpty && issue != null
                    ? FontStyle.italic
                    : FontStyle.normal,
              ),
            ),
          ),
          if (issue != null)
            const Padding(
              padding: EdgeInsets.only(left: 4),
              child: Icon(
                Icons.error_rounded,
                size: 15,
                color: AppColors.danger,
              ),
            )
          else if (trailing != null)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Icon(trailing, size: 15, color: AppColors.textTertiary),
            ),
        ],
      ),
    );
  }

  Widget _thumb(Uint8List? bytes, OcrColumnKind kind) {
    final bool photo = kind == OcrColumnKind.photo;
    if (bytes == null) {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: AppColors.offWhite,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border),
        ),
        child: Icon(
          photo ? Icons.add_a_photo_outlined : Icons.description_outlined,
          size: 18,
          color: AppColors.textTertiary,
        ),
      );
    }
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(photo ? 22 : 8),
          child: Image.memory(
            bytes,
            width: photo ? 44 : 56,
            height: 44,
            fit: BoxFit.cover,
            // Decode at thumbnail size: hundreds of full-resolution images
            // would exhaust memory.
            cacheWidth: 168,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => Container(
              width: photo ? 44 : 56,
              height: 44,
              color: AppColors.offWhite,
              child: const Icon(
                Icons.image_not_supported_outlined,
                size: 18,
                color: AppColors.textTertiary,
              ),
            ),
          ),
        ),
        Positioned(
          right: -4,
          bottom: -4,
          child: Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.divider),
            ),
            child: const Icon(
              Icons.edit_rounded,
              size: 10,
              color: AppColors.brandBlue,
            ),
          ),
        ),
      ],
    );
  }

  Widget _cellShell({
    required int position,
    required bool flash,
    required bool invalid,
    required VoidCallback onTap,
    required Widget child,
    String? tooltip,
  }) {
    final Color base = invalid
        ? _invalidBg
        : (position.isOdd ? _zebraBg : Colors.white);
    final Widget cell = Material(
      color: base,
      child: InkWell(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            border: flash
                ? Border.all(color: AppColors.brandBlue, width: 2)
                : Border(
                    left: invalid
                        ? const BorderSide(color: AppColors.danger, width: 3)
                        : BorderSide.none,
                    bottom: const BorderSide(
                      color: AppColors.divider,
                      width: 0.6,
                    ),
                    right: const BorderSide(
                      color: AppColors.divider,
                      width: 0.6,
                    ),
                  ),
          ),
          child: child,
        ),
      ),
    );
    if (tooltip == null) return cell;
    return Tooltip(message: tooltip, child: cell);
  }
}
