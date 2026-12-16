import 'package:material_ui/material_ui.dart';
import '../core/key_store.dart';
import '../data/contacts.dart';
import '../data/feed_store.dart';
import '../data/job_store.dart';
import '../services/crew_service.dart';
import '../services/feed_service.dart';
import 'brand.dart';

/// Administrator / Department Head: send some of this job's team somewhere else
/// ("3 of you to Elm St at 1:00, then back here").
class CrewCallScreen extends StatefulWidget {
  final JobInfo job;
  final String note; // filled in from "Hey Siri, Team Call…"
  const CrewCallScreen({super.key, required this.job, this.note = ''});

  @override
  State<CrewCallScreen> createState() => _CrewCallScreenState();
}

class _CrewCallScreenState extends State<CrewCallScreen> {
  List<CrewContact> _crew = [];
  List<JobInfo> _otherJobs = [];
  final Set<String> _picked = {};
  JobInfo? _toJob; // one of your other jobs
  final _otherPlace = TextEditingController();
  late final _note = TextEditingController(text: widget.note);
  String _when = 'Now';
  bool _loading = true;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _otherPlace.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final me = (await KeyStore.load(widget.job.jobId))?.memberId;
    var crew = await ContactCache.load(widget.job.jobId);
    try {
      final snap = await CrewService.refresh(widget.job);
      crew = [for (final m in snap.members) m.contact];
    } catch (_) {}
    final jobs = (await JobStore.list())
        .where((j) => j.jobId != widget.job.jobId)
        .toList();
    if (!mounted) return;
    setState(() {
      _crew = crew.where((c) => c.id != me && !c.manual).toList();
      _otherJobs = jobs;
      _loading = false;
    });
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(
          DateTime.now().add(const Duration(minutes: 30))),
    );
    if (t == null) return;
    final now = DateTime.now();
    final d = DateTime(now.year, now.month, now.day, t.hour, t.minute);
    setState(() => _when = 'Today ${fmtClock(d)}');
  }

  void _quickTime(String label, Duration? add) {
    if (add == null) {
      setState(() => _when = label);
      return;
    }
    setState(() => _when = '${fmtClock(DateTime.now().add(add))} ($label)');
  }

  Future<void> _send() async {
    if (_picked.isEmpty) {
      toast(context, 'Pick who\'s going.');
      return;
    }
    final to = _toJob?.name ?? _otherPlace.text.trim();
    if (to.isEmpty) {
      toast(context, 'Pick a job or type where they\'re going.');
      return;
    }
    setState(() => _sending = true);
    try {
      await FeedService.send(widget.job, {
        't': FeedType.crewCall,
        'to': to,
        'addr': _toJob?.address ?? '',
        'when': _when,
        'note': _note.text.trim(),
        'targets': _picked.toList(),
        'names': {
          for (final c in _crew)
            if (_picked.contains(c.id)) c.id: c.name,
        },
      });
      if (!mounted) return;
      toast(context, 'Team Call sent to ${_picked.length}.');
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      toast(context, friendlyError(e));
    }
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 6, bottom: 6),
        child: ChoiceChip(
          label: Text(label, style: const TextStyle(fontSize: 12)),
          selected: selected,
          onSelected: (_) => onTap(),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Team Call'),
        actions: [homeButton(context)],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : GestureDetector(
              onTap: () => FocusScope.of(context).unfocus(),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
                children: [
                  Text('From ${widget.job.name}',
                      style: const TextStyle(color: Colors.white54)),
                  sectionLabel('Who\'s going? (${_picked.length})'),
                  if (_crew.isEmpty)
                    const Text('Nobody else is on this job yet.',
                        style: TextStyle(color: Colors.white38))
                  else ...[
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => setState(() {
                          if (_picked.length == _crew.length) {
                            _picked.clear();
                          } else {
                            _picked.addAll(_crew.map((c) => c.id));
                          }
                        }),
                        child: Text(
                            _picked.length == _crew.length ? 'Clear' : 'Select all',
                            style: const TextStyle(color: kGold)),
                      ),
                    ),
                    for (final c in _crew)
                      CheckboxListTile(
                        value: _picked.contains(c.id),
                        onChanged: (v) => setState(() {
                          if (v == true) {
                            _picked.add(c.id);
                          } else {
                            _picked.remove(c.id);
                          }
                        }),
                        activeColor: kGold,
                        checkColor: Colors.black,
                        contentPadding: EdgeInsets.zero,
                        title: Text(c.name),
                        subtitle: Text(c.subtitle,
                            style: const TextStyle(color: Colors.white54)),
                      ),
                  ],
                  sectionLabel('Where to?'),
                  Wrap(
                    children: [
                      for (final j in _otherJobs)
                        _chip(j.name, _toJob?.jobId == j.jobId, () {
                          setState(() {
                            _toJob = _toJob?.jobId == j.jobId ? null : j;
                            if (_toJob != null) _otherPlace.clear();
                          });
                        }),
                    ],
                  ),
                  TextField(
                    controller: _otherPlace,
                    onChanged: (v) {
                      if (v.isNotEmpty && _toJob != null) {
                        setState(() => _toJob = null);
                      }
                    },
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Or type a place / address',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  sectionLabel('When?'),
                  Wrap(
                    children: [
                      _chip('Now', _when == 'Now', () => _quickTime('Now', null)),
                      _chip('In 30 min', _when.contains('30 min'),
                          () => _quickTime('30 min', const Duration(minutes: 30))),
                      _chip('In 1 hour', _when.contains('1 hr'),
                          () => _quickTime('1 hr', const Duration(hours: 1))),
                      _chip('After lunch', _when == 'After lunch',
                          () => _quickTime('After lunch', null)),
                      _chip('Tomorrow AM', _when == 'Tomorrow morning',
                          () => _quickTime('Tomorrow morning', null)),
                      _chip(
                          _when.startsWith('Today ') ? _when : 'Pick a time…',
                          _when.startsWith('Today '),
                          _pickTime),
                    ],
                  ),
                  sectionLabel('Note'),
                  TextField(
                    controller: _note,
                    minLines: 2,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText: 'e.g. Finish the punch list, then back here after lunch',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: _sending ? null : _send,
                    icon: const Icon(Icons.local_shipping_outlined),
                    label: Text(_sending ? 'Sending…' : 'Send Team Call'),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.deepOrangeAccent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Everyone on this job sees the Team Call in the feed. The '
                    'people you picked get a priority alert on their phone and '
                    'watch, and answer On my way or Can\'t make it. On iPhone '
                    'they can answer right from the alert.',
                    style: TextStyle(color: Colors.white38, fontSize: 12, height: 1.4),
                  ),
                ],
              ),
            ),
    );
  }
}
