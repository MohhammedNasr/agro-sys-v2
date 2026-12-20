import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'design.dart';
import 'workflow_assistant.dart';
export 'workflow_assistant.dart';

/// Keeps the current page mounted and editable alongside the guide.
class GuideWorkspace extends StatefulWidget {
  const GuideWorkspace({
    super.key,
    required this.child,
    required this.read,
    this.directory,
  });
  final Iterable<(String, String)> Function()? directory;
  final Widget child;
  final GuideSnapshot Function() read;
  @override
  State<GuideWorkspace> createState() => _GuideWorkspaceState();
}

class _GuideWorkspaceState extends State<GuideWorkspace> {
  bool open = false;
  final launcher = FocusNode(debugLabel: 'Open workflow assistant');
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
            child: widget.child,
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
                  read: widget.read,
                  close: toggle,
                  directory: widget.directory,
                ),
              ),
            ),
        ],
      );
    },
  );
}

class GuideButton extends StatelessWidget {
  const GuideButton({super.key, this.light = false, this.showLabel = false});
  final bool light, showLabel;
  @override
  Widget build(BuildContext context) {
    final host = context.findAncestorStateOfType<_GuideWorkspaceState>();
    if (host == null) return const SizedBox.shrink();
    final label = bi('Ask AgroNova', 'اسأل أجرونوفا');
    const icon = Icon(Icons.auto_awesome_outlined, size: 20);
    return showLabel
        ? OutlinedButton.icon(
            focusNode: host.launcher,
            onPressed: host.toggle,
            icon: icon,
            label: Text(label),
          )
        : IconButton.outlined(
            focusNode: host.launcher,
            tooltip: label,
            style: light ? WorkspaceBanner.iconStyle : null,
            onPressed: host.toggle,
            icon: icon,
          );
  }
}

class _AssistantPanel extends StatefulWidget {
  const _AssistantPanel({
    required this.read,
    required this.close,
    this.directory,
  });
  final Iterable<(String, String)> Function()? directory;
  final GuideSnapshot Function() read;
  final VoidCallback close;
  @override
  State<_AssistantPanel> createState() => _AssistantPanelState();
}

class _AssistantPanelState extends State<_AssistantPanel> {
  static final model = WorkflowAssistant();
  final input = TextEditingController();
  final scroll = ScrollController();
  final turns = <(String, String)>[];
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
    if (last != snapshot) {
      final changed =
          last?.scope != snapshot.scope || last?.screen != snapshot.screen;
      if (changed && last != null) input.clear();
      setState(() {
        turns.clear();
        last = snapshot;
      });
      if (scroll.hasClients) scroll.jumpTo(0);
    }
    return snapshot;
  }

  void ask(String query, {GuideTopic? chosen}) {
    final s = query.trim();
    if (s.isEmpty) return;
    final before = last;
    final now = _refresh();
    if (before != now) return;
    final topic = chosen ?? model.classify(s);
    final location = topic == null && widget.directory != null
        ? model.locate(s, widget.directory!())
        : null;
    input.clear();
    setState(() {
      if (turns.length >= 6) turns.removeAt(0);
      turns.add((s, location ?? model.answer(topic, now)));
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients) {
        scroll.jumpTo(scroll.position.maxScrollExtent);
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
    final suggestions = <GuideTopic>{
      GuideTopic.next,
      ?snap?.topic,
      if (snap?.topic == null) GuideTopic.home,
    };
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
                        Text(
                          bi(
                            'On-device help · Read only',
                            'مساعدة محلية · للقراءة فقط',
                          ),
                          style: theme.bodySmall?.copyWith(color: mutedInk),
                        ),
                        const SizedBox(height: 14),
                        if (snap != null) ...[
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
                                const SizedBox(height: 6),
                                Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    model.answer(GuideTopic.next, snap),
                                    key: const ValueKey('guide-current'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            bi(
                              'Uses the current screen. Refresh the page for changes made by others.',
                              'يعتمد على الشاشة الحالية. حدّث الصفحة لعرض تغييرات الآخرين.',
                            ),
                            style: theme.bodySmall?.copyWith(color: mutedInk),
                          ),
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final topic in suggestions)
                                OutlinedButton(
                                  onPressed: () =>
                                      ask(topic.question, chosen: topic),
                                  child: Text(topic.question),
                                ),
                            ],
                          ),
                        ],
                        for (final (q, a) in turns) ...[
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
                                q,
                                style: const TextStyle(color: Colors.white),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Semantics(liveRegion: true, child: SelectableText(a)),
                        ],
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
                          decoration: InputDecoration(
                            counterText: '',
                            hintText: bi('Ask about a step…', 'اسأل عن خطوة…'),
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
