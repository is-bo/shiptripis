/// How a conversation scrolls: the newest message at the bottom, older pages
/// read when the top comes near.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'chat_thread_controller.dart';

/// For a screen whose list is `reverse: true` and uses [scroll].
mixin ChatScroll<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final scroll = ScrollController();
  bool _loadingOlderFromScroll = false;

  ChatThreadController readThread();

  @override
  void initState() {
    super.initState();
    scroll.addListener(_loadOlderAtTop);
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  /// Follows a new message unless the member is reading further up.
  void followLatest(int? previous, int next) {
    if (next > (previous ?? 0) && (!scroll.hasClients || scroll.offset <= 80)) {
      scrollToLatest();
    }
  }

  void _loadOlderAtTop() {
    if (!scroll.hasClients || _loadingOlderFromScroll) return;
    final position = scroll.position;
    if (position.pixels < position.maxScrollExtent - 120) return;
    final controller = readThread();
    if (!controller.hasMoreOlder || controller.isLoadingOlder) return;

    _loadingOlderFromScroll = true;
    final oldPixels = position.pixels;
    unawaited(
      controller.loadOlder().whenComplete(() {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _loadingOlderFromScroll = false;
          if (!mounted || !scroll.hasClients) return;
          final newMaximum = scroll.position.maxScrollExtent;
          scroll.jumpTo(oldPixels.clamp(0, newMaximum));
        });
      }),
    );
  }
}
