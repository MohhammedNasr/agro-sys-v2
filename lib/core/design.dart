import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show NumberFormat;
import '../l10n/l10n.dart';
import '../l10n/language.dart';
export '../l10n/language.dart';

const actionBlue = Color(0xff2156A0),
    ink = Color(0xff202936),
    selectionFill = Color(0xffE7EFFB),
    paper = Color(0xffF5F7F6),
    hairline = Color(0xffDBE2DE),
    mutedInk = Color(0xff526071),
    controlBorder = Color(0xff8290A0),
    keyboardFocus = Color(0xff165DC0);
const controlFill = Color(0xffF2F4F7);

// Finance uses the same layout and typography with an olive accent.
const financeOlive = Color(0xff50662B),
    financeOliveDark = Color(0xff324522),
    financeSelection = Color(0xffe6efd6),
    financeSoft = Color(0xfff1f5e9),
    financeCanvas = Color(0xfff3f6f1);

const workspaceCard = BoxDecoration(
  color: Colors.white,
  border: Border.fromBorderSide(BorderSide(color: hairline)),
  borderRadius: BorderRadius.all(Radius.circular(14)),
  boxShadow: [
    BoxShadow(color: Color(0x070e2918), blurRadius: 8, offset: Offset(0, 3)),
  ],
);
const bundledArabicFont = 'Noto Sans Arabic UI';
const bundledLatinFont = 'DM Sans';

const _appleFont = 'AgroNova System Arabic';
bool _hasAppleFont = false;

bool get _isAppleNative =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.iOS);

Future<void> loadSystemArabicFont() async {
  if (!_isAppleNative || _hasAppleFont) return;
  try {
    final bytes = await const MethodChannel(
      'agronova/systemTypography',
    ).invokeMethod<Uint8List>('arabicFont');
    if (bytes == null || bytes.isEmpty) return;
    final loader = FontLoader(_appleFont)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
    _hasAppleFont = true;
  } on PlatformException {
    // Core Text may withhold a font resource on some OS versions.
  } on MissingPluginException {
    // Engines without a native runner use the bundled UI face.
  }
}

String get arabicFont {
  if (_isAppleNative) return _hasAppleFont ? _appleFont : bundledArabicFont;
  if (kIsWeb || defaultTargetPlatform == TargetPlatform.linux) {
    return bundledArabicFont;
  }
  return defaultTargetPlatform == TargetPlatform.windows
      ? 'Segoe UI'
      : 'sans-serif';
}

List<String>? get interfaceFontFallback {
  if (_isAppleNative) return const ['CupertinoSystemText'];
  if (kIsWeb || defaultTargetPlatform == TargetPlatform.linux) {
    return const [bundledLatinFont];
  }
  return null;
}

const _interactionDuration = Duration(milliseconds: 140);

AnimationStyle interactionMotion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? AnimationStyle.noAnimation
    : const AnimationStyle(
        duration: _interactionDuration,
        reverseDuration: _interactionDuration,
        curve: Curves.easeOut,
        reverseCurve: Curves.easeOut,
      );

Future<T?> showWorkspaceDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool useRootNavigator = true,
}) async {
  final parent = context
      .findAncestorStateOfType<_WorkspaceDialogSurfaceState>();
  if (parent?.covered == true) return null;
  final nested = parent != null || ModalRoute.of(context) is PopupRoute;
  parent?.cover(true);
  try {
    return await showDialog<T>(
      context: context,
      useRootNavigator: useRootNavigator,
      barrierDismissible: false,
      barrierColor: parent == null || parent.widget.isPage
          ? const Color(0x66182030)
          : Colors.transparent,
      animationStyle: interactionMotion(context),
      builder: (popup) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (ModalRoute.isCurrentOf(popup) == true) {
              Navigator.of(popup).maybePop();
            }
          },
          const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): () {
            if (ModalRoute.isCurrentOf(popup) == true) {
              Navigator.of(popup).maybePop();
            }
          },
        },
        child: WorkspaceDialogSurface(
          nested: nested,
          child: FocusScope(autofocus: true, child: Builder(builder: builder)),
        ),
      ),
    );
  } finally {
    if (parent != null && parent.mounted) parent.cover(false);
  }
}

