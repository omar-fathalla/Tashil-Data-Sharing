import 'package:flutter/material.dart';

import '../../../../core/design/components/tashil_banner.dart';
import '../../../../core/design/components/tashil_button_group.dart';
import '../../../../core/design/components/tashil_card.dart';
import '../../../../core/design/components/tashil_data_table.dart';
import '../../../../core/design/components/tashil_dialogs.dart';
import '../../../../core/design/components/tashil_filter_chip_group.dart';
import '../../../../core/design/components/tashil_states.dart';
import '../../../../core/design/components/tashil_status_tag.dart';
import '../../../../core/design/components/tashil_text_field.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/utils/app_date_format.dart';
import '../../../../core/widgets/app_icons.dart';
import '../../data/chain_discount_repository.dart';

/// «آخر تحديث» cell: calendar date only (`yyyy-MM-dd`), never email or time.
String formatChainDiscountUpdatedAt(DateTime? at) {
  if (at == null) return '';
  return AppDateFormat.formatDate(at);
}

/// Product Master → «حاسبة الطلبيات»: one row per chain with its VAT, invoice
/// discount and extra discount. Saved terms are the single source of truth for that chain's Sell-In
/// everywhere (factory cost, chain margin, supply waterfall, VAT, invoices, totals).
/// Chains without a row use VAT 14% / invoice 10% / extra 0%.
class ChainDiscountProfilesCard extends StatelessWidget {
  final List<ChainDiscountProfileModel> profiles;
  final bool loading;
  final bool saving;

  /// Friendly Arabic message (never a raw exception string).
  final String? error;
  final String errorTitle;

  /// Shown as «إعادة المحاولة» on the error banner when set.
  final VoidCallback? onRetry;

  /// Admin-only: when false the table is read-only.
  final bool canEdit;
  final Future<void> Function(List<ChainDiscountProfileModel> next) onSave;

  /// Chains already present in counted Sell-In / Sell-Out. Used when [loadKnownChains] is null.
  final List<KnownChain> knownChains;

  /// Reloads [knownChains] when the add dialog opens and when the user retries.
  final Future<List<KnownChain>> Function()? loadKnownChains;

  const ChainDiscountProfilesCard({
    super.key,
    required this.profiles,
    required this.onSave,
    this.loading = false,
    this.saving = false,
    this.error,
    this.errorTitle = 'تعذّر تحميل إعدادات السلاسل',
    this.onRetry,
    this.canEdit = true,
    this.knownChains = const [],
    this.loadKnownChains,
  });

  static String pct(double v) =>
      '${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2)}%';

  Future<void> _edit(BuildContext context,
      {ChainDiscountProfileModel? existing}) async {
    if (saving) return;
    final result = await showTashilDialog<_DialogResult>(
      context: context,
      builder: (_) => _ChainTermsDialog(
          existing: existing,
          readOnly: !canEdit,
          taken: profiles
              .map((p) => ChainDiscountProfileModel.key(p.chain))
              .toSet(),
          knownChains: knownChains,
          loadKnownChains: loadKnownChains),
    );
    if (result == null || !canEdit) return;
    final next = List<ChainDiscountProfileModel>.of(profiles);
    if (existing != null) {
      next.removeWhere((p) =>
          ChainDiscountProfileModel.key(p.chain) ==
          ChainDiscountProfileModel.key(existing.chain));
    }
    if (!result.delete) next.add(result.profile!);
    await onSave(next);
  }

