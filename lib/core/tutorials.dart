import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'package:url_launcher/url_launcher.dart';
import 'design.dart';
import 'help_links.dart';
import 'workflow_assistant.dart';
import 'workspace_route.dart';
import 'tutorial_frame_native.dart'
    if (dart.library.js_interop) 'tutorial_frame_web.dart';

String _clean(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r'[\u064B-\u065F\u0670ـ]'), '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .replaceAll(RegExp(r'[^a-z0-9\u0621-\u063A\u0641-\u064A]+'), ' ')
    .trim();

Set<String> _words(String text) => _clean(text)
    .split(' ')
    .map((s) => s.replaceFirst(RegExp(r'^(?:وال|ال)(?=.{3})'), ''))
    .where((s) => s.length >= 2 && !_noise.contains(s))
    .toSet();
const _noise = {
  'في',
  'من',
  'هو',
  'عن',
  'علي',
  'انا',
  'كيف',
  'ازاي',
  'اعمل',
  'اين',
  'فين',
  'ممكن',
  'عايز',
  'اريد',
  'عاوزه',
  'جديد',
  'جديده',
  'فيديو',
  'شرح',
  'طريقه',
  'اضيف',
  'اضافه',
  'تسجيل',
  'افتح',
  'لوسمحت',
  'how',
  'do',
  'to',
  'an',
  'the',
  'new',
  'create',
  'add',
  'video',
  'my',
  'can',
};

class Tutorial {
  Tutorial(
    this.slug,
    this.title,
    this.category,
    this.seconds,
    this.keywords,
    this.video,
  );
  final String slug, title, category, keywords, video;
  final int seconds;
  late final _headline = _words(title);
  late final _index = _words('$title $category $keywords');
  Iterable<String> get categories sync* {
    yield category;
    if (category != HelpLinks.categories['assets'] &&
        const {
          'manager-asset',
          'manager-quantity',
          'manager-specs',
          'manager-edit',
          'manager-pages',
          'manager-cleanup',
          'manager-csv',
          'entry-asset',
          'entry-serial',
          'entry-register',
        }.contains(slug)) {
      yield HelpLinks.categories['assets']!;
    }
  }

  String get length =>
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, "0")}';
  Uri get watch => Uri.https('www.youtube.com', '/watch', {'v': video});
  static List<Tutorial> parse(Object? source) {
    if (source is! List) throw const FormatException();
    final results = <String, Tutorial>{};
    for (final item in source) {
      if (item case {
        'slug': final String id,
        'title': final String label,
        'category': final String category,
        'keywords': final String tags,
        'video': final String video,
        'seconds': final int duration,
      }) {
        if (RegExp(r'^[a-z][a-z0-9-]{0,39}$').hasMatch(id) &&
            RegExp(r'^[\w-]{11}$').hasMatch(video) &&
            duration >= 30 &&
            duration <= 60 &&
            label.isNotEmpty) {
          final title = label
              .replaceAll('توليد الرمز', 'إنشاء الكود')
              .replaceAll('توليد رقم', 'إنشاء رقم')
              .replaceAll('توليد مسلسل', 'إنشاء رقم مسلسل')
              .replaceAll('توليد باركود', 'إنشاء باركود');
          results[id] = Tutorial(
            id,
            title,
            category == 'الأصول الثابتة'
                ? HelpLinks.categories['assets']!
                : category,
            duration,
            title == label ? tags : '$tags $label',
            video,
          );
        }
      }
    }
    return results.values.toList(growable: false);
  }
}

// IDs are read only from the signed-in directory. Never link a lesson the
// server did not authorize for the current employee.
List<String> _lessons(GuideTopic? topic) => switch (topic) {
  GuideTopic.purchasePrice => const ['manager-cost', 'inventory'],
  GuideTopic.assetQuantity => const [
    'manager-quantity',
    'manager-edit',
    'manager-asset',
  ],
  GuideTopic.assetAccounting ||
  GuideTopic.assetPosting ||
  GuideTopic.assetBook => const ['asset'],
  GuideTopic.assetSpecs => const [
    'manager-specs',
    'manager-asset',
    'entry-asset',
  ],
  GuideTopic.companyAssets => const [
    'manager-asset',
    'entry-asset',
    'manager-specs',
  ],
  GuideTopic.registerDelete ||
  GuideTopic.registerDescription => const ['manager-cleanup'],
  GuideTopic.registerEdit => const ['manager-edit', 'entry-register'],
  GuideTopic.registerSearch => const [
    'manager-pages',
    'entry-register',
    'manager-edit',
  ],
  GuideTopic.registerExport => const ['manager-csv', 'entry-register'],
  GuideTopic.labelPrint => const [
    'manager-print',
    'entry-labels',
    'manager-asset',
    'entry-serial',
  ],
  GuideTopic.sku ||
  GuideTopic.inventoryChoices ||
  GuideTopic.inventoryItem => const ['manager-item', 'entry-item', 'inventory'],
  GuideTopic.barcode => const [
    'manager-item',
    'entry-item',
    'manager-print',
    'entry-labels',
    'inventory',
  ],
  _ => const [],
};

