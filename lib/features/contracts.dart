import '../core/paging.dart';
import 'installations.dart';
import 'installation_documents.dart';
import 'installation_reports.dart';
import 'installation_operator.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:flutter/semantics.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/design.dart';
import '../core/form_drafts.dart';
import '../core/workspace.dart';
import '../core/workspace_route.dart';
import '../l10n/l10n.dart';

const _gutter = 20.0;
const _tableBreakpoint = 760.0;
const _pageSize = registerPageSize;

String _date(BuildContext context, DateTime value) =>
    DateFormat.yMMMMd(Localizations.localeOf(context).toString()).format(value);

String _statusLabel(BuildContext context, String status) => switch (status) {
  'active' => context.l10n.ctrActive,
  'closed' => context.l10n.ctrClosed,
  _ => context.l10n.ctrDraft,
};

bool _isIdentifier(String input) => !RegExp(r'[؀-ۿ]').hasMatch(input);

class ContractsPage extends StatefulWidget {
  const ContractsPage({
    super.key,
    required this.controller,
    this.initialStatus = 'all',
    this.onOpenContract,
    this.onBack,
    this.backLabel,
  });

  final String initialStatus;
  final ValueChanged<ContractRecord>? onOpenContract;
  final VoidCallback? onBack;
  final String? backLabel;
  final WorkspaceController controller;

  @override
  State<ContractsPage> createState() => _ContractsPageState();
}

