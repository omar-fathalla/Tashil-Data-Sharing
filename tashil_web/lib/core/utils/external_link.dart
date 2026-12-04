import 'external_link_stub.dart'
    if (dart.library.html) 'external_link_web.dart';

/// Opens [url] outside the app: `tel:` in the dialer, `https:` in a new tab.
///
/// Returns false where the platform cannot open links (the VM test host).
bool openExternalLink(String url) => openExternalLinkImpl(url);