List<Tutorial> findTutorials(
  Iterable<Tutorial> items,
  String query, {
  String? category,
  GuideTopic? topic,
}) {
  final terms = _words(query);
  final q = _clean(query);
  final intent = catalogTask(query) ?? topic;
  final asset = RegExp(r'اصل|اصول|asset|مسلسل|serial').hasMatch(q);
  final preferred = [
    if (intent == GuideTopic.assetQuantity &&
        RegExp(r'مسلسل|serial|منفصل|مختلف').hasMatch(q))
      'manager-edit',
    if (asset &&
        intent != GuideTopic.assetQuantity &&
        (intent == GuideTopic.labelPrint ||
            RegExp(r'مسلسل|باركود|serial|barcode').hasMatch(q))) ...[
      'manager-asset',
      'entry-serial',
    ],
    ..._lessons(intent),
    if (intent == null &&
        asset &&
        !RegExp(r'accounting|book|دفتر|ترحيل|اهلاك').hasMatch(q))
      ..._lessons(GuideTopic.companyAssets),
    if (intent == null &&
        RegExp(r'باركود|barcode|sku|تصنيف|اضيف صنف|add item').hasMatch(q))
      ..._lessons(GuideTopic.inventoryItem),
  ];
  final scored = <(int, Tutorial)>[];
  for (final item in items) {
    if (category != null && !item.categories.contains(category)) continue;
    if (query.trim().isEmpty) {
      scored.add((0, item));
      continue;
    }
    final rank = preferred.indexOf(item.slug);
    int score = rank < 0 ? 0 : 1000 - rank * 100;
    for (final term in terms) {
      if (item._headline.contains(term)) {
        score += 9;
      } else if (item._index.contains(term)) {
        score += 5;
      } else if (term.length >= 3 &&
          item._index.any((word) => word.startsWith(term))) {
        score += 3;
      }
    }
    if (score > 0) scored.add((score, item));
  }
  if (query.trim().isNotEmpty) scored.sort((a, b) => b.$1.compareTo(a.$1));
  return scored.map((x) => x.$2).toList(growable: false);
}

typedef TutorialLoader = Future<List<Tutorial>> Function();

class TutorialLibrary {
  static String? _user;
  static DateTime? _expires;
  static Future<List<Tutorial>>? _pending;
  static Future<List<Tutorial>> load() async {
    final session = Supabase.instance.client.auth.currentSession;
    if (session == null) throw StateError('Please sign in');
    if (_user == session.user.id &&
        _pending != null &&
        _expires!.isAfter(DateTime.now())) {
      return _pending!;
    }
    _user = session.user.id;
    _expires = DateTime.now().add(const Duration(minutes: 10));
    final request = _fetch(session.accessToken);
    _pending = request;
    try {
      return await request;
    } catch (_) {
      if (identical(request, _pending)) _pending = null;
      rethrow;
    }
  }

  static Future<List<Tutorial>> _fetch(String token) async {
    final uri = Uri.https(HelpLinks.host, '/api/tutorials');
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers['Authorization'] = 'Bearer $token';
    final reply = await http.Response.fromStream(
      await request.send().timeout(const Duration(seconds: 10)),
    ).timeout(const Duration(seconds: 10));
    if (reply.statusCode != 200) throw const FormatException();
    return Tutorial.parse(jsonDecode(utf8.decode(reply.bodyBytes)));
  }
}

Future<void> openTutorials(BuildContext context, {String query = ''}) async {
  final router = Router.maybeOf(context)?.routerDelegate;
  if (router is WorkspaceRouter) {
    router.openHelp(query);
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: '/help'),
      builder: (_) => TutorialPage(initialQuery: query),
    ),
  );
}

class TutorialPage extends StatefulWidget {
  const TutorialPage({
    super.key,
    this.initialQuery = '',
    this.initialCategory,
    this.onCategoryChanged,
    this.load = TutorialLibrary.load,
  });
  final String initialQuery;
  final String? initialCategory;
  final ValueChanged<String?>? onCategoryChanged;
  final TutorialLoader load;
  @override
  State<TutorialPage> createState() => _TutorialPageState();
}

class _TutorialPageState extends State<TutorialPage> {
  late final search = TextEditingController(text: widget.initialQuery);
  late Future<List<Tutorial>> source = widget.load();
  late String? category = widget.initialCategory;
  Tutorial? active;

