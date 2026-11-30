import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../../core/models/schema_config_models.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../auth/application/auth_notifier.dart';
import '../../../../auth/application/auth_state.dart';
import '../../../data/verification_repository.dart';

/// What the picker currently shows, so a page can enable its Continue.
enum SchemaPickerStatus {
  loading,

  /// The organization has no templates for this space type.
  empty,

  /// A valid choice (or the default / Standard) is selected.
  ready,

  /// The chosen template is no longer in the list.
  unavailable,

  /// The list failed and the user hasn't chosen to continue with the default.
  error,

  /// The list failed; the user chose the organization's default.
  usingDefault,
}

/// Result of the Choose Template page in pick mode. [label] null = the
/// organization's default / Standard template (no `schema_name`).
class SchemaTemplatePick {
  const SchemaTemplatePick(this.label, [this.id]);

  final String? label;

  /// The template's id, so a later rename can still be followed.
  final String? id;
}

/// A remembered `{id, label}` choice matched against the current list.
class SchemaTemplateMatch {
  const SchemaTemplateMatch._(this.config, {this.unavailable = false});

  /// The matching template (null for default/Standard or while unknown).
  final SchemaConfig? config;

  /// The choice can't be found by label or by id.
  final bool unavailable;

  /// The template was found by id under a new label.
  bool renamedFrom(String? label) =>
      config != null && label != null && config!.label != label;
}

const String _kUnavailableMessage =
    'The template you chose is no longer available. Please choose another.';

/// Certificate template picker for batch creation (the organization's schema
/// configurations for one `space_type`), following the web app's rules:
///
/// * only active templates with a label; the default first, with a badge;
/// * a built-in "Standard template" card on top when there is no default;
/// * `value == null` means the default (or Standard): `schema_name` is
///   omitted and the backend applies the organization default;
/// * a remembered choice is matched by label, then by id (a rename); when
///   neither matches it is "no longer available" and the batch is blocked
///   ([guardSelection]) until another one is picked;
/// * load failure: Retry, or continue with the organization's default.
///
/// Renders nothing for organizations without templates, so the legacy flow
/// is unchanged.
class SchemaConfigSelector extends ConsumerStatefulWidget {
  const SchemaConfigSelector({
    super.key,
    required this.spaceType,
    required this.value,
    required this.onChanged,
    this.valueId,
    this.enabled = true,
    this.padding = const EdgeInsets.only(bottom: 16),
    this.grid = false,
    this.onStatusChanged,
  });

  /// `human`, `product` or `warranty`.
  final String spaceType;

  /// Full-page layout: two-column grid with a "Selected template" panel,
  /// instead of a horizontal row.
  final bool grid;

  /// Reports [SchemaPickerStatus] changes (after the frame).
  final ValueChanged<SchemaPickerStatus>? onStatusChanged;

  /// The chosen template's `label` (sent as `schema_name`), or null.
  final String? value;

  /// The id remembered with [value], used to follow a rename.
  final String? valueId;
  final ValueChanged<String?> onChanged;
  final bool enabled;
  final EdgeInsetsGeometry padding;

  /// [watch] only from build; callbacks (refresh, error handlers) must read.
  static String providerKey(
    WidgetRef ref,
    String spaceType, {
    bool watch = false,
  }) {
    final AsyncValue<AuthState> auth = watch
        ? ref.watch(authNotifierProvider)
        : ref.read(authNotifierProvider);
    final String orgId = auth.valueOrNull?.userProfile?.id ?? '';
    return '$orgId::$spaceType';
  }

  /// Active, labelled templates of [spaceType], default first.
  static List<SchemaConfig> visibleTemplates(
    List<SchemaConfig> items,
    String spaceType,
  ) {
    final List<SchemaConfig> out = items
        .where(
          (SchemaConfig c) =>
              c.isActive && c.spaceType == spaceType && c.label.isNotEmpty,
        )
        .toList();
    out.sort(
      (SchemaConfig a, SchemaConfig b) =>
          (b.isDefault ? 1 : 0) - (a.isDefault ? 1 : 0),
    );
    return out;
  }

  /// The configuration a batch created now would use: the picked [label], or
  /// the organization's default when nothing is picked; null when neither
  /// exists (legacy/standard layout). Reads the list this widget loaded.
  static SchemaConfig? effectiveConfig(
    WidgetRef ref,
    String spaceType,
    String? label,
  ) {
    final List<SchemaConfig> active = visibleTemplates(
      ref
              .read(schemaConfigsProvider(providerKey(ref, spaceType)))
              .valueOrNull ??
          const <SchemaConfig>[],
      spaceType,
    );
    if (label != null) {
      return active.where((SchemaConfig c) => c.label == label).firstOrNull;
    }
    return active.where((SchemaConfig c) => c.isDefault).firstOrNull;
  }

