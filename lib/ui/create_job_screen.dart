import 'package:material_ui/material_ui.dart';
import '../core/key_store.dart';
import '../core/relay_client.dart';
import '../data/job_store.dart';
import '../data/profile.dart';
import '../services/billing_service.dart';
import '../services/crew_service.dart';
import '../services/job_service.dart';
import 'areas_editor_screen.dart';
import 'brand.dart';
import 'job_timeline.dart';
import 'paywall_screen.dart';
import 'trade_picker_screen.dart';

class CreateJobScreen extends StatefulWidget {
  final Profile me;
  const CreateJobScreen({super.key, required this.me});

  @override
  State<CreateJobScreen> createState() => _CreateJobScreenState();
}

class _CreateJobScreenState extends State<CreateJobScreen> {
  final _name = TextEditingController();
  final _address = TextEditingController();
  DateTime? _moveIn;
  EndPick _end = const EndPick(null); // how long the job runs
  // Seats come from the Administrator's plan and are shared across all their jobs.
  // This is only the starting cap the relay uses before a plan is linked.
  static const _startSeats = 10;
  JobStatus? _plan; // your plan + seats used, from one of your Administrator jobs
  List<String> _trades = [];
  List<String> _areas = [];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadPlan();
  }

  Future<void> _loadPlan() async {
    for (final id in await KeyStore.jobIds()) {
      final c = await KeyStore.load(id);
      if (c == null || c.role != 'gc') continue;
      try {
        final st = await CrewService.status(c);
        if (mounted) setState(() => _plan = st);
        return;
      } catch (_) {}
    }
  }

  PlanInfo? get _activePlan {
    final p = _plan?.plan;
    if (p == null || !p.isActive || (_plan?.paused ?? false)) return null;
    return p;
  }

  Future<void> _pickPlan(PlanOption o) async {
    final cur = _activePlan;
    if (cur != null && cur.seats == o.seats) {
      toast(context, 'You\'re on the ${o.seats}-seat plan. It covers this job too.');
      return;
    }
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => PaywallScreen(
        reason: 'Pick your plan',
        seatsNeeded: o.seats,
        current: _plan?.plan,
      ),
    ));
    if (ok == true) _loadPlan();
  }

  Widget _seatBar() {
    final cur = _activePlan;
    return SizedBox(
      height: 72,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: kPlans.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final o = kPlans[i];
          final mine = cur != null && cur.seats == o.seats;
          return InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _pickPlan(o),
            child: Container(
              width: 84,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: mine ? kGold.withValues(alpha: 0.18) : kPanel,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: mine ? kGold : Colors.white24),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              // Scales down with big phone text sizes so nothing gets cut off.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${o.seats}',
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: mine ? kGold : Colors.white)),
                    Text(mine ? 'Your plan' : 'seats',
                        style: TextStyle(
                            fontSize: 12,
                            color: mine ? kGold : Colors.white54)),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _moveIn ?? now.add(const Duration(days: 60)),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
      helpText: 'Client move-in date',
    );
    if (d != null) setState(() => _moveIn = d);
  }

  Future<void> _pickEnd() async {
    final p = await pickJobEnd(context, from: DateTime.now(), current: _end.date);
    if (p != null) setState(() => _end = p);
  }

  Future<void> _pickTrades() async {
    final t = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute(builder: (_) => TradePickerScreen(initial: _trades)),
    );
    if (t != null) setState(() => _trades = t);
  }

  Future<void> _editAreas() async {
    final a = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute(builder: (_) => AreasEditorScreen(initial: _areas)),
    );
    if (a != null) setState(() => _areas = a);
  }

  Future<void> _create() async {
    if (_name.text.trim().isEmpty) {
      toast(context, 'Give the job a name.');
      return;
    }
    if (_trades.isEmpty) {
      toast(context, 'Check at least one role.');
      return;
    }
    setState(() => _saving = true);
    try {
      final JobInfo job = await JobService.createJob(
        me: widget.me,
        name: _name.text,
        address: _address.text,
        moveIn: _moveIn,
        seatLimit: _startSeats,
        trades: _trades,
        areas: _areas,
      );
      if (_end.date != null) {
        // The job is made; the end date can always be set later if this
        // doesn't go through.
        try {
          await CrewService.setJobEnd(job, _end.date);
        } catch (_) {}
      }
      if (!mounted) return;
      Navigator.of(context).pop(job);
    } on RelayException catch (e) {
      if (!mounted) return;
      toast(
          context,
          e.isOffline
              ? 'No connection. Try again when you have signal.'
              : 'Couldn\'t create the job (${e.code}).');
    } catch (e) {
      if (mounted) toast(context, 'Couldn\'t create the job: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _rowButton({
    required IconData icon,
    required String title,
    required String value,
    required VoidCallback onTap,
  }) {
    return Card(
      color: kPanel,
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Icon(icon, color: kGold),
        title: Text(title),
        subtitle: Text(value, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('New job')),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            sectionLabel('Job'),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                  labelText: 'Job name',
                  hintText: 'e.g. Main St Medical Office TI',
                  border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _address,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                  labelText: 'Address', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            _rowButton(
              icon: Icons.event,
              title: 'Client move-in date',
              value: _moveIn == null ? 'Tap to set' : fmtDate(_moveIn!),
              onTap: _pickDate,
            ),
            _rowButton(
              icon: Icons.date_range,
              title: 'How long will the job run?',
              value: _end.date == null
                  ? 'No end date (tap to set)'
                  : 'Ends ${fmtDate(_end.date!)}',
              onTap: _pickEnd,
            ),
            sectionLabel('Seats'),
            _seatBar(),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _activePlan != null
                    ? '⭐ Your ${_activePlan!.seats}-seat plan covers this job. '
                        '${_plan!.seatsUsed} of ${_plan!.seatLimit} seats used across your jobs. '
                        'Swipe for bigger plans.'
                    : 'Swipe to see every plan. Each starts with 7 days free. '
                        'One seat per person on the app, shared across all your jobs. '
                        'The Administrator is free.',
                style: const TextStyle(color: Colors.white38, fontSize: 12, height: 1.4),
              ),
            ),
            sectionLabel('Roles & areas'),
            _rowButton(
              icon: Icons.checklist,
              title: 'Roles on this job',
              value: _trades.isEmpty
                  ? 'Tap to check the roles'
                  : '${_trades.length} checked: ${_trades.take(4).join(', ')}${_trades.length > 4 ? '…' : ''}',
              onTap: _pickTrades,
            ),
            _rowButton(
              icon: Icons.layers_outlined,
              title: 'Areas, in task',
              value: _areas.isEmpty
                  ? 'Optional — e.g. 1st Floor SW Corner'
                  : '${_areas.length}: ${_areas.take(3).join(' → ')}${_areas.length > 3 ? '…' : ''}',
              onTap: _editAreas,
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _saving ? null : _create,
              style: FilledButton.styleFrom(
                backgroundColor: kGold,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: _saving
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.black))
                  : const Text('Create job'),
            ),
          ],
        ),
      ),
    );
  }
}