class _ContractsPageState extends State<ContractsPage>
    with VisibleWorkspacePage<ContractsPage> {
  @override
  void refreshOnReturn() => _companyChanged();

  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _rowsFocus = FocusNode(debugLabel: 'Contract register rows');
  final _scroll = ScrollController();
  final _rowKeys = <String, GlobalKey>{};
  late String _status = widget.initialStatus;
  ContractSort _sort = ContractSort.reference;
  bool _ascending = false;
  String? _selectedId;
  int _page = 0;
  int _request = 0;
  Timer? _debounce;
  String? _companyId;
  DateTime? _lastUpdatedAt;
  ContractRegisterPage? _result;
  Object? _loadError;
  bool _pending = false;
  bool _opening = false;
  _DateRange _dates = _noDateRange;

  WorkspaceController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_companyChanged);
    _companyChanged();
  }

  @override
  void didUpdateWidget(ContractsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != _controller) {
      oldWidget.controller.removeListener(_companyChanged);
      _controller.addListener(_companyChanged);
      _companyId = null;
      _result = null;
      _companyChanged();
    }
    if (oldWidget.initialStatus != widget.initialStatus) {
      _status = widget.initialStatus;
      _changeCriteria();
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_companyChanged);
    _debounce?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    _rowsFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _companyChanged() {
    final id = _controller.hasCompany ? _controller.company.id : null;
    final companyChanged = id != _companyId;
    if (companyChanged) {
      if (_companyId != null) {
        _search.clear();
        _status = widget.initialStatus;
        _sort = ContractSort.reference;
        _ascending = false;
        _dates = _noDateRange;
      }
      _companyId = id;
      _page = 0;
      _selectedId = null;
      _result = null;
    } else if (_lastUpdatedAt == _controller.lastUpdatedAt) {
      return;
    }
    if (companyChanged) {
      _lastUpdatedAt = _controller.lastUpdatedAt;
      _requestPage();
    } else if (!_pending &&
        !_opening &&
        (pageVisible || !_controller.quietUpdate)) {
      _lastUpdatedAt = _controller.lastUpdatedAt;
      _requestPage(quiet: _controller.quietUpdate && _result != null);
    }
  }

  Future<void> _openDateFilter() async {
    if (_opening || _companyId == null) return;
    _opening = true;
    final companyId = _companyId;
    try {
      final l10n = context.l10n;
      final selected = await _chooseDateRange(
        context,
        range: _dates,
        title: l10n.ctrStartDateFilter,
        fromLabel: l10n.ctrStartFrom,
        toLabel: l10n.ctrStartTo,
      );
      if (mounted &&
          companyId == _companyId &&
          selected != null &&
          selected != _dates) {
        _dates = selected;
        _changeCriteria();
      }
    } finally {
      _opening = false;
      if (mounted) _companyChanged();
    }
  }

  Future<void> _addContract() async {
    if (_opening || _companyId == null || !_controller.canManage) return;
    _opening = true;
    final companyId = _companyId;
    try {
      final saved = await _showContractForm(context, _controller);
      if (mounted && companyId == _companyId && saved) {
        showFeedback(context, context.l10n.ctrRegistered);
        if (!_pending) {
          _lastUpdatedAt = _controller.lastUpdatedAt;
          _requestPage(quiet: _result != null);
        }
      }
    } finally {
      _opening = false;
      if (mounted) _companyChanged();
    }
  }

  void _changeCriteria({bool debounce = false}) {
    _page = 0;
    _requestPage(debounce: debounce);
  }

  void _clearFilters() {
    _search.clear();
    _status = 'all';
    _dates = _noDateRange;
    _changeCriteria();
    _searchFocus.requestFocus();
  }

  void _submitSearch(String _) {
    final composing = _search.value.composing;
    if (composing.isValid && !composing.isCollapsed) return;
    _requestPage(focusRows: true, keepFocusUntil: _searchFocus);
  }

  void _announceSelection(ContractRecord record) {
    if (!MediaQuery.supportsAnnounceOf(context)) return;
    final description = '\u2066${record.reference}\u2069، ${record.title}';
    SemanticsService.sendAnnouncement(
      View.of(context),
      description,
      Directionality.of(context),
    );
  }

  void _requestPage({
    bool debounce = false,
    bool focusRows = false,
    FocusNode? keepFocusUntil,
    bool quiet = false,
  }) {
    _debounce?.cancel();
    final request = ++_request;
    final companyId = _companyId;
    final page = _page;
    if (!quiet) {
      setState(() {
        _pending = companyId != null;
        _loadError = null;
      });
    }
    if (companyId == null) return;

    Future<void> load() async {
      try {
        final result = await _controller.loadContractPage(
          query: _search.text,
          status: _status,
          sort: _sort,
          ascending: _ascending,
          page: page,
          pageSize: _pageSize,
          startFrom: _dates.from,
          startTo: _dates.to,
        );
        if (!mounted || request != _request) return;
        if (quiet && _loadError == null && _result != null) {
          final current = _result!;
          if (current.total == result.total &&
              current.page == result.page &&
              current.records.length == result.records.length &&
              current.records.indexed.every((row) {
                final next = result.records[row.$1];
                return row.$2.id == next.id && row.$2.version == next.version;
              })) {
            return;
          }
        }
        setState(() {
          _result = result;
          _loadError = null;
          _page = result.page;
          if (!result.records.any((record) => record.id == _selectedId)) {
            _selectedId = result.records.firstOrNull?.id;
          }
          _pending = false;
        });
        if (focusRows && _selectedId != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || request != _request) return;
            if (keepFocusUntil != null && !keepFocusUntil.hasPrimaryFocus) {
              return;
            }
            if (_scroll.hasClients) _scroll.jumpTo(0);
            _rowsFocus.requestFocus();
            _showSelected(_selectedId!);
          });
        }
      } catch (error) {
        if (!mounted || request != _request || quiet) return;
        setState(() {
          _loadError = error;
          _pending = false;
        });
      }
    }

    if (debounce) {
      _debounce = Timer(const Duration(milliseconds: 280), load);
    } else {
      unawaited(load());
    }
  }

  void _showSelected(String id) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final rowContext = _rowKeys[id]?.currentContext;
      if (rowContext != null) {
        Scrollable.ensureVisible(
          rowContext,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        );
        Scrollable.ensureVisible(
          rowContext,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  Future<void> _open(ContractRecord record) async {
    if (_opening || _pending) return;
    if (widget.onOpenContract != null) {
      setState(() => _selectedId = record.id);
      widget.onOpenContract!(record);
      return;
    }
    _opening = true;
    setState(() => _selectedId = record.id);
    _rowsFocus.requestFocus();
    try {
      await Navigator.of(context).push<void>(
        WorkspacePageRoute<void>(
          motion: interactionMotion(context),
          builder: (_) => ContractFilePage(
            controller: widget.controller,
            companyId: record.companyId,
            contractId: record.id,
          ),
        ),
      );
    } finally {
      _opening = false;
    }
    if (!mounted || _companyId != record.companyId) return;
    _companyChanged();
    _rowsFocus.requestFocus();
    _showSelected(record.id);
  }

  KeyEventResult _handleRows(KeyEvent event, List<ContractRecord> records) {
    if (!_rowsFocus.hasPrimaryFocus ||
        (event is! KeyDownEvent && event is! KeyRepeatEvent)) {
      return KeyEventResult.ignored;
    }
    final pressed = event.logicalKey;
    final index = records.indexWhere((record) => record.id == _selectedId);
    if (pressed == LogicalKeyboardKey.enter ||
        pressed == LogicalKeyboardKey.numpadEnter) {
      if (event is KeyDownEvent) _open(records[index < 0 ? 0 : index]);
      return KeyEventResult.handled;
    }
    if (pressed != LogicalKeyboardKey.arrowUp &&
        pressed != LogicalKeyboardKey.arrowDown) {
      return KeyEventResult.ignored;
    }
    final next =
        (index < 0
                ? 0
                : index + (pressed == LogicalKeyboardKey.arrowDown ? 1 : -1))
            .clamp(0, records.length - 1);
    setState(() => _selectedId = records[next].id);
    _showSelected(records[next].id);
    if (next != index) _announceSelection(records[next]);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final l10n = context.l10n;
    final records = _result?.records ?? const [];
    final total = _result?.total ?? 0;
    final page = _result?.page ?? 0;
    final selectedId = _selectedId ?? records.firstOrNull?.id;
    _rowKeys.removeWhere(
      (key, _) => !records.any((record) => record.id == key),
    );
    final number = NumberFormat.decimalPattern(
      Localizations.localeOf(context).toString(),
    );
    final hasDates = _dates.from != null || _dates.to != null;
    final unfiltered =
        _search.text.trim().isEmpty && _status == 'all' && !hasDates;
    final add = controller.canManage
        ? FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: financeOliveDark,
            ),
            onPressed: _addContract,
            icon: const Icon(Icons.add),
            label: Text(l10n.ctrAddContract),
          )
        : null;

    void changePage(int value) {
      if (_pending) return;
      _page = value;
      _requestPage(focusRows: true);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final table =
            constraints.maxWidth >= _tableBreakpoint &&
            MediaQuery.textScalerOf(context).scale(15) <= 22;
        final inset = ((constraints.maxWidth - 1392) / 2).clamp(
          constraints.maxWidth < 600 ? 16.0 : 24.0,
          double.infinity,
        );
        return FocusTraversalGroup(
          policy: OrderedTraversalPolicy(
            secondary: WidgetOrderTraversalPolicy(),
          ),
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(inset, table ? 24 : 16, inset, 12),
                sliver: SliverList.list(
                  children: [
                    FocusTraversalOrder(
                      order: const NumericFocusOrder(0),
                      child: WorkspaceBanner(
                        compact: constraints.maxWidth < 600,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (widget.onBack != null) ...[
                              OutlinedButton.icon(
                                key: const ValueKey('settings-back'),
                                style: WorkspaceBanner.iconStyle,
                                onPressed: widget.onBack,
                                icon: const Icon(
                                  Icons.arrow_back_rounded,
                                  size: 19,
                                ),
                                label: Text(
                                  widget.backLabel ?? l10n.shBackToSettings,
                                ),
                              ),
                              const SizedBox(height: 10),
                            ],
                            SizedBox(
                              width: double.infinity,
                              child: OverflowBar(
                                alignment: MainAxisAlignment.spaceBetween,
                                overflowAlignment: OverflowBarAlignment.start,
                                spacing: 12,
                                overflowSpacing: 8,
                                children: [
                                  Semantics(
                                    header: true,
                                    child: Text(
                                      l10n.ctrRegister,
                                      style: Theme.of(context)
                                          .textTheme
                                          .headlineMedium
                                          ?.copyWith(color: Colors.white),
                                    ),
                                  ),
                                  ?add,
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    FocusTraversalOrder(
                      order: const NumericFocusOrder(1),
                      child: _ContractFilterGroup(
                        inline: !hasDates,
                        children: [
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 880),
                              child: _AdaptivePair(
                                first: Semantics(
                                  hint: l10n.ctrSearchKeyboard,
                                  child: TextField(
                                    controller: _search,
                                    focusNode: _searchFocus,
                                    textInputAction: TextInputAction.search,
                                    onEditingComplete: () {},
                                    onSubmitted: _submitSearch,
                                    onChanged: (_) =>
                                        _changeCriteria(debounce: true),
                                    decoration: InputDecoration(
                                      hintText: l10n.ctrSearchHint,
                                      labelText: l10n.ctrSearch,
                                      prefixIcon: const Icon(Icons.search),
                                      suffixIcon: _search.text.isEmpty
                                          ? null
                                          : IconButton(
                                              tooltip: l10n.ctrClearSearch,
                                              onPressed: () {
                                                _search.clear();
                                                _changeCriteria();
                                                _searchFocus.requestFocus();
                                              },
                                              icon: const Icon(Icons.close),
                                            ),
                                    ),
                                  ),
                                ),
                                second: DropdownButtonFormField<String>(
                                  key: ValueKey((_companyId, _status)),
                                  initialValue: _status,
                                  barrierDismissible: false,
                                  isExpanded: true,
                                  decoration: InputDecoration(
                                    labelText: uiOpt(l10n.ctrStatus),
                                  ),
                                  items: [
                                    popupCloseMenuItem<String>(),
                                    DropdownMenuItem(
                                      value: 'all',
                                      child: Text(ui(l10n.ctrAllStatuses)),
                                    ),
                                    for (final status in [
                                      'draft',
                                      'active',
                                      'closed',
                                    ])
                                      DropdownMenuItem(
                                        value: status,
                                        child: Text(
                                          ui(_statusLabel(context, status)),
                                        ),
                                      ),
                                  ],
                                  onChanged: (value) {
                                    if (value == null) return;
                                    _status = value;
                                    _changeCriteria();
                                  },
                                ),
                                firstFlex: 3,
                                secondFlex: 2,
                              ),
                            ),
                          ),
                          FocusTraversalOrder(
                            order: const NumericFocusOrder(1.5),
                            child: _ContractDateFilter(
                              label: l10n.ctrStartDateFilter,
                              range: _dates,
                              onPressed: _openDateFilter,
                              onClear: () {
                                _dates = _noDateRange;
                                _changeCriteria();
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (_pending)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(inset, 0, inset, 8),
                  sliver: SliverToBoxAdapter(
                    child: LinearProgressIndicator(
                      semanticsLabel: l10n.ctrRegisterLoading,
                    ),
                  ),
                ),
              if (_loadError != null)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(inset, 0, inset, 16),
                  sliver: SliverToBoxAdapter(
                    child: _EmptyPanel(
                      title: l10n.ctrRegisterLoadError,
                      description: context.errorText(_loadError!),
                      action: OutlinedButton(
                        onPressed: _requestPage,
                        child: Text(l10n.ctrRetryLoad),
                      ),
                    ),
                  ),
                ),
              if (records.isEmpty &&
                  !_pending &&
                  _loadError == null &&
                  _result != null)
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: inset),
                  sliver: SliverToBoxAdapter(
                    child: _EmptyPanel(
                      title: unfiltered ? l10n.ctrEmpty : l10n.ctrNoResults,
                      description: unfiltered ? null : l10n.ctrNoResultsHelp,
                      action: unfiltered ? null : _resetButton(),
                    ),
                  ),
                ),
              if (records.isNotEmpty)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(inset, 0, inset, 24),
                  sliver: DecoratedSliver(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: hairline),
                    ),
                    sliver: SliverMainAxisGroup(
                      slivers: [
                        if (table)
                          SliverToBoxAdapter(
                            child: FocusTraversalOrder(
                              order: const NumericFocusOrder(2),
                              child: _RegisterColumns(
                                sort: _sort,
                                ascending: _ascending,
                                onSort: (column) {
                                  _ascending = _sort == column
                                      ? !_ascending
                                      : true;
                                  _sort = column;
                                  _changeCriteria();
                                },
                              ),
                            ),
                          ),
                        FocusTraversalOrder(
                          order: const NumericFocusOrder(3),
                          child: Focus(
                            focusNode: _rowsFocus,
                            includeSemantics: false,
                            onFocusChange: (focused) {
                              setState(() {
                                if (focused) _selectedId = selectedId;
                              });
                              if (focused && selectedId != null) {
                                _showSelected(selectedId);
                                final selected = records
                                    .where((record) => record.id == selectedId)
                                    .firstOrNull;
                                if (selected != null) {
                                  _announceSelection(selected);
                                }
                              }
                            },
                            onKeyEvent: (_, event) =>
                                _handleRows(event, records),
                            child: SliverList.builder(
                              itemCount: records.length,
                              itemBuilder: (context, index) {
                                final record = records[index];
                                return _RegisterRow(
                                  key: _rowKeys.putIfAbsent(
                                    record.id,
                                    GlobalKey.new,
                                  ),
                                  record: record,
                                  table: table,
                                  focused:
                                      _rowsFocus.hasPrimaryFocus &&
                                      selectedId == record.id,
                                  onOpen: () => _open(record),
                                );
                              },
                            ),
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: FocusTraversalOrder(
                            order: const NumericFocusOrder(4),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              child: Wrap(
                                spacing: 16,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Semantics(
                                    liveRegion: true,
                                    child: Text(
                                      total == 1 &&
                                              Localizations.localeOf(
                                                    context,
                                                  ).languageCode ==
                                                  'en'
                                          ? '1 contract'
                                          : l10n.ctrCount(number.format(total)),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: Theme.of(
                                              context,
                                            ).colorScheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ),
                                  if (!unfiltered) _resetButton(),
                                  _ContractPagination(
                                    page: page,
                                    total: total,
                                    enabled: !_pending,
                                    onChanged: changePage,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _resetButton() => OutlinedButton.icon(
    key: const ValueKey('contract-clear-filters'),
    onPressed: _clearFilters,
    icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
    label: Text(bi('Clear filters', 'مسح التصفيات')),
  );
}

typedef _DateRange = ({DateTime? from, DateTime? to});

const _noDateRange = (from: null, to: null);

class _ContractFilterGroup extends StatelessWidget {
  const _ContractFilterGroup({required this.children, this.inline = false});

  final List<Widget> children;
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 14),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
            if (inline && constraints.maxWidth >= 754 * scale) {
              return Row(
                spacing: 16,
                children: [
                  Expanded(child: children.first),
                  children.last,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: children,
            );
          },
        ),
      ),
    );
  }
}

class _ContractDateFilter extends StatelessWidget {
  const _ContractDateFilter({
    required this.label,
    required this.range,
    required this.onPressed,
    required this.onClear,
  });

  final String label;
  final _DateRange range;
  final VoidCallback onPressed;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          onPressed: onPressed,
          icon: const Icon(Icons.date_range_outlined),
          label: Text(ui(label)),
        ),
        if (range.from case final from?)
          Text(l10n.ctrStartFromValue(_date(context, from))),
        if (range.to case final to?)
          Text(l10n.ctrStartToValue(_date(context, to))),
        if (range != _noDateRange)
          IconButton(
            tooltip: l10n.ctrClearDateFilter,
            onPressed: onClear,
            icon: const Icon(Icons.close),
          ),
      ],
    );
  }
}

Future<_DateRange?> _chooseDateRange(
  BuildContext context, {
  required _DateRange range,
  required String title,
  required String fromLabel,
  required String toLabel,
}) => showWorkspaceDialog<_DateRange>(
  context: context,
  useRootNavigator: false,
  builder: (_) => _DateRangeDialog(
    initial: range,
    title: title,
    fromLabel: fromLabel,
    toLabel: toLabel,
  ),
);

class _DateRangeDialog extends StatefulWidget {
  const _DateRangeDialog({
    required this.initial,
    required this.title,
    required this.fromLabel,
    required this.toLabel,
  });

  final _DateRange initial;
  final String title;
  final String fromLabel;
  final String toLabel;

  @override
  State<_DateRangeDialog> createState() => _DateRangeDialogState();
}

class _DateRangeDialogState extends State<_DateRangeDialog> {
  final _form = GlobalKey<FormState>();
  late DateTime? _from = widget.initial.from;
  late DateTime? _to = widget.initial.to;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    void close() => Navigator.pop(context);
    return AlertDialog(
      title: PopupHeading(title: widget.title, onClose: close),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                _DateField(
                  label: widget.fromLabel,
                  value: _from,
                  onChanged: (date) => _from = date,
                  onEdit: () {},
                ),
                _DateField(
                  label: widget.toLabel,
                  value: _to,
                  onChanged: (date) => _to = date,
                  onEdit: () {},
                  validator: (date) =>
                      date != null && _from != null && date.isBefore(_from!)
                      ? l10n.ctrInvalidDateRange
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
      actionsPadding: EdgeInsets.zero,
      actions: [
        ActionFooter(
          actions: [
            TextButton(onPressed: close, child: Text(l10n.ctrCancel)),
            FilledButton(
              onPressed: () {
                if (_form.currentState!.validate()) {
                  Navigator.pop(context, (from: _from, to: _to));
                }
              },
              child: Text(l10n.ctrApplyDateFilter),
            ),
          ],
        ),
      ],
    );
  }
}

const _columnFlex = [5, 5, 4, 3, 4];

class _RegisterColumns extends StatelessWidget {
  const _RegisterColumns({
    required this.sort,
    required this.ascending,
    required this.onSort,
  });

  final ContractSort sort;
  final bool ascending;
  final ValueChanged<ContractSort> onSort;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final labels = [
      l10n.ctrReference,
      l10n.ctrName,
      l10n.ctrClient,
      l10n.ctrStatus,
      l10n.ctrStartDate,
    ];
    return Container(
      decoration: const BoxDecoration(
        color: financeSoft,
        border: Border(bottom: BorderSide(color: hairline)),
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      padding: const EdgeInsetsDirectional.fromSTEB(10, 2, 38, 2),
      child: Row(
        children: [
          for (final (index, column) in ContractSort.values.indexed)
            Expanded(
              flex: _columnFlex[index],
              child: Semantics(
                header: true,
                sortKey: OrdinalSortKey(index.toDouble()),
                value: sort == column
                    ? (ascending ? l10n.ctrAscending : l10n.ctrDescending)
                    : null,
                child: TextButton(
                  onPressed: () => onSort(column),
                  style: TextButton.styleFrom(
                    alignment: AlignmentDirectional.centerStart,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 6,
                    ),
                    foregroundColor: sort == column
                        ? financeOliveDark
                        : mutedInk,
                    textStyle: Theme.of(context).textTheme.labelMedium
                        ?.copyWith(
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.none,
                        ),
                  ),
                  child: Wrap(
                    spacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(ui(labels[index])),
                      Icon(
                        sort == column
                            ? (ascending
                                  ? Icons.arrow_upward
                                  : Icons.arrow_downward)
                            : Icons.unfold_more,
                        size: 14,
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RegisterRow extends StatelessWidget {
  const _RegisterRow({
    super.key,
    required this.record,
    required this.table,
    required this.focused,
    required this.onOpen,
  });

  final ContractRecord record;
  final bool table;
  final bool focused;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final reference = DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(
          color: focused ? colors.secondary : Colors.transparent,
          width: 2,
        ),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Text(
          record.reference,
          textDirection: TextDirection.ltr,
          style:
              (table ? theme.textTheme.titleSmall : theme.textTheme.titleMedium)
                  ?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w700,
                    decoration: TextDecoration.underline,
                  ),
        ),
      ),
    );
    final title = Text(
      record.title,
      style: table ? null : theme.textTheme.titleMedium,
    );
    final client = Text(
      record.client.isEmpty ? '—' : record.client,
      style: secondary,
    );
    final status = _StatusPill(status: record.status);
    final date = Text(
      record.startDate == null ? '—' : _date(context, record.startDate!),
      style: secondary,
    );
    final columns = [reference, title, client, status, date];
    return Material(
      color: focused ? financeSelection : Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: InkWell(
        hoverColor: financeSoft,
        canRequestFocus: false,
        onTap: onOpen,
        child: Semantics(
          focusable: true,
          focused: focused,
          selected: focused,
          child: Container(
            constraints: const BoxConstraints(minHeight: 60),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: hairline)),
            ),
            padding: EdgeInsets.symmetric(
              horizontal: table ? 10 : 14,
              vertical: 12,
            ),
            child: Row(
              children: [
                Expanded(
                  child: DefaultTextStyle.merge(
                    style: TextStyle(fontSize: table ? 15 : 16),
                    child: table
                        ? Row(
                            children: [
                              for (final (index, column) in columns.indexed)
                                Expanded(
                                  flex: _columnFlex[index],
                                  child: Padding(
                                    padding: EdgeInsetsDirectional.only(
                                      start: index == 0 ? 0 : 6,
                                      end: 6,
                                    ),
                                    child: Align(
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      child: column,
                                    ),
                                  ),
                                ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 4,
                            children: [
                              reference,
                              title,
                              if (record.client.isNotEmpty) client,
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  status,
                                  if (record.startDate != null) date,
                                ],
                              ),
                            ],
                          ),
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 16,
                  color: financeOlive,
                ),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ContractFilePage extends StatefulWidget {
  const ContractFilePage({
    super.key,
    required this.controller,
    required this.companyId,
    required this.contractId,
    this.page,
    this.workspaceBuilder,
    this.onSelectPage,
    this.onBackToContracts,
  });

  final ContractPage? page;
  final ValueChanged<ContractPage>? onSelectPage;
  final VoidCallback? onBackToContracts;
  final Widget Function(
    ContractRecord? record,
    Widget content,
    Widget refreshButton,
  )?
  workspaceBuilder;
  final WorkspaceController controller;
  final String companyId;
  final String contractId;

  @override
  State<ContractFilePage> createState() => _ContractFilePageState();
}

class _FileResource<T> {
  T? value;
  bool settled = false;
  bool pending = false;
  Object? error;
  int request = 0;

  void clear() {
    request++;
    value = null;
    settled = false;
    pending = false;
    error = null;
  }
}

class _FileSection<T> extends _FileResource<RecordPage<T>> {
  final query = TextEditingController();
  _DateRange dates = _noDateRange;
  int requestedPage = 0;
  Timer? debounce;

  bool get filtered => query.text.trim().isNotEmpty || dates != _noDateRange;

  @override
  void clear() {
    super.clear();
    debounce?.cancel();
    query.clear();
    dates = _noDateRange;
    requestedPage = 0;
  }

  void dispose() {
    debounce?.cancel();
    query.dispose();
  }
}

class _ContractFilePageState extends State<ContractFilePage>
    with VisibleWorkspacePage<ContractFilePage> {
  @override
  void refreshOnReturn() => _workspaceChanged();

  final _record = _FileResource<ContractRecord>();
  final _goals = _FileSection<ContractGoal>();
  final _history = _FileSection<HistoryEntry>();
  late int _tab = widget.page?.index ?? 0;
  bool _opening = false;
  bool _scoped = false;
  bool _canManage = false;
  DateTime? _lastUpdatedAt;

  WorkspaceController get _controller => widget.controller;

  bool get _sameCompany =>
      _controller.hasCompany && _controller.company.id == widget.companyId;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_workspaceChanged);
    _workspaceChanged();
  }

  @override
  void didUpdateWidget(ContractFilePage old) {
    super.didUpdateWidget(old);
    if (widget.page != null && widget.page != old.page) {
      _selectTab(widget.page!.index);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_workspaceChanged);
    _goals.dispose();
    _history.dispose();
    super.dispose();
  }

  void _workspaceChanged() {
    final permitted = _sameCompany;
    final scopeChanged = permitted != _scoped;
    final canManage = permitted && _controller.canManage;
    if (scopeChanged || canManage != _canManage) {
      setState(() {
        _scoped = permitted;
        _canManage = canManage;
      });
    }
    if (!permitted) {
      _lastUpdatedAt = null;
      _record.clear();
      _goals.clear();
      _history.clear();
      return;
    }
    if (scopeChanged) {
      _lastUpdatedAt = _controller.lastUpdatedAt;
      _loadRecord();
      if (_tab != 0) _loadCurrentSection();
      return;
    }
    if (_lastUpdatedAt != _controller.lastUpdatedAt &&
        !_opening &&
        pageVisible) {
      _lastUpdatedAt = _controller.lastUpdatedAt;
      final quiet = _controller.quietUpdate;
      if (!_record.pending) _loadRecord(quiet: quiet && _record.settled);
      _loadCurrentSection(quiet: quiet);
    }
  }

  Future<void> _load<T>({
    required _FileResource<T> resource,
    required Future<T?> Function() read,
    required bool quiet,
    required bool Function(T? first, T? second) same,
  }) async {
    if (!_sameCompany) return;
    final request = ++resource.request;
    if (!quiet) {
      setState(() {
        resource.pending = true;
        resource.error = null;
      });
    }
    try {
      final value = await read();
      if (!mounted || request != resource.request || !_sameCompany) return;
      if (quiet &&
          resource.settled &&
          resource.error == null &&
          same(resource.value, value)) {
        return;
      }
      setState(() {
        resource.value = value;
        resource.settled = true;
        resource.pending = false;
        resource.error = null;
      });
    } catch (error) {
      if (!mounted || request != resource.request || !_sameCompany || quiet) {
        return;
      }
      setState(() {
        resource.error = error;
        resource.pending = false;
      });
    }
  }

  bool get _authorizedRecord =>
      _sameCompany &&
      _record.value?.companyId == widget.companyId &&
      _record.value?.id == widget.contractId;

  Future<void> _loadRecord({bool quiet = false}) async {
    final hadRecord = _authorizedRecord;
    await _load(
      resource: _record,
      read: () => _controller.loadContractRecord(widget.contractId),
      quiet: quiet,
      same: (a, b) => a?.id == b?.id && a?.version == b?.version,
    );
    if (mounted &&
        widget.workspaceBuilder != null &&
        !hadRecord &&
        _authorizedRecord) {
      _loadCurrentSection();
    }
  }

  bool _samePage<T>(RecordPage<T>? a, RecordPage<T>? b, String Function(T) id) {
    if (a == null || b == null) return a == b;
    if (a.total != b.total ||
        a.page != b.page ||
        a.records.length != b.records.length) {
      return false;
    }
    return a.records.indexed.every(
      (row) => id(row.$2) == id(b.records[row.$1]),
    );
  }

  void _loadGoals({int? page, bool quiet = false}) {
    _goals.debounce?.cancel();
    if (page != null) _goals.requestedPage = page;
    unawaited(
      _load(
        resource: _goals,
        read: () => _controller.loadContractGoalsPage(
          widget.contractId,
          page: _goals.requestedPage,
          pageSize: _pageSize,
          query: _goals.query.text,
          from: _goals.dates.from,
          to: _goals.dates.to,
        ),
        quiet: quiet,
        same: (a, b) => _samePage(a, b, (entry) => entry.id),
      ),
    );
  }

  void _loadHistory({int? page, bool quiet = false}) {
    _history.debounce?.cancel();
    if (page != null) _history.requestedPage = page;
    unawaited(
      _load(
        resource: _history,
        read: () => _controller.loadContractHistoryPage(
          widget.contractId,
          page: _history.requestedPage,
          pageSize: _pageSize,
          query: _history.query.text,
          from: _history.dates.from,
          to: _history.dates.to,
        ),
        quiet: quiet,
        same: (a, b) => _samePage(a, b, (entry) => entry.id),
      ),
    );
  }

  void _loadCurrentSection({bool quiet = false}) {
    if (widget.workspaceBuilder != null && !_authorizedRecord) return;
    if (_tab == 1 && (!_goals.pending || !quiet)) {
      _loadGoals(quiet: quiet && _goals.settled);
    } else if (_tab == 2 && (!_history.pending || !quiet)) {
      _loadHistory(quiet: quiet && _history.settled);
    }
  }

  void _refresh() {
    _loadRecord();
    _loadCurrentSection();
  }

  void _selectTab(int tab) {
    if (tab == _tab) return;
    setState(() => _tab = tab);
    if (widget.workspaceBuilder != null && !_authorizedRecord) return;
    if (tab == 1 && !_goals.pending) {
      _loadGoals(quiet: _goals.settled);
    }
    if (tab == 2 && !_history.pending) {
      _loadHistory(quiet: _history.settled);
    }
  }

  Future<void> _edit(ContractRecord record) async {
    if (_opening || !_canManage) return;
    _opening = true;
    try {
      final saved = await _showContractForm(
        context,
        _controller,
        record: record,
      );
      if (mounted && _sameCompany && saved) {
        _loadRecord(quiet: true);
        showFeedback(context, context.l10n.ctrSaved);
      }
    } finally {
      _opening = false;
    }
  }

  Future<void> _addEntry(ContractRecord record, {required bool history}) async {
    if (_opening || !_canManage) return;
    _opening = true;
    try {
      final saved = await showWorkspaceDialog<bool>(
        context: context,
        inlineGuide: true,
        useRootNavigator: false,
        builder: (_) => _EntryForm(
          controller: _controller,
          contract: record,
          history: history,
        ),
      );
      if (mounted && _sameCompany && saved == true) {
        if (history) {
          _loadHistory(quiet: _history.settled);
        } else {
          _loadGoals(quiet: _goals.settled);
        }
        showFeedback(
          context,
          history ? context.l10n.ctrEventAdded : context.l10n.ctrGoalAdded,
        );
      }
    } finally {
      _opening = false;
    }
  }

  Widget _loadNotice({required bool error, required VoidCallback retry}) {
    final l10n = context.l10n;
    if (!error) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: CircularProgressIndicator(semanticsLabel: l10n.ctrLoading),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FormError(text: l10n.ctrLoadError),
        TextButton(onPressed: retry, child: Text(l10n.ctrRetryLoad)),
      ],
    );
  }

  Future<void> _openSectionDates<T>(
    _FileSection<T> section,
    String title,
    VoidCallback resetPage,
  ) async {
    if (_opening) return;
    _opening = true;
    try {
      final l10n = context.l10n;
      final dates = await _chooseDateRange(
        context,
        range: section.dates,
        title: title,
        fromLabel: l10n.ctrRangeFrom,
        toLabel: l10n.ctrRangeTo,
      );
      if (mounted && _sameCompany && dates != null && dates != section.dates) {
        section.dates = dates;
        resetPage();
      }
    } finally {
      _opening = false;
    }
  }

  void _queueSearch<T>(_FileSection<T> section, VoidCallback resetPage) {
    section.debounce?.cancel();
    setState(() {
      section.pending = true;
      section.request++;
    });
    section.debounce = Timer(const Duration(milliseconds: 280), resetPage);
  }

  Widget _section<T>({
    required _FileSection<T> resource,
    required VoidCallback retry,
    required ValueChanged<int> changePage,
    required Widget Function(List<T>, bool) contents,
    required String searchLabel,
    required String dateLabel,
  }) {
    final l10n = context.l10n;
    final page = resource.value;
    void resetPage() => changePage(0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _ContractFilterGroup(
          inline: resource.dates == _noDateRange,
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: TextField(
                  controller: resource.query,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => resetPage(),
                  onChanged: (_) => _queueSearch(resource, resetPage),
                  decoration: InputDecoration(
                    labelText: uiOpt(searchLabel),
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: resource.query.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: l10n.ctrClearSearch,
                            onPressed: () {
                              resource.query.clear();
                              resetPage();
                            },
                            icon: const Icon(Icons.close),
                          ),
                  ),
                ),
              ),
            ),
            _ContractDateFilter(
              label: dateLabel,
              range: resource.dates,
              onPressed: () =>
                  _openSectionDates(resource, dateLabel, resetPage),
              onClear: () {
                resource.dates = _noDateRange;
                resetPage();
              },
            ),
          ],
        ),
        if (page == null)
          _loadNotice(error: resource.error != null, retry: retry)
        else ...[
          if (resource.pending)
            LinearProgressIndicator(semanticsLabel: l10n.ctrLoading),
          if (resource.error != null) _loadNotice(error: true, retry: retry),
          _ContractPagination(
            page: page.page,
            total: page.total,
            enabled: !resource.pending,
            onChanged: changePage,
          ),
          contents(page.records, resource.filtered),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final refreshButton = IconButton.outlined(
      onPressed: _record.pending || !_scoped ? null : _refresh,
      tooltip: l10n.ctrReload,
      icon: const Icon(Icons.refresh),
    );
    final workspace = widget.workspaceBuilder;
    if (workspace != null) {
      final record = _record.value;
      return workspace(
        _sameCompany &&
                record?.companyId == widget.companyId &&
                record?.id == widget.contractId
            ? record
            : null,
        _buildBody(),
        refreshButton,
      );
    }
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.maybePop(context),
        const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): () =>
            Navigator.maybePop(context),
      },
      child: Focus(
        autofocus: true,
        skipTraversal: true,
        child: Scaffold(
          appBar: AppBar(
            title: Text(l10n.ctrFile),
            actions: [if (_scoped) refreshButton],
          ),
          body: _buildBody(),
        ),
      ),
    );
  }

  Widget _buildBody() {
    final l10n = context.l10n;
    final record = _record.value;
    if (!_scoped ||
        (record != null &&
            (record.companyId != widget.companyId ||
                record.id != widget.contractId)) ||
        (record == null && _record.settled && _record.error == null)) {
      return Center(child: Text(l10n.ctrUnavailable));
    }
    if (record == null) {
      return Padding(
        padding: const EdgeInsets.all(_gutter),
        child: _loadNotice(error: _record.error != null, retry: _refresh),
      );
    }
    final page = widget.page;
    final heading = _ContractHeading(
      record: record,
      page: page,
      onBack: widget.onBackToContracts,
      onSelect: widget.onSelectPage,
    );
    if (page != null && page.index >= ContractPage.installation.index) {
      if (record.kind != 'installation') {
        return Center(child: Text(l10n.ctrUnavailable));
      }
      final client = _controller.repository.client;
      if (page == ContractPage.installation || page == ContractPage.followups) {
        return Column(
          children: [
            if (page == ContractPage.followups && _controller.canAdmin)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: InstallationOperatorButton(
                  client: client,
                  contract: record,
                ),
              ),
            Expanded(
              child: InstallationRegister(
                key: ValueKey((record.id, page)),
                heading: heading,
                contractId: record.id,
                client: client,
                followups: page == ContractPage.followups,
                employeeId: _controller.currentEmployee.id,
                onOpenDocument: (id) =>
                    openInstallationDocument(context, client, record.id, id),
                onUpload: (id, code, coico) => uploadInstallationDocument(
                  context,
                  client,
                  record.id,
                  id,
                  code,
                  coico,
                ),
              ),
            ),
          ],
        );
      }
      return InstallationReports(
        key: ValueKey((record.id, page)),
        heading: heading,
        contractId: record.id,
        client: client,
        report: page.name,
        employeeId: _controller.currentEmployee.id,
      );
    }
    return ListView(
      padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 16 : 24),
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1392),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                if (_record.pending)
                  LinearProgressIndicator(semanticsLabel: l10n.ctrLoading),
                if (_record.error != null)
                  _loadNotice(error: true, retry: _refresh),
                heading,
                if (widget.page == null)
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final (index, label) in [
                        l10n.ctrData,
                        l10n.ctrGoals,
                        l10n.ctrHistory,
                      ].indexed)
                        ChoiceChip(
                          label: Text(ui(label)),
                          selected: index == _tab,
                          onSelected: (_) {
                            _selectTab(index);
                          },
                        ),
                    ],
                  ),
                switch (_tab) {
                  1 => _section(
                    resource: _goals,
                    retry: _loadGoals,
                    searchLabel: l10n.ctrSearchGoals,
                    dateLabel: l10n.ctrDueDateFilter,
                    changePage: (page) => _loadGoals(page: page),
                    contents: (goals, filtered) => _GoalsSection(
                      goals: goals,
                      filtered: filtered,
                      onAdd: _canManage
                          ? () => _addEntry(record, history: false)
                          : null,
                    ),
                  ),
                  2 => _section(
                    resource: _history,
                    retry: _loadHistory,
                    searchLabel: l10n.ctrSearchHistory,
                    dateLabel: l10n.ctrEventDateFilter,
                    changePage: (page) => _loadHistory(page: page),
                    contents: (entries, filtered) => _HistorySection(
                      history: entries,
                      filtered: filtered,
                      onAdd: _canManage
                          ? () => _addEntry(record, history: true)
                          : null,
                    ),
                  ),
                  _ => _ContractSummary(
                    record: record,
                    onEdit: _canManage ? () => _edit(record) : null,
                  ),
                },
              ],
            ),
          ),
        ),
      ],
    );
  }
}

