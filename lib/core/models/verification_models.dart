import 'dart:convert';
import '../utils/field_text.dart';

bool _readSharedWithOrg(Map<String, dynamic> json) {
  final List<Map<String, dynamic>> sources = <Map<String, dynamic>>[
    json,
    if (json['summary'] is Map)
      Map<String, dynamic>.from(json['summary'] as Map),
    if (json['batch'] is Map) Map<String, dynamic>.from(json['batch'] as Map),
    if (json['workflow'] is Map)
      Map<String, dynamic>.from(json['workflow'] as Map),
    if (json['verification_progress'] is Map)
      Map<String, dynamic>.from(json['verification_progress'] as Map),
  ];
  const List<String> sharingKeys = <String>[
    'shared_with_org',
    'sharedWithOrg',
    'shared_with_organization',
    'sharedWithOrganization',
    'shared',
  ];
  for (final Map<String, dynamic> source in sources) {
    for (final String key in sharingKeys) {
      final dynamic raw = source[key];
      if (raw is bool && raw) return true;
      if (raw is num && raw != 0) return true;
      final String value = raw?.toString().trim().toLowerCase() ?? '';
      if (value == 'true' || value == '1' || value == 'yes') return true;
    }
  }
  for (final Map<String, dynamic> source in sources) {
    final String status =
        (source['status'] ??
                source['batch_status'] ??
                source['batchStatus'] ??
                source['workflow_status'] ??
                source['workflowStatus'] ??
                source['current_status'] ??
                source['currentStatus'] ??
                '')
            .toString()
            .trim()
            .toLowerCase()
            .replaceAll(RegExp(r'[\s-]+'), '_');
    if (status == 'send_to_organization' ||
        status == 'sent_to_organization' ||
        status == 'shared_with_organization' ||
        status == 'shared') {
      return true;
    }
  }
  return false;
}

class VerificationDocument {
  const VerificationDocument({
    required this.id,
    required this.documentLabel,
    required this.documentUrl,
    required this.version,
    required this.verificationStatus,
    required this.verificationReason,
    required this.verifiedAt,
    required this.uploadedAt,
  });

  final String id;
  final String documentLabel;
  final String documentUrl;
  final int version;
  final String verificationStatus; // 'pending' | 'verified' | 'failed'
  final String? verificationReason;
  final String? verifiedAt;
  final String uploadedAt;

