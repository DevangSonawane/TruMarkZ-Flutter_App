class HolderSdcShareRow {
  const HolderSdcShareRow({
    required this.userId,
    required this.fullName,
    required this.email,
    required this.hasValidEmail,
    required this.sdcStatus,
    required this.certificateId,
    required this.sharingStatus,
    required this.canSend,
    required this.lastAttemptAt,
    required this.lastSharedAt,
    required this.lastError,
    required this.shareCount,
    required this.previousCertificateShared,
  });

  final String userId;
  final String fullName;
  final String? email;
  final bool hasValidEmail;
  final String sdcStatus;
  final String? certificateId;
  final String sharingStatus;
  final bool canSend;
  final String? lastAttemptAt;
  final String? lastSharedAt;
  final String? lastError;
  final int shareCount;
  final bool previousCertificateShared;

  factory HolderSdcShareRow.fromJson(Map<String, dynamic> json) =>
      HolderSdcShareRow(
        userId: (json['user_id'] ?? '').toString(),
        fullName: (json['full_name'] ?? '').toString(),
        email: _optional(json['email']),
        hasValidEmail: _readBool(json['has_valid_email']),
        sdcStatus: (json['sdc_status'] ?? '').toString(),
        certificateId: _optional(json['certificate_id']),
        sharingStatus: (json['sharing_status'] ?? '').toString(),
        canSend: _readBool(json['can_send']),
        lastAttemptAt: _optional(json['last_attempt_at']),
        lastSharedAt: _optional(json['last_shared_at']),
        lastError: _optional(json['last_error']),
        shareCount:
            (json['share_count'] as num?)?.toInt() ??
            int.tryParse('${json['share_count'] ?? ''}') ??
            0,
        previousCertificateShared: _readBool(
          json['previous_certificate_shared'],
        ),
      );
}

class HolderSdcSharesResponse {
  const HolderSdcSharesResponse({
    required this.batchId,
    required this.sharedWithOrg,
    required this.holders,
  });

  final String batchId;
  final bool sharedWithOrg;
  final List<HolderSdcShareRow> holders;

  factory HolderSdcSharesResponse.fromJson(Map<String, dynamic> json) {
    final dynamic raw = json['holders'];
    return HolderSdcSharesResponse(
      batchId: (json['batch_id'] ?? '').toString(),
      sharedWithOrg: json['shared_with_org'] == true,
      holders: raw is List
          ? raw
                .whereType<Map>()
                .map(
                  (Map item) => HolderSdcShareRow.fromJson(
                    Map<String, dynamic>.from(item),
                  ),
                )
                .toList()
          : const <HolderSdcShareRow>[],
    );
  }
}

class HolderSdcShareResult {
  const HolderSdcShareResult({
    required this.userId,
    required this.fullName,
    required this.status,
    required this.certificateId,
    required this.recipientEmail,
    required this.deliveryId,
    required this.errorCode,
    required this.error,
    required this.sentAt,
  });

  final String userId;
  final String fullName;
  final String status;
  final String? certificateId;
  final String? recipientEmail;
  final String? deliveryId;
  final String? errorCode;
  final String? error;
  final String? sentAt;

  factory HolderSdcShareResult.fromJson(Map<String, dynamic> json) =>
      HolderSdcShareResult(
        userId: (json['user_id'] ?? '').toString(),
        fullName: (json['full_name'] ?? '').toString(),
        status: (json['status'] ?? '').toString(),
        certificateId: _optional(json['certificate_id']),
        recipientEmail: _optional(json['recipient_email']),
        deliveryId: _optional(json['delivery_id']),
        errorCode: _optional(json['error_code']),
        error: _optional(json['error']),
        sentAt: _optional(json['sent_at']),
      );
}

class HolderSdcShareResponse {
  const HolderSdcShareResponse({
    required this.batchId,
    required this.requested,
    required this.emailAccepted,
    required this.results,
  });

  final String batchId;
  final int requested;
  final int emailAccepted;
  final List<HolderSdcShareResult> results;

  factory HolderSdcShareResponse.fromJson(Map<String, dynamic> json) {
    final dynamic raw = json['results'];
    return HolderSdcShareResponse(
      batchId: (json['batch_id'] ?? '').toString(),
      requested: (json['requested'] as num?)?.toInt() ?? 0,
      emailAccepted: (json['email_accepted'] as num?)?.toInt() ?? 0,
      results: raw is List
          ? raw
                .whereType<Map>()
                .map(
                  (Map item) => HolderSdcShareResult.fromJson(
                    Map<String, dynamic>.from(item),
                  ),
                )
                .toList()
          : const <HolderSdcShareResult>[],
    );
  }
}

String? _optional(dynamic value) {
  final String text = (value ?? '').toString().trim();
  return text.isEmpty ? null : text;
}

bool _readBool(dynamic value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  return value?.toString().trim().toLowerCase() == 'true';
}

/// A generated Human SDC that an organization may attach to an email.
class SdcEmailShareHolder {
  const SdcEmailShareHolder({
    required this.userId,
    required this.fullName,
    required this.sdcStatus,
    required this.certificateId,
    required this.canShare,
    required this.reason,
  });

