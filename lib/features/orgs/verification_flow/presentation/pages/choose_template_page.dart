import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../../core/router/app_router.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/widgets/org_top_bar.dart';
import '../widgets/schema_config_selector.dart';

/// Choose Template step (route [AppRouter.chooseTemplatePath]), shown before
/// the Human Excel/OCR upload and the Product / Warranty upload, like the
/// web app's ChooseTemplate / ProductChooseTemplate pages.
///
/// Query parameters:
/// * `space`  – `human` | `product` | `warranty`;
/// * `next`   – the upload page to open on Continue. Every other query
///   parameter (and `extra`) is forwarded to it, plus `schema` = the chosen
///   template's label and `schema_id` = its id (both left out for the
///   default / Standard template);
/// * `schema`, `schema_id` – a previous choice to preselect (matched by
///   label, then by id after a rename);
/// * `pick=1` – pick mode: Continue pops a [SchemaTemplatePick] instead of
///   opening `next` (used by "Change" on the upload pages).
///
/// Organizations without templates skip this step automatically.
class ChooseTemplatePage extends ConsumerStatefulWidget {
  const ChooseTemplatePage({super.key});

  /// Opens the template step in front of [nextPath].
  static void open(
    BuildContext context, {
    required String spaceType,
    required String nextPath,
    Map<String, String> queryParameters = const <String, String>{},
    Object? extra,
  }) {
    final Uri uri = Uri(
      path: AppRouter.chooseTemplatePath,
      queryParameters: <String, String>{
        ...queryParameters,
        'space': spaceType,
        'next': nextPath,
      },
    );
    context.push(uri.toString(), extra: extra);
  }

  /// Opens the page in pick mode; resolves to the new choice, or null when
  /// the user backed out.
  static Future<SchemaTemplatePick?> pick(
    BuildContext context, {
    required String spaceType,
    String? current,
    String? currentId,
  }) {
    final Uri uri = Uri(
      path: AppRouter.chooseTemplatePath,
      queryParameters: <String, String>{
        'space': spaceType,
        'pick': '1',
        if (current != null && current.trim().isNotEmpty)
          'schema': current.trim(),
        if (current != null && currentId != null && currentId.trim().isNotEmpty)
          'schema_id': currentId.trim(),
      },
    );
    return context.push<SchemaTemplatePick>(uri.toString());
  }

  @override
  ConsumerState<ChooseTemplatePage> createState() => _ChooseTemplatePageState();
}

class _ChooseTemplatePageState extends ConsumerState<ChooseTemplatePage> {
  bool _didInit = false;
  String _spaceType = 'human';
  String _next = '';
  bool _pickMode = false;
  Map<String, String> _forward = const <String, String>{};
  Object? _extra;

