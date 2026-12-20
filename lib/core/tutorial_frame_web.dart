import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

Widget tutorialFrame(
  String videoId,
  String title,
) => HtmlElementView.fromTagName(
  key: ValueKey(videoId),
  tagName: 'iframe',
  onElementCreated: (element) {
    final frame = element as web.HTMLIFrameElement;
    frame
      ..title = title
      ..style.border = '0'
      ..style.width = '100%'
      ..style.height = '100%'
      ..referrerPolicy = 'strict-origin-when-cross-origin'
      ..allow = 'encrypted-media; picture-in-picture; fullscreen'
      ..allowFullscreen = true
      ..src =
          'https://www.youtube-nocookie.com/embed/$videoId?hl=ar&rel=0&playsinline=1';
  },
);
