import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_flutter/lucide_flutter.dart';

import '../../../../core/models/schema_config_models.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/services/token_storage.dart';
import '../../../../core/utils/file_picker_util.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/tmz_button.dart';
import '../../../../core/widgets/tmz_input.dart';
import '../../../../core/widgets/tmz_sheets.dart';
import '../../../auth/application/auth_notifier.dart';
import '../../data/verification_repository.dart';

/// Settings → Custom Schemas. The organization's dynamic schema
/// configurations (`/auth/organizations/{org_id}/schema-configs`,
/// dynamic_schema_flutter_trumarkz.md §15–§16): list, create from a pasted
/// sample record, register an existing Dhiway space/schema pair, edit (new
/// version), upload an image and deactivate.
///
/// Defaults are chosen in Dhiway Spaces only; `is_default` is shown here
/// read-only and the schema-config set-default endpoint is never called.
///
/// Configurations a SuperAdmin created or last edited can't be edited or
/// switched off here (the backend answers 403), but the organization may
/// still upload or replace their image.
///
/// Styled like the other Settings sub-pages (white app bar, bordered cards).
/// These pages sit inside the org shell, so scroll content keeps clearance
/// for the floating bottom nav.
class SchemaConfigsPage extends ConsumerStatefulWidget {
  const SchemaConfigsPage({super.key});

  @override
  ConsumerState<SchemaConfigsPage> createState() => _SchemaConfigsPageState();
}

const Color _navy = Color(0xFF1B3387);
const Color _ink = Color(0xFF0F172A);
const Color _rowTitle = Color(0xFF202124);
const Color _muted = Color(0xFF64748B);
const Color _hairline = Color(0xFFF1F5F9);

/// Room for the floating bottom nav pill (71px) plus breathing space.
const double _navClearance = 120;

/// Semantic fields `input_map` may target per space type (backend
/// `INPUT_SEMANTIC_FIELDS`). `warrenty_period` is the API's real spelling.
const Map<String, List<String>> _semanticFields = <String, List<String>>{
  'human': <String>[
    'full_name',
    'email',
    'phone_number',
    'dob',
    'dl_number',
    'nationality',
  ],
  'product': <String>['product_name', 'model_no', 'brand', 'sku_no'],
  'warranty': <String>[
    'product_name',
    'model_no',
    'brand',
    'manufactured_by',
    'manufactured_date',
    'warrenty_period',
    'coverage',
    'product_details',
  ],
};

const Map<String, String> _spaceTypeLabels = <String, String>{
  'human': 'People',
  'product': 'Product',
  'warranty': 'Warranty',
};

const Map<String, IconData> _spaceTypeIcons = <String, IconData>{
  'human': Icons.badge_outlined,
  'product': Icons.inventory_2_outlined,
  'warranty': Icons.verified_outlined,
};

const Map<String, String> _exampleRecords = <String, String>{
  'human':
      '{\n  "name": "Asha Rao",\n  "email": "asha@example.com",\n'
      '  "phone": "+919800000000",\n  "employee_id": "EMP-1042"\n}',
  'product':
      '{\n  "product_name": "Steel Bottle",\n  "sku_no": "SB-750",\n'
      '  "brand": "Acme",\n  "colour": "Silver"\n}',
  'warranty':
      '{\n  "product_name": "Air Purifier",\n  "model_no": "AP-200",\n'
      '  "warrenty_period": "24 months"\n}',
};

/// Route `extra` for [SchemaConfigEditorPage].
class SchemaConfigEditorArgs {
  const SchemaConfigEditorArgs({
    this.existing,
    this.registered = const <SchemaConfig>[],
    this.prefillSpaceId,
    this.prefillSchemaId,
    this.prefillSpaceType,
  });

  /// Editing saves a new version; null registers version 1.
  final SchemaConfig? existing;

  /// The organization's configs, used to flag a pair that is already
  /// registered before the request goes out.
  final List<SchemaConfig> registered;

  /// Prefilled IDs for registering an existing Dhiway space. No backend API
  /// lists unregistered Dhiway Spaces yet, so nothing in the app passes
  /// these today; a caller that gets such a list can open the editor with
  /// them.
  final String? prefillSpaceId;
  final String? prefillSchemaId;
  final String? prefillSpaceType;
}

String _shortId(String id) => id.length <= 14
    ? id
    : '${id.substring(0, 6)}…${id.substring(id.length - 6)}';

String _orgId(WidgetRef ref) =>
    ref.read(authNotifierProvider).valueOrNull?.userProfile?.id ?? '';

PreferredSizeWidget _settingsAppBar(
  BuildContext context, {
  required String title,
  List<Widget> actions = const <Widget>[],
  VoidCallback? onBack,
}) {
  return AppBar(
    backgroundColor: Colors.white,
    elevation: 0,
    scrolledUnderElevation: 0,
    leading: IconButton(
      onPressed: onBack ?? () => context.pop(),
      icon: const Icon(Icons.chevron_left_rounded, color: _ink),
    ),
    title: Text(
      title,
      style: const TextStyle(
        fontFamily: 'Inter',
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: _ink,
      ),
    ),
    actions: actions,
  );
}