/// Retains the calling form, its scroll position and focus while its child is open.
class WorkspaceDialogSurface extends StatefulWidget {
  const WorkspaceDialogSurface({
    super.key,
    this.nested = false,
    this.isPage = false,
    required this.child,
  });
  final bool nested;
  // A full-screen page stays visible behind its dialogs. Hide only an
  // intermediate dialog, so multiple modal cards never stack visually.
  final bool isPage;
  final Widget child;
  @override
  State<WorkspaceDialogSurface> createState() => _WorkspaceDialogSurfaceState();
}

class _WorkspaceDialogSurfaceState extends State<WorkspaceDialogSurface> {
  bool covered = false;
  void cover(bool value) => setState(() => covered = value);
  @override
  Widget build(BuildContext context) =>
      Offstage(offstage: covered && !widget.isPage, child: widget.child);
}

/// Give the platform Back intent and keyboard the same behavior as the
/// visible control, including any confirmation required by the current form.
class WorkspaceBackScope extends StatelessWidget {
  const WorkspaceBackScope({
    super.key,
    required this.onBack,
    required this.child,
  });
  final VoidCallback onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final active = TickerMode.valuesOf(context).enabled;
    void goBack() {
      if (active && ModalRoute.isCurrentOf(context) == true) onBack();
    }

    return PopScope<Object?>(
      canPop: !active,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) goBack();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): goBack,
          const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true):
              goBack,
        },
        child: FocusScope(autofocus: true, child: child),
      ),
    );
  }
}

/// A small outlined face inside a full-size pointer and keyboard target.
class CompactIconAction extends StatelessWidget {
  const CompactIconAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: uiOpt(tooltip),
    onPressed: onPressed,
    style:
        IconButton.styleFrom(
          fixedSize: const Size.square(48),
          minimumSize: const Size.square(48),
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.standard,
          backgroundColor: Colors.transparent,
          disabledBackgroundColor: Colors.transparent,
        ).copyWith(
          side: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.focused)
                ? BorderSide(
                    color: Theme.of(context).colorScheme.primary,
                    width: 2,
                  )
                : BorderSide.none,
          ),
        ),
    icon: SizedBox.square(
      dimension: 30,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: onPressed == null ? paper : Colors.white,
          border: Border.all(
            color: onPressed == null ? hairline : controlBorder,
          ),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Icon(icon, size: 18),
      ),
    ),
  );
}

/// Compact visible controls with padded touch targets, shared by registers and pickers.
class WorkspacePager extends StatelessWidget {
  const WorkspacePager({
    super.key,
    required this.page,
    required this.hasNext,
    required this.onChanged,
    this.totalPages,
    this.enabled = true,
    this.label,
  });
  final int page;
  final int? totalPages;
  final bool hasNext, enabled;
  final ValueChanged<int> onChanged;
  final String? label;

  @override
  Widget build(BuildContext context) {
    if (page == 0 && !hasNext) return const SizedBox.shrink();
    final t = context.l10n;
    final number = NumberFormat.decimalPattern(
      Localizations.localeOf(context).toString(),
    );
    final current = number.format(page + 1);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CompactIconAction(
            icon: Icons.arrow_back_rounded,
            tooltip: t.ctrPrevious,
            onPressed: enabled && page > 0 ? () => onChanged(page - 1) : null,
          ),
          Flexible(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  ui(
                    label ??
                        (totalPages == null
                            ? 'صفحة $current'
                            : t.ctrPageCount(
                                current,
                                number.format(totalPages),
                              )),
                  ),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
            ),
          ),
          CompactIconAction(
            icon: Icons.arrow_forward_rounded,
            tooltip: t.ctrNext,
            onPressed: enabled && hasNext ? () => onChanged(page + 1) : null,
          ),
        ],
      ),
    );
  }
}

/// Keeps platform navigation and back gestures while applying the workspace motion preference.
class WorkspacePageRoute<T> extends MaterialPageRoute<T> {
  WorkspacePageRoute({required super.builder, required this.motion});

  final AnimationStyle motion;

  @override
  Duration get transitionDuration => motion.duration!;

  @override
  Duration get reverseTransitionDuration => motion.reverseDuration!;
}

