import 'dart:math';
import 'contacts.dart';
import 'feed_store.dart';
import 'roles.dart';

/// One Schedule Change or Task on a job. Locked end-to-end like the rest
/// of the job details: it travels inside the job's shared copy and, when
/// someone adds or changes one, inside a locked feed message.
class JobOrder {
  static const changeOrder = 'co';
  static const workOrder = 'wo';
  static const statuses = ['open', 'approved', 'done', 'void'];

  final String id; // random, made on the phone that added it
  final String kind; // co | wo
  final String number; // as written on the paperwork: "CO-012", "4471"
  final String title; // what it's for
  final String status; // open | approved | done | void
  final int date; // ms since epoch, the date on the order (0 = none)
  final String by; // memberId of whoever added it
  final String byName;
  final int at; // ms since epoch of the last change (newest wins)
  final String editedBy; // memberId of whoever changed it last
  final bool deleted; // kept so every phone learns it was removed

  const JobOrder({
    required this.id,
    required this.kind,
    required this.number,
    required this.title,
    required this.status,
    required this.date,
    required this.by,
    required this.byName,
    required this.at,
    this.editedBy = '',
    this.deleted = false,
  });

  bool get isChange => kind == changeOrder;
  String get kindLabel => isChange ? 'Schedule Change' : 'Task';
  String get statusLabel => statusName(status);
  DateTime? get dateTime =>
      date > 0 ? DateTime.fromMillisecondsSinceEpoch(date) : null;

  static String statusName(String s) => switch (s) {
        'approved' => 'Approved',
        'done' => 'Done',
        'void' => 'Void',
        _ => 'Open',
      };

  static String newId() {
    final r = Random.secure();
    const abc = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return 'o_${List.generate(16, (_) => abc[r.nextInt(abc.length)]).join()}';
  }

  JobOrder copyWith({
    String? kind,
    String? number,
    String? title,
    String? status,
    int? date,
    String? by,
    String? byName,
    int? at,
    String? editedBy,
    bool? deleted,
  }) =>
      JobOrder(
        id: id,
        kind: kind ?? this.kind,
        number: number ?? this.number,
        title: title ?? this.title,
        status: status ?? this.status,
        date: date ?? this.date,
        by: by ?? this.by,
        byName: byName ?? this.byName,
        at: at ?? this.at,
        editedBy: editedBy ?? this.editedBy,
        deleted: deleted ?? this.deleted,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'k': kind,
        'n': number,
        'title': title,
        's': status,
        'date': date,
        'by': by,
        'byName': byName,
        'at': at,
        if (editedBy.isNotEmpty) 'eb': editedBy,
        if (deleted) 'del': true,
      };

  /// Null if the data is missing or bent out of shape.
  static JobOrder? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, dynamic>();
    final id = j['id'];
    final kind = j['k'];
    final number = j['n'];
    if (id is! String || id.isEmpty || id.length > 40) return null;
    if (kind != changeOrder && kind != workOrder) return null;
    if (number is! String || number.trim().isEmpty || number.length > 40) {
      return null;
    }
    String s(String k, int max) {
      final v = j[k];
      return v is String ? (v.length > max ? v.substring(0, max) : v) : '';
    }

    int n(String k) {
      final v = j[k];
      return v is num ? v.toInt() : 0;
    }

    final status = s('s', 12);
    return JobOrder(
      id: id,
      kind: kind as String,
      number: number.trim(),
      title: s('title', 500),
      status: statuses.contains(status) ? status : 'open',
      date: n('date'),
      by: s('by', 64),
      byName: s('byName', 80),
      at: n('at'),
      editedBy: s('eb', 64),
      deleted: j['del'] == true,
    );
  }
}

/// The rules for Schedule Changes and Tasks. Every phone checks them, so
/// a message from someone who isn't allowed is ignored everywhere.
class OrderBook {
  /// Add: the Administrator, Directors, Department Heads and Team Leads.
  /// Team Members and Trainees can see the list but not add or change it.
  /// A Team Lead is anyone whose title says Team Lead (their lead can fix a title).
  static bool canAdd(String role, String title) {
    if (isBossRole(role)) return true;
    final t = title.toLowerCase();
    return t.contains('team lead') && !t.contains('trainee');
  }

  /// Change or remove: the Administrator, Directors and Department Heads can fix
  /// any of them; a Team Lead can fix the ones they added.
  static bool canEdit(String memberId, String role, String title, JobOrder o) {
    if (isBossRole(role)) return true;
    return o.by == memberId && canAdd(role, title);
  }

  /// Both lists together; for the same order the newest change wins.
  static List<JobOrder> merge(List<JobOrder> a, List<JobOrder> b) {
    final m = <String, JobOrder>{for (final o in a) o.id: o};
    for (final o in b) {
      final prev = m[o.id];
      if (prev == null || o.at > prev.at) m[o.id] = o;
    }
    return m.values.toList();
  }

  /// Every order on the job: the shared job copy, plus the adds and changes
  /// sent in the feed that haven't been folded into it yet.
  /// [people] is everyone on the job by memberId (role + title).
  static List<JobOrder> build(
    List<JobOrder> shared,
    List<FeedItem> items,
    Map<String, CrewContact> people,
  ) {
    final m = <String, JobOrder>{for (final o in shared) o.id: o};
    for (final i in items) {
      if (i.type != FeedType.order) continue;
      final o = JobOrder.fromJson(i.d['o']);
      if (o == null) continue;
      final who = people[i.senderId];
      final prev = m[o.id];
      if (prev == null) {
        // New: added in their own name, by someone who may add.
        if (o.by != i.senderId) continue;
        if (who != null && !canAdd(who.role, who.title)) continue;
        m[o.id] = o.copyWith(editedBy: i.senderId);
      } else {
        if (o.at <= prev.at) continue;
        final ok = who == null
            ? prev.by == i.senderId
            : canEdit(i.senderId, who.role, who.title, prev);
        if (!ok) continue;
        // Whoever added it stays on it.
        m[o.id] = o.copyWith(
            by: prev.by, byName: prev.byName, editedBy: i.senderId);
      }
    }
    return m.values.toList();
  }

  /// What the list shows: not removed, newest date first.
  static List<JobOrder> visible(List<JobOrder> all, {String? kind}) {
    final out = [
      for (final o in all)
        if (!o.deleted && (kind == null || o.kind == kind)) o
    ];
    out.sort((a, b) {
      final d = (b.date == 0 ? b.at : b.date).compareTo(a.date == 0 ? a.at : a.date);
      return d != 0 ? d : b.at.compareTo(a.at);
    });
    return out;
  }

  /// True when two lists hold the same orders at the same versions.
  static bool same(List<JobOrder> a, List<JobOrder> b) {
    if (a.length != b.length) return false;
    final m = {for (final o in a) o.id: o.at};
    for (final o in b) {
      if (m[o.id] != o.at) return false;
    }
    return true;
  }
}
