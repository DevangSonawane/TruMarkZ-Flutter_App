import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/app_typography.dart';
import '../../../../../core/widgets/tmz_button.dart';

/// Editors shared by the OCR Form review and Table review so both present
/// (and validate) a value the same way.

/// Rounded sheet chrome with a drag handle, title and optional subtitle.
class _OcrSheetFrame extends StatelessWidget {
  const _OcrSheetFrame({
    required this.title,
    required this.child,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.divider,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          title,
                          style: AppTypography.heading2.copyWith(
                            color: AppColors.textPrimary,
                          ),
                        ),
                        if (subtitle != null && subtitle!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.caption.copyWith(
                              color: AppColors.textTertiary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// Text editor sheet. Returns the trimmed value, or null when dismissed.
Future<String?> showOcrTextEditor(
  BuildContext context, {
  required String title,
  String? subtitle,
  required String initialValue,
  TextInputType keyboardType = TextInputType.text,
  String? hint,
  String? Function(String value)? validator,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext context) => _OcrTextEditorSheet(
      title: title,
      subtitle: subtitle,
      initialValue: initialValue,
      keyboardType: keyboardType,
      hint: hint,
      validator: validator,
    ),
  );
}

class _OcrTextEditorSheet extends StatefulWidget {
  const _OcrTextEditorSheet({
    required this.title,
    required this.subtitle,
    required this.initialValue,
    required this.keyboardType,
    required this.hint,
    required this.validator,
  });

  final String title;
  final String? subtitle;
  final String initialValue;
  final TextInputType keyboardType;
  final String? hint;
  final String? Function(String value)? validator;

  @override
  State<_OcrTextEditorSheet> createState() => _OcrTextEditorSheetState();
}

class _OcrTextEditorSheetState extends State<_OcrTextEditorSheet> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialValue)
        ..selection = TextSelection(
          baseOffset: 0,
          extentOffset: widget.initialValue.length,
        );
  String? _error;

  @override
  void initState() {
    super.initState();
    _error = widget.validator?.call(widget.initialValue.trim());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    return _OcrSheetFrame(
      title: widget.title,
      subtitle: widget.subtitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: widget.keyboardType,
            textInputAction: TextInputAction.done,
            textCapitalization: widget.keyboardType == TextInputType.text
                ? TextCapitalization.words
                : TextCapitalization.none,
            onChanged: (String v) =>
                setState(() => _error = widget.validator?.call(v.trim())),
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              hintText: widget.hint ?? widget.title,
              errorText: _error,
              errorMaxLines: 2,
              filled: true,
              fillColor: AppColors.offWhite,
              suffixIcon: _controller.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () => setState(() {
                        _controller.clear();
                        _error = widget.validator?.call('');
                      }),
                    ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(
                  color: AppColors.brandBlue,
                  width: 1.5,
                ),
              ),
              errorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.danger),
              ),
              focusedErrorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(
                  color: AppColors.danger,
                  width: 1.5,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          TMZButton(label: 'Save', icon: Icons.check_rounded, onPressed: _save),
        ],
      ),
    );
  }
}

/// Single-choice picker. With [searchable] a search field filters the list
/// (used for the 195 nationalities). Returns the chosen option or null.
Future<String?> showOcrChoicePicker(
  BuildContext context, {
  required String title,
  String? subtitle,
  required List<String> options,
  String? selected,
  bool searchable = false,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext context) => _OcrChoiceSheet(
      title: title,
      subtitle: subtitle,
      options: options.toSet().toList(),
      selected: selected,
      searchable: searchable,
    ),
  );
}

class _OcrChoiceSheet extends StatefulWidget {
  const _OcrChoiceSheet({
    required this.title,
    required this.subtitle,
    required this.options,
    required this.selected,
    required this.searchable,
  });

  final String title;
  final String? subtitle;
  final List<String> options;
  final String? selected;
  final bool searchable;

  @override
  State<_OcrChoiceSheet> createState() => _OcrChoiceSheetState();
}

class _OcrChoiceSheetState extends State<_OcrChoiceSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final String q = _query.trim().toLowerCase();
    final List<String> visible = q.isEmpty
        ? widget.options
        : widget.options
              .where((String o) => o.toLowerCase().contains(q))
              .toList();
    final Widget list = visible.isEmpty
        ? Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Center(
              child: Text(
                'No match for "$_query"',
                style: AppTypography.body2.copyWith(
                  color: AppColors.textTertiary,
                ),
              ),
            ),
          )
        : ListView.separated(
            shrinkWrap: !widget.searchable,
            itemCount: visible.length,
            separatorBuilder: (_, _) =>
                const Divider(height: 1, color: AppColors.divider),
            itemBuilder: (BuildContext context, int i) {
              final String option = visible[i];
              final bool isSelected = option == widget.selected;
              return ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                title: Text(
                  option,
                  style: AppTypography.body2.copyWith(
                    color: isSelected
                        ? AppColors.brandBlue
                        : AppColors.textPrimary,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                  ),
                ),
                trailing: isSelected
                    ? const Icon(
                        Icons.check_circle_rounded,
                        color: AppColors.brandBlue,
                        size: 20,
                      )
                    : null,
                onTap: () => Navigator.of(context).pop(option),
              );
            },
          );
    return _OcrSheetFrame(
      title: widget.title,
      subtitle: widget.subtitle,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (widget.searchable) ...<Widget>[
            TextField(
              autofocus: widget.selected == null,
              onChanged: (String v) => setState(() => _query = v),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                isDense: true,
                filled: true,
                fillColor: AppColors.offWhite,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.45,
              child: list,
            ),
          ] else
            list,
        ],
      ),
    );
  }
}

