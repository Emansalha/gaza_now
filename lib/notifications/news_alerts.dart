import 'dart:convert';
import 'dart:ui' show DartPluginRegistrant;

import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../news/news_models.dart';
import '../news/news_repository.dart';

/// Runs in the background (about every 15 minutes, when Android allows it):
/// downloads the latest news and posts a notification for every new story.
@pragma('vm:entry-point')
void newsAlertsDispatcher() {
  Workmanager().executeTask((task, input) async {
    try {
      DartPluginRegistrant.ensureInitialized();
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      if (!(prefs.getBool(NewsAlerts.kOn) ?? true)) return true;
      final repo = NewsRepository(prefs);
      await repo.refresh();
      await NewsAlerts.instance.notifyNew(prefs, repo.all, post: true);
    } catch (e, s) {
      debugPrint('GazaNow ALERTS: background check failed: $e\n$s');
    }
    return true;
  });
}

/// Notifications for stories that just arrived.
///
/// - In the background: a system notification per new story (newest 3, grouped).
/// - While the app is open too, so every new story rings once.
/// - Tapping a notification opens that story.
class NewsAlerts {
  NewsAlerts._();
  static final instance = NewsAlerts._();

  /// Turned off in widget tests.
  static bool enabled = true;

  /// In-app pop-ups (off in most widget tests so they don't cover buttons).
  static bool banners = true;

  static const kOn = 'alerts_on_v1';
  static const kGazaOnly = 'alerts_gaza_only_v1';
  static const kSeen = 'alerts_seen_v1';
  static const kAsked = 'alerts_permission_asked_v1';
  static const _task = 'gaza-now-news-check';
  // Android fixes a channel's sound when it is created, so the tone needs its own channel.
  static const _channelId = 'gaza_news_alert';
  static const _oldChannelId = 'gaza_news';
  static const _group = 'ps.gazanow.app.NEWS';

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _pluginReady = false;
  SharedPreferences? _prefs;

  /// Settings shown in "More".
  final on = ValueNotifier<bool>(true);
  final gazaOnly = ValueNotifier<bool>(true);

  /// A story the reader tapped in a notification, waiting to be opened.
  final tapped = ValueNotifier<Article?>(null);

