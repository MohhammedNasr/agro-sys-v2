part of 'installations.dart';

typedef _IntakeStage = ({String title, String short, List<_FieldSpec> fields});
_FieldSpec _text(String key, String label) =>
    (key: key, label: label, type: _FieldType.text);
_FieldSpec _notes(String key, String label) =>
    (key: key, label: label, type: _FieldType.notes);
_FieldSpec _dateField(String key, String label) =>
    (key: key, label: label, type: _FieldType.date);
_FieldSpec _flag(String key, String label) =>
    (key: key, label: label, type: _FieldType.flag);

final _intakeStages = <_IntakeStage>[
  (
    title: 'بيانات البيفوت',
    short: 'البيانات',
    fields: [
      _text('zone', 'الزون'),
      _text('pad', 'رقم الجهاز / القاعدة'),
      _text('code', 'كود النقطة'),
      _text('sector', 'القطاع'),
      _text('contractor', 'مقاول التركيب'),
    ],
  ),
  (
    title: 'حالة القاعدة',
    short: 'القاعدة',
    fields: [
      _flag('pad_exists', 'وجود القاعدة'),
      _flag('pad_fit', 'صلاحية القاعدة للتركيب'),
      _notes('pad_notes', 'ملاحظات القاعدة'),
    ],
  ),
  (
    title: 'حالة النقل',
    short: 'النقل',
    fields: [
      _flag('transported', 'وصول أجزاء البيفوت إلى النقطة'),
      _dateField('transport_on', 'تاريخ النقل'),
    ],
  ),
  (
    title: 'موقف التركيب',
    short: 'التركيب',
    fields: [
      _flag('installed', 'تأكيد التركيب الميكانيكي'),
      _dateField('installed_on', 'تاريخ التركيب الفعلي'),
      _text('serial', 'الرقم التسلسلي (SN)'),
      _flag('prepared', 'التجهيز'),
      _flag('cage', 'التقفيص'),
      _flag('axle', 'الدنجلة'),
      _flag('electrical', 'الكهرباء'),
      _flag('held', 'إيقاف بتوجيه مستقبل مصر'),
      _notes('remarks', 'ملاحظات التركيب'),
    ],
  ),
  (
    title: 'فحص Checklist',
    short: 'Checklist',
    fields: [
      _text('checklist', 'حالة Checklist'),
      _dateField('checklist_on', 'تاريخ التشيك'),
      _text('supervisor', 'المشرف'),
      _flag('check_dry', 'الاختبار الجاف'),
      _flag('check_wet', 'اختبار المياه'),
      _notes('checklist_notes', 'ملاحظات Checklist'),
    ],
  ),
  (
    title: 'فحص Zimmatic',
    short: 'Zimmatic',
    fields: [
      _text('zimmatic', 'حالة فحص Zimmatic'),
      _dateField('zimmatic_on', 'تاريخ فحص وتسليم Zimmatic'),
      _text('zim_inspector', 'المسؤول عن الفحص'),
      _flag('zim_dry', 'الاختبار الجاف'),
      _dateField('zim_dry_on', 'تاريخ الاختبار الجاف'),
      _flag('zim_wet', 'اختبار المياه'),
      _dateField('zim_wet_on', 'تاريخ اختبار المياه'),
      _notes('zim_notes', 'ملاحظات Zimmatic'),
    ],
  ),
  (
    title: 'فحص واستلام جهاز مستقبل مصر',
    short: 'مستقبل مصر',
    fields: [
      _flag('foe_inspected', 'حالة الفحص'),
      _dateField('foe_on', 'تاريخ محضر الاستلام الموقّع'),
      _text('committee', 'أقسام لجنة مستقبل مصر'),
      _text('ug_members', 'أفراد UG'),
      _text('zimmatic_members', 'أفراد Zimmatic'),
      _flag('foe_dry', 'الاختبار الجاف'),
      _dateField('foe_dry_on', 'تاريخ الاختبار الجاف'),
      _flag('foe_wet', 'اختبار المياه'),
      _dateField('foe_wet_on', 'تاريخ اختبار المياه'),
      _notes('foe_notes', 'ملاحظات المحضر'),
      _notes('issues', 'النواقص أو المشاكل (بند في كل سطر)'),
    ],
  ),
  (
    title: 'تسليم COICO',
    short: 'COICO',
    fields: [
      _text('coico_batch', 'رقم دفعة COICO'),
      _text('coico_status', 'حالة دفعة COICO'),
      _dateField('coico_sent_on', 'تاريخ إرسال COICO'),
    ],
  ),
];

