import 'dart:async';
import 'dart:math' as math;

import 'package:excel/excel.dart' as xl;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../../core/models/verification_models.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../../core/router/app_router.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/app_spacing.dart';
import '../../../../../core/widgets/org_top_bar.dart';
import '../../../data/verification_repository.dart';
import '../../../../../core/models/holder_sdc_share_models.dart';
import '../widgets/batch_detail_ui.dart';
import '../widgets/certificate_access_section.dart';
import '../widgets/holder_sdc_sharing_section.dart';
import '../widgets/sdc_email_sharing_section.dart';
import '../widgets/sdc_partial_approval_section.dart';
import '../widgets/partial_sdc_authorization_section.dart';

class BatchTrackingDetailPage extends ConsumerStatefulWidget {
  const BatchTrackingDetailPage({super.key});

  @override
  ConsumerState<BatchTrackingDetailPage> createState() =>
      _BatchTrackingDetailPageState();
}

class _BatchTrackingDetailPageState
    extends ConsumerState<BatchTrackingDetailPage> {
  bool _didInit = false;
  String _batchId = '';
  String _mode = 'verification';

  AsyncValue<VerificationBatchDetailResponse> _detailData =
      const AsyncLoading();
  AsyncValue<WarrantyBatchStatusResponse> _warrantyData = const AsyncLoading();
  AsyncValue<WarrantyBatchStatusResponse> _sdcData = const AsyncLoading();
  VerificationBatchSummary? _batchSummary;
  WarrantyBatchStatusResponse? _lastOpenSdcStatus;
  Timer? _pollTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didInit) return;
    _didInit = true;
    _batchId = (GoRouterState.of(context).uri.queryParameters['batch_id'] ?? '')
        .trim();
    _mode = (GoRouterState.of(context).uri.queryParameters['mode'] ?? '')
        .trim()
        .toLowerCase();
    _load();
  }

  /// Loads batch detail first (it drives the whole page), then everything
  /// secondary in parallel. Refreshes keep the current data on screen.
  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _detailData = const AsyncLoading();
        _warrantyData = const AsyncLoading();
        _sdcData = const AsyncLoading();
        _batchSummary = null;
        _lastOpenSdcStatus = null;
      });
    }
    ref.invalidate(sdcApprovalsProvider(_batchId.trim()));
    final VerificationRepository repo = ref.read(
      verificationRepositoryProvider,
    );

    try {
      final VerificationBatchDetailResponse res = await repo.getBatchDetails(
        _batchId,
      );
      if (!mounted) return;
      setState(() => _detailData = AsyncData(res));
    } catch (e, st) {
      if (!mounted) return;
      if (!silent || _detailData.valueOrNull == null) {
        setState(() => _detailData = AsyncError(e, st));
      }
    }

    final VerificationBatchDetailResponse? detail = _detailData.valueOrNull;
    if (detail == null) return;

    Future<void> loadSummary() async {
      try {
        final List<VerificationBatchSummary> batches = await repo.getBatches();
        final String batchId = _batchId.trim();
        final VerificationBatchSummary? summary = batches
            .where((VerificationBatchSummary b) => b.batchId.trim() == batchId)
            .firstOrNull;
        if (mounted) setState(() => _batchSummary = summary);
        _configurePolling(summary?.status);
      } catch (_) {
        // Batch details and SDC status remain the primary sources.
      }
    }

    Future<void> loadSdcStatus() async {
      try {
        final WarrantyBatchStatusResponse res = await repo.getSdcBatchStatus(
          _batchId,
        );
        if (mounted) setState(() => _sdcData = AsyncData(res));
      } catch (e, st) {
        if (mounted) setState(() => _sdcData = AsyncError(e, st));
      }
    }

    Future<void> loadWarranty() async {
      try {
        final WarrantyBatchStatusResponse res = await repo
            .getWarrantyBatchStatus(_batchId);
        if (mounted) setState(() => _warrantyData = AsyncData(res));
      } catch (e, st) {
        if (mounted) setState(() => _warrantyData = AsyncError(e, st));
      }
    }

    await Future.wait(<Future<void>>[
      loadSummary(),
      loadSdcStatus(),
      if (detail.isWarrantyBatch) loadWarranty(),
      if (!detail.isWarrantyBatch) _prefetchCertificateIds(),
    ]);
  }

  /// Holder → certificate id, so tapping a record can open its SDC at once
  /// instead of searching certificates one by one.
  final Map<String, String> _certificateIdByUser = <String, String>{};

  Future<void> _prefetchCertificateIds() async {
    try {
      final HolderSdcSharesResponse shares = await ref
          .read(verificationRepositoryProvider)
          .getHolderShares(_batchId);
      for (final HolderSdcShareRow row in shares.holders) {
        final String id = (row.certificateId ?? '').trim();
        if (row.userId.trim().isNotEmpty && id.isNotEmpty) {
          _certificateIdByUser[row.userId.trim()] = id;
        }
      }
    } catch (_) {
      // Optional speed-up; the regular lookup still works.
    }
  }

  /// Record currently being opened (shows a spinner on its row).
  String? _openingRecordId;

  void _configurePolling(String? status) {
    final String normalized = (status ?? '').trim().toLowerCase();
    final bool terminal =
        normalized == 'verification_completed' || normalized == 'sdc_generated';
    if (terminal || _batchId.isEmpty) {
      _pollTimer?.cancel();
      _pollTimer = null;
      return;
    }
    _pollTimer ??= Timer.periodic(const Duration(seconds: 45), (_) {
      if (mounted) _load(silent: true);
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _openSdcRecord({
    required String search,
    required String orgId,
    required String spaceId,
    required bool sharedWithOrg,
    required String recordId,
    required bool isProductRecord,
    String publicId = '',
  }) async {
    if (!sharedWithOrg) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Certificates not yet shared with your organization.'),
        ),
      );
      return;
    }
    String resolvedPublicId = publicId.trim();
    if (resolvedPublicId.isEmpty) {
      resolvedPublicId = _certificateIdByUser[recordId.trim()] ?? '';
    }
    if (resolvedPublicId.isEmpty) {
      if (_openingRecordId != null) return;
      setState(() => _openingRecordId = recordId);
      try {
        final VerificationRepository repo = ref.read(
          verificationRepositoryProvider,
        );
        // Reuse the status loaded with the page instead of asking again.
        final WarrantyBatchStatusResponse status =
            _sdcData.valueOrNull ?? await repo.getSdcBatchStatus(_batchId);
        _lastOpenSdcStatus = status;
        if (mounted && _sdcData.valueOrNull == null) {
          setState(() => _sdcData = AsyncData(status));
        }
        final VerificationBatchDetailResponse? detail = _detailData.valueOrNull;
        final List<String> certificateIds =
            <String>{...status.certificateIds, ...?detail?.sdcCertificateIds}
                .map((String value) => value.trim())
                .where((String value) => value.isNotEmpty)
                .toList();
        debugPrint(
          '[org-flow] sdc ids status=${status.certificateIds.length} detail=${detail?.sdcCertificateIds.length ?? 0} merged=${certificateIds.length} ready=${status.ready} shared=${status.sharedWithOrg}',
        );
        final String normalizedRecordId = recordId.trim();
        final String normalizedSearch = search.trim().toLowerCase();
        if (certificateIds.length == 1) resolvedPublicId = certificateIds.first;
        // Look certificates up a few at a time and stop at the first match
        // (results are cached by the repository, so later taps are instant).
        const int parallel = 6;
        for (
          int start = 0;
          start < certificateIds.length && resolvedPublicId.isEmpty;
          start += parallel
        ) {
          final List<String> chunk = certificateIds.sublist(
            start,
            math.min(start + parallel, certificateIds.length),
          );
          final List<SdcRecordDetailResponse?> details = await Future.wait(
            chunk.map(
              (String id) => repo
                  .getSdcRecord(publicId: id, instanceKey: 'de')
                  .then<SdcRecordDetailResponse?>((d) => d)
                  .catchError((Object _) => null),
            ),
          );
          for (int i = 0; i < chunk.length; i++) {
            final SdcRecordDetailResponse? detail = details[i];
            if (detail == null) continue;
            final bool match = isProductRecord
                ? _certificateMatchesProduct(
                    detail,
                    normalizedRecordId,
                    normalizedSearch,
                  )
                : normalizedSearch.isNotEmpty &&
                      _certificateMatchesHuman(detail, normalizedSearch);
            if (match) {
              resolvedPublicId = chunk[i];
              break;
            }
          }
        }
        if (resolvedPublicId.isNotEmpty && recordId.trim().isNotEmpty) {
          _certificateIdByUser[recordId.trim()] = resolvedPublicId;
        }
      } on ApiException catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
        return;
      } finally {
        if (mounted) setState(() => _openingRecordId = null);
      }
    }
    if (!mounted) return;
    if (resolvedPublicId.isEmpty) {
      final WarrantyBatchStatusResponse? status = _lastOpenSdcStatus;
      final String message =
          status != null &&
              (status.pending > 0 || !status.done || status.ready == 0)
          ? 'The SDC is still being created. Please refresh in a moment.'
          : 'The SDC is ready, but the certificate ID is missing.';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    context.push(
      AppRouter.sdcRecordLocation(
        publicId: resolvedPublicId,
        orgId: orgId,
        spaceId: spaceId,
        instanceKey: 'de',
        sharedWithOrg: sharedWithOrg,
        search: search,
      ),
    );
  }

  static bool _certificateMatchesProduct(
    SdcRecordDetailResponse detail,
    String normalizedRecordId,
    String normalizedSearch,
  ) {
    bool matches(dynamic value) {
      if (value is! Map) return false;
      final Map<String, dynamic> json = Map<String, dynamic>.from(value);
      final dynamic subjectRaw =
          json['credentialSubject'] ?? json['credential_subject'];
      if (subjectRaw is Map) {
        final Map<String, dynamic> subject = Map<String, dynamic>.from(
          subjectRaw,
        );
        final String productId =
            (subject['product_id'] ?? subject['productId'] ?? '')
                .toString()
                .trim();
        if (normalizedRecordId.isNotEmpty && productId == normalizedRecordId) {
          return true;
        }
        final String productName =
            (subject['product_name'] ?? subject['productName'] ?? '')
                .toString()
                .trim()
                .toLowerCase();
        if (normalizedSearch.isNotEmpty && productName == normalizedSearch) {
          return true;
        }
      }
      return matches(json['credential']) || matches(json['record']);
    }

    return matches(detail.credential);
  }

  static bool _certificateMatchesHuman(
    SdcRecordDetailResponse detail,
    String normalizedSearch,
  ) {
    bool matches(dynamic value) {
      if (value is! Map) return false;
      final Map<String, dynamic> json = Map<String, dynamic>.from(value);
      final dynamic subjectRaw =
          json['credentialSubject'] ?? json['credential_subject'];
      if (subjectRaw is Map) {
        final Map<String, dynamic> subject = Map<String, dynamic>.from(
          subjectRaw,
        );
        final List<String> candidates = <String>[
          subject['full_name']?.toString() ?? '',
          subject['fullName']?.toString() ?? '',
          subject['name']?.toString() ?? '',
          subject['email']?.toString() ?? '',
        ];
        if (candidates.any(
          (String value) => value.trim().toLowerCase() == normalizedSearch,
        )) {
          return true;
        }
      }
      return matches(json['credential']) || matches(json['record']);
    }

    return matches(detail.credential);
  }

  static const MethodChannel _downloadsChannel = MethodChannel(
    'trumarkz/downloads',
  );
  static const String _xlsxMime =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  static String _rejectedListFileName(
    RejectedListInfo info,
    VerificationBinaryResponse res,
  ) {
    final String fromInfo = info.filename.trim();
    if (fromInfo.isNotEmpty) return fromInfo;
    final String fromHeader = res.filename.trim();
    if (fromHeader.isNotEmpty && fromHeader != 'human_template.xlsx') {
      return fromHeader;
    }
    return 'rejected_list.xlsx';
  }

  /// Opens the preview sheet at once; it loads and parses the file itself.
  Future<void> _openRejectedListView(RejectedListInfo info) async {
    final VerificationRepository repo = ref.read(
      verificationRepositoryProvider,
    );
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) => _RejectedListSheet(
        info: info,
        load: () => repo.viewRejectedList(_batchId),
        fileNameFor: (VerificationBinaryResponse res) =>
            _rejectedListFileName(info, res),
        errorText: (Object e) => e is ApiException
            ? switch (e.statusCode) {
                404 => 'No rejected list is available for this batch.',
                502 =>
                  'The rejected list could not be retrieved. Please try again.',
                _ => e.message,
              }
            : 'Unable to open the rejected list right now.',
        onDownload: () => _downloadRejectedList(info),
      ),
    );
  }

  Future<void> _downloadRejectedList(RejectedListInfo info) async {
    try {
      final VerificationRepository repo = ref.read(
        verificationRepositoryProvider,
      );
      final VerificationBinaryResponse res = await repo.downloadRejectedList(
        _batchId,
      );
      if (!mounted) return;
      final String fileName = _rejectedListFileName(info, res);
      String savedUri = '';
      try {
        savedUri =
            await _downloadsChannel.invokeMethod<String>(
              'saveFileToDownloads',
              <String, dynamic>{
                'fileName': fileName,
                'mimeType': _xlsxMime,
                'bytes': res.bytes,
              },
            ) ??
            '';
      } on MissingPluginException catch (e) {
        debugPrint('[rejected-list] downloads channel missing: $e');
      }
      if (!mounted) return;
      if (savedUri.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved. Use Share now to store the rejected list.'),
            action: SnackBarAction(
              label: 'Share',
              onPressed: () async {
                await Share.shareXFiles(<XFile>[
                  XFile.fromData(
                    res.bytes,
                    name: fileName,
                    mimeType: _xlsxMime,
                  ),
                ]);
              },
            ),
          ),
        );
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Rejected list saved to Downloads.')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      _showRejectedListError(e);
    } catch (e) {
      debugPrint('[rejected-list] download failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to download the rejected list right now.'),
        ),
      );
    }
  }

  void _showRejectedListError(ApiException e) {
    final String message = switch (e.statusCode) {
      404 => 'No rejected list is available for this batch.',
      502 => 'The rejected list could not be retrieved. Please try again.',
      _ => e.message,
    };
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  bool get _isWarrantyMode {
    final VerificationBatchDetailResponse? detail = _detailData.valueOrNull;
    if (detail != null) {
      return detail.isWarrantyBatch;
    }
    return _mode == 'warranty';
  }

  @override
  Widget build(BuildContext context) {
    final VerificationBatchDetailResponse? detail = _detailData.valueOrNull;
    final String title = _batchId.trim().isEmpty
        ? 'Batch'
        : (detail?.batchName.trim().isNotEmpty == true
              ? detail!.batchName.trim()
              : 'Batch ${_batchId.substring(0, _batchId.length.clamp(0, 10))}');
    const double navBarHeight = 71.016;
    final double bottomPad =
        AppSpacing.x6 + MediaQuery.viewPaddingOf(context).bottom + navBarHeight;

    Widget errorView(Object err) => ListView(
      padding: const EdgeInsets.all(AppSpacing.x4),
      children: <Widget>[
        const SizedBox(height: 40),
        const Icon(
          Icons.cloud_off_rounded,
          size: 40,
          color: AppColors.textTertiary,
        ),
        const SizedBox(height: 12),
        Text(
          'Unable to load batch',
          textAlign: TextAlign.center,
          style: BdText.sectionTitle,
        ),
        const SizedBox(height: 6),
        Text(
          err is ApiException ? err.message : 'Please try again.',
          textAlign: TextAlign.center,
          style: BdText.body,
        ),
        const SizedBox(height: 16),
        Center(
          child: FilledButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry'),
          ),
        ),
      ],
    );

    return Scaffold(
      backgroundColor: AppColors.brandBlue,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: OrgTopBar(title: title, showActions: false),
            ),
            Expanded(
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  color: _pageBg,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
                ),
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(26),
                  ),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: _isWarrantyMode
                        ? _warrantyData.when(
                            skipLoadingOnRefresh: true,
                            skipLoadingOnReload: true,
                            loading: () => const BatchDetailSkeleton(),
                            error: (Object err, _) => errorView(err),
                            data: (WarrantyBatchStatusResponse res) =>
                                _warrantyBody(res, title, bottomPad),
                          )
                        : _detailData.when(
                            skipLoadingOnRefresh: true,
                            skipLoadingOnReload: true,
                            loading: () => const BatchDetailSkeleton(),
                            error: (Object err, _) => errorView(err),
                            data: (VerificationBatchDetailResponse res) =>
                                _verificationBody(res, title, bottomPad),
                          ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static const Color _pageBg = Color(0xFFF7F9FC);

  Widget _warrantyBody(
    WarrantyBatchStatusResponse res,
    String title,
    double bottomPad,
  ) {
    final VerificationBatchDetailResponse? warrantyDetail =
        _detailData.valueOrNull;
    final RejectedListInfo? rejectedList = warrantyDetail?.rejectedList;
    final bool sharedWithOrg =
        res.sharedWithOrg ||
        warrantyDetail?.sharedWithOrg == true ||
        _batchSummary?.sharedWithOrg == true;
    return RefreshIndicator(
      onRefresh: () => _load(silent: true),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: <Widget>[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.x4,
              AppSpacing.x4,
              AppSpacing.x4,
              0,
            ),
            sliver: SliverList.list(
              children: <Widget>[
                _WarrantyChrome(
                  res: res,
                  title: title,
                  sharedWithOrg: sharedWithOrg,
                ),
                if (rejectedList != null) ...<Widget>[
                  const SizedBox(height: 10),
                  _RejectedListCard(
                    info: rejectedList,
                    onView: () => _openRejectedListView(rejectedList),
                    onDownload: () => _downloadRejectedList(rejectedList),
                  ),
                ],
                const SizedBox(height: 10),
                SdcPartialApprovalSection(
                  batchId: _batchId,
                  batchUsers: const <VerificationUser>[],
                  isProductBatch: true,
                  nameById: <String, String>{
                    for (final WarrantyBatchProduct p in res.products)
                      if (p.id.trim().isNotEmpty)
                        p.id.trim(): p.productName.trim().isNotEmpty
                            ? p.productName.trim()
                            : p.serialNumber.trim(),
                  },
                ),
                const SizedBox(height: 22),
                _SectionHeader(
                  title: 'PRODUCTS',
                  subtitle: '${res.products.length} warranty records',
                ),
                const SizedBox(height: 10),
              ],
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.x4,
              0,
              AppSpacing.x4,
              bottomPad,
            ),
            sliver: res.products.isEmpty
                ? const SliverToBoxAdapter(child: _EmptyRecords())
                : SliverList.separated(
                    itemCount: res.products.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (BuildContext context, int i) {
                      final WarrantyBatchProduct product = res.products[i];
                      return _WarrantyProductTile(
                        product: product,
                        isCertificateLocked: !sharedWithOrg,
                        onTap: !sharedWithOrg
                            ? null
                            : () => _openSdcRecord(
                                publicId: product.publicId.trim().isNotEmpty
                                    ? product.publicId
                                    : (i < res.certificateIds.length
                                          ? res.certificateIds[i]
                                          : ''),
                                search: product.serialNumber,
                                orgId: warrantyDetail?.sdcOrgId ?? '',
                                spaceId: warrantyDetail?.sdcSpaceId ?? '',
                                sharedWithOrg: sharedWithOrg,
                                recordId: product.id,
                                isProductRecord: true,
                              ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _verificationBody(
    VerificationBatchDetailResponse res,
    String title,
    double bottomPad,
  ) {
    final Map<String, int> derivedCounts = _deriveUserStatusCounts(res.users);
    final bool isProductBatch = res.batchType.trim().toLowerCase() == 'product';
    final bool isHumanBatch = !isProductBatch && !res.isWarrantyBatch;
    final bool hasGeneratedSdc = res.hasGeneratedSdc;
    final bool sharedWithOrg =
        res.sharedWithOrg ||
        _sdcData.valueOrNull?.sharedWithOrg == true ||
        _batchSummary?.sharedWithOrg == true;
    final int verifiedCount = _readProgressOrFallback(
      res.verificationProgress,
      'verified',
      derivedCounts['verified'] ?? 0,
    );
    final int failedCount = _readProgressOrFallback(
      res.verificationProgress,
      'failed',
      derivedCounts['failed'] ?? 0,
    );
    final int pendingCount = hasGeneratedSdc
        ? 0
        : _readProgressOrFallback(
            res.verificationProgress,
            'pending',
            derivedCounts['pending'] ?? 0,
          );
    final int effectiveVerifiedCount = hasGeneratedSdc
        ? (res.totalUsers - failedCount).clamp(0, res.totalUsers).toInt()
        : verifiedCount;
    const SizedBox gap = SizedBox(height: 10);

    return RefreshIndicator(
      onRefresh: () => _load(silent: true),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: <Widget>[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.x4,
              AppSpacing.x4,
              AppSpacing.x4,
              0,
            ),
            sliver: SliverList.list(
              children: <Widget>[
                _VerificationChrome(
                  title: title,
                  verified: effectiveVerifiedCount,
                  pending: pendingCount,
                  failed: failedCount,
                  total: res.totalUsers,
                  sharedWithOrg: sharedWithOrg,
                ),
                const SizedBox(height: 18),
                // Sharing first, then access and authorization.
                if (res.batchType.trim().toLowerCase() == 'human' &&
                    sharedWithOrg) ...<Widget>[
                  SdcEmailSharingSection(batchId: _batchId),
                  gap,
                ],
                if (res.sharedWithOrg && res.hasSdcStatus) ...<Widget>[
                  HolderSdcSharingSection(batchId: _batchId),
                  gap,
                ],
                if (isHumanBatch) ...<Widget>[
                  CertificateAccessSection(
                    batchId: _batchId,
                    credentialVisibility: res.credentialVisibility,
                    batchUsers: res.users,
                    onModeChanged: () => _load(silent: true),
                    collapsible: true,
                  ),
                  gap,
                ],
                if (isHumanBatch) ...<Widget>[
                  PartialSdcAuthorizationSection(
                    batchId: _batchId,
                    users: res.users,
                  ),
                  gap,
                ],
                if (res.rejectedList != null) ...<Widget>[
                  _RejectedListCard(
                    info: res.rejectedList!,
                    onView: () => _openRejectedListView(res.rejectedList!),
                    onDownload: () => _downloadRejectedList(res.rejectedList!),
                  ),
                  gap,
                ],
                const SizedBox(height: 12),
                _SectionHeader(
                  title: 'RECORDS',
                  subtitle:
                      '${res.users.length} ${isProductBatch ? 'item' : 'holder'}'
                      '${res.users.length == 1 ? '' : 's'} in this batch',
                ),
                const SizedBox(height: 10),
              ],
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.x4,
              0,
              AppSpacing.x4,
              bottomPad,
            ),
            sliver: res.users.isEmpty
                ? const SliverToBoxAdapter(child: _EmptyRecords())
                : SliverList.separated(
                    itemCount: res.users.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (BuildContext context, int i) {
                      final VerificationUser u = res.users[i];
                      return _UserTile(
                        user: u,
                        batchIsTerminal: hasGeneratedSdc,
                        isProductRecord: isProductBatch,
                        isCertificateLocked: !sharedWithOrg,
                        opening: _openingRecordId == u.id,
                        onTap: !sharedWithOrg
                            ? null
                            : () => _openSdcRecord(
                                publicId: u.publicId.trim(),
                                orgId: res.sdcOrgId,
                                spaceId: res.sdcSpaceId,
                                sharedWithOrg: sharedWithOrg,
                                search: isProductBatch
                                    ? u.productName.trim()
                                    : u.fullName.trim(),
                                recordId: u.id,
                                isProductRecord: isProductBatch,
                              ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  static int _readInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse((value ?? '').toString()) ?? 0;
  }

  static int _readProgressOrFallback(
    Map<String, dynamic> progress,
    String key,
    int fallback,
  ) {
    final dynamic value = progress[key];
    if (value == null || value.toString().trim().isEmpty) return fallback;
    return _readInt(value);
  }

  static Map<String, int> _deriveUserStatusCounts(
    List<VerificationUser> users,
  ) {
    int pending = 0;
    int verified = 0;
    int failed = 0;
    for (final VerificationUser user in users) {
      final String status = user.verificationStatus.trim().toLowerCase();
      if (status.contains('verified') || status.contains('approved')) {
        verified++;
      } else if (status.contains('failed') || status.contains('rejected')) {
        failed++;
      } else if (status.contains('pending')) {
        pending++;
      }
    }
    return <String, int>{
      'pending': pending,
      'verified': verified,
      'failed': failed,
    };
  }
}

enum _DetailStatus { processing, complete, alert }

class _DetailStatusStyle {
  const _DetailStatusStyle({
    required this.color,
    required this.tint,
    required this.glyph,
  });

  final Color color;
  final Color tint;
  final IconData glyph;

  static _DetailStatusStyle of(_DetailStatus status) {
    switch (status) {
      case _DetailStatus.processing:
        return const _DetailStatusStyle(
          color: AppColors.brandBlue,
          tint: Color(0xFFDBEAFE),
          glyph: LucideIcons.loader,
        );
      case _DetailStatus.complete:
        return const _DetailStatusStyle(
          color: AppColors.success,
          tint: AppColors.successBg,
          glyph: LucideIcons.badgeCheck,
        );
      case _DetailStatus.alert:
        return const _DetailStatusStyle(
          color: AppColors.danger,
          tint: AppColors.dangerBg,
          glyph: LucideIcons.triangleAlert,
        );
    }
  }
}

/// Scalloped seal medallion + title, mirroring the MrBob detail header.
class _SealHeader extends StatelessWidget {
  const _SealHeader({required this.status, required this.title});

  final _DetailStatus status;
  final String title;

  @override
  Widget build(BuildContext context) {
    final _DetailStatusStyle style = _DetailStatusStyle.of(status);
    return Column(
      children: <Widget>[
        SizedBox(
          width: 104,
          height: 104,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Positioned.fill(
                child: CustomPaint(
                  painter: _SealDiscPainter(color: style.tint),
                ),
              ),
              Icon(style.glyph, color: style.color, size: 40),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: BdText.pageTitle,
        ),
      ],
    );
  }
}

class _SealDiscPainter extends CustomPainter {
  const _SealDiscPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double base = size.width / 2;
    const int bumps = 22;
    final Path path = Path();
    for (int i = 0; i <= bumps * 12; i++) {
      final double angle = i / (bumps * 12) * 2 * math.pi;
      final double radius = base * 0.90 + base * 0.10 * math.sin(angle * bumps);
      final Offset point = Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _DetailCard extends StatelessWidget {
  const _DetailCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppColors.divider),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({required this.status, required this.text});

  final _DetailStatus status;
  final String text;

  @override
  Widget build(BuildContext context) {
    final _DetailStatusStyle style = _DetailStatusStyle.of(status);
    return _DetailCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: style.tint,
              shape: BoxShape.circle,
            ),
            child: Icon(style.glyph, color: style.color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: BdText.body.copyWith(color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProgressStat {
  const _ProgressStat({required this.label, required this.value});

  final String label;
  final String value;
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({
    required this.stats,
    required this.fraction,
    required this.barColor,
  });

  final List<_ProgressStat> stats;
  final double fraction;
  final Color barColor;

  @override
  Widget build(BuildContext context) {
    return _DetailCard(
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              for (int i = 0; i < stats.length; i++)
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        stats[i].value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: BdText.metricValue,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        stats[i].label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: BdText.meta.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: fraction.clamp(0, 1),
              minHeight: 6,
              backgroundColor: AppColors.divider.withValues(alpha: 0.5),
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
        ],
      ),
    );
  }
}

/// MrBob-style chrome for the warranty branch: seal + note + info +
/// progress + actions.
class _WarrantyChrome extends StatelessWidget {
  const _WarrantyChrome({
    required this.res,
    required this.title,
    required this.sharedWithOrg,
  });

  final WarrantyBatchStatusResponse res;
  final String title;
  final bool sharedWithOrg;

  @override
  Widget build(BuildContext context) {
    final int total = res.pending + res.approved + res.rejected;
    final _DetailStatus status = res.rejected > 0
        ? _DetailStatus.alert
        : (res.pending > 0 ? _DetailStatus.processing : _DetailStatus.complete);
    final _DetailStatusStyle style = _DetailStatusStyle.of(status);
    final String note = switch (status) {
      _DetailStatus.alert =>
        '${res.rejected} of $total products need attention in this batch.',
      _DetailStatus.processing =>
        'This batch is under review. ${res.approved} of $total products approved so far.',
      _DetailStatus.complete =>
        total == 0
            ? 'This batch has no products yet.'
            : 'All $total products in this batch are approved.',
    };

    return Column(
      children: <Widget>[
        const SizedBox(height: 12),
        _SealHeader(status: status, title: title),
        const SizedBox(height: AppSpacing.x4),
        _ProgressCard(
          stats: <_ProgressStat>[
            _ProgressStat(label: 'Approved', value: '${res.approved}'),
            _ProgressStat(label: 'Pending', value: '${res.pending}'),
            _ProgressStat(label: 'Rejected', value: '${res.rejected}'),
            _ProgressStat(label: 'Total', value: '$total'),
          ],
          fraction: total == 0 ? 0 : res.approved / total,
          barColor: style.color,
        ),
        const SizedBox(height: AppSpacing.x3),
        _NoteCard(status: status, text: note),
        if (!sharedWithOrg) ...<Widget>[
          const SizedBox(height: AppSpacing.x3),
          const _SharingGateBanner(),
        ],
      ],
    );
  }
}

/// MrBob-style chrome for the verification branch.
class _VerificationChrome extends StatelessWidget {
  const _VerificationChrome({
    required this.title,
    required this.verified,
    required this.pending,
    required this.failed,
    required this.total,
    required this.sharedWithOrg,
  });

  final String title;
  final int verified;
  final int pending;
  final int failed;
  final int total;
  final bool sharedWithOrg;

  @override
  Widget build(BuildContext context) {
    final _DetailStatus status = failed > 0
        ? _DetailStatus.alert
        : (pending > 0 ? _DetailStatus.processing : _DetailStatus.complete);
    final _DetailStatusStyle style = _DetailStatusStyle.of(status);
    final String note = switch (status) {
      _DetailStatus.alert =>
        '$failed of $total records need attention in this batch.',
      _DetailStatus.processing =>
        'This batch is under review. $verified of $total records verified so far.',
      _DetailStatus.complete =>
        total == 0
            ? 'This batch has no records yet.'
            : 'All $total records in this batch are verified.',
    };

    return Column(
      children: <Widget>[
        const SizedBox(height: 12),
        _SealHeader(status: status, title: title),
        const SizedBox(height: AppSpacing.x4),
        _ProgressCard(
          stats: <_ProgressStat>[
            _ProgressStat(label: 'Verified', value: '$verified'),
            _ProgressStat(label: 'Pending', value: '$pending'),
            _ProgressStat(label: 'Failed', value: '$failed'),
            _ProgressStat(label: 'Total', value: '$total'),
          ],
          fraction: total == 0 ? 0 : verified / total,
          barColor: style.color,
        ),
        if (status != _DetailStatus.complete) ...<Widget>[
          const SizedBox(height: AppSpacing.x3),
          _NoteCard(status: status, text: note),
        ],
        if (!sharedWithOrg) ...<Widget>[
          const SizedBox(height: AppSpacing.x3),
          const _SharingGateBanner(),
        ],
      ],
    );
  }
}

class _RejectedListCard extends StatelessWidget {
  const _RejectedListCard({
    required this.info,
    required this.onView,
    required this.onDownload,
  });

  final RejectedListInfo info;
  final VoidCallback onView;
  final VoidCallback onDownload;

  static const List<String> _months = <String>[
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

  String get _subtitle {
    final int total = info.totalRejectedUsers;
    String subtitle = total > 0
        ? '$total rejected user${total == 1 ? '' : 's'}'
        : '';
    final String generated = (info.generatedAt ?? '').trim();
    if (generated.isNotEmpty) {
      final DateTime? parsed = DateTime.tryParse(generated);
      if (parsed != null) {
        final String date =
            '${parsed.day.toString().padLeft(2, '0')} '
            '${_months[(parsed.month - 1).clamp(0, _months.length - 1)]} '
            '${parsed.year}';
        subtitle = subtitle.isEmpty
            ? 'Generated $date'
            : '$subtitle • Generated $date';
      }
    }
    return subtitle;
  }

  @override
  Widget build(BuildContext context) {
    final String subtitle = _subtitle;
    return BdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              const Icon(
                Icons.description_outlined,
                color: AppColors.brandBlue,
                size: 20,
              ),
              const SizedBox(width: AppSpacing.x2),
              Expanded(
                child: Text('Rejected list', style: BdText.sectionTitle),
              ),
            ],
          ),
          if (subtitle.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(subtitle, style: BdText.meta),
          ],
          if (info.rejectedByType.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.x3),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final RejectedListByTypeItem item in info.rejectedByType)
                  if (item.verificationTypeName.trim().isNotEmpty)
                    _RejectedTypeChip(
                      label: item.verificationTypeName,
                      count: item.rejectedCount,
                    ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.x4),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onView,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.brandBlue,
                    side: const BorderSide(color: AppColors.brandBlue),
                    minimumSize: const Size.fromHeight(44),
                  ),
                  icon: const Icon(Icons.visibility_outlined, size: 18),
                  label: const Text('View'),
                ),
              ),
              const SizedBox(width: AppSpacing.x2),
              Expanded(
                child: FilledButton.icon(
                  onPressed: onDownload,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.brandBlue,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(44),
                  ),
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: const Text('Download'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RejectedTypeChip extends StatelessWidget {
  const _RejectedTypeChip({required this.label, required this.count});

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFFEE2E2),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '$label • $count',
        style: BdText.pill.copyWith(color: AppColors.danger),
      ),
    );
  }
}

class _EmptyRecords extends StatelessWidget {
  const _EmptyRecords();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.x6),
      child: Column(
        children: <Widget>[
          const Icon(
            Icons.inbox_outlined,
            size: 32,
            color: AppColors.textTertiary,
          ),
          const SizedBox(height: 8),
          Text('No records found.', style: BdText.body),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: BdText.overline),
        const SizedBox(height: 2),
        Text(subtitle, style: BdText.meta),
      ],
    );
  }
}

class _SharingGateBanner extends StatelessWidget {
  const _SharingGateBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.x4),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFFCD34D)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Icon(Icons.lock_rounded, color: Color(0xFFF59E0B), size: 20),
          const SizedBox(width: AppSpacing.x3),
          Expanded(
            child: Text(
              'Certificates not yet shared with your organization.',
              style: BdText.body.copyWith(
                fontWeight: FontWeight.w500,
                color: const Color(0xFF7C2D12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _UserTile extends StatelessWidget {
  const _UserTile({
    required this.user,
    required this.batchIsTerminal,
    required this.isProductRecord,
    required this.isCertificateLocked,
    this.opening = false,
    this.onTap,
  });

  final VerificationUser user;
  final bool batchIsTerminal;
  final bool isProductRecord;
  final bool isCertificateLocked;

  /// The SDC for this row is being looked up.
  final bool opening;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final String effectiveStatus = _effectiveStatus(
      user.overallStatusLabel.trim().isNotEmpty
          ? user.overallStatusLabel
          : user.verificationStatus,
    );
    final (_StatusStyle style, String label) = _statusStyle(effectiveStatus);
    final String imageUrl = isProductRecord
        ? user.productImageUrl
        : ((user.photoUrl ?? '').trim().isNotEmpty
              ? (user.photoUrl ?? '').trim()
              : user.firstImageDocumentUrl);
    final String? photoUrl = imageUrl.trim().isEmpty ? null : imageUrl.trim();
    final String baseTitle = isProductRecord
        ? (user.productName.trim().isEmpty
              ? 'Unnamed product'
              : user.productName)
        : (user.fullName.trim().isEmpty ? 'Unnamed' : user.fullName);
    final String serial = (user.batchSerial ?? '').trim();
    final String subtitle = isProductRecord
        ? <String>[
            if (user.skuNo.trim().isNotEmpty) 'SKU ${user.skuNo.trim()}',
            if (user.modelNo.trim().isNotEmpty) 'Model ${user.modelNo.trim()}',
            if (user.brand.trim().isNotEmpty) user.brand.trim(),
          ].join(' • ')
        : user.email;

    return Opacity(
      opacity: isCertificateLocked ? 0.52 : 1,
      child: BdCard(
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        onTap: opening ? null : onTap,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            ClipOval(
              child: Container(
                width: 40,
                height: 40,
                color: const Color(0xFFEAF2FF),
                child: photoUrl == null
                    ? Icon(
                        isProductRecord
                            ? Icons.inventory_2_rounded
                            : Icons.person_rounded,
                        size: 20,
                        color: AppColors.brandBlue,
                      )
                    : Image.network(
                        photoUrl,
                        fit: BoxFit.cover,
                        cacheWidth: 120,
                        errorBuilder:
                            (
                              BuildContext context,
                              Object error,
                              StackTrace? stackTrace,
                            ) => const Icon(
                              Icons.image_not_supported_rounded,
                              size: 20,
                              color: AppColors.brandBlue,
                            ),
                      ),
              ),
            ),
            const SizedBox(width: AppSpacing.x3),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          baseTitle,
                          textAlign: TextAlign.left,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: BdText.rowTitle,
                        ),
                      ),
                      if (serial.isNotEmpty) ...<Widget>[
                        const SizedBox(width: AppSpacing.x2),
                        _BatchSerialPill(serial: serial),
                      ],
                    ],
                  ),
                  const SizedBox(height: 1),
                  if (subtitle.trim().isNotEmpty)
                    Text(
                      subtitle,
                      textAlign: TextAlign.left,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: BdText.meta,
                    ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.start,
                    children: <Widget>[
                      // Consent is no longer a verification condition, so no
                      // per-record consent state is shown.
                      _StatusBadge(label: label, style: style),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.x2),
            SizedBox(
              width: 24,
              height: 24,
              child: opening
                  ? const Padding(
                      padding: EdgeInsets.all(3),
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      isCertificateLocked
                          ? Icons.lock_outline_rounded
                          : Icons.chevron_right_rounded,
                      color: AppColors.textTertiary,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  static (_StatusStyle, String) _statusStyle(String raw) {
    switch (raw) {
      case 'verified':
        return (const _StatusStyle.verified(), 'Verified');
      case 'partially_verified':
        return (const _StatusStyle.partial(), 'Partially Verified');
      case 'rejected':
        return (const _StatusStyle.failed(), 'Rejected');
      case 'failed':
        return (const _StatusStyle.failed(), 'Failed');
      default:
        return (const _StatusStyle.pending(), 'Pending');
    }
  }

  String _effectiveStatus(String rawStatus) {
    final String status = rawStatus.trim().toLowerCase();
    if (status.contains('rejected')) {
      return 'rejected';
    }
    if (status.contains('failed')) {
      return 'failed';
    }
    if (status.contains('partially_verified') ||
        status.contains('partially verified') ||
        status.contains('partial')) {
      return 'partially_verified';
    }
    if (status.contains('verified') ||
        status.contains('approved') ||
        status.contains('complete')) {
      return 'verified';
    }
    if (batchIsTerminal) {
      return 'verified';
    }
    return 'pending';
  }
}

class _BatchSerialPill extends StatelessWidget {
  const _BatchSerialPill({required this.serial});

  final String serial;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 92),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.blueTint,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFBFDBFE)),
      ),
      child: Text(
        serial,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: BdText.pill.copyWith(color: AppColors.deepNavy),
      ),
    );
  }
}

class _WarrantyProductTile extends StatelessWidget {
  const _WarrantyProductTile({
    required this.product,
    required this.isCertificateLocked,
    this.onTap,
  });

  final WarrantyBatchProduct product;
  final bool isCertificateLocked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (_StatusStyle style, String label) = _warrantyStatusStyle(
      product.warrantyStatus,
    );

    return Opacity(
      opacity: isCertificateLocked ? 0.52 : 1,
      child: BdCard(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    product.productName.trim().isEmpty
                        ? 'Unnamed product'
                        : product.productName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: BdText.rowTitle,
                  ),
                ),
                const SizedBox(width: AppSpacing.x2),
                _StatusBadge(label: label, style: style),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static (_StatusStyle, String) _warrantyStatusStyle(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'approved':
      case 'verified':
      case 'active':
        return (const _StatusStyle.verified(), 'Approved');
      case 'rejected':
      case 'failed':
        return (const _StatusStyle.failed(), 'Rejected');
      default:
        return (const _StatusStyle.pending(), 'Pending');
    }
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, required this.style});

  final String label;
  final _StatusStyle style;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: style.bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label, style: BdText.pill.copyWith(color: style.fg)),
    );
  }
}