  String? _label;
  String? _initialId;
  SchemaPickerStatus _status = SchemaPickerStatus.loading;
  bool _leaving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didInit) return;
    _didInit = true;
    final GoRouterState state = GoRouterState.of(context);
    final Map<String, String> qp = state.uri.queryParameters;
    final String space = (qp['space'] ?? '').trim().toLowerCase();
    _spaceType = const <String>{'human', 'product', 'warranty'}.contains(space)
        ? space
        : 'human';
    _next = (qp['next'] ?? '').trim();
    _pickMode = qp['pick'] == '1';
    final String schema = (qp['schema'] ?? '').trim();
    _label = schema.isEmpty ? null : schema;
    final String schemaId = (qp['schema_id'] ?? '').trim();
    _initialId = _label == null || schemaId.isEmpty ? null : schemaId;
    _forward = <String, String>{
      for (final MapEntry<String, String> e in qp.entries)
        if (!const <String>{
          'space',
          'next',
          'pick',
          'schema',
          'schema_id',
        }.contains(e.key))
          e.key: e.value,
    };
    _extra = state.extra;
  }

  bool get _canContinue =>
      _status == SchemaPickerStatus.ready ||
      _status == SchemaPickerStatus.usingDefault;

  void _onStatus(SchemaPickerStatus status) {
    if (!mounted) return;
    setState(() => _status = status);
    if (status == SchemaPickerStatus.empty) _proceed(skip: true);
  }

  void _proceed({bool skip = false}) {
    if (_leaving) return;
    final String? label = skip ? null : _label;
    // Remember `{id, label}` so a later rename is still followed.
    final String? id = SchemaConfigSelector.matchSelection(
      ref,
      _spaceType,
      label,
    ).config?.id;
    if (_pickMode) {
      _leaving = true;
      context.pop(SchemaTemplatePick(label, id));
      return;
    }
    if (_next.isEmpty) return;
    _leaving = skip;
    final Uri uri = Uri(
      path: _next,
      queryParameters: <String, String>{
        ..._forward,
        if (label != null && label.isNotEmpty) 'schema': label,
        if (label != null && id != null && id.isNotEmpty) 'schema_id': id,
      },
    );
    if (skip) {
      // No templates: this step never shows, and Back skips it too.
      context.pushReplacement(uri.toString(), extra: _extra);
    } else {
      context.push(uri.toString(), extra: _extra);
    }
  }

  String get _subtitle => switch (_spaceType) {
    'product' => 'Choose the certificate design for this product batch.',
    'warranty' => 'Choose the certificate design for this warranty batch.',
    _ => 'Choose the certificate design for this batch.',
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.brandBlue,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            const double referenceWidth = 402;
            final double contentWidth = constraints.maxWidth < referenceWidth
                ? constraints.maxWidth
                : referenceWidth;
            final double scale = contentWidth / referenceWidth;
            double s(double v) => v * scale;

            return Center(
              child: SizedBox(
                width: contentWidth,
                height: constraints.maxHeight,
                child: Column(
                  children: <Widget>[
                    Padding(
                      padding: EdgeInsets.fromLTRB(s(16), s(8), s(16), 0),
                      child: const OrgTopBar(title: 'Template'),
                    ),
                    SizedBox(height: s(21)),
                    Expanded(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: const Color(0xFFF7F9FC),
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(s(20)),
                          ),
                        ),
                        child: Column(
                          children: <Widget>[
                            Expanded(
                              child: ListView(
                                padding: EdgeInsets.fromLTRB(
                                  s(16),
                                  s(32),
                                  s(16),
                                  s(24),
                                ),
                                children: <Widget>[
                                  Text(
                                    'Choose Template',
                                    style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: s(32),
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: s(1.18),
                                      height: 34 / 32,
                                      color: const Color(0xFF3A3A3A),
                                    ),
                                  ),
                                  SizedBox(height: s(14)),
                                  Text(
                                    _subtitle,
                                    style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: s(12),
                                      fontWeight: FontWeight.w500,
                                      letterSpacing: s(1.18),
                                      height: 17.75 / 12,
                                      color: const Color(0xFF94A3B8),
                                    ),
                                  ),
                                  SizedBox(height: s(24)),
                                  SchemaConfigSelector(
                                    spaceType: _spaceType,
                                    value: _label,
                                    valueId: _initialId,
                                    grid: true,
                                    padding: EdgeInsets.zero,
                                    onStatusChanged: _onStatus,
                                    onChanged: (String? v) =>
                                        setState(() => _label = v),
                                  ),
                                ],
                              ),
                            ),
                            _BottomNav(
                              scale: scale,
                              child: SizedBox(
                                width: double.infinity,
                                child: ElevatedButton(
                                  onPressed: _canContinue ? _proceed : null,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.brandBlue,
                                    disabledBackgroundColor: AppColors.brandBlue
                                        .withAlpha(90),
                                    foregroundColor: Colors.white,
                                    disabledForegroundColor: Colors.white
                                        .withAlpha(180),
                                    elevation: 0,
                                    padding: EdgeInsets.symmetric(
                                      vertical: s(18),
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(
                                        s(20),
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: <Widget>[
                                      Text(
                                        _pickMode ? 'Use template' : 'Continue',
                                        style: TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: s(18),
                                          fontWeight: FontWeight.w700,
                                          height: 28 / 18,
                                          color: Colors.white,
                                        ),
                                      ),
                                      SizedBox(width: s(10)),
                                      Icon(
                                        _pickMode
                                            ? Icons.check_rounded
                                            : Icons.arrow_forward_rounded,
                                        color: Colors.white,
                                        size: s(18),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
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
}

class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.scale, required this.child});

  final double scale;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    double s(double v) => v * scale;
    return ClipRRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: s(12.864), sigmaY: s(12.864)),
        child: Container(
          padding: EdgeInsets.fromLTRB(s(13.6), s(12.9), s(13.7), s(12.9)),
          decoration: BoxDecoration(
            color: Colors.white.withAlpha(204),
            border: Border(
              top: BorderSide(color: const Color(0xFFF3F4F6), width: s(1.07)),
            ),
          ),
          child: SafeArea(top: false, child: child),
        ),
      ),
    );
  }
}