  /// Matches a remembered `{id, label}` against the loaded list, like the
  /// web: by label first, then by id (a rename). Neither = unavailable.
  /// Nothing is unavailable while the list is loading or failed (the server
  /// decides then).
  static SchemaTemplateMatch matchSelection(
    WidgetRef ref,
    String spaceType,
    String? label, {
    String? id,
  }) {
    if (label == null || label.trim().isEmpty) {
      return const SchemaTemplateMatch._(null);
    }
    final List<SchemaConfig>? items = ref
        .read(schemaConfigsProvider(providerKey(ref, spaceType)))
        .valueOrNull;
    if (items == null) return const SchemaTemplateMatch._(null);
    final List<SchemaConfig> templates = visibleTemplates(items, spaceType);
    final SchemaConfig? byLabel = templates
        .where((SchemaConfig c) => c.label == label)
        .firstOrNull;
    if (byLabel != null) return SchemaTemplateMatch._(byLabel);
    final String wantedId = id?.trim() ?? '';
    final SchemaConfig? byId = wantedId.isEmpty
        ? null
        : templates.where((SchemaConfig c) => c.id == wantedId).firstOrNull;
    if (byId != null) return SchemaTemplateMatch._(byId);
    return const SchemaTemplateMatch._(null, unavailable: true);
  }

  /// True when the chosen template can't be found by label or by [id].
  static bool selectionUnavailable(
    WidgetRef ref,
    String spaceType,
    String? label, {
    String? id,
  }) => matchSelection(ref, spaceType, label, id: id).unavailable;

  /// Call before creating a batch. Follows a rename (calls [onRenamed] with
  /// the new label, so the request sends it) and returns false, telling the
  /// user, when the chosen template is no longer available.
  static bool guardSelection(
    BuildContext context,
    WidgetRef ref,
    String spaceType,
    String? label, {
    String? id,
    ValueChanged<String>? onRenamed,
  }) {
    final SchemaTemplateMatch match = matchSelection(
      ref,
      spaceType,
      label,
      id: id,
    );
    if (match.renamedFrom(label)) onRenamed?.call(match.config!.label);
    if (!match.unavailable) return true;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text(_kUnavailableMessage)));
    return false;
  }

  /// Call after a stale-selection 400 so the list is fetched again.
  static void refresh(WidgetRef ref, String spaceType) {
    ref.invalidate(schemaConfigsProvider(providerKey(ref, spaceType)));
  }

  /// Handles the unknown/ambiguous `schema_name` 400: clears the selection,
  /// re-fetches the list and returns a message asking the user to re-select.
  /// Returns null when [error] is unrelated to schema selection.
  static String? handleStaleSelection(
    WidgetRef ref,
    String spaceType,
    Object error,
    ValueChanged<String?> clearSelection,
  ) {
    final ApiException? apiError = error is ApiException ? error : null;
    if (apiError == null || !apiError.isStaleSchemaSelection) return null;
    clearSelection(null);
    refresh(ref, spaceType);
    return '${apiError.message}\nThe template list has been refreshed — please '
        'choose a template again.';
  }

  @override
  ConsumerState<SchemaConfigSelector> createState() =>
      _SchemaConfigSelectorState();
}

class _SchemaConfigSelectorState extends ConsumerState<SchemaConfigSelector> {
  /// The id behind the chosen label, so a renamed template is still found.
  String? _chosenId;
  String? _chosenLabel;

  /// The list failed and the user chose to continue with the default.
  bool _continueWithDefault = false;

  SchemaPickerStatus? _reported;

  @override
  void initState() {
    super.initState();
    _chosenLabel = widget.value;
    _chosenId = widget.valueId;
  }

