import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/design/components/tashil_button_group.dart';
import '../../../../core/design/components/tashil_card.dart';
import '../../../../core/design/components/tashil_dialogs.dart';
import '../../../../core/design/components/tashil_kpi_card.dart';
import '../../../../core/design/components/tashil_search_field.dart';
import '../../../../core/design/components/tashil_states.dart';
import '../../../../core/design/semantic_colors.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/design/typography.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/theme/m3_color_roles.dart';
import '../../../../core/utils/web_file_helper.dart';
import '../../../../core/widgets/data_sharing_logo.dart';
import '../../data/ai_usage_repository.dart';
import '../widgets/admin_notice.dart';
import '../widgets/audit_logs_panel.dart';
import '../widgets/system_version_card.dart';
import 'ai_usage_screen.dart';

/// Brand colours offered for a company portal, with Arabic names.
const List<({String name, String hex})> _brandPresets = [
  (name: 'أخضر', hex: '#35A211'),
  (name: 'فيروزي', hex: '#0D9488'),
  (name: 'أحمر قرمزي', hex: '#B91C1C'),
  (name: 'زمردي', hex: '#059669'),
  (name: 'نيلي', hex: '#4338CA'),
  (name: 'كهرماني', hex: '#D97706'),
];

/// Left-to-right isolate for a slug, URL, e-mail or password inside Arabic.
String _ltr(String v) => '\u2066$v\u2069';

/// SuperAdminScreen provides enterprise multi-tenant provisioning, full CRUD
/// management for companies and retail chains, and 25-row paginated audit logs.
class SuperAdminScreen extends StatefulWidget {
  final ApiClient apiClient;
  final ValueChanged<String>? onSwitchToPortal;
  final VoidCallback? onLogout;

  const SuperAdminScreen({
    super.key,
    required this.apiClient,
    this.onSwitchToPortal,
    this.onLogout,
  });

  @override
  State<SuperAdminScreen> createState() => _SuperAdminScreenState();
}

class _SuperAdminScreenState extends State<SuperAdminScreen> {
  List<TenantProfileModel> _tenants = [];
  bool _isLoading = true;
  String _tenantSearchQuery = '';
  final TextEditingController _tenantSearchCtrl = TextEditingController();
  final GlobalKey _auditSectionKey = GlobalKey();

  void _scrollToKey(GlobalKey key) {
    final ctx = key.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _tenantSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    await _loadTenants();
  }

  Future<void> _loadTenants() async {
    setState(() => _isLoading = true);
    final list = await widget.apiClient.getAdminTenants();
    if (mounted) {
      setState(() {
        _tenants = list;
        _isLoading = false;
      });
    }
  }

  List<TenantProfileModel> get _filteredTenants {
    if (_tenantSearchQuery.trim().isEmpty) return _tenants;
    final q = _tenantSearchQuery.trim().toLowerCase();
    return _tenants.where((t) {
      return t.displayName.toLowerCase().contains(q) ||
          t.slug.toLowerCase().contains(q) ||
          t.adminEmail.toLowerCase().contains(q) ||
          t.activeChains.any((c) => c.toLowerCase().contains(q));
    }).toList();
  }

