import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

Widget tutorialFrame(String videoId, String title) =>
    _NativeFilm(key: ValueKey(videoId), videoId: videoId);

class _NativeFilm extends StatefulWidget {
  const _NativeFilm({required super.key, required this.videoId});
  final String videoId;
  @override
  State<_NativeFilm> createState() => _NativeFilmState();
}

class _NativeFilmState extends State<_NativeFilm> {
  WebViewController? controller;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      if (WebViewPlatform.instance == null) throw UnsupportedError('webview');
      final player = WebViewController();
      await player.setJavaScriptMode(JavaScriptMode.unrestricted);
      await player.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            return !request.isMainFrame ||
                    (uri?.scheme == 'https' &&
                        uri?.host == 'www.youtube-nocookie.com' &&
                        uri?.path == '/embed/${widget.videoId}')
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
          onWebResourceError: (e) {
            if (mounted && e.isForMainFrame == true) {
              setState(() => failed = true);
            }
          },
        ),
      );
      if (!mounted) return;
      setState(() => controller = player);
      await player.loadRequest(
        Uri.https('www.youtube-nocookie.com', '/embed/${widget.videoId}', {
          'hl': 'ar',
          'rel': '0',
          'playsinline': '1',
        }),
        headers: const {'Referer': 'https://com.agronova.agronova/'},
      );
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (failed) {
      return const Center(
        child: Text(
          'تعذّر تشغيل الفيديو هنا. افتحه على YouTube.',
          textAlign: TextAlign.center,
        ),
      );
    }
    if (controller == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return WebViewWidget(controller: controller!);
  }
}
