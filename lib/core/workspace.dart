import 'paging.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

part 'contract_register.dart';

typedef RowData = Map<String, dynamic>;
DateTime? _date(dynamic value) =>
    value == null ? null : DateTime.parse(value as String);
String? _day(DateTime? date) => date?.toIso8601String().substring(0, 10);

class Company {
  Company.fromRow(RowData r)
    : id = r['id'],
      name = r['name'],
      code = r['code'],
      version = r['version'],
      createdAt = DateTime.parse(r['created_at']);
  final String id, name, code;
  final int version;
  final DateTime createdAt;
}

class Employee {
  Employee.fromRow(RowData r)
    : id = r['id'],
      companyId = r['company_id'],
      userId = r['user_id'],
      name = r['name'],
      email = r['email'],
      role = r['role'],
      active = r['active'],
      version = r['version'],
      createdAt = DateTime.parse(r['created_at']);
  final String id, companyId, name, email, role;
  final String? userId;
  final bool active;
  final int version;
  final DateTime createdAt;
}

class ContractRecord {
  ContractRecord.fromRow(RowData r)
    : id = r['id'],
      companyId = r['company_id'],
      reference = r['reference'],
      title = r['title'],
      client = r['client'],
      kind = r['kind'],
      status = r['status'],
      scope = r['scope'] ?? '',
      startDate = _date(r['start_date']),
      endDate = _date(r['end_date']),
      version = r['version'],
      createdAt = DateTime.parse(r['created_at']);
  final String id, companyId, reference, title, client, kind, status, scope;
  final DateTime? startDate, endDate;
  final int version;
  final DateTime createdAt;
}

class ContractGoal {
  ContractGoal.fromRow(RowData r)
    : id = r['id'],
      companyId = r['company_id'],
      contractId = r['contract_id'],
      title = r['title'],
      notes = r['notes'],
      dueDate = _date(r['due_date']),
      createdAt = DateTime.parse(r['created_at']);
  final String id, companyId, contractId, title, notes;
  final DateTime? dueDate;
  final DateTime createdAt;
}

class HistoryEntry {
  HistoryEntry.fromRow(RowData r)
    : id = r['id'],
      companyId = r['company_id'],
      contractId = r['contract_id'],
      title = r['title'],
      notes = r['notes'],
      eventDate = DateTime.parse(r['event_date']),
      source = r['source'],
      createdAt = DateTime.parse(r['created_at']);
  final String id, companyId, contractId, title, notes, source;
  final DateTime eventDate, createdAt;
}

class ContractFile {
  const ContractFile({required this.goals, required this.history});
  final List<ContractGoal> goals;
  final List<HistoryEntry> history;
}

class WorkspaceRepository {
  WorkspaceRepository(this.client);
  final SupabaseClient client;
  String? get userId => client.auth.currentUser?.id;
  Future<void> write(String rpc, [RowData? values]) async {
    await client.rpc(
      rpc,
      params: values?.map((key, value) => MapEntry('p_$key', value)),
    );
  }

  Future<WorkspaceSnapshot?> snapshot(
    String? preferred, {
    bool claim = false,
  }) async {
    final row = await client.rpc<RowData?>(
      'workspace_snapshot',
      params: {'p_preferred': preferred, 'p_claim': claim},
    );
    return row == null
        ? null
        : WorkspaceSnapshot(
            Company.fromRow(row['company']),
            Employee.fromRow(row['member']),
            row['multiple'],
            Map<String, int>.from(row['counts']),
          );
  }

  Future<RecordPage<T>> _page<T>(
    String rpc,
    RowData params,
    T Function(RowData) decode, {
    required String order,
    bool ascending = true,
    required int page,
    required int pageSize,
  }) async {
    final size = pageSize.clamp(1, 100);
    Future<RecordPage<T>> fetch(int index) async {
      final offset = index * size;
      final response = await client
          .rpc<List<RowData>>(rpc, params: params)
          .order(order, ascending: ascending)
          .order('id', ascending: true)
          .range(offset, offset + size - 1)
          .count(CountOption.exact);
      return RecordPage(
        records: response.data.map(decode).toList(growable: false),
        total: response.count,
        page: index,
      );
    }

    final index = page < 0 ? 0 : page;
    try {
      final result = await fetch(index);
      if (index > 0 && result.records.isEmpty) return await fetch(0);
      return result;
    } on PostgrestException catch (error) {
      // A concurrent change can remove the requested page.
      if (index > 0 && error.code == 'PGRST103') return fetch(0);
      rethrow;
    }
  }

