import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../../core/config/app_version.dart';
import '../../../../core/design/components/tashil_card.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/network/api_endpoints.dart';
import '../../../../core/network/backend_http.dart';

/// Release name of the current web build.
const String kReleaseName = 'ميكول';

/// Super Admin "System version" card: release, web version and the live
/// backend version/commit/revision fetched from GET /api/v1/version.
class SystemVersionCard extends StatefulWidget {
  const SystemVersionCard({super.key, this.fetch});

  /// Optional override for tests.
  final Future<Map<String, dynamic>> Function()? fetch;

  @override
  State<SystemVersionCard> createState() => _SystemVersionCardState();
}

class _SystemVersionCardState extends State<SystemVersionCard> {
  Map<String, dynamic>? _backend;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<Map<String, dynamic>> _defaultFetch() async {
    final resp = await BackendHttp.get(
            Uri.parse('${ApiEndpoints.baseUrl}/api/v1/version'))
        .timeout(const Duration(seconds: 6));
    if (resp.statusCode != 200) throw Exception('status ${resp.statusCode}');
    return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
  }

  Future<void> _load() async {
    try {
      final data = await (widget.fetch ?? _defaultFetch)();
      if (mounted) setState(() => _backend = data);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    String b(String k) =>
        _backend?[k]?.toString() ?? (_failed ? 'غير متاح' : '…');
    // (label, value, technical) — technical values (versions, hashes) are
    // Latin and read left-to-right inside the Arabic card.
    final rows = <(String, String, bool)>[
      ('اسم الإصدار', _backend?['release']?.toString() ?? kReleaseName, false),
      ('إصدار الواجهة', AppVersion.label, true),
      ('إصدار الخادم', b('backend_version'), _backend != null),
      ('مراجعة الخادم', b('revision'), _backend != null),
      ('نسخة كود الخادم', b('git_commit'), _backend != null),
    ];
    return TashilCard(
      key: const ValueKey('system-version-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.info_rounded, color: cs.primary),
            TashilGap.hSm,
            Text('إصدار النظام',
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
          ]),
          TashilGap.md,
          Wrap(
            spacing: TashilSpacing.xl,
            runSpacing: TashilSpacing.sm,
            children: [
              for (final (label, value, technical) in rows)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label,
                        style: theme.textTheme.labelSmall
                            ?.copyWith(color: cs.onSurfaceVariant)),
                    SelectableText(value,
                        textDirection: technical ? TextDirection.ltr : null,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w500)),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}
