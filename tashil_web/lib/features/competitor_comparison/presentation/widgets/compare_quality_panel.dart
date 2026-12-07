import 'package:flutter/material.dart';

import '../../../../core/design/components/tashil_banner.dart';
import '../../../../core/design/components/tashil_button_group.dart';
import '../../../../core/design/components/tashil_data_table.dart';
import '../../../../core/design/components/tashil_dialogs.dart';
import '../../../../core/design/components/tashil_filter_chip_group.dart';
import '../../../../core/design/components/tashil_money_text.dart';
import '../../../../core/design/components/tashil_sheets.dart';
import '../../../../core/design/components/tashil_states.dart';
import '../../../../core/design/components/tashil_status_tag.dart';
import '../../../../core/design/components/tashil_text_field.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/testing/test_semantics.dart';
import '../../data/unit_index_repository.dart';
import '../../domain/unit_index_models.dart';
import 'compare_index_tables.dart';

/// Client copy of the server's pack-override rules; the server stays the authority.
String? validatePackOverride({required double? qty, required String unit, required int? multiplier, required String note}) {
  if (!const {'kg', 'L', 'pc', 'wash'}.contains(unit)) return 'اختار الوحدة';
  final maxQty = unit == 'pc' || unit == 'wash' ? 500 : 30;
  if (qty == null || qty <= 0 || qty > maxQty) return 'الحجم لازم يكون أكبر من صفر ولا يزيد عن $maxQty';
  if (multiplier == null || multiplier < 1 || multiplier > 48) return 'عدد العبوات من 1 لـ 48';
  if (note.length > 300) return 'الملاحظة طويلة جدًا';
  return null;
}

/// «جودة البيانات» tab: rows left out of the index, pack sizes that could not be read
/// (with the owner's override form), saved overrides and per-branch coverage.
class CompareQualityPanel extends StatefulWidget {
  const CompareQualityPanel({
    super.key,
    required this.report,
    required this.repository,
    required this.isLoading,
    required this.canEdit,
  });

  final UnitIndexReport report;
  final UnitIndexRepository repository;
  final bool isLoading;
  final bool canEdit;

  @override
  State<CompareQualityPanel> createState() => _CompareQualityPanelState();
}

class _CompareQualityPanelState extends State<CompareQualityPanel> {
  List<SkuPackOverride> _overrides = const [];
  bool _loadingOverrides = true;
  String? _overridesError;
  String? _actionError;

  @override
  void initState() {
    super.initState();
    _loadOverrides();
  }

