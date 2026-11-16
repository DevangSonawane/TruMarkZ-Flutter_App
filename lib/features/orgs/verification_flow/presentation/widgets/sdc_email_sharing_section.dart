import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/models/holder_sdc_share_models.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/app_spacing.dart';
import '../../../../../core/theme/app_typography.dart';
import '../../../../../core/widgets/tmz_card.dart';
import '../../../data/verification_repository.dart';

class SdcEmailSharingSection extends ConsumerStatefulWidget {
  const SdcEmailSharingSection({super.key, required this.batchId});
  final String batchId;

  @override
  ConsumerState<SdcEmailSharingSection> createState() =>
      _SdcEmailSharingSectionState();
}

class _SdcEmailSharingSectionState
    extends ConsumerState<SdcEmailSharingSection> {
  SdcEmailSharesResponse? _data;
  Object? _error;
  bool _loading = true;
  bool _sending = false;
  bool _expanded = false;
  int _mode = 0;
  final Set<String> _selected = <String>{};
  final List<String> _bulkEmails = <String>[];
  final Map<String, List<String>> _rowEmails = <String, List<String>>{};
  final Set<String> _serverInvalidEmails = <String>{};
  SdcEmailShareResult? _result;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final SdcEmailSharesResponse data = await ref
          .read(verificationRepositoryProvider)
          .getSdcEmailShares(widget.batchId);
      if (!mounted) return;
      setState(() {
        _data = data;
        _selected.removeWhere(
          (String id) => !data.holders.any(
            (SdcEmailShareHolder h) => h.userId == id && h.canShare,
          ),
        );
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<SdcEmailShareHolder> get _eligible =>
      _data?.holders.where((SdcEmailShareHolder h) => h.canShare).toList() ??
      const <SdcEmailShareHolder>[];
  int get _maxRecipients => _data?.limits.maxRecipientsPerRequest ?? 100;
  int get _maxHolders => _data?.limits.maxSdcsPerRequest ?? 50;

  List<String> _normalise(List<String> values) => values
      .expand((String v) => v.split(RegExp(r'[,;\s]+')))
      .map((String v) => v.trim())
      .where((String v) => v.isNotEmpty)
      .toSet()
      .toList();
  bool _isEmail(String value) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value);
  bool _emailsValid(List<String> emails) =>
      emails.isNotEmpty &&
      emails.length <= _maxRecipients &&
      emails.every(_isEmail);

  Future<void> _send() async {
    if (_sending) return;
    final List<String> bulk = _normalise(_bulkEmails);
    final Map<String, List<String>> rows = <String, List<String>>{
      for (final SdcEmailShareHolder h in _eligible)
        h.userId: _normalise(_rowEmails[h.userId] ?? const <String>[]),
    };
    final bool valid = _mode == 0
        ? _selected.isNotEmpty &&
              _selected.length <= _maxHolders &&
              _emailsValid(bulk)
        : rows.values.any((List<String> e) => e.isNotEmpty) &&
              rows.values.every(
                (List<String> e) => e.isEmpty || _emailsValid(e),
              );
    if (!valid) {
      _show(
        'Select available SDCs and enter valid email addresses within the stated limits.',
      );
      return;
    }
    setState(() => _sending = true);
    try {
      final SdcEmailShareResult result;
      if (_mode == 0) {
        result = await ref
            .read(verificationRepositoryProvider)
            .sendSdcEmailSharesBulk(
              widget.batchId,
              emails: bulk,
              selectAll: _selected.length == _eligible.length,
              userIds: _selected.length == _eligible.length
                  ? null
                  : _selected.toList(),
            );
      } else {
        result = await ref
            .read(verificationRepositoryProvider)
            .sendSdcEmailSharesHolderWise(
              widget.batchId,
              rows.entries
                  .map(
                    (MapEntry<String, List<String>> e) => <String, dynamic>{
                      'user_id': e.key,
                      'emails': e.value,
                    },
                  )
                  .toList(),
            );
      }
      if (!mounted) return;
      setState(() {
        _result = result;
        _serverInvalidEmails
          ..clear()
          ..addAll(
            <String>{
              ...result.invalidEmails,
              for (final SdcEmailShareHolderResult holder in result.holders)
                ...holder.invalidEmails,
            }.map((String email) => email.toLowerCase()),
          );
        final Set<String> accepted = <String>{
          for (final SdcEmailShareRecipientResult r in result.recipients)
            if (r.status == 'email_accepted') r.email.toLowerCase(),
          for (final SdcEmailShareHolderResult h in result.holders)
            for (final SdcEmailShareRecipientResult r in h.recipients)
              if (r.status == 'email_accepted') r.email.toLowerCase(),
        };
        if (_mode == 0) {
          _bulkEmails.removeWhere(
            (String e) => accepted.contains(e.toLowerCase()),
          );
        }
        for (final List<String> emails in _rowEmails.values) {
          emails.removeWhere((String e) => accepted.contains(e.toLowerCase()));
        }
      });
      _show(result.message);
    } on ApiException catch (error) {
      _show(error.message);
    } catch (_) {
      _show('Could not send the SDC email. Please try again.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _show(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(AppSpacing.x3),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return TMZCard(
        child: Row(
          children: <Widget>[
            const Expanded(child: Text('Unable to load SDC email sharing.')),
            TextButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }
    final bool all =
        _eligible.isNotEmpty &&
        _eligible.every(
          (SdcEmailShareHolder h) => _selected.contains(h.userId),
        );
    return TMZCard(
      padding: const EdgeInsets.all(AppSpacing.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Share SDC via Email',
                    style: AppTypography.heading2,
                  ),
                ),
                Icon(
                  _expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                ),
              ],
            ),
          ),
          if (_expanded) ...<Widget>[
            const SizedBox(height: AppSpacing.x2),
            Text(
              'Email already-generated SDC PDFs to any recipient. Email recipients are not granted report access.',
              style: AppTypography.caption.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            if (_data!.permissionBased)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  "Reports linked from these certificates still require the holder's approval.",
                  style: AppTypography.caption.copyWith(
                    color: AppColors.brandBlue,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            const SizedBox(height: AppSpacing.x3),
            SegmentedButton<int>(
              segments: const <ButtonSegment<int>>[
                ButtonSegment<int>(value: 0, label: Text('Bulk')),
                ButtonSegment<int>(value: 1, label: Text('Holder-wise')),
              ],
              selected: <int>{_mode},
              onSelectionChanged: _sending
                  ? null
                  : (Set<int> value) => setState(() => _mode = value.first),
            ),
            const SizedBox(height: AppSpacing.x3),
            if (_mode == 0) ...<Widget>[
              Row(
                children: <Widget>[
                  Checkbox(
                    value: all,
                    tristate: _selected.isNotEmpty && !all,
                    onChanged: _sending
                        ? null
                        : (bool? value) => setState(() {
                            if (value == true) {
                              _selected.addAll(
                                _eligible.map(
                                  (SdcEmailShareHolder h) => h.userId,
                                ),
                              );
                            } else {
                              _selected.clear();
                            }
                          }),
                  ),
                  Text(
                    'Select all available (${_eligible.length})',
                    style: AppTypography.caption,
                  ),
                ],
              ),
              ..._data!.holders.map(
                (SdcEmailShareHolder h) => CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: _selected.contains(h.userId),
                  onChanged: h.canShare && !_sending
                      ? (bool? value) => setState(() {
                          if (value == true) {
                            _selected.add(h.userId);
                          } else {
                            _selected.remove(h.userId);
                          }
                        })
                      : null,
                  title: Text(
                    h.fullName.isEmpty ? 'Unnamed holder' : h.fullName,
                  ),
                  subtitle: h.canShare
                      ? const Text(
                          'SDC ready',
                          style: TextStyle(color: AppColors.success),
                        )
                      : Text(
                          h.reason ?? h.sdcStatus,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                          ),
                        ),
                ),
              ),
              _EmailChips(
                label: 'Recipient email addresses',
                emails: _bulkEmails,
                serverInvalidEmails: _serverInvalidEmails,
                enabled: !_sending,
                onChanged: (List<String> value) => setState(() {
                  _bulkEmails
                    ..clear()
                    ..addAll(value);
                }),
              ),
            ] else ...<Widget>[
              ..._data!.holders.map(
                (SdcEmailShareHolder h) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Opacity(
                    opacity: h.canShare ? 1 : .55,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          h.fullName.isEmpty ? 'Unnamed holder' : h.fullName,
                          style: AppTypography.body2.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (!h.canShare)
                          Text(
                            h.reason ?? h.sdcStatus,
                            style: AppTypography.caption.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          )
                        else
                          _EmailChips(
                            label: 'Recipient email addresses',
                            emails: _rowEmails.putIfAbsent(
                              h.userId,
                              () => <String>[],
                            ),
                            serverInvalidEmails: _serverInvalidEmails,
                            enabled: !_sending,
                            onChanged: (List<String> value) =>
                                setState(() => _rowEmails[h.userId] = value),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.x2),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _sending ? null : _send,
                child: _sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Send SDC by Email'),
              ),
            ),
            Text(
              'Limits: up to $_maxHolders SDCs and $_maxRecipients recipients per request.',
              style: AppTypography.caption.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            if (_result != null) _Results(result: _result!),
          ],
        ],
      ),
    );
  }
}

