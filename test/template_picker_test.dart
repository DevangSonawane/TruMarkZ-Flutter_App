import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trumarkz/core/models/auth_models.dart';
import 'package:trumarkz/core/models/schema_config_models.dart';
import 'package:trumarkz/core/network/api_client.dart';
import 'package:trumarkz/core/services/token_storage.dart';
import 'package:trumarkz/features/auth/application/auth_notifier.dart';
import 'package:trumarkz/features/auth/application/auth_state.dart';
import 'package:trumarkz/features/orgs/data/verification_repository.dart';
import 'package:trumarkz/features/orgs/verification_flow/presentation/widgets/schema_config_selector.dart';

Map<String, dynamic> _cfg(
  String id,
  String label, {
  bool isDefault = false,
  bool active = true,
  String? imageUpdatedAt,
}) => <String, dynamic>{
  'id': id,
  'org_id': 'org-1',
  'space_type': 'human',
  'label': label,
  'is_active': active,
  'is_default': isDefault,
  'image_updated_at': imageUpdatedAt,
};

class _Auth extends AuthNotifier {
  @override
  Future<AuthState> build() async => AuthState(
    status: AuthStatus.authenticated,
    userId: 'org-1',
    loginType: 'organization',
    userProfile: UserProfile.fromJson(<String, dynamic>{
      'id': 'org-1',
      'email': 'org@example.com',
      'user_type': 'organization',
    }),
  );
}

class _Repo extends VerificationRepository {
  _Repo() : super(ApiClient(tokenStorage: TokenStorage()));

  List<Map<String, dynamic>> configs = <Map<String, dynamic>>[];
  bool fail = false;
  final List<String> imageCalls = <String>[];

  @override
  Future<List<SchemaConfig>> getSchemaConfigs({
    required String orgId,
    String? spaceType,
    bool activeOnly = true,
  }) async {
    if (fail) {
      throw const ApiException(statusCode: 500, message: 'boom');
    }
    return configs.map(SchemaConfig.fromJson).toList();
  }

  @override
  Future<Uint8List> getSchemaConfigImage({
    required String orgId,
    required String configId,
  }) async {
    imageCalls.add('$orgId/$configId');
    throw const ApiException(statusCode: 404, message: 'no image');
  }
}

class _Host extends StatefulWidget {
  const _Host({required this.initial, required this.changes});

  final String? initial;
  final List<String?> changes;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late String? value = widget.initial;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: SchemaConfigSelector(
        spaceType: 'human',
        value: value,
        onChanged: (String? v) {
          widget.changes.add(v);
          setState(() => value = v);
        },
      ),
    ),
  );
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  _Repo repo, {
  String? value,
  List<String?>? changes,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        authNotifierProvider.overrideWith(_Auth.new),
        verificationRepositoryProvider.overrideWithValue(repo),
      ],
      child: _Host(initial: value, changes: changes ?? <String?>[]),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(_Host)));
}

void main() {
  test('visibleTemplates keeps active labelled ones, default first', () {
    final List<SchemaConfig> out =
        SchemaConfigSelector.visibleTemplates(<SchemaConfig>[
          SchemaConfig.fromJson(_cfg('a', 'A')),
          SchemaConfig.fromJson(_cfg('b', 'B', isDefault: true)),
          SchemaConfig.fromJson(_cfg('c', 'C', active: false)),
          SchemaConfig.fromJson(_cfg('d', '')),
        ], 'human');
    expect(out.map((SchemaConfig c) => c.label), <String>['B', 'A']);
  });

  test('image cache key changes when the image is replaced', () {
    final SchemaConfig a = SchemaConfig.fromJson(
      _cfg('a', 'A', imageUpdatedAt: 't1'),
    );
    final SchemaConfig b = SchemaConfig.fromJson(
      _cfg('a', 'A', imageUpdatedAt: 't2'),
    );
    expect(a.hasImage, isTrue);
    expect(a.imageCacheKey('org-1'), 'org-1|a|t1');
    expect(a.imageCacheKey('org-1'), isNot(b.imageCacheKey('org-1')));
  });

  testWidgets('no default: Standard template card first and selected', (
    WidgetTester tester,
  ) async {
    final _Repo repo = _Repo()
      ..configs = <Map<String, dynamic>>[
        _cfg('a', 'Driver ID', imageUpdatedAt: 't1'),
      ];
    await _pump(tester, repo);
    expect(find.text('Standard template'), findsOneWidget);
    expect(find.text('Selected: Standard template'), findsOneWidget);
    // Image fetched from the config-id endpoint with the org id.
    expect(repo.imageCalls, <String>['org-1/a']);
  });

  testWidgets('default template preselected with badge, no Standard card', (
    WidgetTester tester,
  ) async {
    final _Repo repo = _Repo()
      ..configs = <Map<String, dynamic>>[
        _cfg('a', 'Other'),
        _cfg('b', 'Main', isDefault: true),
      ];
    await _pump(tester, repo);
    expect(find.text('Standard template'), findsNothing);
    expect(find.text('Default'), findsOneWidget);
    expect(find.text('Selected: Main (default)'), findsOneWidget);
  });

  testWidgets('a renamed template is followed by id', (
    WidgetTester tester,
  ) async {
    final List<String?> changes = <String?>[];
    final _Repo repo = _Repo()
      ..configs = <Map<String, dynamic>>[_cfg('a', 'Old')];
    final ProviderContainer c = await _pump(
      tester,
      repo,
      value: 'Old',
      changes: changes,
    );
    repo.configs = <Map<String, dynamic>>[_cfg('a', 'New')];
    c.invalidate(schemaConfigsProvider('org-1::human'));
    await tester.pumpAndSettle();
    expect(changes.last, 'New');
    expect(find.textContaining('no longer available'), findsNothing);
  });

  testWidgets('a removed template is "no longer available"', (
    WidgetTester tester,
  ) async {
    final _Repo repo = _Repo()
      ..configs = <Map<String, dynamic>>[_cfg('a', 'Kept')];
    await _pump(tester, repo, value: 'Gone');
    expect(find.textContaining('no longer available'), findsOneWidget);
  });

  testWidgets('load error offers Retry and the organization default', (
    WidgetTester tester,
  ) async {
    final List<String?> changes = <String?>[];
    final _Repo repo = _Repo()..fail = true;
    await _pump(tester, repo, value: 'Picked', changes: changes);
    expect(find.text("Templates couldn't be loaded."), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text("Continue with your organization's default"));
    await tester.pumpAndSettle();
    expect(changes.last, isNull);
    expect(
      find.text("Using your organization's default template."),
      findsOneWidget,
    );
  });
}
