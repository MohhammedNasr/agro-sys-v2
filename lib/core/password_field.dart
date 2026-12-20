import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import 'design.dart';

/// The reveal action belongs inside the field. Its touch target is larger
/// than the ink so focus, hover and press feedback stay clear of the border.
class WorkspacePasswordField extends StatefulWidget {
  const WorkspacePasswordField({
    super.key,
    required this.controller,
    required this.decoration,
    this.readOnly = false,
    this.validator,
    this.onSubmitted,
    this.textInputAction = TextInputAction.done,
    this.autofillHints = const [AutofillHints.password],
  });

  final TextEditingController controller;
  final InputDecoration decoration;
  final bool readOnly;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction textInputAction;
  final Iterable<String>? autofillHints;

  @override
  State<WorkspacePasswordField> createState() => _WorkspacePasswordFieldState();
}

class _WorkspacePasswordFieldState extends State<WorkspacePasswordField>
    with WidgetsBindingObserver {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didUpdateWidget(WorkspacePasswordField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.readOnly || oldWidget.controller != widget.controller) {
      _visible = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_visible && state != AppLifecycleState.resumed) {
      setState(() => _visible = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    return TextFormField(
      controller: widget.controller,
      readOnly: widget.readOnly,
      autofillHints: widget.autofillHints,
      textDirection: TextDirection.ltr,
      textAlign: Directionality.of(context) == TextDirection.rtl
          ? TextAlign.right
          : TextAlign.left,
      keyboardType: TextInputType.visiblePassword,
      textInputAction: widget.textInputAction,
      autocorrect: false,
      enableSuggestions: false,
      smartDashesType: SmartDashesType.disabled,
      smartQuotesType: SmartQuotesType.disabled,
      obscureText: !_visible,
      onFieldSubmitted: widget.onSubmitted,
      validator: widget.validator,
      decoration: widget.decoration.copyWith(
        suffixIcon: Padding(
          padding: const EdgeInsetsDirectional.only(end: 4),
          child: IconButton(
            key: const Key('password-visibility'),
            tooltip: _visible ? t.hidePassword : t.showPassword,
            style: IconButton.styleFrom(
              fixedSize: const Size.square(36),
              minimumSize: const Size.square(36),
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.standard,
              tapTargetSize: MaterialTapTargetSize.padded,
              shape: const CircleBorder(),
              backgroundColor: Colors.transparent,
              foregroundColor: _visible ? financeOliveDark : mutedInk,
              hoverColor: financeSoft,
              highlightColor: financeSelection,
              focusColor: financeSelection,
            ),
            icon: Icon(
              _visible
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 21,
            ),
            onPressed: widget.readOnly
                ? null
                : () => setState(() => _visible = !_visible),
          ),
        ),
      ),
    );
  }
}
