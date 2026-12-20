import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/design.dart';

const caravanUses = {
  'residential': 'سكن عاملين',
  'kitchen': 'مطبخ',
  'service': 'وحدة خدمات',
};

// These are display strings only. Keep unit names and codes unchanged in
// text fields, write payloads and search queries.
String housingRun(String text) => '\u2068$text\u2069';

String caravanLength(Object metres) => bi('$metres\u00a0m', '$metres\u00a0م');

final _lengthSuffix = RegExp(r'^([0-9٠-٩]+(?:[.,٫][0-9٠-٩]+)?)\s*[مmM]$');

String caravanName(String name) {
  final parts = name.split('·').map((part) => part.trim()).toList();
  if (parts.length > 1) {
    // Imported names end in a dimension. Give it a separate bidi run so
    // its number can't attach to Arabic text on the other side of the dot.
    final size = _lengthSuffix.firstMatch(parts.last);
    if (size != null) parts.last = caravanLength(size[1]!);
  }
  return parts.map(housingRun).join(' · ');
}

String caravanCount(int? count) => count?.toString() ?? ui('غير مسجّل');

String caravanVacancies(Map<String, dynamic> unit) {
  if (unit['use_kind'] != 'residential') return ui('غير سكني');
  if (unit['capacity'] == null || unit['pending'] > 0) return ui('غير مؤكد');
  return '${math.max(0, (unit['capacity'] as int) - (unit['occupied'] as int))}';
}

class CaravanInterior extends StatelessWidget {
  const CaravanInterior({
    super.key,
    required this.unit,
    required this.names,
    required this.page,
  });
  final Map<String, dynamic> unit;
  final List<String> names;
  final int page;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final narrow = bounds.maxWidth < 500;
      final residential = unit['use_kind'] == 'residential';
      final capacity = unit['capacity'] as int?;
      final slots = residential && capacity != null
          ? (capacity - page * 8).clamp(0, 8)
          : 0;
      final english = appLanguage.value == 'en';
      final painter = _InteriorPainter(
        english: english,
        names: names,
        slots: slots,
        first: page * 8,
        pending: unit['pending'] > 0,
        length: unit['length_m'],
        baths: unit['bathrooms'],
        use: unit['use_kind'],
        narrow: narrow,
        unknown: capacity == null,
      );
      return Semantics(
        image: true,
        label: bi(
          "Interior layout, ${ui(caravanUses[unit['use_kind']]!)}, beds ${caravanCount(capacity)}, bathrooms ${caravanCount(unit['bathrooms'])}",
          'مخطط داخلي توضيحي، ${caravanUses[unit['use_kind']]}، السراير ${capacity ?? 'غير مسجلة'}، الحمامات ${unit['bathrooms'] ?? 'غير مسجلة'}',
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xfff5f8f6),
            border: Border.all(color: hairline),
            borderRadius: BorderRadius.circular(5),
          ),
          child: SizedBox(
            width: double.infinity,
            height: narrow && slots > 4 ? 335 : 235,
            child: CustomPaint(painter: painter),
          ),
        ),
      );
    },
  );
}

class _InteriorPainter extends CustomPainter {
  _InteriorPainter({
    required this.english,
    required this.names,
    required this.slots,
    required this.first,
    required this.pending,
    required this.length,
    required this.baths,
    required this.use,
    required this.narrow,
    required this.unknown,
  });
  final List<String> names;
  final int slots, first;
  final int? length, baths;
  final String use;
  final bool english, pending, narrow, unknown;
  static const wall = Color(0xff354e45), grid = Color(0xffe2e9e4);
  Paint pen(Color c, [double w = 1]) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w;
  Paint fill(Color c) => Paint()..color = c;
  void text(
    Canvas c,
    String value,
    Offset center,
    double width, {
    double size = 12,
    Color color = ink,
    bool strong = false,
  }) {
    if (width < 4) return;
    final t = TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(
          fontFamily: arabicFont,
          fontFamilyFallback: interfaceFontFallback,
          locale: english ? const Locale('en') : const Locale('ar', 'EG'),
          fontSize: size,
          height: 1.12,
          color: color,
          fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      textDirection: english ? TextDirection.ltr : TextDirection.rtl,
      textAlign: TextAlign.center,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: width);
    t.paint(c, center - Offset(t.width / 2, t.height / 2));
    t.dispose();
  }

