import 'package:material_ui/material_ui.dart';
import '../core/relay_client.dart';
import '../data/job_store.dart';
import '../services/crew_service.dart';
import 'brand.dart';

/// One scheduled clean-up call: a time of day on certain days, on or off.
class CleanupCall {
  final String? id;
  final int minute; // minutes after midnight
  final int days; // bit 0 = Sunday ... bit 6 = Saturday
  final bool enabled;
  const CleanupCall({this.id, required this.minute, required this.days, this.enabled = true});

  CleanupCall copyWith({int? minute, int? days, bool? enabled}) => CleanupCall(
        id: id,
        minute: minute ?? this.minute,
        days: days ?? this.days,
        enabled: enabled ?? this.enabled,
      );

  factory CleanupCall.fromJson(Map<String, dynamic> j) => CleanupCall(
        id: j['id'] as String?,
        minute: (j['minute'] as num).toInt(),
        days: (j['days'] as num).toInt(),
        enabled: (j['enabled'] ?? true) as bool,
      );
}

const _dayShort = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

String cleanupTime(int m) => fmtClock(DateTime(2000, 1, 1, m ~/ 60, m % 60));

/// "Mon–Fri", "Mon–Thu", "Fri", "Every day", "Mon, Wed, Fri".
String cleanupDays(int days) {
  if (days == 127) return 'Every day';
  if (days == 62) return 'Mon–Fri';
  if (days == 30) return 'Mon–Thu';
  if (days == 126) return 'Mon–Sat';
  final on = [for (var d = 0; d < 7; d++) if ((days >> d) & 1 == 1) _dayShort[d]];
  return on.join(', ');
}

/// Talks to the relay about a job's clean-up calls.
class CleanupService {
  static Future<List<CleanupCall>> list(JobInfo job) async {
    final c = await CrewService.creds(job.jobId);
    final r = await RelayClient(c.token).get('/cleanup/calls');
    return [
      for (final e in (r['calls'] as List? ?? const []))
        CleanupCall.fromJson(e as Map<String, dynamic>)
    ];
  }

  static Future<void> save(JobInfo job, CleanupCall call) async {
    final c = await CrewService.creds(job.jobId);
    await RelayClient(c.token).post('/cleanup/save', {
      if (call.id != null) 'id': call.id,
      'minute': call.minute,
      'days': call.days,
      'enabled': call.enabled,
      'offset': DateTime.now().timeZoneOffset.inMinutes,
    });
  }

  static Future<void> delete(JobInfo job, String id) async {
    final c = await CrewService.creds(job.jobId);
    await RelayClient(c.token).post('/cleanup/delete', {'id': id});
  }
}

/// Administrator / Department Head: set the job's daily or weekly 🧹 clean-up calls.
/// Everyone on the job gets an alert at that time (anyone can mute it in
/// their own Job alerts).
class CleanupCallsScreen extends StatefulWidget {
  final JobInfo job;
  const CleanupCallsScreen({super.key, required this.job});

  @override
  State<CleanupCallsScreen> createState() => _CleanupCallsScreenState();
}

