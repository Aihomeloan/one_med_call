import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../data/contacts.dart';
import '../data/job_orders.dart';
import '../data/job_store.dart';
import '../data/profile.dart';
import '../core/key_store.dart';
import '../services/crew_service.dart';
import '../services/feed_service.dart';
import '../services/job_service.dart';
import 'brand.dart';
import 'ask_trade_screen.dart';
import 'cleanup_calls_screen.dart';
import 'contact_tile.dart';
import 'crew_call_screen.dart';
import 'crew_screen.dart';
import 'edit_job_screen.dart';
import 'invite_code_screen.dart';
import 'job_contacts_screen.dart';
import 'job_feed_screen.dart';
import 'job_timeline.dart';
import 'meeting_mode_screen.dart';
import 'paywall_screen.dart';
import 'onsite_screen.dart';

/// The job's home: countdown, quick buttons (Contacts, Team, Invite,
/// Meeting Mode), roles and areas. Pops with true if the job list changed.
class JobHomeScreen extends StatefulWidget {
  final JobInfo job;
  const JobHomeScreen({super.key, required this.job});

  @override
  State<JobHomeScreen> createState() => _JobHomeScreenState();
}

class _JobHomeScreenState extends State<JobHomeScreen> {
  late JobInfo _job = widget.job;
  JobStatus? _status;
  int _people = 0;
  List<CrewContact> _crew = []; // app users on this job
  String _meId = '';
  int _unread = 0;
  int _changeOrders = 0;
  int _workOrders = 0;
  String _myTrade = '';
  List<CleanupCall> _cleanups = [];
  bool _busy = false;
  bool _syncing = true;
  String? _offJob; // set when this phone was removed / job deleted

  @override
  void initState() {
    super.initState();
    ProfileStore.load().then((p) {
      if (mounted && p != null) setState(() => _myTrade = p.trade);
    });
    // Last known team, so the role chips work with no signal.
    ContactCache.load(_job.jobId).then((c) {
      if (mounted && _crew.isEmpty) setState(() => _crew = c);
    });
    KeyStore.load(_job.jobId).then((k) {
      if (mounted && k != null) setState(() => _meId = k.memberId);
    });
    _sync();
  }

  Future<void> _sync() async {
    setState(() => _syncing = true);
    try {
      final snap = await CrewService.refresh(_job);
      if (!mounted) return;
      setState(() {
        _job = snap.job;
        _status = snap.status;
        _people = snap.members.length;
        _crew = [for (final m in snap.members) m.contact];
        _offJob = null;
      });
      try {
        final calls = await CleanupService.list(_job);
        if (mounted) setState(() => _cleanups = calls);
      } catch (_) {}
      final st = await FeedService.sync(_job);
      final me = (await KeyStore.load(_job.jobId))?.memberId ?? '';
      final orders = OrderBook.visible(OrderBook.build(
          _job.orders, st.items, {for (final c in _crew) c.id: c}));
      if (mounted) {
        setState(() {
          _unread = FeedService.unread(st, me);
          _changeOrders = orders.where((o) => o.isChange).length;
          _workOrders = orders.length - _changeOrders;
        });
      }
    } catch (e) {
      final s = e.toString();
      if (mounted && (s.contains('not_a_member') || s.contains('job_gone'))) {
        setState(() => _offJob = friendlyError(e));
      }
    }
    if (mounted) setState(() => _syncing = false);
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    _sync();
  }

  /// Pays for this job? (The Administrator, unless they handed the lead over.)
  bool get _isPayer =>
      _status == null ? _job.myRole == 'gc' : _status!.isPayer(_meId);

