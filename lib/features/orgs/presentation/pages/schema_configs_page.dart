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

/// Dhiway fields TruMarkZ fills itself; `output_map` can't target them
/// (the backend answers 400). The backend has more; it stays the authority.
const Set<String> _trumarkzFilledFields = <String>{
  'product_id',
  'created_time',
  'product_image',
  'blow_up_image',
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
    // SuperAdmin-managed schemas still open: the editor explains that only
    // a SuperAdmin can change them. Switching off stays org-only.
    final bool editable = config.isActive;
    final bool canSwitchOff = editable && !config.isSuperAdminManaged;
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
                        ],
                        if (canSwitchOff) ...<PopupMenuEntry<String>>[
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
          Icons.data_object_rounded,
          'One sample JSON:',
          'paste one record and TruMarkZ finds its fields. The sample is '
              'saved, so Edit shows it again.',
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
/// Registering records an existing Dhiway space/schema pair plus **one**
/// pasted sample JSON record; the backend discovers the fields itself.
/// Nothing is created or changed on Dhiway.
///
/// Editing loads the newest version with `GET …/schema-configs/{id}`
/// (following `newer_version_id`) so the saved sample JSON is shown, and
/// saves a new version. A Dhiway schema stored by a SuperAdmin is shown
/// read-only and never sent back.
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

/// Editable copy of one `local_fields[]` entry (advanced settings).
class _FieldDraft {
  _FieldDraft(this.original)
    : required = original.required,
      aliases = TextEditingController(text: original.aliases.join(', ')),
      description = TextEditingController(text: original.description ?? '');

  final SchemaLocalField original;
  bool required;
  final TextEditingController aliases;
  final TextEditingController description;

  List<String> get aliasList => aliases.text
      .split(',')
      .map((String a) => a.trim())
      .where((String a) => a.isNotEmpty)
      .toList();

  bool get changed =>
      required != original.required ||
      description.text.trim() != (original.description ?? '').trim() ||
      aliasList.join('\u0000') != original.aliases.join('\u0000');

  SchemaLocalField toField() {
    final String desc = description.text.trim();
    return original.copyWith(
      required: required,
      aliases: aliasList,
      description: desc.isEmpty ? null : desc,
      clearDescription: desc.isEmpty,
    );
  }

  void dispose() {
    aliases.dispose();
    description.dispose();
  }
}

class _SchemaConfigEditorPageState
    extends ConsumerState<SchemaConfigEditorPage> {
  late String _spaceType;
  late final TextEditingController _label;
  late final TextEditingController _schemaId;
  late final TextEditingController _spaceId;
  final TextEditingController _sample = TextEditingController();
  final Map<String, TextEditingController> _mapping =
      <String, TextEditingController>{};
  final List<_FieldDraft> _fields = <_FieldDraft>[];

  /// `output_map` rows: (field name, Dhiway field name).
  final List<(TextEditingController, TextEditingController)> _outputRows =
      <(TextEditingController, TextEditingController)>[];
  String? _outputMapError;
  final ScrollController _scroll = ScrollController();

  /// The newest saved version being edited (null while registering).
  SchemaConfig? _config;

  /// Saved sample as first shown, so an unchanged editor is not resent.
  String _initialSample = '';

  /// Set only by the explicit "Remove saved sample" action.
  bool _clearSample = false;

  bool _loading = false;

  /// Blocking load failure (wrong organization, deleted schema).
  String? _loadError;

  /// Non-blocking load note (fell back to the list copy).
  String? _loadNote;

  bool _saving = false;

  /// The save succeeded; the result is shown and another tap only closes.
  SchemaConfigSaveResponse? _result;
  SchemaConfig? _resultConfig;
  bool get _saved => _result != null;

  bool _showAdvanced = false;
  String? _labelError;
  String? _schemaIdError;
  String? _spaceIdError;
  String? _sampleError;
  List<String> _serverErrors = const <String>[];

  /// A 409 "not the newest version": offer to load the newest one.
  bool _staleVersion = false;

  bool get _editing => widget.args.existing != null;

  /// Registered IDs never change on a new version.
  bool get _schemaIdLocked => _config?.schemaId.isNotEmpty == true;
  bool get _spaceIdLocked => _config?.spaceId.isNotEmpty == true;

  bool get _prefilled =>
      !_editing &&
      ((widget.args.prefillSchemaId ?? '').trim().isNotEmpty ||
          (widget.args.prefillSpaceId ?? '').trim().isNotEmpty);

  @override
  void initState() {
    super.initState();
    final String prefillType = (widget.args.prefillSpaceType ?? '')
        .trim()
        .toLowerCase();
    _spaceType = _semanticFields.containsKey(prefillType)
        ? prefillType
        : 'human';
    _label = TextEditingController();
    _schemaId = TextEditingController(
      text: widget.args.prefillSchemaId?.trim() ?? '',
    );
    _spaceId = TextEditingController(
      text: widget.args.prefillSpaceId?.trim() ?? '',
    );
    // Live "already registered" hint while typing IDs.
    _schemaId.addListener(_onIdsChanged);
    _spaceId.addListener(_onIdsChanged);
    final SchemaConfig? existing = widget.args.existing;
    if (existing != null) {
      // Show the list copy at once, then replace it with the saved version.
      _apply(existing);
      _loading = true;
      _loadLatest(existing.id);
    } else {
      _resetMapping();
    }
  }

  void _onIdsChanged() {
    if (mounted && !_editing) setState(() {});
  }

  /// `GET …/schema-configs/{id}`, following `newer_version_id`.
  Future<void> _loadLatest(String configId) async {
    setState(() {
      _loading = true;
      _loadError = null;
      _loadNote = null;
    });
    try {
      final SchemaConfig latest = await ref
          .read(verificationRepositoryProvider)
          .getLatestSchemaConfig(orgId: _orgId(ref), configId: configId);
      if (!mounted) return;
      setState(() {
        _apply(latest);
        _staleVersion = false;
        _serverErrors = const <String>[];
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.statusCode == 403) {
          _loadError = 'This schema belongs to another organization.';
        } else if (e.statusCode == 404 &&
            e.message.trim().toLowerCase() != 'not found') {
          _loadError =
              'This schema no longer exists. Go back and refresh the list.';
        } else {
          // Older backend without the single-schema endpoint, or a network
          // problem: keep editing the list copy.
          _loadNote =
              'Couldn\'t load the saved sample JSON (${e.message}). '
              'Showing the details from the schema list.';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _loadNote =
            'Couldn\'t load the saved sample JSON. Showing the details from '
            'the schema list.',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _apply(SchemaConfig c) {
    _config = c;
    if (c.spaceType.isNotEmpty) _spaceType = c.spaceType;
    _label.text = c.label;
    _schemaId.text = c.schemaId;
    _spaceId.text = c.spaceId;
    _initialSample = c.sampleRecord == null
        ? ''
        : _prettyJson.convert(c.sampleRecord);
    _sample.text = _initialSample;
    _clearSample = false;
    _sampleError = null;
    _resetMapping();
    _resetOutputMap();
    for (final _FieldDraft f in _fields) {
      f.dispose();
    }
    _fields
      ..clear()
      ..addAll(c.localFields.map(_FieldDraft.new));
  }

  /// Input mapping holds only the user's own choices; nothing is guessed.
  /// Saved keys outside the known semantic list are kept, so a new version
  /// doesn't silently drop them.
  void _resetMapping() {
    for (final TextEditingController c in _mapping.values) {
      c.dispose();
    }
    _mapping.clear();
    final SchemaConfig? existing = _config;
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

  void _resetOutputMap() {
    for (final (TextEditingController a, TextEditingController b)
        in _outputRows) {
      a.dispose();
      b.dispose();
    }
    _outputRows.clear();
    _outputMapError = null;
    final Map<String, dynamic> saved = _config?.outputMap ?? const {};
    for (final MapEntry<String, dynamic> e in saved.entries) {
      _outputRows.add((
        TextEditingController(text: e.key),
        TextEditingController(text: e.value?.toString() ?? ''),
      ));
    }
  }

  void _addOutputRow() => setState(
    () => _outputRows.add((TextEditingController(), TextEditingController())),
  );

  void _removeOutputRow(int index) => setState(() {
    final (TextEditingController a, TextEditingController b) = _outputRows
        .removeAt(index);
    a.dispose();
    b.dispose();
    _outputMapError = null;
  });

  @override
  void dispose() {
    for (final (TextEditingController a, TextEditingController b)
        in _outputRows) {
      a.dispose();
      b.dispose();
    }
    _label.dispose();
    _schemaId.dispose();
    _spaceId.dispose();
    _sample.dispose();
    _scroll.dispose();
    for (final TextEditingController c in _mapping.values) {
      c.dispose();
    }
    for (final _FieldDraft f in _fields) {
      f.dispose();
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

  /// The sample must be one JSON object (not an array or a string).
  static Map<String, dynamic> _parseSample(String text) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw const FormatException(
        'This isn\'t valid JSON. Check quotes, commas and brackets.',
      );
    }
    if (decoded is List) {
      throw const FormatException(
        'Paste one record as a JSON object ({ … }), not an array.',
      );
    }
    if (decoded is! Map) {
      throw const FormatException(
        'Paste one record as a JSON object ({ … }), not a single value.',
      );
    }
    return Map<String, dynamic>.from(decoded);
  }

  Map<String, String> get _currentInputMap => <String, String>{
    for (final MapEntry<String, TextEditingController> e in _mapping.entries)
      if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
  };

  bool get _inputMapChanged {
    final Map<String, String> current = _currentInputMap;
    final Map<String, dynamic> saved = _config?.inputMap ?? const {};
    final Map<String, String> savedClean = <String, String>{
      for (final MapEntry<String, dynamic> e in saved.entries)
        if ((e.value?.toString() ?? '').trim().isNotEmpty)
          e.key: e.value.toString().trim(),
    };
    if (current.length != savedClean.length) return true;
    return current.entries.any(
      (MapEntry<String, String> e) => savedClean[e.key] != e.value,
    );
  }

  bool get _fieldsChanged => _fields.any((_FieldDraft f) => f.changed);

  /// Rows with both sides filled; half-filled rows are reported by
  /// [_outputMapProblem].
  Map<String, String> get _currentOutputMap => <String, String>{
    for (final (TextEditingController a, TextEditingController b)
        in _outputRows)
      if (a.text.trim().isNotEmpty && b.text.trim().isNotEmpty)
        a.text.trim(): b.text.trim(),
  };

  bool get _outputMapChanged {
    final Map<String, String> current = _currentOutputMap;
    final Map<String, dynamic> saved = _config?.outputMap ?? const {};
    if (current.length != saved.length) return true;
    return current.entries.any(
      (MapEntry<String, String> e) => saved[e.key]?.toString() != e.value,
    );
  }

  String? get _outputMapProblem {
    final Set<String> seen = <String>{};
    for (final (TextEditingController a, TextEditingController b)
        in _outputRows) {
      final String field = a.text.trim();
      final String target = b.text.trim();
      if (field.isEmpty && target.isEmpty) continue;
      if (field.isEmpty || target.isEmpty) {
        return 'Fill both the field name and the Dhiway field name, or '
            'remove the row.';
      }
      if (!seen.add(field)) return '"$field" is mapped more than once.';
      if (_trumarkzFilledFields.contains(target.toLowerCase())) {
        return '"$target" is a Dhiway field TruMarkZ fills itself; map to '
            'another field.';
      }
    }
    return null;
  }

  /// SuperAdmin-created: organizations can't save versions (backend 403).
  bool get _managed => _config?.isSuperAdminManaged == true;

  List<String> _describeError(ApiException e) {
    final String detail = e.message.trim();
    final String lower = detail.toLowerCase();
    switch (e.statusCode) {
      case 400:
        return e.errors.isNotEmpty ? e.errors : <String>[detail];
      case 403:
        return _editing
            ? <String>[
                'Only a SuperAdmin can change this schema. You can still '
                    'change its image from the schema list.',
              ]
            : <String>[
                'You can only register schemas for your own organization.',
              ];
      case 404:
        return <String>[
          'This schema no longer exists. Go back and refresh the list.',
        ];
      case 409:
        if (_editing &&
            (lower.contains('newest') ||
                lower.contains('newer') ||
                lower.contains('latest') ||
                lower.contains('stale') ||
                lower.contains('version'))) {
          return <String>[
            'This isn\'t the newest version of the schema — it was changed '
                'somewhere else. Load the newest version and make your '
                'changes again.',
            if (detail.isNotEmpty) detail,
          ];
        }
        if (lower.contains('name') || lower.contains('label')) {
          return <String>[
            'A schema with this name already exists for this type. Choose '
                'another name.',
            if (detail.isNotEmpty) detail,
          ];
        }
        return <String>[
          _editing
              ? 'This change conflicts with another schema.'
              : 'This Dhiway schema is already registered for your '
                    'organization. Edit the existing schema instead.',
          if (detail.isNotEmpty) detail,
        ];
      case 422:
        return <String>['The request wasn\'t valid JSON. Please try again.'];
      default:
        return e.errors.isNotEmpty ? e.errors : <String>[detail];
    }
  }

  Future<void> _save() async {
    if (_saving || _loading) return;
    if (_saved) {
      context.pop(true);
      return;
    }
    final SchemaConfig? current = _config;
    final String label = _label.text.trim();
    final String schemaId = _schemaIdLocked
        ? current!.schemaId
        : _schemaId.text.trim();
    final String spaceId = _spaceIdLocked
        ? current!.spaceId
        : _spaceId.text.trim();

    // Register always sends the sample. A new version sends it only when it
    // was edited; blank or unchanged keeps the saved sample and fields.
    Map<String, dynamic>? sample;
    String? sampleError;
    final String sampleText = _sample.text.trim();
    final bool sendSample =
        !_clearSample &&
        sampleText.isNotEmpty &&
        !(_editing && sampleText == _initialSample.trim());
    if (sendSample) {
      try {
        sample = _parseSample(sampleText);
      } on FormatException catch (e) {
        sampleError = e.message;
      }
    } else if (!_editing) {
      sampleError = 'Paste one sample JSON record so we can find its fields.';
    }

    final SchemaConfig? duplicate = _duplicate;
    final String? outputProblem = _outputMapProblem;
    setState(() {
      _outputMapError = outputProblem;
      if (outputProblem != null) _showAdvanced = true;
      _labelError = label.isEmpty ? 'Give the schema a name.' : null;
      _schemaIdError = schemaId.isEmpty
          ? 'Enter the existing Dhiway schema ID.'
          : null;
      _spaceIdError = spaceId.isEmpty
          ? 'Enter the existing Dhiway space ID.'
          : null;
      _sampleError = sampleError;
      _staleVersion = false;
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
        outputProblem != null ||
        duplicate != null) {
      return;
    }

    final Map<String, String> inputMap = _currentInputMap;
    final VerificationRepository repo = ref.read(
      verificationRepositoryProvider,
    );
    final String orgId = _orgId(ref);
    setState(() => _saving = true);
    try {
      final SchemaConfigSaveResponse res = current != null
          ? await repo.createSchemaConfigVersion(
              orgId: orgId,
              configId: current.id,
              spaceType: _spaceType,
              schemaVariant: '',
              schemaId: schemaId,
              spaceId: spaceId,
              label: label,
              sampleRecord: sample,
              clearSampleRecord: _clearSample,
              // The backend keeps fields and maps that aren't sent.
              localFields: _fieldsChanged
                  ? _fields.map((_FieldDraft f) => f.toField()).toList()
                  : null,
              inputMap: _inputMapChanged ? inputMap : null,
              outputMap: _outputMapChanged ? _currentOutputMap : null,
            )
          : await repo.createSchemaConfig(
              orgId: orgId,
              spaceType: _spaceType,
              schemaVariant: '',
              schemaId: schemaId,
              spaceId: spaceId,
              label: label,
              sampleRecord: sample,
              // Nothing matched by hand: let the server link exact names.
              inputMap: inputMap.isEmpty ? null : inputMap,
              outputMap: _currentOutputMap.isEmpty ? null : _currentOutputMap,
            );
      SchemaConfig saved = res.config;
      // Reload the new version so the screen shows what was stored.
      if (saved.id.isNotEmpty) {
        try {
          saved = await repo.getSchemaConfig(orgId: orgId, configId: saved.id);
        } catch (_) {
          // The save response already carries the new configuration.
        }
      }
      if (!mounted) return;
      setState(() {
        _result = res;
        _resultConfig = saved;
      });
      if (_scroll.hasClients) {
        unawaited(
          _scroll.animateTo(
            0,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          ),
        );
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      final List<String> errors = _describeError(e);
      setState(() {
        _serverErrors = errors;
        _staleVersion =
            _editing && e.statusCode == 409 && errors.first.contains('newest');
      });
      if (_scroll.hasClients) {
        unawaited(
          _scroll.animateTo(
            0,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          ),
        );
      }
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

  String get _sampleHelp {
    if (!_editing) {
      return 'Paste one record as JSON. TruMarkZ finds every field, its type '
          'and the built-in fields automatically.';
    }
    if (_clearSample) {
      return 'The saved sample will be removed when you save this version. '
          'The fields stay as they are.';
    }
    if (_config?.sampleRecordStored == false) {
      return 'The original sample JSON wasn\'t saved — paste it again. Leave '
          'it empty to keep the current fields.';
    }
    return 'This is the saved sample. Leave it as is to keep the fields, or '
        'edit it to find the fields again (aliases, required flags and '
        'descriptions of existing fields are kept).';
  }

  @override
  Widget build(BuildContext context) {
    final double bottom = MediaQuery.viewPaddingOf(context).bottom;
    final bool locked = _saving || _saved || _loading || _managed;
    final SchemaConfig? config = _config;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: _settingsAppBar(
        context,
        title: _editing ? 'Edit Schema' : 'Register Schema',
        onBack: () => context.pop(_saved),
      ),
      body: _loadError != null
          ? ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                _EmptyCard(
                  icon: Icons.error_outline_rounded,
                  title: 'Can\'t edit this schema',
                  message: _loadError!,
                  actionLabel: 'Back to schemas',
                  onAction: () => context.pop(true),
                ),
              ],
            )
          : GestureDetector(
              onTap: () => FocusScope.of(context).unfocus(),
              child: ListView(
                controller: _scroll,
                physics: const BouncingScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  24 + bottom + _navClearance,
                ),
                children: <Widget>[
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: LinearProgressIndicator(
                        minHeight: 2,
                        color: _navy,
                        backgroundColor: _hairline,
                      ),
                    ),
                  if (_saved)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: _SaveResultCard(
                        response: _result!,
                        config: _resultConfig ?? _result!.config,
                        editing: _editing,
                      ),
                    ),
                  if (_serverErrors.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: _Banner(
                        tone: _BannerTone.error,
                        title: _editing
                            ? 'Couldn\'t save the new version'
                            : 'Couldn\'t register this schema',
                        lines: _serverErrors,
                        action: _staleVersion && config != null
                            ? TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor: _navy,
                                ),
                                onPressed: () => _loadLatest(config.id),
                                child: const Text('Load newest version'),
                              )
                            : null,
                      ),
                    ),
                  if (_managed && !_saved)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 16),
                      child: _Banner(
                        tone: _BannerTone.warning,
                        title: 'Managed by TruMarkZ',
                        lines: <String>[
                          'Only a SuperAdmin can change this schema. You can '
                              'still change its image from the schema list.',
                        ],
                      ),
                    ),
                  if (_loadNote != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: _Banner(
                        tone: _BannerTone.info,
                        lines: <String>[_loadNote!],
                      ),
                    ),
                  if (_prefilled)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 16),
                      child: _Banner(
                        tone: _BannerTone.info,
                        lines: <String>[
                          'IDs prefilled from an unregistered Dhiway space. '
                              'Check them, then register to use this space '
                              'here.',
                        ],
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
                    _note('The type can\'t change on a new version.'),
                  const SizedBox(height: 24),
                  const _SectionTitle('Details'),
                  _Card(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        TMZInput(
                          label: 'Schema name',
                          hint: 'e.g. Product Schema',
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
                  if (config != null) ...<Widget>[
                    const SizedBox(height: 12),
                    _Card(
                      child: _ToggleRow(
                        icon: Icons.star_outline_rounded,
                        title: 'Default schema',
                        subtitle: config.isDefault
                            ? 'This is your default for '
                                  '${(_spaceTypeLabels[_spaceType] ?? '').toLowerCase()} '
                                  'batches. Change defaults in Dhiway Spaces.'
                            : 'Not the default. Choose defaults in Dhiway '
                                  'Spaces.',
                        value: config.isDefault,
                        // Read-only: defaults are managed in Dhiway Spaces.
                        onChanged: null,
                      ),
                    ),
                  ],
                  if (config?.dhiwaySchema != null) ...<Widget>[
                    const SizedBox(height: 12),
                    _DhiwaySchemaCard(schema: config!.dhiwaySchema!),
                  ],
                  const SizedBox(height: 24),
                  Row(
                    children: <Widget>[
                      const Expanded(child: _SectionTitle('Sample JSON')),
                      if (_editing && _initialSample.isNotEmpty)
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: _clearSample
                                ? _navy
                                : AppColors.danger,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: locked
                              ? null
                              : () => setState(() {
                                  _clearSample = !_clearSample;
                                  _sampleError = null;
                                  _sample.text = _clearSample
                                      ? ''
                                      : _initialSample;
                                }),
                          child: Text(
                            _clearSample ? 'Undo remove' : 'Remove saved',
                          ),
                        )
                      else if (!_editing)
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: _navy,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: locked
                              ? null
                              : () => setState(
                                  () => _sample.text =
                                      _exampleRecords[_spaceType]!,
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
                          _sampleHelp,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 12.5,
                            height: 1.4,
                            color:
                                _clearSample ||
                                    config?.sampleRecordStored == false
                                ? AppColors.warning
                                : _muted,
                          ),
                        ),
                        if (config != null)
                          _note(
                            'Saved fields: ${config.localFields.length} • '
                            'v${config.version}',
                          ),
                        const SizedBox(height: 12),
                        _CodeBox(
                          controller: _sample,
                          enabled: !locked && !_clearSample,
                          errorText: _sampleError,
                          hint: _exampleRecords[_spaceType]!,
                        ),
                        _note(
                          'This sample is not a Dhiway schema and nothing is '
                          'registered on Dhiway. Fields TruMarkZ fills itself '
                          '(IDs, created time, images) are never asked for.',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  _Card(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _ToggleRow(
                          icon: Icons.tune_rounded,
                          title: 'Advanced settings',
                          subtitle: _editing
                              ? 'Aliases, required flags and descriptions per '
                                    'field, and built-in field mapping.'
                              : 'Optional built-in field mapping.',
                          value: _showAdvanced,
                          onChanged: (bool v) =>
                              setState(() => _showAdvanced = v),
                        ),
                        if (_showAdvanced) ..._advanced(locked),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                  TMZButton(
                    label: _saved
                        ? 'Done'
                        : _managed
                        ? 'Back to schemas'
                        : (_editing ? 'Save new version' : 'Register schema'),
                    isLoading: _saving,
                    onPressed: _saving || _loading
                        ? null
                        : (_managed && !_saved)
                        ? () => context.pop(false)
                        : _save,
                  ),
                ],
              ),
            ),
    );
  }

  List<Widget> _advanced(bool locked) {
    const TextStyle heading = TextStyle(
      fontFamily: 'Inter',
      fontSize: 13,
      fontWeight: FontWeight.w700,
      color: _rowTitle,
    );
    return <Widget>[
      if (_fields.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text('Fields', style: heading),
              _note(
                'Aliases are extra column names that also match the field in '
                'uploads (comma-separated). Required makes it mandatory.',
              ),
              for (final _FieldDraft f in _fields)
                _FieldEditor(
                  draft: f,
                  enabled: !locked,
                  onChanged: () => setState(() {}),
                ),
            ],
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Text('Built-in field mapping', style: heading),
            _note(
              'Only if your column name differs from the built-in field. '
              'Exact names are linked automatically.',
            ),
            for (final MapEntry<String, TextEditingController> e
                in _mapping.entries)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: TMZInput(
                  label: e.key.replaceAll('_', ' '),
                  hint: 'Your column name (optional)',
                  controller: e.value,
                  enabled: !locked,
                ),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Text('Dhiway field mapping', style: heading),
            _note(
              'Send a field to Dhiway under another name. Fields TruMarkZ '
              'fills itself (product_id, created_time, images) can\'t be '
              'targets.',
            ),
            for (final (
                  int i,
                  (TextEditingController, TextEditingController) row,
                )
                in _outputRows.indexed)
              _OutputMappingCard(
                index: i,
                field: row.$1,
                target: row.$2,
                enabled: !locked,
                onChanged: () => setState(() => _outputMapError = null),
                onRemove: () => _removeOutputRow(i),
              ),
            if (_outputMapError != null)
              _note(_outputMapError!, color: AppColors.error),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: _navy),
                onPressed: locked ? null : _addOutputRow,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add mapping'),
              ),
            ),
          ],
        ),
      ),
    ];
  }
}

