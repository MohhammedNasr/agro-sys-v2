import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/design.dart';
import 'core/workspace.dart';
import 'core/workspace_route.dart';
import 'features/shell.dart';
import 'l10n/l10n.dart';
import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;

Future<void> main() async {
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
  late final router = WorkspaceRouter(
    (location, go) => widget.client == null
        ? Builder(
            builder: (context) => _MessageScreen(
              title: context.l10n.connectTitle,
              body: context.l10n.connectInstructions,
            ),
          )
        : _SessionGate(client: widget.client!, location: location, go: go),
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
  });
  final Uri location;
  final ValueChanged<Uri> go;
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
          if (next == null || userId != null) widget.go(Uri(path: '/'));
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
        );
}

class _Authorized extends StatefulWidget {
  const _Authorized({
    super.key,
    required this.client,
    required this.location,
    required this.go,
  });
  final Uri location;
  final ValueChanged<Uri> go;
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

  String? _rememberedCompany;
  String get _companyPreference =>
      'agronova.company.${widget.client.auth.currentUser?.id}';
  void _rememberCompany() {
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
        return _MessageScreen(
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
      }
      final address = _address;
      final section = WorkspaceSection.parse(widget.location);
      final restricted =
          section != null &&
          (section.relation != null ||
              section == WorkspaceSection.maintenance) &&
          !section.canOpen(controller);
      if (restricted ||
          (section == null &&
              widget.location.path.isNotEmpty &&
              (address == null || address.company != controller.company.id))) {
        return _MessageScreen(
          title: restricted
              ? bi('Access restricted', 'لا توجد صلاحية لعرض هذه الصفحة')
              : context.l10n.ctrUnavailable,
          body: section == WorkspaceSection.maintenance
              ? bi(
                  'Only company administrators can open Setup and Maintenance.',
                  'يقتصر الوصول إلى الإعداد والصيانة على مسؤولي الشركة.',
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

class SignInPage extends StatefulWidget {
  const SignInPage({super.key, required this.authenticate});
  final Future<void> Function(String email, String password) authenticate;
  @override
  State<SignInPage> createState() => _SignInState();
}

class _SignInState extends State<SignInPage> {
  final email = TextEditingController(),
      password = TextEditingController(),
      form = GlobalKey<FormState>();
  bool busy = false, visible = false;
  String? error;
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.authenticate(email.text.trim(), password.text);
      TextInput.finishAutofillContext();
    } catch (e) {
      if (mounted) setState(() => error = context.errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 390),
              child: AutofillGroup(
                child: Form(
                  key: form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Brand(),
                      ),
                      const Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: LanguageButton(),
                      ),
                      const SizedBox(height: 16),
                      Semantics(
                        header: true,
                        child: Text(
                          t.signinTitle,
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                      ),
                      const SizedBox(height: 20),
                      TextFormField(
                        key: const Key('login-email'),
                        controller: email,
                        keyboardType: TextInputType.emailAddress,
                        textDirection: TextDirection.ltr,
                        autocorrect: false,
                        enableSuggestions: false,
                        autofillHints: const [AutofillHints.username],
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: t.workEmail,
                          floatingLabelBehavior: FloatingLabelBehavior.always,
                        ),
                        validator: (s) => s == null || !s.trim().contains('@')
                            ? t.invalidEmail
                            : null,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        key: const Key('login-password'),
                        controller: password,
                        autofillHints: const [AutofillHints.password],
                        textDirection: TextDirection.ltr,
                        autocorrect: false,
                        enableSuggestions: false,
                        obscureText: !visible,
                        onFieldSubmitted: (_) => submit(),
                        decoration: InputDecoration(
                          labelText: t.password,
                          floatingLabelBehavior: FloatingLabelBehavior.always,
                          suffixIcon: IconButton(
                            tooltip: visible ? t.hidePassword : t.showPassword,
                            icon: Icon(
                              visible
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                            ),
                            onPressed: () => setState(() => visible = !visible),
                          ),
                        ),
                        validator: (s) =>
                            s == null || s.isEmpty ? t.passwordRequired : null,
                      ),
                      if (error != null) ...[
                        const SizedBox(height: 12),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      FilledButton(
                        key: const Key('login-submit'),
                        onPressed: busy ? null : submit,
                        child: Text(busy ? t.signingIn : t.signinAction),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
