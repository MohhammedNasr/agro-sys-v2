import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/design.dart';
import '../core/password_field.dart';
import '../l10n/l10n.dart';

class SignInPage extends StatefulWidget {
  const SignInPage({super.key, required this.authenticate});
  final Future<void> Function(String email, String password) authenticate;
  @override
  State<SignInPage> createState() => _SignInState();
}

class _SignInState extends State<SignInPage> {
  final email = TextEditingController();
  final password = TextEditingController();
  final form = GlobalKey<FormState>();
  bool busy = false;
  Object? error;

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
      if (mounted) setState(() => error = e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, bounds) {
          final wide = bounds.maxWidth >= 900;
          final inset = bounds.maxWidth < 360 ? 18.0 : 24.0;
          // Keep the form mounted through resizes, language changes and
          // keyboard insets. On short screens the entire form scrolls.
          return Row(
            textDirection: TextDirection.ltr,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (wide)
                const Expanded(
                  flex: 53,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20, 20, 0, 20),
                    child: _FieldPhoto(),
                  ),
                ),
              Expanded(
                key: const ValueKey('sign-in-panel'),
                flex: 47,
                child: Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                      horizontal: inset,
                      vertical: 24,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 408),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const _SignInHeader(),
                          if (!wide &&
                              MediaQuery.sizeOf(context).height >= 650 &&
                              MediaQuery.textScalerOf(context).scale(16) <
                                  22) ...[
                            const SizedBox(height: 20),
                            const AspectRatio(
                              aspectRatio: 2.35,
                              child: _FieldPhoto(compact: true),
                            ),
                          ],
                          SizedBox(height: wide ? 44 : 26),
                          _form(context, wide),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _form(BuildContext context, bool wide) {
    final t = context.l10n;
    final theme = Theme.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final compactTitle =
        MediaQuery.textScalerOf(context).scale(16) > 22 ||
        MediaQuery.sizeOf(context).width < 360;
    final outline = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: Color(0xffa4b1a6)),
    );
    InputDecoration decoration(IconData icon) => InputDecoration(
      prefixIcon: Icon(icon, size: 20, color: mutedInk),
      prefixIconConstraints: const BoxConstraints(minHeight: 52, minWidth: 50),
      contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
      filled: true,
      fillColor: Colors.white,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      border: outline,
      enabledBorder: outline,
      focusedBorder: outline.copyWith(
        borderSide: const BorderSide(color: financeOlive, width: 2),
      ),
      errorMaxLines: 4,
    );

    return AutofillGroup(
      child: Form(
        key: form,
        onChanged: () {
          if (error != null) setState(() => error = null);
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              headingLevel: 1,
              child: Text(
                t.signinTitle,
                style:
                    (compactTitle
                            ? theme.textTheme.headlineSmall
                            : theme.textTheme.headlineLarge)
                        ?.copyWith(
                          fontWeight: FontWeight.w700,
                          height: 1.35,
                          color: ink,
                        ),
              ),
            ),
            const SizedBox(height: 26),
            _SignInField(
              label: t.workEmail,
              child: TextFormField(
                key: const Key('login-email'),
                controller: email,
                readOnly: busy,
                autofocus: wide,
                keyboardType: TextInputType.emailAddress,
                textDirection: TextDirection.ltr,
                textAlign: rtl ? TextAlign.right : TextAlign.left,
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: const [AutofillHints.username],
                textInputAction: TextInputAction.next,
                decoration: decoration(Icons.mail_outline_rounded),
                validator: (s) => s == null || !s.trim().contains('@')
                    ? t.invalidEmail
                    : null,
              ),
            ),
            const SizedBox(height: 20),
            _SignInField(
              label: t.password,
              child: WorkspacePasswordField(
                key: const Key('login-password'),
                controller: password,
                readOnly: busy,
                decoration: decoration(Icons.lock_outline_rounded),
                onSubmitted: (_) => submit(),
                validator: (s) =>
                    s == null || s.isEmpty ? t.passwordRequired : null,
              ),
            ),
            if (error != null) ...[
              const SizedBox(height: 14),
              Semantics(
                liveRegion: true,
                child: Text(
                  context.errorText(error!),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 28),
            FilledButton(
              key: const Key('login-submit'),
              onPressed: busy ? null : submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 52),
                backgroundColor: financeOlive,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                textStyle: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      busy ? t.signingIn : t.signinAction,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (busy)
                    const SizedBox.square(
                      dimension: 17,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    const Icon(Icons.arrow_forward_rounded, size: 20),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SignInHeader extends StatelessWidget {
  const _SignInHeader();

  @override
  Widget build(BuildContext context) => const Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            textDirection: TextDirection.ltr,
            children: [
              Icon(Icons.eco_rounded, color: financeOlive, size: 29),
              SizedBox(width: 7),
              Brand(),
            ],
          ),
        ),
      ),
      SizedBox(width: 12),
      LanguageButton(),
    ],
  );
}

class _SignInField extends StatelessWidget {
  const _SignInField({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ExcludeSemantics(
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
            color: ink,
          ),
        ),
      ),
      const SizedBox(height: 7),
      Semantics(label: label, child: child),
    ],
  );
}

class _FieldPhoto extends StatelessWidget {
  const _FieldPhoto({this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(compact ? 14 : 22),
    child: ColoredBox(
      color: financeSoft,
      child: Image.asset(
        'assets/sign_in/irrigation.webp',
        excludeFromSemantics: true,
        width: double.infinity,
        height: double.infinity,
        fit: BoxFit.cover,
        alignment: const Alignment(0.05, -0.25),
        cacheWidth: compact ? 800 : null,
        errorBuilder: (_, _, _) => const SizedBox.expand(),
      ),
    ),
  );
}
