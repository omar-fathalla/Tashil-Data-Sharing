import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/cpfr_replenishment/domain/cpfr_models.dart';
import 'package:tashil_web/features/sell_out_analytics/presentation/widgets/chain_default_terms_note.dart';

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: child)),
    ));

void main() {
  test('one selected chain without saved terms: «السلسلة دي» copy', () {
    final m = ChainDefaultTermsNote.messageFor(const ['gomla'], singleChainView: true);
    expect(m, startsWith('مفيش خصومات متسجلة للسلسلة دي—بنستخدم الافتراضي'));
    expect(m, contains('«السلاسل — الضريبة والخصومات»'));
  });

  test('all-chains view names only the chains without saved terms, in Arabic, once each', () {
    final m = ChainDefaultTermsNote.messageFor(const ['gomla', 'carrefour', 'gomla']);
    expect(m, contains('جملة ماركت'));
    expect(m, contains('كارفور'));
    expect('جملة ماركت'.allMatches(m).length, 1);
    expect(m, isNot(contains('gomla')));
    expect(m, contains('بنستخدم الافتراضي'));
  });

  test('no chain without saved terms: no message', () {
    expect(ChainDefaultTermsNote.messageFor(const []), isEmpty);
    expect(ChainDefaultTermsNote.messageFor(const ['', '  ']), isEmpty);
  });

  testWidgets('renders an info banner only when a chain uses the defaults', (tester) async {
    await _pump(tester, const ChainDefaultTermsNote(chains: []));
    expect(find.byKey(const ValueKey('chain_default_terms_note')), findsNothing);

    await _pump(tester, const ChainDefaultTermsNote(chains: ['gomla'], singleChainView: true));
    expect(find.byKey(const ValueKey('chain_default_terms_note')), findsOneWidget);
    expect(find.textContaining('مفيش خصومات متسجلة للسلسلة دي—بنستخدم الافتراضي'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('records, pricing and CPFR payloads parse chains_without_discount_profile', () {
    final json = <String, dynamic>{
      'chains_without_discount_profile': ['gomla', '', 'kazyon'],
    };
    expect(parseChainsWithoutDiscountProfile(json), ['gomla', 'kazyon']);
    expect(SellOutRecordsSummaryModel.fromJson(json).chainsWithoutDiscountProfile, ['gomla', 'kazyon']);
    expect(CPFRDashboardModel.fromJson(json).chainsWithoutDiscountProfile, ['gomla', 'kazyon']);
    expect(SellOutRecordsSummaryModel.fromJson(const {}).chainsWithoutDiscountProfile, isEmpty);
    expect(CPFRDashboardModel.fromJson(const {}).chainsWithoutDiscountProfile, isEmpty);
  });
}
