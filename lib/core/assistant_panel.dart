import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'design.dart';
import 'tutorials.dart';
import 'workflow_assistant.dart';
export 'workflow_assistant.dart';

/// Keeps the current page mounted and editable alongside the guide.
class GuideWorkspace extends StatefulWidget {
  const GuideWorkspace({
    super.key,
    required this.child,
    required this.read,
    this.directory,
    this.resolvePath,
    this.dialog = false,
  });
  final bool dialog;
  final Iterable<(String, String)> Function()? directory;
  final VoidCallback? Function(String path)? resolvePath;
  final Widget child;
  final GuideSnapshot Function() read;
  @override
  State<GuideWorkspace> createState() => _GuideWorkspaceState();
}

class _GuideWorkspaceState extends State<GuideWorkspace> {
  bool open = false;
  final launcher = FocusNode(debugLabel: 'Open workflow assistant');
  String? Function()? dialogStep;
  GuideSnapshot read() {
    final screen = widget.read();
    final step = dialogStep?.call();
    if (step == null) return screen;
    return guide(
      screen.screen,
      step: step,
      scope: screen.scope,
      topic: screen.topic,
    );
  }

  void toggle() {
    setState(() => open = !open);
    if (!open && launcher.context != null) launcher.requestFocus();
  }

  @override
  void dispose() {
    launcher.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final width = math.min(
        c.maxWidth,
        MediaQuery.textScalerOf(context).scale(358).clamp(350.0, 430.0),
      );
      final dock = c.maxWidth - width >= 910;
      return Stack(
        fit: StackFit.expand,
        children: [
          Padding(
            padding: EdgeInsetsDirectional.only(end: open && dock ? width : 0),
            child: WorkspaceHelp(
              wrap: (child) => GuideWorkspace(
                dialog: true,
                read: widget.read,
                directory: widget.directory,
                child: child,
              ),
              launcher: widget.dialog
                  ? (step) => GuideButton(dialogStep: step)
                  : null,
              child: widget.child,
            ),
          ),
          if (open && !dock)
            ModalBarrier(
              color: const Color(0x360e2318),
              onDismiss: toggle,
              semanticsLabel: MaterialLocalizations.of(
                context,
              ).closeButtonTooltip,
            ),
          if (open)
            PositionedDirectional(
              top: 0,
              end: 0,
              bottom: 0,
              width: width,
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): toggle,
                },
                child: _AssistantPanel(
                  read: read,
                  close: toggle,
                  directory: widget.directory,
                  resolvePath: widget.resolvePath,
                ),
              ),
            ),
        ],
      );
    },
  );
}

class GuideButton extends StatelessWidget {
  const GuideButton({
    super.key,
    this.light = false,
    this.showLabel = false,
    this.dialogStep,
  });
  final String? Function()? dialogStep;
  final bool light, showLabel;
  @override
  Widget build(BuildContext context) {
    final host = context.findAncestorStateOfType<_GuideWorkspaceState>();
    if (host == null) return const SizedBox.shrink();
    void toggle() {
      host.dialogStep = dialogStep;
      host.toggle();
    }

    final label = bi('Ask AgroNova', 'اسأل أجرونوفا');
    const icon = Icon(Icons.auto_awesome_outlined, size: 20);
    return showLabel
        ? OutlinedButton.icon(
            focusNode: host.launcher,
            onPressed: toggle,
            icon: icon,
            label: Text(label),
          )
        : IconButton.outlined(
            focusNode: host.launcher,
            tooltip: label,
            style: light ? WorkspaceBanner.iconStyle : null,
            onPressed: toggle,
            icon: icon,
          );
  }
}

class _AssistantPanel extends StatefulWidget {
  const _AssistantPanel({
    required this.read,
    required this.close,
    this.directory,
    this.resolvePath,
  });
  final Iterable<(String, String)> Function()? directory;
  final VoidCallback? Function(String path)? resolvePath;
  final GuideSnapshot Function() read;
  final VoidCallback close;
  @override
  State<_AssistantPanel> createState() => _AssistantPanelState();
}

