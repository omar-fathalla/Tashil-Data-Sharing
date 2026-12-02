import 'package:flutter/material.dart';
import '../../../../core/layout/m3_content_boundary.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/theme/m3_spacing.dart';
import '../../../../core/widgets/m3_button.dart';
import '../../../oos_chat/data/oos_chat_repository.dart';
import '../../../oos_chat/presentation/oos_chat_workspace.dart';

/// OOS Monitor page: the page header and the Arabic data chat
/// ([OosChatWorkspace]) only.
class OOSDashboardScreen extends StatefulWidget {
  final ApiClient apiClient;

  /// Replaces the HTTP chat repository built from [apiClient].
  @visibleForTesting
  final OosChatRepository? chatRepository;

  const OOSDashboardScreen({
    super.key,
    required this.apiClient,
    this.chatRepository,
  });

  @override
  State<OOSDashboardScreen> createState() => _OOSDashboardScreenState();
}

class _OOSDashboardScreenState extends State<OOSDashboardScreen> {
  late OosChatRepository _chatRepository = _buildRepository();

  OosChatRepository _buildRepository() =>
      widget.chatRepository ?? HttpOosChatRepository(widget.apiClient);

  @override
  void didUpdateWidget(covariant OOSDashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.apiClient != widget.apiClient ||
        oldWidget.chatRepository != widget.chatRepository) {
      _chatRepository = _buildRepository();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCompact = MediaQuery.sizeOf(context).width < 768.0;

    return SingleChildScrollView(
      padding: isCompact ? M3Spacing.pSm : M3Spacing.pMd,
      child: M3ContentBoundary(
        maxWidth: 1440.0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const M3PageHeader(
              titleEn: 'OOS Monitor',
              subtitleAr: 'مراقب النواقص',
              description:
                  'اسأل بياناتك بالعربي واحصل على تقارير مبنية على بيانات النظام',
            ),
            M3Spacing.gapMD,
            // The chat controller is created once per workspace state, so a
            // new ApiClient needs a fresh workspace.
            OosChatWorkspace(
              key: ObjectKey(_chatRepository),
              repository: _chatRepository,
            ),
          ],
        ),
      ),
    );
  }
}
