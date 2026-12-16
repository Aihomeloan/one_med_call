import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../core/crew_crypto.dart';
import '../core/invite_code.dart';
import '../core/key_store.dart';
import '../core/relay_client.dart';
import '../data/contacts.dart';
import '../data/feed_store.dart';
import '../data/job_orders.dart';
import '../data/job_store.dart';
import '../data/profile.dart';
import '../data/roles.dart';
import 'billing_service.dart';

/// What spot an invite code is for. Locked with the job key, so the relay
/// can't read it.
class SlotInfo {
  final String trade;
  final String title;
  final String note; // e.g. "Replacing Mike R."

  const SlotInfo({this.trade = '', this.title = '', this.note = ''});

  bool get isEmpty => trade.isEmpty && title.isEmpty && note.isEmpty;

  String get label {
    final parts = [
      if (title.isNotEmpty) title,
      if (trade.isNotEmpty) trade,
    ];
    return parts.isEmpty ? 'Any role' : parts.join(' · ');
  }

  Map<String, dynamic> toJson() => {'trade': trade, 'title': title, 'note': note};

  factory SlotInfo.fromJson(Map<String, dynamic> j) => SlotInfo(
        trade: (j['trade'] ?? '') as String,
        title: (j['title'] ?? '') as String,
        note: (j['note'] ?? '') as String,
      );
}

class Member {
  final String memberId;
  final String role; // gc | super | gf | sub
  final String? leadId; // who runs their team (null for the Administrator)
  final String pubkey;
  final CrewContact contact;
  final SlotInfo? slot;
  final bool needsKey;
  final bool isMe;
  final bool hasProfile; // false = still waiting for their info
  final int? profileEpoch;

  const Member({
    required this.memberId,
    required this.role,
    this.leadId,
    required this.pubkey,
    required this.contact,
    required this.slot,
    required this.needsKey,
    required this.isMe,
    required this.hasProfile,
    required this.profileEpoch,
  });
}

class PendingInvite {
  final String lookupId;
  final String role;
  final SlotInfo slot;
  final DateTime expiresAt;
  final String? code; // full code, if it was made on this phone

  const PendingInvite({
    required this.lookupId,
    required this.role,
    required this.slot,
    required this.expiresAt,
    required this.code,
  });
}

class JobStatus {
  final String role;
  final int epoch;
  final int seatLimit;
  final int seatsUsed;
  final int latestSeq;
  final String seatMode; // plan (Administrator's plan) | none (needs a plan) | free
  final PlanInfo? plan;
  final bool paused; // plan ran out: no new posts or people
  final DateTime? endsAt; // the owner's end date (null = no end date)
  final DateTime? finishedAt; // owner tapped Finish: read-only from then on
  final String? payerId; // who pays (null = the Administrator)
  /// The Administrator who paid left or deleted it: read-only until GoldenApexApps
  /// hands it to someone on it, or it's deleted on this date.
  final DateTime? heldUntil;

  const JobStatus({
    required this.role,
    required this.epoch,
    required this.seatLimit,
    required this.seatsUsed,
    required this.latestSeq,
    this.seatMode = 'free',
    this.plan,
    this.paused = false,
    this.endsAt,
    this.finishedAt,
    this.payerId,
    this.heldUntil,
  });

  /// Does [memberId] pay for this job? (The Administrator, unless they handed the lead
  /// to someone else and kept paying.)
  bool isPayer(String memberId) =>
      payerId == null ? role == 'gc' : payerId == memberId;

  bool get needsPlan => seatMode == 'none';
  bool get finished => finishedAt != null;
  bool get held => heldUntil != null;

  int get seatsLeft => seatLimit - seatsUsed;
}

class CrewSnapshot {
  final JobInfo job;
  final JobStatus status;
  final List<Member> members;
  const CrewSnapshot(this.job, this.status, this.members);
}

/// A freshly made code, ready to show / share.
class NewInvite {
  final InviteCode code;
  final String role;
  final SlotInfo slot;
  final DateTime expiresAt;
  const NewInvite(this.code, this.role, this.slot, this.expiresAt);
}

/// Everything about getting people onto (and off of) a job.
/// All names, phones, roles and slots are locked on the phone before they
/// go to the relay.
class CrewService {
  static const _s = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  static bool isBoss(String role) => isBossRole(role);

  // ── Basics ─────────────────────────────────────────────────────────────

