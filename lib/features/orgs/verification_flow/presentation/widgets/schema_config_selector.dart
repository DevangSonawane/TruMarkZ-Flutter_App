import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../../core/models/schema_config_models.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../../core/services/token_storage.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../auth/application/auth_notifier.dart';
import '../../../../auth/application/auth_state.dart';
import '../../../data/verification_repository.dart';

/// Optional `schema_name` picker for batch creation.
///
/// Renders nothing for organizations without schema configurations, so the
/// legacy flow is unchanged. `null` means "use the organization default",
/// which is the same as omitting `schema_name`.
class SchemaConfigSelector extends ConsumerWidget {
  const SchemaConfigSelector({
    super.key,
    required this.spaceType,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.padding = const EdgeInsets.only(bottom: 16),
  });

  /// `human`, `product` or `warranty`.
  final String spaceType;
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool enabled;
  final EdgeInsetsGeometry padding;

  static const String _defaultOption = '';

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

  /// The configuration a batch created now would use: the picked [label], or
  /// the organization's default when nothing is picked; null when neither
  /// exists (legacy/standard layout). Reads the list this widget loaded.
  static SchemaConfig? effectiveConfig(
    WidgetRef ref,
    String spaceType,
    String? label,
  ) {
    final List<SchemaConfig> configs =
        ref
            .read(schemaConfigsProvider(providerKey(ref, spaceType)))
            .valueOrNull ??
        const <SchemaConfig>[];
    final Iterable<SchemaConfig> active = configs.where(
      (SchemaConfig c) => c.isActive && c.spaceType == spaceType,
    );
    if (label != null) {
      return active.where((SchemaConfig c) => c.label == label).firstOrNull;
    }
    return active.where((SchemaConfig c) => c.isDefault).firstOrNull;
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
    return '${apiError.message}\nThe schema list has been refreshed — please '
        'choose a schema again.';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<SchemaConfig>> configs = ref.watch(
      schemaConfigsProvider(providerKey(ref, spaceType, watch: true)),
    );

    return configs.when(
      loading: () => const SizedBox.shrink(),
      // The list is optional: a failure must never block batch creation.
      error: (Object _, StackTrace _) => const SizedBox.shrink(),
      data: (List<SchemaConfig> items) {
        final List<SchemaConfig> active = items
            .where((SchemaConfig c) => c.isActive && c.spaceType == spaceType)
            .toList();
        if (active.isEmpty) return const SizedBox.shrink();

        final SchemaConfig? defaultConfig = active
            .where((SchemaConfig c) => c.isDefault)
            .firstOrNull;
        final bool selectionStillValid =
            value == null || active.any((SchemaConfig c) => c.label == value);
        if (!selectionStillValid) {
          WidgetsBinding.instance.addPostFrameCallback((_) => onChanged(null));
        }

        final SchemaConfig? effective = selectionStillValid
            ? active
                  .where(
                    (SchemaConfig c) =>
                        c.label == (value ?? defaultConfig?.label),
                  )
                  .firstOrNull
            : defaultConfig;
        final String display = value == null || !selectionStillValid
            ? (defaultConfig != null
                  ? 'Organization default (${defaultConfig.label})'
                  : 'Standard format (no custom schema)')
            : value!;

        return Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'DATA SCHEMA',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 1.2,
                  color: AppColors.textTertiary,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                decoration: BoxDecoration(
                  color: enabled ? AppColors.cardSurface : AppColors.offWhite,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border, width: 1.25),
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: enabled
                        ? () async {
                            final String? picked = await showDialog<String>(
                              context: context,
                              builder: (BuildContext context) =>
                                  _SchemaPickerDialog(
                                    configs: active,
                                    defaultConfig: defaultConfig,
                                    selected: selectionStillValid
                                        ? (value ?? _defaultOption)
                                        : _defaultOption,
                                  ),
                            );
                            if (picked == null) return;
                            onChanged(picked == _defaultOption ? null : picked);
                          }
                        : null,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 54),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                display,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            if (effective?.imageUrl?.isNotEmpty ?? false)
                              _SchemaImageButton(config: effective!),
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 8),
                              child: Icon(
                                Icons.keyboard_arrow_down_rounded,
                                color: AppColors.textTertiary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Records are validated against the selected schema.',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  color: AppColors.textTertiary,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Compact centered popup listing the schema options (instead of a tall
/// bottom sheet). Pops the chosen label, or `''` for the default.
class _SchemaPickerDialog extends StatelessWidget {
  const _SchemaPickerDialog({
    required this.configs,
    required this.defaultConfig,
    required this.selected,
  });

  final List<SchemaConfig> configs;
  final SchemaConfig? defaultConfig;
  final String selected;

  @override
  Widget build(BuildContext context) {
    Widget option({
      required String value,
      required String title,
      String? subtitle,
      SchemaConfig? config,
    }) {
      final bool isSelected = value == selected;
      return Material(
        color: isSelected ? AppColors.blueTint : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => Navigator.of(context).pop(value),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              children: <Widget>[
                Icon(
                  isSelected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  size: 20,
                  color: isSelected
                      ? AppColors.brandBlue
                      : AppColors.textTertiary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: isSelected
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: AppColors.textTertiary,
                          ),
                        ),
                    ],
                  ),
                ),
                if (config?.imageUrl?.isNotEmpty ?? false)
                  _SchemaImageButton(config: config!)
                else
                  const SizedBox(width: 44),
              ],
            ),
          ),
        ),
      );
    }

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 440,
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 8, 6),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Data schema',
                      style: GoogleFonts.inter(
                        fontSize: 17,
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
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                children: <Widget>[
                  option(
                    value: SchemaConfigSelector._defaultOption,
                    title: defaultConfig != null
                        ? 'Organization default'
                        : 'Standard format',
                    subtitle: defaultConfig != null
                        ? defaultConfig!.label
                        : 'No custom schema',
                    config: defaultConfig,
                  ),
                  for (final SchemaConfig c in configs)
                    option(
                      value: c.label,
                      title: c.label,
                      subtitle: c.isDefault ? 'Default' : null,
                      config: c,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Image icon that opens the schema's reference image in full.
class _SchemaImageButton extends StatelessWidget {
  const _SchemaImageButton({required this.config});

  final SchemaConfig config;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'View schema image',
      icon: const Icon(Icons.image_outlined, size: 20),
      color: AppColors.brandBlue,
      onPressed: () => showDialog<void>(
        context: context,
        builder: (BuildContext context) => _SchemaImageDialog(config: config),
      ),
    );
  }
}

class _SchemaImageDialog extends ConsumerWidget {
  const _SchemaImageDialog({required this.config});

  final SchemaConfig config;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String url = config.imageUrl ?? '';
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
            child: FutureBuilder<String?>(
              future: ref.read(tokenStorageProvider).getToken(),
              builder: (BuildContext context, AsyncSnapshot<String?> snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const SizedBox(
                    height: 220,
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final String? token = snap.data?.trim();
                return Container(
                  color: AppColors.offWhite,
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.7,
                  ),
                  child: InteractiveViewer(
                    maxScale: 5,
                    child: Image.network(
                      url,
                      fit: BoxFit.contain,
                      headers: token == null || token.isEmpty
                          ? null
                          : <String, String>{'Authorization': 'Bearer $token'},
                      loadingBuilder: (_, Widget child, ImageChunkEvent? p) =>
                          p == null
                          ? child
                          : const SizedBox(
                              height: 220,
                              child: Center(child: CircularProgressIndicator()),
                            ),
                      errorBuilder: (_, _, _) => const SizedBox(
                        height: 160,
                        child: Center(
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
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
