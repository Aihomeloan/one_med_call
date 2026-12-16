import 'dart:convert';
import '../core/crew_crypto.dart';
import '../core/key_store.dart';
import '../core/relay_client.dart';
import '../data/feed_store.dart';
import '../data/job_store.dart';
import 'crew_service.dart';

/// A post with everything hanging off it ("Got it"s and replies).
class FeedPost {
  final FeedItem item;
  final Set<String> gotIt; // memberIds who tapped Got it
  final Map<String, FeedItem> replies; // memberId -> their latest reply
  FeedItem? deleted; // the "move to trash" message, if it's in the trash
  FeedItem? closed; // the "mark done" message, if a Team Call is closed
  FeedItem? cleaned; // who marked a 🧹 clean-up done
  final Map<String, FeedItem> reports; // memberId -> their ⚑ report
  final Map<String, FeedItem> answers; // memberId -> their latest answer

  FeedPost(this.item) : gotIt = {}, replies = {}, reports = {}, answers = {};

  bool get inTrash => deleted != null;
  bool get isClosed => closed != null;
}

/// Days a deleted post stays in the trash before it's gone for good.
const kTrashDays = 30;

/// Sends and pulls a job's messages. Every message is locked on the phone
/// with the job key before it goes to the relay.
class FeedService {
  /// Pull new messages from the relay, unlock them, save them on this phone.
  /// Throws RelayException if this phone is off the job.
  static Future<FeedState> sync(JobInfo job) async {
    final st = await FeedStore.load(job.jobId);
    var c = await CrewService.creds(job.jobId);
    final client = RelayClient(c.token);
    final have = {for (final i in st.items) i.seq};
    var pulled = false;

    for (var page = 0; page < 20; page++) {
      final r = await client.get('/msg/since?after=${st.lastSeq}');
      final list = (r['messages'] as List? ?? const []);
      for (final raw in list) {
        final m = raw as Map<String, dynamic>;
        final seq = (m['seq'] as num).toInt();
        if (seq > st.lastSeq) st.lastSeq = seq;
        if (have.contains(seq)) continue;
        // A button tapped right on an alert: "r1.<gotit|onmyway|cant|back>.<seq>".
        // No words involved, so it isn't locked.
        final reaction = _reaction(m['body'] as String? ?? '');
        if (reaction != null) {
          st.items.add(FeedItem(
            seq: seq,
            senderId: (m['senderId'] ?? '') as String,
            at: ((m['at'] ?? 0) as num).toInt(),
            d: reaction,
          ));
          have.add(seq);
          pulled = true;
          continue;
        }
        final epoch = (m['epoch'] as num).toInt();
        if (!c.keys.containsKey(epoch)) {
          // Key arrived after the message? Pick up new keys once and retry.
          try {
            c = await CrewService.syncKeys(c);
          } catch (_) {}
        }
        final k = c.keys[epoch];
        if (k == null) continue; // from before this phone joined
        try {
          final text = await CrewCrypto.open(m['body'] as String, k);
          final d = jsonDecode(text) as Map<String, dynamic>;
          st.items.add(FeedItem(
            seq: seq,
            senderId: (m['senderId'] ?? '') as String,
            at: ((m['at'] ?? 0) as num).toInt(),
            d: d,
          ));
          have.add(seq);
          pulled = true;
        } catch (_) {}
      }
      if (r['more'] != true) break;
    }

    st.items.sort((a, b) => a.seq.compareTo(b.seq));
    // Keep the phone's copy a sensible size.
    if (st.items.length > 2000) {
      st.items.removeRange(0, st.items.length - 2000);
    }
    await FeedStore.save(job.jobId, st);

    // Tell the relay we have them, so it can delete its copy.
    if (pulled && st.lastSeq > 0) {
      try {
        await client.post('/msg/ack', {'seq': st.lastSeq});
      } catch (_) {}
    }
    return st;
  }

  static Map<String, dynamic>? _reaction(String body) {
    final p = body.split('.');
    if (p.length != 3 || p[0] != 'r1') return null;
    final ref = int.tryParse(p[2]);
    if (ref == null) return null;
    if (p[1] == 'gotit') return {'t': FeedType.gotIt, 'ref': ref};
    if (const {'onmyway', 'cant', 'back'}.contains(p[1])) {
      return {'t': FeedType.reply, 'ref': ref, 'r': p[1]};
    }
    return null;
  }