  static Future<JobCreds> creds(String jobId) async {
    final c = await KeyStore.load(jobId);
    if (c == null) throw RelayException(401, 'not_a_member');
    return c;
  }

  static Future<String?> _open(String? blob, JobCreds c) async {
    if (blob == null || blob.isEmpty) return null;
    final e = CrewCrypto.blobEpoch(blob);
    if (e == null) return null;
    final k = c.keys[e];
    if (k == null) return null;
    try {
      return await CrewCrypto.open(blob, k);
    } catch (_) {
      return null;
    }
  }

  static Future<String> _seal(Object json, JobCreds c) =>
      CrewCrypto.seal(jsonEncode(json), c.latestKey!, c.latestEpoch);

  /// Pick up any job keys that were locked for this phone.
  static Future<JobCreds> syncKeys(JobCreds c) async {
    final r = await RelayClient(c.token).get('/keys');
    final keys = Map<int, Uint8List>.from(c.keys);
    var changed = false;
    for (final k in (r['keys'] as List? ?? const [])) {
      final m = k as Map<String, dynamic>;
      final e = (m['epoch'] as num).toInt();
      if (keys.containsKey(e)) continue;
      try {
        keys[e] = await CrewCrypto.unwrapForMe(m['wrapped'] as String, c.seed);
        changed = true;
      } catch (_) {}
    }
    if (!changed) return c;
    final n = JobCreds(
      jobId: c.jobId,
      memberId: c.memberId,
      token: c.token,
      role: c.role,
      seed: c.seed,
      keys: keys,
    );
    await KeyStore.save(n);
    return n;
  }

  static Future<JobStatus> status(JobCreds c) async {
    final r = await RelayClient(c.token).get('/job/state');
    return JobStatus(
      role: (r['role'] ?? c.role) as String,
      epoch: (r['epoch'] as num? ?? 1).toInt(),
      seatLimit: (r['seatLimit'] as num? ?? 0).toInt(),
      seatsUsed: (r['seatsUsed'] as num? ?? 0).toInt(),
      latestSeq: (r['latestSeq'] as num? ?? 0).toInt(),
      seatMode: (r['seatMode'] ?? 'free') as String,
      plan: PlanInfo.fromJson(r['plan']),
      paused: (r['paused'] ?? false) as bool,
      endsAt: _when(r['endsAt']),
      finishedAt: _when(r['finishedAt']),
      payerId: r['payerId'] as String?,
      heldUntil: _when(r['heldUntil']),
    );
  }

  static DateTime? _when(Object? secs) => secs is num && secs > 0
      ? DateTime.fromMillisecondsSinceEpoch(secs.toInt() * 1000)
      : null;

  // ── Job timeline (the Administrator who owns the job) ──────────────────────────────

  /// Set the job's end date, or clear it with null. Saved as the end of
  /// that day, so "ends Mar 3" means the whole of Mar 3.
  static Future<void> setJobEnd(JobInfo job, DateTime? end) async {
    final c = await creds(job.jobId);
    final at = end == null
        ? null
        : DateTime(end.year, end.month, end.day, 23, 59).millisecondsSinceEpoch ~/ 1000;
    await RelayClient(c.token).post('/job/timeline', {'endsAt': at});
  }

  /// Done for real: frees the seats, stops new posts. Everyone keeps it.
  static Future<void> finishJob(JobInfo job) async {
    final c = await creds(job.jobId);
    await RelayClient(c.token).post('/job/finish', {});
  }

  // ── Roles people bring ─────────────────────────────────────────────────

  /// Roles on people's cards that the job doesn't list yet (and the Administrator
  /// hasn't taken off on purpose).
  static List<String> newTradesFrom(JobInfo job, List<Member> ms) {
    String k(String t) => t.trim().toLowerCase();
    final have = {
      for (final t in job.trades) k(t),
      for (final t in job.dismissedTrades) k(t),
      'administrator',
    };
    final out = <String>[];
    for (final m in ms) {
      final t = m.contact.trade.trim();
      if (!m.hasProfile || t.isEmpty || t.length > 40) continue;
      if (have.add(k(t))) out.add(t);
    }
    return out;
  }

