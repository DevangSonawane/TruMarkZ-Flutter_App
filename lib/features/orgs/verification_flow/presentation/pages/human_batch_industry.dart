import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../../core/models/auth_models.dart';
import '../../../../../core/router/app_router.dart';
import '../../../../auth/application/auth_notifier.dart';

/// Fallback text when the backend flags the industry but sends no message.
const String kHumanBatchIndustryUnsetMessage =
    'Set your industry in Profile before creating a Human batch.';
const String kHumanBatchIndustryUnsupportedMessage =
    'Your saved industry is no longer available. '
    'Please update your industry in Profile.';

/// Outcome of resolving which `industry_type` a Human batch should send.
class HumanBatchIndustryResolution {
  const HumanBatchIndustryResolution._({
    required this.industry,
    this.blockingMessage,
  });

  /// Value to send as `industry_type`. Empty means "send nothing".
  final String industry;

  /// When non-null the batch must not be submitted; show this text instead.
  final String? blockingMessage;

  bool get isBlocked => blockingMessage != null;
}

/// Resolves the Human batch industry from the organization profile
/// (industry profile alignment):
///
/// * `batch_industry_type` present → send it (e.g. saved `Technology` → `IT`).
/// * all alignment fields `null` → unknown; don't block, keep [fallback]
///   (the industry carried through the flow) or the saved profile industry.
/// * otherwise (`unsupported` / `unset`) → block with `industry_type_message`.
HumanBatchIndustryResolution resolveHumanBatchIndustry(
  UserProfile? profile, {
  String fallback = '',
}) {
  final String fallbackValue = fallback.trim();
  if (profile == null) {
    return HumanBatchIndustryResolution._(industry: fallbackValue);
  }
  final String batchIndustry = (profile.batchIndustryType ?? '').trim();
  if (batchIndustry.isNotEmpty) {
    return HumanBatchIndustryResolution._(industry: batchIndustry);
  }
  if (profile.isIndustryAlignmentUnknown) {
    return HumanBatchIndustryResolution._(
      industry: fallbackValue.isNotEmpty
          ? fallbackValue
          : (profile.industry ?? '').trim(),
    );
  }
  final String message = (profile.industryTypeMessage ?? '').trim();
  return HumanBatchIndustryResolution._(
    industry: '',
    blockingMessage: message.isNotEmpty
        ? message
        : profile.isIndustryUnset
        ? kHumanBatchIndustryUnsetMessage
        : kHumanBatchIndustryUnsupportedMessage,
  );
}

/// Reads the current profile and returns the industry to send for a Human
/// batch, or `null` when submission must stop (a message with an
/// "Update Profile" action has already been shown).
String? humanBatchIndustryOrWarn({
  required BuildContext context,
  required WidgetRef ref,
  String fallback = '',
}) {
  final UserProfile? profile = ref
      .read(authNotifierProvider)
      .valueOrNull
      ?.userProfile;
  final HumanBatchIndustryResolution resolution = resolveHumanBatchIndustry(
    profile,
    fallback: fallback,
  );
  if (!resolution.isBlocked) return resolution.industry;

  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(resolution.blockingMessage!),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'Update Profile',
          onPressed: () => context.push(AppRouter.settingsPath),
        ),
      ),
    );
  return null;
}

/// Makes the backend's industry 400 readable for users by dropping the
/// developer hint, e.g.
/// "Unknown or inactive human industry: 'Education'. Choose one from GET
/// /verification/industry-types?entity_type=human" →
/// "Unknown or inactive human industry: 'Education'."
String friendlyIndustryError(String message) {
  final String cleaned = message
      .replaceAll(
        RegExp(
          r'\s*Choose one from GET\s+\S*industry-types\S*',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
  return cleaned.isEmpty ? message : cleaned;
}