  Future<RecordPage<Company>> loadCompaniesPage({
    String query = '',
    int page = 0,
    int pageSize = 20,
  }) => _page(
    'search_companies',
    {'p_query': query.trim()},
    Company.fromRow,
    page: page,
    pageSize: pageSize,
    order: 'name',
  );

  Future<RecordPage<Employee>> loadEmployeePage(
    String companyId, {
    String query = '',
    String? role,
    bool? active,
    DateTime? createdFrom,
    DateTime? createdTo,
    int page = 0,
    int pageSize = registerPageSize,
  }) => _page(
    'search_employees',
    {
      'p_company_id': companyId,
      'p_query': query.trim(),
      'p_role': role == 'all' ? null : role,
      'p_active': active,
      'p_from': _day(createdFrom),
      'p_to': _day(createdTo),
    },
    Employee.fromRow,
    order: 'name',
    page: page,
    pageSize: pageSize,
  );

  Future<Employee?> loadEmployeeRecord(String companyId, String id) async {
    final row = await client
        .from('employees')
        .select()
        .eq('company_id', companyId)
        .eq('id', id)
        .maybeSingle();
    return row == null ? null : Employee.fromRow(row);
  }

  Future<ContractRegisterPage> loadContractPage(
    String companyId, {
    String query = '',
    String? status,
    DateTime? startFrom,
    DateTime? startTo,
    ContractSort sort = ContractSort.reference,
    bool ascending = false,
    int page = 0,
    int pageSize = registerPageSize,
  }) async => ContractRegisterPage.fromRow(
    await client.rpc<RowData>(
      'list_contract_register',
      params: {
        'p_company_id': companyId,
        'p_query': query.trim(),
        'p_status': status == 'all' ? null : status,
        'p_sort': sort.name,
        'p_start_from': _day(startFrom),
        'p_start_to': _day(startTo),
        'p_ascending': ascending,
        'p_page': page,
        'p_page_size': pageSize,
      },
    ),
  );

  Future<ContractRecord?> loadContractRecord(
    String companyId,
    String contractId,
  ) async {
    final row = await client
        .from('contracts')
        .select()
        .eq('company_id', companyId)
        .eq('id', contractId)
        .maybeSingle();
    return row == null ? null : ContractRecord.fromRow(row);
  }

  Future<ContractRecord?> findContractReference(
    String companyId,
    String reference,
  ) async {
    final row = await client.rpc<RowData?>(
      'find_contract_reference',
      params: {'p_company_id': companyId, 'p_reference': reference},
    );
    return row == null ? null : ContractRecord.fromRow(row);
  }

  RowData _entryQuery(
    String companyId,
    String id,
    String query,
    DateTime? from,
    DateTime? to,
  ) => {
    'p_company_id': companyId,
    'p_contract_id': id,
    'p_query': query.trim(),
    'p_from': _day(from),
    'p_to': _day(to),
  };
  Future<RecordPage<ContractGoal>> loadContractGoalsPage(
    String companyId,
    String id, {
    String query = '',
    DateTime? from,
    DateTime? to,
    int page = 0,
    int pageSize = registerPageSize,
  }) => _page(
    'search_contract_goals',
    _entryQuery(companyId, id, query, from, to),
    ContractGoal.fromRow,
    order: 'created_at',
    page: page,
    pageSize: pageSize,
  );
  Future<RecordPage<HistoryEntry>> loadContractHistoryPage(
    String companyId,
    String id, {
    String query = '',
    DateTime? from,
    DateTime? to,
    int page = 0,
    int pageSize = registerPageSize,
  }) => _page(
    'search_contract_history',
    _entryQuery(companyId, id, query, from, to),
    HistoryEntry.fromRow,
    order: 'event_date',
    ascending: true,
    page: page,
    pageSize: pageSize,
  );
}