class _AssistantPanelState extends State<_AssistantPanel> {
  static final model = WorkflowAssistant();
  final input = TextEditingController();
  final scroll = ScrollController();
  final latestAnswer = GlobalKey();
  final turns = <(String, GuideReply, {bool live})>[];
  String query = '';
  String? language;
  GuideSnapshot? last;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(_afterFrame);
  }

  // One observer while open. This does not schedule frames, poll a database
  // or rely on the host rebuilding when a text controller changes.
  void _afterFrame(Duration _) {
    if (!mounted) return;
    _refresh();
    WidgetsBinding.instance.addPostFrameCallback(_afterFrame);
  }

  GuideSnapshot _refresh() {
    GuideSnapshot snapshot;
    try {
      snapshot = widget.read();
    } catch (_) {
      // If a record has an unexpected shape, do not reuse a previous answer.
      snapshot = guide('AgroNova');
    }
    if (last != snapshot || language != appLanguage.value) {
      final changed =
          last?.scope != snapshot.scope ||
          last?.screen != snapshot.screen ||
          language != appLanguage.value;
      if (changed && last != null) input.clear();
      setState(() {
        if (changed) {
          turns.clear();
          query = '';
        }
        language = appLanguage.value;
        last = snapshot;
      });
      if (changed && scroll.hasClients) scroll.jumpTo(0);
    }
    return snapshot;
  }

  void ask(String message, {GuideTopic? chosen}) {
    final s = message.trim();
    if (s.isEmpty) return;
    final before = last;
    final now = _refresh();
    if (before?.scope != now.scope || before?.screen != now.screen) return;
    final reply = model.reply(
      s,
      now,
      chosen: chosen,
      previous: turns.lastOrNull?.$2.topic,
      directory: widget.directory?.call() ?? const [],
    );
    input.clear();
    setState(() {
      query = '';
      if (turns.length >= 12) turns.removeAt(0);
      // The current check tracks edits. Retire it when the next question arrives.
      if (turns.lastOrNull?.live == true) turns.removeLast();
      turns.add((s, reply, live: now.step != null && reply.text == now.step));
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients) {
        final answer = latestAnswer.currentContext;
        if (answer != null) {
          Scrollable.ensureVisible(answer, alignment: 0.12);
        }
      }
    });
  }

  @override
  void dispose() {
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snap = last;
    final theme = Theme.of(context).textTheme;
    final searching = query.trim().length >= 2;
    final suggestions = <GuideTopic>{
      if (searching)
        ...model.search(query, context: snap?.topic).map((hit) => hit.topic)
      else ...[
        if (snap?.step != null &&
            snap!.suggestCheck &&
            turns.lastOrNull?.live != true)
          GuideTopic.next,
        if (turns.isEmpty) ...[
          ?snap?.topic,
          ...model.related(snap?.topic).take(3),
        ] else
          ...turns.last.$2.choices.take(3),
      ],
    };
    final lookup = searching ? query : turns.lastOrNull?.$1;
    final paths = lookup == null
        ? const <String>[]
        : model.paths(
            lookup,
            widget.directory?.call() ?? const [],
            topic: searching || turns.lastOrNull?.live == true
                ? null
                : turns.lastOrNull?.$2.topic,
          );
    final shortcuts = <Widget>[
      for (final path in paths)
        if (widget.resolvePath?.call(path) case final open?)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: WorkspaceOption(
              icon: Icons.open_in_new_rounded,
              label: searching
                  ? bi('Open $path', 'فتح $path')
                  : bi(
                      'Open ${path.split(' → ').last}',
                      'فتح ${path.split(' ← ').last}',
                    ),
              onPressed: () {
                widget.close();
                open();
              },
            ),
          )
        else if (searching)
          Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(path)),
    ];
    return Material(
      color: Colors.white,
      shape: const BorderDirectional(start: BorderSide(color: hairline)),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) {
            final tight = c.maxHeight < 360;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 6, 6),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.auto_awesome_outlined,
                        color: financeOlive,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          bi('Ask AgroNova', 'اسأل أجرونوفا'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.titleMedium,
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('guide-videos'),
                        tooltip: bi('Video help', 'دليل الفيديو'),
                        icon: const Icon(Icons.video_library_outlined),
                        onPressed: () =>
                            openTutorials(context, query: lookup ?? ''),
                      ),
                      IconButton(
                        tooltip: bi('Close assistant', 'إغلاق المساعد'),
                        onPressed: widget.close,
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                Expanded(
                  child: SingleChildScrollView(
                    controller: scroll,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (snap != null && !searching) ...[
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: financeSoft,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  snap.screen,
                                  style: theme.titleSmall?.copyWith(
                                    color: financeOliveDark,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (turns.lastOrNull?.live != true) ...[
                                  const SizedBox(height: 6),
                                  Semantics(
                                    liveRegion: true,
                                    child: Text(
                                      snap.step ??
                                          snap.topic?.instructions ??
                                          bi(
                                            'Search by task or field name.',
                                            'ابحث باسم المهمة أو الحقل.',
                                          ),
                                      key: const ValueKey('guide-current'),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                        if (searching) ...[
                          Text(
                            bi('Search the guide', 'البحث في الدليل'),
                            style: theme.titleSmall,
                          ),

                          if (paths.isEmpty && suggestions.isEmpty)
                            Text(
                              bi(
                                'Try the name of a screen or field.',
                                'جرّب اسم الشاشة أو الحقل.',
                              ),
                            ),
                        ],
                        if (!searching)
                          for (final (i, turn) in turns.indexed) ...[
                            const SizedBox(height: 16),
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: financeOlive,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  turn.$1,
                                  style: const TextStyle(color: Colors.white),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Semantics(
                              key: i == turns.length - 1 ? latestAnswer : null,
                              liveRegion: true,
                              child: SelectableText(
                                turn.live
                                    ? snap?.step ??
                                          snap?.topic?.instructions ??
                                          bi(
                                            'Check the form before saving.',
                                            'راجع النموذج قبل الحفظ.',
                                          )
                                    : turn.$2.text,
                              ),
                            ),
                          ],
                        const SizedBox(height: 12),
                        if (lookup != null && lookup.trim().length > 1)
                          ChatTutorials(
                            query: lookup,
                            topic: searching
                                ? catalogTask(query, context: snap?.topic)
                                : turns.lastOrNull?.$2.topic,
                          ),
                        ...shortcuts,
                        for (final topic in suggestions)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: WorkspaceOption(
                              label: topic.question,
                              onPressed: () =>
                                  ask(topic.question, chosen: topic),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const Divider(),
                Padding(
                  padding: EdgeInsets.all(tight ? 4 : 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: input,
                          key: const ValueKey('guide-question'),
                          maxLength: 240,
                          maxLines: tight ? 1 : 2,
                          minLines: 1,
                          autofocus: !tight,
                          enableSuggestions: false,
                          autocorrect: false,
                          textInputAction: TextInputAction.send,
                          onSubmitted: ask,
                          onChanged: (value) {
                            setState(() => query = value);
                            if (scroll.hasClients) scroll.jumpTo(0);
                          },
                          decoration: InputDecoration(
                            counterText: '',
                            hintText: bi('Ask or search…', 'اسأل أو ابحث…'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton.filled(
                        tooltip: bi('Send question', 'إرسال السؤال'),
                        onPressed: () => ask(input.text),
                        icon: const Icon(Icons.send_rounded),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
