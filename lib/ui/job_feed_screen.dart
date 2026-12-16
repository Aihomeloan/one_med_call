import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/key_store.dart';
import '../data/contacts.dart';
import '../data/feed_store.dart';
import '../data/job_store.dart';
import '../services/crew_service.dart';
import '../services/feed_service.dart';
import '../services/push_service.dart';
import 'brand.dart';
import 'crew_call_screen.dart';
import 'feed_trash_screen.dart';

class _TypeStyle {
  final String label;
  final IconData icon;
  final Color color;
  const _TypeStyle(this.label, this.icon, this.color);
}

const _styles = {
  FeedType.update: _TypeStyle('Update', Icons.campaign_outlined, kGold),
  FeedType.question: _TypeStyle('Question', Icons.help_outline, Color(0xFF4FC3F7)),
  FeedType.blocked: _TypeStyle('Blocked', Icons.block, Colors.redAccent),
  FeedType.done: _TypeStyle('Done', Icons.check_circle_outline, Color(0xFF66BB6A)),
  FeedType.cleanup:
      _TypeStyle('Clean-up', Icons.cleaning_services_outlined, Color(0xFFFFA726)),
  FeedType.allTrades: _TypeStyle('All Staff', Icons.campaign, kGold),
};

/// The job's message board: updates, questions, blocked, done, All Staff
/// Updates with "Got it", and Team Calls.
class JobFeedScreen extends StatefulWidget {
  final JobInfo job;
  const JobFeedScreen({super.key, required this.job});

  @override
  State<JobFeedScreen> createState() => _JobFeedScreenState();
}