  @override
  void didUpdateWidget(TutorialPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialCategory != widget.initialCategory) {
      category = widget.initialCategory;
      active = null;
      search.clear();
    }
  }

  void _chooseCategory(String? name) {
    if (name == category) return;
    setState(() {
      category = name;
      active = null;
      search.clear();
    });
    widget.onCategoryChanged?.call(name);
  }

  Future<void> _copyLink() async {
    final selected = category;
    final url = HelpLinks.share(selected).toString();
    try {
      await Clipboard.setData(ClipboardData(text: url));
      if (!mounted) return;
      showFeedback(
        context,
        selected == null
            ? bi('Help link copied', 'تم نسخ رابط الدليل')
            : bi('Category link copied', 'تم نسخ رابط القسم'),
      );
    } catch (_) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Text(bi('Copy link', 'نسخ الرابط')),
          content: SelectableText(url, textDirection: TextDirection.ltr),
          actions: [
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(ctx),
              icon: const Icon(Icons.close),
              label: Text(bi('Close', 'إغلاق')),
            ),
          ],
        ),
      );
    }
  }

  Widget _copyButton(BuildContext context) {
    final text = category == null
        ? bi('Copy help link', 'نسخ رابط الدليل')
        : bi('Copy category link', 'نسخ رابط القسم');
    const icon = Icon(Icons.link_rounded);
    const key = ValueKey('copy-help-link');
    if (MediaQuery.sizeOf(context).width < 530 ||
        MediaQuery.textScalerOf(context).scale(16) > 21) {
      return IconButton.outlined(
        key: key,
        onPressed: _copyLink,
        tooltip: text,
        icon: icon,
      );
    }
    return OutlinedButton.icon(
      key: key,
      onPressed: _copyLink,
      icon: icon,
      label: Text(text),
    );
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(bi('Video help', 'دليل الفيديو')),
        centerTitle: false,
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 16),
            child: _copyButton(context),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: FutureBuilder<List<Tutorial>>(
              future: source,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: OutlinedButton.icon(
                      onPressed: () => setState(() => source = widget.load()),
                      icon: const Icon(Icons.refresh),
                      label: Text(
                        bi('Retry loading videos', 'إعادة تحميل الفيديوهات'),
                      ),
                    ),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final all = snapshot.data!;
                final results = findTutorials(
                  all,
                  search.text,
                  category: category,
                );
                final catalog =
                    category == HelpLinks.categories['inventory'] ||
                    category == HelpLinks.categories['assets'];
                final task = catalogTask(
                  search.text,
                  context: catalog ? GuideTopic.inventoryItem : null,
                );
                final advice = [
                  for (final topic in [
                    GuideTopic.registerDescription,
                    GuideTopic.registerDelete,
                  ])
                    if ((catalog && search.text.trim().isEmpty ||
                            task == topic) &&
                        all.any(
                          (t) =>
                              t.slug == 'manager-edit' ||
                              topic == GuideTopic.registerDescription &&
                                  t.slug == 'entry-item',
                        ))
                      topic,
                ];
                final categories = all.expand((e) => e.categories).toSet();
                return LayoutBuilder(
                  builder: (context, bounds) {
                    final wide =
                        bounds.maxWidth >= 890 &&
                        MediaQuery.textScalerOf(context).scale(16) <= 23;
                    final list = ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        TextField(
                          key: const ValueKey('video-search'),
                          controller: search,
                          onChanged: (_) => setState(() => active = null),
                          textInputAction: TextInputAction.search,
                          onSubmitted: (_) {
                            if (results.isNotEmpty) {
                              setState(() => active = results.first);
                            }
                          },
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search),
                            labelText: bi(
                              'Search videos',
                              'ابحث عن خطوة أو شاشة',
                            ),
                            suffixIcon: search.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: bi('Clear', 'مسح'),
                                    icon: const Icon(Icons.close),
                                    onPressed: () => setState(() {
                                      search.clear();
                                      active = null;
                                    }),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (!wide && active != null) ...[
                          TutorialPlayer(
                            key: ValueKey(active!.video),
                            film: active!,
                            close: () => setState(() => active = null),
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (categories.length > 1) ...[
                          DropdownButtonFormField<String>(
                            key: ValueKey('video-category-${category ?? ''}'),
                            initialValue: categories.contains(category)
                                ? category
                                : '',
                            isExpanded: true,
                            barrierDismissible: false,
                            decoration: InputDecoration(
                              labelText: bi('Module', 'القسم'),
                            ),
                            items: [
                              DropdownMenuItem(
                                value: '',
                                child: Text(bi('All modules', 'كل الأقسام')),
                              ),
                              for (final name in categories)
                                DropdownMenuItem(
                                  value: name,
                                  child: Text(
                                    name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (v) =>
                                _chooseCategory(v == '' ? null : v),
                          ),
                          const SizedBox(height: 16),
                        ],
                        for (final topic in advice)
                          ExpansionTile(
                            key: ValueKey(topic),
                            initiallyExpanded: search.text.trim().isNotEmpty,
                            title: Text(topic.question),
                            leading: const Icon(Icons.help_outline),
                            childrenPadding: const EdgeInsets.fromLTRB(
                              16,
                              0,
                              16,
                              12,
                            ),
                            children: [Text(topic.instructions!)],
                          ),
                        if (advice.isNotEmpty) const SizedBox(height: 12),
                        if (results.isEmpty && advice.isEmpty)
                          Text(
                            all.isEmpty
                                ? bi(
                                    'No videos available yet',
                                    'لا توجد فيديوهات متاحة حاليًا',
                                  )
                                : bi(
                                    'No matching videos',
                                    'لا توجد فيديوهات مطابقة',
                                  ),
                          ),
                        for (final film in results)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _FilmButton(
                              film: film,
                              selected:
                                  (active ??
                                      (wide ? results.firstOrNull : null)) ==
                                  film,
                              onPressed: () {
                                FocusScope.of(context).unfocus();
                                if (!wide) {
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (ctx) => Scaffold(
                                        appBar: AppBar(
                                          title: Text(
                                            bi('Video help', 'دليل الفيديو'),
                                          ),
                                        ),
                                        body: SafeArea(
                                          child: ListView(
                                            padding: const EdgeInsets.all(12),
                                            children: [
                                              TutorialPlayer(film: film),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                  return;
                                }
                                setState(() => active = film);
                              },
                            ),
                          ),
                      ],
                    );
                    if (!wide || results.isEmpty) return list;
                    final chosen = active ?? results.first;
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 4, child: list),
                        Expanded(
                          flex: 6,
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(16),
                            child: TutorialPlayer(
                              key: ValueKey(chosen.video),
                              film: chosen,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _FilmButton extends StatelessWidget {
  const _FilmButton({
    required this.film,
    required this.onPressed,
    required this.selected,
  });
  final Tutorial film;
  final bool selected;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => WorkspaceOption(
    label: film.title,
    translateLabel: false,
    selected: selected ? true : null,
    icon: Icons.play_circle_outline_rounded,
    onPressed: onPressed,
    detail: Text(
      '${film.category}  ·  \u2066${film.length}\u2069',
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

class TutorialPlayer extends StatelessWidget {
  const TutorialPlayer({super.key, required this.film, this.close});
  final Tutorial film;
  final VoidCallback? close;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              film.title,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (close != null)
            IconButton(
              onPressed: close,
              tooltip: bi('Close video', 'إغلاق الفيديو'),
              icon: const Icon(Icons.close),
            ),
        ],
      ),
      const SizedBox(height: 8),
      LayoutBuilder(
        builder: (context, c) => c.maxWidth < 200
            ? const SizedBox.shrink()
            : SizedBox(
                height: math.max(200, c.maxWidth * 9 / 16),
                child: tutorialFrame(film.video, film.title),
              ),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () async {
          bool ok = false;
          try {
            ok = await launchUrl(
              film.watch,
              mode: LaunchMode.externalApplication,
            );
          } catch (_) {}
          if (!ok && context.mounted) {
            showFeedback(
              context,
              bi('Could not open YouTube', 'تعذّر فتح YouTube'),
            );
          }
        },
        icon: const Icon(Icons.open_in_new),
        label: Text(bi('Open on YouTube', 'فتح على YouTube')),
      ),
    ],
  );
}

class ChatTutorials extends StatefulWidget {
  const ChatTutorials({
    this.limit = 3,
    this.topic,
    super.key,
    required this.query,
    this.load = TutorialLibrary.load,
  });
  final String query;
  final TutorialLoader load;
  final int limit;
  final GuideTopic? topic;
  @override
  State<ChatTutorials> createState() => _ChatTutorialsState();
}

class _ChatTutorialsState extends State<ChatTutorials> {
  late final source = widget.load();
  Tutorial? active;
  @override
  void didUpdateWidget(ChatTutorials oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query || oldWidget.topic != widget.topic) {
      active = null;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Tutorial>>(
    future: source,
    builder: (context, s) {
      if (!s.hasData) return const SizedBox.shrink();
      final matches = findTutorials(
        s.data!,
        widget.query,
        topic: widget.topic,
      ).take(widget.limit);
      if (matches.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          if (active != null)
            TutorialPlayer(
              key: ValueKey(active!.video),
              film: active!,
              close: () => setState(() => active = null),
            )
          else ...[
            Text(
              bi('Video guides', 'شرح بالفيديو'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            for (final film in matches)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: _FilmButton(
                  film: film,
                  onPressed: () => setState(() => active = film),
                  selected: false,
                ),
              ),
          ],
          const SizedBox(height: 12),
        ],
      );
    },
  );
}
