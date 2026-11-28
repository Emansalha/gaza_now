import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../news/news_models.dart';
import '../theme.dart';
import '../widgets/news_widgets.dart';
import 'news_alerts.dart';

OverlayEntry? _current;
AudioPlayer? _player;

/// Drops an alert banner from the top of the screen, over every page, with
/// the short news tone. Used for stories that arrive while the app is open.
void showNewsBanner(BuildContext context, Article a, {int count = 1}) {
  final overlay = Navigator.maybeOf(context, rootNavigator: true)?.overlay;
  if (overlay == null) return;
  _current?.remove();
  late OverlayEntry entry;
  void close() {
    if (_current == entry) _current = null;
    if (entry.mounted) entry.remove();
  }

  entry = OverlayEntry(
    builder: (ctx) => _Banner(
      article: a,
      count: count,
      onClose: close,
      onOpen: () {
        close();
        openArticle(context, a);
      },
    ),
  );
  _current = entry;
  overlay.insert(entry);
  _ring();
}

Future<void> _ring() async {
  if (!NewsAlerts.enabled) return;
  try {
    _player ??= AudioPlayer(playerId: 'news-alert');
    await _player!.stop();
    await _player!.play(AssetSource('sounds/news_alert.mp3'), volume: 1);
  } catch (_) {}
}

class _Banner extends StatefulWidget {
  final Article article;
  final int count;
  final VoidCallback onClose, onOpen;
  const _Banner({required this.article, required this.count, required this.onClose, required this.onOpen});
  @override
  State<_Banner> createState() => _BannerState();
}

class _BannerState extends State<_Banner> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 380))..forward();
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    _hide = Timer(const Duration(seconds: 7), _dismiss);
  }

  Future<void> _dismiss() async {
    _hide?.cancel();
    if (!mounted) return;
    await _c.reverse();
    widget.onClose();
  }

  @override
  void dispose() {
    _hide?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.article;
    final top = MediaQuery.paddingOf(context).top;
    return Positioned(
      top: top + 8,
      left: 10,
      right: 10,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, -1.4), end: Offset.zero)
            .animate(CurvedAnimation(parent: _c, curve: Curves.easeOutBack)),
        child: Dismissible(
          key: const ValueKey('news-banner'),
          direction: DismissDirection.up,
          onDismissed: (_) => widget.onClose(),
          child: Material(
            elevation: 10,
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: widget.onOpen,
              child: Container(
                decoration: const BoxDecoration(border: BorderDirectional(start: BorderSide(color: urgent, width: 5))),
                padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                child: Row(children: [
                  const CircleAvatar(
                    radius: 18,
                    backgroundColor: urgent,
                    child: Icon(Icons.notifications_active, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(
                        widget.count > 1 ? '${widget.count} أخبار جديدة • ${a.sourceName}' : 'خبر جديد • ${a.sourceName}',
                        style: const TextStyle(color: urgent, fontWeight: FontWeight.w800, fontSize: 12),
                      ),
                      const SizedBox(height: 2),
                      Text(a.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, height: 1.3)),
                    ]),
                  ),
                  IconButton(icon: const Icon(Icons.close, size: 18), onPressed: _dismiss, tooltip: 'إغلاق'),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