  /// Boss phones: add those roles to the job and share it. Null = nothing new.
  static Future<JobInfo?> adoptTrades(JobInfo job, List<Member> ms) async {
    final add = newTradesFrom(job, ms);
    if (add.isEmpty) return null;
    return saveAndShare(job.copyWith(trades: [...job.trades, ...add]));
  }

  /// Boss phones: fold Change / Tasks from the feed into the job's
  /// shared copy. Null = nothing new.
  static Future<JobInfo?> adoptOrders(JobInfo job, List<Member> ms) async {
    final feed = await FeedStore.load(job.jobId);
    final people = {for (final m in ms) m.memberId: m.contact};
    final all = OrderBook.build(job.orders, feed.items, people);
    if (OrderBook.same(all, job.orders)) return null;
    return saveAndShare(job.copyWith(orders: all));
  }

  // ── Access & the lead ───────────────────────────────────────────────────

  /// Administrator: team ('sub'), Department Head ('gf') or Director ('super').
  static Future<void> setRole(JobInfo job, String memberId, String role) async {
    final c = await creds(job.jobId);
    await RelayClient(c.token).post('/member/role', {'memberId': memberId, 'role': role});
  }

  /// The payer gives the lead (Administrator) to someone; they stay on as Super.
  static Future<void> handOver(JobInfo job, String memberId) async {
    final c = await creds(job.jobId);
    await RelayClient(c.token).post('/job/handover', {'memberId': memberId});
  }

  /// The payer takes the lead back.
  static Future<void> takeBack(JobInfo job) async {
    final c = await creds(job.jobId);
    await RelayClient(c.token).post('/job/takeback', {});
  }

  static Future<void> reopenJob(JobInfo job) async {
    final c = await creds(job.jobId);
    await RelayClient(c.token).post('/job/reopen', {});
  }

  // ── Members ────────────────────────────────────────────────────────────

  /// [edits] = fixes a lead made to people's cards. The newest change
  /// wins: a later edit by the person themselves takes over again. An edit
  /// only counts if whoever made it runs that person's team (or is the Administrator),
  /// so nobody can rename someone on another team.
  static Future<List<Member>> members(JobCreds c,
      {List<CrewContact> edits = const []}) async {
    final r = await RelayClient(c.token).get('/members');
    final rows = (r['members'] as List? ?? const []).cast<Map<String, dynamic>>();
    final leadOf = <String, String?>{
      for (final m in rows) m['memberId'] as String: m['leadId'] as String?,
    };
    final roleOf = <String, String>{
      for (final m in rows) m['memberId'] as String: (m['role'] ?? 'sub') as String,
    };
    bool editCounts(CrewContact e, String targetRole) {
      // Edits from before leads existed carry no editor: keep them.
      if (e.editedBy.isEmpty) return true;
      final byRole = roleOf[e.editedBy];
      if (byRole == null) return false; // that lead has left the job
      return canManageMember(
        byId: e.editedBy,
        byRole: byRole,
        targetId: e.id,
        targetRole: targetRole,
        leadOf: leadOf,
      );
    }

    final out = <Member>[];
    for (final m in rows) {
      final id = m['memberId'] as String;
      final role = (m['role'] ?? 'sub') as String;
      final profileBlob = m['profile'] as String?;

      SlotInfo? slot;
      final slotText = await _open(m['slot'] as String?, c);
      if (slotText != null) {
        try {
          slot = SlotInfo.fromJson(jsonDecode(slotText) as Map<String, dynamic>);
        } catch (_) {}
      }

      CrewContact contact;
      var hasProfile = false;
      final profText = await _open(profileBlob, c);
      if (profText != null) {
        try {
          contact = CrewContact.fromProfileJson(
              id, role, jsonDecode(profText) as Map<String, dynamic>);
          hasProfile = contact.name.trim().isNotEmpty;
          if (contact.trade.isEmpty && slot != null && slot.trade.isNotEmpty) {
            contact = contact.copyWith(trade: slot.trade);
          }
        } catch (_) {
          contact = _placeholder(id, role, slot);
        }
      } else {
        contact = _placeholder(id, role, slot);
      }

      for (final e in edits) {
        if (e.id == id && e.editedAt > contact.editedAt && editCounts(e, role)) {
          contact = e.copyWith(role: role);
          hasProfile = true;
        }
      }

      out.add(Member(
        memberId: id,
        role: role,
        leadId: m['leadId'] as String?,
        pubkey: (m['pubkey'] ?? '') as String,
        contact: contact,
        slot: slot,
        needsKey: (m['needsKey'] ?? false) as bool,
        isMe: id == c.memberId,
        hasProfile: hasProfile,
        profileEpoch:
            profileBlob == null ? null : CrewCrypto.blobEpoch(profileBlob),
      ));
    }
    // Administrator first, then Directors, Department Heads, then team by role.
    out.sort((a, b) {
      final x = roleRank(a.role).compareTo(roleRank(b.role));
      if (x != 0) return x;
      return a.contact.trade.toLowerCase().compareTo(b.contact.trade.toLowerCase());
    });
    return out;
  }

