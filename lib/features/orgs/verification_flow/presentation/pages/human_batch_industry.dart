import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../../core/models/auth_models.dart';
import '../../../../../core/router/app_router.dart';
import '../../../../auth/application/auth_notifier.dart';

/// Fallback texts when the backend flags the industry but sends no message.
const String kHumanBatchIndustryUnsetMessage =
    'Set your industry in Profile before creating a Human batch.';
const String kHumanBatchIndustryUnsupportedMessage =
    'Your saved industry is no longer available. '
    'Please update your industry in Profile.';
const String kServiceTypeUnsetMessage =
    'Select your service type (Human or Product) in Profile before creating '
    'a batch.';
const String kHumanBatchNotApplicableMessage =
    'Your organization is set up for Product verification. Change the service '
    'type in Profile to create Human batches.';
const String kHumanBatchIndustryUnavailableMessage =
    "We couldn't load your industry settings. Please try again.";

enum HumanBatchIndustryState {
  /// [HumanBatchIndustryResolution.industry] can be sent.
  ready,

  /// The user must fix their Profile (unsupported / unset industry, no
  /// service type, Product organization). Show the message + Profile link.
  needsProfile,

  /// The backend couldn't resolve the industry (all alignment fields
  /// `null`), or the profile isn't loaded. Retryable; don't send the user
  /// to Profile.
  unavailable,

  /// A batch draft was started under a different industry than the one now
  /// saved in Profile. The draft must be cleared and restarted.
  staleDraft,
}

/// Outcome of resolving which `industry_type` a Human batch should send.
class HumanBatchIndustryResolution {
  const HumanBatchIndustryResolution._({
    required this.state,
    this.industry = '',
    this.message,
  });

  final HumanBatchIndustryState state;

  /// Canonical value to send as `industry_type` (only when [isReady]).
  final String industry;

  /// Text to show when the batch can't be submitted.
  final String? message;

  bool get isReady => state == HumanBatchIndustryState.ready;
  bool get isBlocked => !isReady;
}

/// `Technology` was renamed to `IT`; a draft started under either one stays
/// valid while the Profile resolves to `IT`.
String _canonicalIndustryKey(String value) {
  final String key = value.trim().toLowerCase();
  return key == 'technology' ? 'it' : key;
}

bool isSameHumanBatchIndustry(String a, String b) =>
    _canonicalIndustryKey(a) == _canonicalIndustryKey(b);

/// Resolves the Human batch industry from the organization profile
/// (industry profile alignment, with the 2026-11-30 `service_type` rules).
///
/// Never falls back to a picker or to the raw saved industry:
/// * `batch_industry_type` present → send it (saved `Technology` → `IT`).
/// * `unsupported` / `unset` / `service_type_unset` / `not_applicable`
///   → needs Profile, with `industry_type_message`.
/// * all three fields `null` → unavailable (retryable).
///
/// [draftIndustry] is the industry a flow in progress was started with. When
/// it no longer matches the Profile industry the draft is stale.
HumanBatchIndustryResolution resolveHumanBatchIndustry(
  UserProfile? profile, {
  String draftIndustry = '',
}) {
  if (profile == null) {
    return const HumanBatchIndustryResolution._(
      state: HumanBatchIndustryState.unavailable,
      message: kHumanBatchIndustryUnavailableMessage,
    );
  }
  final String batchIndustry = (profile.batchIndustryType ?? '').trim();
  if (batchIndustry.isNotEmpty) {
    final String draft = draftIndustry.trim();
    if (draft.isNotEmpty && !isSameHumanBatchIndustry(draft, batchIndustry)) {
      return HumanBatchIndustryResolution._(
        state: HumanBatchIndustryState.staleDraft,
        message:
            'Your Profile industry changed to $batchIndustry. '
            'This batch was started under $draft and has been discarded. '
            'Please start a new batch.',
      );
    }
    return HumanBatchIndustryResolution._(
      state: HumanBatchIndustryState.ready,
      industry: batchIndustry,
    );
  }
  if (profile.isIndustryAlignmentUnknown) {
    return const HumanBatchIndustryResolution._(
      state: HumanBatchIndustryState.unavailable,
      message: kHumanBatchIndustryUnavailableMessage,
    );
  }
  final String backendMessage = (profile.industryTypeMessage ?? '').trim();
  final String fallbackMessage = profile.isServiceTypeUnset
      ? kServiceTypeUnsetMessage
      : profile.isIndustryNotApplicable
      ? kHumanBatchNotApplicableMessage
      : profile.isIndustryUnset
      ? kHumanBatchIndustryUnsetMessage
      : kHumanBatchIndustryUnsupportedMessage;
  return HumanBatchIndustryResolution._(
    state: HumanBatchIndustryState.needsProfile,
    message: backendMessage.isNotEmpty ? backendMessage : fallbackMessage,
  );
}

/// Reads the current profile and returns the industry to send for a Human
/// batch, or `null` when submission must stop (a message with the right
/// action — Update Profile / Retry / Start again — has already been shown).
String? humanBatchIndustryOrWarn({
  required BuildContext context,
  required WidgetRef ref,
  String draftIndustry = '',
}) {
  final UserProfile? profile = ref
      .read(authNotifierProvider)
      .valueOrNull
      ?.userProfile;
  final HumanBatchIndustryResolution resolution = resolveHumanBatchIndustry(
    profile,
    draftIndustry: draftIndustry,
  );
  if (resolution.isReady) return resolution.industry;

  final SnackBarAction action = switch (resolution.state) {
    HumanBatchIndustryState.unavailable => SnackBarAction(
      label: 'Retry',
      onPressed: () {
        ref
            .read(authNotifierProvider.notifier)
            .refreshCurrentUser()
            .catchError((Object _) {});
      },
    ),
    HumanBatchIndustryState.staleDraft => SnackBarAction(
      label: 'Start again',
      onPressed: () => context.go(AppRouter.verificationChecksPath),
    ),
    _ => SnackBarAction(
      label: 'Update Profile',
      onPressed: () => context.push(AppRouter.settingsPath),
    ),
  };

  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(resolution.message ?? ''),
        duration: const Duration(seconds: 6),
        action: action,
      ),
    );
  return null;
}

/// Shown in place of the Human checks when the Profile industry can't be
/// used. Never offers an industry picker.
class HumanBatchIndustryNotice extends StatelessWidget {
  const HumanBatchIndustryNotice({
    super.key,
    required this.resolution,
    required this.onRetry,
  });

  final HumanBatchIndustryResolution resolution;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final bool retryable =
        resolution.state == HumanBatchIndustryState.unavailable;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              retryable ? Icons.cloud_off_rounded : Icons.info_outline_rounded,
              size: 40,
              color: const Color(0xFFB45309),
            ),
            const SizedBox(height: 12),
            Text(
              resolution.message ?? '',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                fontWeight: FontWeight.w500,
                height: 1.4,
                color: Color(0xFF3A3A3A),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: retryable
                  ? onRetry
                  : () => context.push(AppRouter.settingsPath),
              child: Text(retryable ? 'Retry' : 'Update Profile'),
            ),
          ],
        ),
      ),
    );
  }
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
