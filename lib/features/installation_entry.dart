part of 'installations.dart';

class InstallationEntryButton extends StatefulWidget {
  const InstallationEntryButton({
    super.key,
    required this.client,
    required this.contractId,
    required this.onChanged,
    this.canEdit = false,
    this.employeeId,
  });

  final SupabaseClient client;
  final String contractId;
  final bool canEdit;
  final String? employeeId;
  final VoidCallback onChanged;

  @override
  State<InstallationEntryButton> createState() =>
      _InstallationEntryButtonState();
}

class _InstallationEntryButtonState extends State<InstallationEntryButton> {
  bool _open = false;
  Future<void> _add() async {
    if (_open) return;
    _open = true;
    final entry = widget;

    final access = entry.canEdit || entry.employeeId == null
        ? Future.value(entry.canEdit)
        : entry.client
              .rpc('install_operator', params: {'p_contract': entry.contractId})
              .then<bool>(
                (value) => _record(value)['id'] == entry.employeeId,
                onError: (Object _) => false,
              );
    try {
      final saved = await showWorkspaceDialog<bool>(
        context: context,
        builder: (_) => FutureBuilder<bool>(
          future: access,
          builder: (context, snapshot) => _PivotEdit(
            client: entry.client,
            contractId: entry.contractId,
            draftOnly: !(snapshot.data ?? entry.canEdit),
          ),
        ),
      );
      if (!mounted || widget.contractId != entry.contractId) return;
      if (saved == true) showFeedback(context, 'تمت إضافة البيفوت.');
      if (saved == true) widget.onChanged();
    } finally {
      _open = false;
    }
  }

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: _add,
    icon: const Icon(Icons.add),
    label: const Text('إضافة بيفوت'),
  );
}
