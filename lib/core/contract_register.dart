part of 'workspace.dart';

class RecordPage<T> {
  const RecordPage({
    required this.records,
    required this.total,
    required this.page,
  });
  final List<T> records;
  final int total, page;
}

class WorkspaceSnapshot {
  const WorkspaceSnapshot(
    this.company,
    this.member,
    this.multiple,
    this.counts,
  );
  final Company company;
  final Employee member;
  final bool multiple;
  final Map<String, int> counts;
}

enum ContractSort { reference, title, client, status, startDate }

class ContractRegisterPage {
  const ContractRegisterPage({
    required this.records,
    required this.total,
    required this.page,
  });

  ContractRegisterPage.fromRow(RowData row)
    : total = row['total'],
      page = row['page'],
      records = List.unmodifiable(
        (row['records'] as List).cast<RowData>().map(ContractRecord.fromRow),
      );

  final List<ContractRecord> records;
  final int total;
  final int page;
}

final _arabicMarks = RegExp(r'[\u0640\u064b-\u065f\u0670]');
final _arabicAlef = RegExp('[أإآٱ]');
final _arabicDigits = RegExp('[٠-٩۰-۹]');

String contractSearchKey(String value) => value
    .toLowerCase()
    .replaceAll(_arabicMarks, '')
    .replaceAll(_arabicAlef, 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .replaceAllMapped(_arabicDigits, (match) {
      final digit = match[0]!.codeUnitAt(0);
      return (digit - (digit >= 0x06f0 ? 0x06f0 : 0x0660)).toString();
    });
