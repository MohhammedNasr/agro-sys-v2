import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'legacy_en.dart';

final appLanguage = ValueNotifier<String>('ar');
T uiOpt<T extends String?>(T text) => text == null ? text : ui(text) as T;
String bi(String english, String arabic) =>
    appLanguage.value == 'en' ? english : arabic;
String ui(String text) {
  if (appLanguage.value != 'en' || !text.contains(RegExp('[ء-ي]'))) return text;
  final exact = englishLabels[text.trim()];
  if (exact != null) return text.replaceFirst(text.trim(), exact);
  return text.replaceAllMapped(RegExp(r'[ء-يً-ْ٠-٩]+(?:[ ،]+[ء-يً-ْ٠-٩]+)*'), (
    m,
  ) {
    final s = m[0]!;
    return englishLabels[s] ??
        englishLabels['$s.']?.replaceFirst(RegExp(r'\.$'), '') ??
        s;
  });
}

Future<void> loadLanguage() async {
  try {
    if (await SharedPreferencesAsync().getString('appLanguage') == 'en')
      appLanguage.value = 'en';
  } catch (_) {
    /* Use Arabic if device storage is unavailable. */
  }
}

class LanguageButton extends StatelessWidget {
  const LanguageButton({
    super.key,
    this.compact = false,
    this.separateLabel = false,
  });
  final bool compact, separateLabel;
  @override
  Widget build(BuildContext context) {
    final english = Localizations.localeOf(context).languageCode == 'en';
    final label = english ? 'العربية' : 'English';
    Future<void> changeLanguage() async {
      appLanguage.value = english ? 'ar' : 'en';
      try {
        await SharedPreferencesAsync().setString(
          'appLanguage',
          appLanguage.value,
        );
      } catch (_) {
        /* Still switch this session. */
      }
    }

    if (separateLabel) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton.outlined(
            tooltip: label,
            onPressed: changeLanguage,
            icon: const Icon(Icons.language),
          ),
          const SizedBox(width: 4),
          OutlinedButton(
            key: const ValueKey('switch-language'),
            style: compact
                ? OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  )
                : null,
            onPressed: changeLanguage,
            child: Text(
              label,
              textDirection: english ? TextDirection.rtl : TextDirection.ltr,
            ),
          ),
        ],
      );
    }
    if (compact) {
      return IconButton.outlined(
        tooltip: label,
        onPressed: changeLanguage,
        icon: const Icon(Icons.language),
      );
    }
    return OutlinedButton.icon(
      icon: const Icon(Icons.language),
      label: Text(label),
      onPressed: changeLanguage,
    );
  }
}
