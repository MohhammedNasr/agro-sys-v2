import 'dart:async';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../core/design.dart';

const _types = {
  'pdf': 'application/pdf',
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
};

Future<void> openInstallationDocument(
  BuildContext context,
  SupabaseClient client,
  String contractId,
  String documentId,
) async {
  try {
    final doc =
        await client.rpc(
              'install_document',
              params: {'p_contract': contractId, 'p_document': documentId},
            )
            as Map;
    final bytes = base64.decode(
      (doc['base64'] as String).replaceAll(RegExp(r'\s'), ''),
    );
    await FilePicker.platform.saveFile(
      dialogTitle: 'حفظ نسخة من المستند',
      fileName: doc['filename'] as String,
      bytes: bytes,
    );
  } catch (_) {
    if (context.mounted) {
      showFeedback(context, 'تعذّر حفظ المستند. حاول مرة أخرى.', error: true);
    }
  }
}

Future<void> uploadInstallationDocument(
  BuildContext context,
  SupabaseClient client,
  String contractId,
  String pivotId,
  String code,
  bool coico,
) async {
  final saved = await showWorkspaceDialog<bool>(
    context: context,
    builder: (_) => _Upload(
      client: client,
      contract: contractId,
      id: pivotId,
      code: code,
      coico: coico,
    ),
  );
  if (saved == true && context.mounted) {
    showFeedback(
      context,
      coico
          ? 'تم تسجيل استلام الشهادة للنقاط المختارة'
          : 'تم إرفاق محضر الاستلام',
    );
  }
}

class _Upload extends StatefulWidget {
  const _Upload({
    required this.client,
    required this.contract,
    required this.id,
    required this.code,
    required this.coico,
  });
  final SupabaseClient client;
  final String contract, id, code;
  final bool coico;
  @override
  State<_Upload> createState() => _UploadState();
}

class _UploadState extends State<_Upload> {
  late final selected = <String, String>{widget.id: widget.code};
  PlatformFile? file;
  String query = '', error = '', searchError = '', request = const Uuid().v4();
  int revision = 0, offset = 0, total = 0;
  bool sending = false, searching = false;
  List<Map<String, dynamic>> rows = [];
  Timer? debounce;
  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  void search(String text, int start) {
    debounce?.cancel();
    final current = ++revision;
    setState(() {
      query = text.trim();
      offset = start;
      rows = [];
      total = 0;
      searchError = '';
      searching = query.isNotEmpty;
    });
    if (query.isEmpty) return;
    debounce = Timer(const Duration(milliseconds: 180), () async {
      try {
        final r = await widget.client.rpc(
          'install_page',
          params: {
            'p_contract': widget.contract,
            'p_search': query,
            'p_filter': 'commissioned',
            'p_zone': null,
            'p_contractor': null,
            'p_from': null,
            'p_to': null,
            'p_offset': start,
            'p_limit': 8,
          },
        );
        if (!mounted || current != revision) return;
        setState(() {
          rows = List<Map<String, dynamic>>.from(r['rows']);
          total = r['total'] as int;
          searching = false;
        });
      } catch (_) {
        if (mounted && current == revision) {
          setState(() {
            searchError = 'تعذّر البحث';
            searching = false;
          });
        }
      }
    });
  }

  Future<void> choose() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: _types.keys.toList(),
        withData: true,
      );
      if (!mounted || result == null) return;
      final f = result.files.single;
      if (f.bytes == null ||
          f.size <= 0 ||
          f.size > 5 * 1024 * 1024 ||
          !_types.containsKey(f.extension?.toLowerCase())) {
        setState(
          () => error = 'اختر ملف PDF أو صورة JPG أو PNG حتى ٥ ميجابايت',
        );
        return;
      }
      setState(() {
        file = f;
        error = '';
        request = const Uuid().v4();
      });
    } catch (_) {
      if (mounted) setState(() => error = 'تعذر فتح الملف');
    }
  }

  Future<void> submit() async {
    if (sending || file == null || selected.isEmpty) return;
    setState(() {
      sending = true;
      error = '';
    });
    try {
      await widget.client.rpc(
        'install_attach',
        params: {
          'p_contract': widget.contract,
          'p_request': request,
          'p_kind': widget.coico ? 'coico' : 'foe',
          'p_pivots': selected.keys.toList(),
          'p_filename': file!.name,
          'p_mime': _types[file!.extension!.toLowerCase()],
          'p_base64': base64Encode(file!.bytes!),
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          error =
              'تعذّر إرفاق الملف. تحقق من صلاحيتك وتاريخ المحضر لكل نقطة ثم أعد المحاولة.';
          sending = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: PopupHeading(
      title: widget.coico
          ? 'استلام شهادة COICO موقّعة'
          : 'إرفاق محضر مستقبل مصر',
      onClose: sending ? null : () => Navigator.pop(context),
    ),
    content: SizedBox(
      width: 490,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            OutlinedButton.icon(
              onPressed: sending ? null : choose,
              icon: const Icon(Icons.attach_file),
              label: Text(ui(file?.name ?? 'اختيار ملف PDF أو صورة')),
            ),
            Text(
              ui('النقاط المشمولة (${selected.length})'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final entry in selected.entries)
                  InputChip(
                    label: Text(entry.value, textDirection: TextDirection.ltr),
                    onDeleted: sending
                        ? null
                        : () => setState(() {
                            selected.remove(entry.key);
                            request = const Uuid().v4();
                          }),
                  ),
              ],
            ),
            TextField(
              enabled: !sending,
              onChanged: (text) => search(text, 0),
              decoration: InputDecoration(
                labelText: uiOpt('إضافة نقطة بالكود أو السيريال'),
                prefixIcon: Icon(Icons.search),
              ),
            ),
            if (searchError.isNotEmpty) Text(searchError),
            if (query.isNotEmpty &&
                !searching &&
                rows.isEmpty &&
                searchError.isEmpty)
              Text(ui('لا توجد نقطة مطابقة لها تاريخ محضر')),
            for (final row in rows)
              OutlinedButton.icon(
                onPressed: sending
                    ? null
                    : () => setState(() {
                        final id = row['id'] as String;
                        if (selected.containsKey(id)) {
                          selected.remove(id);
                        } else {
                          selected[id] = row['code'] as String;
                        }
                        request = const Uuid().v4();
                      }),
                icon: Icon(
                  selected.containsKey(row['id'])
                      ? Icons.check_box
                      : Icons.check_box_outline_blank,
                ),
                label: Text(row['code'] as String),
              ),
            if (total > 8)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: uiOpt('السابق'),
                    onPressed: offset > 0
                        ? () => search(query, offset - 8)
                        : null,
                    icon: const Icon(Icons.arrow_back),
                  ),
                  Text('${offset ~/ 8 + 1} / ${(total + 7) ~/ 8}'),
                  IconButton(
                    tooltip: uiOpt('التالي'),
                    onPressed: offset + 8 < total
                        ? () => search(query, offset + 8)
                        : null,
                    icon: const Icon(Icons.arrow_forward),
                  ),
                ],
              ),
            if (error.isNotEmpty)
              Text(
                ui(error),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    ),
    actions: [
      FilledButton.icon(
        onPressed: sending || file == null || selected.isEmpty ? null : submit,
        icon: const Icon(Icons.upload_file),
        label: Text(
          ui(
            sending
                ? 'جارٍ الحفظ…'
                : widget.coico
                ? 'تأكيد استلام الشهادة'
                : 'حفظ المحضر',
          ),
        ),
      ),
    ],
  );
}
