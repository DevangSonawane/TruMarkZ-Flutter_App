import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../../core/constants/holder_demographics.dart';
import '../../../../../core/models/org_permission.dart';
import '../../../../../core/models/schema_config_models.dart';
import '../../../../../core/models/verification_models.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../../core/router/app_router.dart';
import '../../../../../core/services/batch_name_store.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/app_typography.dart';
import '../../../../../core/utils/holder_phone.dart';
import '../../../../../core/utils/file_picker_util.dart';
import '../../../../../core/widgets/tmz_badge.dart';
import '../../../../../core/widgets/tmz_button.dart';
import '../../../../auth/application/auth_notifier.dart';
import '../../../data/verification_repository.dart';
import '../widgets/ocr_review_editors.dart';
import '../widgets/ocr_review_table.dart';
import '../widgets/schema_config_selector.dart';
import 'human_batch_industry.dart';

/// Full-page OCR Human flow: documents → review (Form or Table) → Costing →
/// submission status.
///
/// Documents are read with `POST /ocr/extract` into a local draft; no batch
/// exists while the draft is reviewed. Form and Table review edit the same
/// draft. Only Costing approval creates the batch (once, files named
/// `holder-<row>`), after which holders are mapped back to rows by file name
/// and each row's values are applied with `PATCH /verification/batch-users/
/// {id}` and its photo with `POST /verification/upload/ocr-photo`.
class OcrDocumentsFlowPage extends ConsumerStatefulWidget {
  const OcrDocumentsFlowPage({super.key});

  @override
  ConsumerState<OcrDocumentsFlowPage> createState() =>
      _OcrDocumentsFlowPageState();
}

class _OcrDocDraft {
  _OcrDocDraft({required this.label, required this.file});

  final String label;
  final PickedFile file;
}

class _OcrDemographicAssignmentsDialog extends StatefulWidget {
  const _OcrDemographicAssignmentsDialog({
    required this.fileLabels,
    required this.initialAssignments,
    required this.isNationality,
  });

  final List<String> fileLabels;
  final List<BulkUploadDocumentAssignment> initialAssignments;
  final bool isNationality;

  @override
  State<_OcrDemographicAssignmentsDialog> createState() =>
      _OcrDemographicAssignmentsDialogState();
}

