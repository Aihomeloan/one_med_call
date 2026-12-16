import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'contacts.dart';
import 'feed_store.dart';
import 'job_orders.dart';
import 'roles.dart';

/// A phase of a bigger job (Phase 1, Phase 2…), worked in order.
class JobPhase {
  final String id;
  final String name; // "Phase 1", "Phase 2"
  final DateTime? start;
  final DateTime? finish;
  final List<String> areas; // in task
  final List<String> trades; // roles working this phase (empty = all)

  const JobPhase({
    required this.id,
    required this.name,
    this.start,
    this.finish,
    this.areas = const [],
    this.trades = const [],
  });

  static String newId() =>
      'p_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  /// done | now | next
  String status([DateTime? at]) {
    final today = _day(at ?? DateTime.now());
    if (finish != null && _day(finish!).isBefore(today)) return 'done';
    if (start != null && !_day(start!).isAfter(today)) return 'now';
    return 'next';
  }

  int? get daysLeft {
    if (finish == null) return null;
    final now = DateTime.now();
    return _day(finish!).difference(_day(now)).inDays;
  }

  JobPhase copyWith({
    String? name,
    DateTime? start,
    DateTime? finish,
    bool clearStart = false,
    bool clearFinish = false,
    List<String>? areas,
    List<String>? trades,
  }) =>
      JobPhase(
        id: id,
        name: name ?? this.name,
        start: clearStart ? null : (start ?? this.start),
        finish: clearFinish ? null : (finish ?? this.finish),
        areas: areas ?? this.areas,
        trades: trades ?? this.trades,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'start': start?.toIso8601String(),
        'finish': finish?.toIso8601String(),
        'areas': areas,
        'trades': trades,
      };

  factory JobPhase.fromJson(Map<String, dynamic> j) => JobPhase(
        id: (j['id'] ?? newId()) as String,
        name: (j['name'] ?? 'Phase') as String,
        start: j['start'] == null ? null : DateTime.parse(j['start'] as String),
        finish: j['finish'] == null ? null : DateTime.parse(j['finish'] as String),
        areas: ((j['areas'] ?? []) as List).cast<String>(),
        trades: ((j['trades'] ?? []) as List).cast<String>(),
      );
}

/// One job as this phone knows it. Lives only on this phone (the relay only
/// ever holds a locked copy).
class JobInfo {
  final String jobId;
  final String name;
  final String address;
  final DateTime? moveIn;
  final DateTime? startDate; // when work starts on site (optional)
  final List<JobPhase> phases; // Phase 1, Phase 2… in task (optional)
  final int seatLimit;
  final List<String> trades; // only the roles checked for this job
  final List<String> areas; // in task
  final List<CrewContact> contacts; // hand-added (inspector, owner's rep...)
  final List<CrewContact> cardEdits; // Administrator/GF fixes to app users' cards
  /// Roles the Administrator took off the job on purpose. A role someone types in
  /// when they join is added to the job for everyone, unless it's in here.
  final List<String> dismissedTrades;
  /// Schedule Changes and Tasks (removed ones stay, marked deleted).
  final List<JobOrder> orders;
  final String myRole; // gc | super | gf | sub
  final DateTime createdAt;
  final DateTime? updatedAt; // last change to the shared job details

  const JobInfo({
    required this.jobId,
    required this.name,
    required this.address,
    required this.moveIn,
    required this.seatLimit,
    required this.trades,
    required this.areas,
    required this.myRole,
    required this.createdAt,
    this.contacts = const [],
    this.cardEdits = const [],
    this.dismissedTrades = const [],
    this.orders = const [],
    this.startDate,
    this.phases = const [],
    this.updatedAt,
  });

  bool get isBoss => isBossRole(myRole);
  bool get isTop => isTopRole(myRole);

