import 'package:flutter/material.dart';

import '../../../../core/design/components/tashil_button_group.dart';
import '../../../../core/design/components/tashil_card.dart';
import '../../../../core/design/components/tashil_data_table.dart';
import '../../../../core/design/components/tashil_filter_chip_group.dart';
import '../../../../core/design/components/tashil_search_field.dart';
import '../../../../core/design/components/tashil_states.dart';
import '../../../../core/design/components/tashil_status_tag.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/design/typography.dart';
import '../../../../core/network/api_client.dart';

/// Arabic labels for an audit entry's action, status and actor role.
abstract final class AuditLogLabels {
  /// (label, icon, tone) for an action code such as `INGEST_UPLOAD`.
  static (String, IconData, TashilStatusTone) action(String code) {
    final upper = code.toUpperCase();
    if (upper.contains('LOGOUT')) {
      return ('تسجيل خروج', Icons.logout_rounded, TashilStatusTone.neutral);
    }
    if (upper.contains('LOGIN')) {
      return ('تسجيل دخول', Icons.login_rounded, TashilStatusTone.neutral);
    }
    if (upper.contains('UPLOAD') || upper.contains('INGEST')) {
      return ('رفع ملف', Icons.cloud_upload_rounded, TashilStatusTone.info);
    }
    if (upper.contains('EXPORT')) {
      return ('تصدير بيانات', Icons.download_rounded, TashilStatusTone.info);
    }
    if (upper.contains('DELETE')) {
      return ('حذف', Icons.delete_outline_rounded, TashilStatusTone.error);
    }
    if (upper.contains('PASSWORD') || upper.contains('RESET')) {
      return (
        'إعادة تعيين كلمة المرور',
        Icons.lock_reset_rounded,
        TashilStatusTone.warning
      );
    }
    if (upper.contains('PROVISION') || upper.contains('CREATE')) {
      return ('إنشاء', Icons.domain_add_rounded, TashilStatusTone.success);
    }
    if (upper.contains('UPDATE') || upper.contains('EDIT')) {
      return ('تعديل', Icons.edit_rounded, TashilStatusTone.info);
    }
    return ('عملية نظام', Icons.security_rounded, TashilStatusTone.neutral);
  }

  /// (label, tone) for a status such as `SUCCESS` / `FAILED`.
  static (String, TashilStatusTone) status(String raw) {
    switch (raw.trim().toUpperCase()) {
      case 'SUCCESS':
      case 'OK':
        return ('ناجحة', TashilStatusTone.success);
      case 'FAILED':
      case 'FAILURE':
      case 'ERROR':
        return ('فاشلة', TashilStatusTone.error);
      case 'DENIED':
      case 'FORBIDDEN':
      case 'BLOCKED':
        return ('مرفوضة', TashilStatusTone.error);
      case 'PENDING':
        return ('قيد التنفيذ', TashilStatusTone.warning);
      case '':
        return ('غير محددة', TashilStatusTone.neutral);
      default:
        return ('حالة أخرى', TashilStatusTone.neutral);
    }
  }

  /// Arabic role name without the English hint in parentheses.
  static String role(String role) => TenantUserModel.mapRoleToArabic(role)
      .replaceAll(RegExp(r'\s*\([^)]*\)'), '')
      .trim();

  /// `2026-12-02 10:05` from an ISO timestamp (raw text when unparseable).
  static String timestamp(String raw) {
    final t = DateTime.tryParse(raw);
    if (t == null) return raw;
    final l = t.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)} '
        '${two(l.hour)}:${two(l.minute)}';
  }
}

class AuditLogsPanel extends StatefulWidget {
  final ApiClient apiClient;
  final String title;
  final String subtitle;

  const AuditLogsPanel({
    super.key,
    required this.apiClient,
    this.title = 'سجل التدقيق الأمني',
    this.subtitle =
        'سجل غير قابل للتعديل لعمليات الدخول ورفع الملفات والتصدير وإدارة الشركات.',
  });

