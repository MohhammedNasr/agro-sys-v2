import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/design.dart';
import '../core/workspace.dart';

Future<bool?> selectInstallationOperator(
  BuildContext context,
  SupabaseClient client,
  ContractRecord contract,
) => showWorkspaceDialog<bool>(
  context: context,
  builder: (_) => _OperatorDialog(client: client, contract: contract),
);

class InstallationOperatorButton extends StatelessWidget {
  const InstallationOperatorButton({
    super.key,
    required this.client,
    required this.contract,
  });
  final SupabaseClient client;
  final ContractRecord contract;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    child: OutlinedButton.icon(
      icon: const Icon(Icons.manage_accounts_outlined),
      label: const Text('مسؤولة تسجيل التركيبات'),
      onPressed: () async {
        final ok = await selectInstallationOperator(context, client, contract);
        if (ok == true && context.mounted) {
          showFeedback(context, 'تم تحديث حساب مسؤولة التسجيل');
        }
      },
    ),
  );
}

class _OperatorDialog extends StatefulWidget {
  const _OperatorDialog({required this.client, required this.contract});
  final SupabaseClient client;
  final ContractRecord contract;
  @override
  State<_OperatorDialog> createState() => _OperatorDialogState();
}

class _OperatorDialogState extends State<_OperatorDialog> {
  String query = '', error = '', current = '…';
  Employee? selected;
  List<Employee> rows = [];
  int page = 0, total = 0, seq = 0;
  bool busy = false;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    load();
    loadCurrent();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> loadCurrent() async {
    try {
      final v = await widget.client.rpc(
        'install_operator',
        params: {'p_contract': widget.contract.id},
      );
      if (mounted) {
        setState(() => current = v?['name'] as String? ?? 'لم يتم الربط');
      }
    } catch (_) {
      if (mounted) setState(() => current = 'تعذّر التحميل');
    }
  }

  Future<void> load() async {
    final run = ++seq;
    try {
      final p = await WorkspaceRepository(widget.client).loadEmployeePage(
        widget.contract.companyId,
        query: query,
        page: page,
        pageSize: 8,
        active: true,
      );
      if (mounted && run == seq) {
        setState(() {
          rows = p.records
              .where((e) => e.role != 'viewer' && e.userId != null)
              .toList();
          total = p.total;
          error = '';
        });
      }
    } catch (_) {
      if (mounted && run == seq) {
        setState(() => error = 'تعذّر تحميل حسابات الموظفين');
      }
    }
  }

  Future<void> save() async {
    if (busy || selected == null) return;
    setState(() => busy = true);
    try {
      await widget.client.rpc(
        'install_assign_operator',
        params: {'p_contract': widget.contract.id, 'p_employee': selected!.id},
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'تعذّر ربط الحساب بالعقد';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: PopupHeading(
      title: 'مسؤولة تسجيل التركيبات',
      onClose: busy ? null : () => Navigator.pop(context),
    ),
    content: SizedBox(
      width: 430,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Text('الحساب الحالي: $current'),
            TextField(
              decoration: const InputDecoration(
                labelText: 'بحث عن حساب فاطمة',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (s) {
                query = s;
                page = 0;
                seq++;
                timer?.cancel();
                timer = Timer(const Duration(milliseconds: 220), load);
              },
            ),
            for (final e in rows)
              OutlinedButton.icon(
                onPressed: busy ? null : () => setState(() => selected = e),
                icon: Icon(
                  selected?.id == e.id
                      ? Icons.check_circle
                      : Icons.person_outline,
                ),
                label: Text('${e.name} · ${e.email}'),
              ),
            if (rows.isEmpty)
              const Text(
                'أضف حساب فاطمة من الإعدادات ← الموظفون، ثم اختره هنا.',
              ),
            if (total > 8)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'السابق',
                    onPressed: page == 0
                        ? null
                        : () {
                            page--;
                            load();
                          },
                    icon: const Icon(Icons.arrow_back),
                  ),
                  Text('${page + 1}'),
                  IconButton(
                    tooltip: 'التالي',
                    onPressed: (page + 1) * 8 >= total
                        ? null
                        : () {
                            page++;
                            load();
                          },
                    icon: const Icon(Icons.arrow_forward),
                  ),
                ],
              ),
            if (error.isNotEmpty) Text(error),
          ],
        ),
      ),
    ),
    actions: [
      FilledButton(
        onPressed: selected == null || busy ? null : save,
        child: const Text('حفظ مسؤولة التسجيل'),
      ),
    ],
  );
}
