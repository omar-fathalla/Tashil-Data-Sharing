import 'package:flutter/material.dart';

import '../../utils/currency_formatter.dart';
import '../typography.dart';

enum TashilMoneyStyle { exact, compact }

/// An amount in EGP with equal-width digits, on one line, with the minus sign
/// kept on the left of the digits in RTL (guide `MoneyText`).
///
/// [amount] is in pounds. Use [TashilMoneyText.fromPiastres] when the value
/// comes from the API in piastres, which avoids floating point drift in
/// totals. [negativeIsError] tints a negative amount with the error colour;
/// the minus sign still carries the meaning.
class TashilMoneyText extends StatelessWidget {
  const TashilMoneyText(
    this.amount, {
    super.key,
    this.display = TashilMoneyStyle.exact,
    this.showDecimals = false,
    this.style,
    this.textAlign,
    this.negativeIsError = false,
    this.maxWidth,
    this.semanticsLabel,
  });

  factory TashilMoneyText.fromPiastres(
    int piastres, {
    Key? key,
    TashilMoneyStyle display = TashilMoneyStyle.exact,
    bool showDecimals = true,
    TextStyle? style,
    TextAlign? textAlign,
    bool negativeIsError = false,
    double? maxWidth,
    String? semanticsLabel,
  }) =>
      TashilMoneyText(
        piastres / 100,
        key: key,
        display: display,
        showDecimals: showDecimals,
        style: style,
        textAlign: textAlign,
        negativeIsError: negativeIsError,
        maxWidth: maxWidth,
        semanticsLabel: semanticsLabel,
      );

  final double amount;
  final TashilMoneyStyle display;
  final bool showDecimals;
  final TextStyle? style;
  final TextAlign? textAlign;
  final bool negativeIsError;
  final double? maxWidth;
  final String? semanticsLabel;

  /// Text for [amount], also used by tests.
  static String format(
    double amount, {
    TashilMoneyStyle display = TashilMoneyStyle.exact,
    bool showDecimals = false,
  }) =>
      display == TashilMoneyStyle.compact
          ? CurrencyFormatter.formatCompactEGP(amount)
          : CurrencyFormatter.formatEGP(amount, showDecimals: showDecimals);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    var textStyle = TashilType.tabular(
        style ?? DefaultTextStyle.of(context).style.merge(null));
    if (negativeIsError && amount < 0) {
      textStyle = textStyle.copyWith(color: theme.colorScheme.error);
    }
    final text = format(amount, display: display, showDecimals: showDecimals);
    return Semantics(
      label: semanticsLabel,
      excludeSemantics: semanticsLabel != null,
      child: _MoneyLine(
        text: text,
        style: textStyle,
        textAlign: textAlign,
        maxWidth: maxWidth,
      ),
    );
  }
}

class _MoneyLine extends StatelessWidget {
  const _MoneyLine({
    required this.text,
    required this.style,
    this.textAlign,
    this.maxWidth,
  });

  final String text;
  final TextStyle style;
  final TextAlign? textAlign;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final line = Text(
      text,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.clip,
      textAlign: textAlign,
      style: style,
    );
    final cap = maxWidth;
    return cap == null
        ? line
        : ConstrainedBox(
            constraints: BoxConstraints(maxWidth: cap), child: line);
  }
}