  void _openProvisionWizard() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _TenantProvisionWizardDialog(
        apiClient: widget.apiClient,
        onTenantCreated: (newTenant) {
          _loadTenants();
          showAdminNotice(
            context,
            'تم تسجيل شركة ${newTenant.displayName} وتجهيز البوابة بنجاح',
          );
        },
      ),
    );
  }

  void _openEditTenantDialog(TenantProfileModel tenant) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _EditTenantDialog(
        apiClient: widget.apiClient,
        tenant: tenant,
        onTenantUpdated: (updated) {
          _loadTenants();
          showAdminNotice(
            context,
            'تم تحديث بيانات شركة «${updated.displayName}» بنجاح',
          );
        },
      ),
    );
  }

  Future<void> _confirmDeleteTenant(TenantProfileModel tenant) async {
    final confirmed = await showTashilConfirmDialog(
      context,
      title: 'حذف الشركة وإيقاف البوابة؟',
      message:
          'سيتم حذف شركة «${tenant.displayName}» (${_ltr(tenant.slug)}) نهائيًا، وإيقاف رابط بوابتها '
          '(${_ltr(ApiClient.buildPortalUrl(tenant.slug))}) وإلغاء جميع صلاحيات الدخول المرتبطة بها. '
          'لا يمكن التراجع عن هذا الإجراء.',
      confirmLabel: 'حذف الشركة',
      danger: true,
      confirmKey: const ValueKey('super_admin_confirm_delete'),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _tenants = _tenants
          .where((t) => t.slug.toLowerCase() != tenant.slug.toLowerCase())
          .toList();
    });
    try {
      await widget.apiClient.deleteTenant(tenant.slug);
      await _loadTenants();
      if (mounted) {
        showAdminNotice(
          context,
          'تم حذف شركة «${tenant.displayName}» وإيقاف بوابتها',
        );
      }
    } catch (e) {
      debugPrint('deleteTenant failed: $e');
      if (mounted) {
        _loadTenants();
        showAdminNotice(context, 'تعذّر حذف الشركة. أعد المحاولة.',
            error: true);
      }
    }
  }

  void _openResetPasswordModal(TenantProfileModel tenant) {
    showDialog(
      context: context,
      builder: (ctx) => _AdminResetPasswordModal(
        apiClient: widget.apiClient,
        tenant: tenant,
      ),
    );
  }

  void _openAiUsage() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => AiUsageScreen(
          repository: HttpAiUsageRepository(widget.apiClient),
          loadTenants: widget.apiClient.getAdminTenants,
          onBack: () => Navigator.of(ctx).pop(),
        ),
      ),
    );
  }

  void _copyToClipboard(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    showAdminNotice(context, 'تم نسخ $label إلى الحافظة');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: cs.surface,
        body: LayoutBuilder(
          builder: (context, c) => SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: TashilSpacing.pageMarginForWidth(c.maxWidth),
              vertical: TashilSpacing.xl,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1280),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _header(theme),
                    TashilGap.xl,
                    const SystemVersionCard(),
                    TashilGap.xl,

                    // 1. Metric / Security Summary Hero Cards
                    _buildStatsRow(cs, theme),
                    const SizedBox(height: TashilSpacing.xl),

                    // 2. Registered Companies (Tenants) Management Card
                    _buildTenantsSectionCard(cs, theme),
                    const SizedBox(height: TashilSpacing.xl),

                    // 3. Paginated (25/Page) Enterprise Security Audit Logs Panel
                    Container(
                      key: _auditSectionKey,
                      child: AuditLogsPanel(apiClient: widget.apiClient),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(ThemeData theme) {
    final title = Row(
      children: [
        const DataSharingLogo(size: 40, showSquircle: true),
        TashilGap.hMd,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('بوابة مدير النظام', style: theme.textTheme.headlineSmall),
              TashilGap.xs,
              Text(
                'إدارة بوابات الشركات ومعايير الأمان وسجل العمليات من مكان واحد',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
    final actions = TashilButtonGroup(items: [
      TashilButtonItem(
        key: const ValueKey('super_admin_new_company'),
        label: 'شركة جديدة',
        icon: Icons.add_business_rounded,
        kind: TashilButtonKind.filled,
        onPressed: _openProvisionWizard,
      ),
      TashilButtonItem(
        key: const ValueKey('super_admin_ai_usage'),
        label: 'استهلاك الذكاء الاصطناعي',
        icon: Icons.auto_awesome_rounded,
        kind: TashilButtonKind.outlined,
        onPressed: _openAiUsage,
      ),
      TashilButtonItem(
        key: const ValueKey('super_admin_refresh'),
        label: 'تحديث',
        icon: Icons.refresh_rounded,
        kind: TashilButtonKind.outlined,
        onPressed: _loadData,
      ),
      if (widget.onLogout != null)
        TashilButtonItem(
          key: const ValueKey('super_admin_sign_out'),
          label: 'تسجيل الخروج',
          icon: Icons.logout_rounded,
          kind: TashilButtonKind.text,
          onPressed: widget.onLogout,
        ),
    ]);
    // The actions keep their natural width beside the title (one line, so
    // «تسجيل الخروج» never drops under the other buttons); narrower pages
    // stack the actions under the title instead.
    return LayoutBuilder(
      builder: (context, c) => c.maxWidth < 1080
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [title, TashilGap.lg, actions],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: title),
                TashilGap.hLg,
                actions,
              ],
            ),
    );
  }

  Widget _buildStatsRow(
    ColorScheme cs,
    ThemeData theme,
  ) {
    final totalCompanyChains = _tenants.fold<int>(
      0,
      (sum, t) => sum + t.activeChains.length,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 900;
        final cards = [
          _buildMetricTile(
            key: const ValueKey('super_admin_kpi_companies'),
            title: 'الشركات المسجلة',
            value: '${_tenants.length}',
            detail: 'كل شركة في بوابة معزولة',
            icon: Icons.domain_rounded,
            accentColor: cs.primary,
          ),
          _buildMetricTile(
            key: const ValueKey('super_admin_kpi_chains'),
            title: 'سلاسل الشركات',
            value: '$totalCompanyChains',
            detail: 'تدير كل شركة سلاسلها من صفحة رفع الملفات',
            icon: Icons.storefront_rounded,
            accentColor: cs.tertiary,
          ),
          _buildMetricTile(
            key: const ValueKey('super_admin_kpi_security'),
            title: 'أمان الهوية وعزل البيانات',
            value: 'SHA-256 + Bcrypt',
            detail: 'لا تُحفظ أي كلمة مرور كنص صريح',
            icon: Icons.verified_user_rounded,
            accentColor: cs.primary,
          ),
          _buildMetricTile(
            key: const ValueKey('super_admin_kpi_audit'),
            title: 'سجل التدقيق الأمني',
            value: '25 لكل صفحة',
            detail: 'اضغط لعرض السجل',
            icon: Icons.policy_rounded,
            accentColor: cs.secondary,
            onTap: () => _scrollToKey(_auditSectionKey),
          ),
        ];

        if (isWide) {
          return Row(
            children: [
              for (int i = 0; i < cards.length; i++) ...[
                Expanded(child: cards[i]),
                if (i < cards.length - 1)
                  const SizedBox(width: TashilSpacing.lg),
              ],
            ],
          );
        }

        final isPhone = constraints.maxWidth < 460;
        return Wrap(
          spacing: TashilSpacing.md,
          runSpacing: TashilSpacing.md,
          children: cards
              .map(
                (c) => SizedBox(
                  width: isPhone
                      ? constraints.maxWidth
                      : (constraints.maxWidth - 12) / 2,
                  child: c,
                ),
              )
              .toList(),
        );
      },
    );
  }

  Widget _buildMetricTile({
    required String title,
    required String value,
    required String detail,
    required IconData icon,
    required Color accentColor,
    Key? key,
    VoidCallback? onTap,
  }) {
    final card = TashilKpiCard(
      key: key,
      title: title,
      value: value,
      detail: detail,
      icon: icon,
      iconColor: accentColor,
    );
    if (onTap == null) return card;
    return InkWell(
      borderRadius: TashilRadius.mediumBorder,
      onTap: onTap,
      child: card,
    );
  }

  Widget _buildTenantsSectionCard(
    ColorScheme cs,
    ThemeData theme,
  ) {
    final tt = theme.textTheme;
    final filtered = _filteredTenants;

    return TashilCard(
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
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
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
                        child: Icon(
                          Icons.business_rounded,
                          color: cs.onPrimaryContainer,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'الشركات المسجلة وبواباتها',
                        style: tt.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: cs.onSurface,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'تدير كل شركة سلاسل التجزئة الخاصة بها من صفحة رفع الملفات.',
                    style: tt.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: TashilSpacing.md,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 280,
                    child: TashilSearchField(
                      key: const ValueKey('super_admin_tenant_search'),
                      controller: _tenantSearchCtrl,
                      hintText: 'ابحث باسم الشركة أو البريد أو المعرّف',
                      onChanged: (v) => setState(() => _tenantSearchQuery = v),
                      onCleared: () => setState(() => _tenantSearchQuery = ''),
                    ),
                  ),
                  TashilButtonGroup(
                    items: [
                      TashilButtonItem(
                        label: 'شركة جديدة',
                        icon: Icons.add_business_rounded,
                        kind: TashilButtonKind.filled,
                        onPressed: _openProvisionWizard,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (_isLoading)
            const TashilLoadingState(message: 'جارٍ تحميل الشركات…')
          else if (filtered.isEmpty)
            _buildEmptyState(cs, theme)
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filtered.length,
              separatorBuilder: (_, __) =>
                  const SizedBox(height: TashilSpacing.md),
              itemBuilder: (context, index) {
                return _buildTenantCardItem(filtered[index], cs, theme);
              },
            ),
        ],
      ),
    );
  }

  Widget _buildTenantCardItem(
    TenantProfileModel tenant,
    ColorScheme cs,
    ThemeData theme,
  ) {
    final tt = theme.textTheme;
    final brandColor =
        TenantBrandSeeds.parseHexColor(tenant.brandSeedColor) ?? cs.primary;
    final effectiveUrl = ApiClient.buildPortalUrl(tenant.slug);

    return TashilCard.filled(
      key: ValueKey('super_admin_tenant_${tenant.slug}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: TashilSpacing.lg,
            runSpacing: 14,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Identity & Metadata Chips
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: brandColor,
                      borderRadius: TashilRadius.mediumBorder,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      tenant.displayName.isNotEmpty
                          ? tenant.displayName[0]
                          : 'T',
                      style: tt.titleMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: TashilSpacing.sm,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              tenant.displayName,
                              style: tt.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: cs.onSurface,
                              ),
                            ),
                            _buildChip(
                              cs: cs,
                              tt: tt,
                              icon: Icons.tag_rounded,
                              label: tenant.slug.toUpperCase(),
                              bgColor: brandColor.withValues(alpha: 0.14),
                              fgColor: brandColor,
                            ),
                            _buildChip(
                              cs: cs,
                              tt: tt,
                              icon: Icons.palette_rounded,
                              label: tenant.brandSeedColor.toUpperCase(),
                              bgColor: cs.surfaceContainerHighest,
                              fgColor: cs.onSurfaceVariant,
                            ),
                          ],
                        ),
                        const SizedBox(height: TashilSpacing.sm),
                        Wrap(
                          spacing: TashilSpacing.sm,
                          runSpacing: 6,
                          children: [
                            _buildChip(
                              cs: cs,
                              tt: tt,
                              icon: Icons.alternate_email_rounded,
                              label: tenant.adminEmail.isNotEmpty
                                  ? tenant.adminEmail
                                  : 'admin@${tenant.slug}-retail.com',
                              bgColor: cs.surfaceContainerLowest,
                              fgColor: cs.onSurface,
                            ),
                            if (tenant.activeChains.isEmpty)
                              _buildChip(
                                cs: cs,
                                tt: tt,
                                icon: Icons.storefront_rounded,
                                label: 'إدخال السلاسل من بوابة الشركة',
                                bgColor: cs.secondaryContainer
                                    .withValues(alpha: 0.5),
                                fgColor: cs.onSecondaryContainer,
                              )
                            else
                              for (final chain in tenant.activeChains)
                                _buildChip(
                                  cs: cs,
                                  tt: tt,
                                  icon: Icons.storefront_rounded,
                                  label: ApiClient.getRetailChainShortAr(chain),
                                  bgColor: cs.secondaryContainer
                                      .withValues(alpha: 0.65),
                                  fgColor: cs.onSecondaryContainer,
                                ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              TashilButtonGroup(
                items: [
                  TashilButtonItem(
                    label: 'فتح البوابة',
                    icon: Icons.open_in_new_rounded,
                    kind: TashilButtonKind.filled,
                    onPressed: () {
                      if (widget.onSwitchToPortal != null) {
                        widget.onSwitchToPortal!(tenant.slug);
                      } else {
                        WebFileHelper.openUrlInNewTab(effectiveUrl);
                      }
                    },
                  ),
                  TashilButtonItem(
                    label: 'نسخ الرابط',
                    icon: Icons.copy_rounded,
                    onPressed: () => _copyToClipboard(
                      effectiveUrl,
                      'رابط بوابة ${tenant.displayName}',
                    ),
                  ),
                  TashilButtonItem(
                    label: 'تعديل',
                    icon: Icons.edit_rounded,
                    onPressed: () => _openEditTenantDialog(tenant),
                  ),
                  TashilButtonItem(
                    label: 'كلمة مرور جديدة',
                    icon: Icons.lock_reset_rounded,
                    onPressed: () => _openResetPasswordModal(tenant),
                  ),
                  TashilButtonItem(
                    label: 'حذف',
                    icon: Icons.delete_outline_rounded,
                    kind: TashilButtonKind.danger,
                    onPressed: () => _confirmDeleteTenant(tenant),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: TashilSpacing.md),

          // Dedicated Portal URL Bar
          Container(
            padding: const EdgeInsets.symmetric(
                horizontal: TashilSpacing.md, vertical: 8),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLowest,
              borderRadius: TashilRadius.smallBorder,
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.link_rounded, size: 16, color: cs.primary),
                const SizedBox(width: TashilSpacing.sm),
                Text(
                  'رابط البوابة',
                  style: tt.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: TashilSpacing.sm),
                Expanded(
                  child: SelectableText(
                    effectiveUrl,
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.end,
                    style: TashilType.tabular(tt.bodySmall!).copyWith(
                      fontWeight: FontWeight.w700,
                      color: cs.primary,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  visualDensity: VisualDensity.compact,
                  tooltip: 'فتح في تبويب جديد',
                  onPressed: () => WebFileHelper.openUrlInNewTab(effectiveUrl),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(ColorScheme cs, ThemeData theme) {
    return TashilEmptyState(
      icon: Icons.business_rounded,
      title: 'لا توجد شركات مطابقة للبحث الحالي',
      action: TashilButtonGroup(
        items: [
          TashilButtonItem(
            label: 'شركة جديدة',
            icon: Icons.add_business_rounded,
            kind: TashilButtonKind.filled,
            onPressed: _openProvisionWizard,
          ),
        ],
      ),
    );
  }

  Widget _buildChip({
    required ColorScheme cs,
    required TextTheme tt,
    required IconData icon,
    required String label,
    required Color bgColor,
    required Color fgColor,
  }) {
    return Container(
      padding:
          const EdgeInsets.symmetric(horizontal: TashilSpacing.sm, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: TashilRadius.smallBorder,
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fgColor),
          const SizedBox(width: 5),
          Text(
            label,
            style: tt.labelSmall?.copyWith(
              color: fgColor,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// _EditTenantDialog allows Super Admin to edit an existing company's display name,
/// admin email, and brand seed color. Retail chains are managed by the company itself.
class _EditTenantDialog extends StatefulWidget {
  final ApiClient apiClient;
  final TenantProfileModel tenant;
  final ValueChanged<TenantProfileModel> onTenantUpdated;

  const _EditTenantDialog({
    required this.apiClient,
    required this.tenant,
    required this.onTenantUpdated,
  });

  @override
  State<_EditTenantDialog> createState() => _EditTenantDialogState();
}

class _EditTenantDialogState extends State<_EditTenantDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _emailController;
  late String _selectedHex;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.tenant.displayName);
    _emailController = TextEditingController(text: widget.tenant.adminEmail);
    _selectedHex = widget.tenant.brandSeedColor.isNotEmpty
        ? widget.tenant.brandSeedColor
        : '#35A211';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSubmitting = true);

    try {
      final updated = await widget.apiClient.updateTenant(
        slug: widget.tenant.slug,
        displayName: _nameController.text.trim(),
        brandSeedColor: _selectedHex,
        adminEmail: _emailController.text.trim().toLowerCase(),
        activeChains: widget.tenant.activeChains,
      );
      if (mounted) {
        widget.onTenantUpdated(updated);
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        debugPrint('updateTenant failed: $e');
        showAdminNotice(context, 'تعذّر حفظ بيانات الشركة. أعد المحاولة.',
            error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final currentSeed =
        TenantBrandSeeds.parseHexColor(_selectedHex) ?? cs.primary;

    return _AdminDialogFrame(
      maxWidth: 580,
      formKey: _formKey,
      header: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10.0),
            decoration: BoxDecoration(
              color: currentSeed.withValues(alpha: 0.14),
              borderRadius: TashilRadius.mediumBorder,
            ),
            child: Icon(
              Icons.edit_note_rounded,
              color: currentSeed,
              size: 24.0,
            ),
          ),
          const SizedBox(width: TashilSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'تعديل بيانات الشركة (${widget.tenant.slug})',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'تحديث اسم الشركة والبريد الإداري والهوية اللونية',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: 'اسم المؤسسة / الشركة *',
              prefixIcon: Icon(Icons.business_rounded),
              border: OutlineInputBorder(),
            ),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'اسم الشركة مطلوب' : null,
          ),
          const SizedBox(height: 14),
          TextFormField(
            initialValue: widget.tenant.slug,
            enabled: false,
            decoration: const InputDecoration(
              labelText: 'معرف الرابط الفريد (Slug - ثابت)',
              prefixIcon: Icon(Icons.tag_rounded),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _emailController,
            decoration: const InputDecoration(
              labelText: 'البريد الإلكتروني لمسؤول الشركة *',
              prefixIcon: Icon(Icons.email_rounded),
              border: OutlineInputBorder(),
            ),
            validator: (v) => (v == null || !v.contains('@'))
                ? 'يرجى إدخال بريد إلكتروني صالح'
                : null,
          ),
          const SizedBox(height: TashilSpacing.lg),
          Text(
            'لون هوية الشركة',
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: TashilSpacing.sm),
          Wrap(
            spacing: TashilSpacing.sm,
            runSpacing: TashilSpacing.sm,
            children: _brandPresets.map((p) {
              final c = TenantBrandSeeds.parseHexColor(p.hex)!;
              final isSelected =
                  _selectedHex.toUpperCase() == p.hex.toUpperCase();
              return FilterChip(
                showCheckmark: false,
                label: Text(p.name),
                selected: isSelected,
                avatar: CircleAvatar(backgroundColor: c, radius: 8.0),
                onSelected: (val) {
                  if (val) setState(() => _selectedHex = p.hex);
                },
              );
            }).toList(),
          ),
          const SizedBox(height: TashilSpacing.lg),
          Container(
            padding: const EdgeInsets.all(TashilSpacing.md),
            decoration: BoxDecoration(
              color: cs.secondaryContainer.withValues(alpha: 0.35),
              borderRadius: TashilRadius.smallBorder,
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.storefront_rounded,
                  size: 18.0,
                  color: cs.primary,
                ),
                const SizedBox(width: TashilSpacing.sm),
                Expanded(
                  child: Text(
                    'تتم إدارة وإدخال سلاسل التجزئة بشكل مستقل من قِبل الشركة نفسها داخل صفحة رفع الملفات.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: TashilButtonGroup(
        items: [
          TashilButtonItem(
            label: _isSubmitting ? 'جارٍ الحفظ…' : 'حفظ التعديلات',
            icon: Icons.check_rounded,
            kind: TashilButtonKind.filled,
            onPressed: _isSubmitting ? null : _submit,
          ),
          TashilButtonItem(
            label: 'إلغاء',
            icon: Icons.close_rounded,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

/// TenantProvisionWizardDialog implements the company onboarding generator wizard.
class _TenantProvisionWizardDialog extends StatefulWidget {
  final ApiClient apiClient;
  final ValueChanged<TenantProfileModel> onTenantCreated;

  const _TenantProvisionWizardDialog({
    required this.apiClient,
    required this.onTenantCreated,
  });

  @override
  State<_TenantProvisionWizardDialog> createState() =>
      _TenantProvisionWizardDialogState();
}

class _TenantProvisionWizardDialogState
    extends State<_TenantProvisionWizardDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _slugController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  String _selectedHex = '#35A211';
  bool _isSubmitting = false;
  ProvisionTenantResultModel? _createdResult;

  @override
  void initState() {
    super.initState();
    _passwordController.text =
        'Tsh!${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}Pass#';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _slugController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _onNameChanged(String val) {
    if (_createdResult != null) return;
    String transliterated =
        val.trim().toLowerCase().replaceAll(RegExp(r'[\s_]+'), '-');
    transliterated = transliterated
        .replaceAll('شركة', '')
        .replaceAll(RegExp(r'[^a-zA-Z0-9\-]'), '')
        .replaceAll(RegExp(r'-+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    if (transliterated.isNotEmpty) {
      _slugController.text = transliterated;
    }
    setState(() {});
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSubmitting = true);

    try {
      final res = await widget.apiClient.provisionTenant(
        displayName: _nameController.text.trim(),
        slug: _slugController.text.trim().toLowerCase(),
        brandSeedColor: _selectedHex,
        adminEmail: _emailController.text.trim().toLowerCase(),
        adminPassword: _passwordController.text.trim(),
        activeChains: const [],
      );

      if (mounted) {
        setState(() {
          _createdResult = res;
          _isSubmitting = false;
        });
        widget.onTenantCreated(res.tenant);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        debugPrint('provisionTenant failed: $e');
        showAdminNotice(context, 'تعذّر إنشاء الشركة. أعد المحاولة.',
            error: true);
      }
    }
  }

  void _copy(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    showAdminNotice(context, 'تم نسخ $label');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final currentSeed =
        TenantBrandSeeds.parseHexColor(_selectedHex) ?? colorScheme.primary;

    return _createdResult != null
        ? _buildSuccessSummary(theme, colorScheme)
        : _buildWizardForm(theme, colorScheme, currentSeed);
  }

  Widget _buildWizardForm(
    ThemeData theme,
    ColorScheme colorScheme,
    Color currentSeed,
  ) {
    final cleanSlug = _slugController.text.trim().toLowerCase();
    final previewUrl =
        ApiClient.buildPortalUrl(cleanSlug.isNotEmpty ? cleanSlug : 'company');

    return _AdminDialogFrame(
      maxWidth: 600,
      formKey: _formKey,
      header: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10.0),
            decoration: BoxDecoration(
              color: currentSeed.withValues(alpha: 0.12),
              borderRadius: TashilRadius.mediumBorder,
            ),
            child: Icon(
              Icons.domain_add_rounded,
              color: currentSeed,
              size: 24.0,
            ),
          ),
          TashilGap.lg,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'معالج إضافة شركة جديدة وتوليد الرابط',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'إنشاء بوابة مستقلة وحساب مسؤول مؤمن بتشفير Bcrypt',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: 'اسم المؤسسة / الشركة *',
              hintText: 'مثال: شركة جهينة للصناعات الغذائية',
              prefixIcon: Icon(Icons.business_rounded),
              border: OutlineInputBorder(),
            ),
            onChanged: _onNameChanged,
            validator: (v) => (v == null || v.trim().isEmpty)
                ? 'يرجى إدخال اسم الشركة'
                : null,
          ),
          TashilGap.lg,
          TextFormField(
            controller: _slugController,
            decoration: const InputDecoration(
              labelText: 'معرف الرابط الفريد (Slug) *',
              hintText: 'juhayna',
              prefixIcon: Icon(Icons.alternate_email_rounded),
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'يرجى إدخال المعرف' : null,
          ),
          TashilGap.sm,
          Container(
            padding: const EdgeInsets.symmetric(
                horizontal: TashilSpacing.md, vertical: 8.0),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
              borderRadius: TashilRadius.smallBorder,
            ),
            child: Row(
              children: [
                Icon(Icons.link_rounded, size: 16.0, color: currentSeed),
                const SizedBox(width: TashilSpacing.sm),
                Expanded(
                  child: Text(
                    previewUrl,
                    textDirection: TextDirection.ltr,
                    style: TashilType.tabular(theme.textTheme.labelSmall!)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.copy_rounded, size: 16.0),
                  tooltip: 'نسخ رابط البوابة المولد',
                  onPressed: () => _copy(previewUrl, 'رابط البوابة المولد'),
                ),
              ],
            ),
          ),
          TashilGap.lg,
          Text(
            'لون هوية الشركة',
            style: theme.textTheme.labelMedium,
          ),
          TashilGap.sm,
          Wrap(
            spacing: TashilSpacing.sm,
            runSpacing: TashilSpacing.sm,
            children: _brandPresets.map((p) {
              final c = TenantBrandSeeds.parseHexColor(p.hex)!;
              final isSelected =
                  _selectedHex.toUpperCase() == p.hex.toUpperCase();
              return FilterChip(
                showCheckmark: false,
                label: Text(p.name),
                selected: isSelected,
                avatar: CircleAvatar(backgroundColor: c, radius: 8.0),
                onSelected: (val) {
                  if (val) setState(() => _selectedHex = p.hex);
                },
              );
            }).toList(),
          ),
          TashilGap.lg,
          Container(
            padding: const EdgeInsets.all(TashilSpacing.md),
            decoration: BoxDecoration(
              color: colorScheme.secondaryContainer.withValues(alpha: 0.35),
              borderRadius: TashilRadius.smallBorder,
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.storefront_rounded,
                  size: 18.0,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: TashilSpacing.sm),
                Expanded(
                  child: Text(
                    'يقوم مسؤول الشركة بإدخال وإدارة سلاسل التجزئة الخاصة بشركته مباشرة من داخل صفحة رفع الملفات.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
          TashilGap.lg,
          TextFormField(
            controller: _emailController,
            decoration: const InputDecoration(
              labelText: 'البريد الإلكتروني لمسؤول الشركة *',
              hintText: 'admin@company.com',
              prefixIcon: Icon(Icons.email_rounded),
              border: OutlineInputBorder(),
            ),
            validator: (v) => (v == null || !v.contains('@'))
                ? 'يرجى إدخال بريد إلكتروني صالح'
                : null,
          ),
          TashilGap.lg,
          TextFormField(
            controller: _passwordController,
            decoration: InputDecoration(
              labelText: 'كلمة المرور الأولية (توليد آلي مؤمن)',
              prefixIcon: const Icon(Icons.key_rounded),
              suffixIcon: IconButton(
                icon: const Icon(Icons.refresh_rounded),
                tooltip: 'توليد كلمة مرور جديدة',
                onPressed: () {
                  setState(() {
                    _passwordController.text =
                        'Tsh!${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}Pass#';
                  });
                },
              ),
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: TashilButtonGroup(
        items: [
          TashilButtonItem(
            label: _isSubmitting ? 'جارٍ الإنشاء…' : 'إنشاء البوابة',
            icon: Icons.check_circle_rounded,
            kind: TashilButtonKind.filled,
            onPressed: _isSubmitting ? null : _submit,
          ),
          TashilButtonItem(
            label: 'إلغاء',
            icon: Icons.close_rounded,
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }

  Widget _buildSuccessSummary(ThemeData theme, ColorScheme colorScheme) {
    final res = _createdResult!;
    final success = TashilSemanticColors.of(context).success;
    final portalUrl = ApiClient.buildPortalUrl(res.tenant.slug);

    return _AdminDialogFrame(
      maxWidth: 600,
      header: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10.0),
            decoration: BoxDecoration(
              color: success.container,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.verified_rounded, color: success.onContainer),
          ),
          TashilGap.hLg,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'تم تجهيز بوابة ${res.tenant.displayName} بنجاح!',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(
                  'انسخ بيانات الدخول أدناه وأرسلها إلى مسؤول الشركة.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CredentialField(
            label: 'رابط البوابة',
            value: portalUrl,
            onCopy: () => _copy(portalUrl, 'رابط البوابة'),
          ),
          TashilGap.lg,
          _CredentialField(
            label: 'البريد الإلكتروني',
            value: res.adminUser.email,
            onCopy: () => _copy(res.adminUser.email, 'البريد الإلكتروني'),
          ),
          TashilGap.lg,
          _CredentialField(
            key: const ValueKey('super_admin_temp_password'),
            label: 'كلمة المرور المؤقتة',
            value: res.temporaryPassword,
            secret: true,
            onCopy: () => _copy(res.temporaryPassword, 'كلمة المرور'),
          ),
          TashilGap.md,
          Text(
            'يُطلب من المسؤول تغيير كلمة المرور المؤقتة عند أول تسجيل دخول.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ],
      ),
      actions: TashilButtonGroup(
        items: [
          TashilButtonItem(
            label: 'تم',
            icon: Icons.done_all_rounded,
            kind: TashilButtonKind.filled,
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }
}

/// _AdminResetPasswordModal handles password resetting for existing companies.
class _AdminResetPasswordModal extends StatefulWidget {
  final ApiClient apiClient;
  final TenantProfileModel tenant;

  const _AdminResetPasswordModal({
    required this.apiClient,
    required this.tenant,
  });

  @override
  State<_AdminResetPasswordModal> createState() =>
      _AdminResetPasswordModalState();
}

class _AdminResetPasswordModalState extends State<_AdminResetPasswordModal> {
  String? _newPassword;
  bool _isLoading = false;

  Future<void> _performReset() async {
    setState(() => _isLoading = true);
    try {
      // Only a server-confirmed password is shown; failures surface the real reason (TDS-30).
      final pass = await widget.apiClient
          .adminResetTenantPassword(widget.tenant.tenantId);
      if (!mounted) return;
      setState(() {
        _newPassword = pass;
        _isLoading = false;
      });
      showAdminNotice(context, 'تم إعادة تعيين كلمة المرور بنجاح');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _newPassword = null;
        _isLoading = false;
      });
      showAdminNotice(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AlertDialog(
      shape:
          const RoundedRectangleBorder(borderRadius: TashilRadius.largeBorder),
      title: Row(
        children: [
          Icon(Icons.lock_reset_rounded, color: colorScheme.error),
          TashilGap.hLg,
          Expanded(
            child: Text(
              'إعادة تعيين كلمة المرور: ${widget.tenant.displayName}',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 450.0,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'سيتم توليد كلمة مرور جديدة صالحة للاستخدام فورًا لمسؤول الحساب '
              '(${_ltr(widget.tenant.adminEmail)}).',
              style: theme.textTheme.bodyMedium,
            ),
            if (_newPassword != null) ...[
              TashilGap.xl,
              _CredentialField(
                key: const ValueKey('super_admin_new_password'),
                label: 'كلمة المرور الجديدة:',
                value: _newPassword!,
                secret: true,
                onCopy: () {
                  Clipboard.setData(ClipboardData(text: _newPassword!));
                  showAdminNotice(context, 'تم نسخ كلمة المرور');
                },
              ),
            ],
          ],
        ),
      ),
      actions: [
        TashilButtonGroup(
          items: [
            if (_newPassword == null)
              TashilButtonItem(
                label: _isLoading ? 'جارٍ التوليد…' : 'توليد كلمة مرور',
                icon: Icons.key_rounded,
                kind: TashilButtonKind.filled,
                onPressed: _isLoading ? null : _performReset,
              ),
            TashilButtonItem(
              label: 'إغلاق',
              icon: Icons.close_rounded,
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      ],
    );
  }
}

/// Dialog shell for the company forms: the header and the actions stay
/// pinned while the body scrolls, so the confirm button is never cut off on
/// short windows.
class _AdminDialogFrame extends StatefulWidget {
  const _AdminDialogFrame({
    required this.header,
    required this.body,
    required this.actions,
    this.maxWidth = 600,
    this.formKey,
  });

  final Widget header;
  final Widget body;
  final Widget actions;
  final double maxWidth;
  final GlobalKey<FormState>? formKey;

  @override
  State<_AdminDialogFrame> createState() => _AdminDialogFrameState();
}

class _AdminDialogFrameState extends State<_AdminDialogFrame> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final height = MediaQuery.sizeOf(context).height;
    Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.header,
        TashilGap.lg,
        const Divider(height: 1),
        Flexible(
          child: Scrollbar(
            controller: _scroll,
            thumbVisibility: true,
            child: SingleChildScrollView(
              controller: _scroll,
              padding: const EdgeInsetsDirectional.only(
                top: TashilSpacing.lg,
                bottom: TashilSpacing.lg,
                end: TashilSpacing.md,
              ),
              child: widget.body,
            ),
          ),
        ),
        const Divider(height: 1),
        TashilGap.lg,
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: widget.actions,
        ),
      ],
    );
    if (widget.formKey != null) {
      content = Form(key: widget.formKey, child: content);
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        backgroundColor: cs.surface,
        shape: const RoundedRectangleBorder(
            borderRadius: TashilRadius.extraLargeBorder),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: widget.maxWidth,
            maxHeight: height * 0.88,
          ),
          child: Padding(padding: TashilInsets.allXxl, child: content),
        ),
      ),
    );
  }
}

/// A labelled credential (URL, e-mail, password) shown in a left-to-right
/// box so Latin values never reorder inside the Arabic layout.
class _CredentialField extends StatelessWidget {
  const _CredentialField({
    super.key,
    required this.label,
    required this.value,
    required this.onCopy,
    this.secret = false,
  });

  final String label;
  final String value;
  final VoidCallback onCopy;
  final bool secret;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style:
              theme.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
        TashilGap.xs,
        Container(
          padding: const EdgeInsetsDirectional.only(
            start: TashilSpacing.md,
            end: TashilSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest,
            borderRadius: TashilRadius.smallBorder,
            border: Border.all(color: cs.outlineVariant),
          ),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              children: [
                Expanded(
                  child: SelectableText(
                    value,
                    style: TashilType.tabular((secret
                            ? theme.textTheme.titleMedium
                            : theme.textTheme.bodyMedium)!)
                        .copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: secret ? 1.0 : null,
                      color: cs.onSurface,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.copy_rounded, size: 18.0),
                  tooltip: 'نسخ',
                  onPressed: onCopy,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