class _StatusStyle {
  const _StatusStyle({required this.bg, required this.fg});

  final Color bg;
  final Color fg;

  const _StatusStyle.pending()
    : bg = const Color(0xFFFFFBEB),
      fg = const Color(0xFFF59E0B);

  const _StatusStyle.verified()
    : bg = AppColors.successBg,
      fg = AppColors.success;

  const _StatusStyle.partial()
    : bg = AppColors.warningBg,
      fg = AppColors.warning;

  const _StatusStyle.failed() : bg = AppColors.dangerBg, fg = AppColors.error;
}

/// Rows of the first sheet as text (runs in a background isolate).
List<List<String>> _parseRejectedXlsx(Uint8List bytes) {
  final xl.Excel book = xl.Excel.decodeBytes(bytes);
  if (book.tables.isEmpty) return const <List<String>>[];
  final xl.Sheet sheet = book.tables.values.first;
  final List<List<String>> rows = <List<String>>[];
  for (final List<xl.Data?> row in sheet.rows) {
    final List<String> cells = <String>[
      for (final xl.Data? cell in row) (cell?.value?.toString() ?? '').trim(),
    ];
    if (cells.every((String c) => c.isEmpty)) continue;
    rows.add(cells);
    if (rows.length > 5000) break;
  }
  return rows;
}

