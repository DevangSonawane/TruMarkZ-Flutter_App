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

/// Serves `GET …/schema-configs/{id}` from a map.
class _GetApi extends _FakeApi {
  _GetApi(this.byId);

  final Map<String, Map<String, dynamic>> byId;
  final List<String> paths = <String>[];

  @override
  Future<dynamic> verificationGetAny(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    paths.add(path);
    return byId[path.split('/').last];
  }
}

/// Records editor calls instead of hitting the network.
class _FakeRepo extends VerificationRepository {
  _FakeRepo() : super(_FakeApi());

  final List<Map<String, Object?>> calls = <Map<String, Object?>>[];
  final List<String> gets = <String>[];
  ApiException? failWith;
  List<String> warnings = const <String>[];
  List<Map<String, dynamic>> warningDetails = const <Map<String, dynamic>>[];

  /// What `GET …/schema-configs/{id}` returns, keyed by id.
  final Map<String, Map<String, dynamic>> stored =
      <String, Map<String, dynamic>>{};

  Future<SchemaConfigSaveResponse> _respond(Map<String, Object?> call) async {
    calls.add(call);
    if (failWith != null) throw failWith!;
    return SchemaConfigSaveResponse.fromJson(<String, dynamic>{
      'config': _configJson(id: 'cfg-new'),
      'warnings': warnings,
      'warning_details': warningDetails,
    });
  }

