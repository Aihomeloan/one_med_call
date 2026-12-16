import 'package:material_ui/material_ui.dart';
import '../data/job_store.dart';
import '../services/crew_service.dart';
import 'brand.dart';

/// The owner's pick for when a job ends. [date] null = no end date.
class EndPick {
  final DateTime? date;
  const EndPick(this.date);
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Whole calendar days from [a] to [b]. Counted on plain dates (UTC), so a
/// daylight-saving change in between can't make a day go missing.
int _daysBetween(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day)
    .difference(DateTime.utc(a.year, a.month, a.day))
    .inDays;

/// Same day [months] later (clamped to the end of a shorter month).
DateTime _addMonths(DateTime d, int months) {
  final m = d.month - 1 + months;
  final y = d.year + m ~/ 12;
  final mo = m % 12 + 1;
  final last = DateTime(y, mo + 1, 0).day;
  return DateTime(y, mo, d.day > last ? last : d.day);
}

/// Where the job's day count starts: the start date, or the day it was made.
DateTime jobFrom(JobInfo j) => _day(j.startDate ?? j.createdAt);

/// "Day 45 of 180" · "Day 45 · no end date" · "Starts in 3 days".
String timelineLine(JobInfo j, JobStatus? s) {
  final done = s?.finishedAt;
  if (done != null) return '✅ Finished ${fmtDate(done)}';
  final from = jobFrom(j);
  final today = _day(DateTime.now());
  final day = _daysBetween(from, today) + 1;
  final end = s?.endsAt;
  if (day < 1) {
    return end == null ? 'No end date set' : 'Ends ${fmtDate(end)}';
  }
  if (end == null) return '📅 Day $day · no end date';
  final total = _daysBetween(from, end) + 1;
  if (day > total) return '📅 Day $day · past its end date (${fmtDate(end)})';
  return '📅 Day $day of $total · ends ${fmtDate(end)}';
}

/// Days until the end date (0 = today, negative = past). Null = no end date.
int? daysToEnd(JobStatus? s) {
  if (s == null || s.finished) return null;
  final end = s.endsAt;
  if (end == null) return null;
  return _daysBetween(DateTime.now(), end);
}

/// Bottom sheet: 30 days · 6 months · 1 year · 2 years · pick a date · none.
/// Returns null if they backed out.
Future<EndPick?> pickJobEnd(BuildContext context,
    {required DateTime from, DateTime? current}) async {
  final base = _day(from).isAfter(_day(DateTime.now())) ? _day(from) : _day(DateTime.now());
  final options = <(String, DateTime)>[
    ('30 days', base.add(const Duration(days: 30))),
    ('3 months', _addMonths(base, 3)),
    ('6 months', _addMonths(base, 6)),
    ('1 year', _addMonths(base, 12)),
    ('2 years', _addMonths(base, 24)),
  ];
  return showModalBottomSheet<EndPick>(
    context: context,
    backgroundColor: kPanel,
    builder: (sc) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          const Text('How long will the job run?',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(
            'From ${fmtDate(base)}. You get a reminder a week before, and the '
            'job keeps going until you finish it. Change it any time.',
            style: const TextStyle(color: Colors.white54, fontSize: 13, height: 1.35),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final o in options)
                ActionChip(
                  label: Text(o.$1),
                  onPressed: () => Navigator.of(sc).pop(EndPick(o.$2)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event, color: kGold),
            title: const Text('Pick a date'),
            subtitle: current == null ? null : Text('Now: ${fmtDate(current)}'),
            onTap: () async {
              final now = DateTime.now();
              final d = await showDatePicker(
                context: sc,
                initialDate: current ?? _addMonths(base, 6),
                firstDate: DateTime(now.year - 1),
                lastDate: DateTime(now.year + 20),
                helpText: 'Job end date',
              );
              if (d != null && sc.mounted) Navigator.of(sc).pop(EndPick(d));
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.all_inclusive, color: kGold),
            title: const Text('No end date'),
            subtitle: const Text('Runs until you finish it'),
            onTap: () => Navigator.of(sc).pop(const EndPick(null)),
          ),
        ],
      ),
    ),
  );
}

/// The owner's timeline screen: end date, extend, finish, reopen.
/// Pops with true if anything changed.
class JobTimelineScreen extends StatefulWidget {
  final JobInfo job;
  final JobStatus? status;
  const JobTimelineScreen({super.key, required this.job, required this.status});

  @override
  State<JobTimelineScreen> createState() => _JobTimelineScreenState();
}

class _JobTimelineScreenState extends State<JobTimelineScreen> {
  late JobStatus? _s = widget.status;
  bool _busy = false;
  bool _changed = false;