  /// The payer handed the lead to someone: show who, and Take back.
  Widget? _handedBanner() {
    final s = _status;
    if (s == null || _offJob != null || s.payerId == null) return null;
    if (s.payerId != _meId || _job.myRole == 'gc') return null;
    final lead = _crew.where((c) => c.role == 'gc').toList();
    final name = lead.isEmpty ? 'someone' : lead.first.displayName;
    return panelCard(
      border: kGold.withValues(alpha: 0.6),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('👑 $name has the lead on this job',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            const Text(
              'You still pay for it and you\'re on as Director. Take the '
              'lead back any time.',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _takeBack,
              icon: const Icon(Icons.undo, color: kGold),
              label: const Text('Take back the lead'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _takeBack() async {
    try {
      await CrewService.takeBack(_job);
      if (mounted) toast(context, 'You have the lead again.');
      await _sync();
    } catch (e) {
      if (mounted) toast(context, friendlyError(e));
    }
  }

  /// The owner's timeline: end date, extend, finish, reopen.
  Future<void> _timeline() async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => JobTimelineScreen(job: _job, status: _status),
    ));
    if (changed == true) _sync();
  }

  /// Owner heads-up: the job ends within a week, or it's past its end date.
  Widget? _endingBanner() {
    if (_job.myRole != 'gc' || _offJob != null) return null;
    final left = daysToEnd(_status);
    if (left == null || left > 7) return null;
    final msg = left > 1
        ? 'This job ends in $left days (${fmtDate(_status!.endsAt!)}).'
        : left == 1
            ? 'This job ends tomorrow.'
            : left == 0
                ? 'This job ends today.'
                : 'This job is past its end date (${fmtDate(_status!.endsAt!)}). '
                    'It keeps running until you finish it.';
    return panelCard(
      border: kGold,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('📅 $msg', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            Row(
              children: [
                FilledButton(
                  onPressed: _timeline,
                  style: FilledButton.styleFrom(
                      backgroundColor: kGold, foregroundColor: Colors.black),
                  child: const Text('Extend'),
                ),
                const SizedBox(width: 10),
                OutlinedButton(
                  onPressed: _timeline,
                  child: const Text('Finish job'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Everyone: the Administrator who paid left or deleted the job. Read-only until
  /// GoldenApexApps hands it to someone on it, or it's deleted.
  Widget _heldBanner() => panelCard(
        border: Colors.orangeAccent,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('⏸ This job is on hold',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text(
                'The Administrator left the job, so it\'s read-only for now. '
                'GoldenApexApps can hand it to someone on the job. If no one '
                'takes it over, it\'s deleted on ${fmtDate(_status!.heldUntil!)}.',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => _emailUs(
                  'Take over a job on hold',
                  'I\'m on this job and would like to take it over as the Administrator.',
                ),
                icon: const Icon(Icons.mail_outline, color: kGold),
                label: const Text('Ask to take over this job'),
              ),
            ],
          ),
        ),
      );

  /// Email GoldenApexApps with this job's reference numbers filled in.
  Future<void> _emailUs(String subject, String note) async {
    const to = 'info@goldenapexapps.com';
    final body = [
      note,
      '',
      'Job: ${_job.name}',
      'Job ref: ${_job.jobId}',
      'Your ref: $_meId',
      '',
      '(Please keep the refs. They let us find the job without reading it.)',
    ].join('\n');
    final s = '1MedCall: $subject';
    final uri = Uri.parse('mailto:$to?subject=${Uri.encodeComponent(s)}'
        '&body=${Uri.encodeComponent(body)}');
    var opened = false;
    try {
      opened = await launchUrl(uri);
    } catch (_) {}
    if (!opened && mounted) {
      await Clipboard.setData(ClipboardData(text: '$s\n\n$body'));
      if (mounted) {
        toast(context, 'No mail app found. It\'s copied: paste it into an email to $to.');
      }
    }
  }

  /// Everyone: the owner finished this job; it's read-only now.
  Widget _finishedBanner() => panelCard(
        border: Colors.white24,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('✅ Job finished ${fmtDate(_status!.finishedAt!)}',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text(
                _job.myRole == 'gc'
                    ? 'Read-only for everyone, and the seats are free for your '
                        'other jobs. You can reopen it for 90 days.'
                    : 'Everything stays on your phone to look back on. No new '
                        'posts or alerts.',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              if (_job.myRole == 'gc') ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _timeline,
                  icon: const Icon(Icons.replay, color: kGold),
                  label: const Text('Reopen'),
                ),
              ],
            ],
          ),
        ),
      );

  Future<void> _editJob() async {
    final j = await Navigator.of(context).push<JobInfo>(
      MaterialPageRoute(builder: (_) => EditJobScreen(job: _job)),
    );
    if (j != null && mounted) setState(() => _job = j);
  }

  /// "3:15 PM Mon–Thu · 2:45 PM Fri" for the switched-on clean-up calls.
  String? _cleanupLine() {
    final on = _cleanups.where((c) => c.enabled).toList();
    if (on.isEmpty) return null;
    return on
        .map((c) => '${cleanupTime(c.minute)} ${cleanupDays(c.days)}')
        .join(' · ');
  }

  String? _startLine(JobInfo j) {
    final s = j.startDate;
    if (s == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(s.year, s.month, s.day);
    final d = day.difference(today).inDays;
    if (d > 1) return 'Starts in $d days · ${fmtDate(s)}';
    if (d == 1) return 'Starts tomorrow · ${fmtDate(s)}';
    if (d == 0) return 'Starts today';
    return 'Started ${fmtDate(s)} · day ${-d + 1}';
  }

  Future<void> _forget() async {
    await CrewService.forgetJob(_job.jobId);
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => AlertDialog(
        title: const Text('Delete this job?'),
        content: const Text(
            'The job closes for everyone on it. If others are on it, it\'s '
            'held read-only for 30 days in case someone needs to take it over, '
            'then deleted from the relay.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dc).pop(false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(dc).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await JobService.deleteJob(_job);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        toast(context, friendlyError(e));
      }
    }
  }

  // ── Who's on each role ────────────────────────────────────────────

  static String _norm(String t) => t.trim().toLowerCase();

  /// Everyone on the job: app users first, then hand-added contacts.
  List<CrewContact> get _everyone {
    final seen = <String>{};
    return [
      for (final c in [..._crew, ..._job.contacts])
        if (seen.add(c.id)) c,
    ];
  }

  /// People whose role is [role], plus anyone who works under one of them.
  List<CrewContact> _onTrade(String trade) {
    final t = _norm(trade);
    if (t.isEmpty) return [];
    final all = _everyone;
    final direct = [for (final c in all) if (_norm(c.trade) == t) c];
    final ids = {for (final c in direct) c.id};
    final under = [
      for (final c in all)
        if (!ids.contains(c.id) &&
            c.worksUnderId.isNotEmpty &&
            ids.contains(c.worksUnderId))
          c,
    ];
    final list = [...direct, ...under];
    list.sort((a, b) {
      final r = roleRank(a.role).compareTo(roleRank(b.role));
      return r != 0
          ? r
          : a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return list;
  }

  Future<void> _ask(String trade, List<CrewContact> onApp) async {
    final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => AskTradeScreen(job: _job, trade: trade, people: onApp),
    ));
    if (sent == true && mounted) {
      toast(context, 'Sent to $trade. Answers show in the Job Feed.');
      _sync();
    }
  }

  void _showTrade(String trade) {
    final people = _onTrade(trade);
    final boss = _job.isBoss && _offJob == null;
    // People on the app in this role (not hand-added contacts, not you):
    // they're the ones a question can go to.
    final onApp = [
      for (final c in people)
        if (!c.manual && c.id.isNotEmpty && c.id != _meId) c,
    ];
    final canAsk = _offJob == null && !(_status?.paused ?? false);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: kPanel,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (sc) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: people.length > 2 ? 0.7 : 0.45,
        minChildSize: 0.3,
        maxChildSize: 0.95,
        builder: (_, ctl) => ListView(
          controller: ctl,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 30),
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Icon(Icons.medical_services_outlined, color: kGold),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(trade,
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold)),
                ),
                pill(people.length == 1 ? '1 person' : '${people.length} people'),
              ],
            ),
            const SizedBox(height: 4),
            const Text('Working this role on this job',
                style: TextStyle(color: Colors.white54, fontSize: 13)),
            const SizedBox(height: 12),
            if (canAsk && onApp.isNotEmpty) ...[
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: kGold,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                onPressed: () {
                  Navigator.of(sc).pop();
                  _ask(trade, onApp);
                },
                icon: const Icon(Icons.help_outline),
                label: Text('Ask $trade a question'),
              ),
              const SizedBox(height: 4),
              Text(
                onApp.length == 1
                    ? 'Only that 1 person gets the alert.'
                    : 'Only these ${onApp.length} people get the alert.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white38, fontSize: 12),
              ),
              const SizedBox(height: 12),
            ] else if (canAsk && people.isNotEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'No one else in this role is on the app yet. Call or text them below.',
                  style: TextStyle(color: Colors.white38, fontSize: 12),
                ),
              ),
            if (people.isEmpty) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'No one is listed for this role yet. When someone joins '
                  'with this role, or is added as a contact with it, they '
                  'show up here.',
                  style: TextStyle(color: Colors.white60, height: 1.4),
                ),
              ),
              if (boss)
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(sc).pop();
                        _open(JobContactsScreen(job: _job));
                      },
                      icon: const Icon(Icons.contacts_outlined),
                      label: const Text('Add a contact'),
                    ),
                  ],
                ),
            ] else
              for (final c in people)
                ContactTile(
                  contact: c,
                  isMe: c.id == _meId,
                ),
          ],
        ),
      ),
    );
  }

  Widget _tradeChip(String t) {
    final n = _onTrade(t).length;
    final mine = _myTrade.isNotEmpty && _norm(_myTrade) == _norm(t);
    return ActionChip(
      onPressed: () => _showTrade(t),
      visualDensity: VisualDensity.compact,
      side: BorderSide(
          color: mine ? kGold : (n > 0 ? kGold.withValues(alpha: 0.4) : kLine)),
      avatar: n > 0
          ? CircleAvatar(
              backgroundColor: kGold,
              child: Text('$n',
                  style: const TextStyle(
                      color: Colors.black,
                      fontSize: 11,
                      fontWeight: FontWeight.bold)),
            )
          : null,
      label: Text(t, style: const TextStyle(fontSize: 12)),
    );
  }

  Widget _tile(IconData icon, String label, String sub, VoidCallback onTap,
          {bool gold = false}) =>
      Expanded(
        child: panelCard(
          border: gold ? kGold.withValues(alpha: 0.6) : null,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
            child: Column(
              children: [
                Icon(icon, color: kGold, size: 30),
                const SizedBox(height: 8),
                Text(label,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 2),
                Text(sub,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white54, fontSize: 12)),
              ],
            ),
          ),
        ),
      );

  String? _phaseLine(JobInfo j) {
    final p = j.currentPhase;
    if (p == null) return null;
    if (p.status() == 'now') {
      final d = p.daysLeft;
      if (d == null) return '📍 Now: ${p.name}';
      if (d == 0) return '📍 Now: ${p.name} · finishes today';
      if (d < 0) return '📍 Now: ${p.name} · ${-d} days past finish';
      return '📍 Now: ${p.name} · $d days left';
    }
    return p.start == null
        ? '⏭ Next: ${p.name}'
        : '⏭ Next: ${p.name} starts ${fmtDate(p.start!)}';
  }

  Widget _phaseCard(JobPhase p, int i, JobPhase? current) {
    final st = p.status();
    final isCurrent = current?.id == p.id;
    final mine = _myTrade.isNotEmpty &&
        (p.trades.isEmpty || p.trades.contains(_myTrade));
    final (label, color) = switch (st) {
      'done' => ('Done ✓', Colors.white38),
      'now' => ('NOW', kGold),
      _ => (isCurrent ? 'Up next' : 'Later', Colors.white54),
    };
    final dates = (p.start == null && p.finish == null)
        ? ''
        : '${p.start == null ? '?' : fmtDate(p.start!)} → ${p.finish == null ? '?' : fmtDate(p.finish!)}';
    return panelCard(
      border: isCurrent ? kGold : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: st == 'done' ? kLine : kGold,
                  child: Text('${i + 1}',
                      style: TextStyle(
                          color: st == 'done' ? Colors.white54 : Colors.black,
                          fontSize: 12,
                          fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(p.name,
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: st == 'done' ? Colors.white54 : Colors.white)),
                ),
                pill(label, color: color),
              ],
            ),
            if (dates.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(dates,
                  style: const TextStyle(color: Colors.white60, fontSize: 12)),
            ],
            if (p.areas.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(p.areas.join(' → '),
                  style: const TextStyle(fontSize: 13, height: 1.35)),
            ],
            if (p.trades.isNotEmpty || mine) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (mine && st != 'done')
                    pill('Your role works this', icon: Icons.medical_services_outlined),
                  for (final t in p.trades)
                    pill(t,
                        color: t == _myTrade ? kGold : Colors.white54),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _plans() async {
    if (_job.myRole != 'gc') {
      toast(context, 'Ask the Administrator to start a plan.');
      return;
    }
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => PaywallScreen(
        reason: (_status?.paused ?? false)
            ? 'Renew to keep this job running'
            : 'Invite your team',
        seatsNeeded: (_status?.seatsUsed ?? 0) + 1,
        current: _status?.plan,
      ),
    ));
    if (ok == true) _sync();
  }

  Widget _pausedBanner() => panelCard(
        border: Colors.redAccent,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('This job is paused',
                  style: TextStyle(
                      color: Colors.redAccent, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text(
                _isPayer
                    ? 'Your plan ended, so no new posts, alerts or people. '
                        'Everything already here stays on every phone. Renew '
                        'to pick up right where you left off.'
                    : 'The Administrator\'s plan needs renewing. Everything already here '
                        'stays on your phone.',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              if (_isPayer) ...[
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: _plans,
                  style: FilledButton.styleFrom(
                      backgroundColor: kGold, foregroundColor: Colors.black),
                  child: const Text('Renew plan'),
                ),
              ],
            ],
          ),
        ),
      );

  Widget _offJobBanner() => panelCard(
        border: Colors.redAccent,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_offJob!,
                  style: const TextStyle(
                      color: Colors.redAccent, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              const Text(
                'You won\'t get new updates for this job. What\'s already on '
                'your phone stays until you remove it.',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _forget,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Remove from my phone'),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final j = _job;
    final d = j.daysToMoveIn;
    final boss = j.isBoss && _offJob == null;
    final seats = _status == null
        ? '${j.seatLimit} seats'
        : '${_status!.seatsUsed}/${_status!.seatLimit} seats';
    return Scaffold(
        appBar: AppBar(
          title: Text(j.name),
          actions: [
            homeButton(context),
            PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'edit') _editJob();
                  if (v == 'timeline') _timeline();
                  if (v == 'delete') _delete();
                  if (v == 'help') {
                    _emailUs('Help with a job',
                        'Tell us what\'s going on (for example, a lead left or '
                        'won\'t hand over the job):');
                  }
                },
                itemBuilder: (_) => [
                  if (boss)
                  const PopupMenuItem(
                    value: 'edit',
                    child: ListTile(
                      leading: Icon(Icons.edit_outlined, color: kGold),
                      title: Text('Edit job'),
                      subtitle: Text('Name, dates, roles, areas'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  if (j.myRole == 'gc')
                    const PopupMenuItem(
                      value: 'timeline',
                      child: ListTile(
                        leading: Icon(Icons.date_range, color: kGold),
                        title: Text('Job timeline'),
                        subtitle: Text('End date, extend, finish'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  if (_isPayer)
                  const PopupMenuItem(
                    value: 'delete',
                    child: ListTile(
                      leading:
                          Icon(Icons.delete_outline, color: Colors.redAccent),
                      title: Text('Delete job'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'help',
                    child: ListTile(
                      leading: Icon(Icons.support_agent, color: kGold),
                      title: Text('Help from GoldenApexApps'),
                      subtitle: Text('A lead left, a dispute…'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
              ),
          ],
        ),
        body: _busy
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _sync,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                  children: [
                    if (_syncing)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: LinearProgressIndicator(color: kGold, minHeight: 2),
                      ),
                    if (_offJob != null) _offJobBanner(),
                    if (_offJob == null && (_status?.held ?? false))
                      _heldBanner(),
                    if (_offJob == null && (_status?.finished ?? false))
                      _finishedBanner(),
                    if (_offJob == null &&
                        !(_status?.finished ?? false) &&
                        (_status?.paused ?? false))
                      _pausedBanner(),
                    if (_endingBanner() != null) _endingBanner()!,
                    if (_handedBanner() != null) _handedBanner()!,
                    InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: boss ? _editJob : null,
                      child: Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: kPanel,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: kGold.withValues(alpha: 0.5)),
                      ),
                      child: Column(
                        children: [
                          Text(
                            d == null ? '—' : '${d < 0 ? 0 : d}',
                            style: const TextStyle(
                                color: kGold,
                                fontSize: 44,
                                fontWeight: FontWeight.bold),
                          ),
                          Text(
                            d == null
                                ? 'No move-in date set'
                                : 'days to client move-in · ${fmtDate(j.moveIn!)}',
                            style: const TextStyle(color: Colors.white70),
                          ),
                          if (_phaseLine(j) != null) ...[
                            const SizedBox(height: 6),
                            Text(_phaseLine(j)!,
                                style: const TextStyle(
                                    color: kGold,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600)),
                          ],
                          if (_cleanupLine() != null) ...[
                            const SizedBox(height: 4),
                            Text('🧹 Clean-up ${_cleanupLine()!}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    color: Color(0xFFFFA726), fontSize: 13)),
                          ],
                          if (_startLine(j) != null) ...[
                            const SizedBox(height: 4),
                            Text(_startLine(j)!,
                                style: const TextStyle(
                                    color: Colors.white54, fontSize: 13)),
                          ],
                          if (_status != null) ...[
                            const SizedBox(height: 4),
                            GestureDetector(
                              onTap: j.myRole == 'gc' ? _timeline : null,
                              child: Text(timelineLine(j, _status),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                      color: Colors.white70, fontSize: 13)),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              pill('You: ${roleLabel(j.myRole)}'),
                              if (boss) ...[
                                const SizedBox(width: 8),
                                pill('Tap to edit', icon: Icons.edit,
                                    color: Colors.white54),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        _tile(
                            _unread > 0
                                ? Icons.mark_chat_unread_outlined
                                : Icons.forum_outlined,
                            'Job Feed',
                            _unread > 0
                                ? '$_unread new'
                                : 'Updates · Got it',
                            () => _open(JobFeedScreen(job: _job)),
                            gold: true),
                        const SizedBox(width: 10),
                        _tile(Icons.contacts_outlined, 'Contacts',
                            _people > 0 ? '$_people on the app' : 'Call · Text · Email',
                            () => _open(JobContactsScreen(job: _job))),
                      ],
                    ),
                    Row(
                      children: [
                        _tile(
                            Icons.how_to_reg_outlined,
                            'I\'m On The Job',
                            'Check in when you start work',
                            () => _open(OnSiteScreen(
                                job: _job,
                                finished: (_status?.finished ?? false) ||
                                    (_status?.held ?? false))),
                            gold: true),
                      ],
                    ),
                    if (boss)
                      Row(
                        children: [
                          _tile(Icons.local_shipping_outlined, 'Team Call',
                              'Send people to a job',
                              () => _open(CrewCallScreen(job: _job))),
                          const SizedBox(width: 10),
                          _tile(Icons.groups_outlined, 'Team', seats,
                              () => _open(CrewScreen(job: _job))),
                        ],
                      ),
                    if (boss)
                      Row(
                        children: [
                          _tile(
                              Icons.sms_outlined,
                              'Text a code',
                              (_status?.needsPlan ?? false)
                                  ? 'Start free trial'
                                  : 'For someone not here',
                              () => (_status?.needsPlan ?? false)
                                  ? _plans()
                                  : textACode(context, _job).then((_) => _sync())),
                          const SizedBox(width: 10),
                          _tile(Icons.qr_code_2, 'Meeting Mode',
                              'QR for the whole team',
                              () => (_status?.needsPlan ?? false)
                                  ? _plans()
                                  : _open(MeetingModeScreen(job: _job))),
                        ],
                      ),
                    if (boss)
                      Row(
                        children: [
                          _tile(
                              Icons.cleaning_services_outlined,
                              'Clean-up calls',
                              _cleanupLine() ?? 'Set a daily clean-up time',
                              () => _open(CleanupCallsScreen(job: _job))),
                        ],
                      ),
                    if (j.address.isNotEmpty) ...[
                      sectionLabel('Address'),
                      Text(j.address),
                    ],
                    sectionLabel('Roles on this job (${j.trades.length})'),
                    if (j.trades.isNotEmpty)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text('Tap a role to see who\'s on it',
                            style:
                                TextStyle(color: Colors.white38, fontSize: 12)),
                      ),
                    if (j.trades.isEmpty)
                      const Text('Waiting for job details from the Administrator…',
                          style: TextStyle(color: Colors.white38))
                    else
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final t in j.trades) _tradeChip(t),
                        ],
                      ),
                    if (j.phases.isNotEmpty) ...[
                      sectionLabel('Phases'),
                      for (var i = 0; i < j.phases.length; i++)
                        _phaseCard(j.phases[i], i, j.currentPhase),
                    ],
                    if (j.phases.isEmpty || j.areas.isNotEmpty)
                      sectionLabel(j.phases.isEmpty
                          ? 'Areas, in task'
                          : 'Other areas'),
                    if (j.areas.isEmpty && j.phases.isEmpty)
                      const Text('No areas yet',
                          style: TextStyle(color: Colors.white38))
                    else
                      for (var i = 0; i < j.areas.length; i++)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            radius: 12,
                            backgroundColor: kGold,
                            child: Text('${i + 1}',
                                style: const TextStyle(
                                    color: Colors.black,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold)),
                          ),
                          title: Text(j.areas[i]),
                        ),
                    const SizedBox(height: 28),
                  ],
                ),
              ),
    );
  }
}
