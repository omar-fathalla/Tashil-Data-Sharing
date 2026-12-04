import 'package:flutter/material.dart';

import '../../../../core/design/components/tashil_dialogs.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/utils/external_link.dart';

/// Support line shown on the login screens (kept from the previous design,
/// where it was printed under the button).
const String kSupportPhone = '01211857725';
const String kSupportTelUrl = 'tel:$kSupportPhone';
const String kSupportWhatsAppUrl = 'https://wa.me/201211857725';

/// Height of fields and the primary button on the login screens.
const double kAuthControlHeight = 56.0;

/// Filled, borderless, fully rounded field used by both login screens.
///
/// Fill is `surfaceContainerLow`; focus draws a 2dp `primary` ring and an
/// invalid field an `error` ring, so the error is not colour-only.
InputDecoration authInputDecoration(
  BuildContext context, {
  required String hintText,
  required IconData prefixIcon,
  Widget? suffixIcon,
}) {
  final scheme = Theme.of(context).colorScheme;
  const radius = BorderRadius.all(Radius.circular(TashilRadius.medium));
  OutlineInputBorder border(BorderSide side) =>
      OutlineInputBorder(borderRadius: radius, borderSide: side);
  return InputDecoration(
    filled: true,
    fillColor: scheme.surfaceContainerLow,
    contentPadding: const EdgeInsets.symmetric(
      horizontal: TashilSpacing.lg,
      vertical: TashilSpacing.lg,
    ),
    hintText: hintText,
    hintStyle: TextStyle(color: scheme.onSurfaceVariant),
    prefixIcon: Icon(prefixIcon, color: scheme.onSurfaceVariant, size: 22),
    suffixIcon: suffixIcon,
    border: border(BorderSide.none),
    enabledBorder: border(BorderSide.none),
    disabledBorder: border(BorderSide.none),
    focusedBorder: border(BorderSide(color: scheme.primary, width: 2)),
    errorBorder: border(BorderSide(color: scheme.error)),
    focusedErrorBorder: border(BorderSide(color: scheme.error, width: 2)),
  );
}

/// Bold label above a field.
class AuthFieldLabel extends StatelessWidget {
  const AuthFieldLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: TashilSpacing.sm),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurface,
        ),
      ),
    );
  }
}

/// Secondary-container pill above the heading.
class AuthSecurityChip extends StatelessWidget {
  const AuthSecurityChip({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: scheme.secondaryContainer,
          shape: const StadiumBorder(),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: TashilSpacing.md),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.verified_user_rounded,
                  size: 16,
                  color: scheme.onSecondaryContainer,
                ),
                const SizedBox(width: TashilSpacing.sm),
                Flexible(
                  child: Text(
                    label,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSecondaryContainer,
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
}

/// «تواصل مع الدعم» dialog: the support number, a tap-to-call link and a
/// WhatsApp link.
class AuthSupportDialog extends StatelessWidget {
  const AuthSupportDialog({
    super.key,
    required this.isArabic,
    this.openLink = openExternalLink,
  });

  final bool isArabic;

  /// Opens a `tel:` or `https:` URL. Replaced in tests.
  final bool Function(String url) openLink;

  static const Key callKey = ValueKey('auth_support_call');
  static const Key whatsAppKey = ValueKey('auth_support_whatsapp');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return TashilDialog(
      title: isArabic ? 'تواصل مع الدعم' : 'Contact support',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isArabic
                ? 'للمساعدة في تسجيل الدخول أو لطلب حساب جديد، تواصل على الرقم التالي:'
                : 'For help signing in or to request an account, contact the number below:',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: TashilSpacing.md),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: SelectableText(
                kSupportPhone,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.primary,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ),
          const SizedBox(height: TashilSpacing.lg),
          Wrap(
            spacing: TashilSpacing.sm,
            runSpacing: TashilSpacing.sm,
            children: [
              FilledButton.icon(
                key: callKey,
                onPressed: () => openLink(kSupportTelUrl),
                icon: const Icon(Icons.call_rounded),
                label: Text(isArabic ? 'اتصال' : 'Call'),
              ),
              OutlinedButton.icon(
                key: whatsAppKey,
                onPressed: () => openLink(kSupportWhatsAppUrl),
                icon: const Icon(Icons.chat_rounded),
                label: Text(isArabic ? 'واتساب' : 'WhatsApp'),
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(isArabic ? 'إغلاق' : 'Close'),
        ),
      ],
    );
  }
}

Future<void> showAuthSupportDialog(
  BuildContext context, {
  required bool isArabic,
}) {
  return showTashilDialog<void>(
    context: context,
    builder: (_) => AuthSupportDialog(isArabic: isArabic),
  );
}
