import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/models/holder_sdc_share_models.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../data/verification_repository.dart';
import 'batch_detail_ui.dart';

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
    if (_loading && _data == null) return const BdSectionSkeleton();
    if (_error != null && _data == null) {
      return BdCard(
        child: Row(
          children: <Widget>[
            const Icon(
              Icons.people_outline_rounded,
              color: AppColors.textTertiary,
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text('Couldn’t load holder sharing.', style: BdText.body),
            ),
            TextButton(onPressed: _reload, child: const Text('Retry')),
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
    final int shared = holders
        .where((HolderSdcShareRow h) => h.sharingStatus == 'shared')
        .length;
    return BdSection(
      icon: Icons.people_alt_outlined,
      title: 'Share SDCs with holders',
      subtitle: holders.isEmpty
          ? 'No holders in this batch'
          : '$shared of ${holders.length} holders have received their SDC',
      badge: _eligible.isNotEmpty ? '${_eligible.length} to send' : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'Each holder receives their own SDC PDF at their registered email.',
            style: BdText.body,
          ),
          const SizedBox(height: 12),
          const _Legend(),
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.divider),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: <Widget>[
                _TableHeader(
                  value: allEligibleSelected
                      ? true
                      : (_selectedIds.isEmpty ? false : null),
                  onChanged: _eligible.isEmpty || _sending || rateLimited
                      ? null
                      : (bool? _) => setState(() {
                          if (allEligibleSelected) {
                            _selectedIds.clear();
                          } else {
                            _selectedIds.addAll(
                              _eligible.map((HolderSdcShareRow h) => h.userId),
                            );
                          }
                        }),
                ),
                if (holders.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      'No holders found for this batch.',
                      style: BdText.body,
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 360),
                    child: ListView.builder(
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      itemCount: holders.length,
                      itemBuilder: (BuildContext context, int i) {
                        final HolderSdcShareRow holder = holders[i];
                        return _HolderRow(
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
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Resend to already shared',
                      style: BdText.meta.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      'Include holders who already received it',
                      style: BdText.meta.copyWith(
                        fontSize: 11.5,
                        color: AppColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: _resend,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: _sending || rateLimited
                    ? null
                    : (bool value) => setState(() => _resend = value),
              ),
            ],
          ),
          const SizedBox(height: 12),
          BdPrimaryButton(
            label: rateLimited
                ? 'Sending temporarily limited'
                : _selectedIds.isEmpty
                ? 'Select holders to send'
                : 'Send SDC to ${_selectedIds.length} holder${_selectedIds.length == 1 ? '' : 's'}',
            icon: Icons.send_rounded,
            loading: _sending,
            onPressed: _selectedIds.isEmpty || rateLimited ? null : _send,
          ),
          if (_requested > 0) ...<Widget>[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.divider),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text('Last send', style: BdText.rowTitle),
                      ),
                      BdPill(
                        label: '$_emailAccepted of $_requested accepted',
                        color: _emailAccepted == _requested
                            ? AppColors.success
                            : AppColors.warning,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  for (final HolderSdcShareResult result in _results)
                    _ResultRow(result: result),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Explains the two status columns.
class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    Widget item(IconData icon, Color color, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Text(label, style: BdText.meta.copyWith(fontSize: 11.5)),
      ],
    );
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: <Widget>[
        item(Icons.check_circle_rounded, AppColors.success, 'Done'),
        item(Icons.schedule_rounded, AppColors.brandBlue, 'Sending'),
        item(Icons.cancel_rounded, AppColors.danger, 'Problem'),
        item(
          Icons.radio_button_unchecked_rounded,
          AppColors.textTertiary,
          'Not yet',
        ),
      ],
    );
  }
}

const double _statusColumnWidth = 56;

class _TableHeader extends StatelessWidget {
  const _TableHeader({required this.value, required this.onChanged});

  final bool? value;
  final ValueChanged<bool?>? onChanged;

  @override
  Widget build(BuildContext context) {
    Widget column(IconData icon, String label, String tooltip) => Tooltip(
      message: tooltip,
      triggerMode: TooltipTriggerMode.tap,
      child: SizedBox(
        width: _statusColumnWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 15, color: AppColors.textSecondary),
            const SizedBox(height: 2),
            Text(label, style: BdText.overline.copyWith(fontSize: 10)),
          ],
        ),
      ),
    );
    return Container(
      color: const Color(0xFFF4F6FA),
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
      child: Row(
        children: <Widget>[
          Checkbox(
            value: value,
            tristate: true,
            onChanged: onChanged,
            visualDensity: VisualDensity.compact,
          ),
          Expanded(child: Text('HOLDER', style: BdText.overline)),
          column(
            Icons.description_outlined,
            'SDC',
            'Has the holder’s SDC been generated?',
          ),
          column(
            Icons.mark_email_read_outlined,
            'EMAIL',
            'Has the SDC been emailed to the holder?',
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
  Widget build(BuildContext context) {
    final String subtitle = holder.hasValidEmail
        ? (holder.email ?? 'No valid email')
        : 'No valid email';
    return Material(
      color: selected ? AppColors.blueTint.withAlpha(120) : Colors.white,
      child: InkWell(
        onTap: enabled ? () => onChanged(!selected) : null,
        child: Container(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
          decoration: const BoxDecoration(
            border: Border(
              top: BorderSide(color: AppColors.divider, width: 0.6),
            ),
          ),
          child: Row(
            children: <Widget>[
              Checkbox(
                value: selected,
                onChanged: enabled ? onChanged : null,
                visualDensity: VisualDensity.compact,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      holder.fullName.isEmpty
                          ? 'Unnamed holder'
                          : holder.fullName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: BdText.rowTitle.copyWith(fontSize: 13),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: BdText.meta.copyWith(
                        fontSize: 11.5,
                        color: holder.hasValidEmail
                            ? AppColors.textSecondary
                            : AppColors.danger,
                      ),
                    ),
                    if (holder.lastError != null)
                      Text(
                        holder.lastError!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: BdText.meta.copyWith(
                          fontSize: 11.5,
                          color: AppColors.danger,
                        ),
                      )
                    else if (holder.lastAttemptAt != null)
                      Text(
                        'Last sent ${_localTime(holder.lastAttemptAt!)}',
                        style: BdText.meta.copyWith(
                          fontSize: 11,
                          color: AppColors.textTertiary,
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(
                width: _statusColumnWidth,
                child: Center(
                  child: _ShareStateIcon(
                    label: 'SDC: ${_sdcLabel(holder)}',
                    state: _sdcState(holder),
                  ),
                ),
              ),
              SizedBox(
                width: _statusColumnWidth,
                child: Center(
                  child: _ShareStateIcon(
                    label: 'Email: ${_sharingLabel(holder.sharingStatus)}',
                    state: _sharingState(holder.sharingStatus),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.result});
  final HolderSdcShareResult result;
  @override
  Widget build(BuildContext context) {
    final bool ok = result.status == 'email_accepted';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            ok ? Icons.check_circle_rounded : Icons.error_rounded,
            size: 16,
            color: ok ? AppColors.success : AppColors.danger,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${result.fullName.isEmpty ? result.userId : result.fullName} · '
              '${_resultLabel(result.status)}'
              '${result.error == null ? '' : ' — ${result.error}'}',
              style: BdText.meta.copyWith(
                color: ok ? AppColors.textPrimary : AppColors.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }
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
      _ShareState.inactive => (
        Icons.radio_button_unchecked_rounded,
        AppColors.textTertiary,
      ),
    };
    return Tooltip(
      message: label,
      triggerMode: TooltipTriggerMode.tap,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Icon(icon, size: 19, color: color),
      ),
    );
  }
}

String _sdcLabel(HolderSdcShareRow h) => switch (h.sdcStatus) {
  'not_generated' => 'Not Generated',
  'mapping_unavailable' => 'Not Available (cannot be identified)',
  'mapping_ambiguous' => 'Not Available (ambiguous record)',
  'generated' => 'Generated',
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
