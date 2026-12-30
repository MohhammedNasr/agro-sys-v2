import 'dart:convert';
import 'dart:typed_data';
import 'dart:math' as math;
import 'package:barcode/barcode.dart' as bc;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../core/design.dart';
import '../core/finance.dart' show Data, western;

// This physical estimate is independent of the accounting book.
const estimatedLifeKey = 'extra:العمر المتوقع|number|سنة';

String catalogStatus(String? value) => switch (value) {
  'pending' => bi('Under review', 'قيد المراجعة'),
  'rejected' => bi('Needs correction', 'مطلوب تعديل'),
  'active' => bi('Added', 'تمت الإضافة'),
  'deleted' => bi('Deleted', 'محذوف'),
  'disabled' => bi('Inactive', 'غير نشط'),
  _ => bi('All statuses', 'كل الحالات'),
};

String catalogName(Data p, bool asset) =>
    [
          if (asset)
            p['description']
          else ...[
            p['name'],
            p['color'],
            p['specification'],
          ],
        ]
        .whereType<String>()
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .join(' · ');

bool sharedAssetLabel(Data p) =>
    p['assetTracking'] == 'quantity' ||
    (p['assetTracking'] == null &&
        ((p['serial'] ?? '') == '' ||
            (int.tryParse('${p['units']}') ?? 1) > 1));

String labelValue(Data p, bool asset) {
  if (asset && (p['sharedBarcode'] ?? '').toString().trim().isNotEmpty) {
    return p['sharedBarcode'].toString().trim();
  }
  final code = (p[asset ? 'serial' : 'barcode'] ?? '').toString().trim();
  final value = code.isNotEmpty
      ? code
      : (p[asset ? 'number' : 'code'] ?? '').toString().trim();
  return asset ? value : value.toUpperCase();
}

// Limit linear labels to a size with legible bars on a desktop printer.
bool printableCode(String value) =>
    RegExp(r'^[ -~]{1,24}$').hasMatch(value) &&
    bc.Barcode.code128().isValid(value);