  static CrewContact _placeholder(String id, String role, SlotInfo? slot) =>
      CrewContact(
        id: id,
        role: role,
        name: 'Waiting for their info',
        title: slot?.title ?? '',
        trade: slot?.trade ?? '',
      );

  /// Lock this phone's profile card for one job and send it.
  static Future<void> pushMyProfile(JobCreds c) async {
    final me = await ProfileStore.load();
    if (me == null || c.latestKey == null) return;
    final card = me.toContactJson()..['at'] = await ProfileStore.savedAt();
    await RelayClient(c.token).post('/member/profile', {
      'profile': await _seal(card, c),
    });
  }

  /// After editing your profile: update your card on every job.
  static Future<void> pushMyProfileEverywhere() async {
    for (final id in await KeyStore.jobIds()) {
      try {
        final c = await KeyStore.load(id);
        if (c != null) await pushMyProfile(c);
      } catch (_) {}
    }
  }

  /// Administrator/GF: give job keys to anyone who's missing them (someone who joined
  /// right after a key change).
  static Future<void> _grantMissing(JobCreds c, List<Member> ms) async {
    final grants = <Map<String, dynamic>>[];
    for (final m in ms) {
      if (!m.needsKey || m.isMe || m.pubkey.isEmpty) continue;
      for (final e in c.keys.entries) {
        grants.add({
          'memberId': m.memberId,
          'epoch': e.key,
          'wrapped': await CrewCrypto.wrapForMember(e.value, m.pubkey),
        });
      }
    }
    if (grants.isEmpty) return;
    await RelayClient(c.token).post('/key/grant', {'grants': grants});
  }

  // ── Shared job details (snapshot) ──────────────────────────────────────

  static Future<void> putSnapshot(JobInfo job, JobCreds c, int seq) async {
    await RelayClient(c.token).post('/snapshot/put', {
      'epoch': c.latestEpoch,
      'seq': seq,
      'body': await _seal(job.toSnapshotJson(), c),
    });
  }

  /// Returns the team's copy of the job, or null if there isn't one / this
  /// phone can't open it yet.
  static Future<JobInfo?> fetchSnapshot(JobInfo local, JobCreds c) async {
    final r = await RelayClient(c.token).get('/snapshot');
    final text = await _open(r['body'] as String?, c);
    if (text == null) return null;
    try {
      return JobInfo.fromSnapshot(
        jsonDecode(text) as Map<String, dynamic>,
        jobId: local.jobId,
        myRole: c.role,
        createdAt: local.createdAt,
      );
    } catch (_) {
      return null;
    }
  }

  /// Save a change to the job (like a new contact) and share it with the team.
  static Future<JobInfo> saveAndShare(JobInfo job) async {
    final j = job.copyWith(updatedAt: DateTime.now());
    await JobStore.save(j);
    final c = await creds(j.jobId);
    if (isBoss(c.role)) {
      final st = await status(c);
      await putSnapshot(j, c, st.latestSeq);
    }
    return j;
  }