class _SchemaConfigsPageState extends ConsumerState<SchemaConfigsPage> {
  AsyncValue<List<SchemaConfig>> _configs = const AsyncLoading();
  bool _showInactive = false;
  final Set<String> _busy = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final String orgId = _orgId(ref);
    if (orgId.isEmpty) {
      setState(
        () => _configs = AsyncError(
          const ApiException(
            statusCode: null,
            message: 'Sign in again to manage schemas.',
          ),
          StackTrace.current,
        ),
      );
      return;
    }
    try {
      final List<SchemaConfig> list = await ref
          .read(verificationRepositoryProvider)
          .getSchemaConfigs(orgId: orgId, activeOnly: false);
      if (!mounted) return;
      setState(() => _configs = AsyncData(list));
    } catch (e, st) {
      if (!mounted) return;
      setState(() => _configs = AsyncError(e, st));
    }
    // Upload screens read the cached active list for the default schema.
    for (final String type in _semanticFields.keys) {
      ref.invalidate(schemaConfigsProvider('$orgId::$type'));
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openEditor({SchemaConfig? existing}) async {
    // A real shell route, so the bottom nav (Dashboard/Profile) still works.
    final bool? saved = await context.push<bool>(
      AppRouter.settingsSchemaEditorPath,
      extra: SchemaConfigEditorArgs(
        existing: existing,
        registered: _configs.valueOrNull ?? const <SchemaConfig>[],
      ),
    );
    if (saved == true) await _load();
  }

  Future<void> _showSchemaInfo() => showDialog<void>(
    context: context,
    barrierColor: const Color(0x330F172A),
    builder: (BuildContext dialogContext) => Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 20, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 38,
                  height: 38,
                  decoration: const BoxDecoration(
                    color: Color(0xFFEFF3FF),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.info_outline_rounded, color: _navy),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'About custom schemas',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: _ink,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  icon: const Icon(Icons.close_rounded),
                  color: _muted,
                  tooltip: 'Close',
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.only(top: 18, right: 6),
              child: _SchemaInfoContent(),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                style: FilledButton.styleFrom(
                  backgroundColor: _navy,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'Got it',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _run(
    SchemaConfig config,
    Future<void> Function() action,
    String success,
  ) async {
    if (_busy.contains(config.id)) return;
    setState(() => _busy.add(config.id));
    try {
      await action();
      _toast(success);
    } on ApiException catch (e) {
      _toast(switch (e.statusCode) {
        404 => 'This schema no longer exists. Refreshing…',
        409 => '${e.message}\nPlease try again.',
        _ => e.message,
      });
    } catch (_) {
      _toast('Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _busy.remove(config.id));
      await _load();
    }
  }

  Future<void> _deactivate(SchemaConfig config) async {
    final bool confirmed = await showConfirmSheet(
      context,
      icon: LucideIcons.archive,
      tone: AppColors.danger,
      title: 'Switch off "${config.label}"?',
      message:
          'New batches can no longer use this schema. Batches already '
          'created with it keep working.',
      confirmLabel: 'Switch off',
    );
    if (!confirmed) return;
    await _run(
      config,
      () => ref
          .read(verificationRepositoryProvider)
          .deactivateSchemaConfig(orgId: _orgId(ref), configId: config.id),
      '"${config.label}" switched off.',
    );
  }

  Future<void> _uploadImage(SchemaConfig config) async {
    if (_busy.contains(config.id)) return;
    final PickedFile? file = await FilePickerUtil.pickImage();
    if (file == null) return;
    const Set<String> allowed = <String>{'png', 'jpg', 'jpeg', 'webp'};
    if (!allowed.contains(file.extension.toLowerCase())) {
      _toast('Choose a PNG, JPEG, or WebP image.');
      return;
    }
    if (file.bytes.length > 5 * 1024 * 1024) {
      _toast('Image must be 5 MB or smaller.');
      return;
    }
    setState(() => _busy.add(config.id));
    try {
      final SchemaConfig updated = await ref
          .read(verificationRepositoryProvider)
          .uploadSchemaConfigImage(
            orgId: _orgId(ref),
            configId: config.id,
            bytes: file.bytes,
            fileName: file.name,
            extension: file.extension,
          );
      // A replaced image may keep the same URL: drop the cached bytes for
      // both the old and the returned URL so the new image is fetched.
      final String? newUrl = updated.imageUrl;
      for (final String? url in <String?>{config.imageUrl, newUrl}) {
        if (url != null) {
          PaintingBinding.instance.imageCache.evict(NetworkImage(url));
        }
      }
      if (!mounted) return;
      final List<SchemaConfig>? current = _configs.valueOrNull;
      if (current != null && newUrl != null) {
        setState(
          () => _configs = AsyncData(<SchemaConfig>[
            for (final SchemaConfig c in current)
              c.id == config.id
                  ? c.copyWith(
                      imageUrl: newUrl,
                      imageContentType: updated.imageContentType,
                      imageUpdatedAt:
                          updated.imageUpdatedAt ??
                          DateTime.now().toIso8601String(),
                    )
                  : c,
          ]),
        );
      }
      _toast(
        config.imageUrl == null
            ? 'Schema image added.'
            : 'Schema image replaced.',
      );
      // Pick up any other server-side changes in the background.
      unawaited(_load());
    } on ApiException catch (error) {
      _toast(switch (error.statusCode) {
        403 => 'You can only change images for your organization\'s schemas.',
        404 => 'This schema no longer exists. Refreshing…',
        413 => 'Image must be 5 MB or smaller.',
        415 => 'Choose a PNG, JPEG, or WebP image.',
        _ => error.message,
      });
      if (error.statusCode == 404) unawaited(_load());
    } catch (_) {
      _toast('Couldn\'t upload the image. Please try again.');
    } finally {
      if (mounted) setState(() => _busy.remove(config.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: _settingsAppBar(
        context,
        title: 'Custom Schemas',
        actions: <Widget>[
          IconButton(
            onPressed: _showSchemaInfo,
            icon: const Icon(Icons.info_outline_rounded),
            color: _navy,
            tooltip: 'About custom schemas',
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: _navy,
                backgroundColor: AppColors.blueTint,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: () => _openEditor(),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text(
                'New',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
      body: _configs.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object err, _) => ListView(
          padding: _listPadding(context),
          children: <Widget>[
            _EmptyCard(
              icon: Icons.cloud_off_outlined,
              title: 'Could not load schemas',
              message: err is ApiException ? err.message : '$err',
              actionLabel: 'Try again',
              onAction: _load,
            ),
          ],
        ),
        data: _list,
      ),
    );
  }

  EdgeInsets _listPadding(BuildContext context) => EdgeInsets.fromLTRB(
    16,
    8,
    16,
    24 + MediaQuery.viewPaddingOf(context).bottom + _navClearance,
  );

  Widget _list(List<SchemaConfig> all) {
    final List<SchemaConfig> visible = all
        .where((SchemaConfig c) => _showInactive || c.isActive)
        .toList();
    final int inactiveCount = all.where((SchemaConfig c) => !c.isActive).length;

    return RefreshIndicator(
      color: _navy,
      onRefresh: _load,
      child: ListView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: _listPadding(context),
        children: <Widget>[
          if (visible.isEmpty)
            _EmptyCard(
              icon: Icons.schema_outlined,
              title: 'No custom schemas yet',
              message:
                  'Batches use the standard layout. Register an existing '
                  'Dhiway schema with one sample record to use your own '
                  'fields.',
              actionLabel: 'Register schema',
              onAction: () => _openEditor(),
            ),
          for (final String type in _semanticFields.keys)
            if (visible.any(
              (SchemaConfig c) => c.spaceType == type,
            )) ...<Widget>[
              _SectionTitle(_spaceTypeLabels[type] ?? type),
              _Card(
                child: Column(
                  children: <Widget>[
                    for (final (int i, SchemaConfig c)
                        in visible
                            .where((SchemaConfig c) => c.spaceType == type)
                            .indexed) ...<Widget>[
                      if (i > 0) const Divider(height: 1, color: _hairline),
                      _SchemaRow(
                        config: c,
                        busy: _busy.contains(c.id),
                        onEdit: () => _openEditor(existing: c),
                        onUploadImage: () => _uploadImage(c),
                        onDeactivate: () => _deactivate(c),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],
          if (inactiveCount > 0)
            Center(
              child: TextButton(
                style: TextButton.styleFrom(foregroundColor: _muted),
                onPressed: () => setState(() => _showInactive = !_showInactive),
                child: Text(
                  _showInactive
                      ? 'Hide switched-off schemas'
                      : 'Show switched-off schemas ($inactiveCount)',
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SchemaRow extends ConsumerWidget {
  const _SchemaRow({
    required this.config,
    required this.busy,
    required this.onEdit,
    required this.onUploadImage,
    required this.onDeactivate,
  });

  final SchemaConfig config;
  final bool busy;
  final VoidCallback onEdit;
  final VoidCallback onUploadImage;
  final VoidCallback onDeactivate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool editable = config.isActive && !config.isSuperAdminManaged;
    final int fields = config.localFields.length;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: editable && !busy ? onEdit : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 15, 10, 15),
          child: Row(
            children: <Widget>[
              _SchemaImage(config: config),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      config.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        height: 20 / 15,
                        color: config.isActive
                            ? _rowTitle
                            : const Color(0xFF9CA3AF),
                      ),
                    ),
                    if (config.outputMapSources.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 3),
                      Text(
                        'Output mapping: ${config.outputMapSources.values.toSet().join(', ')}',
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 11,
                          color: Color(0xFF94A3B8),
                        ),
                      ),
                    ],
                    const SizedBox(height: 3),
                    Text(
                      'For ${(_spaceTypeLabels[config.spaceType] ?? config.spaceType).toLowerCase()} batches • '
                      '$fields field${fields == 1 ? '' : 's'} • v${config.version}',
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                    if (config.schemaId.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 3),
                      Text(
                        'Dhiway schema ${_shortId(config.schemaId)}'
                        '${config.spaceId.isEmpty ? '' : ' • space ${_shortId(config.spaceId)}'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 11,
                          color: Color(0xFF94A3B8),
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: <Widget>[
                        const _Tag(
                          'Registered',
                          bg: AppColors.blueTint,
                          fg: _navy,
                        ),
                        if (config.isDefault)
                          const _Tag(
                            'Default (Dhiway Spaces)',
                            bg: AppColors.badgeValidBg,
                            fg: AppColors.badgeValidFg,
                          ),
                        if (!config.isActive)
                          const _Tag(
                            'Switched off',
                            bg: AppColors.badgeManualBg,
                            fg: _muted,
                          ),
                        if (config.isSuperAdminManaged)
                          const _Tag(
                            'Managed by TruMarkZ',
                            bg: AppColors.blueTint,
                            fg: _navy,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (busy)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                PopupMenuButton<String>(
                  tooltip: 'Schema actions',
                  icon: const Icon(
                    Icons.more_horiz_rounded,
                    color: Color(0xFFB3B3B3),
                  ),
                  color: Colors.white,
                  elevation: 6,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  position: PopupMenuPosition.under,
                  onSelected: (String choice) => switch (choice) {
                    'image' => onUploadImage(),
                    'off' => onDeactivate(),
                    _ => onEdit(),
                  },
                  itemBuilder: (BuildContext context) =>
                      <PopupMenuEntry<String>>[
                        PopupMenuItem<String>(
                          value: 'image',
                          child: _MenuRow(
                            Icons.image_outlined,
                            config.imageUrl == null
                                ? 'Upload image'
                                : 'Replace image',
                          ),
                        ),
                        if (editable) ...<PopupMenuEntry<String>>[
                          const PopupMenuItem<String>(
                            value: 'edit',
                            child: _MenuRow(Icons.edit_outlined, 'Edit schema'),
                          ),
                          const PopupMenuItem<String>(
                            value: 'off',
                            child: _MenuRow(
                              Icons.archive_outlined,
                              'Switch off',
                              danger: true,
                            ),
                          ),
                        ],
                      ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow(this.icon, this.label, {this.danger = false});

  final IconData icon;
  final String label;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final Color color = danger ? AppColors.danger : _rowTitle;
    return Row(
      children: <Widget>[
        Icon(icon, size: 20, color: danger ? AppColors.danger : _navy),
        const SizedBox(width: 12),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }
}

/// Details shown from the info button in the app bar.
class _SchemaInfoContent extends StatelessWidget {
  const _SchemaInfoContent();

  @override
  Widget build(BuildContext context) {
    Widget point(IconData icon, String title, String text) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 18, color: _navy),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: <InlineSpan>[
                  TextSpan(
                    text: '$title ',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _rowTitle,
                    ),
                  ),
                  TextSpan(text: text),
                ],
              ),
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 12.5,
                height: 1.4,
                color: _muted,
              ),
            ),
          ),
        ],
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Text(
          'They decide which details each record in a batch carries — '
          'for example an employee ID or a product colour — on top of '
          'TruMarkZ\'s standard fields.',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 12.5,
            height: 1.4,
            color: _muted,
          ),
        ),
        point(
          Icons.category_outlined,
          'One type each:',
          'a schema is for People, Product or Warranty batches.',
        ),
        point(
          Icons.link_rounded,
          'Registers existing IDs:',
          'a schema uses a space ID and schema ID that already exist on '
              'Dhiway. Nothing new is created on Dhiway.',
        ),
        point(
          Icons.star_outline_rounded,
          'Defaults live in Dhiway Spaces:',
          'choose your default People, Product and Warranty schemas there. '
              'New batches of that type use it automatically.',
        ),
        point(
          Icons.table_view_outlined,
          'Uploads follow it:',
          'Excel templates and uploads use its fields.',
        ),
      ],
    );
  }
}

/// Schema images are protected by the organization bearer token, so they are
/// fetched with it. Organizations upload or replace them from the row menu,
/// including on SuperAdmin-created configurations.
class _SchemaImage extends ConsumerWidget {
  const _SchemaImage({required this.config});

  final SchemaConfig config;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Widget fallback = Icon(
      _spaceTypeIcons[config.spaceType] ?? Icons.schema_outlined,
      size: 18,
      color: config.isActive ? _navy : const Color(0xFF9CA3AF),
    );
    return Container(
      width: 34,
      height: 34,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      alignment: Alignment.center,
      child: config.imageUrl == null
          ? fallback
          : FutureBuilder<String?>(
              future: ref.read(tokenStorageProvider).getToken(),
              builder: (BuildContext context, AsyncSnapshot<String?> snapshot) {
                final String? token = snapshot.data?.trim();
                return Image.network(
                  config.imageUrl!,
                  // Rebuild (and refetch) when the image is replaced.
                  key: ValueKey<String>(
                    '${config.imageUrl}|${config.imageUpdatedAt ?? ''}',
                  ),
                  width: 34,
                  height: 34,
                  fit: BoxFit.cover,
                  headers: token == null || token.isEmpty
                      ? null
                      : <String, String>{'Authorization': 'Bearer $token'},
                  errorBuilder: (_, _, _) => fallback,
                );
              },
            ),
    );
  }
}

/// Settings → Custom Schemas → Register / Edit (route
/// [AppRouter.settingsSchemaEditorPath], `extra` = [SchemaConfigEditorArgs]).
///
/// Registering only records an existing Dhiway space/schema pair; it never
/// creates anything on Dhiway. Editing saves a new version with the same
/// IDs.
class SchemaConfigEditorPage extends ConsumerStatefulWidget {
  const SchemaConfigEditorPage({
    super.key,
    this.args = const SchemaConfigEditorArgs(),
  });

  final SchemaConfigEditorArgs args;

  @override
  ConsumerState<SchemaConfigEditorPage> createState() =>
      _SchemaConfigEditorPageState();
}

const JsonEncoder _prettyJson = JsonEncoder.withIndent('  ');

const String _dhiwaySchemaHint =
    '{\n  "title": "Staff credential",\n  "properties": {\n'
    '    "name": { "type": "string" }\n  }\n}';

class _SchemaConfigEditorPageState
    extends ConsumerState<SchemaConfigEditorPage> {
  late String _spaceType;
  late final TextEditingController _label;
  late final TextEditingController _schemaId;
  late final TextEditingController _spaceId;
  final TextEditingController _sample = TextEditingController();
  final TextEditingController _dhiwaySchema = TextEditingController();
  final Map<String, TextEditingController> _mapping =
      <String, TextEditingController>{};

  /// Saved values as first shown, so unchanged boxes are not resent.
  String _initialSample = '';
  String _initialDhiwaySchema = '';

  /// Set only by the explicit "Remove" action.
  bool _clearDhiwaySchema = false;

  bool _saving = false;

  /// The server accepted the save but returned warnings; another tap must
  /// not save a second version.
  bool _saved = false;
  bool _showAdvanced = false;
  String? _labelError;
  String? _schemaIdError;
  String? _spaceIdError;
  String? _sampleError;
  String? _dhiwaySchemaError;
  List<String> _inlineWarnings = const <String>[];
  List<String> _serverErrors = const <String>[];

  SchemaConfig? get _existing => widget.args.existing;
  bool get _editing => _existing != null;

  /// Registered IDs never change on a new version.
  bool get _schemaIdLocked => _existing?.schemaId.isNotEmpty == true;
  bool get _spaceIdLocked => _existing?.spaceId.isNotEmpty == true;

  bool get _prefilled =>
      !_editing &&
      ((widget.args.prefillSchemaId ?? '').trim().isNotEmpty ||
          (widget.args.prefillSpaceId ?? '').trim().isNotEmpty);

  bool get _hasSavedDhiwaySchema => _existing?.dhiwaySchema != null;

  @override
  void initState() {
    super.initState();
    final SchemaConfig? c = _existing;
    final String prefillType = (widget.args.prefillSpaceType ?? '')
        .trim()
        .toLowerCase();
    _spaceType = c?.spaceType.isNotEmpty == true
        ? c!.spaceType
        : (_semanticFields.containsKey(prefillType) ? prefillType : 'human');
    _label = TextEditingController(text: c?.label ?? '');
    _schemaId = TextEditingController(
      text: c?.schemaId ?? widget.args.prefillSchemaId?.trim() ?? '',
    );
    _spaceId = TextEditingController(
      text: c?.spaceId ?? widget.args.prefillSpaceId?.trim() ?? '',
    );
    _initialSample = c?.sampleRecord == null
        ? ''
        : _prettyJson.convert(c!.sampleRecord);
    _sample.text = _initialSample;
    _initialDhiwaySchema = c?.dhiwaySchema == null
        ? ''
        : _prettyJson.convert(c!.dhiwaySchema);
    _dhiwaySchema.text = _initialDhiwaySchema;
    // Live "already registered" hint while typing IDs.
    _schemaId.addListener(_onIdsChanged);
    _spaceId.addListener(_onIdsChanged);
    _resetMapping();
    _showAdvanced = _mapping.values.any(
      (TextEditingController t) => t.text.isNotEmpty,
    );
  }

  void _onIdsChanged() {
    if (mounted && !_editing) setState(() {});
  }

  /// Input mapping holds only the user's own choices; nothing is guessed.
  /// Saved keys outside the known semantic list are kept, so a new version
  /// doesn't silently drop them.
  void _resetMapping() {
    for (final TextEditingController c in _mapping.values) {
      c.dispose();
    }
    _mapping.clear();
    final SchemaConfig? existing = _existing;
    final Map<String, dynamic> saved =
        existing != null && existing.spaceType == _spaceType
        ? existing.inputMap
        : const <String, dynamic>{};
    for (final String field in <String>{
      ..._semanticFields[_spaceType]!,
      ...saved.keys,
    }) {
      _mapping[field] = TextEditingController(
        text: saved[field]?.toString() ?? '',
      );
    }
  }

  @override
  void dispose() {
    _label.dispose();
    _schemaId.dispose();
    _spaceId.dispose();
    _sample.dispose();
    _dhiwaySchema.dispose();
    for (final TextEditingController c in _mapping.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Another active config that already registers the typed pair.
  SchemaConfig? get _duplicate {
    if (_editing) return null;
    final String schemaId = _schemaId.text.trim();
    final String spaceId = _spaceId.text.trim();
    if (schemaId.isEmpty || spaceId.isEmpty) return null;
    for (final SchemaConfig c in widget.args.registered) {
      if (c.isActive && c.registers(spaceId: spaceId, schemaId: schemaId)) {
        return c;
      }
    }
    return null;
  }

  /// One JSON object, verbatim; null when [raw] is blank.
  static Map<String, dynamic>? _parseObject(String raw, String example) {
    final String text = raw.trim();
    if (text.isEmpty) return null;
    final dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw const FormatException(
        'This isn\'t valid JSON. Check quotes, commas and brackets.',
      );
    }
    if (decoded is! Map) {
      throw FormatException('Paste one JSON object, like $example.');
    }
    return Map<String, dynamic>.from(decoded);
  }

  List<String> _describeError(ApiException e) {
    final String detail = e.message.trim();
    final String lower = detail.toLowerCase();
    final bool duplicate =
        !_editing &&
        (e.statusCode == 409 ||
            (e.statusCode == 400 &&
                lower.contains('already') &&
                (lower.contains('regist') || lower.contains('exist'))));
    if (duplicate) {
      return <String>[
        'This Dhiway schema is already registered for your organization. '
            'Edit the existing schema to save a new version instead.',
        if (detail.isNotEmpty) detail,
      ];
    }
    return switch (e.statusCode) {
      403 =>
        _editing
            ? <String>[
                'This schema is managed by TruMarkZ, so your organization '
                    'can\'t save new versions of it. You can still change '
                    'its image from the schema list.',
              ]
            : <String>[detail],
      404 => <String>[
        'This schema no longer exists. Go back and refresh the list.',
      ],
      409 => <String>[
        'This schema was changed somewhere else while you were editing. '
            'Go back, refresh and try again.',
        if (detail.isNotEmpty) detail,
      ],
      _ => e.errors.isNotEmpty ? e.errors : <String>[detail],
    };
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_saved) {
      context.pop(true);
      return;
    }
    final String label = _label.text.trim();
    final String schemaId = _schemaIdLocked
        ? _existing!.schemaId
        : _schemaId.text.trim();
    final String spaceId = _spaceIdLocked
        ? _existing!.spaceId
        : _spaceId.text.trim();

    // Sample record: unchanged or blank keeps the saved fields.
    Map<String, dynamic>? sample;
    String? sampleError;
    final String sampleText = _sample.text.trim();
    if (!(_editing && sampleText == _initialSample.trim())) {
      try {
        sample = _parseObject(sampleText, '{"name": …}');
      } on FormatException catch (e) {
        sampleError = e.message;
      }
    }
    if (sampleError == null && !_editing && sample == null) {
      sampleError = 'Paste one sample record so we can find its fields.';
    }

    // Dhiway schema: blank or unchanged keeps the saved JSON; only the
    // explicit Remove action clears it.
    Map<String, dynamic>? dhiwaySchema;
    String? dhiwayError;
    final String dhiwayText = _dhiwaySchema.text.trim();
    if (!_clearDhiwaySchema &&
        !(_editing && dhiwayText == _initialDhiwaySchema.trim())) {
      try {
        dhiwaySchema = _parseObject(dhiwayText, '{"properties": …}');
      } on FormatException catch (e) {
        dhiwayError = e.message;
      }
    }

    final SchemaConfig? duplicate = _duplicate;
    setState(() {
      _labelError = label.isEmpty ? 'Give the schema a name.' : null;
      _schemaIdError = schemaId.isEmpty
          ? 'Enter the existing Dhiway schema ID.'
          : null;
      _spaceIdError = !_editing && spaceId.isEmpty
          ? 'Enter the existing Dhiway space ID.'
          : null;
      _sampleError = sampleError;
      _dhiwaySchemaError = dhiwayError;
      _serverErrors = duplicate == null
          ? const <String>[]
          : <String>[
              'This space ID and schema ID are already registered as '
                  '"${duplicate.label}". Edit that schema to save a new '
                  'version instead.',
            ];
    });
    if (_labelError != null ||
        _schemaIdError != null ||
        _spaceIdError != null ||
        sampleError != null ||
        dhiwayError != null ||
        duplicate != null) {
      return;
    }

    final Map<String, dynamic> inputMap = <String, dynamic>{
      for (final MapEntry<String, TextEditingController> e in _mapping.entries)
        if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
    };
    final VerificationRepository repo = ref.read(
      verificationRepositoryProvider,
    );
    final String orgId = _orgId(ref);
    setState(() => _saving = true);
    try {
      final SchemaConfigSaveResponse res = _editing
          ? await repo.createSchemaConfigVersion(
              orgId: orgId,
              configId: _existing!.id,
              spaceType: _spaceType,
              schemaVariant: '',
              schemaId: schemaId,
              spaceId: spaceId,
              label: label,
              sampleRecord: sample,
              dhiwaySchema: dhiwaySchema,
              clearDhiwaySchema: _clearDhiwaySchema,
              inputMap: inputMap,
              // Keep output mappings this screen doesn't edit.
              outputMap: _existing!.outputMap,
            )
          : await repo.createSchemaConfig(
              orgId: orgId,
              spaceType: _spaceType,
              schemaVariant: '',
              schemaId: schemaId,
              spaceId: spaceId,
              label: label,
              sampleRecord: sample,
              dhiwaySchema: dhiwaySchema,
              // Nothing matched by hand: let the server link exact names.
              inputMap: inputMap.isEmpty ? null : inputMap,
            );
      if (!mounted) return;
      final List<String> warnings = <String>[
        ...res.warnings,
        ...res.warningDetails.map((SchemaWarningDetail warning) {
          final String fields = warning.fields.isEmpty
              ? ''
              : ' (${warning.fields.join(', ')})';
          return '${warning.message}$fields';
        }),
      ].where((String value) => value.trim().isNotEmpty).toList();
      if (warnings.isNotEmpty) {
        setState(() {
          _saved = true;
          _inlineWarnings = warnings;
        });
      } else {
        context.pop(true);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _serverErrors = _describeError(e));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Something went wrong. Please try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _note(String text, {Color color = _muted}) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      text,
      style: TextStyle(
        fontFamily: 'Inter',
        fontSize: 12,
        height: 1.4,
        color: color,
      ),
    ),
  );

  Widget _registrationStatus() {
    if (_editing) {
      return _note('Registered Dhiway IDs stay the same on every version.');
    }
    if (_schemaId.text.trim().isEmpty || _spaceId.text.trim().isEmpty) {
      return _note(
        'Use the IDs exactly as they exist on Dhiway. Nothing is created on '
        'Dhiway and the IDs are never changed.',
      );
    }
    final SchemaConfig? duplicate = _duplicate;
    return duplicate == null
        ? _note(
            'Not registered yet — this pair will be registered.',
            color: AppColors.badgeValidFg,
          )
        : _note(
            'Already registered as "${duplicate.label}".',
            color: AppColors.danger,
          );
  }

  @override
  Widget build(BuildContext context) {
    final double bottom = MediaQuery.viewPaddingOf(context).bottom;
    final bool locked = _saving || _saved;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: _settingsAppBar(
        context,
        title: _editing ? 'Edit Schema' : 'Register Schema',
        onBack: () => context.pop(_saved),
      ),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: ListView(
          physics: const BouncingScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + bottom + _navClearance),
          children: <Widget>[
            if (_serverErrors.isNotEmpty || _inlineWarnings.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _Card(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (_serverErrors.isNotEmpty) ...<Widget>[
                        Text(
                          _editing
                              ? 'Couldn\'t save the new version'
                              : 'Couldn\'t register this schema',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.danger,
                          ),
                        ),
                        for (final String error in _serverErrors)
                          Text(
                            '• $error',
                            style: const TextStyle(color: AppColors.danger),
                          ),
                      ],
                      if (_inlineWarnings.isNotEmpty) ...<Widget>[
                        const Text(
                          'Saved with mapping warnings',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: _navy,
                          ),
                        ),
                        for (final String warning in _inlineWarnings)
                          Text('• $warning'),
                      ],
                    ],
                  ),
                ),
              ),
            if (_prefilled)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _Card(
                  padding: const EdgeInsets.all(14),
                  child: const Text(
                    'IDs prefilled from an unregistered Dhiway space. Check '
                    'them, then register to use this space here.',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12.5,
                      height: 1.4,
                      color: _muted,
                    ),
                  ),
                ),
              ),
            const _SectionTitle('Used for'),
            _TypeSelector(
              value: _spaceType,
              locked: _editing || locked,
              onChanged: (String t) => setState(() {
                _spaceType = t;
                _resetMapping();
              }),
            ),
            if (_editing)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'The type can\'t change on a new version.',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    color: _muted,
                  ),
                ),
              ),
            const SizedBox(height: 24),
            const _SectionTitle('Details'),
            _Card(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  TMZInput(
                    label: 'Schema name',
                    hint: 'e.g. Staff onboarding',
                    controller: _label,
                    enabled: !locked,
                    errorText: _labelError,
                  ),
                  const SizedBox(height: 14),
                  TMZInput(
                    label: 'Existing Dhiway space ID',
                    hint: 'Space ID',
                    controller: _spaceId,
                    enabled: !locked && !_spaceIdLocked,
                    errorText: _spaceIdError,
                  ),
                  const SizedBox(height: 14),
                  TMZInput(
                    label: 'Existing Dhiway schema ID',
                    hint: 'Schema ID',
                    controller: _schemaId,
                    enabled: !locked && !_schemaIdLocked,
                    errorText: _schemaIdError,
                  ),
                  _registrationStatus(),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _Card(
              child: _ToggleRow(
                icon: Icons.star_outline_rounded,
                title: 'Default schema',
                subtitle: _editing
                    ? (_existing!.isDefault
                          ? 'This is your default for '
                                '${(_spaceTypeLabels[_spaceType] ?? '').toLowerCase()} '
                                'batches. Change defaults in Dhiway Spaces.'
                          : 'Not the default. Choose defaults in Dhiway Spaces.')
                    : 'Choose defaults in Dhiway Spaces after registering.',
                value: _existing?.isDefault ?? false,
                // Read-only: defaults are managed in Dhiway Spaces.
                onChanged: null,
              ),
            ),
            const SizedBox(height: 24),
            Row(
              children: <Widget>[
                const Expanded(child: _SectionTitle('Sample record')),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: _navy,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: locked
                      ? null
                      : () => setState(
                          () => _sample.text = _exampleRecords[_spaceType]!,
                        ),
                  child: const Text('Use example'),
                ),
              ],
            ),
            _Card(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    _editing
                        ? (_initialSample.isEmpty
                              ? 'Optional. Paste a new record to replace the '
                                    'fields, or leave it empty to keep them.'
                              : 'This is the saved sample. Leave it as is to '
                                    'keep the fields, or paste a new record to '
                                    'replace them.')
                        : 'Paste one record as JSON. Its fields become this '
                              'schema\'s fields.',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12.5,
                      height: 1.4,
                      color: _muted,
                    ),
                  ),
                  if (_editing)
                    _note('Saved fields: ${_existing!.localFields.length}'),
                  const SizedBox(height: 12),
                  _CodeBox(
                    controller: _sample,
                    enabled: !locked,
                    errorText: _sampleError,
                    hint: _exampleRecords[_spaceType]!,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Row(
              children: <Widget>[
                const Expanded(child: _SectionTitle('Dhiway schema JSON')),
                if (_hasSavedDhiwaySchema)
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: _clearDhiwaySchema
                          ? _navy
                          : AppColors.danger,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: locked
                        ? null
                        : () => setState(() {
                            _clearDhiwaySchema = !_clearDhiwaySchema;
                            _dhiwaySchemaError = null;
                            _dhiwaySchema.text = _clearDhiwaySchema
                                ? ''
                                : _initialDhiwaySchema;
                          }),
                    child: Text(_clearDhiwaySchema ? 'Undo remove' : 'Remove'),
                  ),
              ],
            ),
            _Card(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    _clearDhiwaySchema
                        ? 'The saved Dhiway schema will be removed when you '
                              'save this version.'
                        : _hasSavedDhiwaySchema
                        ? 'The saved Dhiway schema is shown below. Leave it '
                              'unchanged or empty to keep it, or edit it to '
                              'save a new one.'
                        : 'Optional. Paste the Dhiway schema definition as '
                              'one JSON object.',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12.5,
                      height: 1.4,
                      color: _clearDhiwaySchema ? AppColors.danger : _muted,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _CodeBox(
                    controller: _dhiwaySchema,
                    enabled: !locked && !_clearDhiwaySchema,
                    errorText: _dhiwaySchemaError,
                    hint: _dhiwaySchemaHint,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            _Card(
              child: Column(
                children: <Widget>[
                  _ToggleRow(
                    icon: Icons.link_rounded,
                    title: 'Advanced settings',
                    subtitle:
                        'Set optional field mappings and review advanced '
                        'schema details.',
                    value: _showAdvanced,
                    onChanged: (bool v) => setState(() => _showAdvanced = v),
                  ),
                  if (_showAdvanced)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      child: Column(
                        children: <Widget>[
                          for (final MapEntry<String, TextEditingController> e
                              in _mapping.entries)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: TMZInput(
                                label: e.key.replaceAll('_', ' '),
                                hint: 'Your field name (optional)',
                                controller: e.value,
                                enabled: !locked,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            TMZButton(
              label: _saved
                  ? 'Done'
                  : (_editing ? 'Save new version' : 'Register schema'),
              isLoading: _saving,
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}

class _TypeSelector extends StatelessWidget {
  const _TypeSelector({
    required this.value,
    required this.locked,
    required this.onChanged,
  });

  final String value;
  final bool locked;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        for (final (int i, MapEntry<String, String> t)
            in _spaceTypeLabels.entries.indexed) ...<Widget>[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: _TypeOption(
              icon: _spaceTypeIcons[t.key]!,
              label: t.value,
              selected: value == t.key,
              enabled: !locked || value == t.key,
              onTap: locked ? null : () => onChanged(t.key),
            ),
          ),
        ],
      ],
    );
  }
}

class _TypeOption extends StatelessWidget {
  const _TypeOption({
    required this.icon,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Color fg = selected
        ? _navy
        : (enabled ? _muted : const Color(0xFFCBD5E1));
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      decoration: BoxDecoration(
        color: selected ? const Color(0xFFEFF3FF) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected ? _navy : const Color(0xFFE2E8F0),
          width: selected ? 1.5 : 1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(
              children: <Widget>[
                Icon(icon, color: fg, size: 22),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: fg,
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

/// Multi-line JSON box styled like [TMZInput].
class _CodeBox extends StatefulWidget {
  const _CodeBox({
    required this.controller,
    required this.enabled,
    required this.hint,
    this.errorText,
  });

  final TextEditingController controller;
  final bool enabled;
  final String hint;
  final String? errorText;

  @override
  State<_CodeBox> createState() => _CodeBoxState();
}

class _CodeBoxState extends State<_CodeBox> {
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool hasError = (widget.errorText ?? '').isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            color: AppColors.offWhite,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: hasError
                  ? AppColors.error
                  : (_focus.hasFocus
                        ? AppColors.brandBlue
                        : Colors.transparent),
              width: 1.25,
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: TextField(
            controller: widget.controller,
            focusNode: _focus,
            enabled: widget.enabled,
            minLines: 6,
            maxLines: 14,
            keyboardType: TextInputType.multiline,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 13,
              height: 1.45,
              color: _ink,
            ),
            decoration: InputDecoration(
              border: InputBorder.none,
              hintText: widget.hint,
              hintStyle: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                height: 1.45,
                color: Color(0xFFB0BAC9),
              ),
            ),
          ),
        ),
        if (hasError) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            widget.errorText!,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 12,
              color: AppColors.error,
            ),
          ),
        ],
      ],
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
      child: Row(
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 18, color: _navy),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: _rowTitle,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    height: 1.35,
                    color: Color(0xFF94A3B8),
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: value,
            onChanged: onChanged,
            activeTrackColor: _navy,
            activeThumbColor: Colors.white,
          ),
        ],
      ),
    );
  }
}

/// White card with the Settings hairline border and soft shadow.
class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _hairline),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x0D000000),
            blurRadius: 2,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Grey group heading, as used for "Manage Account" in Settings.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        text,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 16,
          fontWeight: FontWeight.w500,
          height: 22 / 16,
          color: Color(0xFF8A8A8A),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.label, {required this.bg, required this.fg});

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return _Card(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
      child: Column(
        children: <Widget>[
          Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
              color: Color(0xFFEFF3FF),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: _navy, size: 26),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: _ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              height: 1.45,
              color: _muted,
            ),
          ),
          const SizedBox(height: 18),
          TMZButton(label: actionLabel, onPressed: onAction, showShadow: false),
        ],
      ),
    );
  }
}
