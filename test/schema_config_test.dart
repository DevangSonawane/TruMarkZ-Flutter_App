import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:trumarkz/core/models/schema_config_models.dart';
import 'package:trumarkz/core/network/api_client.dart';
import 'package:trumarkz/core/services/token_storage.dart';
import 'package:trumarkz/features/orgs/data/verification_repository.dart';
import 'package:trumarkz/features/orgs/presentation/pages/schema_configs_page.dart';

Map<String, dynamic> _configJson({
  String id = 'cfg-1',
  String label = 'Staff',
  String createdByRole = 'organization',
  bool isDefault = false,
  Object? dhiwaySchema,
  Object? sampleRecord,
  Map<String, dynamic>? inputMap,
}) => <String, dynamic>{
  'id': id,
  'org_id': 'org-1',
  'space_type': 'human',
  'schema_id': 'schema-abc',
  'space_id': 'space-xyz',
  'label': label,
  'local_fields': <Map<String, dynamic>>[
    <String, dynamic>{'name': 'employee_id', 'type': 'string'},
  ],
  'input_map': inputMap ?? <String, dynamic>{'full_name': 'name'},
  'output_map': <String, dynamic>{'emp': 'employee_id'},
  'version': 2,
  'is_active': true,
  'is_default': isDefault,
  'created_by_role': createdByRole,
  'created_at': '',
  'updated_at': '',
  'dhiway_schema': dhiwaySchema,
  'sample_record': sampleRecord,
  'image_url': 'https://example.test/img.png',
};

class _FakeApi extends ApiClient {
  _FakeApi() : super(tokenStorage: TokenStorage());

  final List<(String, Object?)> posts = <(String, Object?)>[];

  @override
  Future<Map<String, dynamic>> verificationPost(
    String path, {
    Object? data,
    bool skipAuth = false,
  }) async {
    posts.add((path, data));
    return <String, dynamic>{'config': _configJson()};
  }

  @override
  Future<Map<String, dynamic>> verificationPostMultipart(
    String path,
    FormData formData, {
    bool skipAuth = false,
  }) async {
    posts.add((path, formData));
    return <String, dynamic>{
      'config': <String, dynamic>{
        ..._configJson(),
        'image_url': 'https://example.test/new.png',
      },
    };
  }
}

/// Records editor calls instead of hitting the network.
class _FakeRepo extends VerificationRepository {
  _FakeRepo() : super(_FakeApi());

  final List<Map<String, Object?>> calls = <Map<String, Object?>>[];
  ApiException? failWith;
  List<String> warnings = const <String>[];

  Future<SchemaConfigSaveResponse> _respond(Map<String, Object?> call) async {
    calls.add(call);
    if (failWith != null) throw failWith!;
    return SchemaConfigSaveResponse.fromJson(<String, dynamic>{
      'config': _configJson(),
      'warnings': warnings,
    });
  }

  @override
  Future<SchemaConfigSaveResponse> createSchemaConfig({
    required String orgId,
    required String spaceType,
    required String schemaVariant,
    required String schemaId,
    required String spaceId,
    required String label,
    Map<String, dynamic>? sampleRecord,
    Map<String, dynamic>? dhiwaySchema,
    bool clearDhiwaySchema = false,
    List<SchemaLocalField>? localFields,
    Map<String, dynamic>? inputMap,
    Map<String, dynamic>? outputMap,
  }) => _respond(<String, Object?>{
    'kind': 'create',
    'schemaId': schemaId,
    'spaceId': spaceId,
    'sample': sampleRecord,
    'dhiway': dhiwaySchema,
    'clear': clearDhiwaySchema,
  });

  @override
  Future<SchemaConfigSaveResponse> createSchemaConfigVersion({
    required String orgId,
    required String configId,
    required String spaceType,
    required String schemaVariant,
    required String schemaId,
    required String spaceId,
    required String label,
    Map<String, dynamic>? sampleRecord,
    Map<String, dynamic>? dhiwaySchema,
    bool clearDhiwaySchema = false,
    List<SchemaLocalField>? localFields,
    Map<String, dynamic>? inputMap,
    Map<String, dynamic>? outputMap,
  }) => _respond(<String, Object?>{
    'kind': 'version',
    'configId': configId,
    'schemaId': schemaId,
    'spaceId': spaceId,
    'label': label,
    'sample': sampleRecord,
    'dhiway': dhiwaySchema,
    'clear': clearDhiwaySchema,
    'inputMap': inputMap,
    'outputMap': outputMap,
  });
}