  Future<void> _refresh() async {
    final c = await CrewService.creds(widget.job.jobId);
    final s = await CrewService.status(c);
    if (mounted) setState(() => _s = s);
  }

  Future<void> _do(Future<void> Function() f, String done) async {
    setState(() => _busy = true);
    try {
      await f();
      _changed = true;
      await _refresh();
      if (mounted) toast(context, done);
    } catch (e) {
      if (mounted) toast(context, friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setEnd() async {
    final p = await pickJobEnd(context, from: jobFrom(widget.job), current: _s?.endsAt);
    if (p == null) return;
    await _do(() => CrewService.setJobEnd(widget.job, p.date),
        p.date == null ? 'No end date. It runs until you finish it.' : 'Ends ${fmtDate(p.date!)}.');
  }

  Future<void> _extend(int months) async {
    final from = _s?.endsAt ?? DateTime.now();
    final base = _day(from).isBefore(_day(DateTime.now())) ? _day(DateTime.now()) : _day(from);
    final to = _addMonths(base, months);
    await _do(() => CrewService.setJobEnd(widget.job, to), 'Extended to ${fmtDate(to)}.');
  }

  Future<void> _finish() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => AlertDialog(
        title: const Text('Finish this job?'),
        content: const Text(
          'Everyone keeps the job on their phone to look back on: contacts, '
          'posts and Team Calls. No new posts, alerts or invites after this, '
          'and the seats free up for your other jobs.\n\n'
          'Changed your mind? You can reopen it for 90 days.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dc).pop(false),
              child: const Text('Not yet')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: kGold, foregroundColor: Colors.black),
            onPressed: () => Navigator.of(dc).pop(true),
            child: const Text('Finish job'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _do(() => CrewService.finishJob(widget.job), 'Job finished. Nice work.');
  }

  Future<void> _reopen() =>
      _do(() => CrewService.reopenJob(widget.job), 'Job reopened.');

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final finished = s?.finished ?? false;
    final left = daysToEnd(s);
    final end = s?.endsAt;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Job timeline')),
        body: AbsorbPointer(
          absorbing: _busy,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
            children: [
              if (_busy)
                const LinearProgressIndicator(color: kGold, minHeight: 2),
              const SizedBox(height: 8),
              Text(widget.job.name,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text(timelineLine(widget.job, s),
                  style: const TextStyle(color: kGold, fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('Started ${fmtDate(jobFrom(widget.job))}',
                  style: const TextStyle(color: Colors.white54)),
              if (finished) ...[
                sectionLabel('Finished'),
                const Text(
                  'Read-only for everyone. It stays on the relay for 90 days in '
                  'case you need to reopen it, then it\'s cleared. Phones keep '
                  'their copy.',
                  style: TextStyle(color: Colors.white70, height: 1.4),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _reopen,
                  icon: const Icon(Icons.replay, color: kGold),
                  label: const Text('Reopen job'),
                ),
              ] else ...[
                sectionLabel('End date'),
                Card(
                  color: kPanel,
                  child: ListTile(
                    leading: const Icon(Icons.event, color: kGold),
                    title: Text(end == null ? 'No end date' : fmtDate(end)),
                    subtitle: Text(left == null
                        ? 'Runs until you finish it'
                        : left > 1
                            ? '$left days to go'
                            : left == 1
                                ? 'Ends tomorrow'
                                : left == 0
                                    ? 'Ends today'
                                    : 'Past its end date. Still running until you finish it.'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _setEnd,
                  ),
                ),
                if (end != null) ...[
                  const SizedBox(height: 4),
                  const Text('Running long? Extend it:',
                      style: TextStyle(color: Colors.white54, fontSize: 13)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ActionChip(label: const Text('+1 month'), onPressed: () => _extend(1)),
                      ActionChip(label: const Text('+3 months'), onPressed: () => _extend(3)),
                      ActionChip(label: const Text('+6 months'), onPressed: () => _extend(6)),
                      ActionChip(label: const Text('+1 year'), onPressed: () => _extend(12)),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                const Text(
                  'You get a quiet reminder a week before the end date and on the '
                  'day. The job never closes by itself.',
                  style: TextStyle(color: Colors.white38, fontSize: 12, height: 1.4),
                ),
                sectionLabel('All done?'),
                FilledButton.icon(
                  onPressed: _finish,
                  style: FilledButton.styleFrom(
                    backgroundColor: kGold,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  icon: const Icon(Icons.flag_outlined),
                  label: const Text('Finish job'),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Frees the seats for your other jobs. Everyone keeps their copy.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white38, fontSize: 12),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
