import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../../core/models/org_permission.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../../core/router/app_router.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/app_spacing.dart';
import '../../../../../core/theme/app_typography.dart';
import '../../../../../core/utils/holder_phone.dart';
import '../../../../../core/widgets/org_top_bar.dart';
import '../../../../../core/widgets/tmz_button.dart';
import '../../../../auth/application/auth_notifier.dart';
import '../../../data/verification_repository.dart';
import 'org_flow_display_label_utils.dart';
import 'human_batch_industry.dart';

class SingleHumanUploadPage extends ConsumerStatefulWidget {
  const SingleHumanUploadPage({super.key});

  @override
  ConsumerState<SingleHumanUploadPage> createState() =>
      _SingleHumanUploadPageState();
}

class _SingleHumanUploadPageState extends ConsumerState<SingleHumanUploadPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  bool _didInitFromRoute = false;
  String _industry = '';
  List<String> _checks = <String>[];
  String _access = '';

  final TextEditingController _fullName = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _email = TextEditingController();

  final TextEditingController _dob = TextEditingController();
  final TextEditingController _aadhar = TextEditingController();
  final TextEditingController _pan = TextEditingController();
  final TextEditingController _address1 = TextEditingController();
  final TextEditingController _address2 = TextEditingController();
  final TextEditingController _address3 = TextEditingController();
  final TextEditingController _pincode = TextEditingController();
  final TextEditingController _state = TextEditingController();
  final TextEditingController _country = TextEditingController();

  bool _submitting = false;

  /// Human + Permission Required (picked on the plan step, or the
  /// organization's default when nothing was picked): the holder's mobile
  /// number must be present and in the backend's accepted format.
  bool get _phoneRequiredByPermission {
    final OrgPermissionMode? organizationDefault = ref
        .watch(authNotifierProvider)
        .valueOrNull
        ?.userProfile
        ?.permissionMode;
    return resolvePermissionMode(
          organizationDefault: organizationDefault,
          credentialVisibility: _access,
        ) ==
        OrgPermissionMode.permissionRequired;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didInitFromRoute) return;
    _didInitFromRoute = true;

    final Map<String, String> qp = GoRouterState.of(
      context,
    ).uri.queryParameters;
    _industry = (qp['industry'] ?? '').trim();
    final String checksRaw = (qp['checks'] ?? '').trim();
    _checks = checksRaw.isEmpty
        ? <String>[]
        : checksRaw
              .split(',')
              .map((String s) => s.trim())
              .where((String s) => s.isNotEmpty)
              .toList();

    _access = (qp['access'] ?? '').trim();
  }

  @override
  void dispose() {
    _fullName.dispose();
    _phone.dispose();
    _email.dispose();
    _dob.dispose();
    _aadhar.dispose();
    _pan.dispose();
    _address1.dispose();
    _address2.dispose();
    _address3.dispose();
    _pincode.dispose();
    _state.dispose();
    _country.dispose();
    super.dispose();
  }

  void _goToInviteSuccess() {
    final Uri uri = Uri(
      path: AppRouter.inviteCreatedSuccessPath,
      queryParameters: <String, String>{'email': _email.text.trim()},
    );
    context.push(uri.toString());
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final FormState? state = _formKey.currentState;
    if (state == null) return;
    if (!state.validate()) return;
    final String? industry = humanBatchIndustryOrWarn(
      context: context,
      ref: ref,
      draftIndustry: _industry,
    );
    if (industry == null) return;

    setState(() => _submitting = true);
    try {
      final repo = ref.read(verificationRepositoryProvider);
      await repo.uploadSingleHuman(
        industryType: industry.isEmpty ? null : industry,
        fullName: _fullName.text,
        phoneNumber: _phone.text,
        email: _email.text,
        dob: _dob.text,
        aadharNumber: _aadhar.text,
        panNumber: _pan.text,
        addressLine1: _address1.text,
        addressLine2: _address2.text,
        addressLine3: _address3.text,
        pincode: _pincode.text,
        state: _state.text,
        country: _country.text,
      );
      if (!mounted) return;
      _goToInviteSuccess();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Something went wrong. Please try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  InputDecoration _decoration(
    String label, {
    String? hint,
    bool redAsterisk = false,
  }) {
    return InputDecoration(
      labelText: redAsterisk ? null : label,
      label: redAsterisk ? requiredFieldLabel(label, required: true) : null,
      hintText: hint,
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.brandBlue, width: 1.5),
      ),
    );
  }

  String? _requiredValidator(String? value, {required String label}) {
    if (value == null || value.trim().isEmpty) return '$label is required.';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final String displayIndustry =
        OrgFlowDisplayLabelUtils.resolveOrganizationLabel(
          profile: ref.watch(authNotifierProvider).valueOrNull?.userProfile,
          fallback: _industry,
        );
    return Scaffold(
      backgroundColor: AppColors.brandBlue,
      appBar: AppBar(
        backgroundColor: AppColors.brandBlue,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        automaticallyImplyLeading: false,
        title: const OrgTopBar(title: 'Single Upload'),
      ),
      body: Container(
        color: AppColors.pageBg,
        child: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.x4),
              children: <Widget>[
                Text('Add one person', style: AppTypography.display2),
                const SizedBox(height: AppSpacing.x2),
                Text(
                  'Fill required details to create an invite link for document upload.',
                  style: AppTypography.body2.copyWith(
                    color: AppColors.textSecondary,
                    height: 1.25,
                  ),
                ),
                if (_industry.isNotEmpty || _checks.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppSpacing.x4),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.x3),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Selected Plan',
                            style: AppTypography.caption.copyWith(
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 8),
                          if (_industry.isNotEmpty)
                            Text(
                              'Industry: $displayIndustry',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.body2.copyWith(height: 1.25),
                            ),
                          if (_access.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 8),
                            Text(
                              'Access: $_access',
                              style: AppTypography.body2.copyWith(height: 1.25),
                            ),
                          ],
                          if (_checks.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: <Widget>[
                                for (final String c in _checks)
                                  Chip(
                                    label: Text(c),
                                    backgroundColor: AppColors.brandBlue
                                        .withAlpha(14),
                                    labelStyle: AppTypography.caption.copyWith(
                                      color: AppColors.brandBlue,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    side: BorderSide(
                                      color: AppColors.brandBlue.withAlpha(20),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.x4),
                TextFormField(
                  controller: _fullName,
                  textInputAction: TextInputAction.next,
                  decoration: _decoration('Full Name'),
                  validator: (String? v) =>
                      _requiredValidator(v, label: 'Full name'),
                ),
                const SizedBox(height: AppSpacing.x3),
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  decoration: _decoration(
                    'Phone Number',
                    hint: '+91…',
                    redAsterisk: _phoneRequiredByPermission,
                  ),
                  // Single-person uploads always need a phone (backend
                  // contract); Permission Required adds the format check.
                  validator: (String? v) => _phoneRequiredByPermission
                      ? holderPhoneError(v, required: true)
                      : _requiredValidator(v, label: 'Phone number'),
                ),
                const SizedBox(height: AppSpacing.x3),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  decoration: _decoration('Email'),
                  validator: (String? v) =>
                      _requiredValidator(v, label: 'Email'),
                ),
                const SizedBox(height: AppSpacing.x4),
                Text(
                  _phoneRequiredByPermission
                      ? 'Required details'
                      : 'Optional Details',
                  style: AppTypography.heading2,
                ),
                const SizedBox(height: AppSpacing.x2),
                TextFormField(
                  controller: _dob,
                  textInputAction: TextInputAction.next,
                  decoration: _decoration(
                    'DOB',
                    hint: 'YYYY-MM-DD',
                    redAsterisk: _phoneRequiredByPermission,
                  ),
                  validator: (String? value) => _phoneRequiredByPermission
                      ? _requiredValidator(value, label: 'DOB')
                      : null,
                ),
                const SizedBox(height: AppSpacing.x3),
                TextFormField(
                  controller: _aadhar,
                  textInputAction: TextInputAction.next,
                  decoration: _decoration('Aadhar Number'),
                ),
                const SizedBox(height: AppSpacing.x3),
                TextFormField(
                  controller: _pan,
                  textInputAction: TextInputAction.next,
                  decoration: _decoration('PAN Number'),
                ),
                const SizedBox(height: AppSpacing.x3),
                TextFormField(
                  controller: _address1,
                  textInputAction: TextInputAction.next,
                  decoration: _decoration('Address Line 1'),
                ),
                const SizedBox(height: AppSpacing.x3),
                TextFormField(
                  controller: _address2,
                  textInputAction: TextInputAction.next,
                  decoration: _decoration('Address Line 2'),
                ),
                const SizedBox(height: AppSpacing.x3),
                TextFormField(
                  controller: _address3,
                  textInputAction: TextInputAction.next,
                  decoration: _decoration('Address Line 3'),
                ),
                const SizedBox(height: AppSpacing.x3),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextFormField(
                        controller: _pincode,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.next,
                        decoration: _decoration('Pincode'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.x2),
                    Expanded(
                      child: TextFormField(
                        controller: _state,
                        textInputAction: TextInputAction.next,
                        decoration: _decoration('State'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.x3),
                TextFormField(
                  controller: _country,
                  textInputAction: TextInputAction.done,
                  decoration: _decoration('Country'),
                ),
                const SizedBox(height: AppSpacing.x5),
                TMZButton(
                  label: 'Create Invite',
                  icon: Icons.send_rounded,
                  isLoading: _submitting,
                  onPressed: _submitting ? null : _submit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