  /// The phase being worked now, or the next one up.
  JobPhase? get currentPhase {
    for (final p in phases) {
      if (p.status() == 'now') return p;
    }
    for (final p in phases) {
      if (p.status() == 'next') return p;
    }
    return null;
  }
  DateTime get changedAt => updatedAt ?? createdAt;

  /// Marks a job whose details haven't arrived from the Administrator yet.
  static final placeholderStamp = DateTime.fromMillisecondsSinceEpoch(0);
  bool get isPlaceholder =>
      updatedAt != null && updatedAt!.millisecondsSinceEpoch == 0;

  int? get daysToMoveIn {
    if (moveIn == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(moveIn!.year, moveIn!.month, moveIn!.day);
    return day.difference(today).inDays;
  }

  JobInfo copyWith({
    String? name,
    String? address,
    DateTime? moveIn,
    DateTime? startDate,
    bool clearMoveIn = false,
    bool clearStart = false,
    int? seatLimit,
    List<String>? trades,
    List<String>? areas,
    List<JobPhase>? phases,
    List<CrewContact>? contacts,
    List<CrewContact>? cardEdits,
    List<String>? dismissedTrades,
    List<JobOrder>? orders,
    String? myRole,
    DateTime? updatedAt,
  }) =>
      JobInfo(
        jobId: jobId,
        name: name ?? this.name,
        address: address ?? this.address,
        moveIn: clearMoveIn ? null : (moveIn ?? this.moveIn),
        startDate: clearStart ? null : (startDate ?? this.startDate),
        seatLimit: seatLimit ?? this.seatLimit,
        trades: trades ?? this.trades,
        areas: areas ?? this.areas,
        phases: phases ?? this.phases,
        contacts: contacts ?? this.contacts,
        cardEdits: cardEdits ?? this.cardEdits,
        dismissedTrades: dismissedTrades ?? this.dismissedTrades,
        orders: orders ?? this.orders,
        myRole: myRole ?? this.myRole,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'jobId': jobId,
        'name': name,
        'address': address,
        'moveIn': moveIn?.toIso8601String(),
        'startDate': startDate?.toIso8601String(),
        'phases': [for (final p in phases) p.toJson()],
        'seatLimit': seatLimit,
        'trades': trades,
        'areas': areas,
        'contacts': [for (final c in contacts) c.toJson()],
        'cardEdits': [for (final c in cardEdits) c.toJson()],
        if (dismissedTrades.isNotEmpty) 'dismissedTrades': dismissedTrades,
        if (orders.isNotEmpty) 'orders': [for (final o in orders) o.toJson()],
        'myRole': myRole,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt?.toIso8601String(),
      };

  /// The part every team member gets (no phone-specific fields).
  Map<String, dynamic> toSnapshotJson() => {
        'v': 1,
        'name': name,
        'address': address,
        'moveIn': moveIn?.toIso8601String(),
        'startDate': startDate?.toIso8601String(),
        'phases': [for (final p in phases) p.toJson()],
        'seatLimit': seatLimit,
        'trades': trades,
        'areas': areas,
        'contacts': [for (final c in contacts) c.toJson()],
        'cardEdits': [for (final c in cardEdits) c.toJson()],
        if (dismissedTrades.isNotEmpty) 'dismissedTrades': dismissedTrades,
        if (orders.isNotEmpty) 'orders': [for (final o in orders) o.toJson()],
        'updatedAt': changedAt.toIso8601String(),
      };

  /// Builds (or refreshes) this phone's copy from the team's shared snapshot.
  factory JobInfo.fromSnapshot(
    Map<String, dynamic> s, {
    required String jobId,
    required String myRole,
    required DateTime createdAt,
  }) =>
      JobInfo(
        jobId: jobId,
        name: (s['name'] ?? 'Job') as String,
        address: (s['address'] ?? '') as String,
        moveIn: s['moveIn'] == null ? null : DateTime.parse(s['moveIn'] as String),
        startDate: s['startDate'] == null
            ? null
            : DateTime.parse(s['startDate'] as String),
        phases: [
          for (final p in (s['phases'] ?? []) as List)
            JobPhase.fromJson(p as Map<String, dynamic>)
        ],
        seatLimit: (s['seatLimit'] ?? 0) as int,
        trades: ((s['trades'] ?? []) as List).cast<String>(),
        areas: ((s['areas'] ?? []) as List).cast<String>(),
        contacts: [
          for (final c in (s['contacts'] ?? []) as List)
            CrewContact.fromJson(c as Map<String, dynamic>)
        ],
        cardEdits: [
          for (final c in (s['cardEdits'] ?? []) as List)
            CrewContact.fromJson(c as Map<String, dynamic>)
        ],
        dismissedTrades: ((s['dismissedTrades'] ?? []) as List).cast<String>(),
        orders: _orders(s['orders']),
        myRole: myRole,
        createdAt: createdAt,
        updatedAt: s['updatedAt'] == null
            ? null
            : DateTime.parse(s['updatedAt'] as String),
      );

  static List<JobOrder> _orders(Object? raw) => [
        if (raw is List)
          for (final e in raw)
            if (JobOrder.fromJson(e) case final o?) o
      ];

  factory JobInfo.fromJson(Map<String, dynamic> j) => JobInfo(
        jobId: j['jobId'] as String,
        name: (j['name'] ?? '') as String,
        address: (j['address'] ?? '') as String,
        moveIn: j['moveIn'] == null ? null : DateTime.parse(j['moveIn'] as String),
        startDate: j['startDate'] == null
            ? null
            : DateTime.parse(j['startDate'] as String),
        phases: [
          for (final p in (j['phases'] ?? []) as List)
            JobPhase.fromJson(p as Map<String, dynamic>)
        ],
        seatLimit: (j['seatLimit'] ?? 0) as int,
        trades: ((j['trades'] ?? []) as List).cast<String>(),
        areas: ((j['areas'] ?? []) as List).cast<String>(),
        contacts: [
          for (final c in (j['contacts'] ?? []) as List)
            CrewContact.fromJson(c as Map<String, dynamic>)
        ],
        cardEdits: [
          for (final c in (j['cardEdits'] ?? []) as List)
            CrewContact.fromJson(c as Map<String, dynamic>)
        ],
        dismissedTrades: ((j['dismissedTrades'] ?? []) as List).cast<String>(),
        orders: _orders(j['orders']),
        myRole: (j['myRole'] ?? 'sub') as String,
        createdAt: DateTime.parse(j['createdAt'] as String),
        updatedAt: j['updatedAt'] == null
            ? null
            : DateTime.parse(j['updatedAt'] as String),
      );
}

class JobStore {
  static Future<Directory> _dir() async {
    final docs = await getApplicationDocumentsDirectory();
    final d = Directory('${docs.path}/jobs');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<void> save(JobInfo job) async {
    final d = await _dir();
    await File('${d.path}/${job.jobId}.json').writeAsString(jsonEncode(job.toJson()));
  }

  static Future<JobInfo?> load(String jobId) async {
    try {
      final d = await _dir();
      final f = File('${d.path}/$jobId.json');
      if (!await f.exists()) return null;
      return JobInfo.fromJson(
          jsonDecode(await f.readAsString()) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static Future<List<JobInfo>> list() async {
    final d = await _dir();
    final jobs = <JobInfo>[];
    await for (final f in d.list()) {
      if (f is File && f.path.endsWith('.json')) {
        try {
          jobs.add(JobInfo.fromJson(
              jsonDecode(await f.readAsString()) as Map<String, dynamic>));
        } catch (_) {}
      }
    }
    jobs.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return jobs;
  }

  static Future<void> delete(String jobId) async {
    final d = await _dir();
    final f = File('${d.path}/$jobId.json');
    if (await f.exists()) await f.delete();
    await ContactCache.delete(jobId);
    await FeedStore.delete(jobId);
  }
}
