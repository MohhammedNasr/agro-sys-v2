part of 'finance.dart';

/// A local what-if calculation. No journal actions or period changes are
/// available from this dialog.
Future<void> showAssetForecast(
  BuildContext context, {
  required Data body,
  required int scale,
  required String currency,
}) => showDialog<void>(
  context: context,
  useRootNavigator: false,
  builder: (_) => _ForecastDialog(body, scale, currency),
);

class _ForecastDialog extends StatefulWidget {
  const _ForecastDialog(this.body, this.scale, this.currency);
  final Data body;
  final int scale;
  final String currency;
  @override
  State<_ForecastDialog> createState() => _ForecastDialogState();
}

class _ForecastDialogState extends State<_ForecastDialog>
    with _FinanceFields<_ForecastDialog>, _FinanceTable {
  late String cost, residual, life, service;
  late int elapsed;
  late BigInt reserve;
  bool remaining = false;
  AssetMethod method = AssetMethod.straightLine;
  AssetProrate prorate = AssetProrate.fullMonth;
  List<AssetForecastMonth>? result;
  String? error;
  int page = 0;
  static const pageSize = 12;

  String format(BigInt amount) => money(amount, widget.scale);
  String month(AssetForecastMonth row) => dayKey(row.month).substring(0, 7);
  String methodName(AssetMethod value) => switch (value) {
    AssetMethod.straightLine => bi('Straight-line', 'القسط الثابت'),
    AssetMethod.doubleDeclining => bi(
      'Double-declining balance',
      'الرصيد المتناقص المضاعف',
    ),
  };

  @override
  void initState() {
    super.initState();
    final b = widget.body;
    cost = b['cost'] == null ? '' : money(b['cost'], widget.scale);
    residual = money(b['residual'] ?? '0', widget.scale);
    life = b['life'] ?? '';
    service = b['depreciationStart'] ?? b['day'] ?? dayKey(DateTime.now());
    elapsed = b['months'] ?? 0;
    reserve = BigInt.tryParse('${b['accumulated']}') ?? BigInt.zero;
    remaining = elapsed > 0;
    if (b.isNotEmpty) calculate();
  }

  void clearResult() {
    result = null;
    error = null;
    page = 0;
  }

  void calculate() {
    clearResult();
    final date = western(service.trim());
    final start = DateTime.tryParse(date);
    if (start == null ||
        dayKey(start) != date ||
        start.year < 1900 ||
        start.year > 2999) {
      error = bi(
        'Enter the in-service date as YYYY-MM-DD.',
        'أدخل تاريخ الخدمة بصيغة YYYY-MM-DD.',
      );
      return;
    }
    try {
      result = assetForecast(
        cost: minor(cost.trim(), widget.scale),
        residual: minor(residual.trim(), widget.scale),
        inService: start,
        lifeMonths: int.tryParse(western(life.trim())) ?? 0,
        monthsUsed: remaining ? elapsed : 0,
        accumulated: remaining ? reserve : null,
        method: method,
        prorate: prorate,
      );
    } on FormatException {
      error = bi(
        'Check the amount and currency decimal places.',
        'راجع المبلغ وعدد المنازل العشرية للعملة.',
      );
    } on ArgumentError {
      error = bi(
        'Enter a life of 1–999 months and a cost greater than the residual value. Check any depreciation already recorded.',
        'أدخل عمراً من ١ إلى ٩٩٩ شهراً وتكلفة أكبر من القيمة التخريدية. راجع الإهلاك المسجل سابقاً.',
      );
    }
  }

  Widget choices<T>(
    String label,
    Map<T, String> options,
    T selected,
    ValueChanged<T> onChanged,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final entry in options.entries)
            Semantics(
              selected: entry.key == selected,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  backgroundColor: entry.key == selected ? financeSoft : null,
                ),
                onPressed: () => setState(() {
                  clearResult();
                  onChanged(entry.key);
                }),
                child: Text(
                  entry.key == selected ? '✓  ${entry.value}' : entry.value,
                ),
              ),
            ),
        ],
      ),
    ],
  );

  Widget schedule(List<AssetForecastMonth> rows) {
    if (rows.isEmpty) {
      return Text(
        bi(
          'Fully depreciated. No remaining charges.',
          'اكتمل الإهلاك ولا توجد أقساط متبقية.',
        ),
      );
    }
    final slice = rows.skip(page * pageSize).take(pageSize);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 24,
          runSpacing: 12,
          children: [
            RecordValue(
              label: bi('First month', 'الشهر الأول'),
              value: month(rows.first),
              identifier: true,
            ),
            RecordValue(
              label: bi('Last month', 'الشهر الأخير'),
              value: month(rows.last),
              identifier: true,
            ),
            RecordValue(
              label: bi('Projected depreciation', 'الإهلاك المتوقع'),
              value: format(
                rows.last.accumulated - (remaining ? reserve : BigInt.zero),
              ),
              identifier: true,
            ),
            RecordValue(
              label: bi(
                'Closing net book value',
                'صافي القيمة الدفترية الختامية',
              ),
              value: format(rows.last.nbv),
              identifier: true,
            ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton(
              onPressed: page > 0 ? () => setState(() => page--) : null,
              child: Text(bi('Previous', 'السابق')),
            ),
            Text(
              '${page * pageSize + 1}–${page * pageSize + slice.length} / ${rows.length}',
              textDirection: TextDirection.ltr,
            ),
            OutlinedButton(
              onPressed: (page + 1) * pageSize < rows.length
                  ? () => setState(() => page++)
                  : null,
              child: Text(bi('Next', 'التالي')),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _table(
          [
            bi('Month', 'الشهر'),
            bi('Depreciation', 'الإهلاك'),
            bi('Accumulated', 'مجمع الإهلاك'),
            bi('Net book value', 'صافي القيمة الدفترية'),
            bi('Method', 'الطريقة'),
          ],
          [
            for (final row in slice)
              [
                Text(month(row), textDirection: TextDirection.ltr),
                for (final amount in [
                  row.depreciation,
                  row.accumulated,
                  row.nbv,
                ])
                  Text(format(amount), textDirection: TextDirection.ltr),
                Text(methodName(row.method)),
              ],
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    void close() => Navigator.of(context).pop();
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 990, maxHeight: 800),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PopupHeading(
                title: bi('Depreciation preview', 'معاينة الإهلاك'),
                onClose: close,
              ),
              const SizedBox(height: 12),
              if (widget.body['number'] != null)
                RecordValue(
                  label: bi('Asset number', 'رقم الأصل'),
                  value: widget.body['number'],
                  identifier: true,
                ),
              Text(
                bi(
                  'What-if calculations only. No entries will be saved. Posting uses full-month straight-line depreciation.',
                  'للمحاكاة فقط. لن تُحفظ قيود. يستخدم الترحيل القسط الثابت عن شهر كامل.',
                ),
              ),
              if (elapsed > 0) ...[
                const SizedBox(height: 12),
                choices(
                  bi('Projection basis', 'أساس المحاكاة'),
                  {
                    true: bi('Remaining schedule', 'الأقساط المتبقية'),
                    false: bi(
                      'Recalculate from service date',
                      'المحاكاة من تاريخ الخدمة',
                    ),
                  },
                  remaining,
                  (value) {
                    remaining = value;
                    if (remaining) {
                      method = AssetMethod.straightLine;
                      prorate = AssetProrate.fullMonth;
                    }
                  },
                ),
                if (remaining)
                  Text(
                    bi(
                      'Recorded months $elapsed · Reserve ${format(reserve)} ${widget.currency}',
                      'الأشهر المسجلة $elapsed · المجمع ${format(reserve)} ${widget.currency}',
                    ),
                  ),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 16,
                children: [
                  _text(
                    "${bi('Cost', 'التكلفة')} (${widget.currency})",
                    cost,
                    (v) {
                      cost = v;
                      clearResult();
                    },
                    numeric: true,
                    width: 210,
                    max: 16,
                  ),
                  _text(
                    bi('Residual value', 'القيمة التخريدية'),
                    residual,
                    (v) {
                      residual = v;
                      clearResult();
                    },
                    numeric: true,
                    width: 210,
                    max: 16,
                  ),
                  _text(
                    bi('Life in months', 'العمر بالأشهر'),
                    life,
                    (v) {
                      life = v;
                      clearResult();
                    },
                    numeric: true,
                    width: 185,
                    max: 3,
                  ),
                  _text(
                    bi('In-service date', 'تاريخ الخدمة'),
                    service,
                    (v) => setState(() {
                      service = v;
                      clearResult();
                    }),
                    locked: remaining,
                    width: 205,
                    max: 10,
                  ),
                ],
              ),
              if (!remaining) ...[
                const SizedBox(height: 16),
                choices(
                  bi('Method', 'الطريقة'),
                  {for (final m in AssetMethod.values) m: methodName(m)},
                  method,
                  (v) => method = v,
                ),
                if (method == AssetMethod.doubleDeclining)
                  Text(
                    bi(
                      'Switches to straight-line when that charge is higher or equal.',
                      'تتحول المحاكاة إلى القسط الثابت عندما يصبح أكبر من القسط المتناقص أو مساوياً له.',
                    ),
                  ),
                const SizedBox(height: 12),
                choices(
                  bi('First period convention', 'قاعدة بدء الإهلاك'),
                  {
                    AssetProrate.fullMonth: bi('Full month', 'شهر كامل'),
                    AssetProrate.midMonth: bi('Mid-month', 'منتصف الشهر'),
                    AssetProrate.followingMonth: bi(
                      'Following month',
                      'الشهر التالي',
                    ),
                  },
                  prorate,
                  (v) => prorate = v,
                ),
              ],
              const SizedBox(height: 12),
              ActionFooter(
                actions: [
                  OutlinedButton(
                    onPressed: close,
                    child: Text(bi('Close', 'إغلاق')),
                  ),
                  FilledButton(
                    onPressed: () => setState(calculate),
                    child: Text(bi('Calculate', 'احسب')),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error!,
                    style: const TextStyle(color: _financeError),
                  ),
                ),
              if (result != null) schedule(result!),
            ],
          ),
        ),
      ),
    );
  }
}