class _JobFeedScreenState extends State<JobFeedScreen> {
  late JobInfo _job = widget.job;
  String _me = '';
  Map<String, CrewContact> _people = {};
  List<FeedPost> _posts = [];
  int _trashCount = 0;
  Set<String> _muted = {};
  String _type = FeedType.update;
  String _area = '';
  String _cleanTrade = ''; // which role a 🧹 clean-up is for
  final _text = TextEditingController();
  bool _sending = false;
  bool _loading = true;
  String? _note;
  Timer? _poll;
  StreamSubscription<String>? _pings;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _pings?.cancel();
    _text.dispose();
    FeedService.markSeen(_job.jobId);
    super.dispose();
  }

  /// Who may delete / close a post: the person who posted it, or the Administrator /
  /// Director / Department Head.
  bool _canManage(String who, FeedItem post) {
    if (who == post.senderId) return true;
    final r = _people[who]?.role;
    return r != null && isBossRole(r);
  }

  bool _iCanManage(FeedItem post) => _canManage(_me, post);

  List<FeedPost> _build(FeedState st) {
    _trashCount = FeedService.trash(st, canManage: _canManage).length;
    _muted = {...st.muted};
    return FeedService.posts(st, canManage: _canManage)
        .where((p) => !_muted.contains(p.item.senderId))
        .toList();
  }

  bool _isBossMember(String memberId) {
    final r = _people[memberId]?.role;
    return r != null && isBossRole(r);
  }

  static const _reasons = [
    'Harassment or threats',
    'Unsafe or dangerous',
    'Offensive or inappropriate',
    'Spam',
    'Something else',
  ];

  /// ⚑ Report a post: flags it to the Administrator / Supers / GFs on the job, and can
  /// email that one post to GoldenApexApps. Nothing else leaves the lock.
  Future<void> _report(FeedPost p) async {
    var reason = _reasons.first;
    var email = true;
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (dc, setD) => AlertDialog(
          title: const Text('Report this post'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Why?', style: TextStyle(color: Colors.white70)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final r in _reasons)
                      ChoiceChip(
                        label: Text(r, style: const TextStyle(fontSize: 12)),
                        selected: reason == r,
                        onSelected: (_) => setD(() => reason = r),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: note,
                  maxLines: 2,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Anything to add? (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  value: email,
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  activeColor: kGold,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Also email this post to GoldenApexApps'),
                  onChanged: (v) => setD(() => email = v ?? false),
                ),
                const Text(
                  'The Administrator, Directors and Department Heads on this job get '
                  'an alert and see the report.',
                  style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.4),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(dc).pop(false),
                child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
              onPressed: () => Navigator.of(dc).pop(true),
              child: const Text('Report'),
            ),
          ],
        ),
      ),
    );
    final extra = note.text.trim();
    // Let the dialog finish closing before letting go of the text box.
    Future.delayed(const Duration(seconds: 1), note.dispose);
    if (ok != true) return;
    try {
      await _send({
        't': FeedType.report,
        'ref': p.item.seq,
        'reason': reason,
        if (extra.isNotEmpty) 'note': extra,
      }, done: 'Reported. The people running the job were told.');
    } catch (_) {
      return;
    }
    if (email) await _emailReport(p, reason, extra);
    if (!mounted) return;
    if (!_isBossMember(p.item.senderId)) _offerMute(p);
  }

  Future<void> _emailReport(FeedPost p, String reason, String extra) async {
    const to = 'info@goldenapexapps.com';
    final i = p.item;
    final body = [
      '1MedCall post report',
      'Reason: $reason',
      if (extra.isNotEmpty) 'Note: $extra',
      '',
      'Job: ${_job.name}',
      'Job ref: ${_job.jobId}',
      'Posted by: ${_who(i.senderId)}',
      'Poster ref: ${i.senderId}',
      'Post #: ${i.seq}',
      'When: ${fmtWhen(i.time)}',
      '',
      _postBody(p),
    ].join('\n');
    final subject = '1MedCall report: $reason';
    final uri = Uri.parse('mailto:$to?subject=${Uri.encodeComponent(subject)}'
        '&body=${Uri.encodeComponent(body)}');
    var opened = false;
    try {
      opened = await launchUrl(uri);
    } catch (_) {}
    if (!opened && mounted) {
      await Clipboard.setData(ClipboardData(text: '$subject\n\n$body'));
      if (mounted) {
        toast(context, 'No mail app found. The report is copied — paste it into an email to $to.');
      }
    }
  }

  void _offerMute(FeedPost p) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Hide posts from ${_name(p.item.senderId)} on your phone?'),
      duration: const Duration(seconds: 6),
      action: SnackBarAction(
        label: 'Mute',
        textColor: kGold,
        onPressed: () => _mute(p.item.senderId),
      ),
    ));
  }

  Future<void> _mute(String memberId) async {
    final st = await FeedService.setMuted(_job.jobId, memberId, true);
    if (!mounted) return;
    setState(() => _posts = _build(st));
    toast(context, 'Muted on your phone. Show them again from the top of the feed.');
  }

  Future<void> _unmuteAll() async {
    final st = await FeedService.unmuteAll(_job.jobId);
    if (mounted) setState(() => _posts = _build(st));
  }

  Future<void> _reload() async {
    final st = await FeedStore.load(_job.jobId);
    if (mounted) setState(() => _posts = _build(st));
  }

  Future<void> _manage(FeedPost p, String action) async {
    final isCall = p.item.type == FeedType.crewCall;
    if (action == FeedType.delete) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dc) => AlertDialog(
          title: Text(isCall ? 'Delete this Team Call?' : 'Delete this post?'),
          content: const Text(
              'It moves to the trash for everyone on the job. You can restore '
              'it from the 🗑 trash for 30 days.'),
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
    }
    final done = switch (action) {
      FeedType.delete => 'Moved to the trash.',
      FeedType.close => 'Team Call marked done.',
      FeedType.reopen => 'Team Call reopened.',
      _ => null,
    };
    try {
      await _send({'t': action, 'ref': p.item.seq}, done: done);
    } catch (_) {}
  }

  /// Share a post by text / email (for teams who aren't on the app).
  Future<void> _share(FeedPost p) async {
    final i = p.item;
    final text = '${_job.name}\n${_postBody(p)}\n— ${_name(i.senderId)}, ${fmtWhen(i.time)}';
    await SharePlus.instance.share(ShareParams(text: text, subject: _job.name));
  }

  /// A post written out as plain words.
  String _postBody(FeedPost p) {
    final i = p.item;
    final d = i.d;
    final String body;
    if (i.type == FeedType.crewCall) {
      body = [
        'CREW CALL → ${d['to'] ?? ''}',
        if ((d['addr'] ?? '').toString().isNotEmpty) d['addr'] as String,
        'When: ${d['when'] ?? 'Now'}',
        if ((d['note'] ?? '').toString().isNotEmpty) d['note'] as String,
      ].join('\n');
    } else {
      final label = (_styles[i.type] ?? _styles[FeedType.update]!).label;
      final area = (d['area'] ?? '').toString();
      body = '${label.toUpperCase()}${area.isEmpty ? '' : ' · $area'}\n${i.text}';
    }
    return body;
  }

  /// ⋮ menu on a post: Share for everyone; Mark done / Reopen (Team Calls)
  /// and Delete for the person who posted it and the Administrator / Super / GF;
  /// Report and Mute on other people's posts.
  Widget? _menu(FeedPost p) {
    final manage = _iCanManage(p.item);
    final isCall = p.item.type == FeedType.crewCall;
    final theirs = p.item.senderId != _me;
    final canMute = theirs && !_isBossMember(p.item.senderId);
    return SizedBox(
      width: 30,
      height: 24,
      child: PopupMenuButton<String>(
        padding: EdgeInsets.zero,
        iconSize: 20,
        icon: const Icon(Icons.more_vert, color: Colors.white54),
        onSelected: (a) {
          switch (a) {
            case 'share':
              _share(p);
            case 'report':
              _report(p);
            case 'mute':
              _mute(p.item.senderId);
            default:
              _manage(p, a);
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(
            value: 'share',
            child: ListTile(
              leading: Icon(Icons.ios_share, color: kGold),
              title: Text('Share by text / email'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
          if (manage && isCall && !p.isClosed)
            const PopupMenuItem(
              value: FeedType.close,
              child: ListTile(
                leading: Icon(Icons.task_alt, color: Color(0xFF66BB6A)),
                title: Text('Mark done'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          if (manage && isCall && p.isClosed)
            const PopupMenuItem(
              value: FeedType.reopen,
              child: ListTile(
                leading: Icon(Icons.replay, color: kGold),
                title: Text('Reopen'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          if (manage)
          const PopupMenuItem(
            value: FeedType.delete,
            child: ListTile(
              leading: Icon(Icons.delete_outline, color: Colors.redAccent),
              title: Text('Delete'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
          if (theirs)
            const PopupMenuItem(
              value: 'report',
              child: ListTile(
                leading: Icon(Icons.flag_outlined, color: Colors.redAccent),
                title: Text('Report'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          if (canMute)
            const PopupMenuItem(
              value: 'mute',
              child: ListTile(
                leading: Icon(Icons.volume_off_outlined, color: Colors.white70),
                title: Text('Mute this person'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _openTrash() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => FeedTrashScreen(
        job: _job,
        me: _me,
        canManage: _canManage,
        who: _who,
      ),
    ));
    _reload();
  }

  Future<void> _start() async {
    await FeedService.purgeOld(_job.jobId);
    final c = await KeyStore.load(_job.jobId);
    final cached = await ContactCache.load(_job.jobId);
    final st = await FeedStore.load(_job.jobId);
    if (!mounted) return;
    setState(() {
      _me = c?.memberId ?? '';
      _people = {for (final p in cached) p.id: p};
      _posts = _build(st);
      _loading = false;
    });
    try {
      final snap = await CrewService.refresh(_job);
      if (mounted) {
        setState(() {
          _job = snap.job;
          _people = {for (final m in snap.members) m.memberId: m.contact};
        });
      }
    } catch (_) {}
    await _sync();
    if (!mounted) return;
    _poll = Timer.periodic(const Duration(seconds: 15), (_) => _sync());
    // An alert for this job arrived while the feed is open: refresh now.
    _pings = PushService.pings.stream.listen((id) {
      if (id == _job.jobId) _sync();
    });
  }

  Future<void> _sync() async {
    try {
      final st = await FeedService.sync(_job);
      if (!mounted) return;
      setState(() {
        _posts = _build(st);
        _note = null;
      });
    } catch (e) {
      if (mounted) setState(() => _note = friendlyError(e));
    }
  }

  String _name(String memberId) {
    if (memberId == _me) return 'You';
    final p = _people[memberId];
    if (p == null || p.name.isEmpty || p.name == 'Waiting for their info') {
      return 'Someone';
    }
    return p.name;
  }

  String _who(String memberId) {
    final p = _people[memberId];
    final trade = p?.trade ?? '';
    return trade.isEmpty ? _name(memberId) : '${_name(memberId)} · $trade';
  }

  Future<void> _send(Map<String, dynamic> d, {String? done}) async {
    setState(() => _sending = true);
    try {
      await FeedService.send(_job, d);
      final st = await FeedStore.load(_job.jobId);
      if (!mounted) return;
      setState(() => _posts = _build(st));
      if (done != null) toast(context, done);
    } catch (e) {
      if (mounted) toast(context, friendlyError(e));
      rethrow;
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// Every area on the job, including the ones inside phases.
  List<String> get _allAreas => [
        for (final ph in _job.phases)
          for (final a in ph.areas) '${ph.name} · $a',
        ..._job.areas,
      ];

  Future<void> _post() async {
    final t = _text.text.trim();
    final isClean = _type == FeedType.cleanup;
    if (t.isEmpty && !isClean) {
      toast(context, 'Type your message first.');
      return;
    }
    if (isClean && _cleanTrade.isEmpty) {
      toast(context, 'Pick which role needs to clean up.');
      return;
    }
    if (isClean && _area.isEmpty && t.isEmpty) {
      toast(context, 'Pick an area or say where.');
      return;
    }
    FocusScope.of(context).unfocus();
    final targets = isClean
        ? [
            for (final e in _people.entries)
              if (e.value.trade == _cleanTrade && e.key != _me) e.key
          ]
        : const <String>[];
    try {
      await _send({
        't': _type,
        'text': t,
        if (_area.isNotEmpty) 'area': _area,
        if (isClean) 'trade': _cleanTrade,
        if (isClean) 'targets': targets,
      },
          done: _type == FeedType.allTrades
              ? 'Sent to all staff.'
              : isClean
                  ? (targets.isEmpty
                      ? 'Posted. Nobody on the app has that role yet.'
                      : 'Clean-up sent to $_cleanTrade.')
                  : null);
      _text.clear();
      setState(() {
        _type = FeedType.update;
        _area = '';
        _cleanTrade = '';
      });
    } catch (_) {}
  }

  Future<void> _pickTrade() async {
    final t = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: kPanel,
      builder: (sc) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
                title: Text('Which role cleans up?',
                    style: TextStyle(fontWeight: FontWeight.bold))),
            for (final tr in _job.trades)
              ListTile(
                leading: const Icon(Icons.medical_services_outlined, color: kGold),
                title: Text(tr),
                onTap: () => Navigator.of(sc).pop(tr),
              ),
          ],
        ),
      ),
    );
    if (t != null) setState(() => _cleanTrade = t);
  }

  Widget _cleanupCard(FeedPost p) {
    final i = p.item;
    final d = i.d;
    final done = p.cleaned != null;
    const orange = Color(0xFFFFA726);
    const green = Color(0xFF66BB6A);
    final area = (d['area'] ?? '').toString();
    final trade = (d['trade'] ?? '').toString();
    return panelCard(
      border: done ? green.withValues(alpha: 0.6) : orange,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(done ? Icons.check_circle : Icons.cleaning_services_outlined,
                    color: done ? green : orange, size: 18),
                const SizedBox(width: 6),
                Text(done ? 'CLEAN-UP · DONE' : 'CLEAN-UP NEEDED',
                    style: TextStyle(
                        color: done ? green : orange,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1)),
                const Spacer(),
                Text(fmtWhen(i.time),
                    style: const TextStyle(color: Colors.white38, fontSize: 11)),
                if (_menu(p) != null) _menu(p)!,
              ],
            ),
            const SizedBox(height: 8),
            if (trade.isNotEmpty)
              Text(trade,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            if (area.isNotEmpty)
              Text('📍 $area', style: const TextStyle(color: Colors.white70)),
            if (i.text.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(i.text, style: const TextStyle(height: 1.35)),
            ],
            const SizedBox(height: 8),
            Text(
              done
                  ? 'Cleaned ✓ by ${_name(p.cleaned!.senderId)} · ${fmtWhen(p.cleaned!.time)}'
                  : 'Flagged by ${_name(i.senderId)} · waiting…',
              style: TextStyle(color: done ? green : Colors.white54, fontSize: 12),
            ),
            if (!done) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _sending
                      ? null
                      : () => _send({'t': FeedType.cleaned, 'ref': i.seq},
                              done: 'Marked cleaned.')
                          .catchError((_) {}),
                  icon: const Icon(Icons.check),
                  label: const Text('✓ Cleaned'),
                  style: FilledButton.styleFrom(
                    backgroundColor: green,
                    foregroundColor: Colors.black,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _pickArea() async {
    final a = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: kPanel,
      builder: (sc) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
                title: Text('Which area?',
                    style: TextStyle(fontWeight: FontWeight.bold))),
            ListTile(
              leading: const Icon(Icons.close),
              title: const Text('No area'),
              onTap: () => Navigator.of(sc).pop(''),
            ),
            for (final a in _allAreas)
              ListTile(
                leading: const Icon(Icons.place_outlined, color: kGold),
                title: Text(a),
                onTap: () => Navigator.of(sc).pop(a),
              ),
          ],
        ),
      ),
    );
    if (a != null) setState(() => _area = a);
  }

  void _showGotIt(FeedPost p) {
    final everyone = _people.keys.where((id) => id != p.item.senderId).toList();
    final got = everyone.where(p.gotIt.contains).toList();
    final waiting = everyone.where((id) => !p.gotIt.contains(id)).toList();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: kPanel,
      builder: (_) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(16),
          children: [
            sectionLabel('Got it (${got.length})'),
            for (final id in got)
              ListTile(
                dense: true,
                leading: const Icon(Icons.check_circle, color: Color(0xFF66BB6A)),
                title: Text(_who(id)),
              ),
            sectionLabel('Not yet (${waiting.length})'),
            for (final id in waiting)
              ListTile(
                dense: true,
                leading: const Icon(Icons.schedule, color: Colors.white38),
                title: Text(_who(id)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _header(FeedPost p, _TypeStyle s) => Row(
        children: [
          Icon(s.icon, color: s.color, size: 18),
          const SizedBox(width: 6),
          Text(s.label.toUpperCase(),
              style: TextStyle(
                  color: s.color,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1)),
          const Spacer(),
          Text(fmtWhen(p.item.time),
              style: const TextStyle(color: Colors.white38, fontSize: 11)),
          if (_menu(p) != null) _menu(p)!,
        ],
      );

  /// Bosses see who reported a post, and why.
  Widget _withFlag(FeedPost p) {
    final card = _postCard(p);
    if (!_job.isBoss || p.reports.isEmpty) return card;
    final lines = [
      for (final e in p.reports.entries)
        '${_name(e.key)}: ${e.value.d['reason'] ?? 'Reported'}'
            '${(e.value.d['note'] ?? '').toString().isEmpty ? '' : ' — ${e.value.d['note']}'}'
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.redAccent.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            '⚑ Reported by ${lines.join('\n')}',
            style: const TextStyle(color: Colors.redAccent, fontSize: 12, height: 1.4),
          ),
        ),
        card,
      ],
    );
  }

  Widget _postCard(FeedPost p) {
    final i = p.item;
    if (i.type == FeedType.crewCall) return _crewCallCard(p);
    if (i.type == FeedType.cleanup) return _cleanupCard(p);
    if (i.type == FeedType.question &&
        (i.d['trade'] ?? '').toString().isNotEmpty) {
      return _askCard(p);
    }
    final s = _styles[i.type] ?? _styles[FeedType.update]!;
    final isAll = i.type == FeedType.allTrades;
    final mine = i.senderId == _me;
    final others = _people.keys.where((id) => id != i.senderId).length;
    final iGotIt = p.gotIt.contains(_me);
    final area = (i.d['area'] ?? '') as String;

    return panelCard(
      border: isAll ? kGold : (i.type == FeedType.blocked ? Colors.redAccent : null),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _header(p, s),
            const SizedBox(height: 8),
            Text(i.text, style: TextStyle(fontSize: isAll ? 17 : 15, height: 1.35)),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    area.isEmpty ? _who(i.senderId) : '${_who(i.senderId)} · 📍 $area',
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ),
              ],
            ),
            if (isAll) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  InkWell(
                    onTap: () => _showGotIt(p),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        '✓ Got it: ${p.gotIt.length} of $others',
                        style: const TextStyle(
                            color: kGold, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (!mine)
                    iGotIt
                        ? const Text('You got it ✓',
                            style: TextStyle(color: Color(0xFF66BB6A)))
                        : FilledButton(
                            onPressed: _sending
                                ? null
                                : () => _send({'t': FeedType.gotIt, 'ref': i.seq})
                                    .catchError((_) {}),
                            style: FilledButton.styleFrom(
                              backgroundColor: kGold,
                              foregroundColor: Colors.black,
                            ),
                            child: const Text('Got it'),
                          ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// A question asked to one role ("Ask Flooring"). The people asked answer
  /// with one tap or a short note; everyone on the job can see how it went.
  Widget _askCard(FeedPost p) {
    final i = p.item;
    final d = i.d;
    const blue = Color(0xFF4FC3F7);
    const green = Color(0xFF66BB6A);
    const amber = Color(0xFFFFA726);
    final trade = (d['trade'] ?? '').toString();
    final area = (d['area'] ?? '').toString();
    final targets = [for (final e in (d['targets'] ?? const []) as List) e.toString()];
    final names = ((d['names'] ?? const {}) as Map).cast<String, dynamic>();
    final mine = i.senderId == _me;
    final myTrade = (_people[_me]?.trade ?? '').trim().toLowerCase();
    final canAnswer = !mine &&
        (targets.contains(_me) || (myTrade.isNotEmpty && myTrade == trade.trim().toLowerCase()));
    final myAnswer = p.answers[_me]?.d['a'] as String?;
    final rows = [
      ...targets,
      for (final id in p.answers.keys)
        if (!targets.contains(id)) id,
    ];

    String nameOf(String id) {
      if (id == _me) return 'You';
      final live = _people[id];
      if (live != null && live.name.isNotEmpty && live.name != 'Waiting for their info') {
        return live.name;
      }
      return (names[id] ?? 'Someone').toString();
    }

    Widget status(String id) {
      final a = p.answers[id];
      final (label, color) = switch (a?.d['a']) {
        'go' => ('✅ Go ahead', green),
        'wait' => ('⏳ Give me 30 min', amber),
        'no' => ('❌ Not today', Colors.redAccent),
        'note' => ('💬 Replied', blue),
        _ => ('Waiting…', Colors.white38),
      };
      final note = (a?.d['text'] ?? '').toString();
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(nameOf(id))),
                Text(label,
                    style: TextStyle(color: color, fontWeight: FontWeight.w600)),
              ],
            ),
            if (note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2, left: 8),
                child: Text('“$note”',
                    style: const TextStyle(color: Colors.white70, height: 1.3)),
              ),
          ],
        ),
      );
    }

    Widget answerBtn(String a, String label, IconData icon) => Expanded(
          child: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: OutlinedButton.icon(
              onPressed: _sending
                  ? null
                  : () => _send({'t': FeedType.answer, 'ref': i.seq, 'a': a},
                          done: 'Sent: $label')
                      .catchError((_) {}),
              icon: Icon(icon, size: 16),
              label: Text(label, style: const TextStyle(fontSize: 12)),
              style: OutlinedButton.styleFrom(
                foregroundColor: myAnswer == a ? Colors.black : Colors.white,
                backgroundColor: myAnswer == a ? kGold : null,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              ),
            ),
          ),
        );

    return panelCard(
      border: blue.withValues(alpha: 0.7),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.help_outline, color: blue, size: 18),
                const SizedBox(width: 6),
                Flexible(
                  child: Text('QUESTION FOR ${trade.toUpperCase()}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: blue,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1)),
                ),
                const Spacer(),
                Text(fmtWhen(i.time),
                    style: const TextStyle(color: Colors.white38, fontSize: 11)),
                if (_menu(p) != null) _menu(p)!,
              ],
            ),
            const SizedBox(height: 8),
            Text(i.text, style: const TextStyle(fontSize: 16, height: 1.35)),
            if (area.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('📍 $area', style: const TextStyle(color: Colors.white70)),
            ],
            const SizedBox(height: 4),
            Text('From ${_who(i.senderId)}',
                style: const TextStyle(color: Colors.white54, fontSize: 12)),
            const SizedBox(height: 10),
            for (final id in rows) status(id),
            if (canAnswer) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  answerBtn('go', 'Go ahead', Icons.check),
                  answerBtn('wait', '30 min', Icons.schedule),
                  answerBtn('no', 'Not today', Icons.close),
                ],
              ),
              TextButton.icon(
                onPressed: _sending ? null : () => _answerNote(i),
                icon: const Icon(Icons.edit_note, size: 18, color: kGold),
                label: const Text('Answer with a note',
                    style: TextStyle(color: kGold)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _answerNote(FeedItem i) async {
    final c = TextEditingController();
    final t = await showDialog<String>(
      context: context,
      builder: (dc) => AlertDialog(
        title: const Text('Your answer'),
        content: TextField(
          controller: c,
          autofocus: true,
          minLines: 1,
          maxLines: 4,
          maxLength: 200,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
              hintText: 'e.g. Starting 204 after lunch, go ahead till then'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dc).pop(),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: kGold, foregroundColor: Colors.black),
            onPressed: () => Navigator.of(dc).pop(c.text.trim()),
            child: const Text('Send'),
          ),
        ],
      ),
    );
    // Let the dialog finish closing before the text box is thrown away.
    Future.delayed(const Duration(seconds: 1), c.dispose);
    if (t == null || t.isEmpty || !mounted) return;
    await _send({'t': FeedType.answer, 'ref': i.seq, 'a': 'note', 'text': t},
            done: 'Answer sent.')
        .catchError((_) {});
  }

  Widget _crewCallCard(FeedPost p) {
    final i = p.item;
    final d = i.d;
    final targets = ((d['targets'] ?? []) as List).cast<String>();
    final names = ((d['names'] ?? {}) as Map).cast<String, dynamic>();
    final amTarget = targets.contains(_me);
    final myReply = p.replies[_me]?.d['r'] as String?;

    String nameOf(String id) {
      if (id == _me) return 'You';
      final live = _people[id];
      if (live != null && live.name.isNotEmpty && live.name != 'Waiting for their info') {
        return live.name;
      }
      return (names[id] ?? 'Someone') as String;
    }

    Widget status(String id) {
      final r = p.replies[id]?.d['r'] as String?;
      final (label, color) = switch (r) {
        'onmyway' => ('On my way', const Color(0xFF66BB6A)),
        'cant' => ('Can\'t make it', Colors.redAccent),
        'back' => ('Back on job', const Color(0xFF4FC3F7)),
        _ => ('Waiting…', Colors.white38),
      };
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          children: [
            Expanded(child: Text(nameOf(id))),
            Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
          ],
        ),
      );
    }

    Widget replyBtn(String r, String label, IconData icon) => Expanded(
          child: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: OutlinedButton.icon(
              onPressed: _sending
                  ? null
                  : () => _send({'t': FeedType.reply, 'ref': i.seq, 'r': r},
                          done: 'Sent: $label')
                      .catchError((_) {}),
              icon: Icon(icon, size: 16),
              label: Text(label, style: const TextStyle(fontSize: 12)),
              style: OutlinedButton.styleFrom(
                foregroundColor: myReply == r ? Colors.black : Colors.white,
                backgroundColor: myReply == r ? kGold : null,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              ),
            ),
          ),
        );

    final closed = p.isClosed;
    final accent = closed ? Colors.white38 : Colors.deepOrangeAccent;
    return panelCard(
      border: accent,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(closed ? Icons.task_alt : Icons.local_shipping_outlined,
                    color: closed ? const Color(0xFF66BB6A) : accent, size: 18),
                const SizedBox(width: 6),
                Text(closed ? 'CREW CALL · DONE' : 'CREW CALL',
                    style: TextStyle(
                        color: closed ? const Color(0xFF66BB6A) : accent,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1)),
                const Spacer(),
                Text(fmtWhen(i.time),
                    style: const TextStyle(color: Colors.white38, fontSize: 11)),
                if (_menu(p) != null) _menu(p)!,
              ],
            ),
            const SizedBox(height: 8),
            Text('→ ${d['to'] ?? ''}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            if ((d['addr'] ?? '').toString().isNotEmpty)
              Text(d['addr'] as String,
                  style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 4),
            Text('When: ${d['when'] ?? 'Now'}',
                style: const TextStyle(color: kGold, fontWeight: FontWeight.w600)),
            if ((d['note'] ?? '').toString().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(d['note'] as String, style: const TextStyle(height: 1.35)),
            ],
            const SizedBox(height: 10),
            for (final id in targets) status(id),
            const SizedBox(height: 4),
            Text('From ${_name(i.senderId)}',
                style: const TextStyle(color: Colors.white38, fontSize: 12)),
            if (closed)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Marked done by ${_name(p.closed!.senderId)}',
                    style: const TextStyle(color: Colors.white38, fontSize: 12)),
              ),
            if (amTarget && !closed) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  replyBtn('onmyway', 'On my way', Icons.directions_car),
                  replyBtn('cant', 'Can\'t', Icons.close),
                  replyBtn('back', 'Back', Icons.undo),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _composer() {
    final types = [
      FeedType.update,
      FeedType.question,
      FeedType.blocked,
      FeedType.done,
      if (_job.isBoss) FeedType.allTrades,
      if (_job.isBoss) FeedType.cleanup,
    ];
    return Container(
      decoration: const BoxDecoration(
        color: kPanel,
        border: Border(top: BorderSide(color: kLine)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final t in types)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        avatar: Icon(_styles[t]!.icon,
                            size: 16, color: _styles[t]!.color),
                        label: Text(
                            t == FeedType.allTrades ? '📣 All Staff' : _styles[t]!.label,
                            style: const TextStyle(fontSize: 12)),
                        selected: _type == t,
                        onSelected: (_) => setState(() => _type = t),
                      ),
                    ),
                  if (_type == FeedType.cleanup)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ActionChip(
                        avatar: const Icon(Icons.medical_services_outlined,
                            size: 16, color: Color(0xFFFFA726)),
                        label: Text(_cleanTrade.isEmpty ? 'Which role?' : _cleanTrade,
                            style: const TextStyle(fontSize: 12)),
                        onPressed: _pickTrade,
                      ),
                    ),
                  if (_allAreas.isNotEmpty)
                    ActionChip(
                      avatar: const Icon(Icons.place_outlined, size: 16, color: kGold),
                      label: Text(_area.isEmpty ? 'Area' : _area,
                          style: const TextStyle(fontSize: 12)),
                      onPressed: _pickArea,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    minLines: 1,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: _type == FeedType.allTrades
                          ? 'Message every role on the job…'
                          : _type == FeedType.cleanup
                              ? 'What needs cleaning? (optional)'
                              : 'Work update…',
                      isDense: true,
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _sending ? null : _post,
                  style: IconButton.styleFrom(
                    backgroundColor: kGold,
                    foregroundColor: Colors.black,
                  ),
                  icon: _sending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.black))
                      : const Icon(Icons.send),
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
        title: Text('${_job.name} · Feed', overflow: TextOverflow.ellipsis),
        actions: [
          if (_job.isBoss)
            IconButton(
              tooltip: 'Team Call',
              icon: const Icon(Icons.local_shipping_outlined,
                  color: Colors.deepOrangeAccent),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => CrewCallScreen(job: _job),
                ));
                final st = await FeedStore.load(_job.jobId);
                if (mounted) setState(() => _posts = _build(st));
              },
            ),
          IconButton(
            tooltip: 'Trash',
            onPressed: _openTrash,
            icon: Badge(
              isLabelVisible: _trashCount > 0,
              label: Text('$_trashCount'),
              child: const Icon(Icons.delete_outline),
            ),
          ),
          homeButton(context),
        ],
      ),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Column(
          children: [
            if (_note != null)
              Container(
                width: double.infinity,
                color: Colors.redAccent.withValues(alpha: 0.15),
                padding: const EdgeInsets.all(8),
                child: Text(_note!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12)),
              ),
            if (_muted.isNotEmpty)
              Container(
                width: double.infinity,
                color: Colors.white.withValues(alpha: 0.05),
                padding: const EdgeInsets.fromLTRB(14, 2, 6, 2),
                child: Row(
                  children: [
                    const Icon(Icons.volume_off_outlined,
                        size: 16, color: Colors.white54),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _muted.length == 1
                            ? 'Hiding posts from 1 person on your phone'
                            : 'Hiding posts from ${_muted.length} people on your phone',
                        style: const TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                    ),
                    TextButton(
                      onPressed: _unmuteAll,
                      child: const Text('Show all', style: TextStyle(color: kGold)),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : RefreshIndicator(
                      onRefresh: _sync,
                      child: _posts.isEmpty
                          ? ListView(
                              children: const [
                                SizedBox(height: 120),
                                Icon(Icons.forum_outlined,
                                    size: 48, color: Colors.white24),
                                SizedBox(height: 12),
                                Text(
                                  'No updates yet.\nPost the first one below.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: Colors.white38, height: 1.5),
                                ),
                              ],
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                              itemCount: _posts.length,
                              itemBuilder: (_, i) => _withFlag(_posts[i]),
                            ),
                    ),
            ),
            _composer(),
          ],
        ),
      ),
    );
  }
}
