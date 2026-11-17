import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_flutter/lucide_flutter.dart';

import '../../../../../core/models/certificate_access_models.dart';
import '../../../../../core/models/org_permission.dart';
import '../../../../../core/models/verification_models.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/widgets/tmz_sheets.dart';
import '../../../data/verification_repository.dart';
import 'batch_detail_ui.dart';

/// Human Secure Certificate Access for one batch
/// (`flutter_secureflow_trumarkz.md` §18B/§18D, organization side only).
///
/// - Shows whether report links are public or need the holder's approval.
/// - Lists visitor grants and lets the organization revoke live ones.
/// - Offers the only mode change the backend accepts: gating a Permission
///   Required batch created before the feature shipped. Any `409` is shown
///   verbatim.
///
/// Hidden for non-Human batches and backends without the endpoint.
class CertificateAccessSection extends ConsumerStatefulWidget {
  const CertificateAccessSection({
    super.key,
    required this.batchId,
    required this.credentialVisibility,
    required this.batchUsers,
    this.onModeChanged,
    this.collapsible = false,
  });

  final String batchId;

  /// The batch's consent mode; an Open batch can never be gated.
  final String credentialVisibility;
  final List<VerificationUser> batchUsers;

  /// Lets the page reload batch detail so its mode label stays in sync.
  final VoidCallback? onModeChanged;

  /// Keeps batch details compact until the organization opens this section.
  final bool collapsible;

  @override
  ConsumerState<CertificateAccessSection> createState() =>
      _CertificateAccessSectionState();
}