class _OcrDemographicAssignmentsDialogState
    extends State<_OcrDemographicAssignmentsDialog> {
  static const List<String> _nationalityOptions = kHolderNationalityOptions;

  late List<BulkUploadDocumentAssignment> _assignments;
  final Set<int> _selectedFiles = <int>{};
  String? _value;

  @override
  void initState() {
    super.initState();
    _assignments = List<BulkUploadDocumentAssignment>.from(
      widget.initialAssignments,
    );
  }

  bool get _allSelected => _selectedFiles.length == widget.fileLabels.length;

  void _addGroup() {
    if (_selectedFiles.isEmpty || _value == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Select one or more images and choose a value first.'),
        ),
      );
      return;
    }
    setState(() {
      _assignments.add(
        BulkUploadDocumentAssignment(
          fileIndices: _selectedFiles.toList()..sort(),
          gender: widget.isNationality ? null : _value,
          nationality: widget.isNationality ? _value : null,
        ),
      );
      _selectedFiles.clear();
    });
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Material(
      color: AppColors.cardSurface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .88,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.divider,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: <Widget>[
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppColors.blueTint,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      widget.isNationality
                          ? Icons.flag_outlined
                          : Icons.person_outline_rounded,
                      color: AppColors.brandBlue,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.isNationality
                          ? 'Assign nationality'
                          : 'Assign gender',
                      style: AppTypography.heading2,
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      final bool selectAll = !_allSelected;
                      setState(() {
                        _selectedFiles.clear();
                        if (selectAll) {
                          _selectedFiles.addAll(
                            List<int>.generate(
                              widget.fileLabels.length,
                              (int i) => i,
                            ),
                          );
                        }
                      });
                    },
                    icon: Icon(
                      _allSelected
                          ? Icons.clear_all_rounded
                          : Icons.select_all_rounded,
                    ),
                    label: Text(_allSelected ? 'Clear all' : 'Set all'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.brandBlue,
                      side: const BorderSide(color: AppColors.brandBlue),
                      shape: const StadiumBorder(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView(
                  children: <Widget>[
                    for (int i = 0; i < widget.fileLabels.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => setState(() {
                            _selectedFiles.contains(i)
                                ? _selectedFiles.remove(i)
                                : _selectedFiles.add(i);
                          }),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: _selectedFiles.contains(i)
                                  ? AppColors.blueTint
                                  : AppColors.offWhite,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: _selectedFiles.contains(i)
                                    ? AppColors.brandBlue
                                    : AppColors.divider,
                              ),
                            ),
                            child: Row(
                              children: <Widget>[
                                Container(
                                  width: 30,
                                  height: 30,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: _selectedFiles.contains(i)
                                        ? AppColors.brandBlue
                                        : AppColors.cardSurface,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Text(
                                    '${i + 1}',
                                    style: AppTypography.caption.copyWith(
                                      color: _selectedFiles.contains(i)
                                          ? Colors.white
                                          : AppColors.textSecondary,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Image ${i + 1}',
                                    style: AppTypography.body2.copyWith(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                Icon(
                                  _selectedFiles.contains(i)
                                      ? Icons.check_circle_rounded
                                      : Icons.circle_outlined,
                                  color: _selectedFiles.contains(i)
                                      ? AppColors.brandBlue
                                      : AppColors.textTertiary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    const Divider(height: 32),
                    if (widget.isNationality)
                      DropdownButtonFormField<String>(
                        initialValue: _value,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Nationality',
                        ),
                        hint: const Text('Choose nationality'),
                        items: _nationalityOptions
                            .toSet()
                            .map(
                              (String option) => DropdownMenuItem<String>(
                                value: option,
                                child: Text(option),
                              ),
                            )
                            .toList(),
                        onChanged: (String? value) =>
                            setState(() => _value = value),
                      )
                    else
                      DropdownButtonFormField<String>(
                        initialValue: _value,
                        decoration: const InputDecoration(labelText: 'Gender'),
                        hint: const Text('Choose gender'),
                        items: const <DropdownMenuItem<String>>[
                          DropdownMenuItem<String>(
                            value: 'Male',
                            child: Text('Male'),
                          ),
                          DropdownMenuItem<String>(
                            value: 'Female',
                            child: Text('Female'),
                          ),
                          DropdownMenuItem<String>(
                            value: 'Other',
                            child: Text('Other'),
                          ),
                        ],
                        onChanged: (String? value) =>
                            setState(() => _value = value),
                      ),
                    if (_assignments.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 16),
                      const Divider(height: 1),
                      for (int i = 0; i < _assignments.length; i++)
                        if (widget.isNationality
                            ? _assignments[i].nationality != null
                            : _assignments[i].gender != null)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              'Images ${_assignments[i].fileIndices.map((int n) => n + 1).join(', ')}',
                            ),
                            subtitle: Text(
                              <String>[
                                if (_assignments[i].gender != null)
                                  _assignments[i].gender!,
                                if (_assignments[i].nationality != null)
                                  _assignments[i].nationality!,
                              ].join(' • '),
                            ),
                            trailing: IconButton(
                              tooltip: 'Remove group',
                              icon: const Icon(Icons.delete_outline_rounded),
                              onPressed: () =>
                                  setState(() => _assignments.removeAt(i)),
                            ),
                          ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  TextButton(
                    onPressed: () => Navigator.pop(context, _assignments),
                    child: const Text('Done'),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _addGroup,
                      icon: Icon(
                        widget.isNationality
                            ? Icons.flag_outlined
                            : Icons.person_add_alt_1_rounded,
                      ),
                      label: Text(
                        widget.isNationality
                            ? 'Apply nationality'
                            : 'Apply gender',
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A scalable per-person demographic editor. The old group selector worked
/// for a handful of images, but made a large batch difficult to review.
class _OcrPeopleDemographicsSheet extends StatefulWidget {
  const _OcrPeopleDemographicsSheet({
    required this.fileLabels,
    required this.initialEmails,
    required this.initialAssignments,
    this.initialPhones = const <String>[],
    this.phoneRequired = false,
  });

  final List<String> fileLabels;
  final List<String> initialEmails;
  final List<BulkUploadDocumentAssignment> initialAssignments;
  final List<String> initialPhones;

  /// Human + Permission Required: each person needs a valid mobile number.
  final bool phoneRequired;

  @override
  State<_OcrPeopleDemographicsSheet> createState() =>
      _OcrPeopleDemographicsSheetState();
}

class _OcrPeopleDemographicsSheetState
    extends State<_OcrPeopleDemographicsSheet> {
  static const List<String> _nationalities = kHolderNationalityOptions;

  late final List<_PersonDemographics> _people;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _people = List<_PersonDemographics>.generate(
      widget.fileLabels.length,
      (int index) => _PersonDemographics(
        index: index,
        email: index < widget.initialEmails.length
            ? widget.initialEmails[index]
            : null,
        phone:
            index < widget.initialPhones.length &&
                widget.initialPhones[index].isNotEmpty
            ? widget.initialPhones[index]
            : null,
      ),
    );
    // Assignments may have been created in groups. Flatten them here so each
    // person is independently editable; later entries retain API precedence.
    for (final BulkUploadDocumentAssignment assignment
        in widget.initialAssignments) {
      for (final int index in assignment.fileIndices) {
        if (index < 0 || index >= _people.length) continue;
        if (assignment.gender != null) {
          _people[index].gender = assignment.gender;
        }
        if (assignment.nationality != null) {
          _people[index].nationality = assignment.nationality;
        }
        if (assignment.email != null) {
          _people[index].email = assignment.email;
        }
        if (assignment.phoneNumber != null) {
          _people[index].phone = assignment.phoneNumber;
        }
      }
    }
  }

  List<_PersonDemographics> get _visiblePeople => _people.where((person) {
    final String haystack =
        '${person.index + 1} ${widget.fileLabels[person.index]}'.toLowerCase();
    return haystack.contains(_query.toLowerCase());
  }).toList();

  Color _genderColor(String? gender) {
    switch (gender) {
      case 'Male':
        return const Color(0xFF2563EB);
      case 'Female':
        return const Color(0xFFDB2777);
      case 'Other':
        return const Color(0xFF7C3AED);
      default:
        return AppColors.textTertiary;
    }
  }

  Color _genderBackground(String? gender) {
    switch (gender) {
      case 'Male':
        return const Color(0xFFEFF6FF);
      case 'Female':
        return const Color(0xFFFDF2F8);
      case 'Other':
        return const Color(0xFFF5F3FF);
      default:
        return AppColors.offWhite;
    }
  }

  Future<void> _editPerson(_PersonDemographics person) async {
    String? gender = person.gender;
    String? nationality = person.nationality;
    String? email = person.email;
    String? phone = person.phone;
    String? phoneError;
    bool showNationalities = false;
    String nationalityQuery = '';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (BuildContext sheetContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setSheetState) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              MediaQuery.viewInsetsOf(context).bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  'Person ${person.index + 1}',
                  style: AppTypography.heading2,
                ),
                const SizedBox(height: 4),
                Text(
                  widget.fileLabels[person.index],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.body2.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: <Widget>[
                    for (final String option in const <String>[
                      'Male',
                      'Female',
                      'Other',
                    ])
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(
                            right: option == 'Other' ? 0 : 8,
                          ),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => setSheetState(() => gender = option),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                curve: Curves.easeOutCubic,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 13,
                                ),
                                decoration: BoxDecoration(
                                  color: gender == option
                                      ? _genderBackground(option)
                                      : AppColors.offWhite,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: gender == option
                                        ? _genderColor(option)
                                        : AppColors.divider,
                                    width: gender == option ? 1.5 : 1,
                                  ),
                                ),
                                child: AnimatedDefaultTextStyle(
                                  duration: const Duration(milliseconds: 180),
                                  style: AppTypography.body2.copyWith(
                                    color: _genderColor(option),
                                    fontWeight: FontWeight.w800,
                                  ),
                                  child: Text(
                                    option,
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                TextFormField(
                  initialValue: email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const <String>[AutofillHints.email],
                  decoration: const InputDecoration(
                    labelText: 'Email address',
                    hintText: 'name@example.com',
                    prefixIcon: Icon(Icons.email_outlined),
                  ),
                  onChanged: (String value) => email = value.trim(),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  initialValue: phone,
                  keyboardType: TextInputType.phone,
                  autofillHints: const <String>[AutofillHints.telephoneNumber],
                  decoration: InputDecoration(
                    label: requiredFieldLabel(
                      'Mobile number',
                      required: widget.phoneRequired,
                    ),
                    hintText: '+91 98000 00000',
                    prefixIcon: const Icon(Icons.phone_outlined),
                    errorText: phoneError,
                    errorMaxLines: 2,
                  ),
                  onChanged: (String value) => setSheetState(() {
                    phone = value.trim();
                    phoneError = null;
                  }),
                ),
                const SizedBox(height: 16),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => setSheetState(
                      () => showNationalities = !showNationalities,
                    ),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 15,
                      ),
                      decoration: BoxDecoration(
                        color: showNationalities
                            ? AppColors.blueTint
                            : AppColors.offWhite,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: showNationalities
                              ? AppColors.brandBlue
                              : AppColors.divider,
                        ),
                      ),
                      child: Row(
                        children: <Widget>[
                          const Icon(
                            Icons.flag_outlined,
                            color: AppColors.brandBlue,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              nationality ?? 'Choose nationality',
                              style: AppTypography.body2.copyWith(
                                color: nationality == null
                                    ? AppColors.textSecondary
                                    : AppColors.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          AnimatedRotation(
                            turns: showNationalities ? .5 : 0,
                            duration: const Duration(milliseconds: 180),
                            child: const Icon(
                              Icons.keyboard_arrow_down_rounded,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: showNationalities
                      ? Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Container(
                            height: 190,
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: AppColors.divider),
                            ),
                            child: Column(
                              children: <Widget>[
                                TextField(
                                  autofocus: true,
                                  onChanged: (String value) => setSheetState(
                                    () => nationalityQuery = value,
                                  ),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    prefixIcon: Icon(Icons.search_rounded),
                                    hintText: 'Search nationality',
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Expanded(
                                  child: ListView(
                                    children: _nationalities
                                        .toSet()
                                        .where(
                                          (String value) =>
                                              value.toLowerCase().contains(
                                                nationalityQuery.toLowerCase(),
                                              ),
                                        )
                                        .map(
                                          (String value) => Material(
                                            color: Colors.transparent,
                                            clipBehavior: Clip.antiAlias,
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                            child: ListTile(
                                              dense: true,
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                              title: Text(value),
                                              trailing: nationality == value
                                                  ? const Icon(
                                                      Icons.check_rounded,
                                                      color:
                                                          AppColors.brandBlue,
                                                    )
                                                  : null,
                                              onTap: () => setSheetState(() {
                                                nationality = value;
                                                showNationalities = false;
                                              }),
                                            ),
                                          ),
                                        )
                                        .toList(),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      final String? error = holderPhoneError(
                        phone,
                        required: widget.phoneRequired,
                      );
                      if (error != null) {
                        setSheetState(() => phoneError = error);
                        return;
                      }
                      setState(() {
                        person.gender = gender;
                        person.nationality = nationality;
                        person.email = email;
                        person.phone = (phone ?? '').isEmpty ? null : phone;
                      });
                      Navigator.pop(sheetContext);
                    },
                    child: const Text('Save person'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<BulkUploadDocumentAssignment> _result() => _people
      .where(
        (person) =>
            person.gender != null ||
            person.nationality != null ||
            person.phone != null,
      )
      .map(
        (person) => BulkUploadDocumentAssignment(
          fileIndices: <int>[person.index],
          gender: person.gender,
          nationality: person.nationality,
          email: person.email,
          phoneNumber: person.phone,
        ),
      )
      .toList();

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Material(
      color: AppColors.cardSurface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .88,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.divider,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text('People in this batch', style: AppTypography.heading2),
              const SizedBox(height: 4),
              Text(
                'Tap a person to set their email, mobile, gender and '
                'nationality.',
                style: AppTypography.body2.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                onChanged: (String value) => setState(() => _query = value),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded),
                  hintText: 'Search people or document name',
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView.separated(
                  itemCount: _visiblePeople.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (BuildContext context, int itemIndex) {
                    final _PersonDemographics person =
                        _visiblePeople[itemIndex];
                    final Color color = _genderColor(person.gender);
                    return Material(
                      color: _genderBackground(person.gender),
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => _editPerson(person),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: <Widget>[
                              CircleAvatar(
                                backgroundColor: color,
                                child: Text(
                                  '${person.index + 1}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      'Person ${person.index + 1}',
                                      style: AppTypography.body2.copyWith(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      widget.fileLabels[person.index],
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTypography.caption.copyWith(
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      <String>[
                                        person.gender ?? 'Gender not set',
                                        person.nationality ??
                                            'Nationality not set',
                                        if (person.phone != null)
                                          person.phone!
                                        else if (widget.phoneRequired)
                                          'Mobile missing',
                                      ].join('  •  '),
                                      style: AppTypography.caption.copyWith(
                                        color: color,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(Icons.chevron_right_rounded, color: color),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(context, _result()),
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _PersonDemographics {
  _PersonDemographics({required this.index, this.email, this.phone});
  final int index;
  String? gender;
  String? nationality;
  String? email;
  String? phone;
}

/// Searchable, virtualised list of review rows for jumping between holders
/// in large batches. Pops the chosen draft row index.
class _HolderJumpSheet extends StatefulWidget {
  const _HolderJumpSheet({
    required this.labels,
    required this.issueCounts,
    required this.current,
  });

  final List<String> labels;
  final List<int> issueCounts;
  final int current;

  @override
  State<_HolderJumpSheet> createState() => _HolderJumpSheetState();
}

class _HolderJumpSheetState extends State<_HolderJumpSheet> {
  String _query = '';
  bool _issuesOnly = false;

  @override
  Widget build(BuildContext context) {
    final String q = _query.trim().toLowerCase();
    final List<int> rows = <int>[
      for (int r = 0; r < widget.labels.length; r++)
        if ((!_issuesOnly || widget.issueCounts[r] > 0) &&
            (q.isEmpty ||
                widget.labels[r].toLowerCase().contains(q) ||
                '${r + 1}' == q))
          r,
    ];
    final int withIssues = widget.issueCounts.where((int c) => c > 0).length;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (BuildContext context, ScrollController controller) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: Column(
          children: <Widget>[
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.divider,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      onChanged: (String v) => setState(() => _query = v),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: 'Search ${widget.labels.length} holders',
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        isDense: true,
                        filled: true,
                        fillColor: AppColors.offWhite,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilterChip(
                    label: Text('Issues $withIssues'),
                    selected: _issuesOnly,
                    showCheckmark: false,
                    onSelected: (bool v) => setState(() => _issuesOnly = v),
                    selectedColor: AppColors.dangerBg,
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AppColors.divider),
            Expanded(
              child: ListView.builder(
                controller: controller,
                itemExtent: 56,
                itemCount: rows.length,
                itemBuilder: (BuildContext context, int i) {
                  final int r = rows[i];
                  final int issues = widget.issueCounts[r];
                  final bool current = r == widget.current;
                  return ListTile(
                    selected: current,
                    selectedTileColor: AppColors.blueTint,
                    leading: Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: issues > 0
                            ? AppColors.dangerBg
                            : AppColors.blueTint,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${r + 1}',
                        style: AppTypography.caption.copyWith(
                          color: issues > 0
                              ? AppColors.danger
                              : AppColors.brandBlue,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    title: Text(
                      widget.labels[r],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.body2.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    trailing: issues > 0
                        ? Text(
                            '$issues to fix',
                            style: AppTypography.caption.copyWith(
                              color: AppColors.danger,
                              fontWeight: FontWeight.w800,
                            ),
                          )
                        : const Icon(
                            Icons.check_circle_rounded,
                            size: 18,
                            color: AppColors.success,
                          ),
                    onTap: () => Navigator.of(context).pop(r),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One validation problem on the review draft, addressed by row id.
class _OcrIssue {
  const _OcrIssue({
    required this.rowId,
    required this.row,
    required this.key,
    required this.label,
    required this.message,
    required this.holder,
  });

  final String rowId;
  final int row;
  final String key;
  final String label;
  final String message;
  final String holder;

  String get cellKey => '$rowId:$key';
  String get line => 'Row ${row + 1} · $holder · $label: $message';
}

/// Post-costing state of one review row: `created → reviewed → photo`.
///
/// Persisted (without image bytes) so a retry or an app restart never repeats
/// a step that already succeeded — in particular batch creation.
class _OcrRowSubmission {
  _OcrRowSubmission({
    required this.rowId,
    required this.fileName,
    required this.displayName,
    required this.values,
    required this.customFields,
    this.holderId = '',
    this.notCreatedReason = '',
    this.reviewed = false,
    this.reviewError = '',
    this.photo,
    this.photoWanted = false,
    this.photoUploaded = false,
    this.photoError = '',
    this.photoUrl = '',
    this.photoVersion = 0,
    List<PickedFile>? extraDocuments,
    this.extraDocumentsTotal = 0,
    this.extraDocumentsUploaded = 0,
    this.extraDocumentsError = '',
  }) : extraDocuments = extraDocuments ?? <PickedFile>[];

  final String rowId;
  final String fileName;
  final String displayName;
  final Map<String, dynamic> values;
  final Map<String, dynamic> customFields;
  String holderId;
  String notCreatedReason;
  bool reviewed;
  String reviewError;

  /// Transient: chosen image bytes are never persisted.
  PickedFile? photo;

  /// The organisation attached a photo for this row (survives a restart even
  /// though the bytes do not).
  bool photoWanted;
  bool photoUploaded;
  String photoError;
  String photoUrl;
  int photoVersion;

  /// Further images attached to the same person; appended to the holder via
  /// `POST /verification/humans/upload-doc` (never a new holder).
  final List<PickedFile> extraDocuments;
  int extraDocumentsTotal;
  int extraDocumentsUploaded;
  String extraDocumentsError;

  bool get created => holderId.isNotEmpty;
  bool get photoPending => photoWanted && !photoUploaded;
  bool get extrasPending => extraDocumentsUploaded < extraDocumentsTotal;
  bool get hasFailure =>
      created &&
      (reviewError.isNotEmpty ||
          photoError.isNotEmpty ||
          extraDocumentsError.isNotEmpty ||
          (photoPending && photo == null));
  bool get done => created && reviewed && !photoPending && !extrasPending;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'row_id': rowId,
    'file_name': fileName,
    'display_name': displayName,
    'values': values,
    'custom_fields': customFields,
    'holder_id': holderId,
    'not_created_reason': notCreatedReason,
    'reviewed': reviewed,
    'review_error': reviewError,
    'photo_wanted': photoWanted,
    'photo_uploaded': photoUploaded,
    'photo_error': photoError,
    'photo_url': photoUrl,
    'photo_version': photoVersion,
    'extra_documents_total': extraDocumentsTotal,
    'extra_documents_uploaded': extraDocumentsUploaded,
    'extra_documents_error': extraDocumentsError,
  };

  factory _OcrRowSubmission.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic> map(dynamic raw) =>
        raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    String str(String key) => (json[key] ?? '').toString();
    int number(String key) => int.tryParse(str(key)) ?? 0;
    final int extrasTotal = number('extra_documents_total');
    final int extrasUploaded = number('extra_documents_uploaded');
    return _OcrRowSubmission(
      rowId: str('row_id'),
      fileName: str('file_name'),
      displayName: str('display_name'),
      values: map(json['values']),
      customFields: map(json['custom_fields']),
      holderId: str('holder_id'),
      notCreatedReason: str('not_created_reason'),
      reviewed: json['reviewed'] == true,
      reviewError: str('review_error'),
      photoWanted: json['photo_wanted'] == true,
      photoUploaded: json['photo_uploaded'] == true,
      photoError: str('photo_error'),
      photoUrl: str('photo_url'),
      photoVersion: number('photo_version'),
      extraDocumentsTotal: extrasTotal,
      extraDocumentsUploaded: extrasUploaded,
      // The files themselves are gone after a restart: report it instead of
      // silently dropping them.
      extraDocumentsError: extrasUploaded < extrasTotal
          ? 'Extra documents were not uploaded before the app closed. Add '
                'them from the batch.'
          : '',
    );
  }
}

/// The batch created from an OCR draft, plus the per-row progress after it.
class _OcrSubmission {
  _OcrSubmission({
    required this.batchId,
    required this.batchName,
    required this.rows,
    this.totalUploaded = 0,
    this.totalSkipped = 0,
    this.errorCount = 0,
    this.mappingProblem = '',
  });

  final String batchId;
  final String batchName;
  final List<_OcrRowSubmission> rows;
  final int totalUploaded;
  final int totalSkipped;
  final int errorCount;

  /// Set when server results could not be paired with rows by file name;
  /// nothing is written to holders in that case.
  final String mappingProblem;

  Iterable<_OcrRowSubmission> get createdRows =>
      rows.where((_OcrRowSubmission r) => r.created);
  Iterable<_OcrRowSubmission> get notCreatedRows =>
      rows.where((_OcrRowSubmission r) => !r.created);
  int get savedCount => createdRows.where((r) => r.done).length;
  int get failedCount => createdRows.where((r) => !r.done).length;
  bool get allSaved =>
      mappingProblem.isEmpty &&
      rows.isNotEmpty &&
      rows.every((_OcrRowSubmission r) => r.done);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'batch_id': batchId,
    'batch_name': batchName,
    'total_uploaded': totalUploaded,
    'total_skipped': totalSkipped,
    'error_count': errorCount,
    'mapping_problem': mappingProblem,
    'rows': rows.map((_OcrRowSubmission r) => r.toJson()).toList(),
  };

  factory _OcrSubmission.fromJson(Map<String, dynamic> json) {
    int number(String key) => int.tryParse((json[key] ?? '').toString()) ?? 0;
    final dynamic rows = json['rows'];
    return _OcrSubmission(
      batchId: (json['batch_id'] ?? '').toString(),
      batchName: (json['batch_name'] ?? '').toString(),
      totalUploaded: number('total_uploaded'),
      totalSkipped: number('total_skipped'),
      errorCount: number('error_count'),
      mappingProblem: (json['mapping_problem'] ?? '').toString(),
      rows: rows is List
          ? rows
                .whereType<Map>()
                .map(
                  (Map row) => _OcrRowSubmission.fromJson(
                    Map<String, dynamic>.from(row),
                  ),
                )
                .toList()
          : <_OcrRowSubmission>[],
    );
  }
}

enum _OcrPhotoStatus { pending, ready, uploading, uploaded, failed }

/// Both review presentations deliberately edit `_reviewUsers`.  Keeping the
/// selection separate from the draft prevents a mode switch from discarding a
/// half-edited cell.
enum _OcrReviewMode { form, table }

/// Single = 1 document -> 1 BatchUser. Bulk = N documents -> N BatchUsers
/// (1 image = 1 user). Same endpoint, only the count differs (trumarkz_ocr.md).
enum _OcrFlowMode { single, bulk }

class _OcrDocumentsFlowPageState extends ConsumerState<OcrDocumentsFlowPage> {
  static const double _referenceWidth = 402;
  static const Color _panelBg = Color(0xFFF7F9FC);

  static const String _humanDocumentFieldsCsv =
      'full_name,name,email,phone_number,dob,gender,nationality,license_no,license_number,dl_number,dl_no,doi,valid_till,cov_lmv_doi,cov_mcwg_doi,blood_group,sdw_of,issuing_authority,aadhar_number,pan_number,address_line1,address_line2,address_line3,address,pincode,pin,state,country';

  static const List<String> _reviewFieldKeys = <String>[
    'full_name',
    'phone_number',
    'email',
    'dob',
    'gender',
    'nationality',
    'license_number',
    'doi',
    'valid_till',
    'cov_lmv_doi',
    'cov_mcwg_doi',
    'blood_group',
    'sdw_of',
    'issuing_authority',
    'aadhar_number',
    'pan_number',
    'address_line1',
    'address_line2',
    'address_line3',
    'pincode',
    'state',
    'country',
  ];

  String? _lastRouteSignature;
  late final TextEditingController _batchNameController;

  int _step = 0;

  String _industry = '';
  String? _schemaLabel;

  /// Id remembered with [_schemaLabel], so a renamed template is followed.
  String? _schemaId;
  String _credentialVisibility = 'public_searchable';
  Set<String> _checks = <String>{};

  /// Effective consent mode for this batch (new_flutter_trumarkz.md §12b).
  ///
  /// The batch's own access mode wins; the organization's `permission_mode`
  /// default applies when the batch has none.
  OrgPermissionMode get _effectivePermissionMode {
    final OrgPermissionMode? organizationDefault = ref
        .read(authNotifierProvider)
        .valueOrNull
        ?.userProfile
        ?.permissionMode;
    return resolvePermissionMode(
      organizationDefault: organizationDefault,
      credentialVisibility: _credentialVisibility,
    );
  }

  /// Email becomes a required, validated field for Human batches that
  /// resolve to Permission Required (new_flutter_trumarkz.md §12b).
  bool get _emailRequired =>
      _effectivePermissionMode == OrgPermissionMode.permissionRequired;

  /// Human + Permission Required: every holder needs a valid mobile number
  /// (same condition as the email requirement).
  bool get _phoneRequired => _emailRequired;

  // Step 0 — documents.
  _OcrFlowMode _docMode = _OcrFlowMode.single;
  List<Map<String, dynamic>> _parsedUsers = <Map<String, dynamic>>[];
  final Map<int, List<_OcrDocDraft>> _documentsByUser =
      <int, List<_OcrDocDraft>>{};
  int _selectedUserIndex = 0;
  bool _isAddingDocs = false;
  bool _isUploadingDocs = false;
  // Kept as request groups so overlapping groups preserve the API's
  // documented "last matching entry wins" behaviour.
  List<BulkUploadDocumentAssignment> _documentAssignments =
      <BulkUploadDocumentAssignment>[];

  // Step 1 — review.
  List<Map<String, dynamic>> _reviewUsers = <Map<String, dynamic>>[];
  List<Map<String, TextEditingController>> _reviewControllers =
      <Map<String, TextEditingController>>[];
  int _reviewIndex = 0;
  _OcrReviewMode _reviewMode = _OcrReviewMode.form;

  /// Review row `r` ⇄ `_parsedUsers[_rowUserIndex[r]]` ⇄ upload file
  /// `holder-r.<ext>`. Rows are addressed by [_rowIds], never by position on
  /// screen or by name.
  List<String> _rowIds = <String>[];
  List<int> _rowUserIndex = <int>[];

  /// Optional holder photo per person (keyed like `_parsedUsers`). Chosen
  /// during review, uploaded per holder id once the batch exists.
  final Map<int, PickedFile> _photosByUser = <int, PickedFile>{};

  /// Values as last read by OCR per person, to tell user edits apart from
  /// OCR prefill when a document is replaced.
  final Map<int, Map<String, String>> _ocrBaselineByUser =
      <int, Map<String, String>>{};
  final Set<String> _reextractingRows = <String>{};
  final PageController _reviewPager = PageController();
  // Bulk OCR progress (step 0).
  static const int _ocrConcurrency = 4;
  static const int _submitConcurrency = 4;
  int _ocrTotal = 0;
  int _submitTotal = 0;
  int _submitDone = 0;
  int _ocrDone = 0;
  final Set<int> _readingUsers = <int>{};

  // Memoised per-row validation; invalidated per row on edit.
  final Map<String, List<_OcrIssue>> _rowIssueCache =
      <String, List<_OcrIssue>>{};
  String _issueRulesKey = '';

  // Table filters for large batches.
  bool _tableIssuesOnly = false;
  String _tableQuery = '';
  final TextEditingController _tableSearch = TextEditingController();
  final GlobalKey<OcrReviewTableState> _tableKey =
      GlobalKey<OcrReviewTableState>();

  // Step 3 — after Costing approval.
  _OcrSubmission? _submission;
  _OcrSubmission? _resumable;
  final Set<String> _busySubmissionRows = <String>{};
  bool _isProcessingSubmission = false;

  BulkUploadResponse? _uploadRes;
  Map<int, String> _userIdsByIndex = <int, String>{};
  bool _isSavingReview = false;

  // Step 2 — photos.
  List<BulkUploadSuccessUser> _serverUsers = <BulkUploadSuccessUser>[];
  List<PickedFile?> _photos = <PickedFile?>[];
  List<_OcrPhotoStatus> _photoStatus = <_OcrPhotoStatus>[];
  List<String> _photoErrors = <String>[];
  List<int> _photoVersions = <int>[];
  bool _isUploadingPhotos = false;
  // Case A: extra supporting docs for the SAME person, added from photo step.
  // Uses POST /verification/humans/upload-doc (append, no new batch/user).
  List<int> _extraDocCounts = <int>[];
  List<bool> _uploadingExtraDoc = <bool>[];
  List<String> _extraDocErrors = <String>[];

  @override
  void initState() {
    super.initState();
    _batchNameController = TextEditingController();
  }

  // ------------------------------------------------- submission storage ---

  static const String _submissionKeyPrefix = 'ocr-submission:v1:';

  String _submissionKey(String batchName) =>
      '$_submissionKeyPrefix${batchName.trim()}';

  bool _persisting = false;
  bool _persistAgain = false;

  /// Saves the submission record. Concurrent calls coalesce into one more
  /// write, so hundreds of per-holder updates don't queue hundreds of
  /// full rewrites.
  Future<void> _persistSubmission() async {
    if (_submission == null) return;
    if (_persisting) {
      _persistAgain = true;
      return;
    }
    _persisting = true;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      do {
        _persistAgain = false;
        final _OcrSubmission? sub = _submission;
        if (sub == null) break;
        await prefs.setString(
          _submissionKey(sub.batchName),
          jsonEncode(sub.toJson()),
        );
      } while (_persistAgain);
    } catch (_) {
      // Storage is best effort; the in-memory state still prevents repeats.
    } finally {
      _persisting = false;
    }
  }

  Future<void> _clearPersistedSubmission(String batchName) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove(_submissionKey(batchName));
    } catch (_) {}
  }

  /// An unfinished submission for this batch name (app closed mid-way).
  Future<void> _loadResumableSubmission() async {
    final String batchName = _batchNameController.text.trim();
    if (batchName.isEmpty) return;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_submissionKey(batchName));
      if (raw == null || raw.isEmpty) return;
      final _OcrSubmission sub = _OcrSubmission.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
      if (sub.batchId.isEmpty) return;
      if (sub.failedCount == 0 && sub.mappingProblem.isEmpty) {
        // Nothing left to save — a stale record.
        await _clearPersistedSubmission(batchName);
        return;
      }
      if (!mounted || _submission != null) return;
      setState(() => _resumable = sub);
    } catch (_) {
      await _clearPersistedSubmission(batchName);
    }
  }

  void _resumeSubmission() {
    final _OcrSubmission? sub = _resumable;
    if (sub == null) return;
    setState(() {
      _submission = sub;
      _resumable = null;
      _step = 3;
    });
  }

  Future<void> _discardResumable() async {
    final _OcrSubmission? sub = _resumable;
    if (sub == null) return;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Dismiss unfinished submission?'),
        content: Text(
          'Batch "${sub.batchName}" was already created. Dismissing only '
          'hides this reminder — any holder details that were not saved can '
          'still be edited from the batch.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Dismiss'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _clearPersistedSubmission(sub.batchName);
    if (mounted) setState(() => _resumable = null);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final Uri uri = GoRouterState.of(context).uri;
    final String signature = uri.query;
    if (_lastRouteSignature == signature) return;
    _lastRouteSignature = signature;

    final Map<String, String> qp = uri.queryParameters;
    List<String>? split(String? raw) {
      if (raw == null) return null;
      final List<String> list = raw
          .split(',')
          .map((String s) => s.trim())
          .where((String s) => s.isNotEmpty)
          .toList();
      return list.isEmpty ? null : list;
    }

    setState(() {
      final String? batch = qp['batch']?.trim();
      if (batch != null &&
          batch.isNotEmpty &&
          _batchNameController.text.isEmpty) {
        _batchNameController.text = batch;
        _loadResumableSubmission();
      }
      _industry = (qp['industry'] ?? _industry).trim();
      final String schema = (qp['schema'] ?? '').trim();
      if (schema.isNotEmpty) {
        _schemaLabel = schema;
        final String schemaId = (qp['schema_id'] ?? '').trim();
        _schemaId = schemaId.isEmpty ? null : schemaId;
      }
      final String access = (qp['access'] ?? '').trim().toLowerCase();
      if (access.isNotEmpty) _credentialVisibility = access;
      final List<String>? checks = split(qp['checks']);
      if (checks != null) _checks = checks.toSet();
      if (_parsedUsers.isEmpty) {
        _parsedUsers = <Map<String, dynamic>>[
          <String, dynamic>{'full_name': 'User 1'},
        ];
      }
    });
  }

  @override
  void dispose() {
    _batchNameController.dispose();
    _reviewPager.dispose();
    _tableSearch.dispose();
    _disposeReviewControllers();
    super.dispose();
  }

  void _disposeReviewControllers() {
    for (final Map<String, TextEditingController> entry in _reviewControllers) {
      for (final TextEditingController c in entry.values) {
        c.dispose();
      }
    }
    _reviewControllers = <Map<String, TextEditingController>>[];
  }

  String _verificationTypesCsv() {
    final List<String> sorted = _checks.toList()..sort();
    return sorted.join(',');
  }

  // ---------------------------------------------------------------- docs ---

  List<_OcrDocDraft> _docsForUser(int index) {
    return _documentsByUser[index] ?? <_OcrDocDraft>[];
  }

  String _displayUserLabel(Map<String, dynamic> user, int index) {
    final String fullName = (user['full_name'] ?? '').toString().trim();
    if (fullName.isNotEmpty) return fullName;
    final String email = (user['email'] ?? '').toString().trim();
    if (email.isNotEmpty) return email;
    return 'User ${index + 1}';
  }

  List<BulkUploadDocumentInput> _documentFiles() {
    final List<BulkUploadDocumentInput> files = <BulkUploadDocumentInput>[];
    final List<int> indices = _documentsByUser.keys.toList()..sort();
    for (final int userIndex in indices) {
      for (final _OcrDocDraft draft in _documentsByUser[userIndex]!) {
        final String ext = draft.file.extension.toLowerCase();
        final bool isImage =
            ext.contains('jpg') ||
            ext.contains('jpeg') ||
            ext.contains('png') ||
            ext.contains('webp');
        if (!isImage) continue;
        files.add(
          BulkUploadDocumentInput(
            fileBytes: draft.file.bytes,
            fileName: draft.file.name,
          ),
        );
      }
    }
    return files;
  }

  List<String> _documentFileLabels() {
    final List<String> labels = <String>[];
    final List<int> indices = _documentsByUser.keys.toList()..sort();
    for (final int userIndex in indices) {
      for (final _OcrDocDraft draft in _documentsByUser[userIndex]!) {
        if (_isDocImage(draft.file.name)) labels.add(draft.file.name);
      }
    }
    return labels;
  }

  /// Mirrors [_documentFileLabels] so `file_indices` and the pre-upload email
  /// always refer to the same multipart document position.
  List<String> _documentEmails() {
    final List<String> emails = <String>[];
    final List<int> indices = _documentsByUser.keys.toList()..sort();
    for (final int userIndex in indices) {
      final String email = userIndex < _parsedUsers.length
          ? (_parsedUsers[userIndex]['email'] ?? '').toString().trim()
          : '';
      for (final _OcrDocDraft draft in _documentsByUser[userIndex]!) {
        if (_isDocImage(draft.file.name)) emails.add(email);
      }
    }
    return emails;
  }

  /// Mobile number per document position, mirroring [_documentEmails].
  List<String> _documentPhones() {
    final List<String> phones = <String>[];
    final List<int> indices = _documentsByUser.keys.toList()..sort();
    for (final int userIndex in indices) {
      final String phone = userIndex < _parsedUsers.length
          ? (_parsedUsers[userIndex]['phone_number'] ?? '').toString().trim()
          : '';
      for (final _OcrDocDraft draft in _documentsByUser[userIndex]!) {
        if (_isDocImage(draft.file.name)) phones.add(phone);
      }
    }
    return phones;
  }

  List<int> _documentUserIndices() {
    final List<int> userIndices = <int>[];
    final List<int> indices = _documentsByUser.keys.toList()..sort();
    for (final int userIndex in indices) {
      for (final _OcrDocDraft draft in _documentsByUser[userIndex]!) {
        if (_isDocImage(draft.file.name)) userIndices.add(userIndex);
      }
    }
    return userIndices;
  }

  Future<void> _editDocumentAssignments() async {
    final List<String> labels = _documentFileLabels();
    if (labels.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add document images before assigning demographics.'),
        ),
      );
      return;
    }
    final List<BulkUploadDocumentAssignment>? assignments =
        await showModalBottomSheet<List<BulkUploadDocumentAssignment>>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (BuildContext context) => _OcrPeopleDemographicsSheet(
            fileLabels: labels,
            initialEmails: _documentEmails(),
            initialPhones: _documentPhones(),
            phoneRequired: _phoneRequired,
            initialAssignments: _documentAssignments,
          ),
        );
    if (!mounted || assignments == null) return;
    final List<int> userIndices = _documentUserIndices();
    setState(() {
      _documentAssignments = assignments;
      for (final BulkUploadDocumentAssignment assignment in assignments) {
        if (assignment.fileIndices.length != 1) continue;
        final int fileIndex = assignment.fileIndices.single;
        if (fileIndex < 0 || fileIndex >= userIndices.length) continue;
        if (assignment.email != null) {
          _parsedUsers[userIndices[fileIndex]]['email'] = assignment.email;
        }
        if (assignment.phoneNumber != null) {
          _parsedUsers[userIndices[fileIndex]]['phone_number'] =
              assignment.phoneNumber;
        }
      }
    });
  }

  Future<void> _addDocuments() async {
    if (_isAddingDocs || _isUploadingDocs) return;
    if (_batchNameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a batch name first.')),
      );
      return;
    }
    setState(() => _isAddingDocs = true);
    // Single mode: pick exactly one document (1 image = 1 user).
    // Bulk mode: multi-select, N images = N users in one request.
    List<PickedFile> picked;
    if (_docMode == _OcrFlowMode.single) {
      final PickedFile? one = await FilePickerUtil.pickDocument();
      picked = one == null ? <PickedFile>[] : <PickedFile>[one];
    } else {
      picked = await FilePickerUtil.pickDocuments();
    }
    try {
      if (!mounted || picked.isEmpty) return;
      if (_docMode == _OcrFlowMode.single) {
        if (picked.length > 1) picked = picked.sublist(0, 1);
        final int target = _selectedUserIndex.clamp(0, _parsedUsers.length - 1);
        final List<_OcrDocDraft> drafts = picked
            .map(
              (PickedFile file) => _OcrDocDraft(label: 'document', file: file),
            )
            .toList();
        setState(() {
          _documentAssignments.clear();
          _documentsByUser
              .putIfAbsent(target, () => <_OcrDocDraft>[])
              .addAll(drafts);
          _selectedUserIndex = target;
          _readingUsers.add(target);
        });
        final Map<String, dynamic>? ocr = await _extractOcrForDocs(drafts);
        if (!mounted) return;
        setState(() {
          _readingUsers.remove(target);
          if (ocr != null) _mergeOcrIntoUser(target, ocr);
        });
        return;
      }
      // Bulk: 1 image = 1 user. The first image goes to the selected user,
      // every extra image creates its own user. Non-images ride along on the
      // selected user as supporting docs (never OCR'd, never uploaded).
      bool isImageFile(PickedFile f) {
        final String ext = f.extension.toLowerCase();
        return ext.contains('jpg') ||
            ext.contains('jpeg') ||
            ext.contains('png') ||
            ext.contains('webp');
      }

      final List<PickedFile> images = picked.where(isImageFile).toList();
      final List<PickedFile> others = picked
          .where((f) => !isImageFile(f))
          .toList();
      final int firstTarget = _selectedUserIndex.clamp(
        0,
        _parsedUsers.length - 1,
      );
      if (images.isEmpty) {
        setState(() {
          _documentAssignments.clear();
          for (final PickedFile f in others) {
            _documentsByUser
                .putIfAbsent(firstTarget, () => <_OcrDocDraft>[])
                .add(_OcrDocDraft(label: 'document', file: f));
          }
          _selectedUserIndex = firstTarget;
        });
        return;
      }
      final List<int> targets = <int>[firstTarget];
      setState(() {
        _documentAssignments.clear();
        for (int k = 1; k < images.length; k++) {
          _parsedUsers.add(<String, dynamic>{
            'full_name': 'User ${_parsedUsers.length + 1}',
          });
          targets.add(_parsedUsers.length - 1);
        }
        for (int k = 0; k < images.length; k++) {
          _documentsByUser
              .putIfAbsent(targets[k], () => <_OcrDocDraft>[])
              .add(_OcrDocDraft(label: 'document', file: images[k]));
        }
        for (final PickedFile f in others) {
          _documentsByUser
              .putIfAbsent(firstTarget, () => <_OcrDocDraft>[])
              .add(_OcrDocDraft(label: 'document', file: f));
        }
        _selectedUserIndex = firstTarget;
      });
      // OCR each image into its own user so names never bleed across users.
      // A small worker pool keeps hundreds of documents fast without
      // flooding the OCR service.
      setState(() {
        _ocrTotal = images.length;
        _ocrDone = 0;
        _readingUsers.addAll(targets);
      });
      int unread = 0;
      await _runPool(images.length, _ocrConcurrency, (int k) async {
        final Map<String, dynamic>? ocr = await _extractOcrForDocs(
          <_OcrDocDraft>[_OcrDocDraft(label: 'document', file: images[k])],
        );
        if (ocr == null) unread++;
        if (!mounted) return;
        setState(() {
          _readingUsers.remove(targets[k]);
          _ocrDone++;
          if (ocr != null) _mergeOcrIntoUser(targets[k], ocr);
        });
      });
      if (!mounted) return;
      if (unread > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$unread document(s) could not be read.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isAddingDocs = false;
          _ocrTotal = 0;
          _ocrDone = 0;
          _readingUsers.clear();
        });
      }
    }
  }

  Future<Map<String, dynamic>?> _extractOcrForDocs(
    List<_OcrDocDraft> docs,
  ) async {
    final List<PickedFile> images = docs
        .where((_OcrDocDraft draft) {
          final String ext = draft.file.extension.toLowerCase();
          return ext.contains('jpg') ||
              ext.contains('jpeg') ||
              ext.contains('png') ||
              ext.contains('webp');
        })
        .map((_OcrDocDraft draft) => draft.file)
        .toList();
    if (images.isEmpty) return null;
    try {
      final VerificationRepository repo = ref.read(
        verificationRepositoryProvider,
      );
      final dynamic res = await repo.extractHumanOcr(
        files: images.map((PickedFile f) => f.bytes).toList(),
        fields: _humanDocumentFieldsCsv,
        docType: docs.first.label,
      );
      return _applyOcrFieldAliases(_normalizeOcrMap(res));
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> _normalizeOcrMap(dynamic response) {
    Map<String, dynamic> responseMap;
    if (response is Map<String, dynamic>) {
      responseMap = response;
    } else if (response is Map) {
      responseMap = Map<String, dynamic>.from(response);
    } else if (response is String) {
      final String raw = response.trim();
      if (raw.startsWith('{') && raw.endsWith('}')) {
        try {
          final dynamic decoded = jsonDecode(raw);
          if (decoded is Map) {
            responseMap = Map<String, dynamic>.from(decoded);
          } else {
            return <String, dynamic>{'raw_text': raw};
          }
        } catch (_) {
          return <String, dynamic>{'raw_text': raw};
        }
      } else {
        return <String, dynamic>{'raw_text': raw};
      }
    } else {
      return <String, dynamic>{'raw_text': response.toString()};
    }

    final Map<String, dynamic> flattened = <String, dynamic>{};
    final dynamic extracted = responseMap['extracted'];
    if (extracted is Map) {
      flattened.addAll(Map<String, dynamic>.from(extracted));
    }
    final dynamic perFile = responseMap['per_file'];
    if (perFile is List) {
      for (final dynamic item in perFile) {
        if (item is Map && item['extracted'] is Map) {
          flattened.addAll(Map<String, dynamic>.from(item['extracted'] as Map));
        }
      }
    }
    for (final MapEntry<String, dynamic> entry in responseMap.entries) {
      final String key = entry.key.trim();
      if (key.isEmpty || key == 'extracted' || key == 'per_file') continue;
      if (!flattened.containsKey(key)) flattened[key] = entry.value;
    }
    if (flattened.isNotEmpty) return flattened;
    return responseMap;
  }

  Map<String, dynamic> _applyOcrFieldAliases(Map<String, dynamic> data) {
    final Map<String, dynamic> mapped = Map<String, dynamic>.from(data);
    void setIfMissing(String target, List<String> sources) {
      if ((mapped[target] ?? '').toString().trim().isNotEmpty) return;
      for (final String source in sources) {
        final String value = (mapped[source] ?? '').toString().trim();
        if (value.isNotEmpty) {
          mapped[target] = value;
          return;
        }
      }
    }

    setIfMissing('full_name', <String>[
      'full_name',
      'name',
      'name_english',
      'name_hindi',
    ]);
    setIfMissing('license_number', <String>[
      'license_no',
      'license_number',
      'dl_no',
      'dl_number',
      'driving_license_number',
      'driver_license_number',
    ]);
    setIfMissing('aadhar_number', <String>['aadhar_number', 'aadhaar_number']);
    setIfMissing('address_line1', <String>[
      'address_line1',
      'address',
      'address_english',
      'address_hindi',
    ]);
    setIfMissing('pincode', <String>['pincode', 'pin', 'pin_code']);
    return mapped;
  }

  void _mergeOcrIntoUser(int index, Map<String, dynamic> ocrData) {
    if (index < 0 || index >= _parsedUsers.length) return;
    final Map<String, dynamic> current = Map<String, dynamic>.from(
      _parsedUsers[index],
    );
    for (final MapEntry<String, dynamic> entry in ocrData.entries) {
      final String key = entry.key.trim();
      final dynamic value = entry.value;
      if (key.isEmpty || value == null) continue;
      final String str = value.toString().trim();
      if (str.isEmpty) continue;
      current[key] = str;
    }
    _parsedUsers[index] = current;
    _ocrBaselineByUser[index] = _draftSnapshot(_normalizeDraftValues(current));
  }

  void _addManualUser() {
    setState(() {
      _parsedUsers = <Map<String, dynamic>>[
        ..._parsedUsers,
        <String, dynamic>{'full_name': 'User ${_parsedUsers.length + 1}'},
      ];
      _selectedUserIndex = _parsedUsers.length - 1;
    });
  }

  /// Re-keys a per-person map after person [removed] was deleted.
  static void _shiftAfterRemoval<T>(Map<int, T> map, int removed) {
    final Map<int, T> shifted = <int, T>{
      for (final MapEntry<int, T> entry in map.entries)
        if (entry.key != removed)
          (entry.key > removed ? entry.key - 1 : entry.key): entry.value,
    };
    map
      ..clear()
      ..addAll(shifted);
  }

  void _removeUserAt(int index) {
    if (_parsedUsers.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Keep at least one user in the batch.')),
      );
      return;
    }
    if (index < 0 || index >= _parsedUsers.length) return;
    setState(() {
      _documentAssignments.clear();
      _parsedUsers.removeAt(index);
      _shiftAfterRemoval(_documentsByUser, index);
      _shiftAfterRemoval(_photosByUser, index);
      _shiftAfterRemoval(_ocrBaselineByUser, index);
      if (_selectedUserIndex >= _parsedUsers.length) {
        _selectedUserIndex = _parsedUsers.length - 1;
      }
    });
  }

  Future<void> _continueFromDocs() async {
    if (_isUploadingDocs || _isAddingDocs) return;
    if (_batchNameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a batch name first.')),
      );
      return;
    }
    if (_documentFiles().isEmpty && _parsedUsers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one document first.')),
      );
      return;
    }
    // Manual path (users but no document images): create batch directly.
    if (_documentFiles().isEmpty) {
      _startManualReview();
      return;
    }
    // Every review row is exactly one uploaded document; people without a
    // readable image cannot become holders in an OCR batch.
    final List<int> withoutDocument = <int>[
      for (int i = 0; i < _parsedUsers.length; i++)
        if (_primaryImageDoc(i) == null) i,
    ];
    if (withoutDocument.isNotEmpty) {
      final String names = withoutDocument
          .take(3)
          .map((int i) => _displayUserLabel(_parsedUsers[i], i))
          .join(', ');
      final int more = withoutDocument.length - 3;
      final bool? proceed = await showDialog<bool>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: const Text('Some people have no document'),
          content: Text(
            '$names${more > 0 ? ' and $more more' : ''} '
            '${withoutDocument.length == 1 ? 'has' : 'have'} no document '
            'image (JPG, PNG or WEBP), so they can’t be read or added to '
            'this batch. Continue without them, or go back and add one.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Go back'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Continue without them'),
            ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
    }
    // OCR has already populated the local draft while documents were picked.
    // A batch must not exist while the organisation reviews that draft or
    // accepts costing; creation happens in the costing confirmation action.
    setState(() {
      _uploadRes = null;
      _userIdsByIndex = <int, String>{};
      _buildReviewState();
      _step = 1;
    });
  }

  void _startManualReview() {
    setState(() {
      _uploadRes = null;
      _userIdsByIndex = <int, String>{};
      _buildReviewState();
      _step = 1;
    });
  }

  // --------------------------------------------------------------- review ---

  /// Draft keys rendered by the built-in review columns.
  static const Set<String> _builtInDraftKeys = <String>{
    'full_name',
    'name',
    'email',
    'phone_number',
    'dob',
    'gender',
    'nationality',
    'aadhar_number',
    'pan_number',
    'license_number',
    'dl_number',
    'address_line1',
    'address_line2',
    'address_line3',
    'pincode',
    'state',
    'country',
  };

  bool get _isOcrReview => _documentFiles().isNotEmpty && _rowIds.isNotEmpty;

  /// Scalar fields of the selected (or default) human schema that aren't
  /// already covered by a built-in column via `input_map`.
  SchemaConfig? _schemaCacheConfig;
  List<SchemaLocalField> _schemaCacheFields = const <SchemaLocalField>[];

  List<SchemaLocalField> get _schemaFields {
    final SchemaConfig? schema = SchemaConfigSelector.effectiveConfig(
      ref,
      'human',
      _schemaLabel,
    );
    if (identical(schema, _schemaCacheConfig)) return _schemaCacheFields;
    _schemaCacheConfig = schema;
    return _schemaCacheFields = _computeSchemaFields(schema);
  }

  List<SchemaLocalField> _computeSchemaFields(SchemaConfig? schema) {
    if (schema == null) return const <SchemaLocalField>[];
    final Set<String> mapped = <String>{
      ...schema.inputMap.keys.map((String k) => k.trim()),
      ...schema.inputMap.values.map((dynamic v) => (v ?? '').toString().trim()),
    };
    final Set<String> seen = <String>{};
    return <SchemaLocalField>[
      for (final SchemaLocalField field in schema.localFields)
        if (field.name.trim().isNotEmpty &&
            field.path.isNotEmpty &&
            !field.path.contains(null) &&
            field.type != 'object' &&
            field.type != 'array' &&
            !mapped.contains(field.name) &&
            !_builtInDraftKeys.contains(field.name) &&
            seen.add(field.name))
          field,
    ];
  }

  List<String> get _editableDraftKeys => <String>[
    ..._reviewFieldKeys,
    for (final SchemaLocalField f in _schemaFields) f.name,
  ];

  /// Review columns in display order (Full name is pinned separately).
  List<OcrReviewColumn> _tableColumns() {
    final bool ocr = _isOcrReview;
    return <OcrReviewColumn>[
      if (ocr) ...const <OcrReviewColumn>[
        OcrReviewColumn(
          key: 'document',
          label: 'Document',
          kind: OcrColumnKind.document,
          width: 90,
        ),
        OcrReviewColumn(
          key: 'photo',
          label: 'Photo',
          kind: OcrColumnKind.photo,
          width: 84,
        ),
      ],
      const OcrReviewColumn(
        key: 'dob',
        label: 'Date of birth',
        kind: OcrColumnKind.date,
        required: true,
        width: 138,
      ),
      const OcrReviewColumn(
        key: 'gender',
        label: 'Gender',
        kind: OcrColumnKind.gender,
        required: true,
        width: 116,
      ),
      const OcrReviewColumn(
        key: 'nationality',
        label: 'Nationality',
        kind: OcrColumnKind.nationality,
        required: true,
        width: 156,
      ),
      OcrReviewColumn(
        key: 'email',
        label: 'Email',
        kind: OcrColumnKind.email,
        required: _emailRequired,
        width: 210,
      ),
      OcrReviewColumn(
        key: 'phone_number',
        label: 'Phone number',
        kind: OcrColumnKind.phone,
        required: _phoneRequired,
        width: 156,
      ),
      const OcrReviewColumn(
        key: 'aadhar_number',
        label: 'Aadhar number',
        width: 160,
      ),
      const OcrReviewColumn(key: 'pan_number', label: 'PAN number', width: 140),
      const OcrReviewColumn(
        key: 'license_number',
        label: 'DL number',
        width: 176,
      ),
      const OcrReviewColumn(
        key: 'address_line1',
        label: 'Address line 1',
        width: 210,
      ),
      const OcrReviewColumn(
        key: 'address_line2',
        label: 'Address line 2',
        width: 210,
      ),
      const OcrReviewColumn(
        key: 'address_line3',
        label: 'Address line 3',
        width: 210,
      ),
      const OcrReviewColumn(key: 'pincode', label: 'Pincode', width: 112),
      const OcrReviewColumn(key: 'state', label: 'State', width: 140),
      const OcrReviewColumn(key: 'country', label: 'Country', width: 132),
      for (final SchemaLocalField field in _schemaFields)
        OcrReviewColumn(
          key: field.name,
          label: field.name,
          required: field.required,
          width: 170,
          isSchemaField: true,
        ),
    ];
  }

  static const OcrReviewColumn _nameColumn = OcrReviewColumn(
    key: 'full_name',
    label: 'Full name',
    required: true,
    width: 172,
  );

  static bool _isPlaceholderName(String value) =>
      RegExp(r'^User \d+$').hasMatch(value.trim());

  /// Prefill clean-up shared by every review entry point: the "User N"
  /// placeholder is not a name, OCR dates become `YYYY-MM-DD`, and gender /
  /// nationality are snapped to the backend's exact values when they match.
  Map<String, dynamic> _normalizeDraftValues(Map<String, dynamic> source) {
    final Map<String, dynamic> user = Map<String, dynamic>.from(source);
    String text(String key) => (user[key] ?? '').toString().trim();

    if (_isPlaceholderName(text('full_name'))) user['full_name'] = '';

    final DateTime? dob = _parseReviewDate(text('dob'));
    if (dob != null) user['dob'] = _isoDate(dob);

    final String gender = text('gender').toLowerCase();
    if (gender.isNotEmpty) {
      final String? match = switch (gender) {
        'm' || 'male' || 'man' => 'Male',
        'f' || 'female' || 'woman' => 'Female',
        'o' || 'other' || 'others' || 'transgender' || 't' => 'Other',
        _ => null,
      };
      if (match != null) user['gender'] = match;
    }

    final String nationality = text('nationality').toLowerCase();
    if (nationality.isNotEmpty) {
      final String? match = nationality == 'india'
          ? 'Indian'
          : kHolderNationalityOptions
                .where((String o) => o.toLowerCase() == nationality)
                .firstOrNull;
      if (match != null) user['nationality'] = match;
    }

    // Schema fields: prefill from OCR keys named after the field or its
    // aliases.
    final Map<String, dynamic> lowerKeys = <String, dynamic>{
      for (final MapEntry<String, dynamic> e in user.entries)
        e.key.toLowerCase(): e.value,
    };
    for (final SchemaLocalField field in _schemaFields) {
      if (text(field.name).isNotEmpty) continue;
      for (final String candidate in <String>[field.name, ...field.aliases]) {
        final String value = (lowerKeys[candidate.toLowerCase()] ?? '')
            .toString()
            .trim();
        if (value.isNotEmpty) {
          user[field.name] = value;
          break;
        }
      }
    }
    return user;
  }

  Map<String, String> _draftSnapshot(Map<String, dynamic> user) =>
      <String, String>{
        for (final String key in _editableDraftKeys)
          key: (user[key] ?? '').toString().trim(),
      };

  /// First uploadable image of a person — the file that becomes their
  /// holder. Other images ride along as extra documents.
  _OcrDocDraft? _primaryImageDoc(int userIndex) {
    for (final _OcrDocDraft draft in _docsForUser(userIndex)) {
      if (_isUploadableImage(draft.file)) return draft;
    }
    return null;
  }

  List<_OcrDocDraft> _extraImageDocs(int userIndex) {
    final _OcrDocDraft? primary = _primaryImageDoc(userIndex);
    return <_OcrDocDraft>[
      for (final _OcrDocDraft draft in _docsForUser(userIndex))
        if (!identical(draft, primary) && _isUploadableImage(draft.file)) draft,
    ];
  }

  static bool _isUploadableImage(PickedFile file) {
    final String ext = file.extension.toLowerCase();
    return ext.contains('jpg') ||
        ext.contains('jpeg') ||
        ext.contains('png') ||
        ext.contains('webp');
  }

  static String _uploadExtension(PickedFile file) {
    final String ext = file.extension.toLowerCase();
    if (ext.contains('png')) return 'png';
    if (ext.contains('webp')) return 'webp';
    return 'jpg';
  }

  String _controllerText(String key, dynamic value) {
    final String raw = (value ?? '').toString();
    return key == 'dob' ? _displayDob(raw) : raw;
  }

  void _buildReviewState() {
    _disposeReviewControllers();
    final bool ocrPath = _documentFiles().isNotEmpty;
    _rowUserIndex = <int>[
      for (int i = 0; i < _parsedUsers.length; i++)
        if (!ocrPath || _primaryImageDoc(i) != null) i,
    ];
    _rowIds = <String>[
      for (int r = 0; r < _rowUserIndex.length; r++) 'holder-$r',
    ];
    _reviewUsers = _rowUserIndex
        .map((int u) => _normalizeDraftValues(_parsedUsers[u]))
        .toList();
    final List<String> keys = _editableDraftKeys;
    _reviewControllers = <Map<String, TextEditingController>>[
      for (final Map<String, dynamic> user in _reviewUsers)
        <String, TextEditingController>{
          for (final String key in keys)
            key: TextEditingController(text: _controllerText(key, user[key])),
        },
    ];
    _reviewIndex = 0;
    _invalidateIssues();
    if (_reviewPager.hasClients) _reviewPager.jumpToPage(0);
  }

  /// Writes review edits back to the people draft (so going Back and
  /// Continue again keeps them).
  void _syncReviewToDraft() {
    for (int r = 0; r < _rowUserIndex.length && r < _reviewUsers.length; r++) {
      final int u = _rowUserIndex[r];
      if (u < 0 || u >= _parsedUsers.length) continue;
      _parsedUsers[u] = <String, dynamic>{
        ..._parsedUsers[u],
        ..._reviewUsers[r],
      };
    }
  }

  TextEditingController _controllerFor(int row, String key) =>
      _reviewControllers[row].putIfAbsent(
        key,
        () => TextEditingController(
          text: _controllerText(key, _reviewUsers[row][key]),
        ),
      );

  /// The single write path for review edits from either presentation.
  void _setReviewValue(int row, String key, String value) {
    if (row < 0 || row >= _reviewUsers.length) return;
    setState(() {
      _reviewUsers[row][key] = value;
      _invalidateIssues(row);
      final TextEditingController controller = _controllerFor(row, key);
      final String display = _controllerText(key, value);
      if (controller.text != display) controller.text = display;
    });
  }

  String _rowLabel(int row) {
    final String name = (_reviewUsers[row]['full_name'] ?? '')
        .toString()
        .trim();
    return name.isEmpty ? 'Holder ${row + 1}' : name;
  }

  PickedFile? _photoForRow(int row) =>
      row < _rowUserIndex.length ? _photosByUser[_rowUserIndex[row]] : null;

  Map<String, dynamic> _reviewPayload(Map<String, dynamic> user) {
    final Map<String, dynamic> payload = <String, dynamic>{
      'full_name': (user['full_name'] ?? '').toString().trim(),
      'email': (user['email'] ?? '').toString().trim(),
      'phone_number': (user['phone_number'] ?? '').toString().trim(),
    };
    for (final String key in _reviewFieldKeys) {
      if (payload.containsKey(key)) continue;
      final String value = (user[key] ?? '').toString().trim();
      if (value.isNotEmpty) payload[key] = value;
    }
    if (payload['dob'] case final String dob) payload['dob'] = _apiDob(dob);
    return payload;
  }

  static String? _emailError(String value, {required bool required}) {
    final String v = value.trim();
    if (v.isEmpty) return required ? 'Required' : null;
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v)
        ? null
        : 'Enter a valid email address';
  }

  /// Local validation of every row against the backend's rules (§3).
  List<_OcrIssue>? _allIssuesCache;
  Map<String, String>? _issueMapCache;
  Map<String, int>? _issueCountCache;

  /// Drops cached validation for one row (or all rows when [row] is null).
  void _invalidateIssues([int? row]) {
    if (row == null) {
      _rowIssueCache.clear();
    } else if (row >= 0 && row < _rowIds.length) {
      _rowIssueCache.remove(_rowIds[row]);
    }
    _allIssuesCache = null;
    _issueMapCache = null;
    _issueCountCache = null;
  }

  /// All validation issues, memoised: an edit only re-validates its row, so
  /// typing stays cheap with hundreds of holders.
  List<_OcrIssue> _reviewIssues() {
    final List<SchemaLocalField> schemaFields = _schemaFields;
    final DateTime now = DateTime.now();
    final String rulesKey =
        '$_emailRequired|$_phoneRequired|${now.year}-${now.month}-${now.day}|'
        '${schemaFields.map((SchemaLocalField f) => '${f.name}:${f.required}').join(',')}';
    if (rulesKey != _issueRulesKey) {
      _issueRulesKey = rulesKey;
      _invalidateIssues();
    }
    final List<_OcrIssue>? cached = _allIssuesCache;
    if (cached != null) return cached;
    final List<_OcrIssue> all = <_OcrIssue>[
      for (
        int row = 0;
        row < _reviewUsers.length && row < _rowIds.length;
        row++
      )
        ..._rowIssueCache.putIfAbsent(
          _rowIds[row],
          () => _computeRowIssues(row, schemaFields),
        ),
    ];
    return _allIssuesCache = all;
  }

  Map<String, String> _issueMap() => _issueMapCache ??= <String, String>{
    for (final _OcrIssue issue in _reviewIssues()) issue.cellKey: issue.message,
  };

  Map<String, int> _issueCountByRow() {
    final Map<String, int>? cached = _issueCountCache;
    if (cached != null) return cached;
    final Map<String, int> counts = <String, int>{};
    for (final _OcrIssue issue in _reviewIssues()) {
      counts[issue.rowId] = (counts[issue.rowId] ?? 0) + 1;
    }
    return _issueCountCache = counts;
  }

  List<_OcrIssue> _computeRowIssues(
    int row,
    List<SchemaLocalField> schemaFields,
  ) {
    final List<_OcrIssue> issues = <_OcrIssue>[];
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    {
      final Map<String, dynamic> user = _reviewUsers[row];
      final String holder = _rowLabel(row);
      String text(String key) => (user[key] ?? '').toString().trim();
      void add(String key, String label, String message) => issues.add(
        _OcrIssue(
          rowId: _rowIds[row],
          row: row,
          key: key,
          label: label,
          message: message,
          holder: holder,
        ),
      );

      if (text('full_name').isEmpty) add('full_name', 'Full name', 'Required');

      final String dobRaw = text('dob');
      final DateTime? dob = _parseReviewDate(dobRaw);
      if (dobRaw.isEmpty) {
        add('dob', 'Date of birth', 'Required');
      } else if (dob == null) {
        add('dob', 'Date of birth', 'Not a valid date');
      } else if (dob.isAfter(today)) {
        add('dob', 'Date of birth', 'Can’t be in the future');
      }

      final String gender = text('gender');
      if (gender.isEmpty) {
        add('gender', 'Gender', 'Required');
      } else if (!kHolderGenderOptions.contains(gender)) {
        add('gender', 'Gender', 'Choose Male, Female or Other');
      }

      final String nationality = text('nationality');
      if (nationality.isEmpty) {
        add('nationality', 'Nationality', 'Required');
      } else if (!kHolderNationalityOptions.contains(nationality)) {
        add('nationality', 'Nationality', 'Choose from the list');
      }

      final String? emailError = _emailError(
        text('email'),
        required: _emailRequired,
      );
      if (emailError != null) add('email', 'Email', emailError);

      final String phone = text('phone_number');
      if (phone.isEmpty && _phoneRequired) {
        add('phone_number', 'Phone number', 'Required');
      } else if (phone.isNotEmpty && !isValidHolderPhone(phone)) {
        add('phone_number', 'Phone number', '10–15 digits, optional +');
      }

      for (final SchemaLocalField field in schemaFields) {
        if (field.required && text(field.name).isEmpty) {
          add(field.name, field.name, 'Required');
        }
      }
    }
    return issues;
  }

  /// Runs [task] for 0..count-1 with at most [concurrency] in flight.
  static Future<void> _runPool(
    int count,
    int concurrency,
    Future<void> Function(int index) task,
  ) async {
    int next = 0;
    Future<void> worker() async {
      while (true) {
        final int i = next++;
        if (i >= count) return;
        await task(i);
      }
    }

    await Future.wait(<Future<void>>[
      for (int w = 0; w < concurrency && w < count; w++) worker(),
    ]);
  }

  Future<void> _revealIssue(_OcrIssue issue) async {
    // Make sure a search filter isn't hiding the row.
    if (_reviewMode == _OcrReviewMode.table &&
        !_visibleTableRows().contains(issue.row)) {
      setState(() {
        _tableSearch.clear();
        _tableQuery = '';
      });
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted) return;
    if (_reviewMode == _OcrReviewMode.table) {
      await _tableKey.currentState?.reveal(issue.rowId, issue.key);
      return;
    }
    final int row = _rowIds.indexOf(issue.rowId);
    if (row < 0 || !_reviewPager.hasClients) return;
    await _reviewPager.animateToPage(
      row,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  DateTime? _parseReviewDate(String raw) {
    final String value = raw.trim();
    final Match? match = RegExp(
      r'^(\d{1,4})[-/.](\d{1,2})[-/.](\d{1,4})$',
    ).firstMatch(value);
    if (match == null) return null;
    final int a = int.parse(match.group(1)!);
    final int b = int.parse(match.group(2)!);
    final int c = int.parse(match.group(3)!);
    final int year;
    final int month;
    final int day;
    if (match.group(1)!.length == 4) {
      year = a;
      month = b;
      day = c;
    } else {
      // OCR and the display format are day-first (DD-MM-YYYY).
      day = a;
      month = b;
      year = c;
    }
    if (year < 1900 || month < 1 || month > 12 || day < 1 || day > 31) {
      return null;
    }
    final DateTime result = DateTime(year, month, day);
    return result.year == year && result.month == month && result.day == day
        ? result
        : null;
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _isoDate(DateTime date) =>
      '${date.year}-${_two(date.month)}-${_two(date.day)}';

  String _displayDob(String raw) {
    final DateTime? date = _parseReviewDate(raw);
    if (date == null) return raw;
    return '${_two(date.day)}/${_two(date.month)}/${date.year}';
  }

  /// The backend reads non-ISO dates month-first, so always send YYYY-MM-DD.
  String _apiDob(String raw) {
    final DateTime? date = _parseReviewDate(raw);
    return date == null ? raw.trim() : _isoDate(date);
  }

  // ------------------------------------------------------- review edits ---

  Future<void> _editReviewCell(int row, OcrReviewColumn column) async {
    if (row < 0 || row >= _reviewUsers.length) return;
    final String current = (_reviewUsers[row][column.key] ?? '')
        .toString()
        .trim();
    final String subtitle = 'Row ${row + 1} · ${_rowLabel(row)}';
    switch (column.kind) {
      case OcrColumnKind.date:
        final DateTime? picked = await pickOcrBirthDate(
          context,
          _parseReviewDate(current),
        );
        if (picked != null && mounted) {
          _setReviewValue(row, column.key, _isoDate(picked));
        }
      case OcrColumnKind.gender:
        final String? picked = await showOcrChoicePicker(
          context,
          title: 'Gender',
          subtitle: subtitle,
          options: kHolderGenderOptions,
          selected: current,
        );
        if (picked != null && mounted) _setReviewValue(row, column.key, picked);
      case OcrColumnKind.nationality:
        final String? picked = await showOcrChoicePicker(
          context,
          title: 'Nationality',
          subtitle: subtitle,
          options: kHolderNationalityOptions,
          selected: current,
          searchable: true,
        );
        if (picked != null && mounted) _setReviewValue(row, column.key, picked);
      case OcrColumnKind.photo:
      case OcrColumnKind.document:
        await _onReviewImageTap(row, column);
      case OcrColumnKind.text:
      case OcrColumnKind.email:
      case OcrColumnKind.phone:
        final String? value = await showOcrTextEditor(
          context,
          title: column.label,
          subtitle: subtitle,
          initialValue: current,
          keyboardType: switch (column.kind) {
            OcrColumnKind.email => TextInputType.emailAddress,
            OcrColumnKind.phone => TextInputType.phone,
            _ => TextInputType.text,
          },
          validator: (String v) => switch (column.kind) {
            OcrColumnKind.email => _emailError(v, required: column.required),
            OcrColumnKind.phone =>
              v.isEmpty
                  ? (column.required ? 'Required' : null)
                  : (isValidHolderPhone(v)
                        ? null
                        : 'Enter 10–15 digits, optionally starting with +'),
            _ => column.required && v.isEmpty ? 'Required' : null,
          },
        );
        if (value != null && mounted) _setReviewValue(row, column.key, value);
    }
  }

  Future<void> _onReviewImageTap(int row, OcrReviewColumn column) async {
    if (row < 0 || row >= _rowUserIndex.length) return;
    final int user = _rowUserIndex[row];
    final String subtitle = 'Row ${row + 1} · ${_rowLabel(row)}';
    if (column.kind == OcrColumnKind.photo) {
      final PickedFile? photo = _photosByUser[user];
      final OcrImageAction? action = await showOcrImageActions(
        context,
        title: photo == null ? 'Add holder photo' : 'Holder photo',
        subtitle: '$subtitle · optional',
        previewBytes: photo?.bytes,
        canRemove: true,
        replaceLabel: 'Replace photo',
      );
      if (!mounted || action == null) return;
      switch (action) {
        case OcrImageAction.view:
          if (photo != null) {
            await showOcrImageViewer(
              context,
              bytes: photo.bytes,
              title: 'Photo · ${_rowLabel(row)}',
            );
          }
        case OcrImageAction.replace:
          final PickedFile? picked = await _pickImageOnly();
          if (picked != null && mounted) {
            setState(() => _photosByUser[user] = picked);
          }
        case OcrImageAction.remove:
          setState(() => _photosByUser.remove(user));
      }
      return;
    }
    final _OcrDocDraft? doc = _primaryImageDoc(user);
    final OcrImageAction? action = await showOcrImageActions(
      context,
      title: 'Uploaded document',
      subtitle: subtitle,
      previewBytes: doc?.file.bytes,
      replaceLabel: 'Replace document',
    );
    if (!mounted || action == null) return;
    switch (action) {
      case OcrImageAction.view:
        if (doc != null) {
          await showOcrImageViewer(
            context,
            bytes: doc.file.bytes,
            title: 'Document · ${_rowLabel(row)}',
          );
        }
      case OcrImageAction.replace:
        await _replaceRowDocument(row);
      case OcrImageAction.remove:
        break;
    }
  }

  /// Camera/gallery image picker limited to the formats OCR accepts.
  Future<PickedFile?> _pickImageOnly() async {
    final PickedFile? picked = await FilePickerUtil.pickImage();
    if (picked == null || !mounted) return null;
    if (!_isUploadableImage(picked)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose a JPG, PNG or WEBP image.')),
      );
      return null;
    }
    return picked;
  }

  /// Swaps the row's document in the draft, reads it again and only
  /// overwrites values the organisation edited after asking.
  Future<void> _replaceRowDocument(int row) async {
    if (row < 0 || row >= _rowUserIndex.length) return;
    final String rowId = _rowIds[row];
    if (_reextractingRows.contains(rowId)) return;
    final PickedFile? picked = await _pickImageOnly();
    if (picked == null || !mounted) return;
    final int user = _rowUserIndex[row];
    final _OcrDocDraft replacement = _OcrDocDraft(
      label: 'document',
      file: picked,
    );
    setState(() {
      final List<_OcrDocDraft> docs = _documentsByUser.putIfAbsent(
        user,
        () => <_OcrDocDraft>[],
      );
      final _OcrDocDraft? primary = _primaryImageDoc(user);
      final int at = primary == null ? -1 : docs.indexOf(primary);
      if (at >= 0) {
        docs[at] = replacement;
      } else {
        docs.insert(0, replacement);
      }
      _reextractingRows.add(rowId);
    });
    final Map<String, dynamic>? ocr = await _extractOcrForDocs(<_OcrDocDraft>[
      replacement,
    ]);
    if (!mounted) return;
    setState(() => _reextractingRows.remove(rowId));
    if (ocr == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Document replaced, but it couldn’t be read. Your current '
            'values were kept.',
          ),
        ),
      );
      return;
    }
    final Map<String, String> incoming = _draftSnapshot(
      _normalizeDraftValues(ocr),
    )..removeWhere((String _, String v) => v.isEmpty);
    final Map<String, String> baseline =
        _ocrBaselineByUser[user] ?? const <String, String>{};
    final Map<String, dynamic> current = _reviewUsers[row];
    final List<String> edited = <String>[
      for (final String key in incoming.keys)
        if ((current[key] ?? '').toString().trim().isNotEmpty &&
            (current[key] ?? '').toString().trim() != (baseline[key] ?? '') &&
            (current[key] ?? '').toString().trim() != incoming[key])
          key,
    ];
    bool overwriteEdited = false;
    if (edited.isNotEmpty) {
      final Map<String, String> labels = <String, String>{
        _nameColumn.key: _nameColumn.label,
        for (final OcrReviewColumn c in _tableColumns()) c.key: c.label,
      };
      final bool? choice = await showDialog<bool>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: const Text('Use values from the new document?'),
          content: Text(
            'You edited ${edited.map((String k) => labels[k] ?? k).join(', ')} '
            'on row ${row + 1}. The new document reads different values for '
            '${edited.length == 1 ? 'it' : 'them'}. Other fields are updated '
            'either way.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep my edits'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Use new values'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      overwriteEdited = choice == true;
    }
    for (final MapEntry<String, String> entry in incoming.entries) {
      if (edited.contains(entry.key) && !overwriteEdited) continue;
      _setReviewValue(row, entry.key, entry.value);
    }
    setState(() {
      _ocrBaselineByUser[user] = <String, String>{...baseline, ...incoming};
    });
  }

  Future<void> _confirmReview() async {
    if (_isSavingReview || _isUploadingDocs) return;
    final List<Map<String, dynamic>> reviewed = _reviewUsers;
    if (reviewed.isEmpty) return;
    final List<_OcrIssue> issues = _reviewIssues();
    if (issues.isNotEmpty) {
      await _revealIssue(issues.first);
      return;
    }
    _syncReviewToDraft();
    if (_isOcrReview) {
      await _openCostingForDraft();
      return;
    }
    // Manual path — no documents, so no OCR batch.
    setState(() => _isSavingReview = true);
    try {
      final VerificationRepository repo = ref.read(
        verificationRepositoryProvider,
      );
      final BulkUploadResponse res = await repo.createHumanBatch(
        batchName: _batchNameController.text.trim(),
        users: reviewed.map(_reviewPayload).toList(),
      );
      if (!mounted) return;
      await ref
          .read(batchNameStoreProvider.notifier)
          .setBatchName(res.batchId, _batchNameController.text.trim());
      if (!mounted) return;
      context.push(
        Uri(
          path: AppRouter.batchCreatedSuccessPath,
          queryParameters: <String, String>{
            'batch_id': res.batchId,
            'total_uploaded': reviewed.length.toString(),
            'total_skipped': '0',
            'errors': '0',
            'batch': _batchNameController.text.trim(),
          },
        ).toString(),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_friendlyError(e))));
    } finally {
      if (mounted) setState(() => _isSavingReview = false);
    }
  }

  /// `custom_fields` for the review PATCH: DL number plus schema fields.
  /// Gender and nationality are added by the repository.
  Map<String, dynamic> _reviewCustomFields(Map<String, dynamic> user) {
    String text(String key) => (user[key] ?? '').toString().trim();
    return <String, dynamic>{
      if (text('license_number').isNotEmpty)
        'dl_number': text('license_number'),
      for (final SchemaLocalField field in _schemaFields)
        if (text(field.name).isNotEmpty) field.name: text(field.name),
    };
  }

  // --------------------------------------------------------------- photos ---

  String _photoDisplayName(BulkUploadSuccessUser u) {
    final Map<String, int> reverse = <String, int>{
      for (final MapEntry<int, String> e in _userIdsByIndex.entries)
        e.value: e.key,
    };
    final int? local = reverse[u.userId];
    if (local != null && local >= 0 && local < _reviewUsers.length) {
      final String name = (_reviewUsers[local]['full_name'] ?? '')
          .toString()
          .trim();
      if (name.isNotEmpty) return name;
    }
    if (u.fullName.trim().isNotEmpty) return u.fullName.trim();
    if (u.email.trim().isNotEmpty) return u.email.trim();
    return 'User';
  }

  int get _readyPhotoCount =>
      _photoStatus.where((s) => s == _OcrPhotoStatus.ready).length;
  int get _uploadedPhotoCount =>
      _photoStatus.where((s) => s == _OcrPhotoStatus.uploaded).length;
  int get _failedPhotoCount =>
      _photoStatus.where((s) => s == _OcrPhotoStatus.failed).length;

  /// Gallery-first pick: tapping a slot opens the gallery (multi-select).
  /// The first photo fills the tapped slot, the rest auto-fill the following
  /// empty slots in order, then wrap to earlier empties — pairing stays
  /// strictly positional without any per-row buttons.
  Future<void> _pickPhotosForSlot(int index) async {
    if (_isUploadingPhotos) return;
    final List<PickedFile> picked = await FilePickerUtil.pickImages();
    if (!mounted || picked.isEmpty) return;
    setState(() {
      int p = 0;
      void fill(int i) {
        _photos[i] = picked[p++];
        _photoStatus[i] = _OcrPhotoStatus.ready;
        _photoErrors[i] = '';
      }

      fill(index);
      for (int i = index + 1; i < _photos.length && p < picked.length; i++) {
        if (_photos[i] == null && _photoStatus[i] != _OcrPhotoStatus.uploaded) {
          fill(i);
        }
      }
      for (int i = 0; i < index && p < picked.length; i++) {
        if (_photos[i] == null && _photoStatus[i] != _OcrPhotoStatus.uploaded) {
          fill(i);
        }
      }
      if (p < picked.length) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${picked.length - p} extra photo(s) ignored — ${_photos.length} slot(s), pairing is by order shown.',
            ),
          ),
        );
      }
    });
  }

  /// Case A: extra supporting doc for the SAME person from the photo step.
  /// Appends via `POST /verification/humans/upload-doc` — never creates a
  /// new batch or new user.
  Future<void> _addExtraDocument(int index) async {
    if (index < 0 || index >= _serverUsers.length) return;
    if (_uploadingExtraDoc[index] || _isUploadingPhotos) return;
    final PickedFile? picked = await FilePickerUtil.pickDocument();
    if (!mounted || picked == null || picked.bytes.isEmpty) return;
    setState(() {
      _uploadingExtraDoc[index] = true;
      _extraDocErrors[index] = '';
    });
    try {
      final VerificationRepository repo = ref.read(
        verificationRepositoryProvider,
      );
      await repo.uploadHumanDocument(
        userId: _serverUsers[index].userId,
        documentLabel: 'document',
        fileBytes: picked.bytes,
        fileName: picked.name,
      );
      if (!mounted) return;
      setState(() {
        _uploadingExtraDoc[index] = false;
        _extraDocCounts[index] = _extraDocCounts[index] + 1;
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Extra document added for ${_photoDisplayName(_serverUsers[index])}.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _uploadingExtraDoc[index] = false;
        _extraDocErrors[index] = _friendlyError(e);
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_friendlyError(e))));
    }
  }

  Future<void> _uploadPhotos() async {
    if (_isUploadingPhotos) return;
    final List<int> indices = <int>[];
    for (int i = 0; i < _photos.length; i++) {
      if (_photos[i] != null &&
          _photoStatus[i] != _OcrPhotoStatus.uploaded &&
          _photoStatus[i] != _OcrPhotoStatus.uploading) {
        indices.add(i);
      }
    }
    if (indices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Attach at least one photo first.')),
      );
      return;
    }
    setState(() {
      _isUploadingPhotos = true;
      for (final int i in indices) {
        _photoStatus[i] = _OcrPhotoStatus.uploading;
        _photoErrors[i] = '';
      }
    });
    try {
      final VerificationRepository repo = ref.read(
        verificationRepositoryProvider,
      );
      if (indices.length == 1) {
        final int i = indices.single;
        try {
          final OcrPhotoUploadResponse res = await repo.uploadOcrPhoto(
            batchUserId: _serverUsers[i].userId,
            fileBytes: _photos[i]!.bytes,
            fileName: _photos[i]!.name,
          );
          if (!mounted) return;
          setState(() {
            _photoStatus[i] = _OcrPhotoStatus.uploaded;
            _photoVersions[i] = res.version;
          });
        } catch (e) {
          if (!mounted) return;
          setState(() {
            _photoStatus[i] = _OcrPhotoStatus.failed;
            _photoErrors[i] = _friendlyError(e);
          });
        }
      } else {
        final List<String> ids = <String>[
          for (final int i in indices) _serverUsers[i].userId,
        ];
        final List<BulkUploadDocumentInput> files = <BulkUploadDocumentInput>[
          for (final int i in indices)
            BulkUploadDocumentInput(
              fileBytes: _photos[i]!.bytes,
              fileName: _photos[i]!.name,
            ),
        ];
        try {
          final BulkOcrPhotoUploadResponse res = await repo.bulkUploadOcrPhotos(
            batchUserIds: ids,
            photos: files,
          );
          if (!mounted) return;
          final Map<String, OcrPhotoUploadResult> okById =
              <String, OcrPhotoUploadResult>{
                for (final OcrPhotoUploadResult r in res.successfulUsers)
                  r.batchUserId: r,
              };
          final Map<String, String> errById = <String, String>{
            for (final OcrPhotoUploadError e in res.failedUsers)
              e.batchUserId: e.error,
          };
          setState(() {
            for (final int i in indices) {
              final String id = _serverUsers[i].userId;
              final OcrPhotoUploadResult? ok = okById[id];
              if (ok != null) {
                _photoStatus[i] = _OcrPhotoStatus.uploaded;
                _photoVersions[i] = ok.version;
                _photoErrors[i] = '';
              } else {
                _photoStatus[i] = _OcrPhotoStatus.failed;
                final String err = (errById[id] ?? 'Upload failed').trim();
                _photoErrors[i] = err.isEmpty ? 'Upload failed' : err;
              }
            }
          });
          if (!mounted) return;
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(res.message)));
        } catch (e) {
          if (!mounted) return;
          setState(() {
            for (final int i in indices) {
              _photoStatus[i] = _OcrPhotoStatus.failed;
              _photoErrors[i] = _friendlyError(e);
            }
          });
        }
      }
    } finally {
      if (mounted) setState(() => _isUploadingPhotos = false);
    }
  }

  Future<void> _finishToCosting() async {
    final BulkUploadResponse? res = _uploadRes;
    if (res == null) return;
    await ref
        .read(batchNameStoreProvider.notifier)
        .setBatchName(res.batchId, _batchNameController.text.trim());
    if (!mounted) return;
    final String resolvedIndustry = _industry.trim();
    final String verificationChecks = _verificationTypesCsv();
    final Uri paymentUri = Uri(
      path: AppRouter.perUnitCostBreakdownPath,
      queryParameters: <String, String>{
        if (verificationChecks.isNotEmpty) 'checks': verificationChecks,
        if (resolvedIndustry.isNotEmpty) 'industry': resolvedIndustry,
        'industry_label': _prettyIndustry(resolvedIndustry),
        'identity_type': 'Human',
        'flow': 'human',
        'access': _credentialVisibility.trim().isNotEmpty
            ? _credentialVisibility.trim()
            : 'public_searchable',
        'users_count': res.totalUploaded.toString(),
        'batch': _batchNameController.text.trim(),
      },
    );
    Future<void> confirmAction() async {
      if (!mounted) return;
      final Uri successUri = Uri(
        path: AppRouter.batchCreatedSuccessPath,
        queryParameters: <String, String>{
          'batch_id': res.batchId,
          'total_uploaded': res.totalUploaded.toString(),
          'total_skipped': res.totalSkipped.toString(),
          'errors': res.errors.length.toString(),
          'batch': _batchNameController.text.trim(),
        },
      );
      context.push(successUri.toString());
    }

    // ignore: use_build_context_synchronously
    await context.push(paymentUri.toString(), extra: confirmAction);
  }

  /// Costing confirmation is the only point at which an OCR draft becomes a
  /// batch. Nothing is created while the table is open.
  Future<void> _openCostingForDraft() async {
    // Stop before costing when the Profile industry can't be used for a
    // Human batch (industry profile alignment).
    if (humanBatchIndustryOrWarn(
          context: context,
          ref: ref,
          draftIndustry: _industry,
        ) ==
        null) {
      return;
    }
    final Uri paymentUri = Uri(
      path: AppRouter.perUnitCostBreakdownPath,
      queryParameters: <String, String>{
        if (_verificationTypesCsv().isNotEmpty)
          'checks': _verificationTypesCsv(),
        if (_industry.trim().isNotEmpty) 'industry': _industry.trim(),
        'industry_label': _prettyIndustry(_industry.trim()),
        'identity_type': 'Human',
        'flow': 'human',
        'access': _credentialVisibility,
        'users_count': _rowIds.length.toString(),
        'batch': _batchNameController.text.trim(),
      },
    );
    await context.push(
      paymentUri.toString(),
      extra: _createOcrBatchAfterCosting,
    );
  }

  /// Row index from a `holder-<i>.<ext>` upload name, or null.
  static int? _rowForFile(String file) {
    final String name = file.trim().split('/').last.split(r'\').last;
    final int dot = name.lastIndexOf('.');
    final String stem = dot > 0 ? name.substring(0, dot) : name;
    final Match? match = RegExp(r'^holder-(\d+)$').firstMatch(stem);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  /// Runs inside the Costing confirm action (its button stays disabled while
  /// this is awaited). Creates the batch exactly once, maps holders back to
  /// rows by file name, then applies each row's values and photo.
  Future<void> _createOcrBatchAfterCosting() async {
    if (_isUploadingDocs || _isProcessingSubmission) return;
    // A batch already exists for this draft: only finish the remaining
    // per-holder steps — never create it again.
    if (_submission != null) {
      _showSubmissionStep(fromCosting: true);
      await _processSubmission();
      await _completeSubmissionFlow();
      return;
    }
    final int rowCount = _rowIds.length;
    final List<_OcrDocDraft> primaries = <_OcrDocDraft>[
      for (final int user in _rowUserIndex) ?_primaryImageDoc(user),
    ];
    if (rowCount == 0 || primaries.length != rowCount) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Every holder needs a document image. Go back to review.',
          ),
        ),
      );
      return;
    }
    final String? batchIndustry = humanBatchIndustryOrWarn(
      context: context,
      ref: ref,
      draftIndustry: _industry,
    );
    if (batchIndustry == null) return;
    if (!SchemaConfigSelector.guardSelection(
      context,
      ref,
      'human',
      _schemaLabel,
      id: _schemaId,
      onRenamed: (String label) => setState(() => _schemaLabel = label),
    )) {
      return;
    }
    setState(() => _isUploadingDocs = true);
    final String batchName = _batchNameController.text.trim();
    try {
      final List<BulkUploadDocumentInput> files = <BulkUploadDocumentInput>[
        for (int i = 0; i < rowCount; i++)
          BulkUploadDocumentInput(
            fileBytes: primaries[i].file.bytes,
            fileName: '${_rowIds[i]}.${_uploadExtension(primaries[i].file)}',
          ),
      ];
      // One entry per key, each scoped to exactly one file. The backend runs
      // OCR again and (Permission Required) skips a document without a valid
      // email and phone, so they must travel with the upload.
      final List<BulkUploadDocumentAssignment> assignments =
          <BulkUploadDocumentAssignment>[];
      for (int i = 0; i < rowCount; i++) {
        final Map<String, dynamic> user = _reviewUsers[i];
        String text(String key) => (user[key] ?? '').toString().trim();
        assignments.add(
          BulkUploadDocumentAssignment(
            fileIndices: <int>[i],
            gender: text('gender'),
          ),
        );
        assignments.add(
          BulkUploadDocumentAssignment(
            fileIndices: <int>[i],
            nationality: text('nationality'),
          ),
        );
        if (text('email').isNotEmpty) {
          assignments.add(
            BulkUploadDocumentAssignment(
              fileIndices: <int>[i],
              email: text('email'),
            ),
          );
        }
        if (text('phone_number').isNotEmpty) {
          assignments.add(
            BulkUploadDocumentAssignment(
              fileIndices: <int>[i],
              phoneNumber: normalizeHolderPhone(text('phone_number')),
            ),
          );
        }
      }
      final VerificationRepository repo = ref.read(
        verificationRepositoryProvider,
      );
      final BulkUploadResponse res = await repo.bulkUploadDocuments(
        batchName: batchName,
        industryType: batchIndustry.isEmpty ? null : batchIndustry,
        verificationTypes: _verificationTypesCsv().isEmpty
            ? null
            : _verificationTypesCsv(),
        credentialVisibility: _credentialVisibility,
        docType: 'document',
        fields: _humanDocumentFieldsCsv,
        files: files,
        assignments: assignments,
        schemaName: _schemaLabel,
      );
      _uploadRes = res;
      final _OcrSubmission submission = _mapCreatedHolders(res, batchName);
      // Persist before any further call so a crash can never lead to a
      // second batch for the same draft.
      setState(() => _submission = submission);
      await _persistSubmission();
    } catch (error) {
      if (!mounted) return;
      final Object apiError = error is DioException && error.error != null
          ? error.error!
          : error;
      final String message =
          SchemaConfigSelector.handleStaleSelection(
            ref,
            'human',
            apiError,
            (_) => setState(() {
              _schemaLabel = null;
              _schemaId = null;
            }),
          ) ??
          _friendlyError(error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Batch was not created. $message')),
      );
      return;
    } finally {
      if (mounted) setState(() => _isUploadingDocs = false);
    }
    // The batch exists: leave Costing and show live per-holder progress.
    _showSubmissionStep(fromCosting: true);
    await _processSubmission();
    await _completeSubmissionFlow();
  }

  /// Pairs created holders with rows (§4.2): walk rows in order, drop those
  /// whose file was skipped or failed, pair the rest one to one with
  /// `successful_users`. Never pairs by name.
  _OcrSubmission _mapCreatedHolders(BulkUploadResponse res, String batchName) {
    final Map<int, String> failedReasons = <int, String>{};
    // A skipped/failed entry we can't attribute to a row makes positional
    // pairing unsafe.
    bool unattributed = false;
    for (final BulkUploadSkippedUser skipped in res.skippedUsers) {
      final int? row = _rowForFile(skipped.file);
      if (row == null || row >= _rowIds.length) {
        unattributed = true;
        continue;
      }
      failedReasons[row] = skipped.reason.trim().isEmpty
          ? 'Skipped by the server'
          : skipped.reason.trim();
    }
    for (final BulkUploadErrorRow error in res.errors) {
      final int? row = _rowForFile(error.file);
      if (row == null || row >= _rowIds.length) {
        unattributed = true;
        continue;
      }
      final String reason =
          '${error.field.isNotEmpty ? '${error.fieldLabel}: ' : ''}'
          '${error.displayError}';
      // A document can fail on several fields; keep every reason.
      failedReasons[row] = failedReasons.containsKey(row)
          ? '${failedReasons[row]} · $reason'
          : reason;
    }
    final int expected = _rowIds.length - failedReasons.length;
    final bool mappable =
        !unattributed && expected == res.successfulUsers.length;
    int cursor = 0;
    final List<_OcrRowSubmission> rows = <_OcrRowSubmission>[];
    for (int r = 0; r < _rowIds.length; r++) {
      final int user = _rowUserIndex[r];
      final Map<String, dynamic> values = Map<String, dynamic>.from(
        _reviewUsers[r],
      );
      final PickedFile? photo = _photosByUser[user];
      final List<PickedFile> extras = _extraImageDocs(
        user,
      ).map((_OcrDocDraft d) => d.file).toList();
      final _OcrRowSubmission row = _OcrRowSubmission(
        rowId: _rowIds[r],
        fileName:
            '${_rowIds[r]}.${_uploadExtension(_primaryImageDoc(user)!.file)}',
        displayName: _rowLabel(r),
        values: values,
        customFields: _reviewCustomFields(values),
        photo: photo,
        photoWanted: photo != null,
        extraDocuments: extras,
        extraDocumentsTotal: extras.length,
      );
      if (!mappable) {
        row.notCreatedReason =
            failedReasons[r] ?? 'Couldn’t be matched to a created holder';
      } else if (failedReasons.containsKey(r)) {
        row.notCreatedReason = failedReasons[r]!;
      } else {
        row.holderId = res.successfulUsers[cursor++].userId;
      }
      rows.add(row);
    }
    return _OcrSubmission(
      batchId: res.batchId,
      batchName: batchName,
      rows: rows,
      totalUploaded: res.totalUploaded,
      totalSkipped: res.totalSkipped,
      errorCount: res.errors.length,
      mappingProblem: mappable
          ? ''
          : 'The batch was created with ${res.successfulUsers.length} '
                'holder(s), but the results couldn’t be matched to your '
                'rows, so your reviewed values were not applied. Open the '
                'batch to review each holder.',
    );
  }

  /// Applies each created row's values (PATCH), photo and extra documents.
  /// Steps already done are skipped, so this is safe to call again.
  Future<void> _processSubmission({Set<String>? onlyRows}) async {
    final _OcrSubmission? sub = _submission;
    if (sub == null || sub.mappingProblem.isNotEmpty) return;
    if (_isProcessingSubmission) return;
    final VerificationRepository repo = ref.read(
      verificationRepositoryProvider,
    );
    final List<_OcrRowSubmission> todo = <_OcrRowSubmission>[
      for (final _OcrRowSubmission row in sub.rows)
        if (row.created &&
            !row.done &&
            (onlyRows == null || onlyRows.contains(row.rowId)))
          row,
    ];
    if (todo.isEmpty) return;
    if (mounted) {
      setState(() {
        _isProcessingSubmission = true;
        _submitTotal = todo.length;
        _submitDone = 0;
      });
    }
    try {
      // Independent holders: a few in flight at once keeps hundreds of
      // PATCH + photo calls quick without hammering the API.
      await _runPool(todo.length, _submitConcurrency, (int i) async {
        final _OcrRowSubmission row = todo[i];
        if (mounted) setState(() => _busySubmissionRows.add(row.rowId));
        await _processRow(repo, row);
        if (mounted) {
          setState(() {
            _busySubmissionRows.remove(row.rowId);
            _submitDone++;
          });
        }
      });
      await _persistSubmission();
    } finally {
      if (mounted) {
        setState(() {
          _isProcessingSubmission = false;
          _busySubmissionRows.clear();
        });
      }
    }
  }

  Future<void> _processRow(
    VerificationRepository repo,
    _OcrRowSubmission row,
  ) async {
    if (!row.reviewed) {
      final Map<String, dynamic> v = row.values;
      String? text(String key) {
        final String value = (v[key] ?? '').toString().trim();
        return value.isEmpty ? null : value;
      }

      try {
        await repo.updateBatchUser(
          userId: row.holderId,
          fullName: text('full_name'),
          dob: _apiDob(text('dob') ?? ''),
          email: text('email'),
          phoneNumber: text('phone_number') == null
              ? null
              : normalizeHolderPhone(text('phone_number')!),
          gender: text('gender'),
          nationality: text('nationality'),
          aadharNumber: text('aadhar_number'),
          panNumber: text('pan_number'),
          addressLine1: text('address_line1'),
          addressLine2: text('address_line2'),
          addressLine3: text('address_line3'),
          pincode: text('pincode'),
          state: text('state'),
          country: text('country'),
          customFields: row.customFields,
          markReviewed: true,
        );
        row
          ..reviewed = true
          ..reviewError = '';
      } catch (e) {
        row.reviewError = _friendlyError(e);
      }
      await _persistSubmission();
    }
    final PickedFile? photo = row.photo;
    if (row.photoPending && photo != null) {
      try {
        final OcrPhotoUploadResponse res = await repo.uploadOcrPhoto(
          batchUserId: row.holderId,
          fileBytes: photo.bytes,
          fileName: photo.name,
        );
        row
          ..photoUploaded = true
          ..photoError = ''
          ..photoUrl = res.photoUrl
          ..photoVersion = res.version;
      } catch (e) {
        row.photoError = _friendlyError(e);
      }
      await _persistSubmission();
    }
    if (row.extrasPending &&
        row.extraDocuments.length >= row.extraDocumentsTotal) {
      row.extraDocumentsError = '';
      while (row.extraDocumentsUploaded < row.extraDocumentsTotal) {
        final PickedFile doc = row.extraDocuments[row.extraDocumentsUploaded];
        try {
          await repo.uploadHumanDocument(
            userId: row.holderId,
            documentLabel: 'document',
            fileBytes: doc.bytes,
            fileName: doc.name,
          );
          row.extraDocumentsUploaded++;
        } catch (e) {
          row.extraDocumentsError = _friendlyError(e);
          break;
        } finally {
          await _persistSubmission();
        }
      }
    }
  }

  void _showSubmissionStep({required bool fromCosting}) {
    if (!mounted) return;
    if (fromCosting && GoRouter.of(context).canPop()) context.pop();
    setState(() => _step = 3);
  }

  /// Everything saved → straight to the success page; otherwise stay on the
  /// status step so skipped / failed rows can be handled.
  Future<void> _completeSubmissionFlow() async {
    final _OcrSubmission? sub = _submission;
    if (sub == null || !mounted) return;
    if (sub.allSaved) await _finishSubmission(confirm: false);
  }

  Future<void> _retrySubmissionRows(Set<String> rowIds) async {
    final _OcrSubmission? sub = _submission;
    if (sub == null) return;
    for (final _OcrRowSubmission row in sub.rows) {
      if (!rowIds.contains(row.rowId)) continue;
      row
        ..reviewError = ''
        ..photoError = ''
        ..extraDocumentsError = '';
    }
    await _processSubmission(onlyRows: rowIds);
    if (!mounted) return;
    final int left = sub.failedCount;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          left == 0
              ? 'All holders saved.'
              : '$left holder${left == 1 ? '' : 's'} still need attention.',
        ),
      ),
    );
  }

  /// After the batch exists a photo is replaced by uploading again for the
  /// same holder; the backend keeps the old one as a previous version.
  Future<void> _replaceSubmittedPhoto(_OcrRowSubmission row) async {
    if (!row.created || _busySubmissionRows.contains(row.rowId)) return;
    final PickedFile? picked = await _pickImageOnly();
    if (picked == null || !mounted) return;
    setState(() {
      row
        ..photo = picked
        ..photoWanted = true
        ..photoUploaded = false
        ..photoError = '';
      _busySubmissionRows.add(row.rowId);
    });
    try {
      final OcrPhotoUploadResponse res = await ref
          .read(verificationRepositoryProvider)
          .uploadOcrPhoto(
            batchUserId: row.holderId,
            fileBytes: picked.bytes,
            fileName: picked.name,
          );
      row
        ..photoUploaded = true
        ..photoUrl = res.photoUrl
        ..photoVersion = res.version;
    } catch (e) {
      row.photoError = _friendlyError(e);
    }
    await _persistSubmission();
    if (mounted) setState(() => _busySubmissionRows.remove(row.rowId));
  }

  Future<void> _finishSubmission({bool confirm = true}) async {
    final _OcrSubmission? sub = _submission;
    if (sub == null) return;
    if (confirm && sub.failedCount > 0) {
      final bool? leave = await showDialog<bool>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: const Text('Some holders need attention'),
          content: Text(
            '${sub.failedCount} holder${sub.failedCount == 1 ? '' : 's'} '
            'in this batch still ${sub.failedCount == 1 ? 'has' : 'have'} '
            'unsaved details or photos. You can retry now, or fix them later '
            'from the batch.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Stay'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Go to batch'),
            ),
          ],
        ),
      );
      if (leave != true || !mounted) return;
    }
    await ref
        .read(batchNameStoreProvider.notifier)
        .setBatchName(sub.batchId, sub.batchName);
    // Keep the record only while a created holder still has unsaved work,
    // so the flow can offer to resume it.
    if (sub.failedCount == 0) await _clearPersistedSubmission(sub.batchName);
    if (!mounted) return;
    context.push(
      Uri(
        path: AppRouter.batchCreatedSuccessPath,
        queryParameters: <String, String>{
          'batch_id': sub.batchId,
          'total_uploaded': sub.createdRows.length.toString(),
          'total_skipped': sub.notCreatedRows.length.toString(),
          'errors': sub.errorCount.toString(),
          'batch': sub.batchName,
        },
      ).toString(),
    );
  }

  String _friendlyError(Object e) {
    final Object? apiError = e is DioException ? e.error : e;
    if (apiError is ApiException) return apiError.message;
    if (e is DioException) {
      final dynamic data = e.response?.data;
      if (data is String && data.trim().isNotEmpty) return data.trim();
      if (data is Map && data['message'] is String) {
        final String m = (data['message'] as String).trim();
        if (m.isNotEmpty) return m;
      }
      if (e.response?.statusCode == 404) {
        return 'User not found. Please re-upload the documents.';
      }
      if (e.response?.statusCode == 403) {
        return 'You don\u2019t have access to this batch.';
      }
      if (e.message?.trim().isNotEmpty == true) return e.message!.trim();
      return 'Something went wrong. Please try again.';
    }
    return 'Something went wrong. Please try again.';
  }

  static String _prettyIndustry(String raw) {
    final String v = raw.trim();
    if (v.isEmpty) return 'Real Estate';
    final List<String> parts = v
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .split(' ')
        .where((String p) => p.trim().isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'Real Estate';
    return parts
        .map(
          (String token) => token.isEmpty
              ? token
              : '${token[0].toUpperCase()}${token.substring(1).toLowerCase()}',
        )
        .join(' ');
  }

  // ----------------------------------------------------------------- ui ---

  /// Dark-background mode toggle for the page header.
  Widget _modeIconToggleLight({bool compact = false}) {
    final double optionWidth = compact ? 44 : 82;
    const double optionHeight = 34;
    const double padding = 3;
    final bool disabled = _isAddingDocs || _isUploadingDocs;
    final bool isSingle = _docMode == _OcrFlowMode.single;

    Widget opt(_OcrFlowMode m, IconData icon, String label) {
      final bool selected = _docMode == m;
      return Tooltip(
        message: label,
        child: InkWell(
          onTap: disabled ? null : () => setState(() => _docMode = m),
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            width: optionWidth,
            height: optionHeight,
            child: Center(
              child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                style: AppTypography.caption.copyWith(
                  color: selected
                      ? AppColors.brandBlue
                      : Colors.white.withAlpha(disabled ? 95 : 175),
                  fontWeight: FontWeight.w800,
                  fontSize: 11,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(
                      icon,
                      size: 15,
                      color: selected
                          ? AppColors.brandBlue
                          : Colors.white.withAlpha(disabled ? 95 : 175),
                    ),
                    if (!compact) ...<Widget>[
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: disabled ? 0.65 : 1,
      child: Container(
        width: optionWidth * 2 + padding * 2 + 2,
        height: optionHeight + padding * 2 + 2,
        padding: const EdgeInsets.all(padding),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(25),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withAlpha(70)),
        ),
        child: Stack(
          children: <Widget>[
            AnimatedAlign(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutBack,
              alignment: isSingle
                  ? Alignment.centerLeft
                  : Alignment.centerRight,
              child: Container(
                width: optionWidth,
                height: optionHeight,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withAlpha(18),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                opt(_OcrFlowMode.single, Icons.person_rounded, 'Single'),
                opt(_OcrFlowMode.bulk, Icons.groups_2_rounded, 'Bulk'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Loads the schema list so schema columns appear once it arrives.
    ref.watch(
      schemaConfigsProvider(
        SchemaConfigSelector.providerKey(ref, 'human', watch: true),
      ),
    );
    final bool keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      backgroundColor: AppColors.brandBlue,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            // The table benefits from every pixel; other steps keep a
            // phone-width column on tablets.
            final double maxWidth =
                _step == 1 && _reviewMode == _OcrReviewMode.table ? 960 : 520;
            final double contentWidth = constraints.maxWidth < maxWidth
                ? constraints.maxWidth
                : maxWidth;
            final double scale = (constraints.maxWidth / _referenceWidth).clamp(
              0.8,
              1.0,
            );
            double s(double v) => v * scale;
            // Short screens (or an open keyboard) get a condensed chrome so
            // the working area keeps most of the height.
            final bool compact = constraints.maxHeight < 680 || keyboardOpen;
            final bool narrow = constraints.maxWidth < 360;
            return Center(
              child: SizedBox(
                width: contentWidth,
                height: constraints.maxHeight,
                child: Column(
                  children: <Widget>[
                    _topBar(s, narrow: narrow),
                    SizedBox(height: compact ? s(10) : s(16)),
                    Expanded(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: _panelBg,
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(s(20)),
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(s(20)),
                          ),
                          child: Column(
                            children: <Widget>[
                              _stepHeader(s, compact: compact),
                              Expanded(child: _stepBody(s, narrow: narrow)),
                              // While typing on the review step the footer
                              // would only steal height from the field.
                              if (!(keyboardOpen && _step == 1)) _footer(s),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _topBar(double Function(double v) s, {required bool narrow}) {
    return Padding(
      padding: EdgeInsets.fromLTRB(s(12), s(8), s(16), 0),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: 'Back',
            onPressed: () {
              final GoRouter router = GoRouter.of(context);
              if (router.canPop()) {
                context.pop();
              } else {
                context.go(AppRouter.dashboardPath);
              }
            },
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              color: Colors.white,
              size: 20,
            ),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Text(
              'Document Flow',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: narrow ? 17 : 20,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
          if (_step == 0) _modeIconToggleLight(compact: narrow),
        ],
      ),
    );
  }

  static const List<String> _stepTitles = <String>[
    'Add documents',
    'Review OCR data',
    'Add photos',
    'Submission status',
  ];

  /// Pinned (non-scrolling) step label, progress and title with the step's
  /// header action — the review issues indicator lives here.
  Widget _stepHeader(double Function(double v) s, {required bool compact}) {
    final bool busy = _isAddingDocs || _isUploadingDocs;
    Widget? action;
    if (_step == 0) {
      action = _headerIconButton(
        tooltip: 'Add person',
        icon: Icons.person_add_alt_1_rounded,
        color: AppColors.brandBlue,
        background: AppColors.blueTint,
        onTap: busy ? null : _addManualUser,
      );
    } else if (_step == 1 && _reviewUsers.isNotEmpty) {
      action = _issuesIndicator();
    }
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        s(16),
        compact ? s(12) : s(20),
        s(12),
        compact ? s(10) : s(14),
      ),
      decoration: const BoxDecoration(
        color: _panelBg,
        border: Border(bottom: BorderSide(color: AppColors.divider)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (!compact) ...<Widget>[
            Row(
              children: <Widget>[
                Text(
                  _step == 3 ? 'BATCH CREATED' : 'STEP ${_step + 1} OF 3',
                  style: AppTypography.label.copyWith(
                    color: AppColors.textTertiary,
                  ),
                ),
                const Spacer(),
                if (_step == 2 && _serverUsers.isNotEmpty)
                  Text(
                    '$_uploadedPhotoCount/${_serverUsers.length} done',
                    style: AppTypography.caption.copyWith(
                      color: AppColors.brandBlue,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
              ],
            ),
            SizedBox(height: s(8)),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                minHeight: s(4),
                value: _step >= 2 ? 1 : (_step + 1) / 3,
                backgroundColor: AppColors.divider,
                color: AppColors.brandBlue,
              ),
            ),
            SizedBox(height: s(12)),
          ],
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      _stepTitles[_step],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          (compact
                                  ? AppTypography.heading2
                                  : AppTypography.heading1)
                              .copyWith(color: AppColors.textPrimary),
                    ),
                    if (_stepSubtitle() case final String sub)
                      Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.caption.copyWith(
                          color: AppColors.textTertiary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
              ?action,
            ],
          ),
        ],
      ),
    );
  }

  String? _stepSubtitle() {
    switch (_step) {
      case 0:
        final int people = _parsedUsers.length;
        final int docs = _documentsByUser.values.fold<int>(
          0,
          (int sum, List<_OcrDocDraft> d) => sum + d.length,
        );
        return '$people ${people == 1 ? 'person' : 'people'} · '
            '$docs document${docs == 1 ? '' : 's'}';
      case 1:
        final int n = _reviewUsers.length;
        return '$n holder${n == 1 ? '' : 's'} · nothing is created until '
            'costing is approved';
      case 3:
        return _submission?.batchName;
      default:
        return null;
    }
  }

  Widget _headerIconButton({
    required String tooltip,
    required IconData icon,
    required Color color,
    required Color background,
    required VoidCallback? onTap,
    String? badge,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 48,
          height: 48,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: background,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: color.withAlpha(70)),
                ),
                alignment: Alignment.center,
                child: Icon(
                  icon,
                  size: 21,
                  color: onTap == null ? color.withAlpha(110) : color,
                ),
              ),
              if (badge != null)
                Positioned(
                  top: 0,
                  right: 0,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 18),
                    height: 18,
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    decoration: BoxDecoration(
                      color: AppColors.danger,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      badge,
                      style: AppTypography.caption.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 10,
                        height: 1,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Red "i" with a count while rows have problems; green check when all
  /// rows are valid. Tapping opens the issue list.
  Widget _issuesIndicator() {
    final int count = _reviewIssues().length;
    if (count == 0) {
      return _headerIconButton(
        tooltip: 'All holders are ready',
        icon: Icons.check_circle_rounded,
        color: AppColors.success,
        background: AppColors.successBg,
        onTap: () => ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('All holders are ready.'))),
      );
    }
    return _headerIconButton(
      tooltip: '$count issue${count == 1 ? '' : 's'} to fix',
      icon: Icons.info_rounded,
      color: AppColors.danger,
      background: AppColors.dangerBg,
      badge: count > 99 ? '99+' : '$count',
      onTap: _showIssuesSheet,
    );
  }

  Future<void> _showIssuesSheet() async {
    final List<_OcrIssue> issues = _reviewIssues();
    if (issues.isEmpty) return;
    final int rows = _issueCountByRow().length;
    final _OcrIssue? picked = await showModalBottomSheet<_OcrIssue>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: issues.length > 6 ? 0.6 : 0.42,
        minChildSize: 0.3,
        maxChildSize: 0.92,
        builder: (BuildContext context, ScrollController controller) => Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: Column(
            children: <Widget>[
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.divider,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: AppColors.dangerBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.info_rounded,
                        color: AppColors.danger,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '${issues.length} issue${issues.length == 1 ? '' : 's'} '
                            'in $rows row${rows == 1 ? '' : 's'}',
                            style: AppTypography.heading2.copyWith(
                              color: AppColors.textPrimary,
                            ),
                          ),
                          Text(
                            'Fix these to continue. Tap one to jump to it.',
                            style: AppTypography.caption.copyWith(
                              color: AppColors.textTertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: AppColors.divider),
              Expanded(
                child: ListView.builder(
                  controller: controller,
                  padding: const EdgeInsets.only(bottom: 16),
                  itemCount: issues.length,
                  itemBuilder: (BuildContext context, int i) => _issueTile(
                    issues[i],
                    onTap: () => Navigator.of(context).pop(issues[i]),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null && mounted) await _revealIssue(picked);
  }

  Widget _issueTile(_OcrIssue issue, {required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 11, 12, 11),
        decoration: const BoxDecoration(
          border: Border(
            bottom: BorderSide(color: AppColors.divider, width: 0.6),
          ),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.blueTint,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                '${issue.row + 1}',
                style: AppTypography.caption.copyWith(
                  color: AppColors.brandBlue,
                  fontWeight: FontWeight.w900,
                  fontSize: 11,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: <InlineSpan>[
                    TextSpan(
                      text: 'Row ${issue.row + 1} · ${issue.holder} · ',
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                    TextSpan(
                      text: issue.label,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    TextSpan(
                      text: ': ${issue.message}',
                      style: const TextStyle(color: AppColors.danger),
                    ),
                  ],
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.caption.copyWith(fontSize: 12.5),
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppColors.textTertiary,
            ),
          ],
        ),
      ),
    );
  }

  /// Each step owns exactly one scroll area that fills the space between
  /// the pinned header and footer — no nested page/inner scrolling.
  Widget _stepBody(double Function(double v) s, {required bool narrow}) {
    final EdgeInsets pad = EdgeInsets.fromLTRB(s(16), s(14), s(16), s(16));
    switch (_step) {
      case 0:
        return _docsSection(s, pad);
      case 1:
        return Padding(
          padding: EdgeInsets.fromLTRB(s(16), s(12), s(16), s(8)),
          child: _reviewSection(narrow: narrow),
        );
      case 3:
        return _submission == null
            ? const SizedBox.shrink()
            : _submissionSection(pad);
      default:
        return SingleChildScrollView(padding: pad, child: _photosSection());
    }
  }

  Widget _footer(double Function(double v) s) {
    final bool busy = _isAddingDocs || _isUploadingDocs || _isSavingReview;
    if (_step == 0) {
      return Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.divider)),
        ),
        padding: EdgeInsets.fromLTRB(s(16), s(12), s(16), s(12)),
        child: SafeArea(
          top: false,
          child: TMZButton(
            label: _isUploadingDocs ? 'Uploading…' : 'Continue',
            icon: Icons.arrow_forward_rounded,
            isLoading: _isUploadingDocs,
            onPressed: busy ? null : _continueFromDocs,
          ),
        ),
      );
    }
    if (_step == 1) {
      final int issueCount = _reviewIssues().length;
      final bool blocked =
          issueCount > 0 || _reextractingRows.isNotEmpty || _isUploadingDocs;
      return _footerBar(
        s,
        backLabel: 'Back',
        onBack: _isSavingReview
            ? null
            : () {
                FocusScope.of(context).unfocus();
                _syncReviewToDraft();
                setState(() => _step = 0);
              },
        primary: TMZButton(
          label: _isSavingReview
              ? 'Saving…'
              : issueCount > 0
              ? 'Fix $issueCount issue${issueCount == 1 ? '' : 's'}'
              : _reextractingRows.isNotEmpty
              ? 'Reading document…'
              : _isOcrReview
              ? 'Continue to costing'
              : 'Create batch',
          icon: issueCount > 0
              ? Icons.error_outline_rounded
              : Icons.arrow_forward_rounded,
          isLoading: _isSavingReview,
          onPressed: (_isSavingReview || blocked) ? null : _confirmReview,
        ),
      );
    }
    if (_step == 3) {
      final _OcrSubmission? sub = _submission;
      final List<String> retryable = sub == null
          ? const <String>[]
          : <String>[
              for (final _OcrRowSubmission row in sub.rows)
                if (!row.done && _canRetryRow(row)) row.rowId,
            ];
      final bool working = _isProcessingSubmission;
      return Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.divider)),
        ),
        padding: EdgeInsets.fromLTRB(s(16), s(12), s(16), s(12)),
        child: SafeArea(
          top: false,
          child: retryable.isEmpty
              ? TMZButton(
                  label: 'View batch',
                  icon: Icons.arrow_forward_rounded,
                  onPressed: working ? null : () => _finishSubmission(),
                )
              : Row(
                  children: <Widget>[
                    Expanded(
                      child: TMZButton(
                        label: 'Go to batch',
                        variant: TMZButtonVariant.secondary,
                        showShadow: false,
                        onPressed: working ? null : () => _finishSubmission(),
                      ),
                    ),
                    SizedBox(width: s(10)),
                    Expanded(
                      flex: 2,
                      child: TMZButton(
                        label: working
                            ? 'Retrying…'
                            : 'Retry ${retryable.length} '
                                  'holder${retryable.length == 1 ? '' : 's'}',
                        icon: Icons.refresh_rounded,
                        isLoading: working,
                        onPressed: working
                            ? null
                            : () => _retrySubmissionRows(retryable.toSet()),
                      ),
                    ),
                  ],
                ),
        ),
      );
    }
    final bool hasResult = _uploadedPhotoCount > 0 || _failedPhotoCount > 0;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.divider)),
      ),
      padding: EdgeInsets.fromLTRB(s(16), s(12), s(16), s(12)),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TMZButton(
              label: _isUploadingPhotos
                  ? 'Uploading…'
                  : hasResult
                  ? 'Continue • $_uploadedPhotoCount uploaded'
                  : _readyPhotoCount == 0
                  ? 'Skip photos'
                  : 'Upload ($_readyPhotoCount)',
              icon: hasResult
                  ? Icons.arrow_forward_rounded
                  : _readyPhotoCount == 0
                  ? Icons.skip_next_rounded
                  : Icons.cloud_upload_rounded,
              isLoading: _isUploadingPhotos,
              onPressed: _isUploadingPhotos
                  ? null
                  : hasResult
                  ? _finishToCosting
                  : _readyPhotoCount == 0
                  ? _finishToCosting
                  : _uploadPhotos,
            ),
            SizedBox(height: s(6)),
            Center(
              child: Text(
                hasResult
                    ? (_failedPhotoCount > 0
                          ? '($_failedPhotoCount failed — you can retry after continue)'
                          : '(photos saved — continue to costing)')
                    : '(photos are optional)',
                textAlign: TextAlign.center,
                style: AppTypography.caption.copyWith(
                  color: AppColors.textTertiary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _footerBar(
    double Function(double v) s, {
    required String backLabel,
    required VoidCallback? onBack,
    required TMZButton primary,
  }) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.divider)),
      ),
      padding: EdgeInsets.fromLTRB(s(16), s(12), s(16), s(12)),
      child: SafeArea(
        top: false,
        child: Row(
          children: <Widget>[
            Expanded(
              child: TMZButton(
                label: backLabel,
                icon: Icons.arrow_back_rounded,
                variant: TMZButtonVariant.secondary,
                onPressed: onBack,
                showShadow: false,
              ),
            ),
            SizedBox(width: s(10)),
            Expanded(flex: 2, child: primary),
          ],
        ),
      ),
    );
  }

  Widget _sectionBanner({
    required IconData icon,
    required Color color,
    required Color bg,
    required String title,
    required List<String> lines,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withAlpha(70)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: AppTypography.caption.copyWith(
                    color: color,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          for (final String line in lines.take(4))
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                line,
                style: AppTypography.caption.copyWith(color: color),
              ),
            ),
          if (lines.length > 4)
            Text(
              '+${lines.length - 4} more',
              style: AppTypography.caption.copyWith(color: color),
            ),
        ],
      ),
    );
  }

  // ------------------------------------------------------- step 0 docs ---

  bool get _hasImageDocs => _documentsByUser.values.any(
    (List<_OcrDocDraft> docs) =>
        docs.any((_OcrDocDraft d) => _isUploadableImage(d.file)),
  );

  Widget _documentActions(bool busy) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Row(
        children: <Widget>[
          Expanded(
            child: TMZButton(
              label: _isAddingDocs ? 'Reading…' : 'Add documents',
              icon: Icons.attach_file_rounded,
              variant: TMZButtonVariant.secondary,
              isLoading: _isAddingDocs,
              onPressed: busy ? null : _addDocuments,
              showShadow: false,
            ),
          ),
          if (_hasImageDocs) ...<Widget>[
            const SizedBox(width: 10),
            Expanded(
              child: TMZButton(
                label: 'People details',
                icon: Icons.groups_2_rounded,
                variant: TMZButtonVariant.secondary,
                onPressed: busy ? null : _editDocumentAssignments,
                showShadow: false,
              ),
            ),
          ],
        ],
      ),
      if (_ocrTotal > 0 && _isAddingDocs) ...<Widget>[
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.blueTint,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.brandBlue.withAlpha(40)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Reading documents · $_ocrDone of $_ocrTotal',
                      style: AppTypography.caption.copyWith(
                        color: AppColors.brandBlue,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  minHeight: 4,
                  value: _ocrTotal == 0 ? null : _ocrDone / _ocrTotal,
                  backgroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ],
    ],
  );

  /// Lazy list: only the visible people (and their thumbnails) are built,
  /// so hundreds of documents stay smooth.
  Widget _docsSection(double Function(double v) s, EdgeInsets pad) {
    final bool busy = _isAddingDocs || _isUploadingDocs;
    return CustomScrollView(
      slivers: <Widget>[
        SliverPadding(
          padding: EdgeInsets.fromLTRB(pad.left, pad.top, pad.right, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (_resumable != null) _resumeBanner(),
                _documentActions(busy),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(pad.left, 0, pad.right, pad.bottom),
          sliver: SliverList.separated(
            itemCount: _parsedUsers.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (BuildContext context, int i) => _personCard(i, busy),
          ),
        ),
      ],
    );
  }

  Widget _personCard(int i, bool busy) {
    final bool selected = i == _selectedUserIndex;
    final List<_OcrDocDraft> userDocs = _docsForUser(i);
    final int docCount = userDocs.length;
    final bool reading = _readingUsers.contains(i);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: busy ? null : () => setState(() => _selectedUserIndex = i),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? AppColors.brandBlue : AppColors.divider,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: selected
                          ? AppColors.brandBlue
                          : AppColors.blueTint,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${i + 1}',
                      style: AppTypography.heading2.copyWith(
                        color: selected ? Colors.white : AppColors.brandBlue,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          _displayUserLabel(_parsedUsers[i], i),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.body2.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          reading
                              ? 'Reading document…'
                              : docCount == 0
                              ? (selected
                                    ? 'Selected · add a document'
                                    : 'No document yet')
                              : '$docCount document${docCount == 1 ? '' : 's'}',
                          style: AppTypography.caption.copyWith(
                            color: reading
                                ? AppColors.brandBlue
                                : AppColors.textTertiary,
                            fontWeight: reading
                                ? FontWeight.w700
                                : FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (reading)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else if (_parsedUsers.length > 1)
                    IconButton(
                      onPressed: busy ? null : () => _removeUserAt(i),
                      icon: const Icon(Icons.delete_outline_rounded, size: 19),
                      color: AppColors.textSecondary,
                      tooltip: 'Remove person',
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
              for (int di = 0; di < userDocs.length; di++) ...<Widget>[
                const SizedBox(height: 10),
                _ocrDocumentRow(
                  draft: userDocs[di],
                  busy: busy,
                  onView: () => _showDraftImage(userDocs[di]),
                  onReplace: () => _replaceDraftDocument(i, di),
                  onRemove: () => setState(() {
                    _documentAssignments.clear();
                    final List<_OcrDocDraft>? docs = _documentsByUser[i];
                    docs?.removeAt(di);
                    if (docs != null && docs.isEmpty) {
                      _documentsByUser.remove(i);
                    }
                  }),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Compact document row: small decoded thumbnail (never the full-size
  /// image) plus View / Replace / Remove.
  Widget _ocrDocumentRow({
    required _OcrDocDraft draft,
    required bool busy,
    required VoidCallback onView,
    required VoidCallback onReplace,
    required VoidCallback onRemove,
  }) {
    final bool image = _isDocImage(draft.file.name);
    final String ext = draft.file.extension.trim().isNotEmpty
        ? draft.file.extension.trim().toUpperCase()
        : 'FILE';
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
      decoration: BoxDecoration(
        color: AppColors.offWhite,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          InkWell(
            onTap: image ? onView : null,
            borderRadius: BorderRadius.circular(8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 56,
                height: 42,
                color: Colors.white,
                child: image
                    ? Image.memory(
                        draft.file.bytes,
                        fit: BoxFit.cover,
                        cacheWidth: 168,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => const Icon(
                          Icons.broken_image_outlined,
                          size: 18,
                          color: AppColors.textTertiary,
                        ),
                      )
                    : const Icon(
                        Icons.description_rounded,
                        size: 20,
                        color: AppColors.textTertiary,
                      ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  draft.file.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  image ? '$ext · read by OCR' : '$ext · supporting file',
                  style: AppTypography.caption.copyWith(
                    color: AppColors.textTertiary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          if (image)
            IconButton(
              tooltip: 'View',
              visualDensity: VisualDensity.compact,
              onPressed: onView,
              icon: const Icon(Icons.zoom_in_rounded, size: 19),
              color: AppColors.brandBlue,
            ),
          IconButton(
            tooltip: 'Replace',
            visualDensity: VisualDensity.compact,
            onPressed: busy ? null : onReplace,
            icon: const Icon(Icons.swap_horiz_rounded, size: 19),
            color: AppColors.brandBlue,
          ),
          IconButton(
            tooltip: 'Remove',
            visualDensity: VisualDensity.compact,
            onPressed: busy ? null : onRemove,
            icon: const Icon(Icons.close_rounded, size: 19),
            color: AppColors.danger,
          ),
        ],
      ),
    );
  }

  /// Step-0 Replace: swaps the file on the same person, reads it again and
  /// asks before overwriting values that were edited after OCR.
  Future<void> _replaceDraftDocument(int userIndex, int documentIndex) async {
    final List<_OcrDocDraft>? docs = _documentsByUser[userIndex];
    if (docs == null || documentIndex >= docs.length) return;
    final PickedFile? replacement = await _pickImageOnly();
    if (!mounted || replacement == null) return;
    final _OcrDocDraft draft = _OcrDocDraft(
      label: docs[documentIndex].label,
      file: replacement,
    );
    setState(() {
      docs[documentIndex] = draft;
      _isAddingDocs = true;
    });
    final Map<String, dynamic>? ocr = await _extractOcrForDocs(<_OcrDocDraft>[
      draft,
    ]);
    if (!mounted) return;
    setState(() => _isAddingDocs = false);
    if (ocr == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Document replaced, but it couldn\u2019t be read. The current '
            'values were kept.',
          ),
        ),
      );
      return;
    }
    final Map<String, dynamic> current = _normalizeDraftValues(
      _parsedUsers[userIndex],
    );
    final Map<String, String> incoming = _draftSnapshot(
      _normalizeDraftValues(ocr),
    )..removeWhere((String _, String v) => v.isEmpty);
    final Map<String, String> baseline =
        _ocrBaselineByUser[userIndex] ?? const <String, String>{};
    final List<String> edited = <String>[
      for (final String key in incoming.keys)
        if ((current[key] ?? '').toString().trim().isNotEmpty &&
            (current[key] ?? '').toString().trim() != (baseline[key] ?? '') &&
            (current[key] ?? '').toString().trim() != incoming[key])
          key,
    ];
    bool overwriteEdited = false;
    if (edited.isNotEmpty) {
      final bool? choice = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: const Text('Use values from the new document?'),
          content: Text(
            'You edited ${edited.map((String k) => k.replaceAll('_', ' ')).join(', ')} '
            'for ${_displayUserLabel(_parsedUsers[userIndex], userIndex)}. '
            'The new document reads different values. Other fields are '
            'updated either way.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Keep my edits'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Use new values'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      overwriteEdited = choice == true;
    }
    setState(() {
      final Map<String, dynamic> merged = Map<String, dynamic>.from(
        _parsedUsers[userIndex],
      );
      for (final MapEntry<String, String> entry in incoming.entries) {
        if (edited.contains(entry.key) && !overwriteEdited) continue;
        merged[entry.key] = entry.value;
      }
      _parsedUsers[userIndex] = merged;
      _ocrBaselineByUser[userIndex] = <String, String>{
        ...baseline,
        ...incoming,
      };
    });
  }

  void _showDraftImage(_OcrDocDraft draft) {
    if (!_isDocImage(draft.file.name)) return;
    showOcrImageViewer(
      context,
      bytes: draft.file.bytes,
      title: draft.file.name,
    );
  }

  bool _isDocImage(String fileName) {
    final String safe = fileName.toLowerCase();
    if (!safe.contains('.')) return false;
    return <String>{
      'jpg',
      'jpeg',
      'png',
      'webp',
      'gif',
    }.contains(safe.split('.').last);
  }

  // ----------------------------------------------------- step 1 review ---

  InputDecoration _reviewDecoration(
    String label, {
    required bool required,
    String? error,
    String? hint,
    Widget? suffix,
  }) {
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecoration(
      label: requiredFieldLabel(label, required: required),
      hintText: hint,
      errorText: error,
      errorMaxLines: 2,
      isDense: true,
      filled: true,
      fillColor: error != null ? const Color(0xFFFFF7F7) : Colors.white,
      suffixIcon: suffix,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: border(AppColors.border),
      enabledBorder: border(AppColors.border),
      focusedBorder: border(AppColors.brandBlue, 1.5),
      errorBorder: border(AppColors.danger),
      focusedErrorBorder: border(AppColors.danger, 1.5),
    );
  }

  /// Free-text form field bound to the shared draft.
  Widget _rfield(
    int row,
    String key,
    String label,
    Map<String, String> issues, {
    bool required = false,
    TextInputType? keyboardType,
  }) {
    return TextFormField(
      controller: _controllerFor(row, key),
      keyboardType: keyboardType,
      textCapitalization: keyboardType == null
          ? TextCapitalization.words
          : TextCapitalization.none,
      decoration: _reviewDecoration(
        label,
        required: required,
        error: issues['${_rowIds[row]}:$key'],
      ),
      onChanged: (String value) => _setReviewValue(row, key, value),
    );
  }

  /// Tap-to-pick form field (date / gender / nationality) using the same
  /// editors as the table.
  Widget _rpicker(int row, OcrReviewColumn column, Map<String, String> issues) {
    final String value = _controllerText(
      column.key,
      _reviewUsers[row][column.key],
    ).trim();
    final IconData icon = column.kind == OcrColumnKind.date
        ? Icons.calendar_today_rounded
        : Icons.expand_more_rounded;
    return InkWell(
      onTap: () => _editReviewCell(row, column),
      borderRadius: BorderRadius.circular(14),
      child: InputDecorator(
        isEmpty: value.isEmpty,
        decoration: _reviewDecoration(
          column.label,
          required: column.required,
          error: issues['${_rowIds[row]}:${column.key}'],
          hint: column.kind == OcrColumnKind.date ? 'DD/MM/YYYY' : 'Select',
          suffix: Icon(icon, size: 18, color: AppColors.textTertiary),
        ),
        child: Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.body2.copyWith(color: AppColors.textPrimary),
        ),
      ),
    );
  }

  Widget _reviewSection({required bool narrow}) {
    if (_reviewUsers.isEmpty) {
      return const Center(child: Text('No holders to review.'));
    }
    final Map<String, String> issueMap = _issueMap();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _reviewModeSwitch(),
        const SizedBox(height: 10),
        Expanded(
          child: _reviewMode == _OcrReviewMode.table
              ? _reviewTableView(issueMap)
              : _reviewFormPager(issueMap, narrow: narrow),
        ),
      ],
    );
  }

  Widget _reviewModeSwitch() {
    Widget option(_OcrReviewMode mode, IconData icon, String label) {
      final bool selected = _reviewMode == mode;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          child: InkWell(
            onTap: () {
              if (selected) return;
              FocusScope.of(context).unfocus();
              setState(() => _reviewMode = mode);
              if (mode == _OcrReviewMode.form) {
                // The pager is rebuilt; keep it on the holder last viewed.
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (_reviewPager.hasClients && _reviewUsers.isNotEmpty) {
                    _reviewPager.jumpToPage(
                      _reviewIndex.clamp(0, _reviewUsers.length - 1),
                    );
                  }
                });
              }
            },
            borderRadius: BorderRadius.circular(11),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(vertical: 9),
              decoration: BoxDecoration(
                color: selected ? Colors.white : Colors.transparent,
                borderRadius: BorderRadius.circular(11),
                boxShadow: selected
                    ? <BoxShadow>[
                        BoxShadow(
                          color: Colors.black.withAlpha(16),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : null,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(
                    icon,
                    size: 17,
                    color: selected
                        ? AppColors.brandBlue
                        : AppColors.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: AppTypography.caption.copyWith(
                      color: selected
                          ? AppColors.brandBlue
                          : AppColors.textSecondary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFE9EDF5),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: <Widget>[
          option(_OcrReviewMode.form, Icons.view_agenda_outlined, 'Form'),
          option(_OcrReviewMode.table, Icons.table_chart_outlined, 'Table'),
        ],
      ),
    );
  }

  /// Draft rows shown in the table after the search / issues-only filters.
  List<int> _visibleTableRows() {
    final String q = _tableQuery.trim().toLowerCase();
    final Map<String, int> counts = _issueCountByRow();
    return <int>[
      for (int r = 0; r < _reviewUsers.length && r < _rowIds.length; r++)
        if ((!_tableIssuesOnly || (counts[_rowIds[r]] ?? 0) > 0) &&
            (q.isEmpty ||
                _rowLabel(r).toLowerCase().contains(q) ||
                '${r + 1}' == q))
          r,
    ];
  }

  Widget _reviewTableView(Map<String, String> issueMap) {
    final List<OcrReviewColumn> columns = _tableColumns();
    final List<int> rows = _visibleTableRows();
    final int issueRows = _issueCountByRow().length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: SizedBox(
                height: 40,
                child: TextField(
                  controller: _tableSearch,
                  onChanged: (String v) => setState(() => _tableQuery = v),
                  textInputAction: TextInputAction.search,
                  style: AppTypography.body2,
                  decoration: InputDecoration(
                    hintText: 'Search holder or row',
                    prefixIcon: const Icon(Icons.search_rounded, size: 19),
                    suffixIcon: _tableQuery.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear',
                            icon: const Icon(Icons.close_rounded, size: 17),
                            onPressed: () => setState(() {
                              _tableSearch.clear();
                              _tableQuery = '';
                            }),
                          ),
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: AppColors.divider),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: AppColors.divider),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilterChip(
              label: Text('Issues $issueRows'),
              avatar: Icon(
                Icons.error_outline_rounded,
                size: 16,
                color: _tableIssuesOnly
                    ? AppColors.danger
                    : AppColors.textSecondary,
              ),
              showCheckmark: false,
              selected: _tableIssuesOnly,
              onSelected: issueRows == 0 && !_tableIssuesOnly
                  ? null
                  : (bool v) => setState(() => _tableIssuesOnly = v),
              selectedColor: AppColors.dangerBg,
              backgroundColor: Colors.white,
              side: BorderSide(
                color: _tableIssuesOnly
                    ? AppColors.danger.withAlpha(90)
                    : AppColors.divider,
              ),
              labelStyle: AppTypography.caption.copyWith(
                color: _tableIssuesOnly
                    ? AppColors.danger
                    : AppColors.textSecondary,
                fontWeight: FontWeight.w800,
              ),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    _tableIssuesOnly && _tableQuery.isEmpty
                        ? 'No rows with issues.'
                        : 'No holders match "$_tableQuery".',
                    style: AppTypography.body2.copyWith(
                      color: AppColors.textTertiary,
                    ),
                  ),
                )
              : LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints c) => Align(
                    alignment: Alignment.topCenter,
                    child: OcrReviewTable(
                      key: _tableKey,
                      rowIds: _rowIds,
                      rows: rows,
                      frozenColumn: _nameColumn,
                      columns: columns,
                      displayOf: (int row, String key) =>
                          _controllerText(key, _reviewUsers[row][key]),
                      issues: issueMap,
                      rowIssueCounts: _issueCountByRow(),
                      photoOf: (int row) => _photoForRow(row)?.bytes,
                      documentOf: (int row) => row < _rowUserIndex.length
                          ? _primaryImageDoc(_rowUserIndex[row])?.file.bytes
                          : null,
                      onEditCell: _editReviewCell,
                      onImageTap: _onReviewImageTap,
                      busyRowIds: _reextractingRows,
                      maxHeight: c.maxHeight,
                      frozenWidth: c.maxWidth < 360 ? 136 : 172,
                    ),
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            rows.length == _reviewUsers.length
                ? 'Tap a cell to edit · swipe sideways for more fields'
                : 'Showing ${rows.length} of ${_reviewUsers.length} holders',
            textAlign: TextAlign.center,
            style: AppTypography.caption.copyWith(
              color: AppColors.textTertiary,
              fontSize: 11,
            ),
          ),
        ),
      ],
    );
  }

  Widget _reviewFormPager(
    Map<String, String> issueMap, {
    required bool narrow,
  }) {
    final int count = _reviewUsers.length;
    final int current = _reviewIndex.clamp(0, count - 1);
    final int rowIssues = _issueCountByRow()[_rowIds[current]] ?? 0;
    return Column(
      children: <Widget>[
        Expanded(
          child: PageView.builder(
            controller: _reviewPager,
            itemCount: count,
            onPageChanged: (int v) {
              FocusScope.of(context).unfocus();
              setState(() => _reviewIndex = v);
            },
            itemBuilder: (BuildContext context, int row) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 12),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: _reviewCard(row, issueMap, narrow: narrow),
              ),
            ),
          ),
        ),
        if (count > 1)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: <Widget>[
                IconButton.outlined(
                  tooltip: 'Previous holder',
                  onPressed: current == 0
                      ? null
                      : () => _reviewPager.previousPage(
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeOutCubic,
                        ),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: InkWell(
                    onTap: _showHolderJumpSheet,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          if (rowIssues > 0) ...<Widget>[
                            const Icon(
                              Icons.circle,
                              size: 8,
                              color: AppColors.danger,
                            ),
                            const SizedBox(width: 6),
                          ],
                          Flexible(
                            child: Text(
                              'Holder ${current + 1} of $count',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.caption.copyWith(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.unfold_more_rounded,
                            size: 16,
                            color: AppColors.textTertiary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton.outlined(
                  tooltip: 'Next holder',
                  onPressed: current >= count - 1
                      ? null
                      : () => _reviewPager.nextPage(
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeOutCubic,
                        ),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// Searchable, virtualised holder list for jumping in large batches.
  Future<void> _showHolderJumpSheet() async {
    final Map<String, int> counts = _issueCountByRow();
    final int? row = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) => _HolderJumpSheet(
        labels: <String>[
          for (int r = 0; r < _reviewUsers.length; r++) _rowLabel(r),
        ],
        issueCounts: <int>[
          for (int r = 0; r < _rowIds.length; r++) counts[_rowIds[r]] ?? 0,
        ],
        current: _reviewIndex,
      ),
    );
    if (row == null || !mounted || !_reviewPager.hasClients) return;
    _reviewPager.jumpToPage(row);
  }

  Widget _formSectionTitle(String title) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 10),
    child: Text(
      title.toUpperCase(),
      style: AppTypography.label.copyWith(
        color: AppColors.textTertiary,
        letterSpacing: 0.8,
        fontSize: 10.5,
      ),
    ),
  );

  Widget _mediaTile({
    required String title,
    required String subtitle,
    required Uint8List? bytes,
    required IconData emptyIcon,
    required VoidCallback onTap,
    bool round = false,
    bool busy = false,
    bool expand = true,
  }) {
    final Widget tile = InkWell(
      onTap: busy ? null : onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppColors.offWhite,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.divider),
        ),
        child: Row(
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(round ? 24 : 10),
              child: Container(
                width: 48,
                height: 48,
                color: Colors.white,
                child: busy
                    ? const Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : bytes == null
                    ? Icon(emptyIcon, color: AppColors.textTertiary, size: 20)
                    : Image.memory(
                        bytes,
                        fit: BoxFit.cover,
                        cacheWidth: 144,
                        gaplessPlayback: true,
                      ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.caption.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.caption.copyWith(
                      color: AppColors.brandBlue,
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return expand ? Expanded(child: tile) : tile;
  }

  Widget _reviewCard(
    int row,
    Map<String, String> issueMap, {
    required bool narrow,
  }) {
    final String rowId = _rowIds[row];
    final int rowIssues = _issueCountByRow()[rowId] ?? 0;
    final List<OcrReviewColumn> columns = _tableColumns();
    OcrReviewColumn column(String key) =>
        columns.firstWhere((OcrReviewColumn c) => c.key == key);
    final List<SchemaLocalField> schemaFields = _schemaFields;
    final int user = row < _rowUserIndex.length ? _rowUserIndex[row] : -1;
    final PickedFile? photo = _photoForRow(row);
    final _OcrDocDraft? doc = user >= 0 ? _primaryImageDoc(user) : null;
    // Side by side on regular phones; stacked on narrow screens so labels
    // and values never truncate.
    Widget pair(Widget a, Widget b) => narrow
        ? Column(children: <Widget>[a, const SizedBox(height: 12), b])
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: a),
              const SizedBox(width: 10),
              Expanded(child: b),
            ],
          );
    const SizedBox gap = SizedBox(height: 12);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      decoration: BoxDecoration(
        color: AppColors.cardSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: rowIssues > 0
              ? AppColors.danger.withAlpha(60)
              : AppColors.divider,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withAlpha(10),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: rowIssues > 0
                      ? AppColors.dangerBg
                      : AppColors.blueTint,
                  borderRadius: BorderRadius.circular(11),
                ),
                alignment: Alignment.center,
                child: Text(
                  '${row + 1}',
                  style: AppTypography.heading2.copyWith(
                    color: rowIssues > 0
                        ? AppColors.danger
                        : AppColors.brandBlue,
                    fontSize: 14,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      _rowLabel(row),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.body2.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Holder ${row + 1} of ${_reviewUsers.length}',
                      style: AppTypography.caption.copyWith(
                        color: AppColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: rowIssues > 0
                      ? AppColors.dangerBg
                      : AppColors.successBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  rowIssues > 0 ? '$rowIssues to fix' : 'Ready',
                  style: AppTypography.caption.copyWith(
                    color: rowIssues > 0 ? AppColors.danger : AppColors.success,
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          if (_isOcrReview) ...<Widget>[
            const SizedBox(height: 14),
            Flex(
              direction: narrow ? Axis.vertical : Axis.horizontal,
              crossAxisAlignment: narrow
                  ? CrossAxisAlignment.stretch
                  : CrossAxisAlignment.center,
              children: <Widget>[
                _mediaTile(
                  title: 'Document',
                  subtitle: doc == null ? 'Add' : 'View · Replace',
                  bytes: doc?.file.bytes,
                  emptyIcon: Icons.description_outlined,
                  busy: _reextractingRows.contains(rowId),
                  expand: !narrow,
                  onTap: () => _onReviewImageTap(row, column('document')),
                ),
                const SizedBox(width: 10, height: 10),
                _mediaTile(
                  title: 'Photo',
                  subtitle: photo == null ? 'Add · optional' : 'View · Replace',
                  bytes: photo?.bytes,
                  emptyIcon: Icons.add_a_photo_outlined,
                  round: true,
                  expand: !narrow,
                  onTap: () => _onReviewImageTap(row, column('photo')),
                ),
              ],
            ),
          ],
          _formSectionTitle('Identity'),
          _rfield(row, 'full_name', 'Full name', issueMap, required: true),
          gap,
          _rpicker(row, column('dob'), issueMap),
          gap,
          pair(
            _rpicker(row, column('gender'), issueMap),
            _rpicker(row, column('nationality'), issueMap),
          ),
          _formSectionTitle('Contact'),
          _rfield(
            row,
            'phone_number',
            'Phone number',
            issueMap,
            required: _phoneRequired,
            keyboardType: TextInputType.phone,
          ),
          gap,
          _rfield(
            row,
            'email',
            'Email',
            issueMap,
            required: _emailRequired,
            keyboardType: TextInputType.emailAddress,
          ),
          _formSectionTitle('ID numbers'),
          pair(
            _rfield(
              row,
              'aadhar_number',
              'Aadhar number',
              issueMap,
              keyboardType: TextInputType.number,
            ),
            _rfield(
              row,
              'pan_number',
              'PAN number',
              issueMap,
              keyboardType: TextInputType.visiblePassword,
            ),
          ),
          gap,
          _rfield(
            row,
            'license_number',
            'DL number',
            issueMap,
            keyboardType: TextInputType.visiblePassword,
          ),
          _formSectionTitle('Address'),
          _rfield(row, 'address_line1', 'Address line 1', issueMap),
          gap,
          _rfield(row, 'address_line2', 'Address line 2', issueMap),
          gap,
          _rfield(row, 'address_line3', 'Address line 3', issueMap),
          gap,
          pair(
            _rfield(
              row,
              'pincode',
              'Pincode',
              issueMap,
              keyboardType: TextInputType.number,
            ),
            _rfield(row, 'state', 'State', issueMap),
          ),
          gap,
          _rfield(row, 'country', 'Country', issueMap),
          if (schemaFields.isNotEmpty) ...<Widget>[
            _formSectionTitle('Schema fields'),
            for (int i = 0; i < schemaFields.length; i++) ...<Widget>[
              if (i > 0) gap,
              _rfield(
                row,
                schemaFields[i].name,
                schemaFields[i].name,
                issueMap,
                required: schemaFields[i].required,
                keyboardType: TextInputType.text,
              ),
            ],
          ],
        ],
      ),
    );
  }

  // --------------------------------------------- step 3 submission ---

  Widget _resumeBanner() {
    final _OcrSubmission sub = _resumable!;
    final int pending = sub.failedCount;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warningBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.warning.withAlpha(70)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.history_rounded,
                color: AppColors.warning,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Unfinished submission',
                  style: AppTypography.body2.copyWith(
                    color: AppColors.warning,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Batch "${sub.batchName}" was created, but $pending '
            'holder${pending == 1 ? '' : 's'} still '
            '${pending == 1 ? 'needs' : 'need'} saving. Resume to finish '
            'without creating it again.',
            style: AppTypography.caption.copyWith(color: AppColors.warning),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              TextButton(
                onPressed: _discardResumable,
                child: const Text('Dismiss'),
              ),
              const SizedBox(width: 6),
              FilledButton.icon(
                onPressed: _resumeSubmission,
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Resume'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  bool _canRetryRow(_OcrRowSubmission row) =>
      row.created &&
      (!row.reviewed ||
          (row.photoPending && row.photo != null) ||
          (row.extrasPending &&
              row.extraDocuments.length >= row.extraDocumentsTotal));

  /// Lazy, sliver-based status list so hundreds of holders scroll smoothly.
  Widget _submissionSection(EdgeInsets pad) {
    final _OcrSubmission sub = _submission!;
    final List<_OcrRowSubmission> attention = sub.createdRows
        .where((_OcrRowSubmission r) => !r.done)
        .toList();
    final List<_OcrRowSubmission> notCreated = sub.notCreatedRows.toList();
    final List<_OcrRowSubmission> saved = sub.createdRows
        .where((_OcrRowSubmission r) => r.done)
        .toList();
    List<Widget> group(String title, List<_OcrRowSubmission> rows) => <Widget>[
      SliverToBoxAdapter(child: _submissionGroupTitle(title, rows.length)),
      SliverList.builder(
        itemCount: rows.length,
        itemBuilder: (BuildContext context, int i) => _submissionTile(rows[i]),
      ),
    ];
    return CustomScrollView(
      slivers: <Widget>[
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            pad.left,
            pad.top,
            pad.right,
            pad.bottom,
          ),
          sliver: SliverMainAxisGroup(
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _submissionSummary(sub),
                    if (_isProcessingSubmission) ...<Widget>[
                      const SizedBox(height: 12),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                minHeight: 4,
                                value: _submitTotal == 0
                                    ? null
                                    : _submitDone / _submitTotal,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Saving $_submitDone/$_submitTotal',
                            style: AppTypography.caption.copyWith(
                              color: AppColors.brandBlue,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (sub.mappingProblem.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 12),
                      _sectionBanner(
                        icon: Icons.link_off_rounded,
                        color: AppColors.danger,
                        bg: AppColors.dangerBg,
                        title: 'Holders couldn\u2019t be matched',
                        lines: <String>[sub.mappingProblem],
                      ),
                    ],
                  ],
                ),
              ),
              if (attention.isNotEmpty) ...group('Needs attention', attention),
              if (notCreated.isNotEmpty) ...group('Not created', notCreated),
              if (saved.isNotEmpty) ...group('Saved', saved),
            ],
          ),
        ),
      ],
    );
  }

  Widget _submissionSummary(_OcrSubmission sub) {
    final bool clean = sub.allSaved;
    Widget stat(String value, String label, Color color) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(20),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: <Widget>[
            Text(
              value,
              style: AppTypography.heading1.copyWith(
                color: color,
                fontSize: 22,
              ),
            ),
            Text(
              label,
              style: AppTypography.caption.copyWith(
                color: Colors.white.withAlpha(200),
                fontWeight: FontWeight.w700,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[AppColors.brandBlue, AppColors.deepNavy],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(30),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  clean ? Icons.check_rounded : Icons.priority_high_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Batch created',
                      style: AppTypography.body1.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      sub.batchName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption.copyWith(
                        color: Colors.white.withAlpha(200),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              stat('${sub.savedCount}', 'Saved', Colors.white),
              const SizedBox(width: 8),
              stat(
                '${sub.failedCount}',
                'Needs retry',
                sub.failedCount > 0 ? const Color(0xFFFFB4B4) : Colors.white,
              ),
              const SizedBox(width: 8),
              stat(
                '${sub.notCreatedRows.length}',
                'Not created',
                sub.notCreatedRows.isNotEmpty
                    ? const Color(0xFFFFE08A)
                    : Colors.white,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _submissionGroupTitle(String title, int count) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Row(
      children: <Widget>[
        Text(
          title.toUpperCase(),
          style: AppTypography.label.copyWith(
            color: AppColors.textTertiary,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
          decoration: BoxDecoration(
            color: AppColors.offWhite,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            '$count',
            style: AppTypography.caption.copyWith(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w800,
              fontSize: 11,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _stepChip(String label, bool? ok, {bool skipped = false}) {
    final (Color fg, Color bg, IconData icon) = skipped
        ? (AppColors.textTertiary, AppColors.offWhite, Icons.remove_rounded)
        : ok == true
        ? (AppColors.success, AppColors.successBg, Icons.check_rounded)
        : ok == false
        ? (AppColors.danger, AppColors.dangerBg, Icons.close_rounded)
        : (AppColors.textSecondary, AppColors.offWhite, Icons.schedule_rounded);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 12, color: fg),
          const SizedBox(width: 4),
          Text(
            label,
            style: AppTypography.caption.copyWith(
              color: fg,
              fontWeight: FontWeight.w800,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  Widget _submissionTile(_OcrRowSubmission row) {
    final bool busy = _busySubmissionRows.contains(row.rowId);
    final bool failing = row.created && !row.done;
    final int index = int.tryParse(row.rowId.split('-').last) ?? 0;
    final String initials = row.displayName
        .split(RegExp(r'\s+'))
        .where((String p) => p.isNotEmpty)
        .take(2)
        .map((String p) => p[0].toUpperCase())
        .join();
    final bool hasPhoto = row.photo != null || row.photoUrl.isNotEmpty;
    final List<String> errors = <String>[
      if (!row.created) row.notCreatedReason,
      if (row.reviewError.isNotEmpty) 'Details: ${row.reviewError}',
      if (row.photoError.isNotEmpty) 'Photo: ${row.photoError}',
      if (row.photoPending && row.photo == null && row.photoError.isEmpty)
        'Photo: not uploaded before the app closed — add it again.',
      if (row.extraDocumentsError.isNotEmpty)
        'Documents: ${row.extraDocumentsError}',
    ];
    final Color accent = !row.created
        ? AppColors.warning
        : failing
        ? AppColors.danger
        : AppColors.success;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: row.done ? AppColors.divider : accent.withAlpha(70),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              ClipOval(
                child: Container(
                  width: 42,
                  height: 42,
                  color: AppColors.blueTint,
                  alignment: Alignment.center,
                  child: hasPhoto
                      ? OcrImage(
                          bytes: row.photo?.bytes,
                          url: row.photoUrl,
                          cacheWidth: 126,
                        )
                      : Text(
                          initials.isEmpty ? '${index + 1}' : initials,
                          style: AppTypography.body2.copyWith(
                            color: AppColors.brandBlue,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      row.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.body2.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Row ${index + 1} · ${row.fileName}',
                      style: AppTypography.caption.copyWith(
                        color: AppColors.textTertiary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              if (busy)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(
                  !row.created
                      ? Icons.block_rounded
                      : failing
                      ? Icons.error_rounded
                      : Icons.check_circle_rounded,
                  color: accent,
                  size: 20,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              _stepChip('Created', row.created),
              _stepChip(
                'Details',
                !row.created
                    ? null
                    : row.reviewed
                    ? true
                    : (row.reviewError.isNotEmpty ? false : null),
                skipped: !row.created,
              ),
              _stepChip(
                row.photoVersion > 1 ? 'Photo v${row.photoVersion}' : 'Photo',
                !row.photoWanted
                    ? null
                    : row.photoUploaded
                    ? true
                    : (row.photoError.isNotEmpty || row.photo == null
                          ? false
                          : null),
                skipped: !row.created || !row.photoWanted,
              ),
              if (row.extraDocumentsTotal > 0)
                _stepChip(
                  'Documents ${row.extraDocumentsUploaded}/${row.extraDocumentsTotal}',
                  !row.extrasPending
                      ? true
                      : (row.extraDocumentsError.isNotEmpty ? false : null),
                  skipped: !row.created,
                ),
            ],
          ),
          for (final String error in errors)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.info_outline_rounded,
                      size: 14,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      error,
                      style: AppTypography.caption.copyWith(color: accent),
                    ),
                  ),
                ],
              ),
            ),
          if (row.created) ...<Widget>[
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                TextButton.icon(
                  onPressed: busy || _isProcessingSubmission
                      ? null
                      : () => _replaceSubmittedPhoto(row),
                  icon: Icon(
                    hasPhoto
                        ? Icons.swap_horiz_rounded
                        : Icons.add_a_photo_outlined,
                    size: 16,
                  ),
                  label: Text(hasPhoto ? 'Replace photo' : 'Add photo'),
                ),
                if (hasPhoto)
                  TextButton.icon(
                    onPressed: () => showOcrImageViewer(
                      context,
                      bytes: row.photo?.bytes,
                      url: row.photoUrl,
                      title: 'Photo · ${row.displayName}',
                    ),
                    icon: const Icon(Icons.zoom_in_rounded, size: 16),
                    label: const Text('View'),
                  ),
                if (_canRetryRow(row) && !row.done)
                  FilledButton.tonalIcon(
                    onPressed: busy || _isProcessingSubmission
                        ? null
                        : () => _retrySubmissionRows(<String>{row.rowId}),
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Retry'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ----------------------------------------------------- step 2 photos ---

  Widget _photosSection() {
    final BulkUploadResponse? res = _uploadRes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (res != null && res.totalSkipped > 0) ...<Widget>[
          _sectionBanner(
            icon: Icons.info_rounded,
            color: AppColors.warning,
            bg: AppColors.warningBg,
            title: '${res.totalSkipped} skipped — no photo slot needed.',
            lines: <String>[
              for (final BulkUploadSkippedUser s in res.skippedUsers.take(4))
                'Doc ${s.row > 0 ? '#${s.row} ' : ''}• ${s.reason}',
            ],
          ),
          const SizedBox(height: 10),
        ],
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _serverUsers.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (BuildContext context, int i) {
            final BulkUploadSuccessUser u = _serverUsers[i];
            final PickedFile? photo = _photos[i];
            final bool uploading = _photoStatus[i] == _OcrPhotoStatus.uploading;
            return Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.cardSurface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.divider),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withAlpha(10),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Tooltip(
                    message: uploading
                        ? 'Uploading…'
                        : photo == null
                        ? 'Tap to add photo'
                        : 'Tap to change photo',
                    child: InkWell(
                      onTap: uploading ? null : () => _pickPhotosForSlot(i),
                      borderRadius: BorderRadius.circular(16),
                      child: Stack(
                        children: <Widget>[
                          Container(
                            width: 60,
                            height: 60,
                            decoration: BoxDecoration(
                              color: AppColors.blueTint,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: photo != null
                                    ? AppColors.brandBlue.withAlpha(120)
                                    : AppColors.divider,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: photo != null
                                ? Image.memory(
                                    photo.bytes,
                                    fit: BoxFit.cover,
                                    cacheWidth: 256,
                                    cacheHeight: 256,
                                    filterQuality: FilterQuality.low,
                                  )
                                : const Icon(
                                    Icons.add_a_photo_rounded,
                                    color: AppColors.textTertiary,
                                    size: 24,
                                  ),
                          ),
                          Positioned(
                            left: 0,
                            top: 0,
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: const BoxDecoration(
                                color: AppColors.brandBlue,
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                '${i + 1}',
                                style: AppTypography.caption.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ),
                          if (photo != null && !uploading)
                            Positioned(
                              right: 0,
                              top: 0,
                              child: InkWell(
                                onTap: () => setState(() {
                                  _photos[i] = null;
                                  if (_photoStatus[i] !=
                                      _OcrPhotoStatus.uploaded) {
                                    _photoStatus[i] = _OcrPhotoStatus.pending;
                                  }
                                  _photoErrors[i] = '';
                                }),
                                borderRadius: BorderRadius.circular(999),
                                child: Container(
                                  width: 20,
                                  height: 20,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFEF4444),
                                    shape: BoxShape.circle,
                                  ),
                                  alignment: Alignment.center,
                                  child: const Icon(
                                    Icons.close_rounded,
                                    size: 11,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Expanded(
                              child: InkWell(
                                onTap: uploading
                                    ? null
                                    : () => _showPhotoUserSheet(i),
                                borderRadius: BorderRadius.circular(12),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 2,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        _photoDisplayName(u),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.body2.copyWith(
                                          color: AppColors.textPrimary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        'Slot ${i + 1} of ${_serverUsers.length} • tap for details',
                                        style: AppTypography.caption.copyWith(
                                          color: AppColors.textTertiary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                              color: AppColors.textTertiary,
                            ),
                            const SizedBox(width: 4),
                            _photoBadge(i),
                          ],
                        ),
                        if (_photoStatus[i] == _OcrPhotoStatus.failed &&
                            _photoErrors[i].isNotEmpty) ...<Widget>[
                          const SizedBox(height: 6),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              const Icon(
                                Icons.error_rounded,
                                size: 13,
                                color: AppColors.danger,
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  _photoErrors[i],
                                  style: AppTypography.caption.copyWith(
                                    color: AppColors.danger,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 2),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed:
                                (_uploadingExtraDoc.length > i &&
                                    _uploadingExtraDoc[i])
                                ? null
                                : () => _addExtraDocument(i),
                            icon: Icon(
                              _uploadingExtraDoc.length > i &&
                                      _uploadingExtraDoc[i]
                                  ? Icons.sync_rounded
                                  : Icons.attach_file_rounded,
                              size: 15,
                            ),
                            label: Text(
                              (_uploadingExtraDoc.length > i &&
                                      _uploadingExtraDoc[i])
                                  ? 'Adding…'
                                  : (_extraDocCounts.length > i &&
                                        _extraDocCounts[i] > 0)
                                  ? 'Add doc (+${_extraDocCounts[i]})'
                                  : 'Add documents',
                              style: AppTypography.caption.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.textSecondary,
                              side: const BorderSide(
                                color: AppColors.divider,
                                width: 1.2,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        ),
                        if (_extraDocErrors.length > i &&
                            _extraDocErrors[i].isNotEmpty) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            _extraDocErrors[i],
                            style: AppTypography.caption.copyWith(
                              color: AppColors.danger,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  /// User preview sheet: tapped from a photo row. Shows the reviewed info
  /// plus the source document(s) that created this user (small thumbs).
  Future<void> _showPhotoUserSheet(int index) async {
    final BulkUploadSuccessUser u = _serverUsers[index];
    final Map<String, int> reverse = <String, int>{
      for (final MapEntry<int, String> e in _userIdsByIndex.entries)
        e.value: e.key,
    };
    final int? local = reverse[u.userId];
    final Map<String, dynamic> info =
        (local != null && local >= 0 && local < _reviewUsers.length)
        ? _reviewUsers[local]
        : <String, dynamic>{};
    final List<_OcrDocDraft> docs = local == null
        ? <_OcrDocDraft>[]
        : List<_OcrDocDraft>.of(_docsForUser(local));

    String v(String key) => (info[key] ?? '').toString().trim();
    final String address = <String>[
      v('address_line1'),
      v('address_line2'),
      v('address_line3'),
      v('pincode'),
      v('state'),
      v('country'),
    ].where((String e) => e.isNotEmpty).join(', ');
    final List<MapEntry<String, String>> rows = <MapEntry<String, String>>[
      if (v('email').isNotEmpty) MapEntry('Email', v('email')),
      if (v('phone_number').isNotEmpty) MapEntry('Phone', v('phone_number')),
      if (v('dob').isNotEmpty) MapEntry('DOB', v('dob')),
      if (v('aadhar_number').isNotEmpty)
        MapEntry('Aadhaar', v('aadhar_number')),
      if (v('pan_number').isNotEmpty) MapEntry('PAN', v('pan_number')),
      if (address.isNotEmpty) MapEntry('Address', address),
    ];
    final PickedFile? photo = _photos[index];

    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: AppColors.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.divider,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: AppColors.blueTint,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.divider),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: photo != null
                        ? Image.memory(
                            photo.bytes,
                            fit: BoxFit.cover,
                            cacheWidth: 128,
                            cacheHeight: 128,
                            filterQuality: FilterQuality.low,
                          )
                        : const Icon(
                            Icons.person_rounded,
                            color: AppColors.textTertiary,
                            size: 26,
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          _photoDisplayName(u),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.heading2.copyWith(fontSize: 16),
                        ),
                        Text(
                          'Slot ${index + 1} of ${_serverUsers.length}',
                          style: AppTypography.caption.copyWith(
                            color: AppColors.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _photoBadge(index),
                ],
              ),
              if (rows.isNotEmpty) ...<Widget>[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.offWhite,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.divider),
                  ),
                  child: Column(
                    children: <Widget>[
                      for (int r = 0; r < rows.length; r++) ...<Widget>[
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Expanded(
                                flex: 2,
                                child: Text(
                                  rows[r].key,
                                  style: AppTypography.caption.copyWith(
                                    color: AppColors.textTertiary,
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 3,
                                child: Text(
                                  rows[r].value,
                                  style: AppTypography.body2.copyWith(
                                    color: AppColors.textPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (r < rows.length - 1)
                          const Divider(height: 1, color: AppColors.divider),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Text(
                'SOURCE DOCUMENTS (${docs.length})',
                style: AppTypography.label.copyWith(
                  color: AppColors.textTertiary,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 8),
              if (docs.isEmpty)
                Text(
                  'No source documents found for this user.',
                  style: AppTypography.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                )
              else
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: <Widget>[
                    for (final _OcrDocDraft d in docs)
                      SizedBox(
                        width: 72,
                        child: Column(
                          children: <Widget>[
                            Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                color: AppColors.blueTint,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: AppColors.divider),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: _isPreviewImage(d.file.name)
                                  ? Image.memory(
                                      d.file.bytes,
                                      fit: BoxFit.cover,
                                      cacheWidth: 144,
                                      cacheHeight: 144,
                                      filterQuality: FilterQuality.low,
                                    )
                                  : const Icon(
                                      Icons.description_rounded,
                                      color: AppColors.textTertiary,
                                    ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              d.file.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: AppTypography.caption.copyWith(
                                color: AppColors.textTertiary,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  bool _isPreviewImage(String fileName) {
    final String safe = fileName.toLowerCase();
    if (!safe.contains('.')) return false;
    return <String>{
      'jpg',
      'jpeg',
      'png',
      'webp',
      'gif',
    }.contains(safe.split('.').last);
  }

  Widget _photoBadge(int index) {
    switch (_photoStatus[index]) {
      case _OcrPhotoStatus.uploaded:
        return TMZBadge.complete(
          label: _photoVersions[index] > 0
              ? 'Uploaded • v${_photoVersions[index]}'
              : 'Uploaded',
        );
      case _OcrPhotoStatus.ready:
        return TMZBadge.pending(label: 'Ready');
      case _OcrPhotoStatus.uploading:
        return TMZBadge.processing(label: 'Uploading');
      case _OcrPhotoStatus.failed:
        return TMZBadge.failed(label: 'Failed — retry');
      case _OcrPhotoStatus.pending:
        return TMZBadge.manual(label: 'No photo');
    }
  }
}
