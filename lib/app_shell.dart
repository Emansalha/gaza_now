import 'dart:async';

import 'package:flutter/material.dart';

import 'channel/channel_models.dart';
import 'channel/channel_page.dart';
import 'channel/channel_repository.dart';
import 'news/news_models.dart';
import 'news/news_repository.dart';
import 'notifications/alert_banner.dart';
import 'notifications/news_alerts.dart';
import 'pages/home_page.dart';
import 'pages/list_pages.dart';
import 'pages/map_page.dart';
import 'pages/privacy_page.dart';
import 'radio/radio.dart';
import 'theme.dart';
import 'widgets/news_widgets.dart';

class AppShell extends StatefulWidget {
  final ValueNotifier<bool> darkMode;
  final ChannelRepository channel;
  const AppShell({super.key, required this.darkMode, required this.channel});
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  static const channelTab = 2;
  int tab = 0;
  int unread = 0;
  late int _lastCount = widget.channel.posts.length;
  StreamSubscription<List<ChannelPost>>? _sub;

  NewsRepository? _news;
  DateTime? _seenUpdate;
  Timer? _autoRefresh, _askLater;
  AppLifecycleState _life = AppLifecycleState.resumed;
  bool _launchShown = false;

  @override
  void initState() {
    super.initState();
    _sub = widget.channel.watchPosts().listen(_onPosts);
    WidgetsBinding.instance.addObserver(this);
    NewsAlerts.instance.tapped.addListener(_openTapped);
    // New stories arrive on their own while the app is open.
    // Every minute: the Gaza outlets; every third minute: all sources.
    _autoRefresh = Timer.periodic(const Duration(minutes: 1), (t) {
      if (t.tick % 3 == 0) {
        _news?.refresh();
      } else {
        _news?.refreshQuick();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _openTapped();
      _askLater = Timer(const Duration(seconds: 2), NewsAlerts.instance.askPermissionOnce);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repo = NewsScope.read(context);
    if (!identical(repo, _news)) {
      _news?.removeListener(_onNews);
      _news = repo..addListener(_onNews);
      // News may have finished loading during the splash: check it right away.
      _seenUpdate = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onNews();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _life = state;
    if (state == AppLifecycleState.resumed) _news?.refresh();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _autoRefresh?.cancel();
    _askLater?.cancel();
    _news?.removeListener(_onNews);
    NewsAlerts.instance.tapped.removeListener(_openTapped);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// After every refresh: a notification (with its short tone) for every
  /// story that just arrived, whether the app is open or not.
  Future<void> _onNews() async {
    final repo = _news;
    if (repo == null || repo.loading || repo.lastUpdated == _seenUpdate) return;
    _seenUpdate = repo.lastUpdated;
    final open = _life == AppLifecycleState.resumed;
    // Open: our own banner + tone (always visible); the shade copy stays quiet.
    // In the background: a normal Android notification with the tone.
    final fresh = await NewsAlerts.instance.notifyNew(repo.prefs, repo.all);
    if (!NewsAlerts.instance.on.value) return;
    if (fresh.isEmpty) {
      // Every time the app opens: pop up the latest Gaza story once.
      if (!_launchShown && open && mounted && NewsAlerts.banners && repo.all.isNotEmpty) {
        _launchShown = true;
        final latest = repo.all.firstWhere((a) => a.isGaza, orElse: () => repo.all.first);
        showNewsBanner(context, latest, label: 'آخر خبر');
      }
      return;
    }
    _launchShown = true;
    // The in-app pop-up first, so nothing can stop it.
    if (open && mounted && NewsAlerts.banners) showNewsBanner(context, fresh.first, count: fresh.length);
    await NewsAlerts.instance.postNow(fresh, quiet: open);
  }

  /// A notification was tapped: open its story.
  void _openTapped() {
    final a = NewsAlerts.instance.tapped.value;
    if (a == null || !mounted) return;
    NewsAlerts.instance.tapped.value = null;
    setTab(0);
    openArticle(context, a);
  }

  void _onPosts(List<ChannelPost> posts) {
    final added = posts.length - _lastCount;
    _lastCount = posts.length;
    if (added <= 0 || !mounted || tab == channelTab) return;
    setState(() => unread += added);
    final latest = posts.first;
    if (latest.urgent && widget.channel.subscribed && !widget.channel.muted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: urgent,
        content: Text('عاجل: ${latest.text}', maxLines: 2, overflow: TextOverflow.ellipsis),
        action: SnackBarAction(label: 'عرض', textColor: Colors.white, onPressed: () => setTab(channelTab)),
      ));
    }
  }

  void setTab(int i) => setState(() {
        tab = i;
        if (i == channelTab) unread = 0;
      });

  void push(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  void openLive() => push(LivePage(channel: widget.channel));
  void openMap() => push(const MapPage());
  static const radioTab = 1;

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomePage(
        onOpenChannel: () => setTab(channelTab),
        onOpenLive: openLive,
        onOpenRadio: () => setTab(radioTab),
        onOpenMap: openMap,
      ),
      const RadioPage(),
      ChannelPage(repo: widget.channel, onOpenLive: openLive),
      const SavedPage(),
      MorePage(
        darkMode: widget.darkMode,
        onOpenChannel: () => setTab(channelTab),
        onOpenLive: openLive,
        onOpenMap: openMap,
        push: push,
      ),
    ];
    return Scaffold(
      appBar: tab == 4 || tab == channelTab
          ? null
          : AppBar(
              centerTitle: false,
              titleSpacing: 16,
              title: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: Image.asset('assets/images/logo.png', width: 34, height: 34),
                ),
                const SizedBox(width: 10),
                const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('غزة الآن', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 19, height: 1.1)),
                  Text('GAZA NOW', style: TextStyle(fontSize: 9, letterSpacing: 3, color: Colors.grey, height: 1.2)),
                ]),
              ]),
              ),
              actions: [
                IconButton(onPressed: () => push(const SearchPage()), icon: const Icon(Icons.search), tooltip: 'بحث'),
                IconButton(
                  onPressed: () => push(const UpdatesPage()),
                  icon: const Icon(Icons.notifications_none),
                  tooltip: 'آخر التحديثات',
                ),
                const SizedBox(width: 4),
              ],
            ),
      body: IndexedStack(index: tab, children: pages),
      bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
        if (tab != radioTab) MiniPlayer(onOpen: () => setTab(radioTab)),
        NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: setTab,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          const NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'الرئيسية'),
          const NavigationDestination(icon: Icon(Icons.radio_outlined), selectedIcon: Icon(Icons.radio), label: 'الراديو'),
          NavigationDestination(
            icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.campaign_outlined)),
            selectedIcon: const Icon(Icons.campaign),
            label: 'القناة',
          ),
          const NavigationDestination(icon: Icon(Icons.bookmark_border), selectedIcon: Icon(Icons.bookmark), label: 'المحفوظات'),
          const NavigationDestination(icon: Icon(Icons.menu), selectedIcon: Icon(Icons.menu_open), label: 'المزيد'),
        ],
        ),
      ]),
    );
  }
}