  /// Everything a phone does when a job is opened: new keys, latest job
  /// details, the team list, and housekeeping. Throws RelayException
  /// (401 not_a_member / 410 job_gone) if this phone is off the job.
  static Future<CrewSnapshot> refresh(JobInfo job) async {
    var c = await creds(job.jobId);
    c = await syncKeys(c);
    final st = await status(c);
    // The Administrator can change someone's access, or the lead can change hands:
    // the relay's word is the one that counts.
    if (st.role != c.role) {
      c = c.withRole(st.role);
      await KeyStore.save(c);
    }
    var j = job;

    // Job details: take the team's copy if it's newer than ours.
    final remote = await fetchSnapshot(job, c);
    // Team Leads always follow the team's copy; Administrator/GF take it only if newer.
    if (remote != null &&
        (!isBoss(c.role) ||
            job.isPlaceholder ||
            remote.changedAt.isAfter(job.changedAt))) {
      // Keep Change / Tasks this phone has that the team's copy is
      // missing (two leads saving at once).
      j = remote.copyWith(orders: OrderBook.merge(remote.orders, job.orders));
      await JobStore.save(j);
    } else if (isBoss(c.role) &&
        !job.isPlaceholder &&
        (remote == null || job.changedAt.isAfter(remote.changedAt))) {
      try {
        await putSnapshot(j, c, st.latestSeq);
      } catch (_) {}
    }
    if (j.myRole != c.role) {
      j = j.copyWith(myRole: c.role);
      await JobStore.save(j);
    }

    var ms = await members(c, edits: j.cardEdits);

    // My card is missing or locked with an old key → send a fresh one.
    final mine = ms.where((m) => m.isMe).toList();
    if (mine.isNotEmpty &&
        (!mine.first.hasProfile ||
            (mine.first.profileEpoch ?? 0) < c.latestEpoch)) {
      try {
        await pushMyProfile(c);
      } catch (_) {}
    }

    if (isBoss(c.role) && ms.any((m) => m.needsKey && !m.isMe)) {
      try {
        await _grantMissing(c, ms);
        ms = await members(c, edits: j.cardEdits);
      } catch (_) {}
    }

    // Someone joined with a role that isn't on the job yet ("Firestopping"):
    // the Administrator / Super / GF phone adds it for everyone.
    if (isBoss(c.role) && !j.isPlaceholder && !st.finished) {
      try {
        j = await adoptTrades(j, ms) ?? j;
      } catch (_) {}
      // Change / Tasks a Team Lead added go into the job for good
      // (feed messages leave the relay after 30 days).
      try {
        j = await adoptOrders(j, ms) ?? j;
      } catch (_) {}
    }

    await ContactCache.save(j.jobId, [for (final m in ms) m.contact]);
    return CrewSnapshot(j, st, ms);
  }

  /// Administrator/GF fixes someone's card (new phone, new email...). Shared with the
  /// whole team through the job details.
  static Future<JobInfo> saveCardEdit(JobInfo job, CrewContact edited) async {
    final c = await creds(job.jobId);
    final stamped = edited.copyWith(
        editedAt: DateTime.now().millisecondsSinceEpoch, editedBy: c.memberId);
    final list = [
      for (final e in job.cardEdits)
        if (e.id != edited.id) e,
      stamped,
    ];
    final j = await saveAndShare(job.copyWith(cardEdits: list));
    // Update this phone's saved list right away.
    final cached = await ContactCache.load(j.jobId);
    await ContactCache.save(j.jobId, [
      for (final c in cached) c.id == stamped.id ? stamped.copyWith(role: c.role) : c
    ]);
    return j;
  }

  // ── Invite codes ───────────────────────────────────────────────────────

  static String _vaultKey(String jobId) => 'crew_inv_$jobId';

  static Future<Map<String, String>> _vault(String jobId) async {
    final raw = await _s.read(key: _vaultKey(jobId));
    if (raw == null) return {};
    try {
      return (jsonDecode(raw) as Map<String, dynamic>).cast<String, String>();
    } catch (_) {
      return {};
    }
  }

  static Future<void> _saveVault(String jobId, Map<String, String> v) =>
      _s.write(key: _vaultKey(jobId), value: jsonEncode(v));

  /// Administrator/GF makes a one-time code for one spot on the job.
  static Future<NewInvite> createInvite(
    JobInfo job, {
    required String role, // super | gf | sub
    SlotInfo slot = const SlotInfo(),
  }) async {
    var c = await creds(job.jobId);
    c = await syncKeys(c);
    final st = await status(c);
    // Make sure the job details are locked with the newest key so the
    // new person can read them.
    try {
      await putSnapshot(job, c, st.latestSeq);
    } catch (_) {}

    for (var attempt = 0; attempt < 3; attempt++) {
      final code = InviteCode.generate();
      try {
        final r = await RelayClient(c.token).post('/invite/create', {
          'role': role,
          'lookupId': code.lookupId,
          'secretHash': await CrewCrypto.sha256Hex(code.secret),
          'wrappedKey': await CrewCrypto.wrapForInvite(
              c.latestKey!, code.secret, code.lookupId),
          'epoch': c.latestEpoch,
          'slot': await _seal(slot.toJson(), c),
        });
        final v = await _vault(job.jobId);
        v[code.lookupId] = code.display;
        await _saveVault(job.jobId, v);
        final exp = (r['expiresAt'] as num?)?.toInt();
        return NewInvite(
          code,
          role,
          slot,
          exp == null
              ? DateTime.now().add(const Duration(days: 7))
              : DateTime.fromMillisecondsSinceEpoch(exp * 1000),
        );
      } on RelayException catch (e) {
        if (e.code == 'code_taken_retry') continue;
        rethrow;
      }
    }
    throw RelayException(409, 'code_taken_retry');
  }