String contractPageLabel(BuildContext context, ContractPage page) =>
    switch (page) {
      ContractPage.details => context.l10n.scopeDetails,
      ContractPage.goals => context.l10n.ctrGoals,
      ContractPage.history => context.l10n.ctrHistory,
      ContractPage.installation => bi('Installation register', 'سجل التركيبات'),
      ContractPage.followups => bi('Fatma’s follow-ups', 'متابعات فاطمة'),
      ContractPage.summary => bi('Installation summary', 'ملخص التركيبات'),
      ContractPage.handover => bi(
        'Installation and handover',
        'التركيب والتسليم',
      ),
      ContractPage.matrix => bi('Zone and contractor', 'الزون والمقاول'),
    };

class _ContractHeading extends StatelessWidget {
  const _ContractHeading({
    required this.record,
    required this.page,
    this.onBack,
    this.onSelect,
  });

  final ContractRecord record;
  final ContractPage? page;
  final VoidCallback? onBack;
  final ValueChanged<ContractPage>? onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    final active = page;
    final inFile =
        active == null || active.index < ContractPage.installation.index;
    final link = active == null || onSelect == null
        ? null
        : MenuAnchor(
            menuChildren: [
              for (final pages in [
                if (record.kind == 'installation') ...[
                  [ContractPage.installation, ContractPage.followups],
                  [
                    ContractPage.summary,
                    ContractPage.handover,
                    ContractPage.matrix,
                  ],
                ],
                [
                  ContractPage.details,
                  ContractPage.goals,
                  ContractPage.history,
                ],
              ]) ...[
                if (pages.first !=
                    (record.kind == 'installation'
                        ? ContractPage.installation
                        : ContractPage.details))
                  const Divider(),
                for (final item in pages)
                  MenuItemButton(
                    key: ValueKey('contract-${item.name}'),
                    onPressed: () => onSelect!(item),
                    trailingIcon: item == active
                        ? const Icon(Icons.check, size: 18)
                        : null,
                    child: Text(contractPageLabel(context, item)),
                  ),
              ],
            ],
            builder: (_, menu, _) => OutlinedButton.icon(
              key: const ValueKey('contract-pages'),
              iconAlignment: IconAlignment.end,
              icon: const Icon(Icons.expand_more, size: 18),
              onPressed: () => menu.isOpen ? menu.close() : menu.open(),
              label: Text(contractPageLabel(context, active)),
            ),
          );
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 4,
          children: [
            Semantics(
              label: l10n.ctrReference,
              child: SelectableText(
                record.reference,
                textDirection: TextDirection.ltr,
                style: text.titleSmall?.copyWith(color: Colors.white),
              ),
            ),
            _StatusPill(status: record.status),
          ],
        ),
        const SizedBox(height: 4),
        Semantics(
          header: true,
          child: Text(
            record.title,
            style: (inFile ? text.headlineSmall : text.titleMedium)?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
    return WorkspaceBanner(
      compact: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stacked =
              constraints.maxWidth <
              570 * MediaQuery.textScalerOf(context).scale(16) / 16;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                spacing: 12,
                children: [
                  if (onBack != null)
                    IconButton.outlined(
                      key: const ValueKey('back-to-contracts'),
                      style: WorkspaceBanner.iconStyle,
                      onPressed: onBack,
                      tooltip: bi('Back to contracts', 'العودة إلى العقود'),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                  Expanded(child: identity),
                  if (!stacked && link != null) link,
                ],
              ),
              if (stacked && link != null) ...[const SizedBox(height: 8), link],
            ],
          );
        },
      ),
    );
  }
}

