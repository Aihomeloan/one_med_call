import 'package:material_ui/material_ui.dart';
import '../services/push_service.dart';
import 'brand.dart';

/// Job alerts: turn them on, set work hours, send a test.
class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  WorkHours _h = const WorkHours();
  bool _allowed = false;
  bool _loading = true;
  bool _busy = false;

  static const _dayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final h = await PushService.loadHours();
    final allowed = await PushService.isAllowed();
    if (!mounted) return;
    setState(() {
      _h = h;
      _allowed = allowed;
      _loading = false;
    });
  }

  Future<void> _save(WorkHours h) async {
    setState(() => _h = h);
    await PushService.saveHours(h);
  }

  Future<void> _turnOn() async {
    setState(() => _busy = true);
    final ok = await PushService.requestPermission();
    if (!mounted) return;
    setState(() {
      _allowed = ok;
      _busy = false;
    });
    if (!ok) {
      toast(context,
          'Alerts are off for 1MedCall. Turn them on in your phone\'s Settings → Notifications → 1MedCall.');
    }
  }

  Future<void> _pick(bool start) async {
    final cur = start ? _h.start : _h.end;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: cur ~/ 60, minute: cur % 60),
    );
    if (t == null) return;
    final m = t.hour * 60 + t.minute;
    await _save(start ? _h.copyWith(start: m) : _h.copyWith(end: m));
  }

  Future<void> _test() async {
    setState(() => _busy = true);
    final err = await PushService.sendTest();
    if (!mounted) return;
    setState(() => _busy = false);
    toast(
      context,
      switch (err) {
        null => 'Test sent. Lock your phone. It should arrive in a few seconds.',
        'no_jobs' => 'Join or create a job first, then try again.',
        'not_allowed' => 'Turn on alerts first.',
        'push_not_set_up' => 'Alerts aren\'t set up on the server yet.',
        'not_registered' => 'This phone isn\'t registered yet. Wait a moment and try again.',
        _ => friendlyError(err),
      },
    );
  }

  String _fmt(int m) {
    final d = DateTime(2000, 1, 1, m ~/ 60, m % 60);
    return fmtClock(d);
  }

  Widget _modeTile(String mode, String title, String sub, IconData icon) {
    final sel = _h.mode == mode;
    return panelCard(
      border: sel ? kGold : null,
      onTap: () => _save(_h.copyWith(mode: mode)),
      child: ListTile(
        leading: Icon(icon, color: sel ? kGold : Colors.white54),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(sub, style: const TextStyle(color: Colors.white54, fontSize: 12)),
        trailing: sel ? const Icon(Icons.check_circle, color: kGold) : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Job alerts'),
        actions: [homeButton(context)],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
              children: [
                if (!_allowed)
                  panelCard(
                    border: kGold,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.notifications_active, color: kGold),
                              SizedBox(width: 8),
                              Text('Alerts are off',
                                  style: TextStyle(
                                      fontSize: 16, fontWeight: FontWeight.bold)),
                            ],
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Turn them on so you don\'t miss an All Staff Update '
                            'or a Team Call. Alerts never show what was written. '
                            'Just "Job update" or "Team Call."',
                            style: TextStyle(color: Colors.white70, height: 1.4),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: _busy ? null : _turnOn,
                            style: FilledButton.styleFrom(
                                backgroundColor: kGold,
                                foregroundColor: Colors.black),
                            child: const Text('Turn on alerts'),
                          ),
                        ],
                      ),
                    ),
                  ),
                sectionLabel('When should alerts be loud?'),
                _modeTile('hours', 'During my work hours',
                    'Loud + vibrate on work days. Quiet the rest of the time.',
                    Icons.schedule),
                _modeTile('always', 'Always loud',
                    'Every alert rings and vibrates, any time.',
                    Icons.notifications_active),
                _modeTile('quiet', 'Always quiet',
                    'Alerts show up silently. Team Calls too.',
                    Icons.notifications_off_outlined),
                if (_h.mode == 'hours') ...[
                  sectionLabel('Work hours'),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _pick(true),
                          style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14)),
                          child: Column(
                            children: [
                              const Text('Start',
                                  style: TextStyle(
                                      color: Colors.white54, fontSize: 12)),
                              Text(_fmt(_h.start),
                                  style: const TextStyle(
                                      fontSize: 18, color: kGold)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _pick(false),
                          style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14)),
                          child: Column(
                            children: [
                              const Text('End',
                                  style: TextStyle(
                                      color: Colors.white54, fontSize: 12)),
                              Text(_fmt(_h.end),
                                  style: const TextStyle(
                                      fontSize: 18, color: kGold)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (var d = 0; d < 7; d++)
                        FilterChip(
                          label: Text(_dayNames[d]),
                          selected: _h.hasDay(d),
                          onSelected: (on) => _save(_h.copyWith(
                              days: on ? _h.days | (1 << d) : _h.days & ~(1 << d))),
                        ),
                    ],
                  ),
                ],
                sectionLabel('Clean-up calls'),
                panelCard(
                  child: SwitchListTile(
                    value: _h.cleanup,
                    activeThumbColor: kGold,
                    onChanged: (v) => _save(_h.copyWith(cleanup: v)),
                    title: const Text('🧹 Get clean-up calls'),
                    subtitle: const Text(
                      'The daily clean-up time your Administrator or Department Head set '
                      '(like 3:15 PM). Turn off to mute them on this phone.',
                      style: TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'A Team Call that picks you is always loud, unless you chose '
                  'Always quiet. On iPhone, loud alerts are Time Sensitive, so they '
                  'get through Focus. Alerts also show on a paired watch.',
                  style: TextStyle(color: Colors.white38, fontSize: 12, height: 1.4),
                ),
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  onPressed: _busy || !_allowed ? null : _test,
                  icon: const Icon(Icons.notifications_outlined),
                  label: const Text('Send me a test alert'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ],
            ),
    );
  }
}
