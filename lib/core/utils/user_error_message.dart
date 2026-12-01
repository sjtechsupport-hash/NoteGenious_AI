import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const String defaultFriendlyError = 'Something went wrong. Please try again.';

/// Returns true when the error represents an intentional user cancellation
/// (e.g., closing the Google account picker or Google Play purchase sheet).
bool isUserCancelledError(Object error) {
  if (error is GoogleSignInException &&
      error.code == GoogleSignInExceptionCode.canceled) {
    return true;
  }
  final lower = error.toString().toLowerCase();
  return lower.contains('googleSignInExceptionCode.canceled'.toLowerCase()) ||
      lower.contains('sign_in_canceled') ||
      lower.contains('purchasecancellederror') ||
      lower.contains('purchase_cancelled') ||
      lower.contains('user cancelled') ||
      lower.contains('user canceled');
}

/// Returns `null` when the user cancelled an interactive flow, or a clean
/// 1-line user-facing error message otherwise.
String? friendlyErrorMessageOrNull(
  Object error, {
  String fallback = defaultFriendlyError,
}) {
  if (isUserCancelledError(error)) return null;
  return friendlyErrorMessage(error, fallback: fallback);
}

/// Maps any technical exception to a short, calm, 1-line user-facing message
/// without leaking class names, HTTP codes, or stack traces.
String friendlyErrorMessage(
  Object error, {
  String fallback = defaultFriendlyError,
}) {
  if (kDebugMode) {
    debugPrint('[UserError] $error');
  }

  if (isUserCancelledError(error)) {
    return 'Action was cancelled.';
  }

  if (error is GoogleSignInException) {
    return "Sign-in couldn't be completed. Please try again.";
  }

  if (error is SocketException ||
      error is HandshakeException ||
      error is TimeoutException) {
    return 'No internet connection. Please check your network and try again.';
  }

  final lower = error.toString().toLowerCase();

  if (lower.contains('failed host lookup') ||
      lower.contains('socketexception') ||
      lower.contains('clientexception') ||
      lower.contains('connection refused') ||
      lower.contains('connection reset') ||
      lower.contains('timed out') ||
      lower.contains('network is unreachable') ||
      lower.contains('no internet')) {
    return 'No internet connection. Please check your network and try again.';
  }

  if (error is AuthException ||
      lower.contains('authexception') ||
      lower.contains('invalid login credentials')) {
    return "Sign-in couldn't be completed. Please try again.";
  }

  if (lower.contains('quota_exceeded') ||
      lower.contains('credits exhausted') ||
      lower.contains("used all your")) {
    return "You've used all your credits. Upgrade to Pro to continue.";
  }

  if (lower.contains('pro_required') ||
      lower.contains('pro required')) {
    return 'NoteGenius Pro required for this feature.';
  }

  if (lower.contains('translation_limit_reached')) {
    return 'Free plan allows up to 3 languages per note. Upgrade to Pro for unlimited translations.';
  }

  if (lower.contains('rate_limited') ||
      lower.contains('rate limit') ||
      lower.contains('too many requests') ||
      lower.contains('429')) {
    return "You're moving fast! Please wait a few seconds and try again.";
  }

  if (lower.contains('retry_after') || lower.contains('server is busy')) {
    return 'Server is busy. Please try again in a moment.';
  }

  return fallback;
}