class _ContractPagination extends StatelessWidget {
  const _ContractPagination({
    required this.page,
    required this.total,
    required this.enabled,
    required this.onChanged,
  });

  final int page;
  final int total;
  final bool enabled;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final pageCount = (total + _pageSize - 1) ~/ _pageSize;
    return WorkspacePager(
      page: page,
      totalPages: pageCount,
      hasNext: page + 1 < pageCount,
      enabled: enabled,
      onChanged: onChanged,
    );
  }
}

class _ContractSummary extends StatelessWidget {
  const _ContractSummary({required this.record, this.onEdit});

  final ContractRecord record;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeading(
            title: context.l10n.ctrData,
            compact: true,
            action: onEdit == null
                ? null
                : FilledButton.icon(
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined),
                    label: Text(context.l10n.ctrEdit),
                  ),
          ),
          const SizedBox(height: 16),
          _AdaptivePair(
            first: RecordValue(
              label: context.l10n.ctrClient,
              selectable: true,
              value: record.client.isEmpty
                  ? context.l10n.ctrPendingValue
                  : record.client,
            ),
            second: RecordValue(
              label: context.l10n.ctrKind,
              selectable: true,
              value: context.l10n.ctrInstallation,
            ),
            crossAxisAlignment: CrossAxisAlignment.start,
          ),
          const SizedBox(height: 14),
          _AdaptivePair(
            first: RecordValue(
              label: context.l10n.ctrStartDate,
              selectable: true,
              value: record.startDate == null
                  ? context.l10n.ctrUnspecified
                  : _date(context, record.startDate!),
            ),
            second: RecordValue(
              label: context.l10n.ctrEndDate,
              selectable: true,
              value: record.endDate == null
                  ? context.l10n.ctrUnspecified
                  : _date(context, record.endDate!),
            ),
            crossAxisAlignment: CrossAxisAlignment.start,
          ),
          const SizedBox(height: 14),
          RecordValue(
            label: context.l10n.ctrScope,
            selectable: true,
            value: record.scope.isEmpty
                ? context.l10n.ctrPendingValue
                : record.scope,
          ),
        ],
      ),
    );
  }
}

