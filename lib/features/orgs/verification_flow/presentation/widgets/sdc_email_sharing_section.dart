import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/models/holder_sdc_share_models.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../data/verification_repository.dart';
import 'batch_detail_ui.dart';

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
    if (_loading && _data == null) return const BdSectionSkeleton();
    if (_error != null && _data == null) {
      return BdCard(
        child: Row(
          children: <Widget>[
            const Icon(
              Icons.mail_outline_rounded,
              color: AppColors.textTertiary,
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Couldn’t load SDC email sharing.',
                style: BdText.body,
              ),
            ),
            TextButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }
    final SdcEmailSharesResponse data = _data!;
    final int ready = _eligible.length;
    return BdSection(
      icon: Icons.forward_to_inbox_rounded,
      title: 'Share SDC via Email',
      subtitle: ready == 0
          ? 'No SDCs ready to email yet'
          : '$ready of ${data.holders.length} SDCs ready to email',
      badge: ready > 0 ? '$ready ready' : null,
      badgeColor: AppColors.success,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'Email generated SDC PDFs to anyone. Recipients get the PDF '
            'only — they are not granted report access.',
            style: BdText.body,
          ),
          if (data.permissionBased) ...<Widget>[
            const SizedBox(height: 10),
            const BdCallout(
              icon: Icons.lock_outline_rounded,
              text:
                  'Reports linked from these certificates still need the '
                  'holder’s approval to open.',
            ),
          ],
          const SizedBox(height: 14),
          BdSegmented(
            labels: const <String>['Same recipients', 'Per holder'],
            icons: const <IconData>[
              Icons.group_outlined,
              Icons.person_outline_rounded,
            ],
            selected: _mode,
            onChanged: _sending ? null : (int v) => setState(() => _mode = v),
          ),
          const SizedBox(height: 16),
          if (_mode == 0) ..._bulkMode(data) else ..._holderMode(data),
          const SizedBox(height: 16),
          BdPrimaryButton(
            label: _sendLabel(),
            icon: Icons.send_rounded,
            loading: _sending,
            onPressed: _canSend ? _send : null,
          ),
          const SizedBox(height: 8),
          Text(
            'Up to $_maxHolders SDCs and $_maxRecipients recipients per send.',
            textAlign: TextAlign.center,
            style: BdText.meta.copyWith(color: AppColors.textTertiary),
          ),
          if (_result != null) ...<Widget>[
            const SizedBox(height: 16),
            _Results(result: _result!),
          ],
        ],
      ),
    );
  }

  bool get _canSend {
    if (_sending) return false;
    if (_mode == 0) {
      return _selected.isNotEmpty && _normalise(_bulkEmails).isNotEmpty;
    }
    return _rowEmails.values.any((List<String> e) => _normalise(e).isNotEmpty);
  }

  String _sendLabel() {
    if (_mode == 0) {
      final int recipients = _normalise(_bulkEmails).length;
      if (_selected.isEmpty) return 'Select SDCs to send';
      if (recipients == 0) return 'Add a recipient';
      return 'Send ${_selected.length} SDC${_selected.length == 1 ? '' : 's'} '
          'to $recipients recipient${recipients == 1 ? '' : 's'}';
    }
    final int holders = _rowEmails.values
        .where((List<String> e) => _normalise(e).isNotEmpty)
        .length;
    return holders == 0
        ? 'Add recipients for a holder'
        : 'Send to $holders holder${holders == 1 ? '' : 's'}';
  }

  List<Widget> _bulkMode(SdcEmailSharesResponse data) {
    final bool all =
        _eligible.isNotEmpty &&
        _eligible.every(
          (SdcEmailShareHolder h) => _selected.contains(h.userId),
        );
    return <Widget>[
      Text('SEND TO', style: BdText.overline),
      const SizedBox(height: 8),
      _EmailChips(
        emails: _bulkEmails,
        serverInvalidEmails: _serverInvalidEmails,
        enabled: !_sending,
        onChanged: (List<String> value) => setState(() {
          _bulkEmails
            ..clear()
            ..addAll(value);
        }),
      ),
      const SizedBox(height: 18),
      Row(
        children: <Widget>[
          Expanded(child: Text('SDCS TO INCLUDE', style: BdText.overline)),
          Text(
            '${_selected.length} of ${_eligible.length} selected',
            style: BdText.meta,
          ),
        ],
      ),
      const SizedBox(height: 8),
      Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.divider),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: <Widget>[
            _HolderCheckRow(
              header: true,
              title: 'Select all ready',
              trailing: '${_eligible.length}',
              value: all ? true : (_selected.isEmpty ? false : null),
              onChanged: _eligible.isEmpty || _sending
                  ? null
                  : (bool? v) => setState(() {
                      if (v == true || (!all && _selected.isNotEmpty)) {
                        _selected.addAll(
                          _eligible.map((SdcEmailShareHolder h) => h.userId),
                        );
                      } else {
                        _selected.clear();
                      }
                    }),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 300),
              child: ListView.builder(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: data.holders.length,
                itemBuilder: (BuildContext context, int i) {
                  final SdcEmailShareHolder h = data.holders[i];
                  return _HolderCheckRow(
                    title: h.fullName.isEmpty ? 'Unnamed holder' : h.fullName,
                    status: h.canShare ? 'Ready' : (h.reason ?? _pretty(h)),
                    ready: h.canShare,
                    value: _selected.contains(h.userId),
                    onChanged: h.canShare && !_sending
                        ? (bool? v) => setState(() {
                            if (v == true) {
                              _selected.add(h.userId);
                            } else {
                              _selected.remove(h.userId);
                            }
                          })
                        : null,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ];
  }

  static String _pretty(SdcEmailShareHolder h) {
    final String s = h.sdcStatus.replaceAll('_', ' ').trim();
    return s.isEmpty
        ? 'Not available'
        : '${s[0].toUpperCase()}${s.substring(1)}';
  }

  List<Widget> _holderMode(SdcEmailSharesResponse data) {
    final List<SdcEmailShareHolder> unavailable = data.holders
        .where((SdcEmailShareHolder h) => !h.canShare)
        .toList();
    return <Widget>[
      Text(
        'Add recipients under each holder. Only holders with recipients are '
        'sent.',
        style: BdText.meta,
      ),
      const SizedBox(height: 12),
      for (final SdcEmailShareHolder h in _eligible)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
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
                  BdAvatar(name: h.fullName, size: 28),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      h.fullName.isEmpty ? 'Unnamed holder' : h.fullName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: BdText.rowTitle,
                    ),
                  ),
                  const BdPill(label: 'Ready', color: AppColors.success),
                ],
              ),
              const SizedBox(height: 10),
              _EmailChips(
                emails: _rowEmails.putIfAbsent(h.userId, () => <String>[]),
                serverInvalidEmails: _serverInvalidEmails,
                enabled: !_sending,
                onChanged: (List<String> value) =>
                    setState(() => _rowEmails[h.userId] = value),
              ),
            ],
          ),
        ),
      if (_eligible.isEmpty)
        const BdCallout(
          icon: Icons.hourglass_empty_rounded,
          color: AppColors.textSecondary,
          text: 'No SDC is ready to email yet.',
        ),
      if (unavailable.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '${unavailable.length} holder${unavailable.length == 1 ? '' : 's'} '
            'not available: '
            '${unavailable.take(3).map((SdcEmailShareHolder h) => h.fullName.isEmpty ? 'Unnamed' : h.fullName).join(', ')}'
            '${unavailable.length > 3 ? '…' : ''}',
            style: BdText.meta.copyWith(color: AppColors.textTertiary),
          ),
        ),
    ];
  }
}