  factory VerificationDocument.fromJson(Map<String, dynamic> json) {
    return VerificationDocument(
      id: (json['id'] ?? '').toString(),
      documentLabel: (json['document_label'] ?? '').toString(),
      documentUrl: (json['document_url'] ?? '').toString(),
      version: int.tryParse((json['version'] ?? '').toString()) ?? 0,
      verificationStatus: (json['verification_status'] ?? '').toString(),
      verificationReason: json['verification_reason']?.toString(),
      verifiedAt: json['verified_at']?.toString(),
      uploadedAt: (json['uploaded_at'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'document_label': documentLabel,
    'document_url': documentUrl,
    'version': version,
    'verification_status': verificationStatus,
    'verification_reason': verificationReason,
    'verified_at': verifiedAt,
    'uploaded_at': uploadedAt,
  };
}

class VerificationTypeDefinition {
  const VerificationTypeDefinition({
    required this.id,
    required this.name,
    required this.label,
    required this.category,
    required this.industryTypes,
    required this.emailAddress,
    required this.apiLink,
    required this.price,
    required this.timeline,
  });

  final String id;
  final String name;
  final String label;
  final String category;
  final List<String> industryTypes;
  final String? emailAddress;
  final String? apiLink;
  final int? price;
  final String? timeline;

  factory VerificationTypeDefinition.fromJson(Map<String, dynamic> json) {
    final Object? rawPrice = json['price'];
    return VerificationTypeDefinition(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      category: (json['category'] ?? '').toString(),
      industryTypes: _readStringList(json['industry_type']),
      emailAddress: json['email_address']?.toString(),
      apiLink: json['api_link']?.toString(),
      price: rawPrice is num
          ? rawPrice.toInt()
          : int.tryParse(rawPrice?.toString() ?? ''),
      timeline: json['timeline']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'label': label,
    'category': category,
    'email_address': emailAddress,
    'api_link': apiLink,
    'price': price,
    'timeline': timeline,
  };
}

List<String> _readStringList(dynamic raw) {
  if (raw is List) {
    return raw
        .map((dynamic e) => e?.toString().trim() ?? '')
        .where((String s) => s.isNotEmpty)
        .toList();
  }
  if (raw is String) {
    final String value = raw.trim();
    if (value.isEmpty) return const <String>[];
    if (value.startsWith('[')) {
      try {
        final dynamic decoded = jsonDecode(value);
        if (decoded is List) {
          return decoded
              .map((dynamic e) => e?.toString().trim() ?? '')
              .where((String s) => s.isNotEmpty)
              .toList();
        }
      } catch (_) {
        // Fall through to comma-separated parsing.
      }
    }
    return value
        .split(',')
        .map((String s) => s.trim())
        .where((String s) => s.isNotEmpty)
        .toList();
  }
  return const <String>[];
}

String _readFirstString(Map<String, dynamic> json, List<String> keys) {
  for (final String key in keys) {
    final String value = (json[key] ?? '').toString().trim();
    if (value.isNotEmpty) return value;
  }
  return '';
}

int _readIntValue(Map<String, dynamic> json, List<String> keys) {
  for (final String key in keys) {
    final Object? raw = json[key];
    final int? parsed = raw is num
        ? raw.toInt()
        : int.tryParse(raw?.toString().trim() ?? '');
    if (parsed != null) return parsed;
  }
  return 0;
}

String _readStringValue(Map<String, dynamic> json, List<String> keys) {
  for (final String key in keys) {
    final String value = (json[key] ?? '').toString().trim();
    if (value.isNotEmpty) return value;
  }
  return '';
}

/// Reads an optional string field, collapsing empty/missing values to `null`.
String? _readOptionalString(dynamic raw) {
  final String value = (raw ?? '').toString().trim();
  return value.isEmpty ? null : value;
}

class VerificationUser {
  const VerificationUser({
    required this.id,
    required this.batchId,
    required this.batchName,
    required this.orgId,
    required this.publicId,
    required this.fullName,
    this.batchSerial,
    required this.dob,
    required this.phoneNumber,
    required this.email,
    required this.aadharNumber,
    required this.panNumber,
    required this.addressLine1,
    required this.addressLine2,
    required this.addressLine3,
    required this.pincode,
    required this.state,
    required this.country,
    required this.verificationStatus,
    required this.overallStatusLabel,
    required this.verificationReason,
    required this.verifiedAt,
    required this.photoUrl,
    required this.storagePath,
    required this.inviteAccepted,
    required this.createdAt,
    required this.updatedAt,
    required this.documents,
    required this.customFields,
    required this.verificationTypeStatus,
    this.consentStatus,
    this.consentDeadline,
    this.consentAutoExpired = false,
  });

  final String id;
  final String batchId;
  final String batchName;
  final String orgId;
  final String publicId;
  final String fullName;
  final String? batchSerial;
  final String? dob;
  final String phoneNumber;
  final String email;
  final String? aadharNumber;
  final String? panNumber;
  final String? addressLine1;
  final String? addressLine2;
  final String? addressLine3;
  final String? pincode;
  final String? state;
  final String? country;
  final String
  verificationStatus; // 'pending_verification' | 'verified' | 'failed'
  final String overallStatusLabel;
  final String? verificationReason;
  final String? verifiedAt;
  final String? photoUrl;
  final String storagePath;
  final bool inviteAccepted;
  final String createdAt;
  final String updatedAt;
  final List<VerificationDocument> documents;
  final Map<String, dynamic> customFields;
  final Map<String, dynamic> verificationTypeStatus;

  /// Legacy consent state — `pending`, `accepted` or `rejected`.
  ///
  /// Consent is no longer a condition for verifier assignment, automatic
  /// verification or SDC; never use these fields to filter or disable
  /// verification actions. Report access is governed separately by the
  /// batch's `certificate_access_mode`.
  ///
  /// `null` for every Product/Warranty record and every Open Search Human
  /// record (new_flutter_trumarkz.md §12c): consent is not applicable there,
  /// so no consent UI element should ever be rendered for those.
  final String? consentStatus;

  /// When the person must respond by (ISO-8601). Only set while consent is
  /// pending.
  final String? consentDeadline;

  /// `true` when a `rejected` status was reached by the 24h deadline
  /// passing, rather than by the person explicitly declining. Both states
  /// mean the same thing for eligibility.
  final bool consentAutoExpired;

  /// Whether consent tracking applies to this record at all.
  bool get hasConsentStatus {
    final String value = consentStatus?.trim() ?? '';
    return value.isNotEmpty;
  }

  bool get isConsentPending =>
      (consentStatus?.trim().toLowerCase() ?? '') == 'pending';

  bool get isConsentAccepted =>
      (consentStatus?.trim().toLowerCase() ?? '') == 'accepted';

  bool get isConsentRejected =>
      (consentStatus?.trim().toLowerCase() ?? '') == 'rejected';

  /// Parsed [consentDeadline], when the backend sent a usable timestamp.
  DateTime? get consentDeadlineAt =>
      DateTime.tryParse((consentDeadline ?? '').trim());

  /// Human-readable label for the consent state.
  String get consentStatusLabel {
    if (!hasConsentStatus) return '';
    if (isConsentAccepted) return 'Consent given';
    if (isConsentPending) return 'Awaiting consent';
    if (isConsentRejected) {
      return consentAutoExpired ? 'Consent expired' : 'Consent declined';
    }
    return consentStatus!.trim();
  }

  /// Returns a copy carrying the given consent state.
  VerificationUser copyWith({
    String? consentStatus,
    String? consentDeadline,
    bool? consentAutoExpired,
  }) {
    return VerificationUser(
      id: id,
      batchId: batchId,
      batchName: batchName,
      orgId: orgId,
      publicId: publicId,
      fullName: fullName,
      batchSerial: batchSerial,
      dob: dob,
      phoneNumber: phoneNumber,
      email: email,
      aadharNumber: aadharNumber,
      panNumber: panNumber,
      addressLine1: addressLine1,
      addressLine2: addressLine2,
      addressLine3: addressLine3,
      pincode: pincode,
      state: state,
      country: country,
      verificationStatus: verificationStatus,
      overallStatusLabel: overallStatusLabel,
      verificationReason: verificationReason,
      verifiedAt: verifiedAt,
      photoUrl: photoUrl,
      storagePath: storagePath,
      inviteAccepted: inviteAccepted,
      createdAt: createdAt,
      updatedAt: updatedAt,
      documents: documents,
      customFields: customFields,
      verificationTypeStatus: verificationTypeStatus,
      consentStatus: consentStatus ?? this.consentStatus,
      consentDeadline: consentDeadline ?? this.consentDeadline,
      consentAutoExpired: consentAutoExpired ?? this.consentAutoExpired,
    );
  }

  List<VerificationCheckStatus> get verificationChecks {
    final List<VerificationCheckStatus> checks = <VerificationCheckStatus>[];
    for (final MapEntry<String, dynamic> entry
        in verificationTypeStatus.entries) {
      if (entry.value is! Map) continue;
      checks.add(
        VerificationCheckStatus.fromJson(
          entry.key,
          Map<String, dynamic>.from(entry.value as Map),
        ),
      );
    }
    return checks;
  }

  String get productName {
    final String direct = _readFirstString(customFields, const <String>[
      'product_name',
      'productName',
      'name',
    ]);
    if (direct.isNotEmpty) return direct;
    return fullName.trim();
  }

  String get skuNo =>
      _readFirstString(customFields, const <String>['sku_no', 'skuNo', 'sku']);

  String get modelNo => _readFirstString(customFields, const <String>[
    'model_no',
    'modelNo',
    'model',
  ]);

  String get brand => _readFirstString(customFields, const <String>['brand']);

  String get productImageUrl => _readFirstString(customFields, const <String>[
    'product_image_url',
    'productImageUrl',
    'product_image',
    'productImage',
  ]);

  String get blowUpImageUrl => _readFirstString(customFields, const <String>[
    'blow_up_image_url',
    'blowUpImageUrl',
    'blow_up_image',
    'blowUpImage',
  ]);

  String get firstImageDocumentUrl {
    for (final VerificationDocument document in documents) {
      final String url = document.documentUrl.trim();
      if (url.isEmpty) continue;
      final String lower = url.toLowerCase();
      final String path = lower.split('?').first;
      if (path.endsWith('.jpg') ||
          path.endsWith('.jpeg') ||
          path.endsWith('.png') ||
          path.endsWith('.webp') ||
          path.endsWith('.gif')) {
        return url;
      }
    }
    return '';
  }

  factory VerificationUser.fromJson(Map<String, dynamic> json) {
    String readString(dynamic v) => (v ?? '').toString();

    String readBatchName(Map<String, dynamic> json) {
      // Backend payloads vary; accept common keys and nested objects.
      final String direct = readString(json['batch_name']).trim().isNotEmpty
          ? readString(json['batch_name'])
          : (readString(json['batchName']).trim().isNotEmpty
                ? readString(json['batchName'])
                : (readString(json['batch_title']).trim().isNotEmpty
                      ? readString(json['batch_title'])
                      : (readString(json['batchTitle']).trim().isNotEmpty
                            ? readString(json['batchTitle'])
                            : '')));
      if (direct.trim().isNotEmpty) return direct.trim();

      final dynamic batchObj = json['batch'];
      if (batchObj is String && batchObj.trim().isNotEmpty) {
        return batchObj.trim();
      }
      if (batchObj is Map) {
        final Map<String, dynamic> batch = Map<String, dynamic>.from(batchObj);
        final String nested = readString(batch['name']).trim().isNotEmpty
            ? readString(batch['name'])
            : (readString(batch['batch_name']).trim().isNotEmpty
                  ? readString(batch['batch_name'])
                  : (readString(batch['title']).trim().isNotEmpty
                        ? readString(batch['title'])
                        : ''));
        if (nested.trim().isNotEmpty) return nested.trim();
      }
      return '';
    }

    final dynamic docsRaw = json['documents'];
    final List<VerificationDocument> docs = docsRaw is List
        ? docsRaw
              .whereType<Map>()
              .map(
                (Map e) =>
                    VerificationDocument.fromJson(Map<String, dynamic>.from(e)),
              )
              .toList()
        : const <VerificationDocument>[];
    final Map<String, dynamic> customFields = json['custom_fields'] is Map
        ? Map<String, dynamic>.from(json['custom_fields'] as Map)
        : json['customFields'] is Map
        ? Map<String, dynamic>.from(json['customFields'] as Map)
        : <String, dynamic>{};
    final Map<String, dynamic> verificationTypeStatus =
        json['verification_type_status'] is Map
        ? Map<String, dynamic>.from(json['verification_type_status'] as Map)
        : json['verificationTypeStatus'] is Map
        ? Map<String, dynamic>.from(json['verificationTypeStatus'] as Map)
        : <String, dynamic>{};

    return VerificationUser(
      id: readString(json['id']).trim().isNotEmpty
          ? readString(json['id'])
          : (readString(json['user_id']).trim().isNotEmpty
                ? readString(json['user_id'])
                : readString(json['entity_id'])),
      batchId: readString(json['batch_id']),
      batchName: readBatchName(json),
      orgId: readString(json['org_id']),
      publicId: _readFirstString(json, const <String>[
        'public_id',
        'publicId',
        'certificate_id',
        'certificateId',
        'certificate_public_id',
        'certificatePublicId',
        'sdc_public_id',
        'sdcPublicId',
      ]),
      fullName: readString(
        json['full_name'] ??
            json['fullName'] ??
            json['product_name'] ??
            json['productName'] ??
            customFields['product_name'] ??
            customFields['productName'],
      ),
      batchSerial: (json['batch_serial'] ?? json['batchSerial'])
          ?.toString()
          .trim(),
      dob: json['dob']?.toString(),
      phoneNumber: readString(json['phone_number']),
      email: readString(json['email']),
      aadharNumber: json['aadhar_number']?.toString(),
      panNumber: json['pan_number']?.toString(),
      addressLine1: json['address_line1']?.toString(),
      addressLine2: json['address_line2']?.toString(),
      addressLine3: json['address_line3']?.toString(),
      pincode: json['pincode']?.toString(),
      state: json['state']?.toString(),
      country: json['country']?.toString(),
      verificationStatus: readString(json['verification_status']),
      overallStatusLabel: readString(json['overall_status_label']).trim(),
      verificationReason: json['verification_reason']?.toString(),
      verifiedAt: json['verified_at']?.toString(),
      photoUrl: json['photo_url']?.toString(),
      storagePath: readString(json['storage_path']),
      inviteAccepted: json['invite_accepted'] == true,
      createdAt: readString(json['created_at']),
      updatedAt: readString(json['updated_at']),
      documents: docs,
      customFields: customFields,
      verificationTypeStatus: verificationTypeStatus,
      consentStatus: _readOptionalString(
        json['consent_status'] ?? json['consentStatus'],
      ),
      consentDeadline: _readOptionalString(
        json['consent_deadline'] ?? json['consentDeadline'],
      ),
      consentAutoExpired:
          json['consent_auto_expired'] == true ||
          json['consentAutoExpired'] == true,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'batch_id': batchId,
    'batch_name': batchName,
    'org_id': orgId,
    'public_id': publicId,
    'full_name': fullName,
    'batch_serial': batchSerial,
    'dob': dob,
    'phone_number': phoneNumber,
    'email': email,
    'aadhar_number': aadharNumber,
    'pan_number': panNumber,
    'address_line1': addressLine1,
    'address_line2': addressLine2,
    'address_line3': addressLine3,
    'pincode': pincode,
    'state': state,
    'country': country,
    'verification_status': verificationStatus,
    'overall_status_label': overallStatusLabel,
    'verification_reason': verificationReason,
    'verified_at': verifiedAt,
    'photo_url': photoUrl,
    'storage_path': storagePath,
    'invite_accepted': inviteAccepted,
    'created_at': createdAt,
    'updated_at': updatedAt,
    'documents': documents.map((VerificationDocument d) => d.toJson()).toList(),
    'custom_fields': customFields,
    'verification_type_status': verificationTypeStatus,
    'consent_status': consentStatus,
    'consent_deadline': consentDeadline,
    'consent_auto_expired': consentAutoExpired,
  };
}

class VerificationCheckStatus {
  const VerificationCheckStatus({
    required this.name,
    required this.status,
    required this.label,
    required this.rejectionReason,
    required this.reportUrl,
  });

  final String name;
  final String status;
  final String label;
  final String rejectionReason;
  final String reportUrl;

  bool get hasRejectionReason => rejectionReason.trim().isNotEmpty;

  bool get hasOpenableReport {
    final Uri? uri = Uri.tryParse(reportUrl.trim());
    return uri != null && (uri.scheme == 'https' || uri.scheme == 'http');
  }

  factory VerificationCheckStatus.fromJson(
    String name,
    Map<String, dynamic> json,
  ) {
    String readFirst(List<String> keys) {
      for (final String key in keys) {
        final String value = (json[key] ?? '').toString().trim();
        if (value.isNotEmpty) return value;
      }
      return '';
    }

    return VerificationCheckStatus(
      name: name.trim(),
      status: (json['status'] ?? '').toString().trim(),
      label: (json['label'] ?? '').toString().trim(),
      rejectionReason: readFirst(const <String>[
        'rejection_reason',
        'reason',
        'detail',
      ]),
      reportUrl: (json['report_url'] ?? '').toString().trim(),
    );
  }
}

class VerificationListResponse {
  const VerificationListResponse({
    required this.total,
    required this.pending,
    required this.verified,
    required this.failed,
    required this.users,
  });

  final int total;
  final int pending;
  final int verified;
  final int failed;
  final List<VerificationUser> users;

  factory VerificationListResponse.fromJson(Map<String, dynamic> json) {
    final dynamic usersRaw = json['users'];
    final List<VerificationUser> users = usersRaw is List
        ? usersRaw
              .whereType<Map>()
              .map(
                (Map e) =>
                    VerificationUser.fromJson(Map<String, dynamic>.from(e)),
              )
              .toList()
        : const <VerificationUser>[];
    return VerificationListResponse(
      total: int.tryParse((json['total'] ?? '').toString()) ?? users.length,
      pending: int.tryParse((json['pending'] ?? '').toString()) ?? 0,
      verified: int.tryParse((json['verified'] ?? '').toString()) ?? 0,
      failed: int.tryParse((json['failed'] ?? '').toString()) ?? 0,
      users: users,
    );
  }
}

class SubmittedVerificationReportsResponse {
  const SubmittedVerificationReportsResponse({required this.reports});

  final List<SubmittedVerificationReport> reports;

  factory SubmittedVerificationReportsResponse.fromJson(
    Map<String, dynamic> json,
  ) {
    final dynamic rawReports = json['reports'] ?? json['data'];
    final List<SubmittedVerificationReport> reports = rawReports is List
        ? rawReports
              .whereType<Map>()
              .map(
                (Map e) => SubmittedVerificationReport.fromJson(
                  Map<String, dynamic>.from(e),
                ),
              )
              .toList()
        : const <SubmittedVerificationReport>[];
    return SubmittedVerificationReportsResponse(reports: reports);
  }

  factory SubmittedVerificationReportsResponse.fromAny(dynamic value) {
    if (value is List) {
      return SubmittedVerificationReportsResponse.fromJson(<String, dynamic>{
        'reports': value,
      });
    }
    if (value is Map<String, dynamic>) {
      return SubmittedVerificationReportsResponse.fromJson(value);
    }
    if (value is Map) {
      return SubmittedVerificationReportsResponse.fromJson(
        Map<String, dynamic>.from(value),
      );
    }
    return const SubmittedVerificationReportsResponse(
      reports: <SubmittedVerificationReport>[],
    );
  }
}

class SubmittedVerificationReport {
  const SubmittedVerificationReport({
    required this.requestId,
    required this.verificationType,
    required this.status,
    required this.submittedAt,
    required this.updatedAt,
    required this.assignedUsers,
  });

  final String requestId;
  final String verificationType;
  final String status;
  final String submittedAt;
  final String updatedAt;
  final List<SubmittedReportAssignedUser> assignedUsers;

  factory SubmittedVerificationReport.fromJson(Map<String, dynamic> json) {
    final dynamic assignedRaw = json['assigned_users'] ?? json['assignedUsers'];
    final List<SubmittedReportAssignedUser> assignedUsers = assignedRaw is List
        ? assignedRaw
              .whereType<Map>()
              .map(
                (Map e) => SubmittedReportAssignedUser.fromJson(
                  Map<String, dynamic>.from(e),
                ),
              )
              .toList()
        : const <SubmittedReportAssignedUser>[];

    return SubmittedVerificationReport(
      requestId: _readFirstString(json, const <String>[
        'request_id',
        'requestId',
        'id',
      ]),
      verificationType: _readFirstString(json, const <String>[
        'verification_type',
        'verificationType',
        'type',
        'label',
      ]),
      status: _readFirstString(json, const <String>[
        'status',
        'decision',
        'verification_status',
        'verificationStatus',
      ]),
      submittedAt: _readFirstString(json, const <String>[
        'submitted_at',
        'submittedAt',
        'created_at',
        'createdAt',
      ]),
      updatedAt: _readFirstString(json, const <String>[
        'updated_at',
        'updatedAt',
        'submitted_at',
        'submittedAt',
      ]),
      assignedUsers: assignedUsers,
    );
  }
}

class SubmittedReportAssignedUser {
  const SubmittedReportAssignedUser({
    required this.batchUserId,
    required this.fullName,
    required this.status,
    required this.reason,
    required this.rejectionReason,
    required this.reportUrl,
    required this.fileIndex,
  });

  final String batchUserId;
  final String fullName;
  final String status;
  final String reason;
  final String rejectionReason;
  final String reportUrl;
  final int fileIndex;

  bool get hasOpenableReport {
    final Uri? uri = Uri.tryParse(reportUrl.trim());
    return uri != null && (uri.scheme == 'https' || uri.scheme == 'http');
  }

  String get displayReason => rejectionReason.trim().isNotEmpty
      ? rejectionReason.trim()
      : reason.trim();

  factory SubmittedReportAssignedUser.fromJson(Map<String, dynamic> json) {
    return SubmittedReportAssignedUser(
      batchUserId: _readFirstString(json, const <String>[
        'batch_user_id',
        'batchUserId',
        'user_id',
        'userId',
        'id',
      ]),
      fullName: _readFirstString(json, const <String>[
        'full_name',
        'fullName',
        'product_name',
        'productName',
        'name',
      ]),
      status: _readFirstString(json, const <String>[
        'status',
        'verification_status',
        'verificationStatus',
      ]),
      reason: _readFirstString(json, const <String>['reason', 'detail']),
      rejectionReason: _readFirstString(json, const <String>[
        'rejection_reason',
        'rejectionReason',
      ]),
      reportUrl: _readFirstString(json, const <String>[
        'report_url',
        'reportUrl',
        'url',
      ]),
      fileIndex:
          int.tryParse(
            (json['file_index'] ?? json['fileIndex'] ?? '').toString(),
          ) ??
          0,
    );
  }
}

class VerificationBatchSummary {
  const VerificationBatchSummary({
    required this.batchId,
    required this.batchName,
    required this.orgId,
    required this.totalUsers,
    required this.verified,
    required this.failed,
    required this.totalSkipped,
    required this.errorCount,
    required this.status,
    required this.createdAt,
    required this.excelStoragePath,
    required this.reportStoragePaths,
    required this.verificationProgress,
    required this.sharedWithOrg,
    required this.sharedAt,
    required this.sharedBy,
    this.batchSdcSpaceId = '',
    this.certificateAccessMode = '',
  });

  final String batchId;
  final String batchName;
  final String orgId;
  final int totalUsers;
  final int verified;
  final int failed;
  final int totalSkipped;
  final int errorCount;
  final String status;
  final String createdAt;
  final String excelStoragePath;
  final List<String> reportStoragePaths;
  final Map<String, dynamic> verificationProgress;
  final bool sharedWithOrg;
  final String? sharedAt;
  final String? sharedBy;

  /// Top-level `sdc_space_id`: generated-into space, else the space frozen by
  /// a schema configuration at creation. Not a "generated" signal on its own.
  final String batchSdcSpaceId;

  /// `public` | `holder_approval`; empty from older backends.
  final String certificateAccessMode;

  /// Report links need the org session (or holder approval) to open.
  bool get isHolderApprovalGated =>
      certificateAccessMode == certificateAccessHolderApproval;

  /// Space this batch's certificates belong to, preferring generated data.
  String get resolvedSdcSpaceId =>
      sdcSpaceId.isNotEmpty ? sdcSpaceId : batchSdcSpaceId;

  String get sdcOrgId {
    final dynamic sdc = verificationProgress['sdc'];
    if (sdc is Map) {
      return (sdc['org_id'] ??
              sdc['orgId'] ??
              sdc['schema_id'] ??
              sdc['schemaId'] ??
              '')
          .toString()
          .trim();
    }
    return '';
  }

  String get sdcSpaceId {
    final dynamic sdc = verificationProgress['sdc'];
    if (sdc is Map) {
      return (sdc['space_id'] ?? sdc['spaceId'] ?? '').toString().trim();
    }
    return '';
  }

  String get sdcSpaceType {
    final dynamic sdc = verificationProgress['sdc'];
    if (sdc is Map) {
      return (sdc['space_type'] ?? sdc['spaceType'] ?? '').toString().trim();
    }
    return '';
  }

  bool get hasGeneratedSdc => sdcOrgId.isNotEmpty || sdcSpaceId.isNotEmpty;
  bool get isWarrantyBatch => sdcSpaceType.toLowerCase() == 'warranty';
  bool get hasGeneratedReport => reportStoragePaths.isNotEmpty;
  bool get hasTerminalStatus {
    final String s = status.trim().toLowerCase();
    return s.contains('sdc_generated') ||
        s.contains('verified') ||
        s.contains('complete') ||
        s.contains('approved');
  }

  int get pending => hasGeneratedReport || hasGeneratedSdc || hasTerminalStatus
      ? 0
      : (totalUsers - verified - failed).clamp(0, totalUsers);
  int get issueCount => failed + totalSkipped + errorCount;
  bool get hasIssues => issueCount > 0;
  bool get isComplete =>
      hasGeneratedReport ||
      hasGeneratedSdc ||
      hasTerminalStatus ||
      (totalUsers > 0 && verified >= totalUsers && !hasIssues);
  bool get isAttentionNeeded => hasIssues;
  bool get isProcessing => !isComplete && !hasIssues;

  factory VerificationBatchSummary.fromJson(
    Map<String, dynamic> json, {
    String? fallbackOrgId,
  }) {
    final dynamic reportsRaw = json['report_storage_paths'];
    final List<String> reports = reportsRaw is List
        ? reportsRaw
              .map((dynamic e) => e?.toString().trim() ?? '')
              .where((String s) => s.isNotEmpty)
              .toList()
        : <String>[];
    final Map<String, dynamic> verificationProgress =
        json['verification_progress'] is Map
        ? Map<String, dynamic>.from(json['verification_progress'] as Map)
        : <String, dynamic>{};
    final bool sharedWithOrg = _readSharedWithOrg(json);

    return VerificationBatchSummary(
      batchId: (json['batch_id'] ?? json['batchId'] ?? '').toString().trim(),
      batchName: (json['batch_name'] ?? json['batchName'] ?? '')
          .toString()
          .trim(),
      orgId: (json['org_id'] ?? json['orgId'] ?? fallbackOrgId ?? '')
          .toString()
          .trim(),
      totalUsers:
          int.tryParse(
            (json['total_users'] ?? json['totalUsers'] ?? '').toString(),
          ) ??
          0,
      verified: _readIntValue(json, <String>[
        'verified',
        'verified_count',
        'verifiedCount',
        'approved',
        'approved_count',
        'approvedCount',
      ]),
      failed: _readIntValue(json, <String>[
        'failed',
        'failed_count',
        'failedCount',
        'rejected',
        'rejected_count',
        'rejectedCount',
      ]),
      totalSkipped: _readIntValue(json, <String>[
        'total_skipped',
        'totalSkipped',
        'skipped',
        'skipped_count',
        'skippedCount',
      ]),
      errorCount: _readIntValue(json, <String>[
        'error_count',
        'errors_count',
        'errors',
        'errorRows',
        'error_rows',
      ]),
      status: _readStringValue(json, <String>[
        'status',
        'batch_status',
        'batchStatus',
        'verification_status',
        'verificationStatus',
      ]).toLowerCase(),
      createdAt: (json['created_at'] ?? json['createdAt'] ?? '')
          .toString()
          .trim(),
      excelStoragePath:
          (json['excel_storage_path'] ?? json['excelStoragePath'] ?? '')
              .toString()
              .trim(),
      reportStoragePaths: reports,
      verificationProgress: verificationProgress,
      sharedWithOrg: sharedWithOrg,
      sharedAt: (json['shared_at'] ?? json['sharedAt'])?.toString().trim(),
      sharedBy: (json['shared_by'] ?? json['sharedBy'])?.toString().trim(),
      batchSdcSpaceId: (json['sdc_space_id'] ?? json['sdcSpaceId'] ?? '')
          .toString()
          .trim(),
      certificateAccessMode: _readCertificateAccessMode(json),
    );
  }
}

const String certificateAccessPublic = 'public';
const String certificateAccessHolderApproval = 'holder_approval';

String _readCertificateAccessMode(Map<String, dynamic> json) {
  return (json['certificate_access_mode'] ??
          json['certificateAccessMode'] ??
          '')
      .toString()
      .trim()
      .toLowerCase();
}

class VerificationBatchGroup {
  const VerificationBatchGroup({
    required this.orgId,
    required this.organizationName,
    required this.batches,
  });

  final String orgId;
  final String organizationName;
  final List<VerificationBatchSummary> batches;

  factory VerificationBatchGroup.fromJson(Map<String, dynamic> json) {
    final String orgId = (json['org_id'] ?? json['orgId'] ?? '')
        .toString()
        .trim();
    final dynamic batchesRaw = json['batches'];
    final List<VerificationBatchSummary> batches = batchesRaw is List
        ? batchesRaw
              .whereType<Map>()
              .map(
                (Map e) => VerificationBatchSummary.fromJson(
                  Map<String, dynamic>.from(e),
                  fallbackOrgId: orgId,
                ),
              )
              .where((VerificationBatchSummary item) => item.batchId.isNotEmpty)
              .toList()
        : const <VerificationBatchSummary>[];

    return VerificationBatchGroup(
      orgId: orgId,
      organizationName:
          (json['organization_name'] ?? json['organizationName'] ?? '')
              .toString()
              .trim(),
      batches: batches,
    );
  }
}

class RejectedListByTypeItem {
  const RejectedListByTypeItem({
    required this.verificationTypeName,
    required this.rejectedCount,
  });

  final String verificationTypeName;
  final int rejectedCount;

  factory RejectedListByTypeItem.fromJson(Map<String, dynamic> json) {
    return RejectedListByTypeItem(
      verificationTypeName:
          (json['verification_type_name'] ?? json['verificationTypeName'] ?? '')
              .toString()
              .trim(),
      rejectedCount: _readIntValue(json, const <String>[
        'rejected_count',
        'rejectedCount',
        'count',
      ]),
    );
  }
}

class RejectedListInfo {
  const RejectedListInfo({
    required this.available,
    required this.filename,
    required this.generatedAt,
    required this.totalRejectedUsers,
    required this.rejectedByType,
    required this.viewUrl,
    required this.downloadUrl,
  });

  final bool available;
  final String filename;
  final String? generatedAt;
  final int totalRejectedUsers;
  final List<RejectedListByTypeItem> rejectedByType;
  final String viewUrl;
  final String downloadUrl;

  factory RejectedListInfo.fromJson(Map<String, dynamic> json) {
    final dynamic rejectedRaw = json['rejected_by_type'];
    final List<RejectedListByTypeItem> rejectedByType = rejectedRaw is List
        ? rejectedRaw
              .whereType<Map>()
              .map(
                (Map e) => RejectedListByTypeItem.fromJson(
                  Map<String, dynamic>.from(e),
                ),
              )
              .toList()
        : const <RejectedListByTypeItem>[];
    final bool available =
        json['available'] == true ||
        json['available']?.toString().trim().toLowerCase() == 'true';

    return RejectedListInfo(
      available: available,
      filename: (json['filename'] ?? '').toString().trim(),
      generatedAt: (json['generated_at'] ?? json['generatedAt'])
          ?.toString()
          .trim(),
      totalRejectedUsers: _readIntValue(json, const <String>[
        'total_rejected_users',
        'totalRejectedUsers',
        'total',
      ]),
      rejectedByType: rejectedByType,
      viewUrl: (json['view_url'] ?? json['viewUrl'] ?? '').toString().trim(),
      downloadUrl: (json['download_url'] ?? json['downloadUrl'] ?? '')
          .toString()
          .trim(),
    );
  }
}

class VerificationBatchDetailResponse {
  const VerificationBatchDetailResponse({
    required this.batchId,
    required this.batchName,
    required this.batchType,
    required this.description,
    required this.industryTypes,
    required this.verificationTypes,
    required this.credentialVisibility,
    required this.totalUsers,
    required this.verificationProgress,
    required this.users,
    required this.excelStoragePath,
    required this.reportStoragePaths,
    required this.sharedWithOrg,
    required this.sharedAt,
    required this.sharedBy,
    required this.canGenerateSdc,
    required this.rejectedList,
    this.certificateAccessMode = '',
  });

  final String batchId;
  final String batchName;
  final String batchType;
  final String description;
  final List<String> industryTypes;
  final List<String> verificationTypes;
  final String credentialVisibility;
  final int totalUsers;
  final Map<String, dynamic> verificationProgress;
  final List<VerificationUser> users;
  final String excelStoragePath;
  final List<String> reportStoragePaths;
  final bool sharedWithOrg;
  final String? sharedAt;
  final String? sharedBy;
  final bool canGenerateSdc;
  final RejectedListInfo? rejectedList;

  /// `public` | `holder_approval`; empty from older backends.
  final String certificateAccessMode;

  bool get isHolderApprovalGated =>
      certificateAccessMode == certificateAccessHolderApproval;

  String get sdcOrgId {
    final dynamic sdc = verificationProgress['sdc'];
    if (sdc is Map) {
      return (sdc['org_id'] ??
              sdc['orgId'] ??
              sdc['schema_id'] ??
              sdc['schemaId'] ??
              '')
          .toString()
          .trim();
    }
    return '';
  }

  String get sdcSpaceId {
    final dynamic sdc = verificationProgress['sdc'];
    if (sdc is Map) {
      return (sdc['space_id'] ?? sdc['spaceId'] ?? '').toString().trim();
    }
    return '';
  }

  String get sdcSpaceType {
    final dynamic sdc = verificationProgress['sdc'];
    if (sdc is Map) {
      return (sdc['space_type'] ?? sdc['spaceType'] ?? '').toString().trim();
    }
    return '';
  }

  bool get hasGeneratedSdc {
    final dynamic sdc = verificationProgress['sdc'];
    final Map<String, dynamic> nestedSdc = sdc is Map
        ? Map<String, dynamic>.from(sdc)
        : <String, dynamic>{};
    final String status = _readFirstString(
      <String, dynamic>{...verificationProgress, ...nestedSdc},
      const <String>['sdc_status', 'sdcStatus', 'status'],
    ).toLowerCase();
    return sdcOrgId.isNotEmpty ||
        sdcSpaceId.isNotEmpty ||
        status == 'draft_created' ||
        status == 'sdc_generated';
  }

  /// The holder-sharing API is available once the batch reports any SDC
  /// status. Generation may still be incomplete, in which case the API marks
  /// individual rows as not generated instead of the app guessing locally.
  bool get hasSdcStatus {
    final dynamic sdc = verificationProgress['sdc'];
    final Map<String, dynamic> nested = sdc is Map
        ? Map<String, dynamic>.from(sdc)
        : <String, dynamic>{};
    return _readFirstString(
      <String, dynamic>{...verificationProgress, ...nested},
      const <String>['sdc_status', 'sdcStatus', 'status'],
    ).isNotEmpty;
  }

  List<String> get sdcCertificateIds {
    final Set<String> ids = <String>{};
    void addFrom(dynamic raw) {
      ids.addAll(_readStringList(raw));
    }

    addFrom(verificationProgress['certificate_ids']);
    addFrom(verificationProgress['certificateIds']);
    addFrom(verificationProgress['public_ids']);
    final dynamic sdc = verificationProgress['sdc'];
    if (sdc is Map) {
      final Map<String, dynamic> sdcJson = Map<String, dynamic>.from(sdc);
      addFrom(sdcJson['certificate_ids']);
      addFrom(sdcJson['certificateIds']);
      addFrom(sdcJson['public_ids']);
      addFrom(sdcJson['publicIds']);
      final String direct = _readFirstString(sdcJson, const <String>[
        'public_id',
        'publicId',
        'certificate_id',
        'certificateId',
        'certificate_public_id',
        'certificatePublicId',
      ]);
      if (direct.isNotEmpty) ids.add(direct);
    }
    for (final VerificationUser user in users) {
      if (user.publicId.trim().isNotEmpty) ids.add(user.publicId.trim());
    }
    return ids.toList();
  }

  bool get isWarrantyBatch {
    final String type = batchType.trim().toLowerCase();
    if (type.isNotEmpty) return type == 'warranty';
    return sdcSpaceType.toLowerCase() == 'warranty';
  }

  /// Returns a copy with a different set of users.
  VerificationBatchDetailResponse copyWith({List<VerificationUser>? users}) {
    return VerificationBatchDetailResponse(
      batchId: batchId,
      batchName: batchName,
      batchType: batchType,
      description: description,
      industryTypes: industryTypes,
      verificationTypes: verificationTypes,
      credentialVisibility: credentialVisibility,
      totalUsers: totalUsers,
      verificationProgress: verificationProgress,
      users: users ?? this.users,
      excelStoragePath: excelStoragePath,
      reportStoragePaths: reportStoragePaths,
      sharedWithOrg: sharedWithOrg,
      sharedAt: sharedAt,
      sharedBy: sharedBy,
      canGenerateSdc: canGenerateSdc,
      rejectedList: rejectedList,
      certificateAccessMode: certificateAccessMode,
    );
  }

  factory VerificationBatchDetailResponse.fromJson(Map<String, dynamic> json) {
    final dynamic reportsRaw = json['report_storage_paths'];
    final List<String> reports = reportsRaw is List
        ? reportsRaw
              .map((dynamic e) => e?.toString().trim() ?? '')
              .where((String s) => s.isNotEmpty)
              .toList()
        : <String>[];
    final dynamic industryRaw = json['industry_type'];
    final List<String> industries = industryRaw is List
        ? industryRaw
              .map((dynamic e) => e?.toString().trim() ?? '')
              .where((String s) => s.isNotEmpty)
              .toList()
        : <String>[];
    final dynamic typesRaw = json['verification_types'];
    final List<String> types = typesRaw is List
        ? typesRaw
              .map((dynamic e) => e?.toString().trim() ?? '')
              .where((String s) => s.isNotEmpty)
              .toList()
        : <String>[];
    final dynamic usersRaw = json['users'];
    final List<VerificationUser> users = usersRaw is List
        ? usersRaw
              .whereType<Map>()
              .map(
                (Map e) =>
                    VerificationUser.fromJson(Map<String, dynamic>.from(e)),
              )
              .toList()
        : const <VerificationUser>[];
    final bool sharedWithOrg = _readSharedWithOrg(json);
    final dynamic rejectedRaw = json['rejected_list'];
    final RejectedListInfo? rejectedList = rejectedRaw is Map
        ? RejectedListInfo.fromJson(Map<String, dynamic>.from(rejectedRaw))
        : null;

    return VerificationBatchDetailResponse(
      batchId: (json['batch_id'] ?? json['batchId'] ?? '').toString().trim(),
      batchName: (json['batch_name'] ?? json['batchName'] ?? '')
          .toString()
          .trim(),
      batchType: (json['batch_type'] ?? json['batchType'] ?? '')
          .toString()
          .trim(),
      description: (json['description'] ?? '').toString().trim(),
      industryTypes: industries,
      verificationTypes: types,
      credentialVisibility: (json['credential_visibility'] ?? '')
          .toString()
          .trim(),
      totalUsers:
          int.tryParse(
            (json['total_users'] ?? json['totalUsers'] ?? '').toString(),
          ) ??
          users.length,
      verificationProgress: json['verification_progress'] is Map
          ? Map<String, dynamic>.from(json['verification_progress'] as Map)
          : <String, dynamic>{},
      users: users,
      excelStoragePath:
          (json['excel_storage_path'] ?? json['excelStoragePath'] ?? '')
              .toString()
              .trim(),
      reportStoragePaths: reports,
      sharedWithOrg: sharedWithOrg,
      sharedAt: (json['shared_at'] ?? json['sharedAt'])?.toString().trim(),
      sharedBy: (json['shared_by'] ?? json['sharedBy'])?.toString().trim(),
      canGenerateSdc:
          json['can_generate_sdc'] == true ||
          json['canGenerateSdc'] == true ||
          json['can_generate_sdc']?.toString().trim().toLowerCase() == 'true' ||
          json['canGenerateSdc']?.toString().trim().toLowerCase() == 'true',
      rejectedList: rejectedList,
      certificateAccessMode: _readCertificateAccessMode(json),
    );
  }
}

class VerificationCategory {
  const VerificationCategory({
    required this.id,
    required this.categoryName,
    required this.warrantySupport,
    required this.description,
  });

  final String id;
  final String categoryName;
  final String warrantySupport;
  final String description;

  bool get supportsWarranty {
    final String v = warrantySupport.trim().toLowerCase();
    if (v.isEmpty) return false;
    // Treat only explicit negatives as false; backend often sends
    // strings like "enabled"/"available"/"supported".
    const Set<String> falsey = <String>{
      'false',
      '0',
      'no',
      'none',
      'unsupported',
      'not_supported',
      'disabled',
      'disable',
      'na',
      'n/a',
    };
    return !falsey.contains(v);
  }

  factory VerificationCategory.fromJson(Map<String, dynamic> json) {
    final dynamic rawWarranty = json['warranty_support'];
    final String warranty = rawWarranty is bool
        ? (rawWarranty ? 'true' : 'false')
        : (rawWarranty ?? '').toString();
    return VerificationCategory(
      id: (json['id'] ?? '').toString(),
      categoryName: (json['category_name'] ?? '').toString(),
      warrantySupport: warranty,
      description: (json['description'] ?? '').toString(),
    );
  }
}

class VerificationIndustryType {
  const VerificationIndustryType({
    required this.name,
    required this.warrantySupport,
  });

  final String name;
  final String warrantySupport;

  bool get supportsWarranty {
    final String v = warrantySupport.trim().toLowerCase();
    if (v.isEmpty) return false;
    return v != 'disabled' &&
        v != 'false' &&
        v != '0' &&
        v != 'no' &&
        v != 'none' &&
        v != 'unsupported' &&
        v != 'not_supported';
  }

  factory VerificationIndustryType.fromJson(Map<String, dynamic> json) {
    final dynamic rawWarranty = json['warranty_support'];
    final String warranty = rawWarranty is bool
        ? (rawWarranty ? 'true' : 'false')
        : (rawWarranty ?? '').toString();
    return VerificationIndustryType(
      name: (json['name'] ?? '').toString(),
      warrantySupport: warranty,
    );
  }
}

class WarrantyBatchProduct {
  const WarrantyBatchProduct({
    required this.id,
    required this.publicId,
    required this.productName,
    required this.category,
    required this.serialNumber,
    required this.purchaseDate,
    required this.warrantyStartDate,
    required this.warrantyEndDate,
    required this.warrantyStatus,
    required this.reason,
  });

  final String id;
  final String publicId;
  final String productName;
  final String category;
  final String serialNumber;
  final String purchaseDate;
  final String warrantyStartDate;
  final String warrantyEndDate;
  final String warrantyStatus;
  final String? reason;

  factory WarrantyBatchProduct.fromJson(Map<String, dynamic> json) {
    String readString(dynamic v) => (v ?? '').toString().trim();

    return WarrantyBatchProduct(
      id: readString(json['id']),
      publicId: _readFirstString(json, const <String>[
        'public_id',
        'publicId',
        'certificate_id',
        'certificateId',
        'certificate_public_id',
        'certificatePublicId',
        'sdc_public_id',
        'sdcPublicId',
      ]),
      productName: readString(
        json['product_name'] ?? json['productName'] ?? json['name'],
      ),
      category: readString(json['category'] ?? json['category_name']),
      serialNumber: readString(
        json['serial_number'] ?? json['serialNumber'] ?? json['serial'],
      ),
      purchaseDate: readString(json['purchase_date'] ?? json['purchaseDate']),
      warrantyStartDate: readString(
        json['warranty_start_date'] ?? json['warrantyStartDate'],
      ),
      warrantyEndDate: readString(
        json['warranty_end_date'] ?? json['warrantyEndDate'],
      ),
      warrantyStatus: readString(
        json['warranty_status'] ?? json['status'] ?? json['approval_status'],
      ),
      reason: json['reason']?.toString(),
    );
  }
}

class WarrantySerialReservationRow {
  const WarrantySerialReservationRow({
    required this.row,
    required this.customerName,
    required this.modelNo,
    required this.serialNo,
  });

  final int row;
  final String customerName;
  final String modelNo;
  final String serialNo;

  factory WarrantySerialReservationRow.fromJson(Map<String, dynamic> json) {
    return WarrantySerialReservationRow(
      row: int.tryParse((json['row'] ?? '').toString()) ?? 0,
      customerName: (json['customer_name'] ?? json['customerName'] ?? '')
          .toString()
          .trim(),
      modelNo: (json['model_no'] ?? json['modelNo'] ?? '').toString().trim(),
      serialNo: (json['serial_no'] ?? json['serialNo'] ?? '').toString().trim(),
    );
  }
}

class WarrantySerialReservationResponse {
  const WarrantySerialReservationResponse({
    required this.totalReserved,
    required this.totalSkipped,
    required this.rows,
    required this.skipped,
  });

  final int totalReserved;
  final int totalSkipped;
  final List<WarrantySerialReservationRow> rows;
  final List<String> skipped;

  factory WarrantySerialReservationResponse.fromJson(
    Map<String, dynamic> json,
  ) {
    final dynamic rowsRaw = json['rows'];
    final dynamic skippedRaw = json['skipped'];
    return WarrantySerialReservationResponse(
      totalReserved:
          int.tryParse(
            (json['total_reserved'] ?? json['totalReserved'] ?? '').toString(),
          ) ??
          0,
      totalSkipped:
          int.tryParse(
            (json['total_skipped'] ?? json['totalSkipped'] ?? '').toString(),
          ) ??
          0,
      rows: rowsRaw is List
          ? rowsRaw
                .whereType<Map>()
                .map(
                  (Map e) => WarrantySerialReservationRow.fromJson(
                    Map<String, dynamic>.from(e),
                  ),
                )
                .toList()
          : const <WarrantySerialReservationRow>[],
      skipped: skippedRaw is List
          ? skippedRaw
                .map((dynamic e) => e?.toString().trim() ?? '')
                .where((String s) => s.isNotEmpty)
                .toList()
          : <String>[],
    );
  }
}

class WarrantyBatchStatusResponse {
  const WarrantyBatchStatusResponse({
    required this.batchId,
    required this.total,
    required this.pending,
    required this.approved,
    required this.rejected,
    required this.products,
    required this.certificateIds,
    required this.sharedWithOrg,
    required this.sharedAt,
    required this.done,
    required this.ready,
    required this.stalled,
    required this.stalledReason,
    required this.sdcStatus,
  });

  final String batchId;
  final int total;
  final int pending;
  final int approved;
  final int rejected;
  final List<WarrantyBatchProduct> products;
  final List<String> certificateIds;
  final bool sharedWithOrg;
  final String? sharedAt;
  final bool done;
  final int ready;
  final bool stalled;
  final String? stalledReason;
  final String sdcStatus;

  factory WarrantyBatchStatusResponse.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> summary = json['summary'] is Map
        ? Map<String, dynamic>.from(json['summary'] as Map)
        : <String, dynamic>{};
    final dynamic productsRaw =
        json['products'] ?? json['warranty_products'] ?? json['items'];
    final List<WarrantyBatchProduct> products = productsRaw is List
        ? productsRaw
              .whereType<Map>()
              .map(
                (Map e) =>
                    WarrantyBatchProduct.fromJson(Map<String, dynamic>.from(e)),
              )
              .toList()
        : const <WarrantyBatchProduct>[];
    final Set<String> certificateIds = <String>{};
    void addCertificateIds(dynamic raw) {
      certificateIds.addAll(_readStringList(raw));
    }

    addCertificateIds(json['certificate_ids']);
    addCertificateIds(json['certificateIds']);
    addCertificateIds(json['public_ids']);
    addCertificateIds(json['publicIds']);
    addCertificateIds(summary['certificate_ids']);
    addCertificateIds(summary['certificateIds']);
    final dynamic sdcRaw = json['sdc'] ?? json['verification_progress'];
    if (sdcRaw is Map) {
      final Map<String, dynamic> sdc = Map<String, dynamic>.from(sdcRaw);
      final dynamic nestedSdc = sdc['sdc'];
      addCertificateIds(sdc['certificate_ids']);
      addCertificateIds(sdc['certificateIds']);
      addCertificateIds(sdc['public_ids']);
      if (nestedSdc is Map) {
        final Map<String, dynamic> nested = Map<String, dynamic>.from(
          nestedSdc,
        );
        addCertificateIds(nested['certificate_ids']);
        addCertificateIds(nested['certificateIds']);
        addCertificateIds(nested['public_ids']);
      }
    }
    final bool sharedWithOrg = _readSharedWithOrg(json);
    final bool done =
        (json['done'] ?? summary['done']) == true ||
        (json['done']?.toString().trim().toLowerCase() == 'true');
    final int ready =
        int.tryParse((json['ready'] ?? summary['ready'] ?? '').toString()) ?? 0;
    final bool stalled =
        (json['stalled'] ?? summary['stalled']) == true ||
        (json['stalled']?.toString().trim().toLowerCase() == 'true');
    final String? stalledReason =
        (json['stalled_reason'] ??
                json['stalledReason'] ??
                summary['stalled_reason'] ??
                summary['stalledReason'])
            ?.toString()
            .trim();
    final String sdcStatus =
        (json['sdc_status'] ??
                json['sdcStatus'] ??
                summary['sdc_status'] ??
                summary['sdcStatus'] ??
                '')
            .toString()
            .trim();

    int readCount(List<String> keys, int fallback) {
      for (final String key in keys) {
        final dynamic raw = json[key] ?? summary[key];
        final int? parsed = int.tryParse((raw ?? '').toString());
        if (parsed != null) return parsed;
      }
      return fallback;
    }

    return WarrantyBatchStatusResponse(
      batchId: (json['batch_id'] ?? json['batchId'] ?? '').toString().trim(),
      total: readCount(<String>['total', 'count'], products.length),
      pending: readCount(<String>['pending', 'pending_count'], 0),
      approved: readCount(<String>['approved', 'approved_count'], 0),
      rejected: readCount(<String>['rejected', 'rejected_count'], 0),
      products: products,
      certificateIds: certificateIds.toList(),
      sharedWithOrg: sharedWithOrg,
      sharedAt: (json['shared_at'] ?? json['sharedAt'])?.toString().trim(),
      done: done,
      ready: ready,
      stalled: stalled,
      stalledReason: stalledReason?.isEmpty == true ? null : stalledReason,
      sdcStatus: sdcStatus,
    );
  }
}

class SdcGenerateResponse {
  const SdcGenerateResponse({
    required this.batchId,
    required this.recordsSent,
    required this.createdAt,
    required this.spaceType,
    required this.spaceId,
    required this.sdcStatus,
    required this.dhiwayStatus,
    required this.dhiwayResponse,
    required this.issuedCount,
    required this.issuePending,
    this.schemaMappingWarnings = const <String>[],
  });

  final String batchId;
  final int recordsSent;
  final String createdAt;
  final String spaceType;
  final String spaceId;
  final String sdcStatus;
  final int dhiwayStatus;
  final Map<String, dynamic> dhiwayResponse;
  final int issuedCount;
  final bool issuePending;

  /// Advisory notes from dynamic-schema mapping (e.g. fields not in the
  /// credential).
  final List<String> schemaMappingWarnings;

  factory SdcGenerateResponse.fromJson(Map<String, dynamic> json) {
    final dynamic dhiwayResponseRaw = json['dhiway_response'];
    final dynamic warningsRaw = json['schema_mapping_warnings'];
    return SdcGenerateResponse(
      batchId: (json['batch_id'] ?? json['batchId'] ?? '').toString().trim(),
      recordsSent:
          int.tryParse(
            (json['records_sent'] ?? json['recordsSent'] ?? '').toString(),
          ) ??
          0,
      createdAt: (json['created_at'] ?? json['createdAt'] ?? '')
          .toString()
          .trim(),
      spaceType: (json['space_type'] ?? json['spaceType'] ?? '')
          .toString()
          .trim(),
      spaceId: (json['space_id'] ?? json['spaceId'] ?? '').toString().trim(),
      sdcStatus: (json['sdc_status'] ?? json['sdcStatus'] ?? '')
          .toString()
          .trim(),
      dhiwayStatus:
          int.tryParse(
            (json['dhiway_status'] ?? json['dhiwayStatus'] ?? '').toString(),
          ) ??
          0,
      dhiwayResponse: dhiwayResponseRaw is Map
          ? Map<String, dynamic>.from(dhiwayResponseRaw)
          : <String, dynamic>{},
      issuedCount:
          int.tryParse(
            (json['issued_count'] ?? json['issuedCount'] ?? '').toString(),
          ) ??
          0,
      issuePending:
          (json['issue_pending'] ?? json['issuePending']) == true ||
          (json['issue_pending']?.toString().trim().toLowerCase() == 'true'),
      schemaMappingWarnings: warningsRaw is List
          ? warningsRaw
                .map((dynamic e) => e?.toString().trim() ?? '')
                .where((String e) => e.isNotEmpty)
                .toList()
          : const <String>[],
    );
  }
}

class VerificationTemplate {
  const VerificationTemplate({
    required this.id,
    required this.templateName,
    required this.verificationTypes,
    required this.jsonData,
    required this.htmlCode,
    required this.version,
  });

  final String id;
  final String templateName;
  final List<String> verificationTypes;
  final Map<String, dynamic> jsonData;
  final String htmlCode;
  final int version;

  factory VerificationTemplate.fromJson(Map<String, dynamic> json) {
    final dynamic typesRaw = json['verification_types'];
    final List<String> types = typesRaw is List
        ? typesRaw
              .map((dynamic e) => e?.toString().trim() ?? '')
              .where((String e) => e.isNotEmpty)
              .toList()
        : <String>[];
    final dynamic dataRaw = json['json_data'];
    final Map<String, dynamic> data = dataRaw is Map
        ? Map<String, dynamic>.from(dataRaw)
        : <String, dynamic>{};

    return VerificationTemplate(
      id: (json['id'] ?? '').toString(),
      templateName: (json['template_name'] ?? '').toString(),
      verificationTypes: types,
      jsonData: data,
      htmlCode: (json['html_code'] ?? '').toString(),
      version: int.tryParse((json['version'] ?? '').toString()) ?? 0,
    );
  }
}

class BulkUploadSuccessUser {
  const BulkUploadSuccessUser({
    required this.row,
    required this.userId,
    required this.email,
    required this.phoneNumber,
    required this.fullName,
    required this.extracted,
    required this.token,
    required this.inviteLink,
  });

  final int row;
  final String userId;
  final String email;
  final String phoneNumber;
  final String fullName;
  final Map<String, dynamic> extracted;
  final String token;
  final String inviteLink;

  factory BulkUploadSuccessUser.fromJson(Map<String, dynamic> json) {
    final String productName =
        (json['product_name'] ?? json['productName'] ?? json['name'] ?? '')
            .toString();
    return BulkUploadSuccessUser(
      row: int.tryParse((json['row'] ?? '').toString()) ?? 0,
      userId: (json['user_id'] ?? json['id'] ?? '').toString(),
      email: (json['email'] ?? json['contact_email'] ?? '').toString(),
      phoneNumber:
          (json['phone_number'] ?? json['phone'] ?? json['contact_phone'] ?? '')
              .toString(),
      fullName: (json['full_name'] ?? productName).toString(),
      extracted: json['extracted'] is Map
          ? Map<String, dynamic>.from(json['extracted'] as Map)
          : const <String, dynamic>{},
      token: (json['token'] ?? json['invite_token'] ?? '').toString(),
      inviteLink: (json['invite_link'] ?? json['link'] ?? '').toString(),
    );
  }
}

class BulkUploadSkippedUser {
  const BulkUploadSkippedUser({
    required this.row,
    required this.reason,
    this.file = '',
  });

  final int row;
  final String reason;

  /// Present for document OCR uploads (`holder-<n>.jpg`); row is used by
  /// spreadsheet uploads instead.
  final String file;

  factory BulkUploadSkippedUser.fromJson(Map<String, dynamic> json) {
    return BulkUploadSkippedUser(
      row: int.tryParse((json['row'] ?? '').toString()) ?? 0,
      reason: (json['reason'] ?? '').toString(),
      file: (json['file'] ?? '').toString().trim(),
    );
  }
}

class BulkUploadErrorRow {
  const BulkUploadErrorRow({
    required this.row,
    required this.field,
    required this.error,
    this.file = '',
  });

  /// Excel row for spreadsheet uploads; 0 for document (OCR) uploads.
  final int row;
  final String field;

  /// May be `Schema field error(s): …` for schema-configured batches.
  final String error;

  /// Source filename for OCR document-level errors.
  final String file;

  /// Field name for people (`phone_number` → `Phone number`).
  String get fieldLabel {
    final String f = field.trim().replaceAll('_', ' ');
    return f.isEmpty ? '' : '${f[0].toUpperCase()}${f.substring(1)}';
  }

  /// [error] with backend field names reworded (`phone_number` → "phone
  /// number").
  String get displayError => friendlyFieldText(error);

  /// `#3 ` / `scan.jpg ` prefix for compact error lists.
  String get sourceLabel {
    if (file.isNotEmpty) return '$file ';
    if (row > 0) return '#$row ';
    return '';
  }

  factory BulkUploadErrorRow.fromJson(Map<String, dynamic> json) {
    return BulkUploadErrorRow(
      row: int.tryParse((json['row'] ?? '').toString()) ?? 0,
      field: (json['field'] ?? '').toString(),
      error: (json['error'] ?? '').toString(),
      file: (json['file'] ?? '').toString().trim(),
    );
  }
}

class BulkUploadResponse {
  const BulkUploadResponse({
    required this.message,
    required this.batchId,
    required this.entityType,
    required this.totalUploaded,
    required this.totalSkipped,
    required this.successfulUsers,
    required this.skippedUsers,
    required this.errors,
  });

  final String message;
  final String batchId;
  final String entityType;
  final int totalUploaded;
  final int totalSkipped;
  final List<BulkUploadSuccessUser> successfulUsers;
  final List<BulkUploadSkippedUser> skippedUsers;
  final List<BulkUploadErrorRow> errors;

  factory BulkUploadResponse.fromJson(Map<String, dynamic> json) {
    final dynamic successRaw = json['successful_users'];
    final dynamic skippedRaw = json['skipped_users'];
    final dynamic errorsRaw = json['errors'];

    return BulkUploadResponse(
      message: (json['message'] ?? '').toString(),
      batchId: (json['batch_id'] ?? '').toString(),
      entityType: (json['entity_type'] ?? json['entityType'] ?? '').toString(),
      totalUploaded:
          int.tryParse((json['total_uploaded'] ?? '').toString()) ?? 0,
      totalSkipped: int.tryParse((json['total_skipped'] ?? '').toString()) ?? 0,
      successfulUsers: successRaw is List
          ? successRaw
                .whereType<Map>()
                .map(
                  (Map e) => BulkUploadSuccessUser.fromJson(
                    Map<String, dynamic>.from(e),
                  ),
                )
                .toList()
          : const <BulkUploadSuccessUser>[],
      skippedUsers: skippedRaw is List
          ? skippedRaw
                .whereType<Map>()
                .map(
                  (Map e) => BulkUploadSkippedUser.fromJson(
                    Map<String, dynamic>.from(e),
                  ),
                )
                .toList()
          : const <BulkUploadSkippedUser>[],
      errors: errorsRaw is List
          ? errorsRaw
                .whereType<Map>()
                .map(
                  (Map e) =>
                      BulkUploadErrorRow.fromJson(Map<String, dynamic>.from(e)),
                )
                .toList()
          : const <BulkUploadErrorRow>[],
    );
  }
}

class SingleHumanUploadResponse {
  const SingleHumanUploadResponse({
    required this.message,
    required this.entityId,
    required this.entityType,
    required this.inviteToken,
    required this.inviteLink,
  });

  final String message;
  final String entityId;
  final String entityType;
  final String inviteToken;
  final String inviteLink;

  factory SingleHumanUploadResponse.fromJson(Map<String, dynamic> json) {
    return SingleHumanUploadResponse(
      message: (json['message'] ?? '').toString(),
      entityId: (json['entity_id'] ?? '').toString(),
      entityType: (json['entity_type'] ?? '').toString(),
      inviteToken: (json['invite_token'] ?? '').toString(),
      inviteLink: (json['invite_link'] ?? '').toString(),
    );
  }
}

class SingleProductUploadResponse {
  const SingleProductUploadResponse({
    required this.message,
    required this.entityId,
    required this.entityType,
    required this.inviteToken,
    required this.inviteLink,
  });

  final String message;
  final String entityId;
  final String entityType;
  final String inviteToken;
  final String inviteLink;

  factory SingleProductUploadResponse.fromJson(Map<String, dynamic> json) {
    return SingleProductUploadResponse(
      message: (json['message'] ?? '').toString(),
      entityId: (json['entity_id'] ?? '').toString(),
      entityType: (json['entity_type'] ?? '').toString(),
      inviteToken: (json['invite_token'] ?? '').toString(),
      inviteLink: (json['invite_link'] ?? '').toString(),
    );
  }
}

class GenerateCertificateResponse {
  const GenerateCertificateResponse({
    required this.message,
    required this.pdfUrl,
    required this.qrCodeData,
  });

  final String message;
  final String pdfUrl;
  final String qrCodeData;

  factory GenerateCertificateResponse.fromJson(Map<String, dynamic> json) {
    return GenerateCertificateResponse(
      message: (json['message'] ?? '').toString(),
      pdfUrl: (json['pdf_url'] ?? '').toString(),
      qrCodeData: (json['qr_code_data'] ?? '').toString(),
    );
  }
}

class UploadPhotoResponse {
  const UploadPhotoResponse({required this.message, required this.photoUrl});

  final String message;
  final String photoUrl;

  factory UploadPhotoResponse.fromJson(Map<String, dynamic> json) {
    return UploadPhotoResponse(
      message: (json['message'] ?? '').toString(),
      photoUrl: (json['photo_url'] ?? '').toString(),
    );
  }
}

class OcrPhotoUploadResponse {
  const OcrPhotoUploadResponse({
    required this.message,
    required this.photoUrl,
    required this.batchUserId,
    required this.documentId,
    required this.version,
  });

  final String message;
  final String photoUrl;
  final String batchUserId;
  final String documentId;
  final int version;

  factory OcrPhotoUploadResponse.fromJson(Map<String, dynamic> json) {
    return OcrPhotoUploadResponse(
      message: (json['message'] ?? '').toString(),
      photoUrl: (json['photo_url'] ?? '').toString(),
      batchUserId: (json['batch_user_id'] ?? '').toString(),
      documentId: (json['document_id'] ?? '').toString(),
      version: int.tryParse((json['version'] ?? '').toString()) ?? 0,
    );
  }
}

class OcrPhotoUploadResult {
  const OcrPhotoUploadResult({
    required this.batchUserId,
    required this.photoUrl,
    required this.documentId,
    required this.version,
  });

  final String batchUserId;
  final String photoUrl;
  final String documentId;
  final int version;

  factory OcrPhotoUploadResult.fromJson(Map<String, dynamic> json) {
    return OcrPhotoUploadResult(
      batchUserId: (json['batch_user_id'] ?? '').toString(),
      photoUrl: (json['photo_url'] ?? '').toString(),
      documentId: (json['document_id'] ?? '').toString(),
      version: int.tryParse((json['version'] ?? '').toString()) ?? 0,
    );
  }
}

class OcrPhotoUploadError {
  const OcrPhotoUploadError({required this.batchUserId, required this.error});

  final String batchUserId;
  final String error;

  factory OcrPhotoUploadError.fromJson(Map<String, dynamic> json) {
    return OcrPhotoUploadError(
      batchUserId: (json['batch_user_id'] ?? '').toString(),
      error: (json['error'] ?? '').toString(),
    );
  }
}

class BulkOcrPhotoUploadResponse {
  const BulkOcrPhotoUploadResponse({
    required this.message,
    required this.totalRequested,
    required this.totalSucceeded,
    required this.totalFailed,
    required this.successfulUsers,
    required this.failedUsers,
  });

  final String message;
  final int totalRequested;
  final int totalSucceeded;
  final int totalFailed;
  final List<OcrPhotoUploadResult> successfulUsers;
  final List<OcrPhotoUploadError> failedUsers;

  factory BulkOcrPhotoUploadResponse.fromJson(Map<String, dynamic> json) {
    final dynamic successRaw = json['successful_users'];
    final dynamic failedRaw = json['failed_users'];
    return BulkOcrPhotoUploadResponse(
      message: (json['message'] ?? '').toString(),
      totalRequested:
          int.tryParse((json['total_requested'] ?? '').toString()) ?? 0,
      totalSucceeded:
          int.tryParse((json['total_succeeded'] ?? '').toString()) ?? 0,
      totalFailed: int.tryParse((json['total_failed'] ?? '').toString()) ?? 0,
      successfulUsers: successRaw is List
          ? successRaw
                .whereType<Map>()
                .map(
                  (Map e) => OcrPhotoUploadResult.fromJson(
                    Map<String, dynamic>.from(e),
                  ),
                )
                .toList()
          : const <OcrPhotoUploadResult>[],
      failedUsers: failedRaw is List
          ? failedRaw
                .whereType<Map>()
                .map(
                  (Map e) => OcrPhotoUploadError.fromJson(
                    Map<String, dynamic>.from(e),
                  ),
                )
                .toList()
          : const <OcrPhotoUploadError>[],
    );
  }
}

class UploadDocumentResponse {
  const UploadDocumentResponse({
    required this.message,
    required this.documentId,
    required this.documentUrl,
    required this.version,
  });

  final String message;
  final String documentId;
  final String documentUrl;
  final int version;

  factory UploadDocumentResponse.fromJson(Map<String, dynamic> json) {
    return UploadDocumentResponse(
      message: (json['message'] ?? '').toString(),
      documentId: (json['document_id'] ?? '').toString(),
      documentUrl: (json['document_url'] ?? '').toString(),
      version: int.tryParse((json['version'] ?? '').toString()) ?? 0,
    );
  }
}

class SdcRecord {
  const SdcRecord({
    required this.id,
    required this.revoked,
    required this.uniqueIdValue,
    required this.edited,
    required this.anchorTime,
    required this.latest,
    required this.publicId,
    required this.title,
    required this.recipients,
    required this.active,
    required this.expires,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final bool revoked;
  final String uniqueIdValue;
  final bool edited;
  final String? anchorTime;
  final bool latest;
  final String publicId;
  final String title;
  final List<String> recipients;
  final bool active;
  final String? expires;
  final String createdAt;
  final String updatedAt;

  factory SdcRecord.fromJson(Map<String, dynamic> json) {
    return SdcRecord(
      id: (json['id'] ?? '').toString(),
      revoked: json['revoked'] == true,
      uniqueIdValue: (json['uniqueIdValue'] ?? json['unique_id_value'] ?? '')
          .toString(),
      edited: json['edited'] == true,
      anchorTime: json['anchorTime']?.toString(),
      latest: json['latest'] == true,
      publicId: (json['publicId'] ?? json['public_id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      recipients: _readStringList(json['recipients']),
      active: json['active'] == true,
      expires: json['expires']?.toString(),
      createdAt: (json['createdAt'] ?? json['created_at'] ?? '').toString(),
      updatedAt: (json['updatedAt'] ?? json['updated_at'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'revoked': revoked,
    'uniqueIdValue': uniqueIdValue,
    'edited': edited,
    'anchorTime': anchorTime,
    'latest': latest,
    'publicId': publicId,
    'title': title,
    'recipients': recipients,
    'active': active,
    'expires': expires,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };
}

class SdcRecordsResponse {
  const SdcRecordsResponse({
    required this.count,
    required this.page,
    required this.pageSize,
    required this.records,
    required this.instanceKey,
  });

  final int count;
  final int page;
  final int pageSize;
  final List<SdcRecord> records;
  final String instanceKey;

  factory SdcRecordsResponse.fromJson(Map<String, dynamic> json) {
    final dynamic rawRecords =
        json['records'] ?? json['data'] ?? const <dynamic>[];
    final Iterable<dynamic> items = rawRecords is List
        ? rawRecords
        : const <dynamic>[];
    return SdcRecordsResponse(
      count: _readInt(json['count']),
      page: _readInt(json['page'], fallback: 1),
      pageSize: _readInt(json['pageSize'] ?? json['page_size'], fallback: 30),
      records: items
          .whereType<Map>()
          .map((Map e) => SdcRecord.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      instanceKey: (json['instanceKey'] ?? json['instance_key'] ?? '')
          .toString(),
    );
  }
}

class SdcRecordDetailResponse {
  const SdcRecordDetailResponse({
    required this.publicId,
    required this.pdfUrl,
    required this.verifyUrl,
    required this.credential,
  });

  final String publicId;
  final String pdfUrl;
  final String verifyUrl;
  final dynamic credential;

  factory SdcRecordDetailResponse.fromJson(Map<String, dynamic> json) {
    return SdcRecordDetailResponse(
      publicId: (json['public_id'] ?? json['publicId'] ?? '').toString(),
      pdfUrl: (json['pdf'] ?? json['pdf_url'] ?? '').toString(),
      verifyUrl: (json['verify'] ?? json['verify_url'] ?? '').toString(),
      credential: json['credential'],
    );
  }
}

int _readInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}