Future<void> _pumpEditor(
  WidgetTester tester,
  _FakeRepo repo,
  SchemaConfigEditorArgs args,
) async {
  tester.view.physicalSize = const Size(1200, 9000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final GoRouter router = GoRouter(
    routes: <RouteBase>[
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: Text('list')),
      ),
      GoRoute(
        path: '/edit',
        builder: (_, GoRouterState state) => SchemaConfigEditorPage(
          args: state.extra! as SchemaConfigEditorArgs,
        ),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        verificationRepositoryProvider.overrideWithValue(repo),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  router.push('/edit', extra: args);
  await tester.pumpAndSettle();
}

Finder _codeBox(int index) => find
    .byWidgetPredicate((Widget w) => w is TextField && (w.maxLines ?? 1) > 1)
    .at(index);

void main() {
  group('SchemaConfig.fromJson', () {
    test('reads dhiway_schema as object or JSON string', () {
      final SchemaConfig a = SchemaConfig.fromJson(
        _configJson(dhiwaySchema: <String, dynamic>{'title': 'T'}),
      );
      final SchemaConfig b = SchemaConfig.fromJson(
        _configJson(dhiwaySchema: '{"title":"T"}'),
      );
      expect(a.dhiwaySchema, <String, dynamic>{'title': 'T'});
      expect(b.dhiwaySchema, <String, dynamic>{'title': 'T'});
    });

    test('treats null, blank and non-object dhiway_schema as absent', () {
      for (final Object? v in <Object?>[null, '', '  ', '[1]', 'not json']) {
        expect(
          SchemaConfig.fromJson(_configJson(dhiwaySchema: v)).dhiwaySchema,
          isNull,
          reason: '$v',
        );
      }
    });

    test('is_default is read through as-is', () {
      expect(
        SchemaConfig.fromJson(_configJson(isDefault: true)).isDefault,
        isTrue,
      );
    });
  });

  group('VerificationRepository payloads', () {
    late _FakeApi api;
    late VerificationRepository repo;
    setUp(() {
      api = _FakeApi();
      repo = VerificationRepository(api);
    });

    test(
      'create never sends is_default and omits blank dhiway_schema',
      () async {
        await repo.createSchemaConfig(
          orgId: 'org-1',
          spaceType: 'human',
          schemaVariant: '',
          schemaId: 'schema-abc',
          spaceId: 'space-xyz',
          label: 'Staff',
          sampleRecord: <String, dynamic>{'name': 'A'},
        );
        final Map<String, dynamic> body =
            api.posts.single.$2! as Map<String, dynamic>;
        expect(api.posts.single.$1, '/auth/organizations/org-1/schema-configs');
        expect(body.containsKey('is_default'), isFalse);
        expect(body.containsKey('dhiway_schema'), isFalse);
        expect(body.containsKey('clear_dhiway_schema'), isFalse);
        expect(body['schema_id'], 'schema-abc');
        expect(body['space_id'], 'space-xyz');
      },
    );

    test('version omits dhiway_schema when null (preserve)', () async {
      await repo.createSchemaConfigVersion(
        orgId: 'org-1',
        configId: 'cfg-1',
        spaceType: 'human',
        schemaVariant: '',
        schemaId: 'schema-abc',
        spaceId: 'space-xyz',
        label: 'Staff',
      );
      final Map<String, dynamic> body =
          api.posts.single.$2! as Map<String, dynamic>;
      expect(api.posts.single.$1, endsWith('/schema-configs/cfg-1/versions'));
      expect(body.containsKey('dhiway_schema'), isFalse);
      expect(body.containsKey('clear_dhiway_schema'), isFalse);
      expect(body.containsKey('sample_record'), isFalse);
      expect(body.containsKey('is_default'), isFalse);
    });

    test('version sends dhiway_schema when given', () async {
      await repo.createSchemaConfigVersion(
        orgId: 'org-1',
        configId: 'cfg-1',
        spaceType: 'human',
        schemaVariant: '',
        schemaId: 'schema-abc',
        spaceId: 'space-xyz',
        label: 'Staff',
        dhiwaySchema: <String, dynamic>{'title': 'New'},
      );
      final Map<String, dynamic> body =
          api.posts.single.$2! as Map<String, dynamic>;
      expect(body['dhiway_schema'], <String, dynamic>{'title': 'New'});
      expect(body.containsKey('clear_dhiway_schema'), isFalse);
    });

    test('explicit removal sends only clear_dhiway_schema: true', () async {
      await repo.createSchemaConfigVersion(
        orgId: 'org-1',
        configId: 'cfg-1',
        spaceType: 'human',
        schemaVariant: '',
        schemaId: 'schema-abc',
        spaceId: 'space-xyz',
        label: 'Staff',
        dhiwaySchema: <String, dynamic>{'ignored': true},
        clearDhiwaySchema: true,
      );
      final Map<String, dynamic> body =
          api.posts.single.$2! as Map<String, dynamic>;
      expect(body['clear_dhiway_schema'], isTrue);
      expect(body.containsKey('dhiway_schema'), isFalse);
    });

    test(
      'image upload posts multipart field "file" and returns new url',
      () async {
        final SchemaConfig updated = await repo.uploadSchemaConfigImage(
          orgId: 'org-1',
          configId: 'cfg-1',
          bytes: <int>[1, 2, 3],
          fileName: 'logo.webp',
          extension: 'webp',
        );
        final (String path, Object? data) = api.posts.single;
        expect(path, '/auth/organizations/org-1/schema-configs/cfg-1/image');
        final FormData form = data! as FormData;
        expect(form.files.single.key, 'file');
        expect(form.files.single.value.contentType.toString(), 'image/webp');
        expect(updated.imageUrl, 'https://example.test/new.png');
      },
    );
  });

  group('SchemaConfigEditorPage', () {
    final SchemaConfig saved = SchemaConfig.fromJson(
      _configJson(
        isDefault: true,
        dhiwaySchema: <String, dynamic>{'title': 'Org badge v2'},
        sampleRecord: <String, dynamic>{'name': 'Asha'},
        inputMap: <String, dynamic>{'full_name': 'name', 'legacy_key': 'emp'},
      ),
    );

    testWidgets('edit prefills saved values and has no default checkbox', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(
        tester,
        _FakeRepo(),
        SchemaConfigEditorArgs(existing: saved),
      );
      expect(find.text('Staff'), findsOneWidget);
      expect(find.text('schema-abc'), findsOneWidget);
      expect(find.text('space-xyz'), findsOneWidget);
      expect(
        find.textContaining('"title": "Org badge v2"'),
        findsOneWidget,
      );
      expect(find.textContaining('"name": "Asha"'), findsOneWidget);
      expect(find.text('Use as default'), findsNothing);
      // Read-only default status.
      final Switch sw = tester.widget<Switch>(find.byType(Switch).first);
      expect(sw.value, isTrue);
      expect(sw.onChanged, isNull);
      expect(find.textContaining('Dhiway Spaces'), findsWidgets);
    });

    testWidgets('unchanged edit preserves JSON, IDs and unknown mappings', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo();
      await _pumpEditor(tester, repo, SchemaConfigEditorArgs(existing: saved));
      await tester.tap(find.text('Save new version'));
      await tester.pumpAndSettle();
      final Map<String, Object?> call = repo.calls.single;
      expect(call['kind'], 'version');
      expect(call['dhiway'], isNull);
      expect(call['clear'], isFalse);
      expect(call['sample'], isNull);
      expect(call['schemaId'], 'schema-abc');
      expect(call['spaceId'], 'space-xyz');
      expect(call['inputMap'], <String, dynamic>{
        'full_name': 'name',
        'legacy_key': 'emp',
      });
      expect(call['outputMap'], <String, dynamic>{'emp': 'employee_id'});
      expect(find.text('list'), findsOneWidget);
    });

    testWidgets('blank Dhiway box preserves the saved schema', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo();
      await _pumpEditor(tester, repo, SchemaConfigEditorArgs(existing: saved));
      await tester.enterText(_codeBox(1), '');
      await tester.tap(find.text('Save new version'));
      await tester.pumpAndSettle();
      expect(repo.calls.single['dhiway'], isNull);
      expect(repo.calls.single['clear'], isFalse);
    });

    testWidgets('edited Dhiway JSON is sent; invalid JSON blocks save', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo();
      await _pumpEditor(tester, repo, SchemaConfigEditorArgs(existing: saved));
      await tester.enterText(_codeBox(1), '{"title": ');
      await tester.tap(find.text('Save new version'));
      await tester.pumpAndSettle();
      expect(repo.calls, isEmpty);
      expect(find.textContaining('isn\'t valid JSON'), findsOneWidget);

      await tester.enterText(_codeBox(1), '{"title": "v3"}');
      await tester.tap(find.text('Save new version'));
      await tester.pumpAndSettle();
      expect(repo.calls.single['dhiway'], <String, dynamic>{'title': 'v3'});
      expect(repo.calls.single['clear'], isFalse);
    });

    testWidgets('Remove sends clear_dhiway_schema; Undo restores', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo();
      await _pumpEditor(tester, repo, SchemaConfigEditorArgs(existing: saved));
      await tester.tap(find.text('Remove'));
      await tester.pump();
      await tester.tap(find.text('Undo remove'));
      await tester.pump();
      expect(
        find.textContaining('"title": "Org badge v2"'),
        findsOneWidget,
      );
      await tester.tap(find.text('Remove'));
      await tester.pump();
      await tester.tap(find.text('Save new version'));
      await tester.pumpAndSettle();
      expect(repo.calls.single['clear'], isTrue);
      expect(repo.calls.single['dhiway'], isNull);
    });

    testWidgets('version 403 shows managed message; 409 shows conflict', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo()
        ..failWith = const ApiException(statusCode: 403, message: 'Forbidden');
      await _pumpEditor(tester, repo, SchemaConfigEditorArgs(existing: saved));
      await tester.tap(find.text('Save new version'));
      await tester.pumpAndSettle();
      expect(find.text('Couldn\'t save the new version'), findsOneWidget);
      expect(find.textContaining('managed by TruMarkZ'), findsOneWidget);

      repo.failWith = const ApiException(
        statusCode: 409,
        message: 'Version is stale',
      );
      await tester.tap(find.text('Save new version'));
      await tester.pumpAndSettle();
      expect(find.textContaining('changed somewhere else'), findsOneWidget);
      expect(find.textContaining('Version is stale'), findsOneWidget);
    });

    testWidgets('warnings keep the page open and do not save twice', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo()..warnings = <String>['Unmapped: x'];
      await _pumpEditor(tester, repo, SchemaConfigEditorArgs(existing: saved));
      await tester.tap(find.text('Save new version'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Unmapped: x'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(repo.calls, hasLength(1));
      expect(find.text('list'), findsOneWidget);
    });

    testWidgets('register flags an already registered pair locally', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo();
      await _pumpEditor(
        tester,
        repo,
        SchemaConfigEditorArgs(
          registered: <SchemaConfig>[saved],
          prefillSpaceId: 'space-xyz',
          prefillSchemaId: 'schema-abc',
        ),
      );
      expect(
        find.textContaining('prefilled from an unregistered'),
        findsOneWidget,
      );
      expect(find.text('Already registered as "Staff".'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Another');
      await tester.enterText(_codeBox(0), '{"name": "A"}');
      await tester.tap(find.text('Register schema'));
      await tester.pumpAndSettle();
      expect(repo.calls, isEmpty);
      expect(find.text('Couldn\'t register this schema'), findsOneWidget);

      // A different schema ID on the same space is not registered yet.
      await tester.enterText(find.byType(TextField).at(2), 'schema-new');
      await tester.pump();
      expect(find.textContaining('Not registered yet'), findsOneWidget);
    });

    testWidgets('register sends existing IDs; server 409 is a duplicate', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo()
        ..failWith = const ApiException(
          statusCode: 409,
          message: 'Schema already registered',
        );
      await _pumpEditor(tester, repo, const SchemaConfigEditorArgs());
      await tester.enterText(find.byType(TextField).at(0), 'Fresh');
      await tester.enterText(find.byType(TextField).at(1), ' space-1 ');
      await tester.enterText(find.byType(TextField).at(2), 'schema-1');
      await tester.enterText(_codeBox(0), '{"name": "A"}');
      await tester.tap(find.text('Register schema'));
      await tester.pumpAndSettle();
      final Map<String, Object?> call = repo.calls.single;
      expect(call['kind'], 'create');
      expect(call['spaceId'], 'space-1');
      expect(call['schemaId'], 'schema-1');
      expect(call['dhiway'], isNull);
      expect(
        find.textContaining('already registered for your organization'),
        findsOneWidget,
      );
    });

    testWidgets('register requires both IDs', (WidgetTester tester) async {
      final _FakeRepo repo = _FakeRepo();
      await _pumpEditor(tester, repo, const SchemaConfigEditorArgs());
      await tester.enterText(find.byType(TextField).at(0), 'Fresh');
      await tester.enterText(_codeBox(0), '{"name": "A"}');
      await tester.tap(find.text('Register schema'));
      await tester.pumpAndSettle();
      expect(repo.calls, isEmpty);
      expect(find.text('Enter the existing Dhiway space ID.'), findsOneWidget);
      expect(find.text('Enter the existing Dhiway schema ID.'), findsOneWidget);
    });
  });
}
