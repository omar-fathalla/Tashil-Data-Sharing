import 'package:flutter/material.dart';

import '../../../../core/design/components/tashil_status_tag.dart';
import '../../../../core/design/layout.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/theme/m3_color_roles.dart';
import '../../../../core/theme/m3_shape.dart';

/// Widest the form column gets.
const double kAuthFormMaxWidth = 440.0;

/// Shared shell of the login screens: form panel plus a brand panel.
///
/// From [TashilBreakpoint.expanded] (840dp) the brand panel takes 56% of the
/// width on the end side and the form panel 44% on the start side (right in
/// RTL). Below 840dp the brand panel is hidden and the form fills the width.
///
/// The header (brand lock-up and optional language toggle) and the footer are
/// part of the shell, so the tenant and Super Admin screens share them and
/// only supply their own [form].
class AuthSplitLayout extends StatelessWidget {
  const AuthSplitLayout({
    super.key,
    required this.form,
    required this.isArabic,
    this.onToggleLanguage,
    this.useTenantBrand = false,
    this.entrance,
  });

  /// Everything between the header and the footer.
  final Widget form;
  final bool isArabic;

  /// Shows the language pill in the header when set.
  final VoidCallback? onToggleLanguage;

  /// Gradient source. False: fixed Tashil green. True: the ambient theme's
  /// scheme, which on `/portal/<slug>/login` is the company's brand seed.
  final bool useTenantBrand;

  /// Fades the header and the brand panel in (the form animates itself).
  final Animation<double>? entrance;

  static const Key formPanelKey = ValueKey('auth_form_panel');
  static const Key brandPanelKey = ValueKey('auth_brand_panel');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerLowest,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final showBrand =
              constraints.maxWidth >= TashilBreakpoint.expanded.minWidth;
          final formPanel = _FormPanel(
            isArabic: isArabic,
            onToggleLanguage: onToggleLanguage,
            entrance: entrance,
            form: form,
          );
          if (!showBrand) {
            return KeyedSubtree(key: formPanelKey, child: formPanel);
          }
          Widget brand = AuthBrandPanel(
            key: brandPanelKey,
            scheme: useTenantBrand ? scheme : AuthBrandPanel.tashilGreen,
            isArabic: isArabic,
          );
          if (entrance != null) {
            brand = FadeTransition(opacity: entrance!, child: brand);
          }
          return Row(
            children: [
              Expanded(
                flex: 44,
                child: KeyedSubtree(key: formPanelKey, child: formPanel),
              ),
              Expanded(flex: 56, child: brand),
            ],
          );
        },
      ),
    );
  }
}

class _FormPanel extends StatelessWidget {
  const _FormPanel({
    required this.isArabic,
    required this.onToggleLanguage,
    required this.entrance,
    required this.form,
  });

  final bool isArabic;
  final VoidCallback? onToggleLanguage;
  final Animation<double>? entrance;
  final Widget form;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    Widget header = Row(
      children: [
        Expanded(child: AuthBrandLockup(isArabic: isArabic)),
        if (onToggleLanguage != null) ...[
          const SizedBox(width: TashilSpacing.md),
          _LanguageToggle(isArabic: isArabic, onPressed: onToggleLanguage!),
        ],
      ],
    );
    if (entrance != null) {
      header = FadeTransition(opacity: entrance!, child: header);
    }

    final footerStyle = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final margin = TashilSpacing.pageMarginForWidth(constraints.maxWidth);
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: margin),
            child: Align(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: kAuthFormMaxWidth),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: TashilSpacing.xl),
                    header,
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          physics: const ClampingScrollPhysics(),
                          padding: const EdgeInsets.symmetric(
                            vertical: TashilSpacing.xl,
                          ),
                          child: form,
                        ),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            isArabic ? '© 2026 تسهيل' : '© 2026 Tashil',
                            style: footerStyle,
                          ),
                        ),
                        const SizedBox(width: TashilSpacing.md),
                        Flexible(
                          child: Text(
                            isArabic
                                ? 'خصوصية بياناتك أولويتنا'
                                : 'Your data privacy is our priority',
                            style: footerStyle,
                            textAlign: TextAlign.end,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: TashilSpacing.xl),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 44dp bar-chart tile with the product name and tagline. Login screens only.
class AuthBrandLockup extends StatelessWidget {
  const AuthBrandLockup({super.key, required this.isArabic});

  final bool isArabic;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.primary,
            borderRadius: M3Shape.radiusMd,
            boxShadow: [
              BoxShadow(
                color: scheme.primary.withValues(alpha: 0.25),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(
              Icons.bar_chart_rounded,
              size: 20,
              color: scheme.onPrimary,
            ),
          ),
        ),
        const SizedBox(width: TashilSpacing.md),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isArabic ? 'تسهيل' : 'Tashil',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
              Text(
                isArabic ? 'منصة مشاركة البيانات' : 'Data Sharing Platform',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LanguageToggle extends StatelessWidget {
  const _LanguageToggle({required this.isArabic, required this.onPressed});

  final bool isArabic;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.language_rounded, size: 18),
      label: Text(isArabic ? 'English' : 'العربية'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: TashilSpacing.lg),
        foregroundColor: scheme.onSurface,
        side: BorderSide(color: scheme.outlineVariant),
      ),
    );
  }
}