  @override
  void didUpdateWidget(covariant CompareQualityPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.report != widget.report && !widget.isLoading) _loadOverrides();
  }

  Future<void> _loadOverrides({bool forceRefresh = false}) async {
    setState(() {
      _loadingOverrides = _overrides.isEmpty;
      _overridesError = null;
    });
    final r = await widget.repository.listOverrides(forceRefresh: forceRefresh);
    if (!mounted) return;
    r.when(
      success: (v) => setState(() {
        _overrides = v;
        _loadingOverrides = false;
      }),
      failure: (e) => setState(() {
        _loadingOverrides = false;
        _overridesError = e.toString();
      }),
    );
  }

  Future<void> _edit(String barcode, String name, SkuPackOverride? current) async {
    final saved = await showTashilSideSheet<bool>(
      context: context,
      title: 'تعديل حجم العبوة',
      builder: (ctx) => ComparePackOverrideForm(
        repository: widget.repository,
        barcode: barcode,
        skuName: name,
        initial: current ?? _overrides.where((o) => o.barcode == barcode).firstOrNull,
      ),
    );
    if (saved == true && mounted) _loadOverrides(forceRefresh: true);
  }

  Future<void> _delete(SkuPackOverride o) async {
    final ok = await showTashilDialog<bool>(
      context: context,
      builder: (ctx) => TashilConfirmDialog(
        title: 'حذف الحجم المعدّل',
        message: 'الحجم المعدّل لباركود ${o.barcode}${o.skuName.isEmpty ? '' : ' (${o.skuName})'} هيتحذف، '
            'والصنف هيرجع يتقرا حجمه من الاسم في كل السلاسل والفروع.',
        confirmLabel: 'احذف الحجم',
        danger: true,
        confirmKey: const ValueKey('compare_override_delete_confirm'),
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _actionError = null);
    final r = await widget.repository.deleteOverride(o.id);
    if (!mounted) return;
    r.when(
      success: (_) => _loadOverrides(forceRefresh: true),
      failure: (e) => setState(() => _actionError = e.toString()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.report.result.quality;
    final branchLevel = widget.report.scope.competitorBranchLevel;
    final x = q.exclusions;
    final loading = widget.isLoading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_actionError != null) ...[
          TashilBanner(
            key: const ValueKey('compare_quality_error'),
            tone: TashilStatusTone.error,
            message: _actionError!,
            onDismiss: () => setState(() => _actionError = null),
          ),
          TashilGap.lg,
        ],
        TashilDataTable(
          key: const ValueKey('compare_exclusions_table'),
          title: 'الصفوف المستبعدة',
          subtitle: loading ? 'جارٍ التحميل' : '${x.kept} صف داخل الحساب من ${x.rows} صف في بيانات البيع للسلسلة',
          isLoading: loading,
          density: TashilTableDensity.compact,
          columnSpacing: compareTableColumnSpacing,
          horizontalMargin: compareTableMargin,
          columns: [
            TashilTableCells.column('السبب'),
            TashilTableCells.column('عدد الصفوف', numeric: true),
          ],
          rows: [
            for (final (label, n) in [
              ('صفوف مكررة (نفس الباركود والفرع واليوم)', x.duplicates),
              ('مبيعات غير موزعة على فرع بقيمة صفر', x.unallocated),
              ('كمية أو قيمة صفر أو بالسالب', x.nonPositive),
              ('السعر × الكمية بيختلف عن القيمة بأكتر من 5%', x.priceMismatch),
              ('تاريخ مش مقروء', x.badDate),
            ])
              DataRow(cells: [TashilTableCells.text(label), TashilTableCells.number('$n')]),
          ],
        ),
        TashilGap.xl,
        _outliersTable(q, loading),
        TashilGap.xl,
        _issuesTable(
          key: 'compare_own_issues_table',
          title: 'أصناف أدكو محتاجة حجم',
          subtitle: 'الأصناف دي مش داخلة المؤشر لحد ما الحجم يتظبط',
          items: q.ownIssues,
          loading: loading,
        ),
        TashilGap.xl,
        _issuesTable(
          key: 'compare_competitor_issues_table',
          title: 'أصناف منافسين محتاجة حجم',
          subtitle: 'أعلى المنافسين مبيعًا اللي حجمهم مش مقروء، فمش داخلين متوسط المنافسين',
          items: q.competitorIssues,
          loading: loading,
        ),
        TashilGap.xl,
        _overridesTable(),
        TashilGap.xl,
        TashilDataTable(
          key: const ValueKey('compare_branches_table'),
          title: 'تغطية الفروع',
          subtitle: loading
              ? 'جارٍ التحميل'
              : branchLevel
                  ? 'عدد أصناف أدكو والمنافسين المباعة في كل فرع في الفترة دي'
                  : 'عدد أصناف أدكو المباعة في كل فرع في الفترة دي. بيانات المنافسين على مستوى السلسلة بس',
          isLoading: loading,
          density: TashilTableDensity.compact,
          columnSpacing: compareTableColumnSpacing,
          horizontalMargin: compareTableMargin,
          emptyState: const TashilEmptyState(
            icon: Icons.store_rounded,
            title: 'مفيش فروع',
            message: 'مفيش مبيعات فروع في الفترة دي',
          ),
          columns: [
            TashilTableCells.column('الفرع'),
            TashilTableCells.column('أصناف أدكو', numeric: true),
            if (branchLevel) TashilTableCells.column('أصناف المنافسين', numeric: true),
            TashilTableCells.column('مبيعات أدكو', numeric: true),
          ],
          rows: [
            for (final b in q.branches)
              DataRow(
                key: ValueKey('compare_branch_${b.storeId}'),
                cells: [
                  TashilTableCells.text(b.storeName.isEmpty ? b.storeId : b.storeName),
                  TashilTableCells.number('${b.ownSkus}'),
                  if (branchLevel) TashilTableCells.number('${b.competitorSkus}'),
                  TashilTableCells.money(b.ownRevenue, display: TashilMoneyStyle.compact),
                ],
              ),
          ],
        ),
      ],
    );
  }

  Widget _outliersTable(UnitIndexQuality q, bool loading) {
    final n = widget.report.rules.outlierFactor;
    return TashilDataTable(
      key: const ValueKey('compare_outliers_table'),
      title: 'أسعار شاذة مستبعدة',
      subtitle: loading
          ? 'جارٍ التحميل'
          : '${q.outlierSkus} صنف منافس مستبعد من سعر المرجع لأن سعره أقل من الوسيط ÷ ${compareQtyText(n)} '
              'أو أكتر من الوسيط × ${compareQtyText(n)} ومعزول عن باقي الأسعار',
      isLoading: loading,
      density: TashilTableDensity.compact,
      columnSpacing: compareTableColumnSpacing,
      horizontalMargin: compareTableMargin,
      emptyState: const TashilEmptyState(
        key: ValueKey('compare_outliers_empty'),
        icon: Icons.task_alt_rounded,
        title: 'مفيش أسعار شاذة',
        message: 'مفيش منافس اتشال من المرجع بسبب سعر شاذ في الفترة دي',
      ),
      columns: [
        TashilTableCells.column('الصنف'),
        TashilTableCells.column('التصنيف'),
        TashilTableCells.column('سعر الوحدة', numeric: true),
        TashilTableCells.column('الوسيط', numeric: true),
        TashilTableCells.column('المبيعات', numeric: true),
      ],
      rows: [
        for (final o in q.outliers)
          DataRow(
            key: ValueKey('compare_outlier_${o.barcode}'),
            cells: [
              TashilTableCells.text(o.name.isEmpty ? o.barcode : o.name, maxWidth: compareNameMaxWidth),
              TashilTableCells.text(o.category, maxWidth: 160),
              TashilTableCells.number(compareUnitPriceText(o.unitPrice, o.unit)),
              TashilTableCells.number(compareUnitPriceText(o.refMedian, o.unit)),
              TashilTableCells.money(o.revenue, display: TashilMoneyStyle.compact),
            ],
          ),
      ],
    );
  }

  Widget _issuesTable({
    required String key,
    required String title,
    required String subtitle,
    required List<UnitIndexQualityItem> items,
    required bool loading,
  }) {
    return TashilDataTable(
      key: ValueKey(key),
      title: title,
      subtitle: loading ? 'جارٍ التحميل' : '${items.length} صنف · $subtitle',
      isLoading: loading,
      density: TashilTableDensity.compact,
      columnSpacing: compareTableColumnSpacing,
      horizontalMargin: compareTableMargin,
      rowMaxHeight: compareRowMaxHeight,
      emptyState: const TashilEmptyState(
        icon: Icons.task_alt_rounded,
        title: 'كل الأحجام مقروءة',
        message: 'مفيش أصناف محتاجة مراجعة في الفترة دي',
      ),
      columns: [
        TashilTableCells.column('الصنف'),
        TashilTableCells.column('التصنيف'),
        TashilTableCells.column('المقروء', tooltip: 'الحجم اللي قراه النظام'),
        TashilTableCells.column('الحالة'),
        TashilTableCells.column('المبيعات', numeric: true),
        if (widget.canEdit) TashilTableCells.column('إجراء'),
      ],
      rows: [
        for (final i in items)
          DataRow(
            key: ValueKey('${key}_${i.barcode}'),
            cells: [
              TashilTableCells.text(i.name.isEmpty ? i.barcode : i.name, maxWidth: compareNameMaxWidth),
              TashilTableCells.text(i.category),
              TashilTableCells.text(i.size.isEmpty ? compareNoValue : i.size),
              i.override != null
                  ? TashilTableCells.status('متعدّل: ${i.override!.sizeLabel}', tone: TashilStatusTone.success)
                  : TashilTableCells.status(compareConfidenceLabel(i.confidence), tone: TashilStatusTone.warning),
              TashilTableCells.money(i.revenue, display: TashilMoneyStyle.compact),
              if (widget.canEdit)
                DataCell(Center(
                  child: TashilButtonGroup(items: [
                    TashilButtonItem(
                      key: ValueKey('compare_override_${i.barcode}'),
                      semanticsIdentifier: TestIds.compareOverride(i.barcode),
                      label: 'تعديل',
                      tooltip: 'تعديل حجم العبوة',
                      icon: Icons.edit_rounded,
                      kind: TashilButtonKind.text,
                      onPressed: () => _edit(i.barcode, i.name, i.override),
                    ),
                  ]),
                )),
            ],
          ),
      ],
    );
  }

  Widget _overridesTable() {
    return TashilDataTable(
      key: const ValueKey('compare_overrides_table'),
      title: 'أحجام متعدّلة يدويًا',
      subtitle: _loadingOverrides ? 'جارٍ التحميل' : '${_overrides.length} باركود · بتتطبق على كل السلاسل والفروع',
      isLoading: _loadingOverrides,
      density: TashilTableDensity.compact,
      columnSpacing: compareTableColumnSpacing,
      horizontalMargin: compareTableMargin,
      rowMaxHeight: compareRowMaxHeight,
      emptyState: _overridesError != null
          ? TashilErrorState(
              title: 'تعذّر تحميل الأحجام المعدّلة',
              message: _overridesError,
              onRetry: () => _loadOverrides(forceRefresh: true),
            )
          : const TashilEmptyState(
              icon: Icons.straighten_rounded,
              title: 'مفيش أحجام متعدّلة',
              message: 'استخدم «تعديل الحجم» من الجداول اللي فوق',
            ),
      columns: [
        TashilTableCells.column('الباركود'),
        TashilTableCells.column('الصنف'),
        TashilTableCells.column('الحجم'),
        TashilTableCells.column('النوع'),
        TashilTableCells.column('ملاحظة'),
        if (widget.canEdit) TashilTableCells.column('إجراء'),
      ],
      rows: [
        for (final o in _overrides)
          DataRow(
            key: ValueKey('compare_override_row_${o.barcode}'),
            cells: [
              TashilTableCells.number(o.barcode),
              TashilTableCells.text(o.skuName.isEmpty ? compareNoValue : o.skuName, maxWidth: compareNameMaxWidth),
              TashilTableCells.text(o.sizeLabel),
              TashilTableCells.text(o.kind.isEmpty ? 'تلقائي' : compareKindLabel(o.kind)),
              TashilTableCells.text(o.note.isEmpty ? compareNoValue : o.note, maxWidth: 200),
              if (widget.canEdit)
                DataCell(Center(
                  child: TashilButtonGroup(items: [
                    TashilButtonItem(
                      key: ValueKey('compare_override_edit_${o.barcode}'),
                      label: 'تعديل',
                      icon: Icons.edit_rounded,
                      kind: TashilButtonKind.text,
                      onPressed: () => _edit(o.barcode, o.skuName, o),
                    ),
                    TashilButtonItem(
                      key: ValueKey('compare_override_delete_${o.barcode}'),
                      label: 'حذف',
                      icon: Icons.delete_rounded,
                      kind: TashilButtonKind.text,
                      onPressed: () => _delete(o),
                    ),
                  ]),
                )),
            ],
          ),
      ],
    );
  }
}