/// Spreadsheet-style links keep dense grids readable and retain a keyboard focus ring.
ButtonStyle workspaceDataLinkStyle(BuildContext context) =>
    OutlinedButton.styleFrom(
      minimumSize: const Size(44, 36),
      tapTargetSize: MaterialTapTargetSize.padded,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      backgroundColor: Colors.transparent,
      disabledBackgroundColor: Colors.transparent,
      foregroundColor: Theme.of(context).colorScheme.primary,
      disabledForegroundColor: mutedInk,
    ).copyWith(
      textStyle: WidgetStateProperty.resolveWith(
        (states) => Theme.of(context).textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w500,
          decoration: states.contains(WidgetState.disabled)
              ? TextDecoration.none
              : TextDecoration.underline,
        ),
      ),
      side: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.focused)
            ? BorderSide(color: Theme.of(context).colorScheme.primary, width: 2)
            : BorderSide.none,
      ),
    );

class WorkspaceFilterToggle extends StatelessWidget {
  const WorkspaceFilterToggle({
    super.key,
    required this.expanded,
    required this.count,
    required this.onPressed,
  });
  final bool expanded;
  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final countText = NumberFormat.decimalPattern(
      Localizations.localeOf(context).toString(),
    ).format(count);
    return Semantics(
      expanded: expanded,
      child: OutlinedButton.icon(
        icon: const Icon(Icons.tune, size: 18),
        label: Text(ui(count == 0 ? 'تصفية' : 'تصفية ($countText)')),
        style: OutlinedButton.styleFrom(
          backgroundColor: expanded || count > 0
              ? Theme.of(context).colorScheme.secondaryContainer
              : Colors.white,
        ),
        onPressed: onPressed,
      ),
    );
  }
}