  void _report(SchemaPickerStatus status) {
    if (_reported == status || widget.onStatusChanged == null) return;
    _reported = status;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onStatusChanged!(status);
    });
  }

  void _pick(SchemaConfig? config) {
    _chosenId = config?.id;
    _chosenLabel = config?.label;
    widget.onChanged(config?.label);
  }

  /// Keeps [_chosenId] in sync and follows a rename. Returns true when the
  /// current choice can't be found any more.
  bool _reconcile(List<SchemaConfig> templates) {
    final String? label = widget.value;
    if (label == null) return false;
    final SchemaConfig? byLabel = templates
        .where((SchemaConfig c) => c.label == label)
        .firstOrNull;
    if (byLabel != null) {
      _chosenId = byLabel.id;
      _chosenLabel = byLabel.label;
      return false;
    }
    final SchemaConfig? byId = _chosenLabel == label && _chosenId != null
        ? templates.where((SchemaConfig c) => c.id == _chosenId).firstOrNull
        : null;
    if (byId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pick(byId);
      });
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final String key = SchemaConfigSelector.providerKey(
      ref,
      widget.spaceType,
      watch: true,
    );
    final AsyncValue<List<SchemaConfig>> configs = ref.watch(
      schemaConfigsProvider(key),
    );

    if (configs.isLoading) {
      _report(SchemaPickerStatus.loading);
    } else if (configs.hasError) {
      _report(
        _continueWithDefault
            ? SchemaPickerStatus.usingDefault
            : SchemaPickerStatus.error,
      );
    }

    final Widget? body = configs.when<Widget?>(
      skipLoadingOnRefresh: false,
      loading: () => _SkeletonRow(grid: widget.grid),
      error: (Object _, StackTrace _) => _continueWithDefault
          ? _InfoLine(
              text: "Using your organization's default template.",
              actionLabel: 'Retry',
              onAction: () {
                setState(() => _continueWithDefault = false);
                ref.invalidate(schemaConfigsProvider(key));
              },
            )
          : _LoadError(
              onRetry: () => ref.invalidate(schemaConfigsProvider(key)),
              onUseDefault: () {
                setState(() => _continueWithDefault = true);
                _pick(null);
              },
            ),
      data: (List<SchemaConfig> items) {
        final List<SchemaConfig> templates =
            SchemaConfigSelector.visibleTemplates(items, widget.spaceType);
        if (templates.isEmpty) {
          _report(SchemaPickerStatus.empty);
          return null;
        }
        final bool unavailable = _reconcile(templates);
        _report(
          unavailable
              ? SchemaPickerStatus.unavailable
              : SchemaPickerStatus.ready,
        );
        final SchemaConfig? defaultConfig = templates
            .where((SchemaConfig c) => c.isDefault)
            .firstOrNull;
        final SchemaConfig? selected = widget.value == null
            ? defaultConfig
            : templates
                  .where((SchemaConfig c) => c.label == widget.value)
                  .firstOrNull;
        final bool standardSelected =
            widget.value == null && defaultConfig == null;

        final List<Widget> cards = <Widget>[
          if (defaultConfig == null)
            _TemplateCard(
              title: 'Standard template',
              subtitle: 'The built-in certificate layout',
              selected: standardSelected,
              enabled: widget.enabled,
              onTap: () => _pick(null),
            ),
          for (final SchemaConfig c in templates)
            _TemplateCard(
              config: c,
              title: c.label,
              isDefault: c.isDefault,
              selected: !unavailable && identical(c, selected),
              enabled: widget.enabled,
              onTap: () => _pick(c),
            ),
        ];

        final Widget status = unavailable
            ? const _Warning(text: _kUnavailableMessage)
            : _SelectedPanel(
                config: standardSelected ? null : selected,
                grid: widget.grid,
              );

        if (widget.grid) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              status,
              const SizedBox(height: 16),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: _TemplateCard.width / _TemplateCard.height,
                children: cards,
              ),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SizedBox(
              height: _TemplateCard.height,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: cards.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (_, int i) => cards[i],
              ),
            ),
            const SizedBox(height: 8),
            status,
          ],
        );
      },
    );

    if (body == null) return const SizedBox.shrink();
    if (widget.grid) return Padding(padding: widget.padding, child: body);
    return Padding(
      padding: widget.padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'CERTIFICATE TEMPLATE',
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              letterSpacing: 1.2,
              color: AppColors.textTertiary,
            ),
          ),
          const SizedBox(height: 8),
          body,
        ],
      ),
    );
  }
}