/// Side-sheet form that sets a barcode's pack size by hand. Pops `true` once saved.
class ComparePackOverrideForm extends StatefulWidget {
  const ComparePackOverrideForm({
    super.key,
    required this.repository,
    required this.barcode,
    required this.skuName,
    this.initial,
  });

  final UnitIndexRepository repository;
  final String barcode;
  final String skuName;
  final SkuPackOverride? initial;

  @override
  State<ComparePackOverrideForm> createState() => _ComparePackOverrideFormState();
}

class _ComparePackOverrideFormState extends State<ComparePackOverrideForm> {
  late final TextEditingController _qty;
  late final TextEditingController _multiplier;
  late final TextEditingController _note;
  late String _unit;
  late String _kind;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final o = widget.initial;
    _qty = TextEditingController(text: o == null ? '' : compareQtyText(o.qty).replaceAll(',', ''));
    _multiplier = TextEditingController(text: '${o?.multiplier ?? 1}');
    _note = TextEditingController(text: o?.note ?? '');
    _unit = o?.unit.isNotEmpty == true ? o!.unit : 'kg';
    _kind = o?.kind ?? '';
  }

  @override
  void dispose() {
    _qty.dispose();
    _multiplier.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final qty = double.tryParse(_qty.text.trim());
    final mult = int.tryParse(_multiplier.text.trim());
    final note = _note.text.trim();
    final invalid = validatePackOverride(qty: qty, unit: _unit, multiplier: mult, note: note);
    if (invalid != null) {
      setState(() => _error = invalid);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final r = await widget.repository.saveOverride(SkuPackOverride(
      barcode: widget.barcode,
      skuName: widget.skuName,
      qty: qty!,
      unit: _unit,
      multiplier: mult!,
      kind: _kind,
      note: note,
    ));
    if (!mounted) return;
    r.when(
      success: (_) => Navigator.of(context).pop(true),
      failure: (e) => setState(() {
        _saving = false;
        _error = e.toString();
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Column(
      key: ValueKey('compare_override_form_${widget.barcode}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.skuName.isEmpty ? widget.barcode : widget.skuName, style: theme.textTheme.titleSmall),
        TashilGap.xs,
        Text('باركود ${widget.barcode}. الحجم ده بيتطبق على الباركود في كل السلاسل والفروع.', style: muted),
        TashilGap.lg,
        Text('الوحدة', style: theme.textTheme.labelLarge),
        TashilGap.sm,
        TashilConnectedButtonGroup<String>(
          key: const ValueKey('compare_override_unit'),
          segments: const [
            TashilSegment(value: 'kg', label: 'كجم'),
            TashilSegment(value: 'L', label: 'لتر'),
            TashilSegment(value: 'pc', label: 'قطعة'),
            TashilSegment(value: 'wash', label: 'غسلة'),
          ],
          selected: _unit,
          onChanged: (v) => setState(() => _unit = v),
        ),
        TashilGap.xs,
        Text('السوائل والجل باللتر، والبودرة بالكيلو', style: muted),
        TashilGap.lg,
        TashilTextField(
          key: const ValueKey('compare_override_qty'),
          label: 'حجم العبوة الواحدة',
          helper: 'مثلًا 4 أو 0.5',
          controller: _qty,
          required: true,
          normalizeDigits: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          suffixText: compareUnitLabel(_unit),
        ),
        TashilGap.lg,
        TashilTextField(
          key: const ValueKey('compare_override_multiplier'),
          label: 'عدد العبوات في الصنف',
          helper: '1 للعبوة الواحدة، أو عدد العبوات في الشرنك',
          controller: _multiplier,
          normalizeDigits: true,
          keyboardType: TextInputType.number,
        ),
        TashilGap.lg,
        Text('نوع العبوة', style: theme.textTheme.labelLarge),
        TashilGap.sm,
        TashilFilterChipGroup<String>(
          key: const ValueKey('compare_override_kind'),
          singleSelect: true,
          options: const [
            TashilChipOption('', 'تلقائي'),
            TashilChipOption('single', 'عبوة واحدة'),
            TashilChipOption('multipack', 'عبوة مضاعفة / شرنك'),
            TashilChipOption('bundle', 'عرض مجمّع'),
          ],
          selected: {_kind},
          onChanged: (s) => setState(() => _kind = s.first),
        ),
        TashilGap.lg,
        TashilTextField(
          key: const ValueKey('compare_override_note'),
          label: 'ملاحظة',
          controller: _note,
          maxLines: 2,
          maxLength: 300,
        ),
        if (_error != null) ...[
          TashilGap.md,
          TashilBanner(key: const ValueKey('compare_override_error'), tone: TashilStatusTone.error, message: _error!),
        ],
        TashilGap.lg,
        TashilButtonGroup(items: [
          TashilButtonItem(
            key: const ValueKey('compare_override_save'),
            semanticsIdentifier: TestIds.compareOverrideSave,
            label: 'حفظ',
            icon: Icons.check_rounded,
            kind: TashilButtonKind.filled,
            isLoading: _saving,
            onPressed: _saving ? null : _save,
          ),
          TashilButtonItem(
            key: const ValueKey('compare_override_cancel'),
            label: 'إلغاء',
            kind: TashilButtonKind.text,
            onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          ),
        ]),
      ],
    );
  }
}