ThemeData agronovaTheme({bool reduceMotion = false, bool finance = false}) {
  final accent = finance ? financeOlive : actionBlue;
  final focus = finance ? financeOliveDark : keyboardFocus;
  final selection = finance ? financeSelection : selectionFill;
  final buttonDuration = reduceMotion ? Duration.zero : _interactionDuration;
  final colors = ColorScheme.fromSeed(
    seedColor: accent,
    primary: accent,
    secondary: finance ? financeOliveDark : const Color(0xff46586F),
    secondaryContainer: selection,
    primaryContainer: finance ? financeSelection : const Color(0xffDDF3E6),
    onPrimaryContainer: finance ? financeOliveDark : const Color(0xff215D3D),
    tertiaryContainer: const Color(0xffFFF0D2),
    onTertiaryContainer: const Color(0xff704909),
    surfaceContainerHighest: const Color(0xffE8ECF2),
    surface: Colors.white,
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: paper,
    surfaceContainer: controlFill,
    surfaceContainerHigh: const Color(0xffECF0F5),
    onSurface: ink,
    onSurfaceVariant: mutedInk,
    outline: controlBorder,
    outlineVariant: hairline,
    error: const Color(0xffA13630),
  );
  final theme = ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    fontFamily: arabicFont,
    fontFamilyFallback: interfaceFontFallback,
    scaffoldBackgroundColor: finance ? financeCanvas : paper,
    dividerColor: hairline,
    visualDensity: VisualDensity.standard,
  );
  final text = theme.textTheme.apply(
    bodyColor: ink,
    displayColor: ink,
    fontFamily: arabicFont,
    fontFamilyFallback: interfaceFontFallback,
  );
  TextStyle type(double size, FontWeight weight) => TextStyle(
    fontFamily: arabicFont,
    fontFamilyFallback: interfaceFontFallback,
    fontSize: size,
    fontWeight: weight,
    height: 1.5,
    letterSpacing: 0,
    color: ink,
  );
  final titleColor = finance ? financeOliveDark : ink;
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: controlBorder),
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
  final focusRing = WidgetStateProperty.resolveWith<BorderSide?>(
    (states) => states.contains(WidgetState.focused)
        ? BorderSide(color: focus, width: 2)
        : null,
  );
  final controlSide = WidgetStateProperty.resolveWith<BorderSide>((states) {
    if (states.contains(WidgetState.disabled)) {
      return const BorderSide(color: hairline);
    }
    if (states.contains(WidgetState.focused)) {
      return BorderSide(color: focus, width: 2);
    }
    if (states.contains(WidgetState.hovered) ||
        states.contains(WidgetState.pressed)) {
      return BorderSide(color: accent, width: 1.5);
    }
    return BorderSide(
      color: finance ? const Color(0xffabb9a0) : const Color(0xffadbac6),
    );
  });
  return theme.copyWith(
    textTheme: text.copyWith(
      headlineLarge: type(30, FontWeight.w700),
      headlineMedium: type(28, FontWeight.w700),
      headlineSmall: type(23, FontWeight.w700),
      titleLarge: type(20, FontWeight.w700).copyWith(color: titleColor),
      titleMedium: type(17, FontWeight.w700).copyWith(color: titleColor),
      titleSmall: type(16, FontWeight.w500).copyWith(color: titleColor),
      bodyLarge: type(16, FontWeight.w400),
      bodyMedium: type(16, FontWeight.w400),
      bodySmall: type(14, FontWeight.w400),
      labelLarge: type(15, FontWeight.w500),
      labelMedium: type(14, FontWeight.w500),
      labelSmall: type(14, FontWeight.w500),
    ),
    focusColor: focus.withValues(alpha: .12),
    hoverColor: accent.withValues(alpha: .06),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: accent,
      selectionColor: accent.withValues(alpha: .18),
      selectionHandleColor: accent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      alignLabelWithHint: true,
      labelStyle: type(16, FontWeight.w500).copyWith(color: mutedInk),
      // InputDecorator paints floating labels at 75% of their text size.
      floatingLabelStyle: WidgetStateTextStyle.resolveWith(
        (states) => type(14 / .75, FontWeight.w500).copyWith(
          color: states.contains(WidgetState.error)
              ? colors.error
              : states.contains(WidgetState.focused)
              ? accent
              : mutedInk,
        ),
      ),
      hintStyle: type(15, FontWeight.w400).copyWith(color: mutedInk),
      filled: true,
      fillColor: Colors.white,
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: BorderSide(color: focus, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      errorMaxLines: 3,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 40),
        tapTargetSize: MaterialTapTargetSize.padded,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        animationDuration: buttonDuration,
        shape: shape,
        textStyle: type(16, FontWeight.w700),
      ).copyWith(side: focusRing),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 40),
        tapTargetSize: MaterialTapTargetSize.padded,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        animationDuration: buttonDuration,
        shape: shape,
        foregroundColor: finance ? financeOliveDark : ink,
        backgroundColor: Colors.white,
        disabledBackgroundColor: paper,
        textStyle: type(15, FontWeight.w500),
      ).copyWith(side: controlSide),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 40),
        tapTargetSize: MaterialTapTargetSize.padded,
        animationDuration: buttonDuration,
        shape: shape,
        foregroundColor: accent,
        textStyle: type(
          15,
          FontWeight.w500,
        ).copyWith(decoration: TextDecoration.underline),
      ).copyWith(side: focusRing),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(40, 40),
        tapTargetSize: MaterialTapTargetSize.padded,
        animationDuration: buttonDuration,
        shape: shape,
        foregroundColor: finance ? financeOlive : mutedInk,
        backgroundColor: finance ? financeSoft : controlFill,
      ).copyWith(side: focusRing),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: hairline),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: hairline,
      thickness: 1,
      space: 1,
    ),
    dataTableTheme: DataTableThemeData(
      dataRowColor: const WidgetStatePropertyAll(Colors.white),
      headingRowColor: WidgetStatePropertyAll(
        finance ? financeSoft : controlFill,
      ),
      headingTextStyle: type(15, FontWeight.w700),
      dataTextStyle: type(16, FontWeight.w400),
      horizontalMargin: 16,
      columnSpacing: 24,
      dividerThickness: 1,
    ),
    chipTheme: theme.chipTheme.copyWith(
      shape: shape,
      side: WidgetStateBorderSide.resolveWith(
        (states) => states.contains(WidgetState.focused)
            ? BorderSide(color: focus, width: 2)
            : BorderSide(
                color: states.contains(WidgetState.selected)
                    ? accent
                    : controlBorder,
              ),
      ),
      selectedColor: selection,
      checkmarkColor: accent,
      backgroundColor: Colors.white,
      labelStyle: type(14, FontWeight.w600),
      secondaryLabelStyle: type(14, FontWeight.w600).copyWith(color: accent),
    ),
    dialogTheme: DialogThemeData(
      elevation: 10,
      shadowColor: const Color(0x33202A38),
      clipBehavior: Clip.antiAlias,
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: type(22, FontWeight.w700),
      contentTextStyle: type(16, FontWeight.w400),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: hairline),
      ),
    ),
  );
}

