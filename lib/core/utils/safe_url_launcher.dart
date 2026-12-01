import 'package:url_launcher/url_launcher.dart';

/// Parses [rawUrl] and returns a `Uri` ONLY when its scheme is `https` and a
/// non-empty host is present, blocking `http:`, `file:`, `javascript:`,
/// `intent:`, and arbitrary custom schemes.
Uri? parseSafeHttpsUri(String? rawUrl) {
  if (rawUrl == null) return null;
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return null;
  if (uri.scheme.toLowerCase() != 'https' || uri.host.isEmpty) {
    return null;
  }
  return uri;
}

/// Launches [rawUrl] externally ONLY if it passes [parseSafeHttpsUri].
Future<bool> launchSafeHttpsUrl(String? rawUrl) async {
  final uri = parseSafeHttpsUri(rawUrl);
  if (uri == null) return false;
  return launchUrl(uri, mode: LaunchMode.externalApplication);
}
