import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../../core/router/app_router.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/widgets/org_top_bar.dart';
import '../../../../auth/application/auth_notifier.dart';
import '../../../../auth/application/auth_state.dart';
import 'human_batch_industry.dart';
import 'product_batch_navigation.dart';

enum _BatchType { human, product }

class BatchTypeSelectionPage extends ConsumerStatefulWidget {
  const BatchTypeSelectionPage({super.key});

  @override
  ConsumerState<BatchTypeSelectionPage> createState() =>
      _BatchTypeSelectionPageState();
}

class _BatchTypeSelectionPageState
    extends ConsumerState<BatchTypeSelectionPage> {
  _BatchType? _selected = _BatchType.human;
  bool _didAutoSkip = false;

  static const double _referenceWidth = 402;
  static const Color _panelBg = Color(0xFFF7F9FC);
  static const Color _cardBorder = Color(0xFFDBEAFE);
  static const Color _chipBorder = Color(0xFFF3F4F6);
  static const Color _chipBg = Color(0xFFF9FAFB);

  void _showGstRequiredSnack(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text(
          'GST verification is required before creating a batch.',
        ),
        action: SnackBarAction(
          label: 'Open Profile',
          onPressed: () => context.push(AppRouter.settingsPath),
        ),
      ),
    );
  }

  void _showServiceTypeRequiredSnack(BuildContext context) {
    final String backendMessage =
        (ref
                    .read(authNotifierProvider)
                    .valueOrNull
                    ?.userProfile
                    ?.industryTypeMessage ??
                '')
            .trim();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          backendMessage.isNotEmpty ? backendMessage : kServiceTypeUnsetMessage,
        ),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'Open Profile',
          onPressed: () => context.push(AppRouter.settingsPath),
        ),
      ),
    );
  }

  void _continue(
    BuildContext context,
    _BatchType? selected, {
    required bool gstVerified,
    required bool serviceTypeUnset,
  }) {
    if (selected == null) return;
    if (!gstVerified) {
      _showGstRequiredSnack(context);
      return;
    }
    // No service type saved: the backend still allows batches, but the app
    // blocks them until Human or Product is chosen in Profile
    // (industry profile alignment, service_type_unset).
    if (serviceTypeUnset) {
      _showServiceTypeRequiredSnack(context);
      return;
    }

    switch (selected) {
      case _BatchType.human:
        context.push(AppRouter.verificationChecksPath);
      case _BatchType.product:
        context.push(AppRouter.productSectorSelectorPath);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<AuthState> authAsync = ref.watch(authNotifierProvider);
    final String serviceType = (authAsync.value?.userProfile?.serviceType ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final bool lockedToHuman = serviceType == 'human';
    final bool lockedToProduct = serviceType == 'product';
    final bool isLocked = lockedToHuman || lockedToProduct;
    final bool gstVerified =
        authAsync.valueOrNull?.userProfile?.gstVerified == true;
    final _BatchType? effectiveSelection = lockedToHuman
        ? _BatchType.human
        : lockedToProduct
        ? _BatchType.product
        : _selected;

    // Type already saved in settings: skip the chooser entirely and jump
    // straight into the flow (same destination as tapping Continue).
    if (isLocked && gstVerified && !_didAutoSkip) {
      _didAutoSkip = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        if (lockedToHuman) {
          context.pushReplacement(AppRouter.verificationChecksPath);
          return;
        }
        await openProductBatchFlowForSavedIndustry(
          context: context,
          ref: ref,
          profile: authAsync.valueOrNull?.userProfile,
          replace: true,
        );
      });
    }

    return Scaffold(
      backgroundColor: AppColors.brandBlue,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double contentWidth = constraints.maxWidth < _referenceWidth
                ? constraints.maxWidth
                : _referenceWidth;
            final double scale = contentWidth / _referenceWidth;
            double s(double value) => value * scale;

            final EdgeInsets panelPadding = EdgeInsets.fromLTRB(
              s(16),
              s(32),
              s(16),
              0,
            );

            return Center(
              child: SizedBox(
                width: contentWidth,
                height: constraints.maxHeight,
                child: Column(
                  children: <Widget>[
                    Padding(
                      padding: EdgeInsets.fromLTRB(s(16), s(8), s(16), 0),
                      child: const OrgTopBar(title: 'New Batch'),
                    ),
                    SizedBox(height: s(24)),
                    Expanded(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: _panelBg,
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(s(20)),
                          ),
                        ),
                        child: Column(
                          children: <Widget>[
                            Expanded(
                              child: SingleChildScrollView(
                                padding: panelPadding.copyWith(bottom: s(24)),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    SizedBox(height: s(12)),
                                    Text(
                                      'Choose Batch Type',
                                      style: TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: s(24),
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: s(1.18),
                                        height: 17.7507286 / 24,
                                        color: const Color(0xFF323232),
                                      ),
                                    ),
                                    SizedBox(height: s(16)),
                                    Text(
                                      'Select the type of verification you want to perform.',
                                      style: TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: s(12),
                                        fontWeight: FontWeight.w500,
                                        letterSpacing: s(1.18),
                                        height: 17.7507286 / 12,
                                        color: const Color(0xFF9CA3AF),
                                      ),
                                    ),
                                    SizedBox(height: s(24)),
                                    if (!lockedToProduct) ...<Widget>[
                                      _FigmaBatchTypeCard(
                                        scale: scale,
                                        title: 'Human Verification',
                                        subtitle:
                                            'Verify identities of individuals - workers, agents, drivers, students & more',
                                        subtitleFontSize: 12,
                                        svgAssetPath:
                                            'assets/icons/figma/new_batch_human.svg',
                                        tags: const <String>[
                                          'Workforce',
                                          'Gig Economy',
                                          'Insurance',
                                          'Recruitment',
                                        ],
                                        selected:
                                            effectiveSelection ==
                                            _BatchType.human,
                                        showLeftStrip:
                                            effectiveSelection ==
                                            _BatchType.human,
                                        onTap: isLocked
                                            ? null
                                            : () => setState(
                                                () => _selected =
                                                    _BatchType.human,
                                              ),
                                      ),
                                      if (!lockedToHuman)
                                        SizedBox(height: s(16)),
                                    ],
                                    if (!lockedToHuman) ...<Widget>[
                                      _FigmaBatchTypeCard(
                                        scale: scale,
                                        title: 'Product Verification',
                                        subtitle:
                                            'Issue digital certificates for products stored on blockchain',
                                        subtitleFontSize: 14,
                                        svgAssetPath:
                                            'assets/icons/figma/new_batch_product.svg',
                                        tags: const <String>[
                                          'Consumer Goods',
                                          'Beauty & Cosmetics',
                                          'Electronics & Appliances',
                                          'EV & Automotive',
                                        ],
                                        selected:
                                            effectiveSelection ==
                                            _BatchType.product,
                                        showLeftStrip:
                                            effectiveSelection ==
                                            _BatchType.product,
                                        onTap: isLocked
                                            ? null
                                            : () => setState(
                                                () => _selected =
                                                    _BatchType.product,
                                              ),
                                      ),
                                    ],
                                    SizedBox(height: s(24)),
                                  ],
                                ),
                              ),
                            ),
                            _BottomNav(
                              scale: scale,
                              child: _ContinueButton(
                                scale: scale,
                                enabled:
                                    effectiveSelection != null && gstVerified,
                                onTap: () => _continue(
                                  context,
                                  effectiveSelection,
                                  gstVerified: gstVerified,
                                  serviceTypeUnset: !isLocked,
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

class _FigmaBatchTypeCard extends StatelessWidget {
  const _FigmaBatchTypeCard({
    required this.scale,
    required this.svgAssetPath,
    required this.title,
    required this.subtitle,
    required this.subtitleFontSize,
    required this.tags,
    required this.selected,
    required this.showLeftStrip,
    this.onTap,
  });

  final double scale;
  final String svgAssetPath;
  final String title;
  final String subtitle;
  final double subtitleFontSize;
  final List<String> tags;
  final bool selected;
  final bool showLeftStrip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    double s(double v) => v * scale;

    final Color chipBg = selected
        ? AppColors.brandBlue.withAlpha(26)
        : _BatchTypeSelectionPageState._chipBg;
    final Color chipBorder = selected
        ? AppColors.brandBlue.withAlpha(102)
        : _BatchTypeSelectionPageState._chipBorder;
    final Color chipFg = selected
        ? AppColors.brandBlue
        : AppColors.textTertiary;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(s(16)),
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(s(16)),
            border: Border.all(color: _BatchTypeSelectionPageState._cardBorder),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: const Color(0xFF3B82F6).withAlpha(20),
                blurRadius: s(20),
                spreadRadius: s(-2),
                offset: Offset(0, s(4)),
              ),
            ],
          ),
          child: Stack(
            children: <Widget>[
              if (showLeftStrip)
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: Container(
                    width: s(6),
                    decoration: BoxDecoration(
                      color: AppColors.brandBlue,
                      borderRadius: BorderRadius.only(
                        topLeft: Radius.circular(s(16)),
                        bottomLeft: Radius.circular(s(16)),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.fromLTRB(s(24), s(24), s(24), s(24)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Container(
                          width: s(48),
                          height: s(48),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEEF6FF),
                            borderRadius: BorderRadius.circular(s(12)),
                            border: Border.all(
                              color: _BatchTypeSelectionPageState._cardBorder,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: SvgPicture.asset(
                            svgAssetPath,
                            width: s(30),
                            height: s(30),
                            colorFilter: selected
                                ? const ColorFilter.mode(
                                    AppColors.brandBlue,
                                    BlendMode.srcIn,
                                  )
                                : null,
                          ),
                        ),
                        const Spacer(),
                        if (selected)
                          Container(
                            width: s(24),
                            height: s(24),
                            decoration: BoxDecoration(
                              color: AppColors.brandBlue,
                              borderRadius: BorderRadius.circular(s(9999)),
                            ),
                            alignment: Alignment.center,
                            child: SvgPicture.asset(
                              'assets/icons/figma/new_batch_check.svg',
                              width: s(10.5),
                              height: s(7.5),
                            ),
                          ),
                      ],
                    ),
                    SizedBox(height: s(16)),
                    Text(
                      title,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: s(20),
                        fontWeight: FontWeight.w600,
                        height: 28 / 20,
                        color: const Color(0xFF111827),
                      ),
                    ),
                    SizedBox(height: s(12)),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: s(subtitleFontSize),
                        fontWeight: FontWeight.w400,
                        height: 22.75 / subtitleFontSize,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                    SizedBox(height: s(16)),
                    Wrap(
                      spacing: s(7),
                      runSpacing: s(6),
                      children: <Widget>[
                        for (final String tag in tags)
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: s(12),
                              vertical: s(6),
                            ),
                            decoration: BoxDecoration(
                              color: chipBg,
                              borderRadius: BorderRadius.circular(s(8)),
                              border: Border.all(color: chipBorder),
                            ),
                            child: Text(
                              tag.toUpperCase(),
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: s(11),
                                fontWeight: FontWeight.w600,
                                letterSpacing: s(0.55),
                                height: 1.5,
                                color: chipFg,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContinueButton extends StatefulWidget {
  const _ContinueButton({
    required this.scale,
    required this.enabled,
    required this.onTap,
  });

  final double scale;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_ContinueButton> createState() => _ContinueButtonState();
}

class _ContinueButtonState extends State<_ContinueButton> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    double s(double v) => v * widget.scale;

    final Widget content = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Text(
          'Continue',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: s(18),
            fontWeight: FontWeight.w700,
            height: 28 / 18,
            color: Colors.white,
          ),
        ),
        SizedBox(width: s(10)),
        SvgPicture.asset(
          'assets/icons/figma/new_batch_continue_arrow.svg',
          width: s(16),
          height: s(16),
          colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn),
        ),
      ],
    );

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 150),
      opacity: widget.enabled ? 1 : 0.45,
      child: SizedBox(
        height: s(60),
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.brandBlue,
            borderRadius: BorderRadius.circular(s(16)),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(s(16)),
              onTap: widget.enabled ? widget.onTap : null,
              onHighlightChanged: (bool value) =>
                  setState(() => _isPressed = value),
              child: AnimatedScale(
                duration: const Duration(milliseconds: 90),
                scale: _isPressed ? 0.985 : 1,
                child: Center(child: content),
              ),
            ),
          ),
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
          padding: EdgeInsets.fromLTRB(
            s(13.604),
            s(12.864),
            s(13.668),
            s(12.864),
          ),
          decoration: BoxDecoration(
            color: Colors.white.withAlpha(204),
            border: Border(
              top: BorderSide(color: const Color(0xFFF3F4F6), width: s(1.072)),
            ),
          ),
          child: SafeArea(top: false, child: child),
        ),
      ),
    );
  }
}
