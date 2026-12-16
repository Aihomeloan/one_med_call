import 'package:material_ui/material_ui.dart';
import '../data/job_store.dart';
import '../services/crew_service.dart';
import 'brand.dart';
import 'contact_tile.dart';
import 'invite_code_screen.dart';
import 'meeting_mode_screen.dart';
import 'paywall_screen.dart';

/// Administrator / Department Head: who's on the job, seats, codes waiting to be used,
/// and Replace / Remove / Renew.
class CrewScreen extends StatefulWidget {
  final JobInfo job;
  const CrewScreen({super.key, required this.job});

  @override
  State<CrewScreen> createState() => _CrewScreenState();
}

class _CrewScreenState extends State<CrewScreen> {
  late JobInfo _job = widget.job;
  JobStatus? _status;
  List<Member> _members = [];
  List<PendingInvite> _pending = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  bool get _isGc => _job.myRole == 'gc';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final snap = await CrewService.refresh(_job);
      final pending = await CrewService.pendingInvites(snap.job);
      if (!mounted) return;
      setState(() {
        _job = snap.job;
        _status = snap.status;
        _members = snap.members;
        _pending = pending;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyError(e);
      });
    }
  }

  /// A one-time team code to text to someone who isn't standing there.
  Future<void> _invite() async {
    await textACode(context, _job);
    _load();
  }

  /// Am I the one who pays for this job?
  bool get _isPayer {
    final me = _members.where((x) => x.isMe).toList();
    if (_status == null || me.isEmpty) return _isGc;
    return _status!.isPayer(me.first.memberId);
  }

  String _nm(Member m) => m.hasProfile ? m.contact.displayName : 'this person';

  /// Administrator: who runs things. Team ↔ Department Head ↔ Director.
  Future<void> _setRole(Member m, String role) async {
    final what = roleLabel(role);
    final ok = await _confirm(
      role == 'sub' ? 'Make ${_nm(m)} a team member?' : 'Make ${_nm(m)} a $what?',
      role == 'sub'
          ? '${_nm(m)} keeps everything on their phone but can\'t run the job '
              'anymore: no inviting, removing or Team Calls to everyone.'
          : role == 'gf'
              ? '${_nm(m)} can run their team: Meeting Mode, Team Calls, '
                  'clean-ups, and fixing or removing the people they bring in.'
              : '${_nm(m)} can run their whole group on this job: their '
                  'Department Heads and everyone they bring in.',
      role == 'sub' ? 'Make team member' : 'Make $what',
    );
    if (!ok) return;
    await _run(() async {
      await CrewService.setRole(_job, m.memberId, role);
      if (mounted) toast(context, '${_nm(m)} is now ${role == 'sub' ? 'a team member' : 'a $what'}.');
    });
  }

  /// The payer gives the lead to someone and stays on as Director.
  Future<void> _handOver(Member m) async {
    final ok = await _confirm(
      'Hand the lead to ${_nm(m)}?',
      '${_nm(m)} becomes the Administrator on this job and runs everything: people, '
          'access, the timeline. You stay on as Director and keep paying. '
          'You can take the lead back any time from the job screen.',
      'Hand over',
    );
    if (!ok) return;
    await _run(() async {
      await CrewService.handOver(_job, m.memberId);
      if (mounted) toast(context, '${_nm(m)} has the lead now.');
    });
  }

  Future<void> _meeting() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => MeetingModeScreen(job: _job)),
    );
    _load();
  }

  void _showCode(NewInvite inv) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => InviteCodeScreen(
        job: _job,
        display: inv.code.display,
        role: inv.role,
        slot: inv.slot,
        expiresAt: inv.expiresAt,
      ),
    ));
  }

  Future<bool> _confirm(String title, String body, String yes,
      {bool danger = false}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dc).pop(false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: danger ? Colors.redAccent : kGold,
              foregroundColor: danger ? Colors.white : Colors.black,
            ),
            onPressed: () => Navigator.of(dc).pop(true),
            child: Text(yes),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _run(Future<void> Function() task) async {
    setState(() => _busy = true);
    try {
      await task();
    } catch (e) {
      if (mounted) toast(context, friendlyError(e));
    }
    if (mounted) setState(() => _busy = false);
    await _load();
  }

  Future<void> _replace(Member m) async {
    final name = m.hasProfile ? m.contact.name : 'this person';
    final ok = await _confirm(
      'Replace $name?',
      '$name comes off the job and stops getting updates. You get a fresh '
          'one-time code for the same spot (${m.contact.trade.isEmpty ? roleLabel(m.role) : m.contact.trade}) '
          'to give the new person.',
      'Replace',
    );
    if (!ok) return;
    await _run(() async {
      final inv = await CrewService.removeMember(_job, m, replace: true);
      if (inv != null && mounted) _showCode(inv);
    });
  }

  Future<void> _remove(Member m) async {
    final name = m.hasProfile ? m.contact.name : 'this person';
    final ok = await _confirm(
      'Remove $name?',
      '$name stops getting updates for this job right away. What\'s already '
          'on their phone stays there. Their seat opens back up.',
      'Remove',
      danger: true,
    );
    if (!ok) return;
    await _run(() async {
      await CrewService.removeMember(_job, m);
      if (mounted) toast(context, '$name removed.');
    });
  }

  Future<void> _renew(PendingInvite p) async {
    final ok = await _confirm(
      'Renew this code?',
      'The old code stops working and you get a fresh one for the same spot '
          '(${p.slot.label}).',
      'Renew',
    );
    if (!ok) return;
    await _run(() async {
      final inv = await CrewService.renewInvite(_job, p);
      if (mounted) _showCode(inv);
    });
  }

  Future<void> _cancel(PendingInvite p) async {
    final ok = await _confirm(
      'Cancel this code?',
      'Nobody will be able to use it, and the seat opens back up.',
      'Cancel code',
      danger: true,
    );
    if (!ok) return;
    await _run(() => CrewService.cancelInvite(_job, p.lookupId));
  }

  /// The Administrator manages anyone; a Director or Department Head only
  /// their own team (people who joined with their code, and their team).
  bool _canManage(Member m) => CrewService.canManage(_job, _members, m);

  String _nameOf(String? id) {
    if (id == null) return 'nobody';
    for (final m in _members) {
      if (m.memberId == id) {
        return m.isMe ? 'you' : (m.hasProfile ? m.contact.displayName : roleLabel(m.role));
      }
    }
    return 'someone who left';
  }

  /// Administrator only: put someone under a different lead.
  Future<void> _move(Member m) async {
    final name = m.hasProfile ? m.contact.displayName : 'this person';
    // Leads they could go under (not themselves, not someone on their team).
    final leadOf = {for (final x in _members) x.memberId: x.leadId};
    bool underThem(String id) {
      var l = leadOf[id];
      final seen = <String>{};
      while (l != null && seen.add(l)) {
        if (l == m.memberId) return true;
        l = leadOf[l];
      }
      return false;
    }

    final choices = [
      for (final x in _members)
        if (isBossRole(x.role) && x.memberId != m.memberId && !underThem(x.memberId))
          x
    ];
    final pick = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: kPanel,
      builder: (sc) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            Text('Move $name to…',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text('Now on ${_nameOf(m.leadId)}\'s team. Their new lead can fix '
                'their info or take them off the job.',
                style: const TextStyle(color: Colors.white54, fontSize: 13)),
            const SizedBox(height: 8),
            for (final x in choices)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                    x.memberId == m.leadId ? Icons.check_circle : Icons.person_outline,
                    color: kGold),
                title: Text(x.isMe ? 'You' : (x.hasProfile ? x.contact.displayName : roleLabel(x.role))),
                subtitle: Text(roleLabel(x.role)),
                onTap: x.memberId == m.leadId
                    ? null
                    : () => Navigator.of(sc).pop(x.memberId),
              ),
          ],
        ),
      ),
    );
    if (pick == null) return;
    await _run(() async {
      await CrewService.setLead(_job, m.memberId, pick);
      if (mounted) toast(context, '$name is now on ${_nameOf(pick)}\'s team.');
    });
  }

  Future<void> _plans({String? reason}) async {
    final s = _status;
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => PaywallScreen(
        reason: reason,
        seatsNeeded: (s?.seatsUsed ?? 0) + 1,
        current: s?.plan,
      ),
    ));
    if (ok == true) _load();
  }

  Widget _seatsCard() {
    final s = _status;
    if (s == null) return const SizedBox.shrink();
    final isGc = _job.myRole == 'gc';
    final full = s.seatsLeft <= 0;
    final pct = s.seatLimit == 0 ? 0.0 : (s.seatsUsed / s.seatLimit).clamp(0.0, 1.0);

    // No plan yet: the Administrator starts the free trial before inviting anyone.
    if (s.needsPlan) {
      return panelCard(
        border: kGold,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Start your free 7-day trial',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              const Text(
                'Pick how many people you need. Seats are shared across all '
                'your jobs. Nothing is charged for 7 days.',
                style: TextStyle(color: Colors.white70, height: 1.4),
              ),
              const SizedBox(height: 12),
              if (isGc)
                FilledButton.icon(
                  onPressed: () => _plans(reason: 'Invite your team'),
                  icon: const Icon(Icons.rocket_launch_outlined),
                  label: const Text('See plans'),
                  style: FilledButton.styleFrom(
                      backgroundColor: kGold, foregroundColor: Colors.black),
                )
              else
                const Text('Ask the Administrator to start a plan.',
                    style: TextStyle(color: Colors.white54)),
            ],
          ),
        ),
      );
    }

    final plan = s.plan;
    return panelCard(
      border: kGold.withValues(alpha: 0.5),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.event_seat_outlined, color: kGold),
                const SizedBox(width: 8),
                Text('${s.seatsUsed} of ${s.seatLimit} seats used',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold)),
                const Spacer(),
                Text(full ? 'Full' : '${s.seatsLeft} left',
                    style: TextStyle(
                        color: full ? Colors.redAccent : Colors.white60)),
              ],
            ),
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: pct,
              minHeight: 6,
              borderRadius: BorderRadius.circular(6),
              color: full ? Colors.redAccent : kGold,
              backgroundColor: kLine,
            ),
            const SizedBox(height: 6),
            Text(
              plan != null
                  ? '${plan.seats}-seat plan${plan.status == 'trial' ? ' · free trial' : ''} · '
                      'shared across all your jobs. Codes waiting to be used hold a seat.'
                  : 'Codes waiting to be used hold a seat. The Administrator is free.',
              style: const TextStyle(color: Colors.white38, fontSize: 12),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: !full && !_busy ? _invite : null,
                    icon: const Icon(Icons.sms_outlined),
                    label: const Text('Text a code'),
                    style: FilledButton.styleFrom(
                      backgroundColor: kGold,
                      foregroundColor: Colors.black,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: !full && !_busy ? _meeting : null,
                    icon: const Icon(Icons.qr_code_2),
                    label: const Text('Meeting Mode'),
                  ),
                ),
              ],
            ),
            if (isGc) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton.icon(
                  onPressed: () => _plans(
                      reason: full ? 'You\'re out of seats' : 'Change your plan'),
                  icon: Icon(full ? Icons.upgrade : Icons.tune,
                      color: kGold, size: 18),
                  label: Text(full ? 'Upgrade for more seats' : 'Plans',
                      style: const TextStyle(color: kGold)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _memberTile(Member m) {
    final manage = _canManage(m);
    return ContactTile(
      contact: m.contact,
      isMe: m.isMe,
      trailing: manage
          ? PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, color: Colors.white54),
              onSelected: (v) {
                if (v == 'replace') _replace(m);
                if (v == 'remove') _remove(m);
                if (v == 'move') _move(m);
                if (v == 'lead') _handOver(m);
                if (v.startsWith('role:')) _setRole(m, v.substring(5));
              },
              itemBuilder: (_) => [
                if (_isGc && m.memberId != _status?.payerId) ...[
                  for (final r in const ['gf', 'super', 'sub'])
                    if (r != m.role)
                      PopupMenuItem(
                        value: 'role:$r',
                        child: ListTile(
                          leading: Icon(
                              r == 'sub' ? Icons.person_outline : Icons.admin_panel_settings_outlined,
                              color: kGold),
                          title: Text(r == 'sub' ? 'Make team member' : 'Make ${roleLabel(r)}'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                ],
                if (_isGc && _isPayer)
                  const PopupMenuItem(
                    value: 'lead',
                    child: ListTile(
                      leading: Icon(Icons.workspace_premium_outlined, color: kGold),
                      title: Text('Hand over the lead'),
                      subtitle: Text('They run the job, you keep paying'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                if (_isGc)
                  const PopupMenuItem(
                    value: 'move',
                    child: ListTile(
                      leading: Icon(Icons.account_tree_outlined, color: kGold),
                      title: Text('Move to another lead'),
                      subtitle: Text('They scanned the wrong code'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                const PopupMenuItem(
                  value: 'replace',
                  child: ListTile(
                    leading: Icon(Icons.swap_horiz, color: kGold),
                    title: Text('Replace'),
                    subtitle: Text('New code for this spot'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'remove',
                  child: ListTile(
                    leading: Icon(Icons.person_remove_outlined,
                        color: Colors.redAccent),
                    title: Text('Remove from job'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            )
          : null,
    );
  }

  Widget _pendingTile(PendingInvite p) {
    return panelCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.hourglass_top, size: 18, color: Colors.white54),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(p.slot.label,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
                pill(roleShort(p.role), color: Colors.white54),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${p.slot.note.isEmpty ? 'Waiting to be used' : p.slot.note} · '
              'expires ${fmtUntil(p.expiresAt)}',
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
            Row(
              children: [
                if (p.code != null)
                  TextButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => InviteCodeScreen(
                          job: _job,
                          display: p.code!,
                          role: p.role,
                          slot: p.slot,
                          expiresAt: p.expiresAt,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.qr_code, size: 18, color: kGold),
                    label: const Text('Show',
                        style: TextStyle(color: Colors.white)),
                  ),
                TextButton.icon(
                  onPressed: _busy ? null : () => _renew(p),
                  icon: const Icon(Icons.autorenew, size: 18, color: kGold),
                  label:
                      const Text('Renew', style: TextStyle(color: Colors.white)),
                ),
                TextButton.icon(
                  onPressed: _busy ? null : () => _cancel(p),
                  icon: const Icon(Icons.close,
                      size: 18, color: Colors.redAccent),
                  label: const Text('Cancel',
                      style: TextStyle(color: Colors.white)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Team'),
        actions: [homeButton(context)],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                children: [
                  if (_busy) const LinearProgressIndicator(color: kGold),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(_error!,
                          style: const TextStyle(color: Colors.redAccent)),
                    ),
                  _seatsCard(),
                  sectionLabel('On the job (${_members.length})'),
                  for (final m in _members) _memberTile(m),
                  if (_pending.isNotEmpty) ...[
                    sectionLabel('Codes waiting (${_pending.length})'),
                    for (final p in _pending) _pendingTile(p),
                  ],
                ],
              ),
            ),
    );
  }
}
