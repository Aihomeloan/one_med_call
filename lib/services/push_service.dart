import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../core/key_store.dart';
import '../core/relay_client.dart';
import '../firebase_options.dart';

/// When alerts should be loud.
class WorkHours {
  final int start; // minutes after midnight
  final int end;
  final int days; // bit 0 = Sunday ... bit 6 = Saturday
  final String mode; // hours | always | quiet
  final bool cleanup; // get the job's 🧹 clean-up calls

  const WorkHours({
    this.start = 6 * 60,
    this.end = 16 * 60 + 30,
    this.days = 62, // Mon–Fri
    this.mode = 'hours',
    this.cleanup = true,
  });

  bool hasDay(int d) => (days >> d) & 1 == 1;

  WorkHours copyWith(
          {int? start, int? end, int? days, String? mode, bool? cleanup}) =>
      WorkHours(
        start: start ?? this.start,
        end: end ?? this.end,
        days: days ?? this.days,
        mode: mode ?? this.mode,
        cleanup: cleanup ?? this.cleanup,
      );

  Map<String, dynamic> toJson() => {
        'start': start,
        'end': end,
        'days': days,
        'mode': mode,
        'cleanup': cleanup,
      };

  factory WorkHours.fromJson(Map<String, dynamic> j) => WorkHours(
        start: (j['start'] ?? 360) as int,
        end: (j['end'] ?? 990) as int,
        days: (j['days'] ?? 62) as int,
        mode: (j['mode'] ?? 'hours') as String,
        cleanup: (j['cleanup'] ?? true) as bool,
      );
}

/// Push alerts. The relay only ever sends a plain "Job update" / "Team Call"
/// line — the real message stays locked until the app opens it.
class PushService {
  static const _s = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );
  static const _hoursKey = 'crew_work_hours';
  static const _askedKey = 'crew_push_asked';

  /// Used to open a job's feed when an alert is tapped.
  static final navigatorKey = GlobalKey<NavigatorState>();

  /// Fires a jobId whenever an alert arrives while the app is open, so an
  /// open feed refreshes right away.
  static final pings = StreamController<String>.broadcast();

  static bool _ready = false;
  static String? _pendingJobId;
  static void Function(String jobId)? onOpenJob;

  static Future<void> init() async {
    try {
      await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform);
    } catch (_) {
      return; // alerts simply stay off if Firebase isn't set up
    }
    _ready = true;
    final m = FirebaseMessaging.instance;
    await m.setForegroundNotificationPresentationOptions(
        alert: true, badge: true, sound: true);
    // The relay sends through FCM using device tokens. The newer
    // register()/onRegistered API hands back an installation ID instead,
    // which the relay can't send to yet, so we stay on tokens for now.
    // ignore: deprecated_member_use
    m.onTokenRefresh.listen((t) => registerAll(token: t));
    FirebaseMessaging.onMessage.listen((msg) {
      final id = msg.data['jobId'];
      if (id is String) pings.add(id);
    });
    FirebaseMessaging.onMessageOpenedApp.listen((msg) {
      final id = msg.data['jobId'];
      if (id is String) _open(id);
    });
    final first = await m.getInitialMessage();
    final id = first?.data['jobId'];
    if (id is String) _pendingJobId = id;
  }

  static void _open(String jobId) {
    final cb = onOpenJob;
    if (cb != null) {
      cb(jobId);
    } else {
      _pendingJobId = jobId;
    }
  }

  /// A job to open because the app was started by tapping an alert.
  static String? takePending() {
    final id = _pendingJobId;
    _pendingJobId = null;
    return id;
  }

  static Future<bool> askedBefore() async =>
      (await _s.read(key: _askedKey)) == '1';

  /// Shows the system "Allow notifications?" prompt.
  static Future<bool> requestPermission() async {
    await _s.write(key: _askedKey, value: '1');
    if (!_ready) return false;
    final r = await FirebaseMessaging.instance.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    final ok = r.authorizationStatus == AuthorizationStatus.authorized ||
        r.authorizationStatus == AuthorizationStatus.provisional;
    if (ok) await registerAll();
    return ok;
  }

  static Future<bool> isAllowed() async {
    if (!_ready) return false;
    final r = await FirebaseMessaging.instance.getNotificationSettings();
    return r.authorizationStatus == AuthorizationStatus.authorized ||
        r.authorizationStatus == AuthorizationStatus.provisional;
  }

  static Future<WorkHours> loadHours() async {
    final raw = await _s.read(key: _hoursKey);
    if (raw == null) return const WorkHours();
    try {
      return WorkHours.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const WorkHours();
    }
  }

  static Future<void> saveHours(WorkHours h) async {
    await _s.write(key: _hoursKey, value: jsonEncode(h.toJson()));
    await registerAll();
  }

  static Future<String?> _token() async {
    if (!_ready) return null;
    final m = FirebaseMessaging.instance;
    try {
      if (Platform.isIOS) {
        // iPhone needs Apple's token first; it can take a moment.
        for (var i = 0; i < 5; i++) {
          if (await m.getAPNSToken() != null) break;
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      }
      // ignore: deprecated_member_use
      return await m.getToken();
    } catch (_) {
      return null;
    }
  }

  /// Tell the relay where to send alerts for every job on this phone.
  /// Call on app start, after joining/creating a job, and after changing
  /// work hours (it also keeps the time zone right through daylight saving).
  static Future<void> registerAll({String? token}) async {
    if (!_ready || !await isAllowed()) return;
    final t = token ?? await _token();
    if (t == null) return;
    final h = await loadHours();
    final body = {
      'token': t,
      'platform': Platform.isIOS ? 'ios' : 'android',
      'start': h.start,
      'end': h.end,
      'days': h.days,
      'mode': h.mode,
      'cleanup': h.cleanup,
      'offset': DateTime.now().timeZoneOffset.inMinutes,
    };
    for (final id in await KeyStore.jobIds()) {
      try {
        final c = await KeyStore.load(id);
        if (c != null) await RelayClient(c.token).post('/push/register', body);
      } catch (_) {}
    }
  }

  /// Sends a test alert to this phone. Returns null if OK, or an error code.
  static Future<String?> sendTest() async {
    if (!_ready) return 'push_not_set_up';
    if (!await isAllowed()) return 'not_allowed';
    await registerAll();
    final ids = await KeyStore.jobIds();
    if (ids.isEmpty) return 'no_jobs';
    final c = await KeyStore.load(ids.first);
    if (c == null) return 'no_jobs';
    try {
      await RelayClient(c.token).post('/push/test', {});
      return null;
    } on RelayException catch (e) {
      return e.code;
    } catch (_) {
      return 'offline';
    }
  }
}
