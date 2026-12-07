import 'package:flutter/material.dart';

import '../../../../core/design/components/tashil_banner.dart';
import '../../../../core/design/components/tashil_status_tag.dart';
import 'sell_table_shared.dart';

/// Visible note when chains in view have no saved discount profile, so their
/// cost and margin use the default terms instead of the chain's own ones.
/// Renders nothing when every chain has a profile.
class ChainDefaultTermsNote extends StatelessWidget {
  const ChainDefaultTermsNote({
    super.key,
    required this.chains,
    this.singleChainView = false,
  });

  /// Chain keys from the backend's `chains_without_discount_profile`.
  final List<String> chains;

  /// True when the page shows one chain, so the note can say «السلسلة دي».
  final bool singleChainView;

  static const String whereToSave =
      'سجّلها من «السلاسل — الضريبة والخصومات» في كارتة الأصناف.';

  /// The note text for [chains] (empty when there is nothing to say).
  static String messageFor(
    List<String> chains, {
    bool singleChainView = false,
  }) {
    final names = <String>[];
    for (final c in chains) {
      final n = sellChainLabelAr(c);
      if (n.isNotEmpty && !names.contains(n)) names.add(n);
    }
    if (names.isEmpty) return '';
    if (singleChainView && names.length == 1) {
      return 'مفيش خصومات متسجلة للسلسلة دي—بنستخدم الافتراضي. $whereToSave';
    }
    if (names.length == 1) {
      return 'مفيش خصومات متسجلة لسلسلة ${names.first}—بنستخدم الافتراضي لتكلفتها. $whereToSave';
    }
    return 'مفيش خصومات متسجلة للسلاسل دي: ${names.join('، ')}—بنستخدم الافتراضي لتكلفتها. $whereToSave';
  }

  @override
  Widget build(BuildContext context) {
    final message = messageFor(chains, singleChainView: singleChainView);
    if (message.isEmpty) return const SizedBox.shrink();
    return TashilBanner(
      key: const ValueKey('chain_default_terms_note'),
      tone: TashilStatusTone.info,
      message: message,
    );
  }
}