class _HolderCheckRow extends StatelessWidget {
  const _HolderCheckRow({
    required this.title,
    required this.value,
    required this.onChanged,
    this.status,
    this.ready = false,
    this.header = false,
    this.trailing,
  });

  final String title;
  final String? status;
  final bool ready;
  final bool header;
  final String? trailing;
  final bool? value;
  final ValueChanged<bool?>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: header ? const Color(0xFFF4F6FA) : Colors.white,
      child: InkWell(
        onTap: onChanged == null ? null : () => onChanged!(!(value ?? false)),
        child: Container(
          padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
          decoration: const BoxDecoration(
            border: Border(
              bottom: BorderSide(color: AppColors.divider, width: 0.6),
            ),
          ),
          child: Row(
            children: <Widget>[
              Checkbox(
                value: value,
                tristate: header,
                onChanged: onChanged,
                visualDensity: VisualDensity.compact,
              ),
              if (!header) ...<Widget>[
                BdAvatar(name: title, size: 28),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: header
                      ? BdText.meta.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        )
                      : BdText.rowTitle.copyWith(
                          fontSize: 13,
                          color: onChanged == null && !ready
                              ? AppColors.textTertiary
                              : AppColors.textPrimary,
                        ),
                ),
              ),
              if (trailing != null)
                Text(trailing!, style: BdText.meta)
              else if (status != null)
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: BdPill(
                      label: status!,
                      color: ready ? AppColors.success : AppColors.textTertiary,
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

/// Recipient field: chips plus an inline input. Invalid addresses are shown
/// in red with an error icon.
class _EmailChips extends StatefulWidget {
  const _EmailChips({
    required this.emails,
    required this.serverInvalidEmails,
    required this.enabled,
    required this.onChanged,
  });
  final List<String> emails;
  final Set<String> serverInvalidEmails;
  final bool enabled;
  final ValueChanged<List<String>> onChanged;
  @override
  State<_EmailChips> createState() => _EmailChipsState();
}

class _EmailChipsState extends State<_EmailChips> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _add();
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add() {
    final List<String> additions = _controller.text
        .split(RegExp(r'[,;\s]+'))
        .map((String e) => e.trim())
        .where((String e) => e.isNotEmpty && !widget.emails.contains(e))
        .toList();
    if (additions.isNotEmpty) {
      widget.onChanged(<String>[...widget.emails, ...additions]);
    }
    _controller.clear();
  }

  bool _valid(String email) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email) &&
      !widget.serverInvalidEmails.contains(email.toLowerCase());

  @override
  Widget build(BuildContext context) {
    final int invalid = widget.emails.where((String e) => !_valid(e)).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        GestureDetector(
          onTap: widget.enabled ? _focus.requestFocus : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            constraints: const BoxConstraints(minHeight: 54),
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
            decoration: BoxDecoration(
              color: AppColors.offWhite,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _focus.hasFocus
                    ? AppColors.brandBlue
                    : Colors.transparent,
                width: 1.25,
              ),
            ),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                for (final String email in widget.emails)
                  _chip(email, _valid(email)),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 160),
                  child: IntrinsicWidth(
                    child: TextField(
                      controller: _controller,
                      focusNode: _focus,
                      enabled: widget.enabled,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.done,
                      style: BdText.body.copyWith(color: AppColors.textPrimary),
                      onSubmitted: (_) {
                        _add();
                        _focus.requestFocus();
                      },
                      onChanged: (String v) {
                        if (RegExp(r'[,;\s]$').hasMatch(v)) _add();
                      },
                      decoration: InputDecoration(
                        isDense: true,
                        // This input sits inside the recipient field's outer
                        // container, so opt out of the global outlined input
                        // theme to avoid a second, pill-shaped border.
                        filled: false,
                        fillColor: Colors.transparent,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        errorBorder: InputBorder.none,
                        focusedErrorBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 8,
                        ),
                        hintText: widget.emails.isEmpty
                            ? 'name@company.com'
                            : 'Add another',
                        hintStyle: BdText.body.copyWith(
                          color: AppColors.textTertiary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          invalid > 0
              ? '$invalid address${invalid == 1 ? ' is' : 'es are'} not valid — tap ✕ to remove'
              : 'Separate addresses with a comma, space or Enter',
          style: BdText.meta.copyWith(
            fontSize: 11.5,
            color: invalid > 0 ? AppColors.danger : AppColors.textTertiary,
          ),
        ),
      ],
    );
  }

  Widget _chip(String email, bool valid) {
    final Color color = valid ? AppColors.brandBlue : AppColors.danger;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (!valid) ...<Widget>[
          Icon(Icons.error_outline_rounded, size: 13, color: color),
          const SizedBox(width: 4),
        ],
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 200),
          child: Text(
            email,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: BdText.meta.copyWith(
              color: valid ? AppColors.textPrimary : color,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        InkWell(
          onTap: widget.enabled
              ? () => widget.onChanged(
                  widget.emails.where((String e) => e != email).toList(),
                )
              : null,
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Icon(Icons.close_rounded, size: 14, color: color),
          ),
        ),
      ],
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({required this.result});
  final SdcEmailShareResult result;

  @override
  Widget build(BuildContext context) {
    final List<(String, String, String?)> rows = <(String, String, String?)>[
      for (final SdcEmailShareRecipientResult r in result.recipients)
        (r.email, r.status, r.error),
      for (final SdcEmailShareHolderResult h in result.holders)
        if (h.recipients.isEmpty)
          (h.fullName, h.status, h.error)
        else
          for (final SdcEmailShareRecipientResult r in h.recipients)
            ('${h.fullName} → ${r.email}', r.status, r.error),
    ];
    final int sent = rows
        .where(((String, String, String?) r) => r.$2 == 'email_accepted')
        .length;
    return Container(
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
              Expanded(child: Text('Last send', style: BdText.rowTitle)),
              BdPill(
                label: '$sent of ${rows.length} sent',
                color: sent == rows.length
                    ? AppColors.success
                    : AppColors.warning,
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final (String subject, String status, String? error) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    status == 'email_accepted'
                        ? Icons.check_circle_rounded
                        : Icons.error_rounded,
                    size: 16,
                    color: status == 'email_accepted'
                        ? AppColors.success
                        : AppColors.danger,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          subject,
                          style: BdText.meta.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        if (status != 'email_accepted')
                          Text(
                            '${status.replaceAll('_', ' ')}${error == null ? '' : ' · $error'}',
                            style: BdText.meta.copyWith(
                              fontSize: 11.5,
                              color: AppColors.danger,
                            ),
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
