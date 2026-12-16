import 'package:material_ui/material_ui.dart';
import '../core/key_store.dart';
import '../core/relay_client.dart';
import '../data/contacts.dart';
import '../data/feed_store.dart';
import '../data/job_store.dart';
import '../services/feed_service.dart';
import 'brand.dart';

/// "I'm on the job": each person taps when they start work and again when
/// they're done, and everyone on the team sees who is on the premises.
/// It is only what each person taps (no location is read, no hours or
/// history are shown), and a check-in ends by itself at midnight so
/// yesterday's taps never show as today. Not a time clock.
class OnSiteScreen extends StatefulWidget {
  final JobInfo job;
  final bool finished; // finished (or held) jobs are read-only

  const OnSiteScreen({super.key, required this.job, this.finished = false});

  @override
  State<OnSiteScreen> createState() => _OnSiteScreenState();
}

class _Presence {
  final String id;
  final bool on;
  final DateTime since;
  const _Presence(this.id, this.on, this.since);
}

class _OnSiteScreenState extends State<OnSiteScreen> {
  late JobInfo _job = widget.job;
  Map<String, CrewContact> _people = {};
  List<_Presence> _present = [];
  String _meId = '';
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load(pull: true);
  }

  Future<void> _load({bool pull = false}) async {
    final crew = await ContactCache.load(_job.jobId);
    final me = (await KeyStore.load(_job.jobId))?.memberId ?? '';
    final stored = await JobStore.load(_job.jobId);
    if (stored != null) _job = stored;
    _people = {for (final c in crew) c.id: c};
    _meId = me;
    var feed = await FeedStore.load(_job.jobId);
    if (mounted) _rebuild(feed);
    if (pull) {
      try {
        feed = await FeedService.sync(_job);
        if (mounted) _rebuild(feed);
      } catch (_) {}
    }
    if (mounted) setState(() => _loading = false);
  }

  /// The last check-in from each person wins; it only counts for today.
  void _rebuild(FeedState feed) {
    final now = DateTime.now();
    final latest = <String, _Presence>{};
    for (final i in feed.items) {
      if (i.type != FeedType.onSite) continue;
      latest[i.senderId] = _Presence(i.senderId, i.d['on'] == true, i.time);
    }
    setState(() {
      _present = [
        for (final p in latest.values)
          if (p.on &&
              p.since.year == now.year &&
              p.since.month == now.month &&
              p.since.day == now.day)
            p
      ]..sort((a, b) => a.since.compareTo(b.since));
    });
  }

  bool get _iAmOn => _present.any((p) => p.id == _meId);

  Future<void> _tap(bool on) async {
    setState(() => _busy = true);
    try {
      await FeedService.send(_job, {'t': FeedType.onSite, 'on': on});
      final feed = await FeedStore.load(_job.jobId);
      if (mounted) _rebuild(feed);
    } on RelayException {
      _snack('Couldn\'t reach the team just now. Try again in a moment.');
    } catch (_) {
      _snack('That didn\'t go through. Try again.');
    }
    if (mounted) setState(() => _busy = false);
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  String _name(String id) =>
      id == _meId ? 'You' : (_people[id]?.displayName ?? 'Someone');

  @override
  Widget build(BuildContext context) {
    final others = _present.where((p) => p.id != _meId).toList();
    final mine = _present.where((p) => p.id == _meId).toList();
    final ordered = [...mine, ...others];
    return Scaffold(
      appBar: AppBar(title: const Text('I\'m On The Job')),
      body: RefreshIndicator(
        onRefresh: () => _load(pull: true),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
          children: [
            if (!widget.finished)
              SizedBox(
                height: 64,
                child: _iAmOn
                    ? OutlinedButton.icon(
                        onPressed: _busy ? null : () => _tap(false),
                        icon: const Icon(Icons.logout),
                        label: const Text('I\'m off the job',
                            style: TextStyle(fontSize: 18)),
                      )
                    : FilledButton.icon(
                        style: FilledButton.styleFrom(
                            backgroundColor: kGold, foregroundColor: Colors.black),
                        onPressed: _busy ? null : () => _tap(true),
                        icon: const Icon(Icons.login),
                        label: const Text('I\'m on the job · Start work',
                            style: TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w700)),
                      ),
              )
            else
              const Text('This job is finished or on hold, so check-in is off.',
                  style: TextStyle(color: Colors.white38, fontSize: 12)),
            const SizedBox(height: 8),
            const Text(
              'Everyone on the team sees this list. It shows only what people '
              'tap, not where they are. It is not a time clock: no hours or '
              'history are kept, and it clears itself at midnight.',
              style: TextStyle(color: Colors.white38, fontSize: 12),
            ),
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                iconColor: kGold,
                collapsedIconColor: Colors.white54,
                title: const Text('Check-in policy',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                children: const [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'For everyone: checking in is your choice, to let your '
                      'team know you\'re here. It shows your name and role to '
                      'people on this job only. No location is read, and no '
                      'hours, times or history are kept. Tap I\'m off the job '
                      'when you leave; it also clears at midnight.\n\n'
                      'For owners and leads: please don\'t use it as a time '
                      'clock, an attendance record, or for pay, scheduling '
                      'decisions or discipline. It isn\'t proof that anyone '
                      'worked or didn\'t. It\'s a heads-up for the team, '
                      'nothing more.',
                      style: TextStyle(
                          color: Colors.white60, fontSize: 12.5, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
            sectionLabel('On the premises now (${ordered.length})'),
            if (_loading && ordered.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 30),
                child: Center(child: CircularProgressIndicator(color: kGold)),
              )
            else if (ordered.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('Nobody has checked in yet today.',
                    style: TextStyle(color: Colors.white54)),
              )
            else
              for (final p in ordered)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: panelCard(
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.check_circle, color: kGold),
                      title: Text(_name(p.id),
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: (_people[p.id]?.title ?? '').isEmpty
                          ? null
                          : Text(_people[p.id]!.title),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