class WorkspaceController extends ChangeNotifier {
  WorkspaceController(this.repository);
  final WorkspaceRepository repository;
  Company? _company;
  // Only the current user's membership is kept in the workspace snapshot.
  List<Employee> employees = const [];
  bool multipleCompanies = false;
  Map<String, int> _contractCounts = const {};
  int _generation = 0;
  int _activeReads = 0;
  bool quietUpdate = false;
  bool loading = true;
  Object? loadError;
  DateTime? lastUpdatedAt;
  bool _disposed = false;
  final _pendingWrites = <String, Future<void>>{};

  bool get hasCompany => _company != null;
  Company get company => _company!;
  Employee get currentEmployee =>
      employees.firstWhere((e) => e.userId == repository.userId && e.active);
  String get role =>
      employees
          .where((e) => e.userId == repository.userId && e.active)
          .firstOrNull
          ?.role ??
      '';
  bool get canAdmin => role == 'admin';
  bool get canManage => canAdmin || role == 'manager';
  String newId() => const Uuid().v4();

  Future<void> openWorkspace(String? preferred) =>
      _load(preferred, claim: true);
  Future<void> initialize() => openWorkspace(_company?.id);
  Future<void> refresh() => _load(_company?.id);
  Future<void> poll() async {
    if (_activeReads == 0 &&
        _pendingWrites.isEmpty &&
        !_disposed &&
        hasCompany) {
      await _load(company.id, quiet: true);
    }
  }

  Future<void> selectCompany(String id) => _load(id, switching: true);
  Future<void> _load(
    String? preferred, {
    bool switching = false,
    bool quiet = false,
    bool claim = false,
  }) async {
    if (_disposed) return;
    final generation = ++_generation;
    _activeReads++;
    if (switching) {
      loading = true;
      _company = null;
      employees = const [];
      lastUpdatedAt = null;
      _contractCounts = const {};
      loadError = null;
      quietUpdate = false;
      notifyListeners();
    }
    try {
      final result = await repository.snapshot(preferred, claim: claim);
      if (_disposed || generation != _generation) return;
      _company = result?.company;
      employees = result == null
          ? const []
          : List.unmodifiable([result.member]);
      multipleCompanies = result?.multiple ?? false;
      _contractCounts = result?.counts ?? const {};
      loadError = null;
      lastUpdatedAt = DateTime.now();
    } catch (error) {
      if (_disposed || generation != _generation) return;
      // A transient background failure keeps the current view and layout intact.
      // Explicit retry and foreground actions still report their errors.
      if (quiet && hasCompany) return;
      loadError = error;
    } finally {
      _activeReads--;
      if (!_disposed && generation == _generation) {
        loading = false;
        quietUpdate = quiet;
        notifyListeners();
      }
    }
  }

  Future<void> _save(String rpc, RowData params, {String? switchTo}) {
    final key = jsonEncode([_company?.id, rpc, params]);
    final pending = _pendingWrites[key];
    if (pending != null) return pending;
    final initialCompany = _company?.id;
    final write = repository.write(rpc, params).then((_) async {
      if (!_disposed &&
          initialCompany == _company?.id &&
          rpc != 'add_contract_goal' &&
          rpc != 'add_contract_history') {
        await _load(switchTo ?? initialCompany, switching: switchTo != null);
      }
    });
    _pendingWrites[key] = write;
    return write.whenComplete(() {
      _pendingWrites.remove(key);
    });
  }

