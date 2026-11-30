import 'dart:convert';

/// Organization-specific dynamic schema configuration
/// (`/auth/organizations/{org_id}/schema-configs`).
///
/// The app only selects configurations by `label` today, so `local_fields`
/// and the maps are kept as raw JSON rather than fully typed.
class SchemaConfig {
  const SchemaConfig({
    required this.id,
    required this.orgId,
    required this.spaceType,
    required this.schemaVariant,
    required this.schemaId,
    required this.spaceId,
    required this.label,
    required this.localFields,
    required this.inputMap,
    required this.outputMap,
    required this.version,
    required this.isActive,
    required this.isDefault,
    required this.previousVersionId,
    required this.createdBy,
    required this.createdByRole,
    required this.createdAt,
    required this.updatedAt,
    this.imageUrl,
    this.imageContentType,
    this.imageUpdatedAt,
    this.outputMapSources = const <String, dynamic>{},
    this.dhiwaySchema,
    this.sampleRecord,
    bool? sampleRecordStored,
    this.newerVersionId,
  }) : sampleRecordStored = sampleRecordStored ?? sampleRecord != null;

  final String id;
  final String orgId;

  /// `human`, `product` or `warranty`.
  final String spaceType;
  final String schemaVariant;
  final String schemaId;
  final String spaceId;

  /// Sent back as `schema_name` on batch creation.
  final String label;
  final List<SchemaLocalField> localFields;
  final Map<String, dynamic> inputMap;
  final Map<String, dynamic> outputMap;
  final int version;
  final bool isActive;
  final bool isDefault;
  final String? previousVersionId;
  final String? createdBy;
  final String createdByRole;
  final String createdAt;
  final String updatedAt;
  final String? imageUrl;
  final String? imageContentType;
  final String? imageUpdatedAt;
  final Map<String, dynamic> outputMapSources;

  /// The saved Dhiway schema definition (`dhiway_schema`), or null when the
  /// backend has none. Kept as raw JSON; the editor shows it verbatim.
  final Map<String, dynamic>? dhiwaySchema;

  /// The sample record this version was built from, when the backend
  /// returns it (`sample_record`).
  final Map<String, dynamic>? sampleRecord;

  /// `sample_record_stored`: false for schemas saved before samples were
  /// kept — the user has to paste the sample again.
  final bool sampleRecordStored;

  /// `newer_version_id`: set when this version was replaced; only the newest
  /// version can be saved, so the editor loads that id instead.
  final String? newerVersionId;

  /// The template has an image when `image_url` or `image_updated_at` is set.
  bool get hasImage =>
      (imageUrl ?? '').trim().isNotEmpty ||
      (imageUpdatedAt ?? '').trim().isNotEmpty;

  /// Cache key for the image bytes: changes when the image is replaced.
  /// The image itself is always fetched from
  /// `/auth/organizations/{org_id}/schema-configs/{id}/image`, never from
  /// `image_url` (that is only a "has / changed" signal).
  String imageCacheKey(String orgId) =>
      '${orgId.trim()}|$id|${(imageUpdatedAt ?? '').trim().isNotEmpty ? imageUpdatedAt!.trim() : (imageUrl ?? '').trim()}';

  /// `is_default` is read-only in the app: defaults are chosen in Dhiway
  /// Spaces, never through the schema-config API.
  ///
  /// Organization accounts get a 403 when editing or deactivating a
  /// SuperAdmin-managed configuration (image upload is still allowed).
  bool get isSuperAdminManaged =>
      createdByRole.trim().toLowerCase() == 'super_admin';

  /// For each mapped semantic field (`full_name`, `email`, …), the upload
  /// column names that feed it under this schema: its `input_map` source plus
  /// the aliases of the local field behind it, normalised with
  /// [normalizeSchemaColumn]. Mirrors the web's `schemaSourceColumns` — the
  /// backend applies this mapping before its own required-column checks.
  Map<String, List<String>> get sourceColumns {
    final Map<String, List<String>> out = <String, List<String>>{};
    inputMap.forEach((String semantic, dynamic rawSource) {
      final String source = rawSource?.toString() ?? '';
      final Set<String> names = <String>{normalizeSchemaColumn(source)};
      for (final SchemaLocalField f in localFields) {
        if (f.name != source && f.name != semantic) continue;
        names.addAll(f.aliases.map(normalizeSchemaColumn));
      }
      names.remove('');
      out[semantic] = names.toList();
    });
    return out;
  }

