import 'package:agronova/core/design.dart';
import 'package:agronova/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Feedback fits the viewport, replaces old messages and closes in RTL',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late BuildContext anchor;
      for (final width in [1366.0, 320.0]) {
        tester.view.physicalSize = Size(width, 720);
        await tester.pumpWidget(
          MaterialApp(
            theme: agronovaTheme(),
            locale: const Locale('ar'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(width < 400 ? 2 : 1)),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  anchor = context;
                  return const SizedBox();
                },
              ),
            ),
          ),
        );
        showFeedback(anchor, 'تم تحديث البيانات');
        await tester.pumpAndSettle();
        final message = find.byType(SnackBar);
        final surface = find.descendant(
          of: message,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Material &&
                widget.shape is RoundedRectangleBorder &&
                widget.color == Colors.white,
          ),
        );
        expect(tester.getSize(surface).width, lessThanOrEqualTo(384));
        expect(tester.getSize(surface).width, lessThan(width));
        expect(tester.widget<SnackBar>(message).backgroundColor, Colors.white);
        expect(find.byIcon(Icons.check_rounded), findsOneWidget);
        final successDuration = tester.widget<SnackBar>(message).duration;
        showFeedback(
          anchor,
          'تعذّر الحفظ. تحقق من الاتصال وأعد المحاولة.',
          error: true,
        );
        await tester.pumpAndSettle();
        expect(find.text('تم تحديث البيانات'), findsNothing);
        final errorIcon = find.byIcon(Icons.error_outline_rounded);
        final close = find.byTooltip(
          MaterialLocalizations.of(anchor).closeButtonTooltip,
        );
        expect(
          tester.getCenter(errorIcon).dx,
          greaterThan(tester.getCenter(close).dx),
        );
        expect(
          tester.widget<SnackBar>(message).duration,
          greaterThan(successDuration),
        );
        await tester.tap(close);
        await tester.pumpAndSettle();
        expect(message, findsNothing);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Pager hides one page and keeps the final multi-page controls compact',
    (tester) async {
      var page = 0, more = false;
      late StateSetter refresh;
      await tester.pumpWidget(
        MaterialApp(
          theme: agronovaTheme(),
          locale: const Locale('ar', 'EG'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, change) {
                refresh = change;
                return WorkspacePager(
                  page: page,
                  hasNext: more,
                  onChanged: (n) => change(() {
                    page = n;
                    more = n == 0;
                  }),
                );
              },
            ),
          ),
        ),
      );
      final next = find.byTooltip('الصفحة التالية'),
          previous = find.byTooltip('الصفحة السابقة');
      expect(next, findsNothing);
      refresh(() => more = true);
      await tester.pumpAndSettle();
      expect(
        tester.getSize(
          find
              .ancestor(
                of: find.byIcon(Icons.arrow_forward_rounded),
                matching: find.byType(DecoratedBox),
              )
              .first,
        ),
        const Size.square(30),
      );
      expect(tester.getSize(next).width, greaterThanOrEqualTo(48));
      expect(
        tester.getCenter(next).dx,
        lessThan(tester.getCenter(previous).dx),
      );
      final label = find.textContaining('صفحة');
      expect(
        tester.getRect(label).left - tester.getRect(next).right,
        greaterThanOrEqualTo(8),
      );
      expect(
        tester.getRect(previous).left - tester.getRect(label).right,
        greaterThanOrEqualTo(8),
      );
      for (final icon in [
        Icons.arrow_forward_rounded,
        Icons.arrow_back_rounded,
      ]) {
        final mirror = tester.widget<Transform>(
          find.descendant(
            of: find.byIcon(icon),
            matching: find.byType(Transform),
          ),
        );
        expect(mirror.transform.entry(0, 0), -1);
      }
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(page, 1);
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.arrow_forward_rounded),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(previous);
      await tester.pumpAndSettle();
      expect(page, 0);
      refresh(() => more = false);
      await tester.pumpAndSettle();
      expect(previous, findsNothing);
      expect(next, findsNothing);
    },
  );

  testWidgets('A full-screen workspace stays visible behind its modal', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: WorkspaceDialogSurface(
          isPage: true,
          child: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showWorkspaceDialog<void>(
                  context: context,
                  builder: (_) =>
                      const AlertDialog(content: Text('Review proposal')),
                ),
                child: const Text('Project workspace'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Project workspace'));
    await t.pumpAndSettle();
    expect(find.text('Review proposal'), findsOneWidget);
    expect(find.text('Project workspace'), findsOneWidget);
    expect(find.text('Project workspace').hitTestable(), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Project workspace').hitTestable(), findsOneWidget);
  });

  testWidgets(
    'Closing a nested dialog one level at a time keeps the parent input',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: agronovaTheme(),
          locale: const Locale('ar', 'EG'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                child: const Text('فتح'),
                onPressed: () => showWorkspaceDialog<void>(
                  context: context,
                  builder: (parent) => AlertDialog(
                    title: PopupHeading(
                      title: 'اختيار العامل',
                      onClose: () => Navigator.pop(parent),
                    ),
                    content: const TextField(),
                    actions: [
                      TextButton(
                        child: const Text('متابعة'),
                        onPressed: () => showWorkspaceDialog<void>(
                          context: parent,
                          builder: (child) => AlertDialog(
                            title: PopupHeading(
                              title: 'تفاصيل العامل',
                              onClose: () => Navigator.pop(child),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('فتح'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'ST-0070');
      for (final dismiss in ['رجوع', 'إغلاق', 'Escape']) {
        await tester.tap(find.text('متابعة'));
        await tester.pumpAndSettle();
        expect(find.text('تفاصيل العامل'), findsOneWidget);
        expect(find.text('اختيار العامل'), findsNothing);
        expect(find.text('رجوع'), findsOneWidget);
        if (dismiss == 'Escape') {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        } else {
          await tester.tap(
            dismiss == 'رجوع' ? find.text(dismiss) : find.byTooltip(dismiss),
          );
        }
        await tester.pumpAndSettle();
        expect(find.text('اختيار العامل'), findsOneWidget);
        expect(find.text('ST-0070'), findsOneWidget);
        expect(find.text('رجوع'), findsNothing);
      }
    },
  );

  testWidgets(
    'Arabic popup hierarchy survives large text and preserves identifier direction',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar', 'EG'),
          theme: agronovaTheme(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PopupHeading(title: 'بيانات الشركة', onClose: () {}),
                  const RecordValue(
                    label: 'رمز الشركة',
                    value: 'AGR-002',
                    identifier: true,
                    selectable: true,
                  ),
                  const Spacer(),
                  ActionFooter(
                    actions: [
                      TextButton(
                        onPressed: () {},
                        child: const Text('متابعة التعديل'),
                      ),
                      FilledButton(
                        onPressed: () {},
                        child: const Text('حفظ التغييرات'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final header = tester.widget<Text>(find.text('بيانات الشركة'));
      final caption = tester.widget<Text>(find.text('رمز الشركة'));
      final value = tester.widget<Text>(find.text('AGR-002'));
      expect(header.style!.fontSize!, greaterThan(value.style!.fontSize!));
      expect(value.style!.fontSize!, greaterThan(caption.style!.fontSize!));
      expect(value.textDirection, TextDirection.ltr);
      expect(
        tester.getRect(find.text('AGR-002')).top,
        greaterThan(tester.getRect(find.text('رمز الشركة')).bottom),
      );
      expect(
        tester.getRect(find.byType(ActionFooter)).top,
        greaterThan(tester.getRect(find.text('AGR-002')).bottom),
      );
      expect(
        tester.getSize(find.byType(FilledButton)).height,
        greaterThanOrEqualTo(48),
      );
      expect(
        Theme.of(
          tester.element(find.byType(RecordValue)),
        ).inputDecorationTheme.floatingLabelBehavior,
        FloatingLabelBehavior.always,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'action rows stay visibly bounded, wrap in RTL and activate from the keyboard',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var opened = 0;
      final theme = agronovaTheme();
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: MediaQuery(
              data: MediaQueryData(
                size: const Size(320, 700),
                textScaler: TextScaler.linear(2),
              ),
              child: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const EmptyNotice('لا توجد عقود'),
                      WorkspaceOption(
                        label: 'تعديل بيانات العامل',
                        icon: Icons.edit_outlined,
                        onPressed: () => opened++,
                      ),
                      const SizedBox(height: 8),
                      WorkspaceOption(
                        label: 'سحب تسجيل الوجه',
                        icon: Icons.person_remove_outlined,
                        destructive: true,
                        onPressed: () {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final edit = find.widgetWithText(OutlinedButton, 'تعديل بيانات العامل');
      expect(tester.getSize(edit).width, 288);
      expect(tester.getSize(edit).height, greaterThanOrEqualTo(48));
      expect(
        find.descendant(
          of: find.byType(EmptyNotice),
          matching: find.byType(ButtonStyleButton),
        ),
        findsNothing,
      );
      final side = theme.outlinedButtonTheme.style!.side!;
      expect(side.resolve({})!.style, BorderStyle.solid);
      expect(side.resolve({WidgetState.focused})!.color, financeOliveDark);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(opened, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'selected and available register tabs retain contrasting labels',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: agronovaTheme(),
          home: Scaffold(
            body: Wrap(
              children: [
                ChoiceChip(
                  label: const Text('العاملون'),
                  selected: true,
                  onSelected: (_) {},
                ),
                ChoiceChip(
                  label: const Text('الكرفانات'),
                  selected: false,
                  onSelected: (_) {},
                ),
              ],
            ),
          ),
        ),
      );
      Color? labelColor(String label) => tester
          .widget<RichText>(
            find.descendant(
              of: find.text(label),
              matching: find.byType(RichText),
            ),
          )
          .text
          .style
          ?.color;
      final chips = agronovaTheme().chipTheme;
      double contrast(Color fg, Color bg) =>
          (bg.computeLuminance() + .05) / (fg.computeLuminance() + .05);
      expect(
        contrast(labelColor('العاملون')!, chips.selectedColor!),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(labelColor('الكرفانات')!, chips.backgroundColor!),
        greaterThanOrEqualTo(4.5),
      );
    },
  );

  testWidgets('Closing the choice menu leaves the field value untouched', (
    tester,
  ) async {
    int changes = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: agronovaTheme(),
        locale: const Locale('ar', 'EG'),
        supportedLocales: const [Locale('ar', 'EG')],
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: DropdownButtonFormField<String>(
            initialValue: 'draft',
            items: [
              popupCloseMenuItem<String>(),
              const DropdownMenuItem(value: 'draft', child: Text('مسودة')),
              const DropdownMenuItem(value: 'active', child: Text('نشط')),
            ],
            onChanged: (_) => changes++,
          ),
        ),
      ),
    );
    expect(find.byTooltip('إغلاق'), findsNothing);
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    final close = find.byTooltip('إغلاق');
    expect(close, findsOneWidget);
    expect(tester.getSize(close).height, greaterThanOrEqualTo(48));
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(close, findsNothing);
    expect(changes, 0);
    expect(find.text('مسودة'), findsOneWidget);
  });
}
