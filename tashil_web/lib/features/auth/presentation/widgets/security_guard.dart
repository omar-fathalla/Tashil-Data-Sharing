import 'package:flutter/material.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/widgets/m3_button.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/design/components/tashil_card.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';

/// TenantSecurityGuard enforces strict Zero Cross-Tenant Leakage.
/// If an authenticated user from 'adeco' attempts to access 'unilever' data,
/// access is blocked with a security audit notice.
class TenantSecurityGuard extends StatelessWidget {
  final ApiClient apiClient;
  final String activePortalSlug;
  final Widget child;
  final ValueChanged<String> onRedirectToAuthorizedPortal;

  const TenantSecurityGuard({
    super.key,
    required this.apiClient,
    required this.activePortalSlug,
    required this.child,
    required this.onRedirectToAuthorizedPortal,
  });

  @override
  Widget build(BuildContext context) {
    final user = apiClient.currentUser;

    // If no authenticated user yet, allow initial preview
    if (user == null) {
      return child;
    }

    // Super Admin has global platform visibility
    if (user.isSuperAdmin) {
      return child;
    }

    final userTenant = user.tenantId.toLowerCase().replaceAll('tenant-', '');
    final portalTenant =
        activePortalSlug.toLowerCase().replaceAll('tenant-', '');

    // Strict RLS Check
    if (userTenant != portalTenant) {
      final theme = Theme.of(context);
      final colorScheme = theme.colorScheme;

      return Scaffold(
        backgroundColor: colorScheme.surface,
        body: Center(
          child: Padding(
            padding: TashilInsets.allXxl,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500.0),
              child: TashilCard.outlined(
                padding: const EdgeInsets.all(TashilSpacing.xxl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(TashilSpacing.lg),
                      decoration: BoxDecoration(
                        color: colorScheme.errorContainer,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.gpp_bad_rounded,
                        size: 48.0,
                        color: colorScheme.error,
                      ),
                    ),
                    TashilGap.lg,
                    const TashilStatusTag(
                      label: 'حاجز أمني (RLS)',
                      tone: TashilStatusTone.error,
                    ),
                    TashilGap.xl,
                    Text(
                      'حاجز أمني صارم (RLS Breach Detected)',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: colorScheme.error,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    TashilGap.lg,
                    Text(
                      'أنت مسجل حالياً كمسؤول بشركة ($userTenant) ولا تملك صلاحية الوصول إلى بوابة شركة ($portalTenant).',
                      style: theme.textTheme.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                    TashilGap.lg,
                    Text(
                      'لحماية خصوصية شركاء التجزئة وسرية بيانات المبيعات، يتم حظر هذا الطلب فوراً وفق معايير الأمان المعتمدة.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    TashilGap.xxl,
                    M3Button.primary(
                      label: 'العودة إلى بوابة شركتك ($userTenant)',
                      icon: Icons.security_rounded,
                      onPressed: () => onRedirectToAuthorizedPortal(userTenant),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return child;
  }
}