/// Marketing panel: gradient, message, three feature rows and a decorative
/// dashboard card. Static copy, no data and no network.
class AuthBrandPanel extends StatelessWidget {
  const AuthBrandPanel({
    super.key,
    required this.scheme,
    required this.isArabic,
  });

  /// Colours of the panel. Tashil green by default, a tenant scheme on the
  /// portal login.
  final ColorScheme scheme;
  final bool isArabic;

  /// Light scheme of the default seed: the "Tashil green" of the login.
  static final ColorScheme tashilGreen = ColorScheme.fromSeed(
    seedColor: TenantBrandSeeds.brandGreen,
    brightness: Brightness.light,
    dynamicSchemeVariant: DynamicSchemeVariant.tonalSpot,
  );

  static const double _sidePadding = TashilSpacing.xxl * 2;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onDark = scheme.onPrimary;
    final accent = scheme.primaryContainer;

    final features = <(IconData, String, String)>[
      (
        Icons.insights_rounded,
        isArabic ? 'رؤية موحّدة لأعمالك' : 'One view of your business',
        isArabic
            ? 'تابع المبيعات والمخزون والمؤشرات من مكان واحد.'
            : 'Track sales, inventory and KPIs from one place.',
      ),
      (
        Icons.sync_alt_rounded,
        isArabic ? 'مشاركة بيانات أكثر سلاسة' : 'Smoother data sharing',
        isArabic
            ? 'اربط السلاسل والفروع وشارك المعلومات بأمان.'
            : 'Connect chains and branches and share information securely.',
      ),
      (
        Icons.query_stats_rounded,
        isArabic ? 'قرارات أسرع وأوضح' : 'Faster, clearer decisions',
        isArabic
            ? 'حوّل بياناتك اليومية إلى رؤى قابلة للتنفيذ.'
            : 'Turn your daily data into actionable insights.',
      ),
    ];

