import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/models/holder_sdc_share_models.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/app_spacing.dart';
import '../../../../../core/theme/app_typography.dart';
import '../../../../../core/widgets/tmz_button.dart';
import '../../../../../core/widgets/tmz_card.dart';
import '../../../data/verification_repository.dart';

class HolderSdcSharingSection extends ConsumerStatefulWidget {
  const HolderSdcSharingSection({super.key, required this.batchId});

  final String batchId;

  @override
  ConsumerState<HolderSdcSharingSection> createState() =>
      _HolderSdcSharingSectionState();
}

class _HolderSdcSharingSectionState
    extends ConsumerState<HolderSdcSharingSection> {
  HolderSdcSharesResponse? _data;
  Object? _error;
  bool _loading = true;
  bool _sending = false;
  bool _resend = false;
  bool _expanded = false;
  bool _forbidden = false;
  final Set<String> _selectedIds = <String>{};
  List<HolderSdcShareResult> _results = const <HolderSdcShareResult>[];
  int _requested = 0;
  int _emailAccepted = 0;
  DateTime? _retryUntil;
  Timer? _retryTimer;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final HolderSdcSharesResponse data = await ref
          .read(verificationRepositoryProvider)
          .getHolderShares(widget.batchId);
      if (!mounted) return;
      setState(() {
        _data = data;
        _forbidden = false;
        _selectedIds.removeWhere(
          (String id) => !data.holders.any(
            (HolderSdcShareRow h) => h.userId == id && h.canSend,
          ),
        );
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _forbidden = error.statusCode == 403);
      if (error.statusCode != 403) _error = error;
    } catch (error) {
      if (mounted) _error = error;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<HolderSdcShareRow> get _eligible =>
      _data?.holders
          .where((HolderSdcShareRow holder) => holder.canSend)
          .toList() ??
      const <HolderSdcShareRow>[];

  @override
  void dispose() {
    _retryTimer?.cancel();
    super.dispose();
  }

  Future<void> _send() async {
    final List<String> ids = _selectedIds.toList();
    if (ids.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _results = const <HolderSdcShareResult>[];
      _requested = 0;
      _emailAccepted = 0;
    });
    final List<HolderSdcShareResult> results = <HolderSdcShareResult>[];
    int requested = 0;
    int accepted = 0;
    try {
      for (int start = 0; start < ids.length; start += 25) {
        final List<String> chunk = ids.sublist(
          start,
          (start + 25).clamp(0, ids.length),
        );
        final HolderSdcShareResponse response = await ref
            .read(verificationRepositoryProvider)
            .sendHolderShares(widget.batchId, chunk, resend: _resend);
        requested += response.requested;
        accepted += response.emailAccepted;
        results.addAll(response.results);
      }
      if (!mounted) return;
      setState(() {
        _requested = requested;
        _emailAccepted = accepted;
        _results = results;
        _selectedIds.clear();
      });
      await _reload();
    } on ApiException catch (error) {
      if (!mounted) return;
      String retry = '';
      if (error.statusCode == 429) {
        final Duration wait = error.retryAfter ?? const Duration(minutes: 1);
        _retryUntil = DateTime.now().add(wait);
        _retryTimer?.cancel();
        _retryTimer = Timer(wait, () {
          if (mounted) setState(() => _retryUntil = null);
        });
        retry = ' Too many send attempts. Try again in ${_waitLabel(wait)}.';
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('${error.message}$retry')));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_forbidden) return const SizedBox.shrink();
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.x3),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return TMZCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Unable to load SDC sharing', style: AppTypography.heading2),
            const SizedBox(height: AppSpacing.x2),
            Text(
              'Please check your connection and retry.',
              style: AppTypography.body2,
            ),
            const SizedBox(height: AppSpacing.x3),
            TMZButton(label: 'Retry', onPressed: _reload, fullWidth: false),
          ],
        ),
      );
    }
    final List<HolderSdcShareRow> holders =
        _data?.holders ?? const <HolderSdcShareRow>[];
    final bool rateLimited = _retryUntil?.isAfter(DateTime.now()) == true;
    final bool allEligibleSelected =
        _eligible.isNotEmpty &&
        _eligible.every(
          (HolderSdcShareRow holder) => _selectedIds.contains(holder.userId),
        );
    return TMZCard(
      padding: const EdgeInsets.all(AppSpacing.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Share SDCs with individual holders',
                      style: AppTypography.body2.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Icon(
                    _expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: AppColors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeInOutCubic,
            alignment: Alignment.topCenter,
            child: _expanded
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const SizedBox(height: AppSpacing.x1),
                      Text(
                        'Send each eligible holder their own SDC PDF at their registered email address.',
                        style: AppTypography.caption.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.x2),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              'Resend to holders already shared',
                              style: AppTypography.caption.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                          Switch(
                            value: _resend,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            trackOutlineColor:
                                const WidgetStatePropertyAll<Color>(
                                  AppColors.border,
                                ),
                            trackOutlineWidth:
                                const WidgetStatePropertyAll<double>(1),
                            onChanged: _sending || rateLimited
                                ? null
                                : (bool value) =>
                                      setState(() => _resend = value),
                          ),
                        ],
                      ),
                      Row(
                        children: <Widget>[
                          Transform.scale(
                            scale: 0.82,
                            child: Checkbox(
                              value: allEligibleSelected,
                              tristate:
                                  _selectedIds.isNotEmpty &&
                                  !allEligibleSelected,
                              onChanged:
                                  _eligible.isEmpty || _sending || rateLimited
                                  ? null
                                  : (bool? selected) => setState(() {
                                      if (selected == true) {
                                        _selectedIds.addAll(
                                          _eligible.map(
                                            (HolderSdcShareRow h) => h.userId,
                                          ),
                                        );
                                      } else {
                                        _selectedIds.removeAll(
                                          _eligible.map(
                                            (HolderSdcShareRow h) => h.userId,
                                          ),
                                        );
                                      }
                                    }),
                            ),
                          ),
                          Text(
                            'Select all eligible (${_eligible.length})',
                            style: AppTypography.caption.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const Divider(),
                      if (holders.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpacing.x3,
                          ),
                          child: Text(
                            'No holders found for this batch.',
                            style: AppTypography.body2,
                          ),
                        ),
                      for (final HolderSdcShareRow holder in holders)
                        _HolderRow(
                          holder: holder,
                          selected: _selectedIds.contains(holder.userId),
                          enabled: holder.canSend && !_sending && !rateLimited,
                          onChanged: (bool? selected) => setState(() {
                            if (selected == true) {
                              _selectedIds.add(holder.userId);
                            } else {
                              _selectedIds.remove(holder.userId);
                            }
                          }),
                        ),
                      const SizedBox(height: AppSpacing.x2),
                      SizedBox(
                        height: 42,
                        width: double.infinity,
                        child: FilledButton(
                          onPressed:
                              _selectedIds.isEmpty || rateLimited || _sending
                              ? null
                              : _send,
                          child: _sending
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  rateLimited
                                      ? 'Sending temporarily limited'
                                      : _selectedIds.isEmpty
                                      ? 'Select eligible holders'
                                      : 'Send SDCs (${_selectedIds.length})',
                                  style: AppTypography.body2.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ),
                      if (_requested > 0) ...<Widget>[
                        const SizedBox(height: AppSpacing.x3),
                        Text(
                          '$_emailAccepted of $_requested emails accepted',
                          style: AppTypography.heading2,
                        ),
                        const SizedBox(height: AppSpacing.x2),
                        for (final HolderSdcShareResult result in _results)
                          _ResultRow(result: result),
                      ],
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class _HolderRow extends StatelessWidget {
  const _HolderRow({
    required this.holder,
    required this.selected,
    required this.enabled,
    required this.onChanged,
  });
  final HolderSdcShareRow holder;
  final bool selected;
  final bool enabled;
  final ValueChanged<bool?> onChanged;

  @override
  Widget build(BuildContext context) => CheckboxListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    visualDensity: VisualDensity.compact,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    value: selected,
    onChanged: enabled ? onChanged : null,
    controlAffinity: ListTileControlAffinity.leading,
    title: Row(
      children: <Widget>[
        Expanded(
          child: Text(
            holder.fullName.isEmpty ? 'Unnamed holder' : holder.fullName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.caption.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(width: 6),
        _ShareStateIcon(
          label: 'SDC: ${_sdcLabel(holder)}',
          state: _sdcState(holder),
        ),
        const SizedBox(width: 5),
        _ShareStateIcon(
          label: 'Email: ${_sharingLabel(holder.sharingStatus)}',
          state: _sharingState(holder.sharingStatus),
        ),
      ],
    ),
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          holder.hasValidEmail
              ? (holder.email ?? 'No valid email')
              : 'No valid email',
          style: AppTypography.caption.copyWith(color: AppColors.textSecondary),
        ),
        if (holder.lastAttemptAt != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              'Last attempt: ${_localTime(holder.lastAttemptAt!)}',
              style: AppTypography.caption.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ),
        if (holder.lastError != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              holder.lastError!,
              style: AppTypography.caption.copyWith(color: AppColors.danger),
            ),
          ),
      ],
    ),
  );
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.result});
  final HolderSdcShareResult result;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      '${result.fullName.isEmpty ? result.userId : result.fullName}: ${_resultLabel(result.status)}${result.error == null ? '' : ' — ${result.error}'}',
      style: AppTypography.caption.copyWith(
        color: result.status == 'email_accepted'
            ? AppColors.success
            : AppColors.textSecondary,
      ),
    ),
  );
}