class _CleanupCallsScreenState extends State<CleanupCallsScreen> {
  List<CleanupCall> _calls = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final calls = await CleanupService.list(widget.job);
      if (!mounted) return;
      setState(() {
        _calls = calls;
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

  Future<void> _run(Future<void> Function() task, String done) async {
    setState(() => _busy = true);
    try {
      await task();
      if (mounted) toast(context, done);
    } catch (e) {
      if (mounted) toast(context, friendlyError(e));
    }
    if (mounted) setState(() => _busy = false);
    await _load();
  }

  Future<void> _edit([CleanupCall? existing]) async {
    final res = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kPanel,
      builder: (_) => _CallSheet(
        call: existing ??
            const CleanupCall(minute: 15 * 60 + 15, days: 62), // 3:15 PM Mon–Fri
        isNew: existing == null,
      ),
    );
    if (res == null) return;
    if (res == 'delete' && existing?.id != null) {
      await _run(() => CleanupService.delete(widget.job, existing!.id!),
          'Clean-up call deleted.');
    } else if (res is CleanupCall) {
      await _run(() => CleanupService.save(widget.job, res),
          'Saved. Everyone on the job gets it at ${cleanupTime(res.minute)}.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('🧹 Clean-up calls'),
        actions: [homeButton(context)],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: kGold,
        foregroundColor: Colors.black,
        icon: const Icon(Icons.add_alarm),
        label: const Text('Add clean-up call'),
        onPressed: _busy ? null : () => _edit(),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
              children: [
                const Text(
                  'Set the time every team lead gets the clean-up alert, like '
                  '3:15 PM Mon–Thu and 2:45 PM on Fridays. Flip the switch to '
                  'pause one. Each person can also mute clean-up calls on their '
                  'own phone under 🔔 Job alerts.',
                  style: TextStyle(color: Colors.white54, fontSize: 13, height: 1.4),
                ),
                const SizedBox(height: 12),
                if (_busy) const LinearProgressIndicator(color: kGold),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(_error!,
                        style: const TextStyle(color: Colors.redAccent)),
                  ),
                if (_calls.isEmpty && _error == null)
                  const Padding(
                    padding: EdgeInsets.only(top: 40),
                    child: Text('No clean-up calls yet.\nTap Add clean-up call.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white38, height: 1.5)),
                  ),
                for (final c in _calls)
                  panelCard(
                    border: c.enabled ? kGold.withValues(alpha: 0.6) : null,
                    onTap: _busy ? null : () => _edit(c),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                      child: Row(
                        children: [
                          Icon(Icons.cleaning_services_outlined,
                              color: c.enabled ? kGold : Colors.white24),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(cleanupTime(c.minute),
                                    style: TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.bold,
                                        color: c.enabled ? Colors.white : Colors.white38)),
                                Text(cleanupDays(c.days),
                                    style: const TextStyle(color: Colors.white54)),
                              ],
                            ),
                          ),
                          Switch(
                            value: c.enabled,
                            activeThumbColor: kGold,
                            onChanged: _busy
                                ? null
                                : (v) => _run(
                                    () => CleanupService.save(
                                        widget.job, c.copyWith(enabled: v)),
                                    v ? 'Clean-up call on.' : 'Clean-up call paused.'),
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

/// Bottom sheet to set the time and days. Pops with a CleanupCall, or
/// 'delete'.
class _CallSheet extends StatefulWidget {
  final CleanupCall call;
  final bool isNew;
  const _CallSheet({required this.call, required this.isNew});

  @override
  State<_CallSheet> createState() => _CallSheetState();
}

class _CallSheetState extends State<_CallSheet> {
  late int _minute = widget.call.minute;
  late int _days = widget.call.days;

  static const _quickTimes = [14 * 60 + 30, 14 * 60 + 45, 15 * 60, 15 * 60 + 15, 15 * 60 + 30];
  static const _quickDays = {
    'Mon–Fri': 62,
    'Mon–Thu': 30,
    'Fri only': 32,
    'Every day': 127,
  };

  Future<void> _pickTime() async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _minute ~/ 60, minute: _minute % 60),
    );
    if (t != null) setState(() => _minute = t.hour * 60 + t.minute);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.isNew ? 'New clean-up call' : 'Edit clean-up call',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            sectionLabel('Time'),
            OutlinedButton(
              onPressed: _pickTime,
              style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14)),
              child: Text(cleanupTime(_minute),
                  style: const TextStyle(fontSize: 26, color: kGold)),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final m in _quickTimes)
                  ChoiceChip(
                    label: Text(cleanupTime(m), style: const TextStyle(fontSize: 12)),
                    selected: _minute == m,
                    onSelected: (_) => setState(() => _minute = m),
                  ),
              ],
            ),
            sectionLabel('Days'),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final e in _quickDays.entries)
                  ChoiceChip(
                    label: Text(e.key, style: const TextStyle(fontSize: 12)),
                    selected: _days == e.value,
                    onSelected: (_) => setState(() => _days = e.value),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (var d = 0; d < 7; d++)
                  FilterChip(
                    label: Text(_dayShort[d], style: const TextStyle(fontSize: 12)),
                    selected: (_days >> d) & 1 == 1,
                    onSelected: (on) => setState(() {
                      final next = on ? _days | (1 << d) : _days & ~(1 << d);
                      if (next != 0) _days = next;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => Navigator.of(context)
                  .pop(widget.call.copyWith(minute: _minute, days: _days)),
              style: FilledButton.styleFrom(
                backgroundColor: kGold,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: Text('Save · ${cleanupTime(_minute)} ${cleanupDays(_days)}'),
            ),
            if (!widget.isNew)
              TextButton(
                onPressed: () => Navigator.of(context).pop('delete'),
                child: const Text('Delete this clean-up call',
                    style: TextStyle(color: Colors.redAccent)),
              ),
          ],
        ),
      ),
    );
  }
}
