import 'package:flutter_test/flutter_test.dart';
import 'package:trumarkz/core/models/auth_models.dart';
import 'package:trumarkz/features/orgs/verification_flow/presentation/pages/human_batch_industry.dart';

UserProfile _profile(Map<String, dynamic> extra) => UserProfile.fromJson(
  <String, dynamic>{
    'id': 'org-1',
    'email': 'org@example.com',
    'user_type': 'organization',
    ...extra,
  },
);

void main() {
  group('resolveHumanBatchIndustry', () {
    test('saved Technology resolves to IT (mapped)', () {
      final r = resolveHumanBatchIndustry(
        _profile(<String, dynamic>{
          'service_type': 'human',
          'industry_type': 'Technology',
          'batch_industry_type': 'IT',
          'industry_type_status': 'mapped',
        }),
      );
      expect(r.isReady, isTrue);
      expect(r.industry, 'IT');
    });

    test('unsupported shows the backend message and needs Profile', () {
      final r = resolveHumanBatchIndustry(
        _profile(<String, dynamic>{
          'service_type': 'human',
          'industry_type': 'Logistics & Transportation',
          'industry_type_status': 'unsupported',
          'industry_type_message': 'Choose Logistics or Transportation.',
        }),
      );
      expect(r.state, HumanBatchIndustryState.needsProfile);
      expect(r.message, 'Choose Logistics or Transportation.');
    });

    test('service_type_unset needs Profile', () {
      final r = resolveHumanBatchIndustry(
        _profile(<String, dynamic>{
          'industry_type': 'Education',
          'industry_type_status': 'service_type_unset',
        }),
      );
      expect(r.state, HumanBatchIndustryState.needsProfile);
      expect(r.message, kServiceTypeUnsetMessage);
    });

    test('all three fields null is a retryable error', () {
      final r = resolveHumanBatchIndustry(
        _profile(<String, dynamic>{
          'service_type': 'human',
          'industry_type': 'IT',
        }),
      );
      expect(r.state, HumanBatchIndustryState.unavailable);
    });

    test('draft under Technology is kept when Profile is IT', () {
      final r = resolveHumanBatchIndustry(
        _profile(<String, dynamic>{
          'batch_industry_type': 'IT',
          'industry_type_status': 'mapped',
        }),
        draftIndustry: 'Technology',
      );
      expect(r.isReady, isTrue);
      expect(r.industry, 'IT');
    });

    test('draft under another industry is stale after a Profile change', () {
      final r = resolveHumanBatchIndustry(
        _profile(<String, dynamic>{
          'batch_industry_type': 'Logistics',
          'industry_type_status': 'supported',
        }),
        draftIndustry: 'IT',
      );
      expect(r.state, HumanBatchIndustryState.staleDraft);
    });
  });

  test('onboarding request sends service_type with industry', () {
    final json = const OrgOnboardingRequest(
      industryType: 'Logistics',
      serviceType: 'Human',
    ).toJson();
    expect(json['industry_type'], 'Logistics');
    expect(json['service_type'], 'human');
  });
}