class _TemplateCard extends StatelessWidget {
  const _TemplateCard({
    this.config,
    required this.title,
    this.subtitle,
    this.isDefault = false,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  static const double height = 190;
  static const double width = 150;
  static const double imageHeight = 96;

  final SchemaConfig? config;
  final String title;
  final String? subtitle;
  final bool isDefault;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final SchemaConfig? c = config;
    return SizedBox(
      width: width,
      child: Material(
        color: selected ? AppColors.blueTint : AppColors.cardSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? AppColors.brandBlue : AppColors.border,
            width: selected ? 2 : 1.25,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(
                  height: imageHeight,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppColors.offWhite,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        if (c != null && c.hasImage)
                          SchemaTemplateImage(config: c)
                        else
                          const _ImagePlaceholder(),
                        if (c != null && c.hasImage)
                          Positioned(
                            right: 2,
                            bottom: 2,
                            child: _PreviewButton(config: c),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    if (selected)
                      const Icon(
                        Icons.check_circle_rounded,
                        size: 18,
                        color: AppColors.brandBlue,
                      ),
                  ],
                ),
                const Spacer(),
                if (isDefault)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.brandBlue,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Default',
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  )
                else if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      color: AppColors.textTertiary,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A template image fetched with the bearer token
/// (`GET …/schema-configs/{id}/image`), cached by `id|image_updated_at`, and
/// never cropped ([BoxFit.contain] by default).
class SchemaTemplateImage extends ConsumerWidget {
  const SchemaTemplateImage({
    super.key,
    required this.config,
    this.fit = BoxFit.contain,
    this.placeholder,
  });

  final SchemaConfig config;
  final BoxFit fit;

  /// Shown while loading fails or when there is no image.
  final Widget? placeholder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Widget fallback = placeholder ?? const _ImagePlaceholder();
    final String orgId = config.orgId.isNotEmpty
        ? config.orgId
        : ref.watch(authNotifierProvider).valueOrNull?.userProfile?.id ?? '';
    if (!config.hasImage || orgId.isEmpty || config.id.isEmpty) {
      return fallback;
    }
    final AsyncValue<Uint8List> image = ref.watch(
      schemaConfigImageProvider(config.imageCacheKey(orgId)),
    );
    return image.when(
      loading: () => const Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
      error: (Object _, StackTrace _) => fallback,
      data: (Uint8List bytes) => Image.memory(
        bytes,
        fit: fit,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}

class _ImagePlaceholder extends StatelessWidget {
  const _ImagePlaceholder();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Icon(
        Icons.badge_outlined,
        size: 30,
        color: AppColors.textTertiary,
      ),
    );
  }
}

class _PreviewButton extends StatelessWidget {
  const _PreviewButton({required this.config});

  final SchemaConfig config;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.9),
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: 'Preview',
        visualDensity: VisualDensity.compact,
        iconSize: 18,
        icon: const Icon(Icons.zoom_in_rounded),
        color: AppColors.brandBlue,
        onPressed: () => showDialog<void>(
          context: context,
          builder: (BuildContext context) =>
              _TemplatePreviewDialog(config: config),
        ),
      ),
    );
  }
}

class _TemplatePreviewDialog extends StatelessWidget {
  const _TemplatePreviewDialog({required this.config});