class WorkspaceDateDialog extends StatefulWidget {
  const WorkspaceDateDialog({
    super.key,
    required this.title,
    required this.firstDate,
    required this.lastDate,
    this.initialDate,
    this.fieldHintText,
    this.onConfirm,
    this.calendarDelegate = const GregorianCalendarDelegate(),
  });
  final DateTime firstDate, lastDate;
  final String? fieldHintText;
  final Future<bool> Function(BuildContext, DateTime)? onConfirm;
  final CalendarDelegate<DateTime> calendarDelegate;

  final String title;
  final DateTime? initialDate;

  @override
  State<WorkspaceDateDialog> createState() => _WorkspaceDateDialogState();
}

class _WorkspaceDateDialogState extends State<WorkspaceDateDialog> {
  final _formKey = GlobalKey<FormState>();
  late DateTime _selectedDate =
      widget.initialDate ?? DateUtils.dateOnly(DateTime.now());
  bool _typing = false;

  void _switchMode() {
    _formKey.currentState?.save();
    setState(() => _typing = !_typing);
  }

  bool _opening = false;
  Future<void> _confirm() async {
    if (_opening) return;
    if (_typing) {
      final form = _formKey.currentState!;
      if (!form.validate()) return;
      form.save();
    }
    if (widget.onConfirm != null) {
      setState(() => _opening = true);
      try {
        final done = await widget.onConfirm!(context, _selectedDate);
        if (!done || !mounted) return;
      } finally {
        if (mounted) setState(() => _opening = false);
      }
    }
    if (ModalRoute.isCurrentOf(context) == true) {
      Navigator.pop(context, _selectedDate);
    }
  }

  @override
  Widget build(BuildContext context) {
    final labels = MaterialLocalizations.of(context);
    final l10n = context.l10n;
    void close() {
      if (ModalRoute.isCurrentOf(context) == true) Navigator.pop(context);
    }

    return PopScope(
      canPop: !_opening,
      child: Dialog(
        insetPadding: const EdgeInsets.all(16),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: PopupHeading(
                  title: widget.title,
                  style: Theme.of(context).textTheme.titleLarge,
                  onClose: _opening ? null : close,
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: IconButton(
                          tooltip: uiOpt(
                            _typing
                                ? labels.calendarModeButtonLabel
                                : labels.inputDateModeButtonLabel,
                          ),
                          onPressed: _switchMode,
                          icon: Icon(
                            _typing
                                ? Icons.calendar_today
                                : Icons.edit_outlined,
                          ),
                        ),
                      ),
                      if (_typing)
                        Form(
                          key: _formKey,
                          child: InputDatePickerFormField(
                            calendarDelegate: widget.calendarDelegate,
                            initialDate: _selectedDate,
                            firstDate: widget.firstDate,
                            lastDate: widget.lastDate,
                            fieldHintText: widget.fieldHintText,
                            fieldLabelText: widget.title,
                            errorFormatText: l10n.ctrInvalidDate,
                            keyboardType: TextInputType.datetime,
                            onDateSaved: (date) => _selectedDate = date,
                            onDateSubmitted: (_) => _confirm(),
                            autofocus: true,
                          ),
                        )
                      else
                        CalendarDatePicker(
                          initialDate: _selectedDate,
                          firstDate: widget.firstDate,
                          lastDate: widget.lastDate,
                          onDateChanged: (date) => _selectedDate = date,
                        ),
                    ],
                  ),
                ),
              ),
              ActionFooter(
                actions: [
                  TextButton(
                    onPressed: _opening ? null : close,
                    child: Text(l10n.ctrCancel),
                  ),
                  FilledButton(
                    onPressed: _opening ? null : _confirm,
                    child: Text(ui(labels.okButtonLabel)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shared masthead for the Projects and Contracts workspaces.
class WorkspaceBanner extends StatelessWidget {
  const WorkspaceBanner({super.key, required this.child, this.compact = false});

  final Widget child;
  final bool compact;

  static ButtonStyle get iconStyle =>
      IconButton.styleFrom(
        foregroundColor: Colors.white,
        disabledForegroundColor: Colors.white60,
        backgroundColor: Colors.transparent,
      ).copyWith(
        side: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.focused)
              ? const BorderSide(color: Colors.white, width: 2)
              : const BorderSide(color: Colors.white60),
        ),
      );

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xff283e25), financeOlive],
        begin: AlignmentDirectional.centerStart,
        end: AlignmentDirectional.centerEnd,
      ),
      borderRadius: BorderRadius.circular(compact ? 14 : 18),
    ),
    padding: compact
        ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10)
        : const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
    child: child,
  );
}