  Widget _table(BuildContext context, ThemeData theme) {
    return AbsorbPointer(
      key: const ValueKey('pm_chain_discount_absorb'),
      absorbing: saving,
      child: Opacity(
        opacity: saving ? 0.6 : 1.0,
        child: KeyedSubtree(
          key: const ValueKey('pm_chain_discount_tonal_surface'),
          child: TashilDataTable(
            key: const ValueKey('pm_chain_discount_table'),
            isLoading: loading && profiles.isEmpty,
            emptyState: const TashilEmptyState(
              icon: Icons.percent_rounded,
              title: 'مفيش سلاسل مضافة',
              message:
                  'كل السلاسل على الافتراضي (ضريبة 14% • فاتورة 10% • إضافي 0%).',
            ),
            columns: [
              TashilTableCells.column('المؤسسة / السلسلة'),
              TashilTableCells.column('الضريبة', numeric: true),
              TashilTableCells.column('خصم الفاتورة', numeric: true),
              TashilTableCells.column('الخصم الإضافي', numeric: true),
              TashilTableCells.column('آخر تحديث'),
            ],
            rows: [
              for (final p in profiles)
                DataRow(
                  onSelectChanged:
                      saving ? null : (_) => _edit(context, existing: p),
                  cells: [
                    DataCell(KeyedSubtree(
                      key: ValueKey(
                          'chain_terms_row_${ChainDiscountProfileModel.key(p.chain)}'),
                      child: TashilTableCells.text(p.chain).child,
                    )),
                    TashilTableCells.number(pct(p.effectiveVatRatePct)),
                    TashilTableCells.number(pct(p.invoiceDiscountPct)),
                    TashilTableCells.number(pct(p.additionalDiscountPct)),
                    TashilTableCells.text(
                      formatChainDiscountUpdatedAt(p.updatedAt),
                      style: theme.textTheme.labelSmall,
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final showTable = profiles.isNotEmpty || (!loading && error == null);
    return TashilCard(
      key: const ValueKey('chain_discount_profiles_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(AppIcons.discount, color: cs.primary),
              const SizedBox(width: TashilSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('السلاسل — الضريبة والخصومات',
                        style: theme.textTheme.titleMedium),
                    Text(
                      'القيم المحفوظة لكل سلسلة بتتطبّق على كل صفحات السلسلة: التكلفة والهامش (Sell-Out، الداشبورد، CPFR، التسعير)، والضريبة والفواتير في Sell-In. '
                      'الخصم الإضافي بيتسلّم برا الفاتورة فمبيظهرش في الفاتورة نفسها. '
                      'السلاسل اللي مش مضافة بتاخد الافتراضي (ضريبة 14% • خصم فاتورة 10% • خصم إضافي 0%) والصفحات بتنبّه عليها.',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              if (canEdit) ...[
                const SizedBox(width: TashilSpacing.md),
                TashilButtonGroup(
                  items: [
                    TashilButtonItem(
                      key: const ValueKey('chain_discount_add_btn'),
                      label: 'إضافة سلسلة',
                      icon: AppIcons.add,
                      kind: TashilButtonKind.tonal,
                      onPressed:
                          loading || saving ? null : () => _edit(context),
                    ),
                  ],
                ),
              ],
            ],
          ),
          if (!canEdit)
            Padding(
              padding: const EdgeInsets.only(top: TashilSpacing.sm),
              child: Text('التعديل للمدير بس.',
                  key: const ValueKey('chain_terms_read_only_hint'),
                  style: theme.textTheme.labelMedium
                      ?.copyWith(color: cs.onSurfaceVariant)),
            ),
          const SizedBox(height: TashilSpacing.md),
          if (loading || saving) const TashilLoadingState(linear: true),
          if (error != null && !loading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: TashilSpacing.sm),
              child: TashilBanner(
                key: const ValueKey('chain_discount_error_banner'),
                tone: TashilStatusTone.error,
                title: errorTitle,
                message: error!,
                actionLabel: onRetry == null ? null : 'إعادة المحاولة',
                onAction: onRetry,
              ),
            ),
          if (showTable) _table(context, theme),
        ],
      ),
    );
  }
}

class _DialogResult {
  final ChainDiscountProfileModel? profile;
  final bool delete;
  const _DialogResult.save(ChainDiscountProfileModel this.profile)
      : delete = false;
  const _DialogResult.delete()
      : profile = null,
        delete = true;
}

class _ChainTermsDialog extends StatefulWidget {
  final ChainDiscountProfileModel? existing;
  final Set<String> taken;
  final bool readOnly;
  final List<KnownChain> knownChains;
  final Future<List<KnownChain>> Function()? loadKnownChains;
  const _ChainTermsDialog({
    this.existing,
    required this.taken,
    this.readOnly = false,
    this.knownChains = const [],
    this.loadKnownChains,
  });

  @override
  State<_ChainTermsDialog> createState() => _ChainTermsDialogState();
}

class _ChainTermsDialogState extends State<_ChainTermsDialog> {
  late final TextEditingController _chain;
  late final TextEditingController _vat;
  late final TextEditingController _inv;
  late final TextEditingController _add;
  String? _err;
  List<KnownChain> _chains = const [];
  bool _chainsLoading = false;
  String? _chainsError;
  String? _selectedKey;

  /// A second tap on «حفظ» / «حذف» while the dialog is closing must not pop again.
  bool _closing = false;

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  bool _takenKey(String key) =>
      widget.taken.contains(ChainDiscountProfileModel.key(key));

  bool get _adding => widget.existing == null;

  bool get _hasSelectable =>
      _chains.any((c) => c.key.isNotEmpty && !_takenKey(c.key));

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _chain = TextEditingController(text: e?.chain ?? '');
    _vat = TextEditingController(
        text: _fmt(e?.effectiveVatRatePct ?? kDefaultVatRatePct));
    _inv = TextEditingController(
        text: _fmt(e?.invoiceDiscountPct ?? kDefaultInvoiceDiscountPct));
    _add = TextEditingController(
        text: _fmt(e?.additionalDiscountPct ?? kDefaultAdditionalDiscountPct));
    _chains = List<KnownChain>.of(widget.knownChains);
    if (_adding && widget.loadKnownChains != null) {
      _chainsLoading = _chains.isEmpty;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadChains());
    }
  }

  Future<void> _loadChains() async {
    final load = widget.loadKnownChains;
    if (load == null) return;
    setState(() {
      _chainsLoading = true;
      _chainsError = null;
    });
    try {
      final list = await load();
      if (!mounted) return;
      setState(() {
        _chains = list;
        _chainsLoading = false;
        if (_selectedKey != null &&
            !list.any((c) => c.key == _selectedKey && !_takenKey(c.key))) {
          _selectedKey = null;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _chains = const [];
        _chainsLoading = false;
        _chainsError = friendlyKnownChainsError(e);
        _selectedKey = null;
      });
    }
  }

  @override
  void dispose() {
    _chain.dispose();
    _vat.dispose();
    _inv.dispose();
    _add.dispose();
    super.dispose();
  }

  static final RegExp _latinParen = RegExp(r'\s*\([^)]*[A-Za-z][^)]*\)');
  static final RegExp _arabicLetter = RegExp(r'[\u0600-\u06FF]');

  String _optionLabel(KnownChain chain) {
    final raw = chain.displayName.trim().isEmpty ? chain.key : chain.displayName;
    final arabic = raw.replaceAll(_latinParen, '').trim();
    final base = _arabicLetter.hasMatch(arabic) ? arabic : raw;
    final shown = _arabicLetter.hasMatch(arabic) ||
            base.toLowerCase().contains(chain.key.toLowerCase())
        ? base
        : '$base (${chain.key})';
    return _takenKey(chain.key) ? '$shown — $kKnownChainsAlreadyAdded' : shown;
  }

  void _submit() {
    if (_closing) return;
    final chain = _adding ? (_selectedKey ?? '') : _chain.text.trim();
    final vat = double.tryParse(_vat.text.trim());
    final inv = double.tryParse(_inv.text.trim());
    final add = double.tryParse(_add.text.trim());
    final key = ChainDiscountProfileModel.key(chain);
    final isRename = widget.existing == null ||
        ChainDiscountProfileModel.key(widget.existing!.chain) != key;
    String? err;
    if (chain.isEmpty) {
      err = _adding ? kKnownChainsPickMessage : 'اسم السلسلة مطلوب';
    } else if (isRename && widget.taken.contains(key)) {
      err = 'السلسلة دي مضافة بالفعل';
    } else if (vat == null || vat < 0 || vat > 100) {
      err = 'الضريبة لازم تكون من 0 لـ 100';
    } else if (inv == null ||
        inv < 0 ||
        inv >= 100 ||
        add == null ||
        add < 0 ||
        add >= 100) {
      err = 'الخصومات لازم تكون من 0 لحد أقل من 100';
    }
    if (err != null) {
      setState(() => _err = err);
      return;
    }
    _closing = true;
    Navigator.pop(
        context,
        _DialogResult.save(ChainDiscountProfileModel(
            chain: chain,
            vatRatePct: vat!,
            invoiceDiscountPct: inv!,
            additionalDiscountPct: add!)));
  }

  Future<void> _confirmDelete() async {
    final ok = await showTashilConfirmDialog(
      context,
      title: 'حذف إعدادات السلسلة',
      message:
          'هتتحذف إعدادات «${widget.existing!.chain}» وترجع للافتراضي (ضريبة 14% • فاتورة 10% • إضافي 0%).',
      confirmLabel: 'حذف',
      danger: true,
      confirmKey: const ValueKey('chain_discount_confirm_delete_btn'),
    );
    if (ok == true && mounted && !_closing) {
      _closing = true;
      Navigator.pop(context, const _DialogResult.delete());
    }
  }

  Widget _chainPicker(ThemeData theme) {
    if (!_adding) {
      return TashilTextField(
        key: const ValueKey('chain_discount_chain_field'),
        controller: _chain,
        enabled: false,
        label: 'السلسلة',
      );
    }
    if (_chainsLoading) {
      return const Column(
        key: ValueKey('chain_discount_chains_loading'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TashilLoadingState(linear: true, message: 'بنحمّل السلاسل…'),
        ],
      );
    }
    if (_chainsError != null) {
      return _chainsNotice(
        key: const ValueKey('chain_discount_chains_error'),
        message: _chainsError!,
        color: theme.colorScheme.error,
      );
    }
    if (_chains.isEmpty) {
      return _chainsNotice(
        key: const ValueKey('chain_discount_chains_empty'),
        message: kKnownChainsEmptyMessage,
        color: theme.colorScheme.onSurfaceVariant,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_hasSelectable)
          Padding(
            key: const ValueKey('chain_discount_chains_all_added'),
            padding: const EdgeInsets.only(bottom: TashilSpacing.sm),
            child: Text(
              kKnownChainsAllAddedMessage,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        Text('السلسلة', style: theme.textTheme.labelLarge),
        const SizedBox(height: TashilSpacing.sm),
        KeyedSubtree(
          key: const ValueKey('chain_discount_chain_dropdown'),
          child: TashilFilterChipGroup<String>(
            singleSelect: true,
            options: [
              for (final c in _chains)
                if (c.key.isNotEmpty)
                  TashilChipOption<String>(
                    c.key,
                    _optionLabel(c),
                    enabled: !_takenKey(c.key),
                  ),
            ],
            selected: {if (_selectedKey != null) _selectedKey!},
            onChanged: (s) => setState(() {
              _selectedKey = s.isEmpty ? null : s.first;
              _err = null;
            }),
          ),
        ),
        if (_chains.any((c) => _takenKey(c.key)))
          Padding(
            padding: const EdgeInsets.only(top: TashilSpacing.sm),
            child: Text(
              'السلاسل المضافة بالفعل بتتعدّل من الجدول.',
              style: theme.textTheme.labelSmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }

  Widget _chainsNotice({
    required Key key,
    required String message,
    required Color color,
  }) {
    return Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(message, style: TextStyle(color: color)),
        if (widget.loadKnownChains != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const ValueKey('chain_discount_chains_retry'),
              onPressed: _chainsLoading ? null : _loadChains,
              child: const Text('إعادة المحاولة'),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final existing = widget.existing;
    final ro = widget.readOnly;
    final addBlocked = _adding &&
        (_chainsLoading ||
            _chainsError != null ||
            _chains.isEmpty ||
            !_hasSelectable);
    return TashilDialog(
      title: existing == null
          ? 'إضافة سلسلة'
          : (ro ? 'إعدادات السلسلة' : 'تعديل إعدادات السلسلة'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _chainPicker(theme),
            const SizedBox(height: TashilSpacing.lg),
            TashilTextField(
              key: const ValueKey('chain_discount_vat_field'),
              controller: _vat,
              enabled: !ro,
              label: 'الضريبة %',
              normalizeDigits: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
            ),
            const SizedBox(height: TashilSpacing.lg),
            TashilTextField(
              key: const ValueKey('chain_discount_invoice_field'),
              controller: _inv,
              enabled: !ro,
              label: 'خصم الفاتورة %',
              normalizeDigits: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
            ),
            const SizedBox(height: TashilSpacing.lg),
            TashilTextField(
              key: const ValueKey('chain_discount_additional_field'),
              controller: _add,
              enabled: !ro,
              label: 'الخصم الإضافي %',
              normalizeDigits: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
            ),
            if (_err != null)
              Padding(
                padding: const EdgeInsets.only(top: TashilSpacing.sm),
                child: Text(_err!,
                    key: const ValueKey('chain_discount_error'),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.error)),
              ),
          ],
        ),
      ),
      actions: [
        if (existing != null && !ro)
          TextButton(
              key: const ValueKey('chain_discount_delete_btn'),
              onPressed: _confirmDelete,
              style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.error),
              child: const Text('حذف')),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(ro ? 'إغلاق' : 'إلغاء')),
        if (!ro)
          FilledButton(
            key: const ValueKey('chain_discount_save_btn'),
            onPressed: addBlocked ? null : _submit,
            child: const Text('حفظ'),
          ),
      ],
    );
  }
}