  @override
  Future<SchemaConfig> getSchemaConfig({
    required String orgId,
    required String configId,
  }) async {
    gets.add(configId);
    return SchemaConfig.fromJson(stored[configId] ?? _configJson(id: configId));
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
    'inputMap': inputMap,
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
    bool clearSampleRecord = false,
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
    'clearSample': clearSampleRecord,
    'dhiway': dhiwaySchema,
    'clear': clearDhiwaySchema,
    'localFields': localFields,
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

Finder get _codeBoxes => find.byWidgetPredicate(
  (Widget w) => w is TextField && (w.maxLines ?? 1) > 1,
);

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

  group('Single-schema GET', () {
    test('reads sample_record_stored and newer_version_id', () {
      final SchemaConfig legacy = SchemaConfig.fromJson(<String, dynamic>{
        ..._configJson(),
        'sample_record': null,
        'sample_record_stored': false,
        'newer_version_id': 'cfg-2',
      });
      expect(legacy.sampleRecordStored, isFalse);
      expect(legacy.newerVersionId, 'cfg-2');
      final SchemaConfig fresh = SchemaConfig.fromJson(
        _configJson(sampleRecord: <String, dynamic>{'colour': ''}),
      );
      expect(fresh.sampleRecordStored, isTrue);
      expect(fresh.newerVersionId, isNull);
    });

    test('getLatestSchemaConfig follows newer_version_id', () async {
      final _GetApi api = _GetApi(<String, Map<String, dynamic>>{
        'cfg-1': <String, dynamic>{
          ..._configJson(id: 'cfg-1'),
          'newer_version_id': 'cfg-2',
        },
        'cfg-2': _configJson(
          id: 'cfg-2',
          sampleRecord: <String, dynamic>{'colour': ''},
        ),
      });
      final SchemaConfig latest = await VerificationRepository(
        api,
      ).getLatestSchemaConfig(orgId: 'org-1', configId: 'cfg-1');
      expect(latest.id, 'cfg-2');
      expect(api.paths, <String>[
        '/auth/organizations/org-1/schema-configs/cfg-1',
        '/auth/organizations/org-1/schema-configs/cfg-2',
      ]);
    });

    test('version clear_sample_record replaces sample_record', () async {
      final _FakeApi api = _FakeApi();
      await VerificationRepository(api).createSchemaConfigVersion(
        orgId: 'org-1',
        configId: 'cfg-1',
        spaceType: 'product',
        schemaVariant: '',
        schemaId: 's',
        spaceId: 'p',
        label: 'L',
        sampleRecord: <String, dynamic>{'ignored': true},
        clearSampleRecord: true,
      );
      final Map<String, dynamic> body =
          api.posts.single.$2! as Map<String, dynamic>;
      expect(body['clear_sample_record'], isTrue);
      expect(body.containsKey('sample_record'), isFalse);
      expect(body.containsKey('local_fields'), isFalse);
      expect(body.containsKey('input_map'), isFalse);
      expect(body.containsKey('output_map'), isFalse);
    });
  });

  group('SchemaConfigEditorPage', () {
    final SchemaConfig listCopy = SchemaConfig.fromJson(
      _configJson(isDefault: true),
    );
    Map<String, dynamic> savedJson({String id = 'cfg-1'}) => _configJson(
      id: id,
      isDefault: true,
      dhiwaySchema: <String, dynamic>{'title': 'Org badge v2'},
      sampleRecord: <String, dynamic>{'name': 'Asha'},
      inputMap: <String, dynamic>{'full_name': 'name', 'legacy_key': 'emp'},
    );

    testWidgets('edit loads the saved sample with GET', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo()..stored['cfg-1'] = savedJson();
      await _pumpEditor(
        tester,
        repo,
        SchemaConfigEditorArgs(existing: listCopy),
      );
      expect(repo.gets, <String>['cfg-1']);
      expect(find.text('Staff'), findsOneWidget);
      expect(find.text('schema-abc'), findsOneWidget);
      expect(find.text('space-xyz'), findsOneWidget);
      expect(find.textContaining('"name": "Asha"'), findsOneWidget);
      // Dhiway schema is read-only, not in an editor.
      expect(find.text('Verified against the Dhiway schema'), findsOneWidget);
      expect(_codeBoxes, findsOneWidget);
      final Switch sw = tester.widget<Switch>(find.byType(Switch).first);
      expect(sw.value, isTrue);
      expect(sw.onChanged, isNull);
    });

    testWidgets('edit follows newer_version_id before prefilling', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo()
        ..stored['cfg-1'] = <String, dynamic>{
          ..._configJson(id: 'cfg-1'),
          'newer_version_id': 'cfg-2',
        }
        ..stored['cfg-2'] = savedJson(id: 'cfg-2');
      await _pumpEditor(
        tester,
        repo,
        SchemaConfigEditorArgs(existing: listCopy),
      );
      expect(repo.gets, <String>['cfg-1', 'cfg-2']);
      await tester.tap(find.text('Save new version'));
      await tester.pumpAndSettle();
      expect(repo.calls.single['configId'], 'cfg-2');
    });

    testWidgets('not-stored sample shows paste-again message', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo()
        ..stored['cfg-1'] = <String, dynamic>{
          ..._configJson(),
          'sample_record': null,
          'sample_record_stored': false,
        };
      await _pumpEditor(
        tester,
        repo,
        SchemaConfigEditorArgs(existing: listCopy),
      );
      expect(
        find.textContaining('original sample JSON wasn\'t saved'),
        findsOneWidget,
      );
      expect(tester.widget<TextField>(_codeBoxes).controller!.text, isEmpty);
    });

    testWidgets('unchanged edit sends nothing the backend keeps', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo()..stored['cfg-1'] = savedJson();
      await _pumpEditor(
        tester,
        repo,
        SchemaConfigEditorArgs(existing: listCopy),
      );
      await tester.tap(find.text('Save new version'));
      await tester.pumpAndSettle();
      final Map<String, Object?> call = repo.calls.single;
      expect(call['kind'], 'version');
      expect(call['sample'], isNull);
      expect(call['clearSample'], isFalse);
      expect(call['dhiway'], isNull);
      expect(call['clear'], isFalse);
      expect(call['localFields'], isNull);
      expect(call['inputMap'], isNull);
      expect(call['outputMap'], isNull);
      expect(call['schemaId'], 'schema-abc');
      // Reloaded with the new config id, and the result is shown.
      expect(repo.gets.last, 'cfg-new');
      expect(find.textContaining('New version saved'), findsOneWidget);
      expect(find.text('employee_id'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(repo.calls, hasLength(1));
      expect(find.text('list'), findsOneWidget);
    });

    testWidgets('edited sample is sent; invalid or array JSON blocks save', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo()..stored['cfg-1'] = savedJson();
      await _pumpEditor(
        tester,
        repo,
        SchemaConfigEditorArgs(existing: listCopy),
      );
      await tester.enterText(_codeBoxes, '{"name": ');
      await tester.tap(find.text('Save new version'));
      await tester.pumpAndSettle();
      expect(find.textContaining('isn\'t valid JSON'), findsOneWidget);
      await tester.enterText(_codeBoxes, '[{"name": "A"}]');
      await tester.tap(find.text('Save new version'));
      await tester.pumpAndSettle();
      expect(find.textContaining('not an array'), findsOneWidget);
      expect(repo.calls, isEmpty);

      await tester.enterText(_codeBoxes, '{"name": "B", "colour": ""}');
      await tester.tap(find.text('Save new version'));
      await tester.pumpAndSettle();
      expect(repo.calls.single['sample'], <String, dynamic>{
        'name': 'B',
        'colour': '',
      });
    });