class _GoalsSection extends StatelessWidget {
  const _GoalsSection({
    required this.goals,
    required this.filtered,
    this.onAdd,
  });

  final List<ContractGoal> goals;
  final bool filtered;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeading(
            title: context.l10n.ctrGoals,
            compact: true,
            action: onAdd == null
                ? null
                : FilledButton.icon(
                    onPressed: onAdd,
                    icon: const Icon(Icons.add),
                    label: Text(context.l10n.ctrAddGoal),
                  ),
          ),
          const Divider(height: 24),
          if (goals.isEmpty)
            Text(
              filtered
                  ? context.l10n.ctrNoSectionResults
                  : context.l10n.ctrNoGoals,
            ),
          for (final (index, goal) in goals.indexed) ...[
            if (index > 0) const Divider(height: 28),
            Text(ui(goal.title), style: theme.textTheme.titleMedium),
            if (goal.dueDate != null) ...[
              const SizedBox(height: 4),
              Text(
                context.l10n.ctrDue(_date(context, goal.dueDate!)),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (goal.notes.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(goal.notes),
            ],
          ],
        ],
      ),
    );
  }
}

class _HistorySection extends StatelessWidget {
  const _HistorySection({
    required this.history,
    required this.filtered,
    this.onAdd,
  });

  final List<HistoryEntry> history;
  final bool filtered;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localizations = MaterialLocalizations.of(context);
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeading(
            title: context.l10n.ctrHistory,
            compact: true,
            action: onAdd == null
                ? null
                : FilledButton.icon(
                    onPressed: onAdd,
                    icon: const Icon(Icons.add),
                    label: Text(context.l10n.ctrAddEvent),
                  ),
          ),
          const Divider(height: 24),
          if (history.isEmpty)
            Text(
              filtered
                  ? context.l10n.ctrNoSectionResults
                  : context.l10n.ctrNoEvents,
            ),
          for (final (index, entry) in history.indexed) ...[
            if (index > 0) const Divider(height: 28),
            Text(ui(entry.title), style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              _date(context, entry.eventDate),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (entry.notes.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(entry.notes),
            ],
            const SizedBox(height: 8),
            RecordValue(
              label: context.l10n.ctrSource,
              value: entry.source,
              identifier: _isIdentifier(entry.source),
              selectable: true,
            ),
            const SizedBox(height: 6),
            Text(
              context.l10n.ctrRecorded(
                _date(context, entry.createdAt.toLocal()),
                localizations.formatTimeOfDay(
                  TimeOfDay.fromDateTime(entry.createdAt.toLocal()),
                ),
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

Future<void> createProjectContract(
  BuildContext context,
  WorkspaceController controller,
) async {
  await _showContractForm(context, controller);
}

Future<bool> _showContractForm(
  BuildContext context,
  WorkspaceController controller, {
  ContractRecord? record,
}) async {
  final companyId = record?.companyId ?? controller.company.id;
  final saved = await showWorkspaceDialog<bool>(
    context: context,
    inlineGuide: true,
    useRootNavigator: false,
    builder: (_) => _ContractForm(
      controller: controller,
      companyId: companyId,
      record: record,
    ),
  );
  return saved == true;
}

class _ContractForm extends StatefulWidget {
  const _ContractForm({
    required this.controller,
    required this.companyId,
    this.record,
  });

  final WorkspaceController controller;
  final String companyId;
  final ContractRecord? record;

  @override
  State<_ContractForm> createState() => _ContractFormState();
}

FormDraftKey? _formDraftKey(
  WorkspaceController controller,
  String companyId,
  String entity,
  String? recordId,
) {
  final userId = controller.repository.userId;
  if (userId == null) return null;
  return FormDraftKey(
    userId: userId,
    companyId: companyId,
    entity: entity,
    recordId: recordId,
  );
}

mixin _RecoverableForm<T extends StatefulWidget> on State<T> {
  late final autosave = FormDraftAutosave(draftKey);
  bool _draftReady = false;

  FormDraftKey? get draftKey;
  Iterable<TextEditingController> get draftControllers;
  FormDraft captureDraft();
  void applyDraft(FormDraft draft);

  @override
  void initState() {
    super.initState();
    for (final text in draftControllers) {
      text.addListener(stageDraft);
    }
    _restoreDraft();
  }

  Future<void> _restoreDraft() async {
    final recovered = await autosave.restore();
    if (!mounted) return;
    setState(() {
      if (recovered != null) {
        try {
          applyDraft(recovered);
        } on TypeError {
          autosave.value = FormDraftStatus.unavailable;
        } on FormatException {
          autosave.value = FormDraftStatus.unavailable;
        }
      }
      autosave.rememberInitial(captureDraft());
      _draftReady = true;
    });
  }

  void stageDraft() {
    if (_draftReady) autosave.stage(captureDraft());
  }

  @override
  void dispose() {
    for (final text in draftControllers) {
      text.removeListener(stageDraft);
      text.dispose();
    }
    autosave.dispose();
    super.dispose();
  }
}

void _closeCurrentPopup<T>(BuildContext context, [T? result]) {
  if (ModalRoute.of(context)?.isCurrent == true) {
    Navigator.of(context).pop(result);
  }
}

String? _draftDay(DateTime? date) => date?.toIso8601String().split('T').first;

DateTime? _dateFromDraft(Object? day) =>
    day == null ? null : DateTime.parse(day as String);

Map<String, Object?> _contractBaseline(ContractRecord record) => {
  'reference': record.reference,
  'title': record.title,
  'client': record.client,
  'scope': record.scope,
  'status': record.status,
  'start_date': _draftDay(record.startDate),
  'end_date': _draftDay(record.endDate),
};

class _ContractFormState extends State<_ContractForm>
    with _RecoverableForm<_ContractForm> {
  late String _id = widget.record?.id ?? widget.controller.newId();
  late final _reference = TextEditingController(text: widget.record?.reference);
  late final _title = TextEditingController(text: widget.record?.title);
  late final _client = TextEditingController(text: widget.record?.client);
  late final _scope = TextEditingController(text: widget.record?.scope);
  late String _status = widget.record?.status ?? 'draft';
  late ContractRecord? _baseline = widget.record;
  int _mergeRevision = 0;
  late bool _details = widget.record != null;
  bool _dateEdited = false;
  late DateTime? _startDate = widget.record?.startDate;
  late DateTime? _endDate = widget.record?.endDate;
  String? _startDateText;
  String? _endDateText;

  @override
  FormDraftKey? get draftKey => _formDraftKey(
    widget.controller,
    widget.companyId,
    'contract',
    widget.record?.id,
  );

  @override
  Iterable<TextEditingController> get draftControllers => [
    _reference,
    _title,
    _client,
    _scope,
  ];

  @override
  FormDraft captureDraft() => FormDraft(
    id: _id,
    version: _baseline?.version,
    values: {
      'reference': _reference.text,
      'title': _title.text,
      'client': _client.text,
      'scope': _scope.text,
      'status': _status,
      'start_date': _draftDay(_startDate),
      'end_date': _draftDay(_endDate),
      'details': _details,
      'start_text': _startDateText,
      'end_text': _endDateText,
      if (_baseline != null) 'baseline': _contractBaseline(_baseline!),
    },
  );

  @override
  void applyDraft(FormDraft draft) {
    final values = draft.values;
    final reference = values['reference'] as String;
    final title = values['title'] as String;
    final client = values['client'] as String;
    final scope = values['scope'] as String;
    final status = values['status'] as String;
    final start = _dateFromDraft(values['start_date']);
    final end = _dateFromDraft(values['end_date']);
    final details = values['details'] as bool;
    final startText = values['start_text'] as String?;
    final endText = values['end_text'] as String?;
    final original = widget.record;
    final baseline = original == null
        ? null
        : ContractRecord.fromRow({
            ...(values['baseline'] as Map<String, dynamic>),
            'id': original.id,
            'company_id': original.companyId,
            'kind': original.kind,
            'created_at': original.createdAt.toIso8601String(),
            'version': draft.version as int,
          });
    if (!const {'draft', 'active', 'closed'}.contains(status)) {
      throw const FormatException('Invalid local contract status.');
    }
    _id = original?.id ?? draft.id;
    _reference.text = reference;
    _title.text = title;
    _client.text = client;
    _scope.text = scope;
    _status = status;
    _startDate = start;
    _endDate = end;
    _details = details;
    _startDateText = startText;
    _endDateText = endText;
    _dateEdited =
        (startText?.isNotEmpty ?? false) || (endText?.isNotEmpty ?? false);
    _baseline = baseline;
  }

  Future<void> _save() {
    final controller = widget.controller;
    final record = widget.record;
    if (record == null) {
      return controller.createContract(
        id: _id,
        reference: _reference.text.trim(),
        title: _title.text.trim(),
        client: _client.text.trim(),
        status: _status,
        scope: _scope.text.trim(),
        startDate: _startDate,
        endDate: _endDate,
      );
    }
    return controller.updateContract(
      id: _id,
      version: _baseline!.version,
      reference: _reference.text.trim(),
      title: _title.text.trim(),
      client: _client.text.trim(),
      status: _status,
      scope: _scope.text.trim(),
      startDate: _startDate,
      endDate: _endDate,
    );
  }

  bool _isDirty() {
    final record = _baseline;
    return _reference.text != (record?.reference ?? '') ||
        _title.text != (record?.title ?? '') ||
        _client.text != (record?.client ?? '') ||
        _scope.text != (record?.scope ?? '') ||
        _status != (record?.status ?? 'draft') ||
        _dateEdited ||
        _startDate != record?.startDate ||
        _endDate != record?.endDate;
  }

  bool get _canWrite {
    final controller = widget.controller;
    return controller.hasCompany &&
        controller.company.id == widget.companyId &&
        controller.canManage;
  }

  Future<_WriteIssue?> _contractWriteError(Object error) async {
    if (error is! PostgrestException) return null;
    final l10n = context.l10n;
    if (widget.record != null &&
        (error.code == 'P0001' || error.code == '40001')) {
      return _WriteIssue(
        l10n.ctrConflict,
        label: l10n.ctrReview,
        onAction: _review,
        requiresAction: true,
      );
    }
    if (error.code != '23505') return null;
    if (!_canWrite) return _WriteIssue(l10n.ctrWriteDenied);
    ContractRecord? duplicate;
    try {
      duplicate = await widget.controller.findContractReference(
        _reference.text.trim(),
      );
    } catch (_) {
      return _WriteIssue(l10n.ctrDuplicate);
    }
    final canOpen =
        _canWrite &&
        duplicate != null &&
        duplicate.companyId == widget.companyId &&
        duplicate.id != _id;
    return _WriteIssue(
      l10n.ctrDuplicate,
      label: canOpen ? l10n.ctrOpenExisting : null,
      onAction: canOpen ? () => _openDuplicate(duplicate!) : null,
    );
  }

  Future<String?> _openDuplicate(ContractRecord record) async {
    final l10n = context.l10n;
    if (await _confirmClose(context) != _FormClose.discard || !mounted) {
      return l10n.ctrDuplicate;
    }
    if (!_canWrite) return l10n.ctrWriteDenied;
    await autosave.clear();
    if (!mounted || !_canWrite) return l10n.ctrWriteDenied;
    final navigator = Navigator.of(context);
    final controller = widget.controller;
    final router = Router.maybeOf(context)?.routerDelegate;
    navigator.pop(false);
    if (router is WorkspaceRouter) {
      router.go(
        ContractAddress(record.companyId, record.id, ContractPage.details).uri,
      );
      return null;
    }
    navigator.push<void>(
      MaterialPageRoute(
        builder: (_) => ContractFilePage(
          controller: controller,
          companyId: record.companyId,
          contractId: record.id,
        ),
      ),
    );
    return null;
  }

  Future<String?> _review() async {
    final l10n = context.l10n;
    if (!_canWrite) return l10n.ctrWriteDenied;
    final ContractRecord? latest;
    try {
      latest = await widget.controller.loadContractRecord(_id);
    } catch (_) {
      return l10n.ctrLatestUnavailable;
    }
    if (!mounted) return null;
    if (!_canWrite) return l10n.ctrWriteDenied;
    if (latest == null || latest.companyId != widget.companyId) {
      return l10n.ctrLatestUnavailable;
    }

    final baseline = _baseline!;
    T merged<T>(T original, T current, T edited) =>
        edited == original ? current : edited;
    final reference = merged(
      baseline.reference,
      latest.reference,
      _reference.text.trim(),
    );
    final title = merged(baseline.title, latest.title, _title.text.trim());
    final status = merged(baseline.status, latest.status, _status);
    final client = merged(baseline.client, latest.client, _client.text.trim());
    final scope = merged(baseline.scope, latest.scope, _scope.text.trim());
    final startDate = merged(baseline.startDate, latest.startDate, _startDate);
    final endDate = merged(baseline.endDate, latest.endDate, _endDate);

    String date(DateTime? value) => value == null ? '—' : _date(context, value);
    final fields = [
      (l10n.ctrReference, latest.reference, reference, TextDirection.ltr),
      (l10n.ctrName, latest.title, title, null),
      (
        l10n.ctrStatus,
        _statusLabel(context, latest.status),
        _statusLabel(context, status),
        null,
      ),
      (l10n.ctrClient, latest.client, client, null),
      (l10n.ctrScope, latest.scope, scope, null),
      (l10n.ctrStartDate, date(latest.startDate), date(startDate), null),
      (l10n.ctrEndDate, date(latest.endDate), date(endDate), null),
    ];
    final proceed = await showWorkspaceDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        title: PopupHeading(
          title: l10n.ctrReview,
          onClose: () => _closeCurrentPopup(context),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Text(l10n.ctrConflict),
              for (final (label, current, proposed, direction) in fields)
                if (current != proposed)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      const Divider(),
                      Text(
                        ui(label),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      RecordValue(
                        label: l10n.ctrCurrentValue,
                        value: current.isEmpty ? '—' : current,
                        identifier: direction == TextDirection.ltr,
                        selectable: true,
                      ),
                      RecordValue(
                        label: l10n.ctrProposedValue,
                        value: proposed.isEmpty ? '—' : proposed,
                        identifier: direction == TextDirection.ltr,
                        selectable: true,
                      ),
                    ],
                  ),
            ],
          ),
        ),
        actionsPadding: EdgeInsets.zero,
        actions: [
          ActionFooter(
            actions: [
              TextButton(
                onPressed: () => _closeCurrentPopup(context),
                child: Text(l10n.ctrCancel),
              ),
              FilledButton(
                onPressed: () => _closeCurrentPopup(context, true),
                child: Text(l10n.ctrKeepChanges),
              ),
            ],
          ),
        ],
      ),
    );
    if (proceed == true && mounted) {
      _draftReady = false;
      setState(() {
        _baseline = latest;
        _reference.text = reference;
        _title.text = title;
        _status = status;
        _client.text = client;
        _scope.text = scope;
        _startDate = startDate;
        _endDate = endDate;
        _startDateText = null;
        _endDateText = null;
        _mergeRevision += 1;
      });
      _draftReady = true;
      stageDraft();
    }
    return proceed == true ? null : l10n.ctrConflict;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final creating = widget.record == null;
    final draft = _status == 'draft';
    return _RecordDialog(
      title: creating ? l10n.ctrAddContract : l10n.ctrEdit,
      saveLabel: draft ? l10n.ctrSaveDraft : l10n.ctrSave,
      controller: widget.controller,
      companyId: widget.companyId,
      onSave: _save,
      autosave: autosave,
      ready: _draftReady,
      onWriteError: _contractWriteError,
      isDirty: _isDirty,
      fields: [
        _TextField(
          label: l10n.ctrReference,
          controller: _reference,
          direction: TextDirection.ltr,
          autofocus: true,
        ),
        _TextField(label: l10n.ctrName, controller: _title),
        DropdownButtonFormField<String>(
          key: ValueKey(_mergeRevision),
          initialValue: _status,
          isExpanded: true,
          barrierDismissible: false,
          decoration: InputDecoration(labelText: uiOpt(l10n.ctrStatus)),
          items: [
            popupCloseMenuItem<String>(),
            for (final status in ['draft', 'active', 'closed'])
              DropdownMenuItem(
                value: status,
                child: Text(ui(_statusLabel(context, status))),
              ),
          ],
          onChanged: (status) {
            setState(() => _status = status!);
            stageDraft();
          },
        ),
        if (!draft || _details) ...[
          _TextField(
            label: l10n.ctrClient,
            controller: _client,
            requiredText: !draft,
          ),
          _TextField(
            label: l10n.ctrScope,
            controller: _scope,
            lines: 3,
            requiredText: !draft,
          ),
        ],
        if (!_details)
          OutlinedButton.icon(
            onPressed: () {
              setState(() => _details = true);
              stageDraft();
            },
            icon: const Icon(Icons.expand_more),
            label: Text(l10n.ctrMore),
            style: OutlinedButton.styleFrom(
              alignment: AlignmentDirectional.centerStart,
            ),
          ),
        if (_details)
          _AdaptivePair(
            first: _DateField(
              key: ValueKey(('start', _mergeRevision)),
              label: l10n.ctrStartDate,
              value: _startDate,
              restoredText: _startDateText,
              onTextChanged: (text) => _startDateText = text,
              onEdit: () => _dateEdited = true,
              onChanged: (value) {
                setState(() => _startDate = value);
                stageDraft();
              },
            ),
            second: _DateField(
              key: ValueKey(('end', _mergeRevision)),
              label: l10n.ctrEndDate,
              value: _endDate,
              restoredText: _endDateText,
              onTextChanged: (text) => _endDateText = text,
              onEdit: () => _dateEdited = true,
              onChanged: (value) {
                setState(() => _endDate = value);
                stageDraft();
              },
              validator: (value) {
                final startDate = _startDate;
                if (value != null &&
                    startDate != null &&
                    value.isBefore(startDate)) {
                  return l10n.ctrInvalidEndDate;
                }
                return null;
              },
            ),
            crossAxisAlignment: CrossAxisAlignment.start,
          ),
      ],
    );
  }
}