  @override
  void paint(Canvas c, Size size) {
    for (double x = 10; x < size.width; x += 14) {
      for (double y = 12; y < size.height; y += 14) {
        c.drawCircle(Offset(x, y), .7, fill(grid));
      }
    }
    final room = Rect.fromLTRB(17, 40, size.width - 17, size.height - 27);
    final dim = pen(controlBorder);
    c.drawLine(Offset(room.left, 21), Offset(room.right, 21), dim);
    for (final x in [room.left, room.right]) {
      c.drawLine(Offset(x - 3, 25), Offset(x + 3, 17), dim);
    }
    if (length != null) {
      c.drawRect(
        Rect.fromCenter(
          center: Offset(room.center.dx, 21),
          width: 54,
          height: 23,
        ),
        fill(const Color(0xfff5f8f6)),
      );
      text(
        c,
        caravanLength(length!),
        Offset(room.center.dx, 21),
        52,
        strong: true,
      );
    }
    c.drawRect(room, fill(Colors.white));
    final bathWidth = (baths ?? 0) > 0
        ? math.min(narrow ? 62.0 : 100.0, room.width * .23)
        : 0.0;
    final inside = Rect.fromLTRB(
      room.left + 5,
      room.top + 5,
      room.right - bathWidth - 5,
      room.bottom - 5,
    );
    if (bathWidth > 0) {
      final bath = Rect.fromLTRB(
        room.right - bathWidth,
        room.top + 2,
        room.right - 2,
        room.bottom - 2,
      );
      c.drawRect(bath, fill(const Color(0xffe7f1f3)));
      final detailed = baths! <= 3 && bath.height / baths! >= 50;
      final sections = detailed ? baths! : 1;
      for (var i = 0; i < sections; i++) {
        final h = bath.height / sections;
        final section = Rect.fromLTWH(
          bath.left,
          bath.top + i * h,
          bath.width,
          h,
        );
        if (i > 0) c.drawLine(section.topLeft, section.topRight, pen(wall, 2));
        c.drawLine(
          section.topLeft,
          section.bottomLeft - const Offset(0, 18),
          pen(wall, 2.5),
        );
        final mid = section.center - const Offset(0, 9);
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: mid - const Offset(0, 7),
              width: 16,
              height: 6,
            ),
            const Radius.circular(1.5),
          ),
          pen(wall, 1.4),
        );
        c.drawOval(
          Rect.fromCenter(
            center: mid + const Offset(0, 4),
            width: 14,
            height: 16,
          ),
          pen(wall, 1.4),
        );
        text(
          c,
          detailed
              ? (sections == 1
                    ? bi('Bath', 'حمام')
                    : bi('Bath ${i + 1}', 'حمام ${i + 1}'))
              : bi('$baths baths', '$baths حمامات'),
          section.center + const Offset(0, 14),
          section.width - 4,
          size: narrow ? 10 : 12,
          strong: true,
        );
      }
    }
    if (use == 'kitchen') {
      final counter = Rect.fromLTWH(
        inside.left + 4,
        inside.top + 5,
        inside.width - 8,
        33,
      );
      c.drawRect(counter, fill(const Color(0xffe6ede8)));
      c.drawRect(counter, pen(wall));
      final sink = Rect.fromLTWH(counter.left + 9, counter.top + 5, 28, 20);
      c.drawRRect(
        RRect.fromRectAndRadius(sink, const Radius.circular(4)),
        pen(wall),
      );
      for (final dx in [12.0, 25.0]) {
        for (final dy in [9.0, 23.0]) {
          c.drawCircle(
            Offset(counter.right - dx, counter.top + dy),
            4,
            pen(wall),
          );
        }
      }
      text(c, ui('مطبخ'), inside.center, inside.width, strong: true, size: 19);
    } else if (use != 'residential' || unknown || slots == 0) {
      text(
        c,
        ui(use != 'residential' ? 'وحدة خدمات' : 'عدد السراير غير مسجّل'),
        inside.center,
        inside.width - 8,
        strong: true,
        size: 15,
      );
    } else {
      final cols = narrow
          ? math.min(2, slots)
          : math.min(4, (slots / 2).ceil());
      final rows = (slots / cols).ceil();
      const gap = 6.0;
      final w = (inside.width - (cols + 1) * gap) / cols,
          h = (inside.height - (rows + 1) * gap) / rows;
      for (var i = 0; i < slots; i++) {
        final x = inside.right - gap - w / 2 - (i % cols) * (w + gap);
        final top = inside.top + gap + (i ~/ cols) * (h + gap);
        final occupied = i < names.length;
        final color = occupied
            ? const Color(0xff2b6652)
            : pending
            ? const Color(0xff896321)
            : const Color(0xff536c60);
        final bed = Rect.fromCenter(
          center: Offset(x, top + (h - 16) / 2),
          width: math.min(w - 4, 70),
          height: math.min(h - 18, 34),
        );
        final rr = RRect.fromRectAndRadius(bed, const Radius.circular(3));
        c.drawRRect(
          rr,
          fill(
            occupied
                ? const Color(0xffdaeee3)
                : pending
                ? const Color(0xfffbefd8)
                : Colors.white,
          ),
        );
        c.drawRRect(rr, pen(color, 1.5));
        final pillow = Rect.fromLTWH(
          bed.left + 3,
          bed.top + 3,
          math.min(11, bed.width * .22),
          bed.height - 6,
        );
        c.drawRRect(
          RRect.fromRectAndRadius(pillow, const Radius.circular(3)),
          pen(color),
        );
        final fold = pillow.right + 5;
        c.drawLine(
          Offset(fold, bed.top + 1),
          Offset(fold, bed.bottom - 1),
          pen(color),
        );
        text(
          c,
          '${first + i + 1}',
          Offset((fold + bed.right) / 2, bed.center.dy),
          bed.right - fold,
          size: 12,
          color: color,
          strong: true,
        );
        text(
          c,
          occupied
              ? names[i]
              : pending
              ? ui('غير مؤكد')
              : bi('Empty bed', 'سرير فاضي'),
          Offset(x, top + h - 6),
          w,
          color: color,
          size: 11,
          strong: occupied,
        );
      }
    }
    c.drawRect(room, pen(wall, 3.5));
    final doorX = room.left + 10;
    const door = 22.0;
    c.drawLine(
      Offset(doorX, room.bottom),
      Offset(doorX + door, room.bottom),
      pen(Colors.white, 4),
    );
    c.drawLine(
      Offset(doorX, room.bottom),
      Offset(doorX, room.bottom - door),
      pen(wall, 1.4),
    );
    c.drawArc(
      Rect.fromCircle(center: Offset(doorX, room.bottom), radius: door),
      -math.pi / 2,
      math.pi / 2,
      false,
      pen(controlBorder),
    );
    for (final x in [
      room.left + room.width * .23,
      room.left + room.width * .72,
    ]) {
      c.drawLine(
        Offset(x - 12, room.top),
        Offset(x + 12, room.top),
        pen(const Color(0xff99bac0), 4),
      );
    }
  }

  @override
  bool shouldRepaint(_InteriorPainter old) =>
      old.english != english ||
      old.names != names ||
      old.slots != slots ||
      old.first != first ||
      old.pending != pending ||
      old.length != length ||
      old.baths != baths ||
      old.use != use ||
      old.narrow != narrow ||
      old.unknown != unknown;
}
