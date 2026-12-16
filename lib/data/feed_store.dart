import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

/// Message types (they live INSIDE the encryption — the relay never sees them).
class FeedType {
  static const update = 'update';
  static const question = 'question';
  static const blocked = 'blocked';
  static const done = 'done';
  static const allTrades = 'all'; // All Staff Update — needs "Got it"
  static const crewCall = 'crewcall'; // send people to another job
  static const gotIt = 'gotit'; // ack of an All Staff Update
  static const reply = 'reply'; // On my way / Can't make it / Back on job
  static const delete = 'del'; // move a post to the trash (everyone)
  static const restore = 'undel'; // bring a post back from the trash
  static const close = 'close'; // mark a Team Call done
  static const reopen = 'reopen'; // undo "done" on a Team Call
  static const cleanup = 'cleanup'; // 🧹 clean-up needed (area + role)
  static const cleaned = 'cleaned'; // ✓ that clean-up is done
  static const report = 'report'; // ⚑ flag a post to the people running the job
  static const answer = 'answer'; // one-tap answer to a question asked to a role
  static const cardEdit = 'cardedit'; // heads-up: a lead fixed someone's card
  static const order = 'order'; // a Schedule Change / Task added or changed
  static const onSite = 'onsite'; // "I'm on the job" / "I'm off the job" check-in

  /// Housekeeping messages that never get their own alert.
  static const silent = {gotIt, delete, restore, close, reopen, order, onSite};

  static const posts = {
    update, question, blocked, done, allTrades, crewCall, cleanup,
  };
}

/// One message on a job, after it was unlocked on this phone.
class FeedItem {
  final int seq;
  final String senderId;
  final int at; // seconds
  final Map<String, dynamic> d; // the unlocked message

  const FeedItem({
    required this.seq,
    required this.senderId,
    required this.at,
    required this.d,
  });

  String get type => (d['t'] ?? FeedType.update) as String;
  String get text => (d['text'] ?? '') as String;
  int? get ref => (d['ref'] as num?)?.toInt();
  DateTime get time => DateTime.fromMillisecondsSinceEpoch(at * 1000);

  Map<String, dynamic> toJson() =>
      {'seq': seq, 'senderId': senderId, 'at': at, 'd': d};

  factory FeedItem.fromJson(Map<String, dynamic> j) => FeedItem(
        seq: (j['seq'] as num).toInt(),
        senderId: (j['senderId'] ?? '') as String,
        at: ((j['at'] ?? 0) as num).toInt(),
        d: (j['d'] as Map).cast<String, dynamic>(),
      );
}

class FeedState {
  int lastSeq; // newest message pulled from the relay
  int seenSeq; // newest message the user has looked at
  final List<FeedItem> items;
  final Set<int> purged; // posts this phone emptied from its trash
  final Set<String> muted; // people whose posts this phone hides

  FeedState({
    this.lastSeq = 0,
    this.seenSeq = 0,
    List<FeedItem>? items,
    Set<int>? purged,
    Set<String>? muted,
  })  : items = items ?? [],
        purged = purged ?? {},
        muted = muted ?? {};

  Map<String, dynamic> toJson() => {
        'lastSeq': lastSeq,
        'seenSeq': seenSeq,
        'items': [for (final i in items) i.toJson()],
        'purged': purged.toList(),
        'muted': muted.toList(),
      };

  factory FeedState.fromJson(Map<String, dynamic> j) => FeedState(
        lastSeq: ((j['lastSeq'] ?? 0) as num).toInt(),
        seenSeq: ((j['seenSeq'] ?? 0) as num).toInt(),
        items: [
          for (final e in (j['items'] ?? []) as List)
            FeedItem.fromJson(e as Map<String, dynamic>)
        ],
        purged: {
          for (final e in (j['purged'] ?? []) as List) (e as num).toInt()
        },
        muted: {for (final e in (j['muted'] ?? []) as List) e as String},
      );
}

/// Each job's messages, kept only on this phone (the relay deletes them once
/// everyone has them).
class FeedStore {
  static Future<File> _file(String jobId) async {
    final docs = await getApplicationDocumentsDirectory();
    final d = Directory('${docs.path}/feed');
    if (!await d.exists()) await d.create(recursive: true);
    return File('${d.path}/$jobId.json');
  }

  static Future<FeedState> load(String jobId) async {
    try {
      final f = await _file(jobId);
      if (!await f.exists()) return FeedState();
      return FeedState.fromJson(
          jsonDecode(await f.readAsString()) as Map<String, dynamic>);
    } catch (_) {
      return FeedState();
    }
  }

  static Future<void> save(String jobId, FeedState s) async {
    final f = await _file(jobId);
    await f.writeAsString(jsonEncode(s.toJson()));
  }

  static Future<void> delete(String jobId) async {
    final f = await _file(jobId);
    if (await f.exists()) await f.delete();
  }
}
