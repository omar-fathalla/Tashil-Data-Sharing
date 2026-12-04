// ignore_for_file: avoid_web_libraries_in_flutter

import 'dart:html' as html;

bool openExternalLinkImpl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return false;
  if (uri.scheme == 'tel') {
    html.window.location.href = url;
  } else {
    html.window.open(url, '_blank');
  }
  return true;
}