/// Bottom sheet that previews the rejected list as a table, with search,
/// Share and Download.
class _RejectedListSheet extends StatefulWidget {
  const _RejectedListSheet({
    required this.info,
    required this.load,
    required this.fileNameFor,
    required this.errorText,
    required this.onDownload,
  });

  final RejectedListInfo info;
  final Future<VerificationBinaryResponse> Function() load;
  final String Function(VerificationBinaryResponse res) fileNameFor;
  final String Function(Object error) errorText;
  final VoidCallback onDownload;

  @override
  State<_RejectedListSheet> createState() => _RejectedListSheetState();
}

class _RejectedListSheetState extends State<_RejectedListSheet> {
  static const String _xlsxMime =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  bool _loading = true;
  String? _error;
  Uint8List? _bytes;
  String _fileName = 'rejected_list.xlsx';
  List<String> _header = const <String>[];
  List<List<String>> _rows = const <List<String>>[];
  List<double> _widths = const <double>[];
  String _query = '';
  bool _sharing = false;
  final ScrollController _horizontal = ScrollController();

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void dispose() {
    _horizontal.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final VerificationBinaryResponse res = await widget.load();
      final List<List<String>> parsed = await compute(
        _parseRejectedXlsx,
        res.bytes,
      ).catchError((Object _) => const <List<String>>[]);
      if (!mounted) return;
      final int columns = parsed.fold<int>(
        0,
        (int m, List<String> r) => math.max(m, r.length),
      );
      List<String> pad(List<String> r) => <String>[
        ...r,
        for (int i = r.length; i < columns; i++) '',
      ];
      final List<String> header = parsed.isEmpty
          ? const <String>[]
          : pad(parsed.first);
      final List<List<String>> body = parsed.length < 2
          ? const <List<String>>[]
          : parsed.skip(1).map(pad).toList();
      setState(() {
        _bytes = res.bytes;
        _fileName = widget.fileNameFor(res);
        _header = header;
        _rows = body;
        _widths = <double>[
          for (int c = 0; c < columns; c++) _columnWidth(header, body, c),
        ];
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = widget.errorText(e);
        _loading = false;
      });
    }
  }

  /// Width from the header and the first rows, kept within readable bounds.
  static double _columnWidth(
    List<String> header,
    List<List<String>> rows,
    int c,
  ) {
    int longest = c < header.length ? header[c].length : 0;
    for (final List<String> r in rows.take(40)) {
      if (c < r.length) longest = math.max(longest, r[c].length);
    }
    return (longest * 7.5 + 28).clamp(96, 260).toDouble();
  }

  List<List<String>> get _visibleRows {
    final String q = _query.trim().toLowerCase();
    if (q.isEmpty) return _rows;
    return _rows
        .where(
          (List<String> r) => r.any((String c) => c.toLowerCase().contains(q)),
        )
        .toList();
  }

  Future<void> _share() async {
    final Uint8List? bytes = _bytes;
    if (bytes == null || _sharing) return;
    setState(() => _sharing = true);
    try {
      await Share.shareXFiles(<XFile>[
        XFile.fromData(bytes, name: _fileName, mimeType: _xlsxMime),
      ]);
    } catch (e) {
      debugPrint('[rejected-list] share failed: $e');
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final int total = widget.info.totalRejectedUsers > 0
        ? widget.info.totalRejectedUsers
        : _rows.length;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (BuildContext context, ScrollController _) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const SizedBox(height: 10),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 8, 4),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.dangerBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.person_off_outlined,
                      color: AppColors.danger,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('Rejected list', style: BdText.sectionTitle),
                        Text(
                          _loading
                              ? 'Loading…'
                              : '$total rejected · $_fileName',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: BdText.meta,
                        ),
                      ],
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
            if (widget.info.rejectedByType.isNotEmpty)
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
                  children: <Widget>[
                    for (final RejectedListByTypeItem item
                        in widget.info.rejectedByType)
                      if (item.verificationTypeName.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: BdPill(
                            label:
                                '${item.verificationTypeName} · ${item.rejectedCount}',
                            color: AppColors.danger,
                          ),
                        ),
                  ],
                ),
              ),
            Expanded(child: _body()),
            Container(
              padding: EdgeInsets.fromLTRB(
                16,
                12,
                16,
                12 + MediaQuery.paddingOf(context).bottom,
              ),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.divider)),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _bytes == null || _sharing ? null : _share,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.brandBlue,
                        side: const BorderSide(color: AppColors.border),
                        minimumSize: const Size.fromHeight(46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        textStyle: BdText.button,
                      ),
                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                      label: const Text('Share'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        widget.onDownload();
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.brandBlue,
                        minimumSize: const Size.fromHeight(46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        textStyle: BdText.button,
                      ),
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: const Text('Download'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        children: <Widget>[
          BdShimmer(
            child: Column(
              children: <Widget>[
                const BdBone(height: 40, radius: 12),
                const SizedBox(height: 12),
                const BdBone(height: 36, radius: 10),
                for (int i = 0; i < 8; i++) ...const <Widget>[
                  SizedBox(height: 8),
                  BdBone(height: 30, radius: 6),
                ],
              ],
            ),
          ),
        ],
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.cloud_off_rounded,
                size: 36,
                color: AppColors.textTertiary,
              ),
              const SizedBox(height: 10),
              Text(_error!, textAlign: TextAlign.center, style: BdText.body),
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: _fetch,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }
    if (_header.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.table_view_outlined,
                size: 36,
                color: AppColors.textTertiary,
              ),
              const SizedBox(height: 10),
              Text(
                'The preview isn’t available for this file. Share or '
                'download it to open it in a spreadsheet app.',
                textAlign: TextAlign.center,
                style: BdText.body,
              ),
            ],
          ),
        ),
      );
    }
    final List<List<String>> rows = _visibleRows;
    final double tableWidth =
        48 + _widths.fold<double>(0, (double a, double b) => a + b);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            height: 40,
            child: TextField(
              onChanged: (String v) => setState(() => _query = v),
              style: BdText.body.copyWith(color: AppColors.textPrimary),
              decoration: InputDecoration(
                hintText: 'Search name, email or reason',
                hintStyle: BdText.body.copyWith(color: AppColors.textTertiary),
                prefixIcon: const Icon(Icons.search_rounded, size: 19),
                isDense: true,
                contentPadding: EdgeInsets.zero,
                filled: true,
                fillColor: const Color(0xFFF4F6FA),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.divider),
              ),
              clipBehavior: Clip.antiAlias,
              child: Scrollbar(
                controller: _horizontal,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: _horizontal,
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: tableWidth,
                    child: Column(
                      children: <Widget>[
                        _row(-1, _header, header: true),
                        Expanded(
                          child: rows.isEmpty
                              ? Center(
                                  child: Text(
                                    'No rows match "$_query".',
                                    style: BdText.body,
                                  ),
                                )
                              : ListView.builder(
                                  padding: EdgeInsets.zero,
                                  itemExtent: 44,
                                  itemCount: rows.length,
                                  itemBuilder: (BuildContext context, int i) =>
                                      _row(i, rows[i]),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_query.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Showing ${rows.length} of ${_rows.length} rows',
                textAlign: TextAlign.center,
                style: BdText.meta.copyWith(color: AppColors.textTertiary),
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(int index, List<String> cells, {bool header = false}) {
    final TextStyle style = header
        ? BdText.overline.copyWith(color: AppColors.textSecondary)
        : BdText.meta.copyWith(color: AppColors.textPrimary);
    return Container(
      height: header ? 40 : 44,
      decoration: BoxDecoration(
        color: header
            ? const Color(0xFFF4F6FA)
            : (index.isOdd ? const Color(0xFFFAFBFD) : Colors.white),
        border: const Border(
          bottom: BorderSide(color: AppColors.divider, width: 0.6),
        ),
      ),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 48,
            child: Center(
              child: Text(
                header ? '#' : '${index + 1}',
                style: BdText.meta.copyWith(
                  color: AppColors.textTertiary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          for (int c = 0; c < _widths.length; c++)
            Container(
              width: _widths[c],
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.centerLeft,
              child: Tooltip(
                message: c < cells.length ? cells[c] : '',
                triggerMode: header
                    ? TooltipTriggerMode.manual
                    : TooltipTriggerMode.longPress,
                child: Text(
                  c < cells.length
                      ? (header ? cells[c].toUpperCase() : cells[c])
                      : '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
