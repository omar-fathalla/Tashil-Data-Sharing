/// Egyptian-Arabic display name for a chain code or name (Sell-In pages).
/// Unknown chains keep their own name.
String sellInChainLabelAr(String chain) {
  final c = chain.toLowerCase();
  if (c.contains('beet') || chain.contains('بيت الجملة')) return 'بيت الجملة';
  if (c.contains('fathalla') || chain.contains('فتح الله')) return 'فتح الله';
  if (c.contains('gomla') || chain.contains('جملة')) return 'جملة ماركت';
  if (c.contains('carrefour') || chain.contains('كارفور')) return 'كارفور';
  if (c.contains('spinneys') || chain.contains('سبينيس')) return 'سبينيس';
  if (c.contains('seoudi') || chain.contains('سعودي')) return 'سعودي';
  if (c.contains('kazyon') || chain.contains('كازيون')) return 'كازيون';
  if (c.contains('metro') || chain.contains('مترو')) return 'مترو';
  if (c.contains('zahran') || chain.contains('زهران')) return 'زهران';
  if (c.contains('wakala') ||
      c.contains('chain-1080314') ||
      chain.contains('الوكالة')) {
    return 'الوكالة';
  }
  return chain;
}