enum _ShareState { success, failed, inactive, pending }

class _ShareStateIcon extends StatelessWidget {
  const _ShareStateIcon({required this.label, required this.state});
  final String label;
  final _ShareState state;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color color) = switch (state) {
      _ShareState.success => (Icons.check_circle_rounded, AppColors.success),
      _ShareState.failed => (Icons.cancel_rounded, AppColors.danger),
      _ShareState.pending => (Icons.schedule_rounded, AppColors.brandBlue),
      _ShareState.inactive => (Icons.circle_outlined, AppColors.textTertiary),
    };
    return Tooltip(
      message: label,
      child: Icon(icon, size: 17, color: color),
    );
  }
}

String _sdcLabel(HolderSdcShareRow h) => switch (h.sdcStatus) {
  'not_generated' => 'Not Generated',
  'mapping_unavailable' => 'Not Available (cannot be identified)',
  'mapping_ambiguous' => 'Not Available (ambiguous record)',
  'generated' when h.sharingStatus == 'not_shared' => 'Generated — Not Shared',
  _ => h.sdcStatus.replaceAll('_', ' '),
};
String _sharingLabel(String status) => switch (status) {
  'in_progress' => 'Sending',
  'shared' => 'Shared — Email Accepted',
  'failed' => 'Failed',
  'not_shared' => 'Not Shared',
  _ => status.replaceAll('_', ' '),
};
_ShareState _sdcState(HolderSdcShareRow holder) => switch (holder.sdcStatus) {
  'generated' => _ShareState.success,
  'mapping_unavailable' || 'mapping_ambiguous' => _ShareState.failed,
  _ => _ShareState.inactive,
};

_ShareState _sharingState(String status) => switch (status) {
  'shared' => _ShareState.success,
  'failed' => _ShareState.failed,
  'in_progress' => _ShareState.pending,
  _ => _ShareState.inactive,
};
String _resultLabel(String status) => switch (status) {
  'email_accepted' => 'Email accepted',
  'recently_sent' => 'Sent recently — try later',
  'daily_limit_reached' => 'Daily limit reached',
  'already_shared' => 'Already shared',
  _ => status.replaceAll('_', ' '),
};
String _waitLabel(Duration wait) => wait.inMinutes > 0
    ? '${wait.inMinutes} minute${wait.inMinutes == 1 ? '' : 's'}'
    : '${wait.inSeconds} seconds';

String _localTime(String value) {
  final DateTime? parsed = DateTime.tryParse(value);
  if (parsed == null) return value;
  final DateTime local = parsed.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.day}/${two(local.month)}/${local.year} '
      '${two(local.hour)}:${two(local.minute)}';
}