  factory SchemaConfig.fromJson(Map<String, dynamic> json) {
    final dynamic fieldsRaw = json['local_fields'];
    return SchemaConfig(
      id: (json['id'] ?? '').toString().trim(),
      orgId: (json['org_id'] ?? '').toString().trim(),
      spaceType: (json['space_type'] ?? '').toString().trim().toLowerCase(),
      schemaVariant: (json['schema_variant'] ?? '').toString().trim(),
      schemaId: (json['schema_id'] ?? '').toString().trim(),
      spaceId: (json['space_id'] ?? '').toString().trim(),
      label: (json['label'] ?? '').toString().trim(),
      localFields: fieldsRaw is List
          ? fieldsRaw
                .whereType<Map>()
                .map(
                  (Map e) =>
                      SchemaLocalField.fromJson(Map<String, dynamic>.from(e)),
                )
                .toList()
          : const <SchemaLocalField>[],
      inputMap: json['input_map'] is Map
          ? Map<String, dynamic>.from(json['input_map'] as Map)
          : <String, dynamic>{},
      outputMap: json['output_map'] is Map
          ? Map<String, dynamic>.from(json['output_map'] as Map)
          : <String, dynamic>{},
      version: int.tryParse((json['version'] ?? '').toString()) ?? 1,
      isActive: json['is_active'] != false,
      isDefault: json['is_default'] == true,
      previousVersionId: json['previous_version_id']?.toString(),
      createdBy: json['created_by']?.toString(),
      createdByRole: (json['created_by_role'] ?? '').toString(),
      createdAt: (json['created_at'] ?? '').toString(),
      updatedAt: (json['updated_at'] ?? '').toString(),
      imageUrl: _nullableString(json['image_url']),
      imageContentType: _nullableString(json['image_content_type']),
      imageUpdatedAt: _nullableString(json['image_updated_at']),
      outputMapSources: json['output_map_sources'] is Map
          ? Map<String, dynamic>.from(json['output_map_sources'] as Map)
          : const <String, dynamic>{},
      dhiwaySchema: _jsonObject(json['dhiway_schema']),
      sampleRecord: _jsonObject(json['sample_record']),
      sampleRecordStored: json['sample_record_stored'] is bool
          ? json['sample_record_stored'] as bool
          : null,
      newerVersionId: _nullableString(json['newer_version_id']),
    );
  }

  SchemaConfig copyWith({
    String? imageUrl,
    String? imageContentType,
    String? imageUpdatedAt,
  }) => SchemaConfig(
    id: id,
    orgId: orgId,
    spaceType: spaceType,
    schemaVariant: schemaVariant,
    schemaId: schemaId,
    spaceId: spaceId,
    label: label,
    localFields: localFields,
    inputMap: inputMap,
    outputMap: outputMap,
    version: version,
    isActive: isActive,
    isDefault: isDefault,
    previousVersionId: previousVersionId,
    createdBy: createdBy,
    createdByRole: createdByRole,
    createdAt: createdAt,
    updatedAt: updatedAt,
    imageUrl: imageUrl ?? this.imageUrl,
    imageContentType: imageContentType ?? this.imageContentType,
    imageUpdatedAt: imageUpdatedAt ?? this.imageUpdatedAt,
    outputMapSources: outputMapSources,
    dhiwaySchema: dhiwaySchema,
    sampleRecord: sampleRecord,
    sampleRecordStored: sampleRecordStored,
    newerVersionId: newerVersionId,
  );

  /// True when this config registers the given Dhiway space/schema pair.
  bool registers({required String spaceId, required String schemaId}) =>
      this.schemaId == schemaId.trim() && this.spaceId == spaceId.trim();
}

/// Accepts a JSON object or a JSON-encoded string of one; anything else
/// (null, blank, arrays) is treated as "no value".
Map<String, dynamic>? _jsonObject(dynamic value) {
  dynamic v = value;
  if (v is String) {
    final String raw = v.trim();
    if (raw.isEmpty) return null;
    try {
      v = jsonDecode(raw);
    } on FormatException {
      return null;
    }
  }
  return v is Map ? Map<String, dynamic>.from(v) : null;
}

String? _nullableString(dynamic value) {
  final String result = (value ?? '').toString().trim();
  return result.isEmpty ? null : result;
}

/// Same idea as the backend's `normalize_header`: case, surrounding space and
/// separators don't matter (`Applicant-Name` → `applicant_name`).
String normalizeSchemaColumn(String value) {
  return value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
}