class _EmailChips extends StatefulWidget {
  const _EmailChips({
    required this.label,
    required this.emails,
    required this.serverInvalidEmails,
    required this.enabled,
    required this.onChanged,
  });
  final String label;
  final List<String> emails;
  final Set<String> serverInvalidEmails;
  final bool enabled;
  final ValueChanged<List<String>> onChanged;
  @override
  State<_EmailChips> createState() => _EmailChipsState();
}

class _EmailChipsState extends State<_EmailChips> {
  final TextEditingController _controller = TextEditingController();
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _add() {
    final List<String> additions = _controller.text
        .split(RegExp(r'[,;\s]+'))
        .map((String e) => e.trim())
        .where((String e) => e.isNotEmpty)
        .toList();
    if (additions.isNotEmpty) {
      widget.onChanged(<String>[...widget.emails, ...additions]);
    }
    _controller.clear();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(widget.label, style: AppTypography.caption),
        Wrap(
          spacing: 6,
          children: widget.emails
              .map(
                (String email) => InputChip(
                  label: Text(email),
                  backgroundColor:
                      (RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email) &&
                          !widget.serverInvalidEmails.contains(
                            email.toLowerCase(),
                          ))
                      ? null
                      : AppColors.danger.withValues(alpha: .12),
                  onDeleted: widget.enabled
                      ? () => widget.onChanged(
                          widget.emails
                              .where((String e) => e != email)
                              .toList(),
                        )
                      : null,
                ),
              )
              .toList(),
        ),
        TextField(
          controller: _controller,
          enabled: widget.enabled,
          keyboardType: TextInputType.emailAddress,
          onSubmitted: (_) => _add(),
          onChanged: (String v) {
            if (RegExp(r'[,;\s]$').hasMatch(v)) _add();
          },
          decoration: InputDecoration(
            hintText: 'Type an email, then press Enter',
            suffixIcon: IconButton(
              onPressed: widget.enabled ? _add : null,
              icon: const Icon(Icons.add_rounded),
            ),
          ),
        ),
      ],
    ),
  );
}

class _Results extends StatelessWidget {
  const _Results({required this.result});
  final SdcEmailShareResult result;
  @override
  Widget build(BuildContext context) {
    final List<Widget> rows = <Widget>[
      ...result.recipients.map(
        (SdcEmailShareRecipientResult r) => _line(r.email, r.status, r.error),
      ),
      ...result.holders.expand(
        (SdcEmailShareHolderResult h) => h.recipients.isEmpty
            ? <Widget>[_line(h.fullName, h.status, h.error)]
            : h.recipients.map(
                (SdcEmailShareRecipientResult r) =>
                    _line('${h.fullName}: ${r.email}', r.status, r.error),
              ),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Send results',
            style: AppTypography.body2.copyWith(fontWeight: FontWeight.w700),
          ),
          ...rows,
        ],
      ),
    );
  }

  Widget _line(String subject, String status, String? error) => Padding(
    padding: const EdgeInsets.only(top: 5),
    child: Text(
      '$subject — ${status == 'email_accepted' ? 'Sent' : status.replaceAll('_', ' ')}${error == null ? '' : ': $error'}',
      style: AppTypography.caption.copyWith(
        color: status == 'email_accepted'
            ? AppColors.success
            : AppColors.textSecondary,
      ),
    ),
  );
}