class _EntryForm extends StatefulWidget {
  const _EntryForm({
    required this.controller,
    required this.contract,
    required this.history,
  });

  final WorkspaceController controller;
  final ContractRecord contract;
  final bool history;

  @override
  State<_EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<_EntryForm>
    with _RecoverableForm<_EntryForm> {
  late String _id = widget.controller.newId();
  final _title = TextEditingController();
  final _notes = TextEditingController();
  final _source = TextEditingController();
  DateTime? _selectedDate;
  String? _dateText;
  bool _dateEdited = false;

  @override
  FormDraftKey? get draftKey => _formDraftKey(
    widget.controller,
    widget.contract.companyId,
    widget.history ? 'history' : 'goal',
    widget.contract.id,
  );

  @override
  Iterable<TextEditingController> get draftControllers => [
    _title,
    _notes,
    _source,
  ];

  @override
  FormDraft captureDraft() => FormDraft(
    id: _id,
    values: {
      'title': _title.text,
      'notes': _notes.text,
      'source': _source.text,
      'date': _draftDay(_selectedDate),
      'date_text': _dateText,
    },
  );

  @override
  void applyDraft(FormDraft draft) {
    final values = draft.values;
    final title = values['title'] as String;
    final notes = values['notes'] as String;
    final source = values['source'] as String;
    final date = _dateFromDraft(values['date']);
    final dateText = values['date_text'] as String?;
    _id = draft.id;
    _title.text = title;
    _notes.text = notes;
    _source.text = source;
    _selectedDate = date;
    _dateText = dateText;
    _dateEdited = dateText?.isNotEmpty ?? false;
  }

  Future<void> _save() {
    final controller = widget.controller;
    final contractId = widget.contract.id;
    if (widget.history) {
      return controller.addContractHistory(
        id: _id,
        contractId: contractId,
        title: _title.text.trim(),
        notes: _notes.text.trim(),
        eventDate: _selectedDate!,
        source: _source.text.trim(),
      );
    }
    return controller.addContractGoal(
      id: _id,
      contractId: contractId,
      title: _title.text.trim(),
      notes: _notes.text.trim(),
      dueDate: _selectedDate,
    );
  }

  @override
  Widget build(BuildContext context) {
    final history = widget.history;
    return _RecordDialog(
      title: history ? context.l10n.ctrAddHistory : context.l10n.ctrAddGoal,
      saveLabel: history ? context.l10n.ctrSaveEvent : context.l10n.ctrSaveGoal,
      controller: widget.controller,
      companyId: widget.contract.companyId,
      onSave: _save,
      autosave: autosave,
      ready: _draftReady,
      isDirty: () =>
          _title.text.isNotEmpty ||
          _notes.text.isNotEmpty ||
          _source.text.isNotEmpty ||
          _selectedDate != null ||
          _dateEdited,
      fields: [
        _TextField(
          label: context.l10n.ctrTitle,
          controller: _title,
          autofocus: true,
        ),
        _DateField(
          label: history ? context.l10n.ctrEventDate : context.l10n.ctrDueDate,
          value: _selectedDate,
          restoredText: _dateText,
          onTextChanged: (text) => _dateText = text,
          onEdit: () => _dateEdited = true,
          requiredDate: history,
          onChanged: (value) {
            setState(() => _selectedDate = value);
            stageDraft();
          },
        ),
        if (history)
          _TextField(
            label: context.l10n.ctrSource,
            controller: _source,
            hint: context.l10n.ctrSourceHint,
          ),
        _TextField(
          label: context.l10n.ctrNotes,
          controller: _notes,
          lines: 3,
          requiredText: false,
        ),
      ],
    );
  }
}

class _WriteIssue {
  const _WriteIssue(
    this.message, {
    this.label,
    this.onAction,
    this.retry = false,
    this.requiresAction = false,
  });