const _intakeSuggestions = {
  'zone': ['G', 'J', 'I', 'H', 'M', 'N', 'L', 'O', 'O1', 'O2', 'O3'],
  'sector': [
    'حسن علام',
    'الزاهى',
    'اينوفو',
    'صبح',
    'كونكرد',
    'سياك',
    'الخرافى',
  ],
  'contractor': [
    'ماتكو',
    'احمد قاسم',
    'الدوليه',
    'طنطا',
    'الديب',
    'شركة زايد',
    'المدثر',
  ],
  'coico_batch': ['Batch 1', 'Batch 2', 'Batch 3'],
};

const _intakeChoices = {
  'checklist': {'Done': 'تم', 'Pending': 'لم يتم'},
  'zimmatic': {'Done': 'تم', 'Pending': 'لم يتم'},
  'coico_status': {'Ready to be Sent': 'جاهز للإرسال', 'Sent': 'تم الإرسال'},
};

class _IntakeBody extends StatefulWidget {
  const _IntakeBody({
    super.key,
    required this.section,
    required this.heading,
    required this.footer,
    required this.feedback,
  });
  final Widget Function(int) section;
  final Widget heading, footer, feedback;
  @override
  State<_IntakeBody> createState() => _IntakeBodyState();
}

class _IntakeBodyState extends State<_IntakeBody> {
  final _body = ScrollController();
  final _bar = ScrollController();
  final _sections = List.generate(_intakeStages.length, (_) => GlobalKey());
  final _buttons = List.generate(_intakeStages.length, (_) => GlobalKey());
  int _active = 0;
  bool _jumping = false;

  @override
  void initState() {
    super.initState();
    _body.addListener(_track);
  }

  @override
  void dispose() {
    _body.dispose();
    _bar.dispose();
    super.dispose();
  }

  double _offset(int i) {
    final box = _sections[i].currentContext!.findRenderObject()!;
    return RenderAbstractViewport.of(box).getOffsetToReveal(box, 0).offset;
  }

  void _select(int i) {
    if (i == _active) return;
    setState(() => _active = i);
    final box = _buttons[i].currentContext?.findRenderObject();
    if (box != null && _bar.hasClients) {
      final target = RenderAbstractViewport.of(
        box,
      ).getOffsetToReveal(box, .5).offset;
      _bar.jumpTo(target.clamp(0.0, _bar.position.maxScrollExtent));
    }
  }

  void _track() {
    if (_jumping ||
        !_body.hasClients ||
        _sections.last.currentContext == null) {
      return;
    }
    if (_body.offset >= _body.position.maxScrollExtent - 1 &&
        _body.offset > 0) {
      _select(_sections.length - 1);
      return;
    }
    var index = 0;
    for (
      var i = 1;
      i < _sections.length && _offset(i) <= _body.offset + 8;
      i++
    ) {
      index = i;
    }
    _select(index);
  }

