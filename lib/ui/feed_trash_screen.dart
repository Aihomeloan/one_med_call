import 'package:material_ui/material_ui.dart';
import '../data/feed_store.dart';
import '../data/job_store.dart';
import '../services/feed_service.dart';
import 'brand.dart';

/// Recently Deleted for one job's feed. Deleted posts stay here for
/// [kTrashDays] days. Restore brings a post back for everyone; Delete
/// forever only clears it from this phone.
class FeedTrashScreen extends StatefulWidget {
  final JobInfo job;
  final String me;
  final bool Function(String who, FeedItem post) canManage;
  final String Function(String memberId) who;

  const FeedTrashScreen({
    super.key,
    required this.job,
    required this.me,
    required this.canManage,
    required this.who,
  });

  @override
  State<FeedTrashScreen> createState() => _FeedTrashScreenState();
}

class _FeedTrashScreenState extends State<FeedTrashScreen> {
  List<FeedPost> _trash = [];
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final st = await FeedStore.load(widget.job.jobId);
    if (!mounted) return;
    setState(() {
      _trash = FeedService.trash(st, canManage: widget.canManage);
      _loading = false;
    });
  }

  Future<void> _restore(FeedPost p) async {
    setState(() => _busy = true);
    try {
      await FeedService.send(
          widget.job, {'t': FeedType.restore, 'ref': p.item.seq});
      if (mounted) toast(context, 'Restored for everyone on the job.');
    } catch (e) {
      if (mounted) toast(context, friendlyError(e));
    }
    if (mounted) setState(() => _busy = false);
    await _load();
  }

  Future<bool> _confirm(String title, String body) async {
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
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(dc).pop(true),
            child: const Text('Delete forever'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _forever(FeedPost p) async {
    if (!await _confirm('Delete forever?',
        'This clears it from your phone only. It can\'t be brought back here.')) {
      return;
    }
    await FeedService.purge(widget.job.jobId, [p.item.seq]);
    await _load();
  }

  Future<void> _emptyAll() async {
    if (!await _confirm('Empty the trash?',
        'Clears all ${_trash.length} deleted posts from your phone only.')) {
      return;
    }
    await FeedService.purge(widget.job.jobId, [for (final p in _trash) p.item.seq]);
    await _load();
  }

  String _label(FeedPost p) => switch (p.item.type) {
        FeedType.crewCall => 'Team Call → ${p.item.d['to'] ?? ''}',
        FeedType.allTrades => 'All Staff Update',
        FeedType.question => 'Question',
        FeedType.blocked => 'Blocked',
        FeedType.done => 'Done',
        FeedType.cleanup => 'Clean-up · ${p.item.d['trade'] ?? ''}',
        _ => 'Update',
      };

  String _body(FeedPost p) {
    if (p.item.type == FeedType.crewCall) {
      final note = (p.item.d['note'] ?? '').toString();
      final when = (p.item.d['when'] ?? '').toString();
      return [if (when.isNotEmpty) 'When: $when', if (note.isNotEmpty) note]
          .join('\n');
    }
    return p.item.text;
  }

  int _daysLeft(FeedPost p) {
    final gone = p.deleted!.time.add(const Duration(days: kTrashDays));
    final d = gone.difference(DateTime.now()).inHours / 24;
    return d < 0 ? 0 : d.ceil();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Recently Deleted'),
        actions: [
          if (_trash.isNotEmpty)
            TextButton(
              onPressed: _busy ? null : _emptyAll,
              child: const Text('Empty', style: TextStyle(color: Colors.redAccent)),
            ),
          homeButton(context),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _trash.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'Nothing in the trash.\nDeleted posts and Team Calls stay here for 30 days.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white38, height: 1.5),
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: Text(
                        'Restore brings a post back for everyone on the job. '
                        'Delete forever only clears it from your phone.',
                        style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.4),
                      ),
                    ),
                    for (final p in _trash)
                      panelCard(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 8, 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(_label(p),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold)),
                                  ),
                                  Text('${_daysLeft(p)} days left',
                                      style: const TextStyle(
                                          color: Colors.white38, fontSize: 11)),
                                ],
                              ),
                              if (_body(p).isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(_body(p),
                                    maxLines: 4,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: Colors.white70, height: 1.35)),
                              ],
                              const SizedBox(height: 6),
                              Text(
                                'Posted by ${widget.who(p.item.senderId)} · '
                                'deleted by ${widget.who(p.deleted!.senderId)} '
                                '${fmtWhen(p.deleted!.time)}',
                                style: const TextStyle(
                                    color: Colors.white38, fontSize: 12),
                              ),
                              Row(
                                children: [
                                  if (widget.canManage(widget.me, p.item))
                                    TextButton.icon(
                                      onPressed: _busy ? null : () => _restore(p),
                                      icon: const Icon(Icons.restore,
                                          size: 18, color: kGold),
                                      label: const Text('Restore',
                                          style: TextStyle(color: Colors.white)),
                                    ),
                                  TextButton.icon(
                                    onPressed: _busy ? null : () => _forever(p),
                                    icon: const Icon(Icons.delete_forever,
                                        size: 18, color: Colors.redAccent),
                                    label: const Text('Delete forever',
                                        style: TextStyle(color: Colors.white)),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
    );
  }
}