class _Bars extends CustomPainter {
  const _Bars(this.code);
  final String code;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.black;
    for (final bar
        in bc.Barcode.code128()
            .make(code, width: size.width, height: size.height, drawText: false)
            .whereType<bc.BarcodeBar>()) {
      if (bar.black) {
        canvas.drawRect(
          Rect.fromLTWH(bar.left, bar.top, bar.width, bar.height),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Bars oldDelegate) => oldDelegate.code != code;
}

class BarcodePreview extends StatelessWidget {
  const BarcodePreview(this.value, {super.key});
  final String value;
  @override
  Widget build(BuildContext context) {
    if (value.isEmpty) return const SizedBox.shrink();
    if (!printableCode(value)) {
      return Text(
        bi(
          'Use up to 24 Latin characters or digits for a barcode label.',
          'لطباعة الملصق استخدم حتى 24 حرفًا إنجليزيًا أو رقمًا.',
        ),
      );
    }
    return Center(
      child: Semantics(
        label: value,
        image: true,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 310),
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          child: Column(
            children: [
              SizedBox(
                width: double.infinity,
                height: 46,
                child: CustomPaint(painter: _Bars(value)),
              ),
              const SizedBox(height: 4),
              Text(
                value,
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                  color: Colors.black,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<Uint8List> buildLabelPdf({
  required String value,
  required String title,
  required int copies,
  bool roll = false,
}) async {
  if (!printableCode(value) || copies < 1 || copies > 1000) {
    throw ArgumentError('label');
  }
  final document = pw.Document();
  const mm = PdfPageFormat.mm;
  final font = pw.Font.ttf(
    await rootBundle.load(
      'assets/fonts/noto-sans-arabic-ui/NotoSansArabicUI.ttf',
    ),
  );
  final latin = pw.Font.ttf(await rootBundle.load('assets/fonts/DMSans.ttf'));
  final rtl = RegExp(r'[\u0600-\u06ff]').hasMatch(title);
  final symbol = bc.Barcode.code128();
  // Fixed rows avoid dropping the last column when 3 × 64 mm rounds
  // beyond the available width in PDF points.
  final columns = roll ? 1 : 3;
  final perPage = roll ? 1 : 24;
  for (int offset = 0; offset < copies; offset += perPage) {
    final n = math.min(copies - offset, perPage);
    document.addPage(
      pw.Page(
        pageFormat: roll
            ? const PdfPageFormat(64 * mm, 34 * mm)
            : PdfPageFormat.a4,
        margin: pw.EdgeInsets.symmetric(
          horizontal: roll ? 0 : 9 * mm,
          vertical: roll ? 0 : 12 * mm,
        ),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            for (int start = 0; start < n; start += columns)
              pw.Row(
                children: List.generate(
                  math.min(n - start, columns),
                  (_) => pw.Container(
                    width: 64 * mm,
                    height: 34 * mm,
                    alignment: pw.Alignment.center,
                    decoration: roll
                        ? null
                        : pw.BoxDecoration(
                            border: pw.Border.all(
                              color: PdfColors.grey400,
                              width: 0.35,
                            ),
                          ),
                    child: pw.Column(
                      mainAxisSize: pw.MainAxisSize.min,
                      children: [
                        pw.SizedBox(
                          width: 55 * mm,
                          height: 7 * mm,
                          child: pw.FittedBox(
                            fit: pw.BoxFit.scaleDown,
                            child: pw.Text(
                              title.replaceAll(RegExp(r'\s+'), ' '),
                              textDirection: rtl
                                  ? pw.TextDirection.rtl
                                  : pw.TextDirection.ltr,
                              style: pw.TextStyle(
                                font: rtl ? font : latin,
                                fontFallback: [latin, font],
                                fontSize: 10,
                              ),
                            ),
                          ),
                        ),
                        pw.SizedBox(height: 1.5 * mm),
                        pw.BarcodeWidget(
                          data: value,
                          barcode: symbol,
                          drawText: false,
                          width: 52 * mm,
                          height: 13 * mm,
                        ),
                        pw.SizedBox(height: 1.4 * mm),
                        pw.Text(
                          value,
                          style: pw.TextStyle(
                            font: latin,
                            fontSize: 10,
                            letterSpacing: 0.7,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
  return document.save();
}

Future<bool> saveCatalogFile(String name, Uint8List bytes) async {
  final path = await FilePicker.platform.saveFile(
    fileName: name,
    bytes: bytes,
    type: FileType.custom,
    allowedExtensions: [name.split('.').last],
  );
  return kIsWeb || path != null;
}

Future<void> showCatalogLabel(BuildContext context, Data p, bool asset) async {
  final code = labelValue(p, asset);
  final name = catalogName(p, asset);
  bool busy = false, roll = false;
  final shared = asset && sharedAssetLabel(p);
  String copies = shared
          ? (int.tryParse('${p['units']}') ?? 1).clamp(1, 1000).toString()
          : '1',
      error = '';
  final done = await showWorkspaceDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, refresh) {
        Future<void> export() async {
          if (busy) return;
          final count = int.tryParse(western(copies)) ?? 0;
          if (count < 1 || count > 1000) {
            refresh(
              () => error = bi('Enter 1 to 1000', 'أدخل عددًا من 1 إلى 1000'),
            );
            return;
          }
          refresh(() {
            busy = true;
            error = '';
          });
          try {
            final pdf = await buildLabelPdf(
              value: code,
              title: name,
              copies: count,
              roll: roll,
            );
            if (!ctx.mounted) return;
            final saved = await saveCatalogFile(
              'AgroNova-${code.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}.pdf',
              pdf,
            );
            if (!ctx.mounted) return;
            if (saved) {
              Navigator.pop(ctx, true);
              return;
            }
            refresh(() => busy = false);
          } catch (_) {
            if (ctx.mounted) {
              refresh(() {
                busy = false;
                error = bi(
                  'Could not save. Try again.',
                  'تعذّر حفظ الملف. حاول مرة أخرى.',
                );
              });
            }
          }
        }

        return PopScope(
          canPop: !busy,
          child: Dialog(
            insetPadding: const EdgeInsets.all(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PopupHeading(
                      title: bi('Print barcode', 'طباعة الباركود'),
                      translateTitle: false,
                      onClose: busy ? null : () => Navigator.pop(ctx),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      name,
                      textAlign: TextAlign.center,
                      style: Theme.of(ctx).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    BarcodePreview(code),
                    if (printableCode(code)) ...[
                      const SizedBox(height: 16),
                      if (!asset || shared)
                        TextFormField(
                          key: const ValueKey('label-copies'),
                          initialValue: copies,
                          enabled: !busy,
                          keyboardType: TextInputType.number,
                          onChanged: (v) => refresh(() => copies = v),
                          decoration: InputDecoration(
                            labelText: bi(
                              'Labels (1–1000)',
                              'عدد الملصقات (1–1000)',
                            ),
                          ),
                        ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<bool>(
                        initialValue: false,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: bi('Paper', 'الورق'),
                        ),
                        items: [
                          DropdownMenuItem(
                            value: false,
                            child: Text(
                              bi(
                                'A4 · 24 per sheet',
                                'A4 · 24 ملصقًا في الورقة',
                              ),
                            ),
                          ),
                          DropdownMenuItem(
                            value: true,
                            child: Text(
                              bi('Roll · 64 × 34 mm', 'رول · 64 × 34 مم'),
                            ),
                          ),
                        ],
                        onChanged: busy
                            ? null
                            : (v) => refresh(() => roll = v!),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        shared
                            ? bi(
                                'These copies use the same barcode. Print up to 1000 at a time at actual size.',
                                'كل الملصقات بنفس الباركود. اطبع لحد ١٠٠٠ ملصق في المرة بالحجم الفعلي.',
                              )
                            : asset
                            ? bi(
                                'One label for this asset. Print at 100%.',
                                'ملصق واحد لهذا الأصل. اطبع بالحجم الفعلي 100٪.',
                              )
                            : bi(
                                'Identical copies. Stock is unchanged. Print at 100%.',
                                'نسخ بنفس الباركود دون تغيير الرصيد. اطبع بالحجم الفعلي 100٪.',
                              ),
                      ),
                      if (error.isNotEmpty)
                        Text(
                          error,
                          style: TextStyle(
                            color: Theme.of(ctx).colorScheme.error,
                          ),
                        ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: busy ? null : export,
                        icon: const Icon(Icons.file_download_outlined),
                        label: Text(
                          busy
                              ? bi('Preparing…', 'جارٍ التجهيز…')
                              : bi('Export PDF', 'تصدير PDF'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
  if (done == true && context.mounted) {
    showFeedback(context, bi('Label PDF saved', 'تم تصدير الملصقات'));
  }
}

Uint8List catalogCsv(Iterable<Data> rows, bool asset) {
  final fields = <String, String>{
    if (asset) ...{
      'number': 'رقم الأصل',
      'description': 'اسم الأصل',
      'notes': 'وصف',
      'location': 'الموقع',
      'units': 'عدد الوحدات',
      'assetTracking': 'طريقة التسجيل',
      'labelValue': 'الباركود',
      'serial': 'الرقم المسلسل',
      'serialOrigin': 'مصدر الرقم',
      'tag': 'ملصق الأصل',
      'manufacturer': 'الشركة المصنعة',
      'model': 'الموديل',
      'employee': 'صاحب العهدة',
      'comments': 'ملاحظات',
    } else ...{
      'code': 'كود الصنف (SKU)',
      'name': 'اسم الصنف',
      'notes': 'وصف',
      'arabic': 'الاسم بالعربي',
      'color': 'اللون',
      'specification': 'المواصفات',
      'barcode': 'الباركود',
      'kind': 'استخدام الصنف',
      'uom': 'وحدة الصرف',
      'pack': 'عدد الوحدات في العبوة',
      'tracking': 'التتبع',
      'expires': 'إلزام الصلاحية',
    },
    'category': 'التصنيف',
    'type': 'النوع',
    'material': 'الخامة',
    'shape': 'الشكل',
    'length': 'الطول',
    'width': 'العرض',
    'height': 'الارتفاع',
    'diameter': 'القطر',
    'measure': 'وحدة القياس',
    'brand': 'الماركة',
    'color': 'اللون',
    'manufacturer': 'المصنع',
    'model': 'الموديل',
    'alias': 'اسم آخر',
    'thread': 'نوع السن',
    'power': 'القدرة',
    'ram': 'الذاكرة',
    'processor': 'المعالج',
    'storage': 'التخزين',
    'upholstery': 'التنجيد',
    if (asset) ...{
      'building': 'المبنى',
      'room': 'الغرفة',
      'department': 'الإدارة',
      'condition': 'الحالة الفعلية',
      'serviceDate': 'بداية التشغيل',
      'made': 'تاريخ الصنع',
      'expiresOn': 'الصلاحية',
      'warrantyMonths': 'مدة الضمان',
      'warrantyEnd': 'انتهاء الضمان',
    },
    for (final r in rows)
      for (final k in (r['payload'] as Map).keys)
        if (k.toString().startsWith('extra:'))
          k.toString(): k == estimatedLifeKey
              ? 'العمر المتوقع بالسنوات'
              : k.toString().substring(6).replaceAll('|', ' '),
  };
  final purchaseFields = {
    'supplier': 'المورد',
    'invoice': 'الفاتورة',
    'purchaseDate': 'تاريخ الشراء',
    'price': 'سعر الوحدة',
    'currency': 'العملة',
    'quantity': 'كمية الشراء',
    'orderRef': 'مرجع الشراء',
    'received': 'الاستلام',
    'bin': 'التخزين',
    'lot': 'الدفعة',
    'made': 'تاريخ الإنتاج',
    'expiryDate': 'تاريخ الصلاحية',
  };
  final maxLines = rows.fold<int>(
    0,
    (m, r) => math.max(m, (r['purchases'] as List? ?? []).length),
  );
  final extra = <String, String>{
    if (!asset) ...{
      'quantity': 'الرصيد',
      'available': 'المتاح',
      'reserved': 'المحجوز',
      'expired': 'منتهي',
      'expiring': 'قرب الانتهاء',
    },
    'missing': 'بيانات ناقصة',
  };
  String cell(Object? value) {
    var s = (value ?? '').toString();
    if (RegExp(r'^\s*[=+\-@\t\r\n]').hasMatch(s)) s = "'$s";
    return '"${s.replaceAll('"', '""')}"';
  }

  String line(Iterable<Object?> fields) => fields.map(cell).join(',');
  return utf8.encode(
    '\ufeff${[
      line(['#', 'الحالة', ...fields.values, ...extra.values, for (var i = 0; i < maxLines; i++)
        for (final f in purchaseFields.values) '$f ${i + 1}', 'تاريخ التسجيل', 'آخر تحديث']),
      for (final row in rows) line([row['id'], catalogStatus(row['status']), for (final k in fields.keys) switch (k) {
            'labelValue' => labelValue(row['payload'], true),
            'assetTracking' => sharedAssetLabel(row['payload']) ? 'بالكمية' : 'بالرقم المسلسل',
            _ => row['payload'][k],
          }, for (final k in extra.keys) row[k], for (var i = 0; i < maxLines; i++)
          for (final k in purchaseFields.keys) i < (row['purchases'] as List? ?? []).length ? row['purchases'][i][k] : '', row['submitted_at'], row['updated_at']]),
    ].join('\r\n')}\r\n',
  );
}
