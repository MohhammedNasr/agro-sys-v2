// Separate entry point for the loopback-only synthetic demonstration.
// Does not initialize Supabase, use application credentials or accept a URL.
import 'package:agronova/core/design.dart';
import 'package:agronova/features/projects.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestClient;

void main() {
  if (Uri.base.origin != 'http://127.0.0.1:55564' &&
      Uri.base.origin != 'http://127.0.0.1:55565' &&
      Uri.base.origin != 'http://127.0.0.1:55566') {
    return;
  }
  final db = PostgrestClient('${Uri.base.origin}/rest/v1');
  final showProjects = ValueNotifier(true);
  runApp(
    ValueListenableBuilder<String>(
      valueListenable: appLanguage,
      builder: (context, language, _) => MaterialApp(
        title: 'AgroNova • Projects sandbox',
        debugShowCheckedModeBanner: false,
        theme: agronovaTheme(reduceMotion: true, finance: true),
        locale: Locale(language),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          appBar: AppBar(
            title: Text(
              bi(
                'AgroNova  ·  Test data only',
                'أجرونوفا  ·  بيانات تجريبية فقط',
              ),
              maxLines: 2,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            actions: const [LanguageButton(), SizedBox(width: 16)],
          ),
          body: ValueListenableBuilder<bool>(
            valueListenable: showProjects,
            builder: (context, open, _) => open
                ? ProjectsPage(
                    company: 'AgroNova',
                    admin: true,
                    onClose: () => showProjects.value = false,
                    request: (action, data) => db.rpc(
                      action.startsWith('ppm_')
                          ? 'projects_ppm'
                          : action.startsWith('pf_')
                          ? 'projects_finance'
                          : 'projects_workspace',
                      params: {'p_action': action, 'p_data': data},
                    ),
                  )
                : Center(
                    child: FilledButton.icon(
                      onPressed: () => showProjects.value = true,
                      icon: const Icon(Icons.account_tree_outlined),
                      label: Text(bi('Open projects', 'فتح المشاريع')),
                    ),
                  ),
          ),
        ),
      ),
    ),
  );
}