  bool get supported => enabled && !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> _initPlugin() async {
    if (_pluginReady) return;
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_news')),
      onDidReceiveNotificationResponse: (r) => _openPayload(r.payload),
    );
    _pluginReady = true;
    // Create the channel up front so its settings page exists.
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(const AndroidNotificationChannel(
        _channelId,
        'الأخبار الجديدة',
        description: 'إشعار بنغمة قصيرة عند وصول خبر جديد',
        importance: Importance.max,
        sound: RawResourceAndroidNotificationSound('news_alert'),
        enableLights: true,
        ledColor: Color(0xFFD32F2F),
      ));
      await android?.deleteNotificationChannel(channelId: _oldChannelId);
    } catch (_) {}
  }

  /// Opens Android's settings for the news channel, where "pop on screen" /
  /// "floating notifications" and the sound can be switched on.
  Future<void> openSettings() async {
    if (!supported) return;
    await _initPlugin();
    try {
      await const AndroidIntent(
        action: 'android.settings.CHANNEL_NOTIFICATION_SETTINGS',
        arguments: {
          'android.provider.extra.APP_PACKAGE': 'ps.gazanow.app',
          'android.provider.extra.CHANNEL_ID': _channelId,
        },
        flags: [Flag.FLAG_ACTIVITY_NEW_TASK],
      ).launch();
    } catch (_) {
      try {
        await const AndroidIntent(
          action: 'android.settings.APP_NOTIFICATION_SETTINGS',
          arguments: {'android.provider.extra.APP_PACKAGE': 'ps.gazanow.app'},
          flags: [Flag.FLAG_ACTIVITY_NEW_TASK],
        ).launch();
      } catch (_) {}
    }
  }

  /// Called once at start-up (after runApp).
  Future<void> init(SharedPreferences prefs) async {
    _prefs = prefs;
    on.value = prefs.getBool(kOn) ?? true;
    gazaOnly.value = prefs.getBool(kGazaOnly) ?? true;
    if (!supported) return;
    try {
      await _initPlugin();
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) _openPayload(launch!.notificationResponse?.payload);
      await Workmanager().initialize(newsAlertsDispatcher);
      if (on.value) await _schedule();
    } catch (e) {
      debugPrint('GazaNow ALERTS: init failed: $e');
    }
  }

  /// Asks Android 13+ for permission to show notifications (once).
  Future<void> askPermissionOnce() async {
    final prefs = _prefs;
    if (!supported || prefs == null || !on.value || (prefs.getBool(kAsked) ?? false)) return;
    prefs.setBool(kAsked, true);
    await _requestPermission();
  }

  Future<void> _requestPermission() async {
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    } catch (_) {}
  }

  Future<void> setOn(bool v) async {
    on.value = v;
    _prefs?.setBool(kOn, v);
    if (!supported) return;
    try {
      if (v) {
        await _requestPermission();
        await _schedule();
      } else {
        await Workmanager().cancelByUniqueName(_task);
      }
    } catch (_) {}
  }

  /// Sends [a] as a notification right now (button in "More").
  /// Returns false when notifications are blocked for the app.
  Future<bool> sendTest(Article a) async {
    if (!supported) return false;
    await _initPlugin();
    await _requestPermission();
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (!(await android?.areNotificationsEnabled() ?? true)) return false;
    await _post([a]);
    return true;
  }

  void setGazaOnly(bool v) {
    gazaOnly.value = v;
    _prefs?.setBool(kGazaOnly, v);
  }

  Future<void> _schedule() => Workmanager().registerPeriodicTask(
        _task,
        'newsCheck',
        frequency: const Duration(minutes: 15),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      );

  /// Finds stories not seen before. Posts system notifications when [post] is
  /// true (background); always returns the new stories, newest first.
  Future<List<Article>> notifyNew(SharedPreferences prefs, List<Article> items, {bool post = false, bool quiet = false}) async {
    if (items.isEmpty) return const [];
    final seenList = prefs.getStringList(kSeen);
    final sorted = [...items]..sort((a, b) => b.published.compareTo(a.published));
    final now = DateTime.now();
    if (seenList == null) {
      // First run: the rest counts as seen, but the latest story is announced
      // right away so the reader sees alerts work without pressing anything.
      await prefs.setStringList(kSeen, sorted.take(600).map((a) => a.link).toList());
      final first = sorted.where((a) => now.difference(a.published) < const Duration(hours: 6)).take(1).toList();
      if (first.isEmpty || !(prefs.getBool(kOn) ?? true)) return const [];
      if (post && supported) await _safePost(first, quiet: quiet);
      return first;
    }
    final seen = seenList.toSet();
    final fresh = sorted
        .where((a) => !seen.contains(a.link) && now.difference(a.published) < const Duration(hours: 6))
        .toList();
    final allNew = sorted.where((a) => !seen.contains(a.link)).map((a) => a.link);
    await prefs.setStringList(kSeen, [...allNew, ...seenList].take(600).toList());

    final onSetting = prefs.getBool(kOn) ?? true;
    final gaza = prefs.getBool(kGazaOnly) ?? true;
    final wanted = gaza ? fresh.where((a) => a.isGaza).toList() : fresh;
    if (wanted.isEmpty || !onSetting) return wanted;
    if (post && supported) await _safePost(wanted, quiet: quiet);
    return wanted;
  }

  AndroidNotificationDetails _details({
    String? title,
    StyleInformation? style,
    bool summary = false,
    bool quiet = false,
    DateTime? when,
  }) =>
      AndroidNotificationDetails(
        _channelId,
        'الأخبار الجديدة',
        channelDescription: 'إشعار بنغمة قصيرة عند وصول خبر جديد',
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        sound: const RawResourceAndroidNotificationSound('news_alert'),
        enableVibration: true,
        enableLights: true,
        ledColor: const Color(0xFFD32F2F),
        ledOnMs: 600,
        ledOffMs: 1800,
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.message,
        ticker: title,
        color: const Color(0xFFD32F2F),
        groupKey: _group,
        setAsGroupSummary: summary,
        // The group summary stays silent so a batch rings once.
        groupAlertBehavior: GroupAlertBehavior.children,
        // While the app is open its own banner rings; the shade copy stays quiet.
        silent: quiet,
        when: when?.millisecondsSinceEpoch,
        showWhen: true,
        styleInformation: style,
      );

  /// Posts stories already found by [notifyNew].
  Future<void> postNow(List<Article> stories, {bool quiet = false}) async {
    if (supported && stories.isNotEmpty) await _safePost(stories, quiet: quiet);
  }

  /// Posting must never stop the in-app pop-up or the background check.
  Future<void> _safePost(List<Article> stories, {bool quiet = false}) async {
    try {
      await _post(stories, quiet: quiet);
    } catch (e) {
      debugPrint('GazaNow ALERTS: could not post notification: $e');
    }
  }

  Future<void> _post(List<Article> stories, {bool quiet = false}) async {
    await _initPlugin();
    final top = stories.take(3).toList();
    for (final a in top.reversed) {
      final red = a.isBreaking || a.isGaza;
      await _plugin.show(
        id: a.link.hashCode & 0x7fffffff,
        title: '${red ? '🔴 ' : ''}${a.sourceName}',
        body: a.title,
        notificationDetails: NotificationDetails(
          android: _details(
            quiet: quiet,
            title: a.title,
            when: a.published,
            style: BigTextStyleInformation(a.title, contentTitle: a.sourceName),
          ),
        ),
        payload: jsonEncode(a.toJson()),
      );
    }
    if (stories.length > 1) {
      await _plugin.show(
        id: 7,
        title: 'غزة الآن',
        body: '${stories.length} أخبار جديدة',
        notificationDetails: NotificationDetails(
          android: _details(
            quiet: quiet,
            summary: true,
            style: InboxStyleInformation(
              top.map((a) => a.title).toList(),
              summaryText: '${stories.length} أخبار جديدة',
            ),
          ),
        ),
      );
    }
  }

  void _openPayload(String? payload) {
    if (payload == null || payload.isEmpty) return;
    try {
      tapped.value = Article.fromJson((jsonDecode(payload) as Map).cast<String, dynamic>());
    } catch (_) {}
  }
}
