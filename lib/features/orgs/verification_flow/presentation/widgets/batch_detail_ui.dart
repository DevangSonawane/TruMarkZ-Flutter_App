import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shimmer/shimmer.dart';

import '../../../../../core/theme/app_colors.dart';

/// Type scale for the batch detail page and its sections.
///
/// Every text uses Google Fonts Inter (the raw `fontFamily: 'Inter'` used
/// before isn't bundled, so it silently fell back to the system font), and
/// weights are limited to 400 / 500 / 600 / 700 so the hierarchy reads at a
/// glance:
///
/// | role            | size | weight |
/// |-----------------|------|--------|
/// | page title      | 20   | 700    |
/// | metric value    | 20   | 700    |
/// | section title   | 15   | 600    |
/// | row title       | 14   | 600    |
/// | body            | 13   | 400    |
/// | meta / caption  | 12   | 400    |
/// | overline / pill | 11   | 600    |
class BdText {
  BdText._();

  static TextStyle get pageTitle => GoogleFonts.inter(
    fontSize: 20,
    height: 1.25,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    color: AppColors.textPrimary,
  );

  static TextStyle get metricValue => GoogleFonts.inter(
    fontSize: 20,
    height: 1.2,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    color: AppColors.textPrimary,
  );

  static TextStyle get sectionTitle => GoogleFonts.inter(
    fontSize: 15,
    height: 1.3,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  static TextStyle get rowTitle => GoogleFonts.inter(
    fontSize: 14,
    height: 1.3,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  static TextStyle get body => GoogleFonts.inter(
    fontSize: 13,
    height: 1.4,
    fontWeight: FontWeight.w400,
    color: AppColors.textSecondary,
  );

  static TextStyle get meta => GoogleFonts.inter(
    fontSize: 12,
    height: 1.35,
    fontWeight: FontWeight.w400,
    color: AppColors.textSecondary,
  );

  static TextStyle get overline => GoogleFonts.inter(
    fontSize: 11,
    height: 1.3,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.8,
    color: AppColors.textTertiary,
  );

  static TextStyle get pill =>
      GoogleFonts.inter(fontSize: 11, height: 1.2, fontWeight: FontWeight.w600);

  static TextStyle get button =>
      GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600);
}

/// Plain white card used by every block on the page.
class BdCard extends StatelessWidget {
  const BdCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.divider),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Collapsible section: icon tile, title, one-line summary, optional badge,
/// chevron. All batch actions use this so they look and behave alike.
class BdSection extends StatefulWidget {
  const BdSection({
    super.key,
    required this.icon,
    required this.title,
    required this.child,
    this.subtitle,
    this.badge,
    this.badgeColor = AppColors.brandBlue,
    this.initiallyExpanded = false,
    this.iconColor = AppColors.brandBlue,
    this.iconBackground = AppColors.blueTint,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? badge;
  final Color badgeColor;
  final bool initiallyExpanded;
  final Color iconColor;
  final Color iconBackground;
  final Widget child;

  @override
  State<BdSection> createState() => _BdSectionState();
}

class _BdSectionState extends State<BdSection> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _expanded
              ? AppColors.brandBlue.withAlpha(60)
              : AppColors.divider,
        ),
        boxShadow: _expanded
            ? <BoxShadow>[
                BoxShadow(
                  color: AppColors.brandBlue.withAlpha(14),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: widget.iconBackground,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(
                        widget.icon,
                        size: 19,
                        color: widget.iconColor,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: BdText.sectionTitle,
                          ),
                          if (widget.subtitle != null &&
                              widget.subtitle!.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 2),
                            Text(
                              widget.subtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: BdText.meta,
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (widget.badge != null) ...<Widget>[
                      const SizedBox(width: 8),
                      BdPill(label: widget.badge!, color: widget.badgeColor),
                    ],
                    const SizedBox(width: 4),
                    AnimatedRotation(
                      turns: _expanded ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: AppColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeInOutCubic,
            alignment: Alignment.topCenter,
            child: _expanded
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const Divider(height: 1, color: AppColors.divider),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
                        child: widget.child,
                      ),
                    ],
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

/// Small rounded status label.
class BdPill extends StatelessWidget {
  const BdPill({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(24),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Text(label, style: BdText.pill.copyWith(color: color)),
        ],
      ),
    );
  }
}

/// Tinted inline note (info / warning).
class BdCallout extends StatelessWidget {
  const BdCallout({
    super.key,
    required this.text,
    this.icon = Icons.info_outline_rounded,
    this.color = AppColors.brandBlue,
  });

  final String text;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withAlpha(16),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: BdText.meta.copyWith(color: color)),
          ),
        ],
      ),
    );
  }
}