  final String message;
  final String? label;
  final Future<String?> Function()? onAction;
  final bool retry;
  final bool requiresAction;
}

enum _FormClose { keepDraft, discard }

Future<_FormClose?> _confirmClose(
  BuildContext context, {
  bool canKeepDraft = false,
}) {
  final l10n = context.l10n;
  return showWorkspaceDialog<_FormClose>(
    context: context,
    useRootNavigator: false,
    builder: (context) => AlertDialog(
      title: PopupHeading(
        title: canKeepDraft ? l10n.draftCloseQuestion : l10n.ctrDiscardQuestion,
        onClose: () => _closeCurrentPopup(context),
      ),
      actionsPadding: EdgeInsets.zero,
      actions: [
        ActionFooter(
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => _closeCurrentPopup(context),
              child: Text(l10n.ctrContinueEditing),
            ),
            if (canKeepDraft)
              FilledButton(
                onPressed: () =>
                    _closeCurrentPopup(context, _FormClose.keepDraft),
                child: Text(l10n.draftKeepLocal),
              ),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: () => _closeCurrentPopup(context, _FormClose.discard),
              child: Text(l10n.ctrDiscard),
            ),
          ],
        ),
      ],
    ),
  );
}

class _RecordDialog extends StatefulWidget {
  const _RecordDialog({
    required this.title,
    required this.saveLabel,
    required this.controller,
    required this.companyId,
    required this.onSave,
    required this.fields,
    required this.isDirty,
    required this.autosave,
    required this.ready,
    this.onWriteError,
  });

  final String title;
  final String saveLabel;
  final WorkspaceController controller;
  final String companyId;
  final Future<void> Function() onSave;
  final List<Widget> fields;
  final bool Function() isDirty;
  final FormDraftAutosave autosave;
  final bool ready;
  final Future<_WriteIssue?> Function(Object)? onWriteError;

  @override
  State<_RecordDialog> createState() => _RecordDialogState();
}