  void go(int i) {
    if (!_body.hasClients || _sections[i].currentContext == null) return;
    _jumping = true;
    _body.jumpTo(_offset(i).clamp(0.0, _body.position.maxScrollExtent));
    _select(i);
    _jumping = false;
  }

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 900, maxHeight: 790),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: widget.heading,
          ),
          SingleChildScrollView(
            controller: _bar,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              spacing: 6,
              children: [
                for (var i = 0; i < _intakeStages.length; i++)
                  Semantics(
                    key: _buttons[i],
                    selected: _active == i,
                    child: ChoiceChip(
                      label: Text(
                        '${_number(context, i + 1)}  ${_intakeStages[i].short}',
                      ),
                      selected: _active == i,
                      showCheckmark: false,
                      onSelected: (_) => go(i),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          widget.feedback,
          Expanded(
            child: LayoutBuilder(
              builder: (context, size) => Scrollbar(
                controller: _body,
                child: SingleChildScrollView(
                  key: const ValueKey('pivot-intake-scroll'),
                  controller: _body,
                  primary: false,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < _sections.length; i++)
                        Container(
                          key: _sections[i],
                          constraints: BoxConstraints(
                            minHeight: i == _sections.length - 1
                                ? size.maxHeight
                                : 0,
                          ),
                          padding: const EdgeInsets.only(top: 16, bottom: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Semantics(
                                header: true,
                                child: Text(
                                  ui(_intakeStages[i].title),
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                              ),
                              const SizedBox(height: 16),
                              widget.section(i),
                              if (i < _sections.length - 1)
                                const Divider(height: 8),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          widget.footer,
        ],
      ),
    ),
  );
}

class _IntakeCertificate extends StatefulWidget {
  const _IntakeCertificate({
    required this.client,
    required this.contract,
    required this.metadata,
    required this.attached,
    required this.editable,
    required this.canReselect,
    required this.onChange,
  });
  final SupabaseClient client;
  final String contract;
  final _Record metadata;
  final bool attached, editable, canReselect;
  final void Function(_Record?, String?) onChange;
  @override
  State<_IntakeCertificate> createState() => _IntakeCertificateState();
}

class _IntakeCertificateState extends State<_IntakeCertificate> {
  final _search = TextEditingController();
  List<_Record> _rows = [];
  int _sequence = 0;
  Timer? _timer;
  String? _error;
  String? _bytes;
  bool _busy = false;
  _Record get covered => _record(widget.metadata['covered']);
  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> pick() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final f = (await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
        withData: true,
      ))?.files.single;
      if (!mounted || f == null) return;
      final mime = {
        'pdf': 'application/pdf',
        'jpg': 'image/jpeg',
        'jpeg': 'image/jpeg',
        'png': 'image/png',
      }[f.extension?.toLowerCase()];
      if (f.bytes == null ||
          f.size < 1 ||
          f.size > 5 * 1024 * 1024 ||
          mime == null) {
        setState(() => _error = 'اختر ملف PDF أو صورة حتى ٥ ميجابايت.');
        return;
      }
      if (!widget.editable && f.name != widget.metadata['filename']) {
        setState(() => _error = 'اختر ملف الشهادة الأصلي لإعادة المحاولة.');
        return;
      }
      final bytes = base64Encode(f.bytes!);
      setState(() {
        _bytes = bytes;
        _error = null;
      });
      widget.onChange({
        'filename': f.name,
        'mime': mime,
        'covered': covered,
      }, bytes);
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر فتح ملف الشهادة.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void search(String value) {
    _timer?.cancel();
    final generation = ++_sequence;
    setState(() {
      _rows = [];
      _error = null;
    });
    if (value.trim().isEmpty) return;
    _timer = Timer(const Duration(milliseconds: 200), () async {
      try {
        final response = await widget.client.rpc(
          'install_page',
          params: {
            'p_contract': widget.contract,
            'p_search': value.trim(),
            'p_filter': 'commissioned',
            'p_zone': null,
            'p_contractor': null,
            'p_from': null,
            'p_to': null,
            'p_offset': 0,
            'p_limit': 8,
          },
        );
        if (mounted && generation == _sequence) {
          setState(() => _rows = _records(_record(response)['rows']));
        }
      } catch (_) {
        if (mounted && generation == _sequence) {
          setState(() => _error = 'تعذّر البحث عن النقطة.');
        }
      }
    });
  }

  void setCovered(_Record next) {
    widget.onChange({...widget.metadata, 'covered': next}, _bytes);
    _search.clear();
    search('');
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 8,
    children: [
      OutlinedButton.icon(
        onPressed:
            !widget.canReselect ||
                _busy ||
                (!widget.editable && widget.attached)
            ? null
            : pick,
        icon: const Icon(Icons.attach_file),
        label: Text(
          ui(
            widget.metadata.isEmpty
                ? 'إرفاق شهادة COICO الموقّعة'
                : widget.attached
                ? _value(widget.metadata['filename'])
                : 'إعادة اختيار ${widget.metadata['filename']}',
          ),
        ),
      ),
      if (widget.metadata.isNotEmpty) ...[
        Text(
          ui('النقاط المشمولة: البيفوت الحالي'),
          style: Theme.of(context).textTheme.labelLarge,
        ),
        if (widget.editable)
          TextField(
            controller: _search,
            decoration: _installationInput('بحث عن بيفوت آخر تشمله الشهادة'),
            onChanged: search,
          ),
        for (final row in _rows.where((r) => !covered.containsKey(r['id'])))
          OutlinedButton.icon(
            icon: const Icon(Icons.add),
            label: Text(_value(row['code'])),
            onPressed: !widget.editable
                ? null
                : () =>
                      setCovered({...covered, _value(row['id']): row['code']}),
          ),
        Wrap(
          spacing: 8,
          children: [
            for (final entry in covered.entries)
              InputChip(
                label: Text(_value(entry.value)),
                onDeleted: !widget.editable
                    ? null
                    : () => setCovered(Map.of(covered)..remove(entry.key)),
              ),
          ],
        ),
        if (widget.editable)
          TextButton(
            onPressed: () {
              _bytes = null;
              _search.clear();
              search('');
              widget.onChange(null, null);
            },
            child: Text(ui('إزالة الشهادة')),
          ),
      ],
      if (_error != null)
        Text(
          ui(_error!),
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
    ],
  );
}