    final heroStyle = theme.textTheme.displayMedium?.copyWith(
      color: onDark,
      fontWeight: FontWeight.w500,
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topEnd,
          end: AlignmentDirectional.bottomStart,
          colors: [scheme.onPrimaryContainer, scheme.onTertiaryContainer],
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: AlignmentDirectional.topEnd,
            radius: 0.9,
            colors: [
              scheme.primary.withValues(alpha: 0.4),
              scheme.primary.withValues(alpha: 0),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: _sidePadding,
                vertical: TashilSpacing.xxl,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 32,
                            height: 2,
                            color: accent.withValues(alpha: 0.8),
                          ),
                          const SizedBox(width: TashilSpacing.md),
                          Flexible(
                            child: Text(
                              isArabic
                                  ? 'كل بياناتك، رؤية واحدة.'
                                  : 'All your data, one view.',
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: onDark.withValues(alpha: 0.8),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: TashilSpacing.xl),
                      Text.rich(
                        TextSpan(
                          style: heroStyle,
                          children: [
                            TextSpan(
                              text: isArabic
                                  ? 'بيانات مترابطة\nلقرارات '
                                  : 'Connected data\nfor ',
                            ),
                            TextSpan(
                              text: isArabic ? 'أذكى.' : 'smarter decisions.',
                              style: TextStyle(color: accent),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: TashilSpacing.lg),
                      Text(
                        isArabic
                            ? 'منصة أعمال تساعد فريقك على فهم الأداء، مشاركة البيانات، واكتشاف فرص النمو.'
                            : 'A business platform that helps your team understand performance, share data and uncover growth opportunities.',
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: onDark.withValues(alpha: 0.85),
                        ),
                      ),
                      const SizedBox(height: TashilSpacing.xxl),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 450),
                        child: Column(
                          children: [
                            for (var i = 0; i < features.length; i++) ...[
                              if (i > 0) const SizedBox(height: TashilSpacing.md),
                              _FeatureRow(
                                scheme: scheme,
                                icon: features[i].$1,
                                title: features[i].$2,
                                subtitle: features[i].$3,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: TashilSpacing.xxl),
                      _SampleDashboardCard(scheme: scheme, isArabic: isArabic),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({
    required this.scheme,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final ColorScheme scheme;
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final onDark = scheme.onPrimary;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: onDark.withValues(alpha: 0.07),
        borderRadius: M3Shape.radiusMd,
        border: Border.all(color: onDark.withValues(alpha: 0.12)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: onDark.withValues(alpha: 0.1),
                borderRadius: M3Shape.radiusSm,
              ),
              child: SizedBox(
                width: 44,
                height: 44,
                child: Icon(icon, size: 22, color: scheme.primaryContainer),
              ),
            ),
            const SizedBox(width: TashilSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: textTheme.titleSmall?.copyWith(
                      color: onDark,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: textTheme.bodySmall?.copyWith(
                      color: onDark.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Decorative "dashboard preview". The figures are fixed marketing text, so
/// the card carries a «مثال» tag and is hidden from assistive technology.
class _SampleDashboardCard extends StatelessWidget {
  const _SampleDashboardCard({required this.scheme, required this.isArabic});

  final ColorScheme scheme;
  final bool isArabic;

  static const List<double> _bars = [0.70, 0.85, 0.62, 0.70, 0.45, 0.55, 0.38];
  static const double _barAreaHeight = 56;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final onDark = scheme.onPrimary;
    final divider = onDark.withValues(alpha: 0.1);

    final header = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: TashilSpacing.md,
        vertical: TashilSpacing.sm,
      ),
      child: Row(
        children: [
          Flexible(
            child: Text(
              isArabic ? 'نظرة عامة' : 'Overview',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelMedium?.copyWith(
                color: onDark,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: TashilSpacing.lg),
          Flexible(
            child: Text(
              isArabic ? 'هذا الشهر' : 'This month',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelMedium?.copyWith(
                color: onDark.withValues(alpha: 0.6),
              ),
            ),
          ),
          const Spacer(),
          TashilStatusTag(label: isArabic ? 'مثال' : 'Sample'),
          const SizedBox(width: TashilSpacing.sm),
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: TashilSpacing.xs),
            DecoratedBox(
              decoration: BoxDecoration(
                color: onDark.withValues(alpha: 0.35),
                shape: BoxShape.circle,
              ),
              child: const SizedBox(width: 6, height: 6),
            ),
          ],
        ],
      ),
    );

    final figures = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          isArabic ? 'إجمالي المبيعات' : 'Total sales',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: textTheme.bodySmall?.copyWith(
            color: onDark.withValues(alpha: 0.7),
          ),
        ),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Text(
            '2.48M',
            style: textTheme.titleLarge?.copyWith(
              color: onDark,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.arrow_upward_rounded,
                size: 14,
                color: scheme.primaryContainer,
              ),
              const SizedBox(width: TashilSpacing.xs),
              Text(
                '12.4%',
                style: textTheme.labelMedium?.copyWith(
                  color: scheme.primaryContainer,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final bars = Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        height: _barAreaHeight,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < _bars.length; i++) ...[
              if (i > 0) const SizedBox(width: TashilSpacing.xs + 2),
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(TashilRadius.extraSmall),
                  ),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      scheme.primaryContainer,
                      Color.lerp(scheme.primaryContainer, scheme.primary, 0.5)!,
                    ],
                  ),
                ),
                child: SizedBox(width: 10, height: _barAreaHeight * _bars[i]),
              ),
            ],
          ],
        ),
      ),
    );

    return Semantics(
      excludeSemantics: true,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Transform.rotate(
          angle: -0.04,
          child: SizedBox(
            width: 320,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.onPrimaryContainer.withValues(alpha: 0.85),
                borderRadius: M3Shape.radiusLg,
                border: Border.all(color: divider),
                boxShadow: [
                  BoxShadow(
                    color: scheme.shadow.withValues(alpha: 0.35),
                    blurRadius: 32,
                    offset: const Offset(0, 16),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  header,
                  Divider(height: 1, thickness: 1, color: divider),
                  Padding(
                    padding: const EdgeInsets.all(TashilSpacing.md),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(child: figures),
                        const SizedBox(width: TashilSpacing.md),
                        bars,
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
