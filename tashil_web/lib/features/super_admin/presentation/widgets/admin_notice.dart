import 'package:flutter/material.dart';

import '../../../../core/design/tokens.dart';
import '../../../../core/testing/test_semantics.dart';

/// Floating confirmation / error message for the admin portal (theme snack
/// bar on inverseSurface; the state is carried by the icon).
void showAdminNotice(BuildContext context, String message,
    {bool error = false}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final cs = Theme.of(context).colorScheme;
  messenger.showSnackBar(
    SnackBar(
      content: TestSemantics(
        identifier: error ? TestIds.snackbarError : TestIds.snackbarSuccess,
        label: message,
        container: true,
        child: Row(
          children: [
            Icon(
              error ? Icons.error_rounded : Icons.check_circle_rounded,
              color: error ? cs.errorContainer : cs.inversePrimary,
              size: TashilSizes.icon,
            ),
            TashilGap.hSm,
            Expanded(
              child: Text(
                message,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: cs.onInverseSurface),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