/// Date picker limited to real, non-future birth dates.
Future<DateTime?> pickOcrBirthDate(BuildContext context, DateTime? initial) {
  final DateTime now = DateTime.now();
  final DateTime today = DateTime(now.year, now.month, now.day);
  DateTime start = initial ?? DateTime(today.year - 25, 1, 1);
  if (start.isAfter(today)) start = today;
  if (start.isBefore(DateTime(1900))) start = DateTime(1900);
  return showDatePicker(
    context: context,
    initialDate: start,
    firstDate: DateTime(1900),
    lastDate: today,
    helpText: 'Date of birth',
    fieldHintText: 'DD/MM/YYYY',
    initialEntryMode: DatePickerEntryMode.calendar,
  );
}

enum OcrImageAction { view, replace, remove }

/// Action sheet for an image slot (photo or uploaded document): View,
/// Replace and — for the optional photo — Remove.
Future<OcrImageAction?> showOcrImageActions(
  BuildContext context, {
  required String title,
  String? subtitle,
  Uint8List? previewBytes,
  String? previewUrl,
  bool canRemove = false,
  String replaceLabel = 'Replace',
}) {
  final bool hasImage =
      previewBytes != null || (previewUrl?.isNotEmpty ?? false);
  return showModalBottomSheet<OcrImageAction>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext context) => _OcrSheetFrame(
      title: title,
      subtitle: subtitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (hasImage) ...<Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Container(
                height: 180,
                color: AppColors.offWhite,
                child: OcrImage(
                  bytes: previewBytes,
                  url: previewUrl,
                  fit: BoxFit.contain,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (hasImage)
            _actionTile(
              context,
              icon: Icons.zoom_in_rounded,
              label: 'View',
              action: OcrImageAction.view,
            ),
          _actionTile(
            context,
            icon: hasImage
                ? Icons.swap_horiz_rounded
                : Icons.add_photo_alternate_outlined,
            label: hasImage ? replaceLabel : 'Add image',
            action: OcrImageAction.replace,
          ),
          if (hasImage && canRemove)
            _actionTile(
              context,
              icon: Icons.delete_outline_rounded,
              label: 'Remove',
              action: OcrImageAction.remove,
              destructive: true,
            ),
        ],
      ),
    ),
  );
}

Widget _actionTile(
  BuildContext context, {
  required IconData icon,
  required String label,
  required OcrImageAction action,
  bool destructive = false,
}) {
  final Color color = destructive ? AppColors.danger : AppColors.textPrimary;
  return ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
    leading: Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: destructive ? AppColors.dangerBg : AppColors.blueTint,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(
        icon,
        size: 19,
        color: destructive ? AppColors.danger : AppColors.brandBlue,
      ),
    ),
    title: Text(
      label,
      style: AppTypography.body2.copyWith(
        color: color,
        fontWeight: FontWeight.w700,
      ),
    ),
    onTap: () {
      HapticFeedback.selectionClick();
      Navigator.of(context).pop(action);
    },
  );
}

/// Full-screen, zoomable image viewer.
Future<void> showOcrImageViewer(
  BuildContext context, {
  Uint8List? bytes,
  String? url,
  String? title,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withAlpha(230),
    builder: (BuildContext context) => Dialog.fullscreen(
      backgroundColor: Colors.transparent,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: InteractiveViewer(
              maxScale: 5,
              child: Center(
                child: OcrImage(bytes: bytes, url: url, fit: BoxFit.contain),
              ),
            ),
          ),
          Positioned(
            top: MediaQuery.paddingOf(context).top + 8,
            left: 12,
            right: 12,
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    title ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.body2.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// A server URL (the latest uploaded version) wins over local bytes; a broken
/// URL falls back to the bytes, then to a neutral placeholder.
class OcrImage extends StatelessWidget {
  const OcrImage({
    super.key,
    this.bytes,
    this.url,
    this.fit = BoxFit.cover,
    this.cacheWidth,
  });

  final Uint8List? bytes;
  final String? url;
  final BoxFit fit;

  /// Decode size for thumbnails (keeps memory flat with many images).
  final int? cacheWidth;

  @override
  Widget build(BuildContext context) {
    Widget placeholder() => const Center(
      child: Icon(
        Icons.image_not_supported_outlined,
        color: AppColors.textTertiary,
      ),
    );
    Widget fromBytes() => bytes == null
        ? placeholder()
        : Image.memory(
            bytes!,
            fit: fit,
            cacheWidth: cacheWidth,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => placeholder(),
          );
    if (url != null && url!.isNotEmpty) {
      return Image.network(
        url!,
        fit: fit,
        cacheWidth: cacheWidth,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => fromBytes(),
      );
    }
    return fromBytes();
  }
}