class _CertificateAccessSectionState
    extends ConsumerState<CertificateAccessSection> {
  final Set<String> _revoking = <String>{};
  bool _changingMode = false;

  String get _batchId => widget.batchId.trim();

  bool get _isOpenBatch =>
      canonicalCredentialVisibility(widget.credentialVisibility) == 'public';

  void _refresh() => ref.invalidate(certificateAccessProvider(_batchId));

  String _holderName(String batchUserId) {
    for (final VerificationUser u in widget.batchUsers) {
      if (u.id.trim() == batchUserId && u.fullName.trim().isNotEmpty) {
        return u.fullName.trim();
      }
    }
    return 'Certificate holder';
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _requireHolderApproval() async {
    if (_changingMode) return;
    final bool confirmed = await showConfirmSheet(
      context,
      icon: LucideIcons.lockKeyhole,
      tone: AppColors.brandBlue,
      title: 'Protect this batch\'s reports?',
      message:
          'Only your organization and visitors the certificate holder '
          'approves will be able to open its verification reports.',
      bullets: const <String>[
        'Certificates already issued for this batch are protected too — '
            'their report links and QR codes stop opening for others.',
        'Visitors can still ask the holder for access.',
        'This can\'t be switched back to public afterwards.',
      ],
      confirmLabel: 'Protect reports',
    );
    if (!confirmed || !mounted) return;

    setState(() => _changingMode = true);
    try {
      await ref
          .read(verificationRepositoryProvider)
          .setCertificateAccessMode(
            batchId: _batchId,
            mode: certificateAccessHolderApproval,
          );
      _toast('Reports now require the holder\'s approval.');
      _refresh();
      widget.onModeChanged?.call();
    } on ApiException catch (e) {
      if (!mounted) return;
      // 409 messages explain the consent-mode conflict; show them as-is.
      await showMessageSheet(
        context,
        icon: LucideIcons.info,
        tone: AppColors.warning,
        title: 'Couldn\'t protect reports',
        message: e.message,
      );
    } catch (_) {
      _toast('Could not change certificate access. Please try again.');
    } finally {
      if (mounted) setState(() => _changingMode = false);
    }
  }

  Future<void> _revoke(CertificateAccessGrant grant) async {
    if (_revoking.contains(grant.id)) return;
    final bool confirmed = await showConfirmSheet(
      context,
      icon: LucideIcons.userX,
      tone: AppColors.danger,
      title: 'Revoke access?',
      message:
          '${grant.granteeEmail.isEmpty ? 'This visitor' : grant.granteeEmail} '
          'will no longer be able to open reports for '
          '${_holderName(grant.batchUserId)}.',
      confirmLabel: 'Revoke access',
    );
    if (!confirmed || !mounted) return;

    setState(() => _revoking.add(grant.id));
    try {
      await ref
          .read(verificationRepositoryProvider)
          .revokeCertificateAccessGrant(batchId: _batchId, grantId: grant.id);
      _toast('Access revoked.');
    } on ApiException catch (e) {
      _toast(
        e.statusCode == 404
            ? 'This request has already finished. Refreshing…'
            : e.message,
      );
    } catch (_) {
      _toast('Could not revoke access. Please try again.');
    } finally {
      if (mounted) setState(() => _revoking.remove(grant.id));
      _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_batchId.isEmpty) return const SizedBox.shrink();
    final AsyncValue<CertificateAccessInfo> accessAsync = ref.watch(
      certificateAccessProvider(_batchId),
    );
    return accessAsync.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      loading: () => const BdSectionSkeleton(),
      // 400 (non-Human), 404 (no endpoint / not ours): nothing to manage.
      error: (Object err, _) {
        if (err is ApiException &&
            (err.statusCode == 400 || err.statusCode == 404)) {
          return const SizedBox.shrink();
        }
        return BdCard(
          child: Row(
            children: <Widget>[
              const Icon(
                LucideIcons.shieldAlert,
                color: AppColors.textTertiary,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text('Couldn’t load report access.', style: BdText.body),
              ),
              TextButton(onPressed: _refresh, child: const Text('Retry')),
            ],
          ),
        );
      },
      data: (CertificateAccessInfo info) {
        final bool gated = info.isHolderApproval;
        final int pending = info.grants
            .where(
              (CertificateAccessGrant g) =>
                  g.status == 'pending_email' || g.status == 'pending_approval',
            )
            .length;
        final Widget body = _content(info);
        if (!widget.collapsible) return BdCard(child: body);
        return BdSection(
          icon: gated ? LucideIcons.lockKeyhole : LucideIcons.globe,
          iconColor: gated ? AppColors.brandBlue : AppColors.textSecondary,
          iconBackground: gated ? AppColors.blueTint : AppColors.offWhite,
          title: 'Holder approval & report access',
          subtitle: gated
              ? 'Reports open only with the holder’s approval'
              : 'Reports are public',
          badge: pending > 0 ? '$pending pending' : null,
          badgeColor: AppColors.warning,
          child: body,
        );
      },
    );
  }

  Widget _content(CertificateAccessInfo info) {
    final bool gated = info.isHolderApproval;
    final List<CertificateAccessGrant> grants = info.grants;
    final Color tone = gated ? AppColors.brandBlue : AppColors.textSecondary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text('WHO CAN OPEN REPORTS', style: BdText.overline),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: gated ? AppColors.blueTint : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: tone.withAlpha(gated ? 50 : 30)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  gated ? LucideIcons.shieldCheck : LucideIcons.globe,
                  size: 20,
                  color: tone,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            gated ? 'Holder approval required' : 'Public',
                            style: BdText.rowTitle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        BdPill(
                          label: gated ? 'Protected' : 'Open',
                          color: gated
                              ? AppColors.brandBlue
                              : AppColors.warning,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      gated
                          ? 'Only your organization and visitors the holder '
                                'approves can open the reports linked from '
                                'certificates.'
                          : 'Anyone with a report link or QR code can open it.',
                      style: BdText.meta,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (!gated && !_isOpenBatch) ...<Widget>[
          const SizedBox(height: 12),
          BdPrimaryButton(
            label: 'Require holder approval',
            icon: LucideIcons.lock,
            loading: _changingMode,
            onPressed: _requireHolderApproval,
          ),
          const SizedBox(height: 6),
          Text(
            'Protects reports for certificates already issued, too.',
            textAlign: TextAlign.center,
            style: BdText.meta.copyWith(color: AppColors.textTertiary),
          ),
        ],
        if (gated) ...<Widget>[
          const SizedBox(height: 18),
          Row(
            children: <Widget>[
              Expanded(child: Text('VISITOR REQUESTS', style: BdText.overline)),
              if (grants.isNotEmpty)
                Text('${grants.length}', style: BdText.meta),
            ],
          ),
          const SizedBox(height: 8),
          if (grants.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 20),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: <Widget>[
                  const Icon(
                    LucideIcons.inbox,
                    size: 22,
                    color: AppColors.textTertiary,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'No visitor has asked for access yet',
                    style: BdText.meta,
                  ),
                ],
              ),
            )
          else
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.divider),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: <Widget>[
                  for (int i = 0; i < grants.length; i++)
                    _GrantRow(
                      grant: grants[i],
                      first: i == 0,
                      holderName: _holderName(grants[i].batchUserId),
                      revoking: _revoking.contains(grants[i].id),
                      onRevoke: grants[i].canRevoke
                          ? () => _revoke(grants[i])
                          : null,
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class _GrantRow extends StatelessWidget {
  const _GrantRow({
    required this.grant,
    required this.holderName,
    required this.revoking,
    required this.onRevoke,
    this.first = false,
  });

  final CertificateAccessGrant grant;
  final String holderName;
  final bool revoking;
  final bool first;
  final VoidCallback? onRevoke;

  static String _date(DateTime? dt) {
    if (dt == null) return '';
    final DateTime local = dt.toLocal();
    const List<String> months = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${local.day} ${months[local.month - 1]} ${local.year}';
  }

  @override
  Widget build(BuildContext context) {
    final Color tone = switch (grant.status) {
      'approved' => AppColors.success,
      'pending_email' || 'pending_approval' => AppColors.warning,
      'expired' => AppColors.textTertiary,
      _ => AppColors.danger,
    };
    final String expires = grant.status == 'approved'
        ? _date(grant.expiresAt)
        : '';
    final String requested = _date(grant.requestedAt);
    final String email = grant.granteeEmail.isEmpty
        ? 'Visitor'
        : grant.granteeEmail;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
      decoration: BoxDecoration(
        border: first
            ? null
            : const Border(
                top: BorderSide(color: AppColors.divider, width: 0.6),
              ),
      ),
      child: Row(
        children: <Widget>[
          BdAvatar(name: email, size: 32),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: BdText.rowTitle.copyWith(fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 6),
                    BdPill(label: grant.statusLabel, color: tone),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  <String>[
                    'For $holderName',
                    if (requested.isNotEmpty) 'asked $requested',
                    if (expires.isNotEmpty) 'until $expires',
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: BdText.meta.copyWith(fontSize: 11.5),
                ),
              ],
            ),
          ),
          if (onRevoke != null)
            revoking
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      textStyle: BdText.meta.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onPressed: onRevoke,
                    child: const Text('Revoke'),
                  ),
        ],
      ),
    );
  }
}