  final SchemaConfig config;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 8, 6),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    config.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          Flexible(
            child: Container(
              color: AppColors.offWhite,
              constraints: BoxConstraints(
                minHeight: 200,
                maxHeight: MediaQuery.sizeOf(context).height * 0.7,
              ),
              child: InteractiveViewer(
                maxScale: 5,
                child: SchemaTemplateImage(
                  config: config,
                  placeholder: const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.broken_image_outlined,
                          color: AppColors.textTertiary,
                          size: 32,
                        ),
                        SizedBox(height: 8),
                        Text('Image couldn’t be loaded'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow({this.grid = false});

  final bool grid;

  @override
  Widget build(BuildContext context) {
    if (grid) {
      return GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: _TemplateCard.width / _TemplateCard.height,
        children: <Widget>[
          for (int i = 0; i < 4; i++)
            DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.offWhite,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
            ),
        ],
      );
    }
    return SizedBox(
      height: _TemplateCard.height,
      child: Row(
        children: <Widget>[
          for (int i = 0; i < 2; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 10),
            Container(
              width: _TemplateCard.width,
              decoration: BoxDecoration(
                color: AppColors.offWhite,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry, required this.onUseDefault});

  final VoidCallback onRetry;
  final VoidCallback onUseDefault;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.offWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            "Templates couldn't be loaded.",
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: <Widget>[
              OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
              TextButton(
                onPressed: onUseDefault,
                child: const Text("Continue with your organization's default"),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({
    required this.text,
    required this.actionLabel,
    required this.onAction,
  });

  final String text;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            text,
            style: GoogleFonts.inter(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        TextButton(onPressed: onAction, child: Text(actionLabel)),
      ],
    );
  }
}

class _Warning extends StatelessWidget {
  const _Warning({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Icon(
          Icons.warning_amber_rounded,
          size: 16,
          color: Color(0xFFB45309),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: const Color(0xFFB45309),
            ),
          ),
        ),
      ],
    );
  }
}

/// "Selected template" panel: thumbnail plus name.
class _SelectedPanel extends StatelessWidget {
  const _SelectedPanel({required this.config, required this.grid});

  /// null = the built-in Standard template.
  final SchemaConfig? config;
  final bool grid;

  @override
  Widget build(BuildContext context) {
    final SchemaConfig? c = config;
    final String name = c?.label ?? 'Standard template';
    if (!grid) {
      return Text(
        'Selected: $name${c?.isDefault == true ? ' (default)' : ''}',
        style: GoogleFonts.inter(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: AppColors.textSecondary,
        ),
      );
    }
    return _TemplateSummaryBox(
      config: c,
      caption: 'SELECTED TEMPLATE',
      title: name,
      subtitle: c == null
          ? 'The built-in certificate layout'
          : c.isDefault
          ? "Your organization's default"
          : null,
    );
  }
}

class _TemplateSummaryBox extends StatelessWidget {
  const _TemplateSummaryBox({
    required this.config,
    required this.caption,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final SchemaConfig? config;
  final String caption;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final SchemaConfig? c = config;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFDBEAFE)),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 64,
            height: 48,
            decoration: BoxDecoration(
              color: AppColors.offWhite,
              borderRadius: BorderRadius.circular(8),
            ),
            clipBehavior: Clip.antiAlias,
            child: c != null && c.hasImage
                ? SchemaTemplateImage(config: c)
                : const _ImagePlaceholder(),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  caption,
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.1,
                    color: AppColors.textTertiary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      color: AppColors.textTertiary,
                    ),
                  ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Read-only summary of the template chosen on the Choose Template page,
/// shown on the upload pages with a "Change" action. Renders nothing for
/// organizations without templates.
class SchemaTemplateSummary extends ConsumerWidget {
  const SchemaTemplateSummary({
    super.key,
    required this.spaceType,
    required this.label,
    required this.onChange,
    this.id,
    this.onRenamed,
    this.enabled = true,
    this.padding = EdgeInsets.zero,
  });

  final String spaceType;
  final String? label;

  /// The id remembered with [label]; a renamed template is followed by it.
  final String? id;

  /// Called with the new label when the template was renamed.
  final ValueChanged<String>? onRenamed;
  final VoidCallback onChange;
  final bool enabled;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<SchemaConfig>> configs = ref.watch(
      schemaConfigsProvider(
        SchemaConfigSelector.providerKey(ref, spaceType, watch: true),
      ),
    );
    final List<SchemaConfig>? items = configs.valueOrNull;
    final List<SchemaConfig> templates = items == null
        ? const <SchemaConfig>[]
        : SchemaConfigSelector.visibleTemplates(items, spaceType);
    // Loaded and empty: legacy flow, nothing to show.
    if (items != null && templates.isEmpty && label == null) {
      return const SizedBox.shrink();
    }
    final SchemaConfig? defaultConfig = templates
        .where((SchemaConfig c) => c.isDefault)
        .firstOrNull;
    final SchemaTemplateMatch match = SchemaConfigSelector.matchSelection(
      ref,
      spaceType,
      label,
      id: id,
    );
    if (match.renamedFrom(label) && onRenamed != null) {
      final String newLabel = match.config!.label;
      WidgetsBinding.instance.addPostFrameCallback((_) => onRenamed!(newLabel));
    }
    final SchemaConfig? chosen = label == null ? defaultConfig : match.config;
    final bool unavailable = match.unavailable;
    final String title =
        chosen?.label ??
        label ??
        (defaultConfig?.label ??
            (items == null ? "Organization's default" : 'Standard template'));

    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _TemplateSummaryBox(
            config: chosen,
            caption: 'CERTIFICATE TEMPLATE',
            title: title,
            subtitle: label == null
                ? (defaultConfig != null
                      ? "Your organization's default"
                      : 'The built-in certificate layout')
                : null,
            trailing: TextButton(
              onPressed: enabled ? onChange : null,
              child: const Text('Change'),
            ),
          ),
          if (unavailable) ...<Widget>[
            const SizedBox(height: 6),
            const _Warning(text: _kUnavailableMessage),
          ],
        ],
      ),
    );
  }
}