  /// Lock and send one message. Returns the saved item.
  static Future<FeedItem> send(JobInfo job, Map<String, dynamic> d) async {
    final c = await KeyStore.load(job.jobId);
    if (c == null || c.latestKey == null) {
      throw RelayException(401, 'not_a_member');
    }
    final body = await CrewCrypto.seal(jsonEncode(d), c.latestKey!, c.latestEpoch);
    final r = await RelayClient(c.token).post('/msg/send', {
      'epoch': c.latestEpoch,
      'body': body,
      'push': await _pushHint(job.jobId, d),
    });
    final item = FeedItem(
      seq: (r['seq'] as num).toInt(),
      senderId: c.memberId,
      at: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      d: d,
    );
    final st = await FeedStore.load(job.jobId);
    if (!st.items.any((i) => i.seq == item.seq)) {
      st.items.add(item);
      st.items.sort((a, b) => a.seq.compareTo(b.seq));
    }
    if (item.seq > st.seenSeq) st.seenSeq = item.seq;
    await FeedStore.save(job.jobId, st);
    return item;
  }

  /// What kind of alert to send. Only the kind (and who a Team Call picked)
  /// goes to the relay — never the words.
  static Future<Map<String, dynamic>> _pushHint(
      String jobId, Map<String, dynamic> d) async {
    switch (d['t']) {
      case FeedType.allTrades:
        return {'kind': 'all'};
      case FeedType.crewCall:
        return {'kind': 'crewcall', 'targets': d['targets'] ?? const []};
      case FeedType.cleanup:
        return {'kind': 'cleanup', 'targets': d['targets'] ?? const []};
      case FeedType.cleaned:
        final st0 = await FeedStore.load(jobId);
        final ref0 = (d['ref'] as num?)?.toInt();
        for (final i in st0.items) {
          if (i.seq == ref0) return {'kind': 'cleaned', 'to': i.senderId};
        }
        return {'kind': 'none'};
      case FeedType.report:
        // Alert the Administrator, Directors and Department Heads.
        return {'kind': 'report'};
      case FeedType.question:
        // A question asked to one role ("Ask Flooring") alerts only the
        // people in that role. A plain question alerts everyone as usual.
        final asked = (d['targets'] as List?) ?? const [];
        if ((d['trade'] ?? '').toString().isNotEmpty) {
          return {'kind': 'ask', 'targets': asked};
        }
        return {'kind': 'update'};
      case FeedType.cardEdit:
        // Quiet heads-up only to the person whose card was fixed.
        return {'kind': 'card', 'to': (d['who'] ?? '').toString()};
      case FeedType.answer:
        // Alert only the person who asked.
        final sa = await FeedStore.load(jobId);
        final refA = (d['ref'] as num?)?.toInt();
        for (final i in sa.items) {
          if (i.seq == refA) return {'kind': 'answer', 'to': i.senderId};
        }
        return {'kind': 'none'};
      case FeedType.reply:
        // Alert only the person who sent the Team Call.
        final st = await FeedStore.load(jobId);
        final ref = (d['ref'] as num?)?.toInt();
        for (final i in st.items) {
          if (i.seq == ref) return {'kind': 'reply', 'to': i.senderId};
        }
        return {'kind': 'none'};
      case FeedType.onSite:
        // Check-ins show in their own tab; no alert.
      case FeedType.order:
        // Schedule Changes / Tasks show up in their own tab; no alert.
      case FeedType.gotIt:
      case FeedType.delete:
      case FeedType.restore:
      case FeedType.close:
      case FeedType.reopen:
        return {'kind': 'none'};
      default:
        return {'kind': 'update'};
    }
  }