  static Future<void> showAuditLogsDialog(
    BuildContext context,
    ApiClient apiClient,
  ) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog(
          insetPadding: const EdgeInsets.all(TashilSpacing.xl),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120, maxHeight: 780),
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(TashilSpacing.lg),
                    child: AuditLogsPanel(apiClient: apiClient),
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                      TashilSpacing.lg, 0, TashilSpacing.lg, TashilSpacing.lg),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TashilButtonGroup(
                      items: [
                        TashilButtonItem(
                          label: 'إغلاق',
                          icon: Icons.close_rounded,
                          kind: TashilButtonKind.filled,
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  State<AuditLogsPanel> createState() => _AuditLogsPanelState();
}

class _AuditLogsPanelState extends State<AuditLogsPanel> {
  static const int _pageSize = 25;
  static const double _compactWidth = 720;

  List<AuditLogEntryModel> _logs = [];
  bool _isLoading = true;
  bool _loadFailed = false;
  String _selectedActionFilter = 'all';
  String _searchQuery = '';
  int _currentPage = 1;
  final TextEditingController _searchCtrl = TextEditingController();

  static const List<(String, String)> _filterOptions = [
    ('all', 'كل العمليات'),
    ('AUTH_LOGIN', 'تسجيل الدخول'),
    ('INGEST_UPLOAD', 'رفع الملفات'),
    ('EXPORT', 'التصدير'),
    ('TENANT', 'الشركات'),
    ('CHAIN', 'السلاسل'),
  ];

  @override
  void initState() {
    super.initState();
    _loadAuditLogs();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAuditLogs() async {
    setState(() => _isLoading = true);
    try {
      final list = await widget.apiClient.getAuditLogs(
        actionFilter: _selectedActionFilter,
      );
      if (!mounted) return;
      setState(() {
        _logs = list;
        _loadFailed = false;
        _currentPage = 1;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _logs = [];
        _loadFailed = true;
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  List<AuditLogEntryModel> get _filteredLogs {
    if (_searchQuery.trim().isEmpty) return _logs;
    final q = _searchQuery.trim().toLowerCase();
    return _logs.where((entry) {
      return entry.details.toLowerCase().contains(q) ||
          entry.actorEmail.toLowerCase().contains(q) ||
          entry.tenantId.toLowerCase().contains(q) ||
          entry.action.toLowerCase().contains(q) ||
          entry.resource.toLowerCase().contains(q) ||
          entry.ipAddress.toLowerCase().contains(q);
    }).toList();
  }

  void _setSearch(String v) => setState(() {
        _searchQuery = v;
        _currentPage = 1;
      });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tt = theme.textTheme;

    final filtered = _filteredLogs;
    final totalPages =
        filtered.isEmpty ? 1 : (filtered.length / _pageSize).ceil();
    final page = _currentPage.clamp(1, totalPages);
    final start = (page - 1) * _pageSize;
    final pageLogs = filtered.isEmpty
        ? const <AuditLogEntryModel>[]
        : filtered.sublist(
            start, (start + _pageSize).clamp(0, filtered.length));

    return LayoutBuilder(builder: (context, c) {
      final compact = c.maxWidth < _compactWidth;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TashilCard(
            key: const ValueKey('audit_logs_header'),
            padding: const EdgeInsets.all(TashilSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: TashilSpacing.lg,
                  runSpacing: TashilSpacing.md,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(TashilSpacing.sm),
                          decoration: BoxDecoration(
                            color: cs.primaryContainer,
                            borderRadius: TashilRadius.smallBorder,
                          ),
                          child: Icon(Icons.policy_rounded,
                              color: cs.onPrimaryContainer,
                              size: TashilSizes.iconDense),
                        ),
                        TashilGap.hMd,
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(widget.title,
                                  style: tt.titleLarge
                                      ?.copyWith(fontWeight: FontWeight.w700)),
                              Text(widget.subtitle,
                                  style: tt.bodySmall
                                      ?.copyWith(color: cs.onSurfaceVariant)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TashilStatusTag(
                          key: const ValueKey('audit_logs_count'),
                          label: '${filtered.length} سجل',
                          icon: Icons.table_rows_rounded,
                        ),
                        TashilGap.hMd,
                        TashilButtonGroup(
                          items: [
                            TashilButtonItem(
                              key: const ValueKey('audit_logs_refresh'),
                              label: 'تحديث',
                              icon: Icons.refresh_rounded,
                              onPressed: _isLoading ? null : _loadAuditLogs,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
                TashilGap.lg,
                Wrap(
                  spacing: TashilSpacing.md,
                  runSpacing: TashilSpacing.md,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TashilFilterChipGroup<String>(
                      key: const ValueKey('audit_logs_filter'),
                      singleSelect: true,
                      options: [
                        for (final (value, label) in _filterOptions)
                          TashilChipOption(value, label),
                      ],
                      selected: {_selectedActionFilter},
                      onChanged: (s) {
                        if (s.isEmpty) return;
                        setState(() {
                          _selectedActionFilter = s.first;
                          _currentPage = 1;
                        });
                        _loadAuditLogs();
                      },
                    ),
                    SizedBox(
                      width: compact ? c.maxWidth : 300,
                      child: TashilSearchField(
                        key: const ValueKey('audit_logs_search'),
                        controller: _searchCtrl,
                        hintText: 'ابحث بالمستخدم أو الشركة أو عنوان IP',
                        onChanged: _setSearch,
                        onCleared: () => _setSearch(''),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          TashilGap.lg,
          if (_isLoading)
            const TashilLoadingState(message: 'جارٍ تحميل سجلات التدقيق…')
          else if (_loadFailed)
            TashilEmptyState(
              key: const ValueKey('audit_logs_error'),
              icon: Icons.cloud_off_rounded,
              title: 'تعذّر تحميل سجلات التدقيق',
              message: 'لم نتمكن من الاتصال بالخادم. أعد المحاولة بعد قليل.',
              action: TashilButtonGroup(items: [
                TashilButtonItem(
                  key: const ValueKey('audit_logs_retry'),
                  label: 'إعادة المحاولة',
                  icon: Icons.refresh_rounded,
                  onPressed: _loadAuditLogs,
                ),
              ]),
            )
          else if (filtered.isEmpty)
            const TashilEmptyState(
              icon: Icons.inbox_rounded,
              title: 'لا توجد سجلات مطابقة للفلتر المحدد',
              message: 'غيّر نوع العملية أو امسح البحث لعرض سجلات أخرى.',
            )
          else ...[
            if (compact)
              for (var i = 0; i < pageLogs.length; i++) ...[
                if (i > 0) TashilGap.md,
                _card(pageLogs[i], start + i + 1, theme),
              ]
            else
              _table(pageLogs, start, theme),
            TashilGap.lg,
            _pager(
              filtered.length,
              start,
              pageLogs.length,
              page,
              totalPages,
              theme,
            ),
          ],
        ],
      );
    });
  }

  Widget _table(List<AuditLogEntryModel> logs, int offset, ThemeData theme) {
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return TashilDataTable(
      key: const ValueKey('audit_logs_table'),
      density: TashilTableDensity.report,
      semanticsLabel: widget.title,
      columns: [
        TashilTableCells.column('#',
            numeric: true, alignment: MainAxisAlignment.end, width: 40),
        TashilTableCells.column('العملية',
            alignment: MainAxisAlignment.center, width: 168),
        TashilTableCells.column('الحالة',
            alignment: MainAxisAlignment.center, width: 96),
        TashilTableCells.column('التفاصيل والمورد',
            alignment: MainAxisAlignment.start, width: 240, fill: true),
        TashilTableCells.column('المستخدم والشركة',
            alignment: MainAxisAlignment.start, width: 208),
        TashilTableCells.column('التوقيت وعنوان IP',
            alignment: MainAxisAlignment.center, width: 136),
      ],
      rows: [
        for (var i = 0; i < logs.length; i++)
          () {
            final e = logs[i];
            final (aLabel, aIcon, aTone) = AuditLogLabels.action(e.action);
            final (sLabel, sTone) = AuditLogLabels.status(e.status);
            return DataRow(
              key: ValueKey('audit_log_row_${offset + i + 1}'),
              cells: [
                TashilTableCells.number('${offset + i + 1}',
                    align: TextAlign.end),
                TashilTableCells.status(aLabel, tone: aTone, icon: aIcon),
                TashilTableCells.status(sLabel, tone: sTone),
                TashilTableCells.text(
                  e.details,
                  align: TextAlign.start,
                  maxLines: 1,
                  below: e.resource.isEmpty
                      ? null
                      : Text(e.resource,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textDirection: TextDirection.ltr,
                          style: muted),
                ),
                TashilTableCells.text(
                  e.actorEmail,
                  align: TextAlign.start,
                  maxLines: 1,
                  textDirection: TextDirection.ltr,
                  below: Text(
                    '${AuditLogLabels.role(e.actorRole)} · ${e.tenantId}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: muted,
                  ),
                ),
                TashilTableCells.text(
                  AuditLogLabels.timestamp(e.timestamp),
                  maxLines: 1,
                  textDirection: TextDirection.ltr,
                  style: TashilType.tabular(
                      theme.textTheme.bodyMedium ?? const TextStyle()),
                  below: Text(e.ipAddress,
                      textDirection: TextDirection.ltr,
                      style: TashilType.tabular(muted ?? const TextStyle())),
                ),
              ],
            );
          }(),
      ],
    );
  }

  Widget _card(AuditLogEntryModel e, int number, ThemeData theme) {
    final cs = theme.colorScheme;
    final tt = theme.textTheme;
    final muted = tt.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    final (aLabel, aIcon, aTone) = AuditLogLabels.action(e.action);
    final (sLabel, sTone) = AuditLogLabels.status(e.status);
    return TashilCard(
      key: ValueKey('audit_log_card_$number'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('#$number', style: TashilType.tabular(muted!)),
              TashilGap.hSm,
              TashilStatusTag(label: aLabel, tone: aTone, icon: aIcon),
              const Spacer(),
              TashilStatusTag(label: sLabel, tone: sTone),
            ],
          ),
          TashilGap.md,
          Text(e.details,
              style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
          if (e.resource.isNotEmpty)
            Text(e.resource, textDirection: TextDirection.ltr, style: muted),
          TashilGap.sm,
          Text(e.actorEmail,
              textDirection: TextDirection.ltr, style: tt.bodySmall),
          Text('${AuditLogLabels.role(e.actorRole)} · ${e.tenantId}',
              style: muted),
          TashilGap.sm,
          Row(
            children: [
              Expanded(
                child: Text(
                  AuditLogLabels.timestamp(e.timestamp),
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.right,
                  style: TashilType.tabular(muted),
                ),
              ),
              TashilGap.hMd,
              Text('IP ', textDirection: TextDirection.ltr, style: muted),
              Text(e.ipAddress,
                  textDirection: TextDirection.ltr,
                  style: TashilType.tabular(muted)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _pager(
      int total, int start, int shown, int page, int pages, ThemeData theme) {
    final from = total == 0 ? 0 : start + 1;
    final to = start + shown;
    return Wrap(
      spacing: TashilSpacing.md,
      runSpacing: TashilSpacing.sm,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'عرض السجلات $from–$to من $total (صفحة $page من $pages)',
          key: const ValueKey('audit_logs_page_label'),
          style: TashilType.tabular(theme.textTheme.labelLarge
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant) ??
              const TextStyle()),
        ),
        TashilButtonGroup(
          items: [
            TashilButtonItem(
              key: const ValueKey('audit_logs_prev'),
              label: 'السابق',
              icon: Icons.chevron_right_rounded,
              kind: TashilButtonKind.outlined,
              onPressed: page > 1
                  ? () => setState(() => _currentPage = page - 1)
                  : null,
            ),
            TashilButtonItem(
              key: const ValueKey('audit_logs_next'),
              label: 'التالي',
              icon: Icons.chevron_left_rounded,
              kind: TashilButtonKind.outlined,
              onPressed: page < pages
                  ? () => setState(() => _currentPage = page + 1)
                  : null,
            ),
          ],
        ),
      ],
    );
  }
}