  static Future<List<PendingInvite>> pendingInvites(JobInfo job) async {
    final c = await creds(job.jobId);
    if (!isBoss(c.role)) return [];
    final r = await RelayClient(c.token).get('/invites');
    final v = await _vault(job.jobId);
    final out = <PendingInvite>[];
    final live = <String>{};
    for (final raw in (r['invites'] as List? ?? const [])) {
      final m = raw as Map<String, dynamic>;
      final id = m['lookupId'] as String;
      live.add(id);
      var slot = const SlotInfo();
      final t = await _open(m['slot'] as String?, c);
      if (t != null) {
        try {
          slot = SlotInfo.fromJson(jsonDecode(t) as Map<String, dynamic>);
        } catch (_) {}
      }
      out.add(PendingInvite(
        lookupId: id,
        role: (m['role'] ?? 'sub') as String,
        slot: slot,
        expiresAt: DateTime.fromMillisecondsSinceEpoch(
            ((m['expiresAt'] as num?) ?? 0).toInt() * 1000),
        code: v[id],
      ));
    }
    // Forget codes that were used, canceled or expired.
    final before = v.length;
    v.removeWhere((k, _) => !live.contains(k));
    if (v.length != before) await _saveVault(job.jobId, v);
    return out;
  }

  static Future<void> cancelInvite(JobInfo job, String lookupId) async {
    final c = await creds(job.jobId);
    await RelayClient(c.token).post('/invite/cancel', {'lookupId': lookupId});
    final v = await _vault(job.jobId);
    if (v.remove(lookupId) != null) await _saveVault(job.jobId, v);
  }

  /// Lost or expired code: cancel it and make a fresh one for the same spot.
  static Future<NewInvite> renewInvite(JobInfo job, PendingInvite p) async {
    await cancelInvite(job, p.lookupId);
    return createInvite(job, role: p.role, slot: p.slot);
  }

  /// Administrator only: put someone under a different lead (they scanned the wrong
  /// code, or moved to another company's team).
  static Future<void> setLead(JobInfo job, String memberId, String leadId) async {
    final c = await creds(job.jobId);
    await RelayClient(c.token)
        .post('/member/lead', {'memberId': memberId, 'leadId': leadId});
  }

  /// Can this phone fix [target]'s card or take them off the job?
  static bool canManage(JobInfo job, List<Member> all, Member target) {
    final me = all.where((m) => m.isMe).toList();
    if (me.isEmpty) return false;
    return canManageMember(
      byId: me.first.memberId,
      byRole: job.myRole,
      targetId: target.memberId,
      targetRole: target.role,
      leadOf: {for (final m in all) m.memberId: m.leadId},
    );
  }

  // ── Remove / Replace ───────────────────────────────────────────────────