  Future<void> createCompany({
    required String id,
    required String name,
    required String code,
  }) => _save('create_company', {
    'id': id,
    'name': name.trim(),
    'code': code.trim(),
  }, switchTo: id);
  Future<void> updateCompany({
    required String id,
    required int version,
    required String name,
    required String code,
  }) => _save('update_company', {
    'id': id,
    'version': version,
    'name': name.trim(),
    'code': code.trim(),
  });
  Future<void> createEmployee({
    required String id,
    required String name,
    required String email,
    required String role,
  }) => _save('create_employee', {
    'id': id,
    'company_id': company.id,
    'name': name.trim(),
    'email': email.trim(),
    'role': role,
  });
  Future<void> updateEmployee({
    required String id,
    required int version,
    required String name,
    required String role,
    required bool active,
  }) => _save('update_employee', {
    'id': id,
    'version': version,
    'name': name.trim(),
    'role': role,
    'active': active,
  });
  Future<void> createContract({
    required String id,
    required String reference,
    required String title,
    required String client,
    required String status,
    required String scope,
    required DateTime? startDate,
    required DateTime? endDate,
  }) => _save('create_contract', {
    'id': id,
    'company_id': company.id,
    'kind': 'installation',
    'reference': reference.trim(),
    'title': title.trim(),
    'client': client.trim(),
    'status': status,
    'scope': scope.trim(),
    'start_date': _day(startDate),
    'end_date': _day(endDate),
  });
  Future<void> updateContract({
    required String id,
    required int version,
    required String reference,
    required String title,
    required String client,
    required String status,
    required String scope,
    required DateTime? startDate,
    required DateTime? endDate,
  }) => _save('update_contract', {
    'id': id,
    'version': version,
    'reference': reference.trim(),
    'title': title.trim(),
    'client': client.trim(),
    'status': status,
    'scope': scope.trim(),
    'start_date': _day(startDate),
    'end_date': _day(endDate),
  });
  Future<void> addContractGoal({
    required String id,
    required String contractId,
    required String title,
    required String notes,
    required DateTime? dueDate,
  }) => _save('add_contract_goal', {
    'id': id,
    'contract_id': contractId,
    'title': title.trim(),
    'notes': notes.trim(),
    'due_date': _day(dueDate),
  });
  Future<void> addContractHistory({
    required String id,
    required String contractId,
    required String title,
    required String notes,
    required DateTime eventDate,
    required String source,
  }) => _save('add_contract_history', {
    'id': id,
    'contract_id': contractId,
    'title': title.trim(),
    'notes': notes.trim(),
    'event_date': _day(eventDate),
    'source': source.trim(),
  });
  int contractCount(String status) => _contractCounts[status] ?? 0;

  Future<ContractRegisterPage> loadContractPage({
    String query = '',
    String? status,
    DateTime? startFrom,
    DateTime? startTo,
    ContractSort sort = ContractSort.reference,
    bool ascending = false,
    int page = 0,
    int pageSize = registerPageSize,
  }) => repository.loadContractPage(
    company.id,
    query: query,
    startFrom: startFrom,
    startTo: startTo,
    status: status,
    sort: sort,
    ascending: ascending,
    page: page,
    pageSize: pageSize,
  );

  Future<ContractRecord?> loadContractRecord(String id) =>
      repository.loadContractRecord(company.id, id);

  Future<ContractRecord?> findContractReference(String reference) =>
      repository.findContractReference(company.id, reference);

  Future<RecordPage<Company>> loadCompaniesPage({
    String query = '',
    int page = 0,
    int pageSize = 20,
  }) => repository.loadCompaniesPage(
    query: query,
    page: page,
    pageSize: pageSize,
  );
  Future<RecordPage<Employee>> loadEmployeePage({
    String query = '',
    String? role,
    bool? active,
    DateTime? createdFrom,
    DateTime? createdTo,
    int page = 0,
    int pageSize = registerPageSize,
  }) => repository.loadEmployeePage(
    company.id,
    query: query,
    role: role,
    active: active,
    createdFrom: createdFrom,
    createdTo: createdTo,
    page: page,
    pageSize: pageSize,
  );
  Future<Employee?> loadEmployeeRecord(String id) =>
      repository.loadEmployeeRecord(company.id, id);
  Future<RecordPage<ContractGoal>> loadContractGoalsPage(
    String id, {
    String query = '',
    DateTime? from,
    DateTime? to,
    int page = 0,
    int pageSize = registerPageSize,
  }) => repository.loadContractGoalsPage(
    company.id,
    id,
    query: query,
    from: from,
    to: to,
    page: page,
    pageSize: pageSize,
  );
  Future<RecordPage<HistoryEntry>> loadContractHistoryPage(
    String id, {
    String query = '',
    DateTime? from,
    DateTime? to,
    int page = 0,
    int pageSize = registerPageSize,
  }) => repository.loadContractHistoryPage(
    company.id,
    id,
    query: query,
    from: from,
    to: to,
    page: page,
    pageSize: pageSize,
  );

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }
}