class MorePage extends StatelessWidget {
  final ValueNotifier<bool> darkMode;
  final VoidCallback onOpenChannel, onOpenLive, onOpenMap;
  final void Function(Widget) push;
  const MorePage({
    super.key,
    required this.darkMode,
    required this.onOpenChannel,
    required this.onOpenLive,
    required this.onOpenMap,
    required this.push,
  });

  @override
  Widget build(BuildContext context) {
    final repo = NewsScope.of(context);
    return ListView(padding: const EdgeInsets.all(16), children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [ink, teal], begin: Alignment.topRight, end: Alignment.bottomLeft),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(children: [
          Row(children: [
            ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.asset('assets/images/logo.png', width: 62, height: 62)),
            const SizedBox(width: 14),
            const Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('غزة الآن', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
                Text('أخبار غزة من مصادر موثوقة', style: TextStyle(color: Colors.white70)),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            _Stat(value: '${repo.gaza.length}', label: 'خبر عن غزة'),
            _Stat(value: '${repo.enabledSources.length}', label: 'مصادر'),
            _Stat(value: '${repo.saved.length}', label: 'محفوظ'),
          ]),
        ]),
      ),
      const SizedBox(height: 18),
      const SectionTitle('الأخبار'),
      const SizedBox(height: 8),
      Card(
        child: Column(children: [
          _Tile(Icons.verified_outlined, 'مصادر الأخبار', 'اختر المصادر وتعرّف على معايير الموثوقية', () => push(const SourcesPage())),
          const Divider(height: 1),
          _Tile(Icons.notifications_outlined, 'آخر التحديثات', 'خط زمني لأحدث أخبار غزة', () => push(const UpdatesPage())),
          const Divider(height: 1),
          _Tile(Icons.live_tv, 'البث المباشر', 'بث المراسلين والقنوات الإخبارية', onOpenLive),
          const Divider(height: 1),
          _Tile(Icons.map_outlined, 'خريطة غزة', 'خريطة حقيقية مع البحث وأخبار كل محافظة', onOpenMap),
          const Divider(height: 1),
          _Tile(Icons.campaign_outlined, 'قناة المراسلين', 'اشترك أو انضم كصحفي', onOpenChannel),
        ]),
      ),
      const SizedBox(height: 16),
      const SectionTitle('الإعدادات'),
      const SizedBox(height: 8),
      Card(
        child: Column(children: [
          ValueListenableBuilder<bool>(
            valueListenable: darkMode,
            builder: (_, dark, __) => SwitchListTile(
              secondary: const Icon(Icons.dark_mode_outlined),
              title: const Text('الوضع الداكن'),
              value: dark,
              activeThumbColor: teal,
              onChanged: (v) => darkMode.value = v,
            ),
          ),
          const Divider(height: 1),
          ValueListenableBuilder<bool>(
            valueListenable: NewsAlerts.instance.on,
            builder: (_, on, __) => SwitchListTile(
              secondary: const Icon(Icons.notifications_active_outlined),
              title: const Text('إشعارات الأخبار الجديدة'),
              subtitle: const Text('تنبيه فور وصول خبر جديد'),
              value: on,
              activeThumbColor: teal,
              onChanged: NewsAlerts.instance.setOn,
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: NewsAlerts.instance.gazaOnly,
            builder: (_, g, __) => SwitchListTile(
              secondary: const Icon(Icons.location_on_outlined),
              title: const Text('إشعارات غزة وفلسطين فقط'),
              value: g,
              activeThumbColor: teal,
              onChanged: NewsAlerts.instance.on.value ? NewsAlerts.instance.setGazaOnly : null,
            ),
          ),
          _Tile(Icons.notification_add_outlined, 'إرسال إشعار تجريبي', 'يرسل آخر خبر كإشعار الآن', () async {
            final messenger = ScaffoldMessenger.of(context);
            final news = repo.all;
            if (news.isEmpty) {
              messenger.showSnackBar(const SnackBar(content: Text('لا توجد أخبار بعد، حدّث الأخبار أولاً')));
              return;
            }
            if (context.mounted) showNewsBanner(context, news.first);
            final ok = await NewsAlerts.instance.sendTest(news.first);
            messenger.showSnackBar(SnackBar(
              duration: const Duration(seconds: 10),
              content: Text(ok
                  ? 'تم الإرسال. إذا ما طلع الإشعار فوق الشاشة، اضغط "تفعيل" وشغّل الظهور على الشاشة'
                  : 'الإشعارات مقفلة للتطبيق، اضغط "تفعيل" وشغّلها'),
              action: SnackBarAction(label: 'تفعيل', onPressed: NewsAlerts.instance.openSettings),
            ));
          }),
          _Tile(Icons.open_in_new, 'إظهار الإشعارات فوق الشاشة',
              'افتح إعدادات الإشعار وشغّل "الظهور على الشاشة" والصوت', NewsAlerts.instance.openSettings),
          const Divider(height: 1),
          _Tile(Icons.refresh, 'تحديث الأخبار الآن', repo.lastUpdated == null ? '' : 'آخر تحديث ${timeAgo(repo.lastUpdated!)}',
              repo.refresh),
          const Divider(height: 1),
          _Tile(Icons.privacy_tip_outlined, 'سياسة الخصوصية', 'كيف نتعامل مع بياناتك والإعلانات', () => push(const PrivacyPage())),
          const Divider(height: 1),
          _Tile(Icons.info_outline, 'حول التطبيق', 'الإصدار 2.0.2', () {
            showAboutDialog(
              context: context,
              applicationName: 'غزة الآن',
              applicationVersion: '1.7.3',
              applicationIcon: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.asset('assets/images/logo.png', width: 44, height: 44),
              ),
              children: const [
                Text('تطبيق عربي يجمع أخبار غزة وفلسطين من مؤسسات إعلامية موثوقة، مع قناة مباشرة للمراسلين.'),
              ],
            );
          }),
        ]),
      ),
      const SizedBox(height: 14),
      const InfoNote(
        text: 'الأخبار تأتي مباشرة من الموجزات الرسمية للمصادر مع رابط الخبر الأصلي. تحقق دائماً من المعلومات العاجلة قبل مشاركتها.',
      ),
    ]);
  }
}

class _Stat extends StatelessWidget {
  final String value, label;
  const _Stat({required this.value, required this.label});
  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(children: [
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ]),
      );
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;
  const _Tile(this.icon, this.title, this.subtitle, this.onTap);
  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(icon, color: teal),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: subtitle.isEmpty ? null : Text(subtitle, style: const TextStyle(fontSize: 12)),
        trailing: const Icon(Icons.chevron_left),
        onTap: onTap,
      );
}
