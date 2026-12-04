import 'package:flutter/material.dart';
import '../../../../core/widgets/app_icons.dart';
import 'package:tashil_web/core/design/components/tashil_button_group.dart';

/// Label of the Sell-Out / Sell-In export button. The file format is in the
/// tooltip so the label stays Arabic.
const String kSellExportLabel = 'تصدير';

/// Arabic display name of a retailer chain code or raw name coming from the
/// API (`fathalla`, `Fathalla`, `chain-1080314`...). A value that is already
/// Arabic, or a chain that is not known, is returned unchanged.
String sellChainLabelAr(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return value;
  final c = value.toLowerCase();
  if (c == 'all') return 'كل السلاسل';
  if (c.contains('beet') || c.contains('بيت الجملة')) return 'بيت الجملة';
  if (c.contains('fathalla') || c.contains('فتح الله')) return 'فتح الله';
  if (c.contains('gomla') || c.contains('جملة ماركت')) return 'جملة ماركت';
  if (c.contains('carrefour') || c.contains('كارفور')) return 'كارفور';
  if (c.contains('spinneys') || c.contains('سبينيس')) return 'سبينيس';
  if (c.contains('seoudi') || c.contains('سعودي')) return 'سعودي';
  if (c.contains('kazyon') || c.contains('كازيون')) return 'كازيون';
  if (c.contains('metro') || c.contains('مترو')) return 'مترو';
  if (c.contains('zahran') || c.contains('زهران')) return 'زهران';
  if (c.contains('wakala') || c == 'chain-1080314') return 'الوكالة';
  if (c.contains('institution') || c.contains('مؤسسات')) return 'المؤسسات';
  return value;
}

/// Shared Sell-Out / Sell-In toolbar actions as Tashil buttons. Prefer
/// [SellActionButtons.row] for new call sites; the single-button helpers keep
/// the ValueKeys the tests use.
class SellActionButtons {
  SellActionButtons._();

  static Widget upload(
    BuildContext context, {
    required String label,
    required VoidCallback? onTap,
    bool isUploading = false,
    Key key = const ValueKey('upload_sellout_button'),
    bool expand = false,
  }) {
    return TashilButtonGroup(
      items: [
        TashilButtonItem(
          key: key,
          label: label,
          icon: AppIcons.uploadFile,
          kind: TashilButtonKind.tonal,
          isLoading: isUploading,
          onPressed: onTap,
        ),
      ],
    );
  }

  static Widget printPdf(
    BuildContext context, {
    required VoidCallback? onTap,
    bool expand = false,
  }) {
    return TashilButtonGroup(
      items: [
        TashilButtonItem(
          key: const ValueKey('export_pdf_button'),
          label: 'طباعة',
          icon: AppIcons.print,
          kind: TashilButtonKind.tonal,
          onPressed: onTap,
        ),
      ],
    );
  }

  static Widget exportExcel(
    BuildContext context, {
    required VoidCallback? onTap,
    bool expand = false,
  }) {
    return TashilButtonGroup(
      items: [
        TashilButtonItem(
          key: const ValueKey('export_excel_button'),
          label: kSellExportLabel,
          icon: AppIcons.fileDownload,
          kind: TashilButtonKind.outlined,
          tooltip: 'تصدير كل الصفوف المفلترة (CSV)',
          onPressed: onTap,
        ),
      ],
    );
  }

  /// Upload (filled) + Print/Export (outlined) as one [TashilButtonGroup].
  static Widget row(
    BuildContext context, {
    required String uploadLabel,
    VoidCallback? onUpload,
    bool isUploading = false,
    VoidCallback? onExportPdf,
    required VoidCallback onExportExcel,
  }) {
    return TashilButtonGroup(
      key: const ValueKey('sell_action_buttons_row'),
      items: [
        if (onUpload != null)
          TashilButtonItem(
            key: const ValueKey('upload_sellout_button'),
            label: uploadLabel,
            icon: AppIcons.uploadFile,
            onPressed: onUpload,
            isLoading: isUploading,
            kind: TashilButtonKind.filled,
          ),
        if (onExportPdf != null)
          TashilButtonItem(
            key: const ValueKey('export_pdf_button'),
            label: 'طباعة',
            icon: AppIcons.print,
            onPressed: onExportPdf,
            kind: TashilButtonKind.outlined,
          ),
        TashilButtonItem(
          key: const ValueKey('export_excel_button'),
          label: kSellExportLabel,
          icon: AppIcons.fileDownload,
          onPressed: onExportExcel,
          kind: TashilButtonKind.outlined,
        ),
      ],
    );
  }
}

/// One option of a [SellTableFilterChips] bar.
class SellTableFilterOption {
  final String value;
  final String label;
  final int count;
  final IconData? icon;
  const SellTableFilterOption({
    required this.value,
    required this.label,
    required this.count,
    this.icon,
  });
}

/// Shared table filter chip bar for the Sell-Out and Sell-In tables:
/// connected pill group, AppIcons,, "label (count)" text.
class SellTableFilterChips extends StatelessWidget {
  final List<SellTableFilterOption> options;
  final String selected;
  final ValueChanged<String> onSelected;

  const SellTableFilterChips({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  /// Standard margin / promo filter set shared by both pages.
  static List<SellTableFilterOption> marginOptions({
    required int all,
    required int healthy,
    required int lowMargin,
    required int negativeMargin,
    required int promo,
  }) =>
      [
        SellTableFilterOption(value: 'all', label: 'الكل', count: all),
        SellTableFilterOption(
            value: 'healthy',
            label: 'هامش جيد',
            count: healthy,
            icon: AppIcons.trendingUp),
        SellTableFilterOption(
            value: 'low_margin',
            label: 'هامش منخفض',
            count: lowMargin,
            icon: AppIcons.warning),
        SellTableFilterOption(
            value: 'negative_margin',
            label: 'أقل من التكلفة',
            count: negativeMargin,
            icon: AppIcons.error),
        SellTableFilterOption(
            value: 'promo', label: 'عروض', count: promo, icon: AppIcons.promo),
      ];

  @override
  Widget build(BuildContext context) {
    return TashilConnectedButtonGroup<String>(
      shape: TashilConnectedShape.pill,
      showCheckmark: false,
      segments: [
        for (final o in options)
          TashilSegment(
            value: o.value,
            label: '${o.label} (${o.count})',
            icon: o.icon,
          ),
      ],
      selected: selected,
      onChanged: onSelected,
    );
  }
}