  /// Posts newest first, with Got its, replies, trash and done attached.
  /// [canManage] says whether a person may delete / close a given post
  /// (the person who posted it, or the Administrator / Department Head). Requests from
  /// anyone else are ignored on every phone.
  static List<FeedPost> allPosts(
    FeedState st, {
    bool Function(String senderId, FeedItem post)? canManage,
  }) {
    final bySeq = <int, FeedPost>{};
    final out = <FeedPost>[];
    for (final i in st.items) {
      if (FeedType.posts.contains(i.type) && !st.purged.contains(i.seq)) {
        final p = FeedPost(i);
        bySeq[i.seq] = p;
        out.add(p);
      }
    }
    bool allowed(String who, FeedPost p) =>
        who == p.item.senderId || (canManage?.call(who, p.item) ?? false);

    // Items are in send order, so the last word wins (delete → restore...).
    for (final i in st.items) {
      final p = i.ref == null ? null : bySeq[i.ref!];
      if (p == null) continue;
      switch (i.type) {
        case FeedType.gotIt:
          p.gotIt.add(i.senderId);
        case FeedType.reply:
          final prev = p.replies[i.senderId];
          if (prev == null || prev.seq < i.seq) p.replies[i.senderId] = i;
        case FeedType.delete:
          if (allowed(i.senderId, p)) p.deleted = i;
        case FeedType.restore:
          if (allowed(i.senderId, p)) p.deleted = null;
        case FeedType.cleaned:
          p.cleaned ??= i;
        case FeedType.report:
          p.reports[i.senderId] = i;
        case FeedType.answer:
          final prevA = p.answers[i.senderId];
          if (prevA == null || prevA.seq < i.seq) p.answers[i.senderId] = i;
        case FeedType.close:
          if (allowed(i.senderId, p)) p.closed = i;
        case FeedType.reopen:
          if (allowed(i.senderId, p)) p.closed = null;
      }
    }
    return out.reversed.toList();
  }

  /// The live feed (not in the trash).
  static List<FeedPost> posts(
    FeedState st, {
    bool Function(String senderId, FeedItem post)? canManage,
  }) =>
      allPosts(st, canManage: canManage).where((p) => !p.inTrash).toList();

  /// The trash, newest deleted first.
  static List<FeedPost> trash(
    FeedState st, {
    bool Function(String senderId, FeedItem post)? canManage,
  }) {
    final t = allPosts(st, canManage: canManage).where((p) => p.inTrash).toList()
      ..sort((a, b) => b.deleted!.seq.compareTo(a.deleted!.seq));
    return t;
  }

  /// Remove a post from THIS phone for good (it's already in the trash).
  static Future<void> purge(String jobId, Iterable<int> seqs) async {
    final st = await FeedStore.load(jobId);
    st.purged.addAll(seqs);
    st.items.removeWhere((i) =>
        seqs.contains(i.seq) || (i.ref != null && seqs.contains(i.ref)));
    await FeedStore.save(jobId, st);
  }

  /// Empty anything that's been in the trash longer than [kTrashDays].
  static Future<void> purgeOld(String jobId) async {
    final st = await FeedStore.load(jobId);
    final cutoff = DateTime.now().subtract(const Duration(days: kTrashDays));
    final old = [
      for (final p in allPosts(st))
        if (p.inTrash && p.deleted!.time.isBefore(cutoff)) p.item.seq
    ];
    if (old.isNotEmpty) await purge(jobId, old);
  }

  /// How many posts came in that this person hasn't seen yet.
  static int unread(FeedState st, String myMemberId) => st.items
      .where((i) =>
          i.seq > st.seenSeq &&
          i.senderId != myMemberId &&
          !st.muted.contains(i.senderId) &&
          FeedType.posts.contains(i.type))
      .length;

  /// Hide (or show again) someone's posts on THIS phone only.
  static Future<FeedState> setMuted(String jobId, String memberId, bool mute) async {
    final st = await FeedStore.load(jobId);
    if (mute) {
      st.muted.add(memberId);
    } else {
      st.muted.remove(memberId);
    }
    await FeedStore.save(jobId, st);
    return st;
  }

  static Future<FeedState> unmuteAll(String jobId) async {
    final st = await FeedStore.load(jobId);
    st.muted.clear();
    await FeedStore.save(jobId, st);
    return st;
  }

  static Future<void> markSeen(String jobId) async {
    final st = await FeedStore.load(jobId);
    if (st.seenSeq != st.lastSeq) {
      st.seenSeq = st.lastSeq;
      await FeedStore.save(jobId, st);
    }
  }
}
