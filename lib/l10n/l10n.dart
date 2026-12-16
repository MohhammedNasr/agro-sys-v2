import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_localizations.dart';
export 'app_localizations.dart';

extension WorkspaceLocalization on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);

  String errorText(Object error) {
    final t = l10n;
    if (error is AuthException) {
      return switch (error.code) {
        'invalid_credentials' || 'user_not_found' => t.badCredentials,
        'email_not_confirmed' => t.emailUnconfirmed,
        'over_request_rate_limit' ||
        'over_email_send_rate_limit' => t.rateLimit,
        'refresh_token_not_found' ||
        'session_not_found' ||
        'session_expired' => t.authExpired,
        _ => t.networkFailure,
      };
    }
    if (error is PostgrestException) {
      return switch (error.code) {
        '42501' => t.forbidden,
        '23505' => t.duplicate,
        'P0001' || '40001' => t.conflict,
        '23514' when error.message.contains('active linked administrator') =>
          t.lastAdmin,
        '22023' || '23514' || '23502' || '22007' => t.invalidValues,
        'PGRST301' || 'PGRST303' => t.authExpired,
        _ => t.networkFailure,
      };
    }
    return t.networkFailure;
  }
}
