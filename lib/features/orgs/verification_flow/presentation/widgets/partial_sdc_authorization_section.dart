import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/models/sdc_approval_models.dart';
import '../../../../../core/models/verification_models.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../data/verification_repository.dart';
import 'batch_detail_ui.dart';

/// Organization authorization only. It deliberately contains no generation UI:
/// issuing a full or partial SDC is a SuperAdmin operation.
class PartialSdcAuthorizationSection extends ConsumerStatefulWidget {
  const PartialSdcAuthorizationSection({
    super.key,
    required this.batchId,
    required this.users,
  });
  final String batchId;
  final List<VerificationUser> users;

  @override
  ConsumerState<PartialSdcAuthorizationSection> createState() =>
      _PartialSdcAuthorizationSectionState();
}

class _PartialSdcAuthorizationSectionState
    extends ConsumerState<PartialSdcAuthorizationSection> {
  final Map<String, Set<String>> _selected = <String, Set<String>>{};
  final Map<String, List<String>> _holderErrors = <String, List<String>>{};
  bool _saving = false;

  bool _isFullyApproved(VerificationUser user) {
    final List<VerificationCheckStatus> checks = user.verificationChecks;
    return checks.isNotEmpty &&
        checks.every(
          (VerificationCheckStatus c) =>
              c.status.trim().toLowerCase() == 'approved',
        );
  }

  List<VerificationCheckStatus> _approved(VerificationUser user) => user
      .verificationChecks
      .where(
        (VerificationCheckStatus c) =>
            c.status.trim().toLowerCase() == 'approved',
      )
      .toList();

  Future<void> _save() async {
    final List<Map<String, dynamic>> holders = _selected.entries
        .where((MapEntry<String, Set<String>> e) => e.value.isNotEmpty)
        .map(
          (MapEntry<String, Set<String>> e) => <String, dynamic>{
            'batch_user_id': e.key,
            'verification_types': e.value.toList(),
          },
        )
        .toList();
    if (holders.isEmpty) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(verificationRepositoryProvider)
          .createPartialSdcAuthorizations(
            batchId: widget.batchId,
            holders: holders,
          );
      ref.invalidate(partialSdcAuthorizationsProvider(widget.batchId));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Authorization saved. A SuperAdmin can now generate the partial SDC.',
            ),
          ),
        );
      }
    } on ApiException catch (error) {
      final dynamic rawHolders = error.detail?['holders'];
      if (rawHolders is List) {
        _holderErrors
          ..clear()
          ..addEntries(
            rawHolders
                .whereType<Map>()
                .map((Map raw) {
                  final Map<String, dynamic> item = Map<String, dynamic>.from(
                    raw,
                  );
                  final List<String> messages =
                      (item['errors'] as List? ?? const <dynamic>[])
                          .map((dynamic value) => value.toString())
                          .where((String value) => value.trim().isNotEmpty)
                          .toList();
                  return MapEntry(
                    (item['batch_user_id'] ?? '').toString(),
                    messages,
                  );
                })
                .where(
                  (MapEntry<String, List<String>> entry) =>
                      entry.key.isNotEmpty,
                ),
          );
        if (mounted) setState(() {});
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error.statusCode == 409
                  ? 'This changed concurrently. Refresh and try again.'
                  : error.message,
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<VerificationUser> eligible = widget.users
        .where(
          (VerificationUser u) =>
              !_isFullyApproved(u) && _approved(u).isNotEmpty,
        )
        .toList();
    final AsyncValue<List<PartialSdcAuthorization>> authorizations = ref.watch(
      partialSdcAuthorizationsProvider(widget.batchId),
    );
    final List<PartialSdcAuthorization> existing =
        authorizations.valueOrNull ?? const <PartialSdcAuthorization>[];
    if (eligible.isEmpty && existing.isEmpty) return const SizedBox.shrink();
    final int selectedChecks = _selected.values.fold<int>(
      0,
      (int sum, Set<String> s) => sum + s.length,
    );
    return BdSection(
      icon: Icons.fact_check_outlined,
      title: 'Partial SDC authorization',
      subtitle: eligible.isEmpty
          ? '${existing.length} authorization${existing.length == 1 ? '' : 's'}'
          : '${eligible.length} holder${eligible.length == 1 ? '' : 's'} not fully verified',
      badge: eligible.isNotEmpty ? '${eligible.length}' : null,
      badgeColor: AppColors.warning,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'Authorize the approved checks for holders who aren’t fully '
            'verified. A SuperAdmin then generates the partial SDC.',
            style: BdText.body,
          ),
          for (final VerificationUser user in eligible) ...<Widget>[
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.divider),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Container(
                    color: const Color(0xFFF4F6FA),
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    child: Row(
                      children: <Widget>[
                        BdAvatar(
                          name: user.fullName.isNotEmpty
                              ? user.fullName
                              : user.email,
                          size: 28,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            user.fullName.isNotEmpty
                                ? user.fullName
                                : user.email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: BdText.rowTitle.copyWith(fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final VerificationCheckStatus check in _approved(user))
                    CheckboxListTile(
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      title: Text(
                        check.name,
                        style: BdText.meta.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      secondary: const BdPill(
                        label: 'Approved',
                        color: AppColors.success,
                      ),
                      value: _selected[user.id]?.contains(check.name) ?? false,
                      onChanged: (bool? selected) => setState(() {
                        final Set<String> types = _selected.putIfAbsent(
                          user.id,
                          () => <String>{},
                        );
                        if (selected == true) {
                          types.add(check.name);
                        } else {
                          types.remove(check.name);
                        }
                      }),
                    ),
                  if ((_holderErrors[user.id] ?? const <String>[]).isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                      child: Text(
                        _holderErrors[user.id]!
                            .map((String error) => '• $error')
                            .join('\n'),
                        style: BdText.meta.copyWith(color: AppColors.danger),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (eligible.isNotEmpty) ...<Widget>[
            const SizedBox(height: 14),
            BdPrimaryButton(
              label: selectedChecks == 0
                  ? 'Select checks to authorize'
                  : 'Authorize $selectedChecks check${selectedChecks == 1 ? '' : 's'}',
              icon: Icons.verified_outlined,
              loading: _saving,
              onPressed: selectedChecks == 0 ? null : _save,
            ),
          ],
          authorizations.when(
            loading: () => const Padding(
              padding: EdgeInsets.only(top: 12),
              child: LinearProgressIndicator(minHeight: 2),
            ),
            error: (_, _) => const SizedBox.shrink(),
            data: (List<PartialSdcAuthorization> items) => items.isEmpty
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const SizedBox(height: 18),
                      Text('AUTHORIZED', style: BdText.overline),
                      const SizedBox(height: 6),
                      for (final PartialSdcAuthorization authorization in items)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      authorization.holderName.isNotEmpty
                                          ? authorization.holderName
                                          : authorization.batchUserId,
                                      style: BdText.rowTitle.copyWith(
                                        fontSize: 13,
                                      ),
                                    ),
                                    Text(
                                      !authorization.isValid
                                          ? 'Results changed — authorize again'
                                          : authorization.status,
                                      style: BdText.meta.copyWith(
                                        color: authorization.isValid
                                            ? AppColors.textSecondary
                                            : AppColors.danger,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (authorization.status == 'active')
                                TextButton(
                                  onPressed: () async {
                                    try {
                                      await ref
                                          .read(verificationRepositoryProvider)
                                          .cancelPartialSdcAuthorization(
                                            authorization.id,
                                          );
                                      ref.invalidate(
                                        partialSdcAuthorizationsProvider(
                                          widget.batchId,
                                        ),
                                      );
                                    } on ApiException catch (error) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            content: Text(error.message),
                                          ),
                                        );
                                      }
                                    }
                                  },
                                  child: const Text('Cancel'),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