class Brand extends StatelessWidget {
  const Brand({super.key, this.light = false});
  final bool light;
  @override
  Widget build(BuildContext context) => Text(
    context.l10n.appName,
    textDirection: TextDirection.ltr,
    style: TextStyle(
      fontFamily: arabicFont,
      fontFamilyFallback: interfaceFontFallback,
      fontSize: 25,
      height: 1.15,
      fontWeight: FontWeight.w700,
      color: light ? Colors.white : ink,
    ),
  );
}

/// The leaf and wordmark share a single click and keyboard target.
class BrandHomeButton extends StatelessWidget {
  const BrandHomeButton({
    super.key,
    required this.onPressed,
    this.compact = false,
    this.light = false,
  });
  final VoidCallback onPressed;
  final bool compact, light;

  @override
  Widget build(BuildContext context) {
    final label = bi('AgroNova · Home', 'AgroNova · الرئيسية');
    final leaf = Icon(
      Icons.eco_rounded,
      color: light ? Colors.white : financeOlive,
      size: compact ? 24 : 28,
    );
    if (compact) {
      return IconButton.outlined(
        tooltip: label,
        onPressed: onPressed,
        style: light ? WorkspaceBanner.iconStyle : null,
        icon: leaf,
      );
    }
    return Tooltip(
      message: label,
      child: OutlinedButton(
        onPressed: onPressed,
        style:
            OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              backgroundColor: Colors.transparent,
            ).copyWith(
              side: WidgetStateProperty.resolveWith((states) {
                final focused = states.contains(WidgetState.focused);
                return BorderSide(
                  color: light
                      ? Colors.white70
                      : focused
                      ? financeOlive
                      : hairline,
                  width: focused ? 2 : 1,
                );
              }),
            ),
        child: Row(
          textDirection: TextDirection.ltr,
          mainAxisSize: MainAxisSize.min,
          children: [
            leaf,
            const SizedBox(width: 6),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Brand(light: light),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PopupCloseButton extends StatelessWidget {
  const PopupCloseButton({super.key, required this.onPressed});
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: context.l10n.closePopup,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    icon: const Icon(Icons.close, size: 22),
    onPressed: onPressed,
  );
}

class PopupHeading extends StatelessWidget {
  const PopupHeading({
    super.key,
    required this.title,
    required this.onClose,
    this.style,
  });
  final String title;
  final VoidCallback? onClose;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nested =
        context
            .findAncestorWidgetOfExactType<WorkspaceDialogSurface>()
            ?.nested ==
        true;
    final stack =
        nested &&
        (MediaQuery.sizeOf(context).width < 600 ||
            MediaQuery.textScalerOf(context).scale(16) > 22);
    final heading = Semantics(
      header: true,
      child: Text(
        ui(title),
        style: (style ?? theme.textTheme.headlineSmall)?.copyWith(
          fontWeight: FontWeight.w700,
          height: 1.35,
        ),
      ),
    );
    final close = PopupCloseButton(onPressed: onClose);
    final back = OutlinedButton.icon(
      onPressed: onClose,
      icon: const Icon(Icons.arrow_back_rounded, size: 17),
      label: Text(ui('رجوع')),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (stack) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [back, close],
          ),
          const SizedBox(height: 4),
          heading,
        ] else
          Row(
            children: [
              if (nested) ...[back, const SizedBox(width: 8)],
              Expanded(child: heading),
              const SizedBox(width: 12),
              close,
            ],
          ),
        const SizedBox(height: 6),
        const Divider(height: 1),
      ],
    );
  }
}