class _RecordDialogState extends State<_RecordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _errorKey = GlobalKey();
  bool _saving = false;
  _WriteIssue? _error;
  bool _confirming = false;
  bool _reviewing = false;

  Future<void> _cancel() async {
    if (_saving || _reviewing || _confirming || !widget.ready) return;
    _confirming = true;
    final close = widget.isDirty()
        ? await _confirmClose(
            context,
            canKeepDraft:
                widget.autosave.key != null &&
                widget.autosave.value != FormDraftStatus.unavailable,
          )
        : _FormClose.discard;
    if (!mounted) return;
    switch (close) {
      case _FormClose.discard:
        await _clearDraft();
        if (mounted) _closeCurrentPopup(context, false);
      case _FormClose.keepDraft:
        if (await widget.autosave.flush() && mounted) {
          _closeCurrentPopup(context, false);
        }
      case null:
        break;
    }
    _confirming = false;
  }

  Future<void> _handleIssue(_WriteIssue issue) async {
    if (_saving || _reviewing || _confirming) return;
    setState(() => _reviewing = true);
    final error = await issue.onAction!();
    if (!mounted) return;
    setState(() {
      _reviewing = false;
      _error = error == null
          ? null
          : _WriteIssue(
              error,
              label: issue.label,
              onAction: issue.onAction,
              requiresAction: issue.requiresAction,
            );
    });
  }

  Future<void> _submit() async {
    if (_saving || _reviewing || _confirming || !widget.ready) return;
    final invalid = _formKey.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      final target = invalid.first.context;
      _revealAfterLayout(target);
      void findField(Element element) {
        final widget = element.widget;
        if (widget is EditableText) {
          widget.focusNode.requestFocus();
        } else {
          element.visitChildren(findField);
        }
      }

      target.visitChildElements(findField);
      return;
    }

    final controller = widget.controller;
    if (!controller.hasCompany ||
        !controller.canManage ||
        controller.company.id != widget.companyId) {
      _showError(_WriteIssue(context.l10n.ctrWriteDenied));
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.autosave.flush();
      if (!mounted) return;
      if (!controller.hasCompany ||
          !controller.canManage ||
          controller.company.id != widget.companyId) {
        _showError(_WriteIssue(context.l10n.ctrWriteDenied));
        return;
      }
      await widget.onSave();
      await _clearDraft();
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      final l10n = context.l10n;
      final issue = await widget.onWriteError?.call(error);
      if (!mounted) return;
      _showError(
        issue ??
            switch (error) {
              PostgrestException(code: '42501') => _WriteIssue(
                l10n.ctrWriteDenied,
              ),
              PostgrestException(code: '23514' || '22023') => _WriteIssue(
                l10n.ctrInvalidFields,
              ),
              PostgrestException(code: 'P0001' || '40001' || '23505') =>
                _WriteIssue(context.errorText(error)),
              _ => _WriteIssue(l10n.ctrWriteError, retry: true),
            },
      );
    }
  }

  Future<void> _clearDraft() async {
    final removed = await widget.autosave.clear();
    if (mounted && !removed && widget.autosave.key != null) {
      showFeedback(context, context.l10n.draftLocalClearFailed, error: true);
    }
  }

  void _showError(_WriteIssue message) {
    setState(() {
      _saving = false;
      _error = message;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final errorContext = _errorKey.currentContext;
      if (errorContext != null) _reveal(errorContext);
    });
  }

  void _revealAfterLayout(BuildContext target) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(target));
  }

  void _reveal(BuildContext target) {
    if (!target.mounted) return;
    Scrollable.ensureVisible(
      target,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    final l10n = context.l10n;
    final phone = MediaQuery.sizeOf(context).width < 500;
    final cancel = OutlinedButton(
      onPressed: _saving || _reviewing || !widget.ready ? null : _cancel,
      child: Text(l10n.ctrCancel),
    );
    final save = FilledButton(
      onPressed:
          _saving ||
              _reviewing ||
              !widget.ready ||
              error?.requiresAction == true
          ? null
          : _submit,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 8,
        children: [
          if (_saving)
            const SizedBox.square(
              dimension: 15,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          Flexible(
            child: Text(
              ui(
                _saving
                    ? l10n.ctrSaving
                    : error?.retry == true
                    ? l10n.ctrRetry
                    : widget.saveLabel,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _cancel},
        child: Dialog(
          insetPadding: phone ? EdgeInsets.zero : const EdgeInsets.all(16),
          clipBehavior: Clip.antiAlias,
          shape: phone ? const RoundedRectangleBorder() : null,
          child: SizedBox(
            width: 600,
            child: Column(
              mainAxisSize: phone ? MainAxisSize.max : MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: PopupHeading(
                    title: widget.title,
                    guideStep: () {
                      for (final field
                          in widget.fields.whereType<_TextField>()) {
                        if (field.requiredText &&
                            field.controller.text.trim().isEmpty) {
                          return bi(
                            'Complete ${field.label}.',
                            'أكمل ${field.label}.',
                          );
                        }
                      }
                      return null;
                    },
                    style: Theme.of(context).textTheme.headlineSmall,
                    onClose: _saving || _reviewing || !widget.ready
                        ? null
                        : _cancel,
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  fit: phone ? FlexFit.tight : FlexFit.loose,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                    child: Form(
                      key: _formKey,
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      child: AbsorbPointer(
                        absorbing: _saving || _reviewing,
                        child: FocusScope(
                          canRequestFocus: !_saving && !_reviewing,
                          descendantsAreFocusable: !_saving && !_reviewing,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 14,
                            children: [
                              if (widget.ready) ...widget.fields,
                              _LocalDraftFeedback(autosave: widget.autosave),
                              if (error != null)
                                Column(
                                  key: _errorKey,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _FormError(text: error.message),
                                    if (error.onAction != null)
                                      TextButton(
                                        onPressed: _reviewing
                                            ? null
                                            : () => _handleIssue(error),
                                        child: Text(ui(error.label!)),
                                      ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                ActionFooter(actions: [cancel, save]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LocalDraftFeedback extends StatelessWidget {
  const _LocalDraftFeedback({required this.autosave});

  final FormDraftAutosave autosave;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: autosave,
    builder: (context, status, _) {
      final l10n = context.l10n;
      final message = switch (status) {
        FormDraftStatus.loading => l10n.draftChecking,
        FormDraftStatus.restored => l10n.draftLocallyRestored,
        FormDraftStatus.saved => l10n.draftLocallySaved,
        FormDraftStatus.unavailable => l10n.draftLocalUnavailable,
        _ => null,
      };
      return message == null
          ? const SizedBox.shrink()
          : Semantics(
              liveRegion: true,
              child: Text(
                ui(message),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            );
    },
  );
}

class _TextField extends StatelessWidget {
  const _TextField({
    required this.label,
    required this.controller,
    this.lines = 1,
    this.requiredText = true,
    this.hint,
    this.direction,
    this.autofocus = false,
  });

  final String label;
  final TextEditingController controller;
  final int lines;
  final bool requiredText;
  final String? hint;
  final TextDirection? direction;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final fieldLabel = requiredText ? '$label *' : label;
    return TextFormField(
      autofocus: autofocus,
      controller: controller,
      textDirection: direction,
      minLines: lines,
      maxLines: lines == 1 ? 1 : lines + 2,
      textInputAction: lines == 1
          ? TextInputAction.next
          : TextInputAction.newline,
      decoration: InputDecoration(
        labelText: uiOpt(fieldLabel),
        hintText: uiOpt(hint),
      ),
      validator: (value) => requiredText && (value ?? '').trim().isEmpty
          ? context.l10n.ctrRequired
          : null,
    );
  }
}

const _dateInputExample = '2026/11/19';
final _dateInputFormat = DateFormat('yyyy/MM/dd', 'en');
final _dateInputPattern = RegExp(r'^\d{4}/\d{1,2}/\d{1,2}$');

DateTime? _parseDateInput(String? raw) {
  final value = contractSearchKey(raw?.trim() ?? '');
  if (!_dateInputPattern.hasMatch(value)) return null;
  final parsed = _dateInputFormat.tryParseStrict(value);
  return parsed != null && parsed.year > 0 ? parsed : null;
}

class _ContractCalendarDelegate extends GregorianCalendarDelegate {
  const _ContractCalendarDelegate();

  @override
  String formatCompactDate(
    DateTime date,
    MaterialLocalizations localizations,
  ) => _dateInputFormat.format(date);

  @override
  DateTime? parseCompactDate(
    String? input,
    MaterialLocalizations localizations,
  ) => _parseDateInput(input);
}

class _DateField extends StatefulWidget {
  const _DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.requiredDate = false,
    required this.onEdit,
    this.validator,
    this.restoredText,
    this.onTextChanged,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final bool requiredDate;
  final VoidCallback onEdit;
  final FormFieldValidator<DateTime>? validator;
  final String? restoredText;
  final ValueChanged<String>? onTextChanged;

  @override
  State<_DateField> createState() => _DateFieldState();
}

class _DateFieldState extends State<_DateField> {
  late final _input = TextEditingController(
    text:
        widget.restoredText ??
        (widget.value == null ? '' : _dateInputFormat.format(widget.value!)),
  );

  bool _picking = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final label = widget.requiredDate ? '${widget.label} *' : widget.label;
    return TextFormField(
      controller: _input,
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.start,
      keyboardType: TextInputType.datetime,
      textInputAction: TextInputAction.next,
      onChanged: (value) {
        widget.onEdit();
        widget.onTextChanged?.call(value);
        widget.onChanged(_parseDateInput(value));
      },
      decoration: InputDecoration(
        labelText: uiOpt(label),
        hintText: _dateInputExample,
        hintTextDirection: TextDirection.ltr,
        errorMaxLines: 4,
        suffixIcon: IconButton(
          tooltip: l10n.ctrSelectDate,
          onPressed: () async {
            if (_picking) return;
            _picking = true;
            final chosen = await showWorkspaceDialog<DateTime>(
              context: context,
              useRootNavigator: false,
              builder: (_) => WorkspaceDateDialog(
                firstDate: DateTime(1),
                lastDate: DateTime(9999, 12, 31),
                calendarDelegate: const _ContractCalendarDelegate(),
                fieldHintText: _dateInputExample,
                title: widget.label,
                initialDate: widget.value,
              ),
            );
            _picking = false;
            if (mounted && chosen != null) {
              _input.text = _dateInputFormat.format(chosen);
              widget.onEdit();
              widget.onTextChanged?.call(_input.text);
              widget.onChanged(chosen);
            }
          },
          icon: const Icon(Icons.calendar_today_outlined, size: 20),
        ),
      ),
      validator: (raw) {
        final text = raw?.trim() ?? '';
        if (text.isEmpty && widget.requiredDate) return l10n.ctrRequired;
        final value = _parseDateInput(text);
        if (text.isNotEmpty && value == null) return l10n.ctrInvalidDate;
        return widget.validator?.call(value);
      },
    );
  }
}

class _AdaptivePair extends StatelessWidget {
  const _AdaptivePair({
    required this.first,
    required this.second,
    this.firstFlex = 1,
    this.secondFlex = 1,
    this.crossAxisAlignment = CrossAxisAlignment.center,
  });

  final Widget first;
  final Widget second;
  final int firstFlex;
  final int secondFlex;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 480 ||
            MediaQuery.textScalerOf(context).scale(16) > 24) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [first, second],
          );
        }
        return Row(
          crossAxisAlignment: crossAxisAlignment,
          spacing: 16,
          children: [
            Expanded(flex: firstFlex, child: first),
            Expanded(flex: secondFlex, child: second),
          ],
        );
      },
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({
    required this.title,
    this.action,
    this.compact = false,
  });

  final String title;
  final Widget? action;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            ui(title),
            style: compact
                ? theme.textTheme.titleLarge
                : theme.textTheme.headlineMedium,
          ),
        ),
      ],
    );
    final button = action;
    if (button == null) return heading;
    return LayoutBuilder(
      builder: (context, constraints) {
        final largeText = MediaQuery.textScalerOf(context).scale(16) > 24;
        if (largeText || constraints.maxWidth < (compact ? 300 : 500)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [heading, button],
          );
        }
        return Row(
          spacing: 16,
          children: [
            Expanded(child: heading),
            button,
          ],
        );
      },
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(padding: const EdgeInsets.all(_gutter), child: child),
    );
  }
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({required this.title, this.description, this.action});

  final String title;
  final String? description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return _Panel(
      child: Column(
        spacing: 8,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(ui(title), style: Theme.of(context).textTheme.titleMedium),
          if (description != null) Text(description!),
          ?action,
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final active = status == 'active';
    final closed = status == 'closed';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: active
            ? colors.primaryContainer
            : closed
            ? colors.surfaceContainerHighest
            : colors.tertiaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        child: Text(
          ui(_statusLabel(context, status)),
          style: theme.textTheme.labelMedium?.copyWith(
            color: active
                ? colors.onPrimaryContainer
                : closed
                ? colors.onSurfaceVariant
                : colors.onTertiaryContainer,
          ),
        ),
      ),
    );
  }
}

class _FormError extends StatelessWidget {
  const _FormError({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(ui(text), style: TextStyle(color: colors.onErrorContainer)),
      ),
    );
  }
}
