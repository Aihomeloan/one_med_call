import 'package:material_ui/material_ui.dart';
import '../data/job_store.dart';
import '../services/crew_service.dart';
import 'areas_editor_screen.dart';
import 'brand.dart';
import 'phases_screen.dart';
import 'trade_picker_screen.dart';

/// Administrator / Department Head: change anything about the job — name, address,
/// start and move-in dates, roles, areas. Saved and shared with the whole
/// team (locked end-to-end). Pops with the updated job.
class EditJobScreen extends StatefulWidget {
  final JobInfo job;
  const EditJobScreen({super.key, required this.job});

  @override
  State<EditJobScreen> createState() => _EditJobScreenState();
}

class _EditJobScreenState extends State<EditJobScreen> {
  late final _name = TextEditingController(text: widget.job.name);
  late final _address = TextEditingController(text: widget.job.address);
  late DateTime? _start = widget.job.startDate;
  late DateTime? _moveIn = widget.job.moveIn;
  late List<String> _trades = [...widget.job.trades];
  late List<String> _areas = [...widget.job.areas];
  late List<JobPhase> _phases = [...widget.job.phases];
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    super.dispose();
  }

  bool get _changed {
    final j = widget.job;
    String jsonOf(List<JobPhase> l) => [for (final p in l) p.toJson()].toString();
    bool sameList(List<String> a, List<String> b) =>
        a.length == b.length && List.generate(a.length, (i) => a[i] == b[i]).every((x) => x);
    return _name.text.trim() != j.name ||
        _address.text.trim() != j.address ||
        _start != j.startDate ||
        _moveIn != j.moveIn ||
        !sameList(_trades, j.trades) ||
        !sameList(_areas, j.areas) ||
        jsonOf(_phases) != jsonOf(j.phases);
  }

  Future<DateTime?> _pick(DateTime? current, String help, DateTime fallback) {
    final now = DateTime.now();
    return showDatePicker(
      context: context,
      initialDate: current ?? fallback,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 6),
      helpText: help,
    );
  }

  Future<void> _pickStart() async {
    final d = await _pick(_start, 'Job start date', DateTime.now());
    if (d != null) setState(() => _start = d);
  }

  Future<void> _pickMoveIn() async {
    final d = await _pick(_moveIn, 'Client move-in date',
        DateTime.now().add(const Duration(days: 60)));
    if (d != null) setState(() => _moveIn = d);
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

  Future<void> _editPhases() async {
    final p = await Navigator.of(context).push<List<JobPhase>>(
      MaterialPageRoute(
        builder: (_) => PhasesScreen(initial: _phases, jobTrades: _trades),
      ),
    );
    if (p != null) setState(() => _phases = p);
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      toast(context, 'The job needs a name.');
      return;
    }
    if (_trades.isEmpty) {
      toast(context, 'Check at least one role.');
      return;
    }
    if (_start != null && _moveIn != null && _moveIn!.isBefore(_start!)) {
      toast(context, 'Move-in is before the start date. Check the dates.');
      return;
    }
    if (!_changed) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _saving = true);
    // Roles taken off on purpose stay off, even if someone on the job has
    // that role on their card. Putting one back clears it.
    String k(String t) => t.trim().toLowerCase();
    final now = {for (final t in _trades) k(t)};
    final dismissed = <String>[
      for (final t in widget.job.dismissedTrades)
        if (!now.contains(k(t))) t,
      for (final t in widget.job.trades)
        if (!now.contains(k(t)) &&
            !widget.job.dismissedTrades.any((d) => k(d) == k(t)))
          t,
    ];
    final updated = widget.job.copyWith(
      dismissedTrades: dismissed,
      name: _name.text.trim(),
      address: _address.text.trim(),
      startDate: _start,
      moveIn: _moveIn,
      clearStart: _start == null,
      clearMoveIn: _moveIn == null,
      trades: _trades,
      areas: _areas,
      phases: _phases,
    );
    try {
      final saved = await CrewService.saveAndShare(updated);
      if (!mounted) return;
      toast(context, 'Job updated for the whole team.');
      Navigator.of(context).pop(saved);
    } catch (e) {
      // Saved on this phone; it shares the next time there's signal.
      final local = updated.copyWith(updatedAt: DateTime.now());
      await JobStore.save(local);
      if (!mounted) return;
      toast(context,
          'Saved on this phone. It\'ll share with the team when you have signal.');
      Navigator.of(context).pop(local);
    }
  }

  Future<bool> _confirmLeave() async {
    if (!_changed) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => AlertDialog(
        title: const Text('Leave without saving?'),
        content: const Text('Your changes to this job will be lost.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dc).pop(false),
              child: const Text('Keep editing')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(dc).pop(true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Widget _rowButton({
    required IconData icon,
    required String title,
    required String value,
    required VoidCallback onTap,
    VoidCallback? onClear,
  }) {
    return Card(
      color: kPanel,
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Icon(icon, color: kGold),
        title: Text(title),
        subtitle: Text(value, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: onClear == null
            ? const Icon(Icons.chevron_right)
            : IconButton(
                tooltip: 'Clear',
                icon: const Icon(Icons.close, color: Colors.white54),
                onPressed: onClear,
              ),
        onTap: onTap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final days = (_start != null && _moveIn != null)
        ? _moveIn!.difference(_start!).inDays
        : null;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Edit job'),
          actions: [
            TextButton(
              onPressed: _saving ? null : _save,
              child: const Text('Save',
                  style: TextStyle(color: kGold, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        body: GestureDetector(
          onTap: () => FocusScope.of(context).unfocus(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              sectionLabel('Job'),
              TextField(
                controller: _name,
                onChanged: (_) => setState(() {}),
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                    labelText: 'Job name', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _address,
                onChanged: (_) => setState(() {}),
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                    labelText: 'Address', border: OutlineInputBorder()),
              ),
              sectionLabel('Timeframe'),
              _rowButton(
                icon: Icons.play_circle_outline,
                title: 'Job start',
                value: _start == null ? 'Tap to set (optional)' : fmtDate(_start!),
                onTap: _pickStart,
                onClear: _start == null ? null : () => setState(() => _start = null),
              ),
              _rowButton(
                icon: Icons.event,
                title: 'Client move-in (finish)',
                value: _moveIn == null ? 'Tap to set' : fmtDate(_moveIn!),
                onTap: _pickMoveIn,
                onClear: _moveIn == null ? null : () => setState(() => _moveIn = null),
              ),
              if (days != null)
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 4),
                  child: Text(
                    days < 0
                        ? 'Move-in is before the start date.'
                        : '$days days from start to move-in (about ${(days / 7).round()} weeks)',
                    style: TextStyle(
                        color: days < 0 ? Colors.redAccent : Colors.white54,
                        fontSize: 12),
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
                icon: Icons.view_quilt_outlined,
                title: 'Phases',
                value: _phases.isEmpty
                    ? 'Optional — for bigger jobs (Phase 1 → Phase 2…)'
                    : '${_phases.length}: ${_phases.map((p) => p.name).take(4).join(' → ')}${_phases.length > 4 ? '…' : ''}',
                onTap: _editPhases,
              ),
              _rowButton(
                icon: Icons.layers_outlined,
                title: _phases.isEmpty
                    ? 'Areas, in task'
                    : 'Other areas (not in a phase)',
                value: _areas.isEmpty
                    ? 'Optional — e.g. 1st Floor SW Corner'
                    : '${_areas.length}: ${_areas.take(3).join(' → ')}${_areas.length > 3 ? '…' : ''}',
                onTap: _editAreas,
              ),
              const SizedBox(height: 8),
              const Text(
                'Seats come from your plan, not the job. Changes here update '
                'on every phone on the job.',
                style: TextStyle(color: Colors.white38, fontSize: 12, height: 1.4),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _saving ? null : _save,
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
                    : const Text('Save changes'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