/// One `output_map` row, stacked so both inputs get the full width on
/// small phones: field name, then the Dhiway field it is sent as.
class _OutputMappingCard extends StatelessWidget {
  const _OutputMappingCard({
    required this.index,
    required this.field,
    required this.target,
    required this.enabled,
    required this.onChanged,
    required this.onRemove,
  });

  final int index;
  final TextEditingController field;
  final TextEditingController target;
  final bool enabled;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Mapping ${index + 1}',
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _rowTitle,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Remove mapping',
                visualDensity: VisualDensity.compact,
                onPressed: enabled ? onRemove : null,
                icon: const Icon(Icons.delete_outline_rounded, size: 20),
                color: AppColors.danger,
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                TMZInput(
                  label: 'Your field name',
                  hint: 'colour',
                  controller: field,
                  enabled: enabled,
                  onChanged: (_) => onChanged(),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        Icons.arrow_downward_rounded,
                        size: 16,
                        color: _muted,
                      ),
                      SizedBox(width: 6),
                      Text(
                        'sent to Dhiway as',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 12,
                          color: _muted,
                        ),
                      ),
                    ],
                  ),
                ),
                TMZInput(
                  label: 'Dhiway field name',
                  hint: 'color',
                  controller: target,
                  enabled: enabled,
                  onChanged: (_) => onChanged(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FieldEditor extends StatelessWidget {
  const _FieldEditor({
    required this.draft,
    required this.enabled,
    required this.onChanged,
  });

  final _FieldDraft draft;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final SchemaLocalField f = draft.original;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  f.name,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
              ),
              _Tag(f.type, bg: AppColors.blueTint, fg: _navy),
              const SizedBox(width: 6),
              const Text(
                'Required',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  color: _muted,
                ),
              ),
              Switch.adaptive(
                value: draft.required,
                onChanged: enabled
                    ? (bool v) {
                        draft.required = v;
                        onChanged();
                      }
                    : null,
                activeTrackColor: _navy,
                activeThumbColor: Colors.white,
              ),
            ],
          ),
          const SizedBox(height: 4),
          TMZInput(
            label: 'Description',
            hint: 'Optional',
            controller: draft.description,
            enabled: enabled,
            onChanged: (_) => onChanged(),
          ),
          const SizedBox(height: 10),
          TMZInput(
            label: 'Aliases',
            hint: 'e.g. Color, Shade',
            controller: draft.aliases,
            enabled: enabled,
            onChanged: (_) => onChanged(),
          ),
        ],
      ),
    );
  }
}