  /// Take someone off the job. Makes a brand-new job key so they can't read
  /// anything new. With [replace], returns a fresh code for their spot.
  static Future<NewInvite?> removeMember(
    JobInfo job,
    Member target, {
    bool replace = false,
  }) async {
    var c = await creds(job.jobId);
    final r = await RelayClient(c.token)
        .post('/member/remove', {'memberId': target.memberId});

    // New key for everyone who's left.
    final newKey = CrewCrypto.newJobKey();
    final left = await members(c);
    final grants = <Map<String, dynamic>>[];
    for (final m in left) {
      if (m.memberId == target.memberId || m.pubkey.isEmpty) continue;
      grants.add({
        'memberId': m.memberId,
        'wrapped': await CrewCrypto.wrapForMember(newKey, m.pubkey),
      });
    }
    final rot = await RelayClient(c.token).post('/key/rotate', {'grants': grants});
    final epoch = (rot['epoch'] as num).toInt();
    c = JobCreds(
      jobId: c.jobId,
      memberId: c.memberId,
      token: c.token,
      role: c.role,
      seed: c.seed,
      keys: {...c.keys, epoch: newKey},
    );
    await KeyStore.save(c);

    // Re-lock the job details and my card with the new key.
    try {
      final st = await status(c);
      await putSnapshot(job, c, st.latestSeq);
    } catch (_) {}
    try {
      await pushMyProfile(c);
    } catch (_) {}

    if (!replace) return null;
    final role = (r['role'] ?? target.role) as String;
    final who = target.hasProfile ? target.contact.name : 'previous person';
    return createInvite(
      job,
      role: role == 'super' || role == 'gf' ? role : 'sub',
      slot: SlotInfo(
        trade: target.contact.trade.isNotEmpty
            ? target.contact.trade
            : (target.slot?.trade ?? ''),
        title: target.contact.title.isNotEmpty
            ? target.contact.title
            : (target.slot?.title ?? ''),
        note: 'Replacing $who',
      ),
    );
  }

  // ── Join ───────────────────────────────────────────────────────────────

  /// Finds a code in typed text or a scanned QR.
  static InviteCode? parseAny(String raw) {
    final m = RegExp(r'[A-Za-z0-9]{4}(?:-[A-Za-z0-9]{4}){4}').firstMatch(raw);
    if (m != null) {
      final c = InviteCode.parse(m.group(0)!);
      if (c != null) return c;
    }
    return InviteCode.parse(raw);
  }

  /// Use a one-time code to join a job. Returns the job, saved on this phone.
  static Future<({JobInfo job, SlotInfo? slot})> join(InviteCode code) async {
    final id = await CrewCrypto.newIdentity();
    final r = await const RelayClient().post('/invite/redeem', {
      'lookupId': code.lookupId,
      'secretHash': await CrewCrypto.sha256Hex(code.secret),
      'pubkey': id.pubB64,
      // One seat per phone across a Administrator's jobs (a hash of a random ID made
      // on this phone, nothing personal).
      'device': await _deviceHash(),
    });

    final inviteEpoch = (r['inviteEpoch'] as num).toInt();
    final key = await CrewCrypto.unwrapInvite(
        r['wrappedKey'] as String, code.secret, code.lookupId);
    final jobId = r['jobId'] as String;
    final role = (r['role'] ?? 'sub') as String;

    var c = JobCreds(
      jobId: jobId,
      memberId: r['memberId'] as String,
      token: r['token'] as String,
      role: role,
      seed: id.seed,
      keys: {inviteEpoch: key},
    );
    await KeyStore.save(c);
    try {
      c = await syncKeys(c);
    } catch (_) {}

    try {
      await pushMyProfile(c);
    } catch (_) {}

    SlotInfo? slot;
    final st = await _open(r['slot'] as String?, c);
    if (st != null) {
      try {
        slot = SlotInfo.fromJson(jsonDecode(st) as Map<String, dynamic>);
      } catch (_) {}
    }

    final placeholder = JobInfo(
      jobId: jobId,
      name: 'New job',
      address: '',
      moveIn: null,
      seatLimit: 0,
      trades: const [],
      areas: const [],
      myRole: role,
      createdAt: DateTime.now(),
      updatedAt: JobInfo.placeholderStamp,
    );
    JobInfo job = placeholder;
    try {
      job = await fetchSnapshot(placeholder, c) ?? placeholder;
    } catch (_) {}
    await JobStore.save(job);

    try {
      await ContactCache.save(
          jobId, [for (final m in await members(c)) m.contact]);
    } catch (_) {}

    return (job: job, slot: slot);
  }

  static Future<String> _deviceHash() async {
    var id = await _s.read(key: 'crew_install_id');
    if (id == null) {
      id = InviteCode.generate().display + DateTime.now().microsecondsSinceEpoch.toString();
      await _s.write(key: 'crew_install_id', value: id);
    }
    return CrewCrypto.sha256Hex('device:$id');
  }

  /// Leave a job on this phone only (after being removed, or job deleted).
  static Future<void> forgetJob(String jobId) async {
    await KeyStore.remove(jobId);
    await JobStore.delete(jobId);
    await _s.delete(key: _vaultKey(jobId));
  }
}