/// One keyboard stop and one touch target for the entire option, including its icon.
class WorkspaceOption extends StatelessWidget {
  const WorkspaceOption({
    super.key,
    this.focusNode,
    required this.label,
    required this.onPressed,
    this.icon,
    this.detail,
    this.selected,
    this.destructive = false,
  });

  final FocusNode? focusNode;
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Widget? detail;

  /// Null opens an action. A boolean marks a choice in a picker.
  final bool? selected;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foreground = destructive
        ? colors.error
        : selected == true
        ? colors.primary
        : ink;
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        focusNode: focusNode,
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: foreground,
          backgroundColor: selected == true
              ? colors.secondaryContainer
              : Colors.white,
          alignment: AlignmentDirectional.centerStart,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 20),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(ui(label)),
                  if (detail != null) ...[const SizedBox(height: 4), detail!],
                ],
              ),
            ),
            const SizedBox(width: 10),
            Icon(switch (selected) {
              true => Icons.check_circle,
              false => Icons.radio_button_unchecked,
              null => Icons.chevron_right,
            }, size: 18),
          ],
        ),
      ),
    );
  }
}

/// Static, unframed feedback kept visually separate from the available action.
class EmptyNotice extends StatelessWidget {
  const EmptyNotice(this.message, {super.key});
  final String message;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 4),
      child: Row(
        children: [
          const Icon(Icons.search_off_outlined, size: 22, color: mutedInk),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              ui(message),
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: mutedInk),
            ),
          ),
        ],
      ),
    ),
  );
}

/// One labeled value in a record. Direction applies to the value only,
/// so Arabic labels stay in place when the value is an email or reference.
class RecordValue extends StatelessWidget {
  const RecordValue({
    super.key,
    required this.label,
    required this.value,
    this.identifier = false,
    this.selectable = false,
  });

  final String label;
  final String value;
  final bool identifier;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final content = Text(
      value,
      style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
      textDirection: identifier ? TextDirection.ltr : null,
    );
    return Semantics(
      container: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(ui(label), style: text.labelMedium?.copyWith(color: mutedInk)),
          const SizedBox(height: 4),
          selectable ? SelectionArea(child: content) : content,
        ],
      ),
    );
  }
}

/// Keeps form actions together in reading order and lets them stack when
/// an Arabic label or the user's preferred font size needs the extra width.
class ActionFooter extends StatelessWidget {
  const ActionFooter({super.key, required this.actions});
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: paper,
      border: Border(top: BorderSide(color: hairline)),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: OverflowBar(
        alignment: MainAxisAlignment.end,
        overflowAlignment: OverflowBarAlignment.end,
        spacing: 12,
        overflowSpacing: 4,
        children: actions,
      ),
    ),
  );
}

/// A control in the menu overlay, independent of the field's selectable values.
DropdownMenuItem<T> popupCloseMenuItem<T>() => DropdownMenuItem<T>(
  enabled: false,
  alignment: AlignmentDirectional.centerEnd,
  child: Builder(
    builder: (menuContext) =>
        PopupCloseButton(onPressed: () => Navigator.of(menuContext).pop()),
  ),
);

/// The shell preserves visited sections offstage. Poll only on visible routes,
/// and catch up when returning to a section that skipped a refresh.
mixin VisibleWorkspacePage<T extends StatefulWidget> on State<T> {
  bool _visible = true;
  bool get pageVisible => _visible;
  void refreshOnReturn();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    final returning = visible && !_visible;
    _visible = visible;
    if (returning) refreshOnReturn();
  }
}

/// A write acknowledgement uses a single visible message even after repeated actions.
void showFeedback(BuildContext context, String message, {bool error = false}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.clearSnackBars();
  messenger.removeCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 3),
      backgroundColor: error
          ? Theme.of(context).colorScheme.error
          : Theme.of(context).colorScheme.primary,
      content: Row(
        children: [
          ExcludeSemantics(
            child: Icon(
              error ? Icons.error_outline : Icons.check_circle_outline,
              color: Colors.white,
              size: 21,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              ui(message),
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
      showCloseIcon: true,
      closeIconColor: Colors.white,
    ),
    snackBarAnimationStyle: interactionMotion(context),
  );
}
