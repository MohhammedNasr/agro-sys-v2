import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/design.dart';
import 'core/help_links.dart';
import 'core/page_links.dart';
import 'core/help_url_strategy.dart'
    if (dart.library.js_interop) 'core/help_url_strategy_web.dart';
import 'core/tutorials.dart';
import 'core/workspace.dart';
import 'core/workspace_route.dart';
import 'features/shell.dart';
import 'features/catalog_entry.dart';
import 'features/sign_in.dart';
import 'l10n/l10n.dart';
import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;

export 'features/sign_in.dart' show SignInPage;

Future<void> main() async {
  configureHelpUrls();
  WidgetsFlutterBinding.ensureInitialized();
  await loadLanguage();
  await loadSystemArabicFont();
  LicenseRegistry.addLicense(() async* {
    for (final entry in const {
      bundledArabicFont: 'assets/fonts/noto-sans-arabic-ui/OFL.txt',
      bundledLatinFont: 'assets/fonts/dmsans-OFL.txt',
    }.entries) {
      yield LicenseEntryWithLineBreaks([
        entry.key,
      ], await rootBundle.loadString(entry.value));
    }
  });
  const url = String.fromEnvironment('SUPABASE_URL'),
      key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  SupabaseClient? client;
  if (url.isNotEmpty && key.isNotEmpty) {
    await Supabase.initialize(url: url, publishableKey: key);
    client = Supabase.instance.client;
  }
  runApp(AgronovaApp(client: client));
}

class AgronovaApp extends StatefulWidget {
  const AgronovaApp({super.key, this.client});
  final SupabaseClient? client;
  @override
  State<AgronovaApp> createState() => _AgronovaAppState();
}