    testWidgets('Remove saved sends clear_sample_record', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo()..stored['cfg-1'] = savedJson();
      await _pumpEditor(
        tester,
        repo,
        SchemaConfigEditorArgs(existing: listCopy),
      );
      await tester.tap(find.text('Remove saved'));
      await tester.pump();
      await tester.tap(find.text('Save new version'));
      await tester.pumpAndSettle();
      expect(repo.calls.single['clearSample'], isTrue);
      expect(repo.calls.single['sample'], isNull);
    });

    testWidgets('advanced field edits send local_fields', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo()..stored['cfg-1'] = savedJson();
      await _pumpEditor(
        tester,
        repo,
        SchemaConfigEditorArgs(existing: listCopy),
      );
      await tester.tap(find.text('Advanced settings'));
      await tester.tap(find.byType(Switch).last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'e.g. Color, Shade'),
        'Emp ID, Staff No',
      );
      await tester.tap(find.text('Save new version'));
      await tester.pumpAndSettle();
      final List<SchemaLocalField> fields =
          repo.calls.single['localFields']! as List<SchemaLocalField>;
      expect(fields.single.name, 'employee_id');
      expect(fields.single.aliases, <String>['Emp ID', 'Staff No']);
    });

    testWidgets('output_map edits are sent; TruMarkZ targets are blocked', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo()..stored['cfg-1'] = savedJson();
      await _pumpEditor(
        tester,
        repo,
        SchemaConfigEditorArgs(existing: listCopy),
      );
      // Default (read-only) switch first, then Advanced settings.
      await tester.tap(find.byType(Switch).at(1));
      await tester.pumpAndSettle();
      // Saved row: emp -> employee_id.
      expect(find.text('employee_id'), findsWidgets);
      await tester.tap(find.text('Add mapping'));
      await tester.pumpAndSettle();
      final Finder fieldBoxes = find.widgetWithText(TextField, 'colour');
      final Finder targetBoxes = find.widgetWithText(TextField, 'color');
      await tester.enterText(fieldBoxes.last, 'shade');
      await tester.enterText(targetBoxes.last, 'product_image');
      await tester.tap(find.text('Save new version'));
      await tester.pumpAndSettle();
      expect(repo.calls, isEmpty);
      expect(find.textContaining('TruMarkZ fills itself;'), findsOneWidget);

      await tester.enterText(targetBoxes.last, 'colour_name');
      await tester.tap(find.text('Save new version'));
      await tester.pumpAndSettle();
      expect(repo.calls.single['outputMap'], <String, String>{
        'emp': 'employee_id',
        'shade': 'colour_name',
      });
    });

    testWidgets('SuperAdmin schema opens read-only with the 403 message', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo()
        ..stored['cfg-1'] = <String, dynamic>{
          ...savedJson(),
          'created_by_role': 'super_admin',
        };
      await _pumpEditor(
        tester,
        repo,
        SchemaConfigEditorArgs(existing: listCopy),
      );
      expect(find.text('Managed by TruMarkZ'), findsOneWidget);
      expect(
        find.textContaining('Only a SuperAdmin can change this schema'),
        findsOneWidget,
      );
      expect(find.text('Save new version'), findsNothing);
      await tester.tap(find.text('Back to schemas'));
      await tester.pumpAndSettle();
      expect(repo.calls, isEmpty);
      expect(find.text('list'), findsOneWidget);
    });

    testWidgets('version 403 is SuperAdmin-only; 409 offers newest version', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo()
        ..stored['cfg-1'] = savedJson()
        ..failWith = const ApiException(statusCode: 403, message: 'Forbidden');
      await _pumpEditor(
        tester,
        repo,
        SchemaConfigEditorArgs(existing: listCopy),
      );
      await tester.tap(find.text('Save new version'));
      await tester.pumpAndSettle();
      expect(find.text('Couldn\'t save the new version'), findsOneWidget);
      expect(
        find.textContaining('Only a SuperAdmin can change this schema'),
        findsOneWidget,
      );

      repo.failWith = const ApiException(
        statusCode: 409,
        message: 'This is not the newest version',
      );
      await tester.tap(find.text('Save new version'));
      await tester.pumpAndSettle();
      expect(find.textContaining('isn\'t the newest version'), findsOneWidget);
      expect(find.text('Load newest version'), findsOneWidget);
    });

    testWidgets('warning_details are shown by severity after save', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo()
        ..warnings = <String>['plain warning text']
        ..warningDetails = <Map<String, dynamic>>[
          <String, dynamic>{
            'code': 'SAMPLE_FIELDS_SENT_UNVERIFIED',
            'severity': 'warning',
            'fields': <String>['colour'],
            'message': 'Sent unverified',
          },
        ];
      await _pumpEditor(tester, repo, const SchemaConfigEditorArgs());
      await tester.enterText(find.byType(TextField).at(0), 'Product Schema');
      await tester.enterText(find.byType(TextField).at(1), 'space-1');
      await tester.enterText(find.byType(TextField).at(2), 'schema-1');
      await tester.enterText(_codeBoxes, '{"colour": ""}');
      await tester.tap(find.text('Register schema'));
      await tester.pumpAndSettle();
      expect(find.text('Schema registered'), findsOneWidget);
      expect(find.text('Sent unverified'), findsOneWidget);
      expect(find.text('Fields: colour'), findsOneWidget);
      // Structured details replace the plain list.
      expect(find.textContaining('plain warning text'), findsNothing);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    });

    testWidgets('register flags an already registered pair locally', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo();
      await _pumpEditor(
        tester,
        repo,
        SchemaConfigEditorArgs(
          registered: <SchemaConfig>[listCopy],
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
      await tester.enterText(_codeBoxes, '{"name": "A"}');
      await tester.tap(find.text('Register schema'));
      await tester.pumpAndSettle();
      expect(repo.calls, isEmpty);
      expect(find.text('Couldn\'t register this schema'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(2), 'schema-new');
      await tester.pump();
      expect(find.textContaining('Not registered yet'), findsOneWidget);
    });

    testWidgets('register sends one sample and IDs; 409 is a duplicate', (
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
      await tester.enterText(_codeBoxes, '{"name": "A"}');
      await tester.tap(find.text('Register schema'));
      await tester.pumpAndSettle();
      final Map<String, Object?> call = repo.calls.single;
      expect(call['kind'], 'create');
      expect(call['spaceId'], 'space-1');
      expect(call['schemaId'], 'schema-1');
      expect(call['sample'], <String, dynamic>{'name': 'A'});
      expect(call['dhiway'], isNull);
      expect(call['inputMap'], isNull);
      expect(
        find.textContaining('already registered for your organization'),
        findsOneWidget,
      );
    });

    testWidgets('register needs both IDs and a sample', (
      WidgetTester tester,
    ) async {
      final _FakeRepo repo = _FakeRepo();
      await _pumpEditor(tester, repo, const SchemaConfigEditorArgs());
      await tester.enterText(find.byType(TextField).at(0), 'Fresh');
      await tester.tap(find.text('Register schema'));
      await tester.pumpAndSettle();
      expect(repo.calls, isEmpty);
      expect(find.text('Enter the existing Dhiway space ID.'), findsOneWidget);
      expect(find.text('Enter the existing Dhiway schema ID.'), findsOneWidget);
      expect(find.textContaining('Paste one sample JSON'), findsOneWidget);
    });
  });
}