/// Fills fields [columnIndex] could not find by their standard names with the
/// schema's mapped source/alias columns, so a file the server accepts under
/// that schema isn't rejected locally.
Map<String, int> withSchemaColumns(
  Map<String, int> columnIndex,
  List<String> header,
  SchemaConfig? config,
) {
  if (config == null) return columnIndex;
  final Map<String, int> byName = <String, int>{};
  for (int i = 0; i < header.length; i++) {
    final String key = normalizeSchemaColumn(header[i]);
    if (key.isNotEmpty) byName.putIfAbsent(key, () => i);
  }
  final Map<String, int> out = Map<String, int>.from(columnIndex);
  config.sourceColumns.forEach((String semantic, List<String> names) {
    if ((out[semantic] ?? -1) >= 0) return;
    for (final String name in names) {
      final int? i = byName[name];
      if (i != null) {
        out[semantic] = i;
        return;
      }
    }
  });
  return out;
}

class SchemaLocalField {
  const SchemaLocalField({
    required this.name,
    required this.type,
    required this.required,
    required this.nullable,
    required this.aliases,
    required this.path,
    this.description,
  });

  /// Display as-is (`address.city`, `items[].sku`, `["a.b"]`); never split.
  final String name;

  /// string/number/... plus `object`, `array`, `null`, `mixed`.
  final String type;
  final bool required;
  final bool nullable;
  final List<String> aliases;

  /// Object keys as written; `null` means "each array item".
  final List<String?> path;
  final String? description;

  SchemaLocalField copyWith({
    bool? required,
    List<String>? aliases,
    String? description,
    bool clearDescription = false,
  }) => SchemaLocalField(
    name: name,
    type: type,
    required: required ?? this.required,
    nullable: nullable,
    aliases: aliases ?? this.aliases,
    path: path,
    description: clearDescription ? null : (description ?? this.description),
  );

  factory SchemaLocalField.fromJson(Map<String, dynamic> json) {
    final dynamic aliasesRaw = json['aliases'];
    final dynamic pathRaw = json['path'];
    return SchemaLocalField(
      name: (json['name'] ?? '').toString(),
      type: (json['type'] ?? 'string').toString(),
      required: json['required'] == true,
      nullable: json['nullable'] == true,
      aliases: aliasesRaw is List
          ? aliasesRaw.map((dynamic e) => e.toString()).toList()
          : const <String>[],
      path: pathRaw is List
          ? pathRaw.map((dynamic e) => e?.toString()).toList()
          : const <String?>[],
      description: json['description']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'type': type,
    'required': required,
    'nullable': nullable,
    'aliases': aliases,
    if (path.isNotEmpty) 'path': path,
    if (description != null) 'description': description,
  };
}

/// Response of create / new-version calls.
class SchemaConfigSaveResponse {
  const SchemaConfigSaveResponse({
    required this.config,
    required this.warnings,
    required this.dhiwaySchemaProperties,
    required this.warningDetails,
  });

  final SchemaConfig config;

  /// Advisory only; text is not stable, display it without parsing.
  final List<String> warnings;

  /// Always `null` today: means "not verified against Dhiway".
  final List<String>? dhiwaySchemaProperties;
  final List<SchemaWarningDetail> warningDetails;

  factory SchemaConfigSaveResponse.fromJson(Map<String, dynamic> json) {
    final dynamic warningsRaw = json['warnings'];
    final dynamic propsRaw = json['dhiway_schema_properties'];
    final dynamic warningDetailsRaw = json['warning_details'];
    return SchemaConfigSaveResponse(
      config: SchemaConfig.fromJson(
        json['config'] is Map
            ? Map<String, dynamic>.from(json['config'] as Map)
            : <String, dynamic>{},
      ),
      warnings: warningsRaw is List
          ? warningsRaw.map((dynamic e) => e.toString()).toList()
          : const <String>[],
      dhiwaySchemaProperties: propsRaw is List
          ? propsRaw.map((dynamic e) => e.toString()).toList()
          : null,
      warningDetails: warningDetailsRaw is List
          ? warningDetailsRaw
                .whereType<Map>()
                .map(
                  (Map e) => SchemaWarningDetail.fromJson(
                    Map<String, dynamic>.from(e),
                  ),
                )
                .toList()
          : const <SchemaWarningDetail>[],
    );
  }
}

class SchemaWarningDetail {
  const SchemaWarningDetail({
    required this.code,
    required this.severity,
    required this.fields,
    required this.message,
  });
  final String code;
  final String severity;
  final List<String> fields;
  final String message;
  factory SchemaWarningDetail.fromJson(Map<String, dynamic> json) =>
      SchemaWarningDetail(
        code: (json['code'] ?? '').toString(),
        severity: (json['severity'] ?? '').toString(),
        fields: (json['fields'] as List? ?? const <dynamic>[])
            .map((dynamic e) => e.toString())
            .toList(),
        message: (json['message'] ?? '').toString(),
      );
}