  final String userId;
  final String fullName;
  final String sdcStatus;
  final String? certificateId;
  final bool canShare;
  final String? reason;

  factory SdcEmailShareHolder.fromJson(Map<String, dynamic> json) =>
      SdcEmailShareHolder(
        userId: (json['user_id'] ?? '').toString(),
        fullName: (json['full_name'] ?? '').toString(),
        sdcStatus: (json['sdc_status'] ?? '').toString(),
        certificateId: _optional(json['certificate_id']),
        canShare: _readBool(json['can_share']),
        reason: _optional(json['reason']),
      );
}

class SdcEmailShareLimits {
  const SdcEmailShareLimits({
    required this.maxSdcsPerRequest,
    required this.maxRecipientsPerRequest,
  });

  final int maxSdcsPerRequest;
  final int maxRecipientsPerRequest;

  factory SdcEmailShareLimits.fromJson(Map<String, dynamic> json) =>
      SdcEmailShareLimits(
        maxSdcsPerRequest:
            (json['max_sdcs_per_request'] as num?)?.toInt() ?? 50,
        maxRecipientsPerRequest:
            (json['max_recipients_per_request'] as num?)?.toInt() ?? 100,
      );
}

class SdcEmailSharesResponse {
  const SdcEmailSharesResponse({
    required this.permissionBased,
    required this.holders,
    required this.limits,
  });

  final bool permissionBased;
  final List<SdcEmailShareHolder> holders;
  final SdcEmailShareLimits limits;

  factory SdcEmailSharesResponse.fromJson(Map<String, dynamic> json) {
    final dynamic raw = json['holders'];
    return SdcEmailSharesResponse(
      permissionBased: _readBool(json['permission_based']),
      holders: raw is List
          ? raw
                .whereType<Map>()
                .map(
                  (Map item) => SdcEmailShareHolder.fromJson(
                    Map<String, dynamic>.from(item),
                  ),
                )
                .toList()
          : const <SdcEmailShareHolder>[],
      limits: SdcEmailShareLimits.fromJson(
        json['limits'] is Map
            ? Map<String, dynamic>.from(json['limits'] as Map)
            : const <String, dynamic>{},
      ),
    );
  }
}

class SdcEmailShareRecipientResult {
  const SdcEmailShareRecipientResult({
    required this.email,
    required this.status,
    required this.error,
  });
  final String email;
  final String status;
  final String? error;
  factory SdcEmailShareRecipientResult.fromJson(Map<String, dynamic> json) =>
      SdcEmailShareRecipientResult(
        email: (json['email'] ?? '').toString(),
        status: (json['status'] ?? '').toString(),
        error: _optional(json['error']),
      );
}

class SdcEmailShareHolderResult {
  const SdcEmailShareHolderResult({
    required this.userId,
    required this.fullName,
    required this.status,
    required this.error,
    required this.recipients,
    required this.invalidEmails,
  });
  final String userId;
  final String fullName;
  final String status;
  final String? error;
  final List<SdcEmailShareRecipientResult> recipients;
  final List<String> invalidEmails;
  factory SdcEmailShareHolderResult.fromJson(Map<String, dynamic> json) {
    final dynamic raw = json['recipients'];
    return SdcEmailShareHolderResult(
      userId: (json['user_id'] ?? '').toString(),
      fullName: (json['full_name'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      error: _optional(json['error']),
      recipients: raw is List
          ? raw
                .whereType<Map>()
                .map(
                  (Map item) => SdcEmailShareRecipientResult.fromJson(
                    Map<String, dynamic>.from(item),
                  ),
                )
                .toList()
          : const <SdcEmailShareRecipientResult>[],
      invalidEmails: _emailValues(json['invalid_emails']),
    );
  }
}

class SdcEmailShareResult {
  const SdcEmailShareResult({
    required this.message,
    required this.holders,
    required this.recipients,
    required this.invalidEmails,
  });
  final String message;
  final List<SdcEmailShareHolderResult> holders;
  final List<SdcEmailShareRecipientResult> recipients;
  final List<String> invalidEmails;
  factory SdcEmailShareResult.fromJson(Map<String, dynamic> json) {
    List<SdcEmailShareHolderResult> holders(dynamic raw) => raw is List
        ? raw
              .whereType<Map>()
              .map(
                (Map item) => SdcEmailShareHolderResult.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              )
              .toList()
        : const <SdcEmailShareHolderResult>[];
    List<SdcEmailShareRecipientResult> recipients(dynamic raw) => raw is List
        ? raw
              .whereType<Map>()
              .map(
                (Map item) => SdcEmailShareRecipientResult.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              )
              .toList()
        : const <SdcEmailShareRecipientResult>[];
    return SdcEmailShareResult(
      message: (json['message'] ?? 'SDC email sent successfully.').toString(),
      holders: holders(json['holders']),
      recipients: recipients(json['recipients']),
      invalidEmails: _emailValues(json['invalid_emails']),
    );
  }
}

List<String> _emailValues(dynamic raw) {
  if (raw is! List) return const <String>[];
  return raw
      .map((dynamic item) => item is Map ? item['email'] : item)
      .map((dynamic value) => value?.toString().trim() ?? '')
      .where((String value) => value.isNotEmpty)
      .toList();
}