class _AgronovaAppState extends State<AgronovaApp> {
  final parser = WorkspaceRouteParser();
  late final WorkspaceRouter router = WorkspaceRouter(
    (location, go) => widget.client == null
        ? Builder(
            builder: (context) => _MessageScreen(
              title: context.l10n.connectTitle,
              body: context.l10n.connectInstructions,
            ),
          )
        : _SessionGate(
            client: widget.client!,
            location: location,
            go: go,
            onWorkspaceReady: (ready) => router.setWorkspaceReady(ready),
          ),
    helpBuilder: (uri, query) => TutorialPage(
      initialQuery: query,
      initialCategory: HelpLinks.category(uri),
      onCategoryChanged: (name) => router.go(HelpLinks.route(name)),
    ),
  );
  @override
  void dispose() {
    router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: appLanguage,
    builder: (context, language, _) => MaterialApp.router(
      routeInformationParser: parser,
      routerDelegate: router,
      onGenerateTitle: (context) => context.l10n.appName,
      locale: Locale(language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: agronovaTheme(
        reduceMotion: MediaQuery.disableAnimationsOf(context),
      ),
      themeAnimationStyle: interactionMotion(context),
      debugShowCheckedModeBanner: false,
    ),
  );
}

class _SessionGate extends StatefulWidget {
  const _SessionGate({
    required this.client,
    required this.location,
    required this.go,
    required this.onWorkspaceReady,
  });
  final Uri location;
  final ValueChanged<Uri> go;
  final ValueChanged<bool> onWorkspaceReady;
  final SupabaseClient client;
  @override
  State<_SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<_SessionGate> {
  StreamSubscription<AuthState>? sub;
  String? userId;
  @override
  void initState() {
    super.initState();
    userId = widget.client.auth.currentUser?.id;
    sub = widget.client.auth.onAuthStateChange.listen(
      (event) {
        final next = event.session?.user.id;
        if (mounted && next != userId) {
          Navigator.of(context).popUntil((route) => route.isFirst);
          if (next == null || userId != null) {
            widget.onWorkspaceReady(false);
            widget.go(Uri(path: '/'));
          }
          setState(() => userId = next);
        }
      },
      onError: (Object e) {
        if (mounted) {
          showFeedback(context, context.l10n.sessionRefreshFailed, error: true);
        }
      },
    );
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => userId == null
      ? SignInPage(
          authenticate: (email, password) => widget.client.auth
              .signInWithPassword(email: email, password: password),
        )
      : _Authorized(
          key: ValueKey(userId),
          client: widget.client,
          location: widget.location,
          go: widget.go,
          onWorkspaceReady: widget.onWorkspaceReady,
        );
}

class _Authorized extends StatefulWidget {
  const _Authorized({
    super.key,
    required this.client,
    required this.location,
    required this.go,
    required this.onWorkspaceReady,
  });
  final Uri location;
  final ValueChanged<Uri> go;
  final ValueChanged<bool> onWorkspaceReady;
  final SupabaseClient client;
  @override
  State<_Authorized> createState() => _AuthorizedState();
}

class _AuthorizedState extends State<_Authorized> with WidgetsBindingObserver {
  late final WorkspaceController controller;
  Timer? timer;
  bool _foreground = true;
  bool _signingOut = false;
  @override
  void initState() {
    super.initState();
    controller = WorkspaceController(WorkspaceRepository(widget.client));
    unawaited(_openWorkspace());
    WidgetsBinding.instance.addObserver(this);
    timer = Timer.periodic(const Duration(seconds: 45), (_) {
      if (mounted && _foreground) {
        unawaited(controller.poll());
      }
    });
  }

  ContractAddress? get _address => ContractAddress.parse(widget.location);

  @override
  void didUpdateWidget(_Authorized old) {
    super.didUpdateWidget(old);
    final destination = _address?.company;
    if (destination != null &&
        ContractAddress.parse(old.location)?.company != destination &&
        (!controller.hasCompany || controller.company.id != destination)) {
      unawaited(controller.selectCompany(destination));
    }
  }

  Future<void> _openWorkspace() async {
    String? preferred;
    try {
      preferred = await SharedPreferencesAsync().getString(_companyPreference);
    } catch (_) {
      // The workspace remains usable when local storage is unavailable.
    }
    if (!mounted) return;
    await controller.openWorkspace(_address?.company ?? preferred);
    if (!mounted) return;
    controller.addListener(_rememberCompany);
    _rememberCompany();
  }

  bool _catalogActive = false;
  String? _rememberedCompany;
  String get _companyPreference =>
      'agronova.company.${widget.client.auth.currentUser?.id}';
  void _rememberCompany() {
    if (controller.hasCompany ||
        controller.loading ||
        controller.loadError != null) {
      _catalogActive = false;
    }
    widget.onWorkspaceReady(controller.hasCompany || _catalogActive);
    if (!controller.hasCompany || controller.company.id == _rememberedCompany) {
      return;
    }
    _rememberedCompany = controller.company.id;
    unawaited(
      SharedPreferencesAsync()
          .setString(_companyPreference, _rememberedCompany!)
          .catchError((Object _) {}),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasForeground = _foreground;
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && !wasForeground && !controller.loading) {
      if (controller.hasCompany) {
        unawaited(controller.poll());
      } else {
        unawaited(controller.initialize());
      }
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    controller.dispose();
    super.dispose();
  }

  Future<void> signOut() async {
    if (_signingOut) return;
    _signingOut = true;
    try {
      await widget.client.auth.signOut(scope: SignOutScope.local);
    } catch (e) {
      if (mounted) {
        showFeedback(context, context.errorText(e), error: true);
      }
    } finally {
      _signingOut = false;
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      if (controller.loading) {
        return Scaffold(
          body: Center(
            child: CircularProgressIndicator(
              semanticsLabel: context.l10n.loadingWorkspace,
            ),
          ),
        );
      }
      if (!controller.hasCompany) {
        final failed = controller.loadError != null;
        final fallback = _MessageScreen(
          title: failed
              ? context.l10n.workspaceUnavailable
              : context.l10n.waitingForAccess,
          body: failed
              ? context.errorText(controller.loadError!)
              : context.l10n.waitingHelp,
          actions: [
            FilledButton(
              onPressed: controller.initialize,
              child: Text(context.l10n.retry),
            ),
            TextButton(onPressed: signOut, child: Text(context.l10n.signOut)),
          ],
        );
        final userId = widget.client.auth.currentUser?.id;
        if (failed || userId == null) return fallback;
        return CatalogGate(
          onAccess: (active) {
            if (!mounted || controller.hasCompany) return;
            _catalogActive = active;
            widget.onWorkspaceReady(active);
          },
          location: widget.location,
          onNavigate: widget.go,
          userId: userId,
          fallback: fallback,
          signOut: signOut,
          request: (action, data) => widget.client.rpc<Map<String, dynamic>?>(
            'catalog_entry',
            params: {'p_action': action, 'p_data': data},
          ),
        );
      }
      final address = _address;
      final section = WorkspaceSection.parse(widget.location);
      final task = PageLinks.task(widget.location.path);
      final restricted =
          (task &&
              (!controller.canManage ||
                  (PageLinks.catalog(widget.location.path) &&
                      !controller.canAdmin))) ||
          (section != null &&
              section.relation != null &&
              !section.canOpen(controller));
      if (restricted ||
          (section == null &&
              widget.location.path.isNotEmpty &&
              (address == null || address.company != controller.company.id))) {
        return _MessageScreen(
          title: restricted
              ? bi('Access restricted', 'لا توجد صلاحية لعرض هذه الصفحة')
              : context.l10n.ctrUnavailable,
          body: task
              ? bi(
                  'This account does not have access to this page.',
                  'الحساب الحالي ليس له صلاحية لفتح هذه الصفحة.',
                )
              : restricted
              ? bi(
                  'Site records require a manager or company administrator.',
                  'يتطلب فتح سجلات الموقع صلاحية المدير أو مسؤول الشركة.',
                )
              : context.l10n.scopeUnavailable,
          actions: [
            FilledButton(
              onPressed: () => widget.go(Uri(path: '/')),
              child: Text(context.l10n.scopeCompany),
            ),
          ],
        );
      }
      return WorkspaceShell(
        address: address,
        location: widget.location,
        onNavigate: widget.go,
        key: ValueKey(controller.company.id),
        controller: controller,
        onSignOut: signOut,
      );
    },
  );
}

class _MessageScreen extends StatelessWidget {
  const _MessageScreen({
    required this.title,
    required this.body,
    this.actions = const [],
  });
  final String title, body;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 450),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Brand(),
                  ),
                  const SizedBox(height: 28),
                  Semantics(
                    header: true,
                    child: Text(title, style: theme.textTheme.headlineMedium),
                  ),
                  const SizedBox(height: 12),
                  Text(body, style: theme.textTheme.bodyLarge),
                  if (actions.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    ActionFooter(actions: actions),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