/// Two-option pill switch (Bulk / Holder-wise …).
class BdSegmented extends StatelessWidget {
  const BdSegmented({
    super.key,
    required this.labels,
    required this.selected,
    required this.onChanged,
    this.icons,
  });

  final List<String> labels;
  final List<IconData>? icons;
  final int selected;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFFEEF1F6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          for (int i = 0; i < labels.length; i++)
            Expanded(
              child: InkWell(
                onTap: onChanged == null ? null : () => onChanged!(i),
                borderRadius: BorderRadius.circular(10),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    color: i == selected ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: i == selected
                        ? <BoxShadow>[
                            BoxShadow(
                              color: Colors.black.withAlpha(14),
                              blurRadius: 6,
                              offset: const Offset(0, 1),
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      if (icons != null) ...<Widget>[
                        Icon(
                          icons![i],
                          size: 15,
                          color: i == selected
                              ? AppColors.brandBlue
                              : AppColors.textSecondary,
                        ),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        labels[i],
                        style: BdText.meta.copyWith(
                          fontWeight: FontWeight.w600,
                          color: i == selected
                              ? AppColors.brandBlue
                              : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Full-width primary action with inline progress.
class BdPrimaryButton extends StatelessWidget {
  const BdPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 46,
      child: FilledButton(
        onPressed: loading ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.brandBlue,
          disabledBackgroundColor: AppColors.divider,
          foregroundColor: Colors.white,
          disabledForegroundColor: AppColors.textTertiary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: BdText.button,
        ),
        child: loading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    Icon(icon, size: 18),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Initials avatar.
class BdAvatar extends StatelessWidget {
  const BdAvatar({super.key, required this.name, this.size = 32});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final String initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((String p) => p.isNotEmpty)
        .take(2)
        .map((String p) => p[0].toUpperCase())
        .join();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: AppColors.blueTint,
        shape: BoxShape.circle,
      ),
      child: Text(
        initials.isEmpty ? '?' : initials,
        style: BdText.pill.copyWith(
          color: AppColors.brandBlue,
          fontSize: size * 0.36,
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ skeletons ---

class BdShimmer extends StatelessWidget {
  const BdShimmer({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: const Color(0xFFEDF0F5),
      highlightColor: const Color(0xFFF8F9FB),
      period: const Duration(milliseconds: 1100),
      child: child,
    );
  }
}

class BdBone extends StatelessWidget {
  const BdBone({
    super.key,
    this.width,
    required this.height,
    this.radius = 8,
    this.circle = false,
  });

  final double? width;
  final double height;
  final double radius;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(radius),
      ),
    );
  }
}

/// Placeholder for a collapsed [BdSection] while its data loads.
class BdSectionSkeleton extends StatelessWidget {
  const BdSectionSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider),
      ),
      child: const BdShimmer(
        child: Row(
          children: <Widget>[
            BdBone(width: 38, height: 38, radius: 11),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  BdBone(width: 170, height: 13),
                  SizedBox(height: 7),
                  BdBone(width: 110, height: 10),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Placeholder for one record row.
class BdRecordSkeleton extends StatelessWidget {
  const BdRecordSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider),
      ),
      child: const BdShimmer(
        child: Row(
          children: <Widget>[
            BdBone(width: 40, height: 40, circle: true),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  BdBone(width: 140, height: 12),
                  SizedBox(height: 7),
                  BdBone(width: 190, height: 10),
                ],
              ),
            ),
            SizedBox(width: 12),
            BdBone(width: 64, height: 22, radius: 999),
          ],
        ),
      ),
    );
  }
}

/// Whole-page placeholder for the batch detail screen: appears instantly
/// and has the same shape as the loaded page, so nothing jumps.
class BatchDetailSkeleton extends StatelessWidget {
  const BatchDetailSkeleton({super.key, this.records = 6});

  final int records;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
      children: <Widget>[
        const BdShimmer(
          child: Column(
            children: <Widget>[
              BdBone(width: 88, height: 88, circle: true),
              SizedBox(height: 16),
              BdBone(width: 180, height: 18),
              SizedBox(height: 20),
              BdBone(height: 92, radius: 16),
            ],
          ),
        ),
        const SizedBox(height: 16),
        for (int i = 0; i < 3; i++) ...const <Widget>[
          BdSectionSkeleton(),
          SizedBox(height: 10),
        ],
        const SizedBox(height: 12),
        const BdShimmer(child: BdBone(width: 90, height: 11)),
        const SizedBox(height: 12),
        for (int i = 0; i < records; i++) ...const <Widget>[
          BdRecordSkeleton(),
          SizedBox(height: 8),
        ],
      ],
    );
  }
}