/// Read-only view of the actual Dhiway schema a SuperAdmin stored.
class _DhiwaySchemaCard extends StatefulWidget {
  const _DhiwaySchemaCard({required this.schema});

  final Map<String, dynamic> schema;

  @override
  State<_DhiwaySchemaCard> createState() => _DhiwaySchemaCardState();
}

class _DhiwaySchemaCardState extends State<_DhiwaySchemaCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return _Card(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Row(
            children: <Widget>[
              Icon(
                Icons.verified_rounded,
                size: 18,
                color: AppColors.badgeValidFg,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Verified against the Dhiway schema',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: _rowTitle,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'A SuperAdmin stored the actual Dhiway schema for this '
            'configuration. It decides which fields reach the certificate. '
            'It can\'t be changed here.',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 12.5,
              height: 1.4,
              color: _muted,
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(
                foregroundColor: _navy,
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: () => setState(() => _open = !_open),
              child: Text(_open ? 'Hide schema JSON' : 'Show schema JSON'),
            ),
          ),
          if (_open)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.offWhite,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SelectableText(
                _prettyJson.convert(widget.schema),
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  height: 1.45,
                  color: _ink,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Shown after a successful save: discovered fields and backend notes.
class _SaveResultCard extends StatelessWidget {
  const _SaveResultCard({
    required this.response,
    required this.config,
    required this.editing,
  });

  final SchemaConfigSaveResponse response;
  final SchemaConfig config;
  final bool editing;

  @override
  Widget build(BuildContext context) {
    final List<SchemaLocalField> fields = config.localFields;
    final List<String> builtIn = config.inputMap.keys.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _Banner(
          tone: _BannerTone.success,
          title: editing
              ? 'New version saved (v${config.version})'
              : 'Schema registered',
          lines: <String>[
            fields.isEmpty
                ? 'No custom fields were found in the sample.'
                : 'Discovered ${fields.length} '
                      'field${fields.length == 1 ? '' : 's'}:',
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (final SchemaLocalField f in fields)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          f.name,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 13,
                            color: _ink,
                          ),
                        ),
                      ),
                      if (f.required) ...<Widget>[
                        const _Tag(
                          'required',
                          bg: AppColors.badgeManualBg,
                          fg: _muted,
                        ),
                        const SizedBox(width: 6),
                      ],
                      _Tag(f.type, bg: Colors.white, fg: _navy),
                    ],
                  ),
                ),
              if (builtIn.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    'Built-in fields recognised: ${builtIn.join(', ')}',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      height: 1.4,
                      color: _muted,
                    ),
                  ),
                ),
            ],
          ),
        ),
        // Structured details first; plain warnings only when there are none.
        if (response.warningDetails.isNotEmpty)
          for (final SchemaWarningDetail w in response.warningDetails)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _Banner(
                tone: w.severity.toLowerCase() == 'info'
                    ? _BannerTone.info
                    : _BannerTone.warning,
                lines: <String>[
                  w.message,
                  if (w.fields.isNotEmpty) 'Fields: ${w.fields.join(', ')}',
                ],
              ),
            )
        else
          for (final String w in response.warnings)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _Banner(tone: _BannerTone.warning, lines: <String>[w]),
            ),
      ],
    );
  }
}

enum _BannerTone { success, info, warning, error }

class _Banner extends StatelessWidget {
  const _Banner({
    required this.tone,
    required this.lines,
    this.title,
    this.child,
    this.action,
  });

  final _BannerTone tone;
  final String? title;
  final List<String> lines;
  final Widget? child;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData icon) = switch (tone) {
      _BannerTone.success => (
        AppColors.badgeValidBg,
        AppColors.badgeValidFg,
        Icons.check_circle_outline_rounded,
      ),
      _BannerTone.info => (
        AppColors.blueTint,
        _navy,
        Icons.info_outline_rounded,
      ),
      _BannerTone.warning => (
        AppColors.warningBg,
        AppColors.warning,
        Icons.warning_amber_rounded,
      ),
      _BannerTone.error => (
        AppColors.dangerBg,
        AppColors.danger,
        Icons.error_outline_rounded,
      ),
    };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (title != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      title!,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                  ),
                for (final String line in lines)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      lines.length > 1 && title != null ? '• $line' : line,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12.5,
                        height: 1.4,
                        color: tone == _BannerTone.error ? fg : _rowTitle,
                      ),
                    ),
                  ),
                ?child,
                ?action,
              ],
            ),
          ),
        ],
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
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              filled: false,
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
