import 'package:material_ui/material_ui.dart';
import '../data/job_store.dart';
import 'areas_editor_screen.dart';
import 'brand.dart';

/// Phases for a bigger job (Phase 1, Phase 2…): add, put in order, and set each one's
/// dates, areas and roles. Pops with the new list.
class PhasesScreen extends StatefulWidget {
  final List<JobPhase> initial;
  final List<String> jobTrades;
  const PhasesScreen({super.key, required this.initial, required this.jobTrades});

  @override
  State<PhasesScreen> createState() => _PhasesScreenState();
}

class _PhasesScreenState extends State<PhasesScreen> {
  late final List<JobPhase> _phases = [...widget.initial];

  String _suggestName() {
    if (_phases.isEmpty) return 'Phase 1';
    final last = _phases.last.name;
    final m = RegExp(r'^(.*?)(\d+)$').firstMatch(last);
    if (m != null) return '${m.group(1)}${int.parse(m.group(2)!) + 1}';
    final l = RegExp(r'^(.*\s)([A-Y])$').firstMatch(last);
    if (l != null) {
      return '${l.group(1)}${String.fromCharCode(l.group(2)!.codeUnitAt(0) + 1)}';
    }
    return 'Phase ${_phases.length + 1}';
  }

  Future<void> _add() async {
    final prev = _phases.isEmpty ? null : _phases.last;
    final p = await Navigator.of(context).push<JobPhase>(MaterialPageRoute(
      builder: (_) => PhaseEditScreen(
        phase: JobPhase(
          id: JobPhase.newId(),
          name: _suggestName(),
          // Next phase starts the day after the last one finishes.
          start: prev?.finish?.add(const Duration(days: 1)),
        ),
        jobTrades: widget.jobTrades,
        isNew: true,
      ),
    ));
    if (p != null) setState(() => _phases.add(p));
  }

  Future<void> _edit(int i) async {
    final p = await Navigator.of(context).push<JobPhase>(MaterialPageRoute(
      builder: (_) => PhaseEditScreen(phase: _phases[i], jobTrades: widget.jobTrades),
    ));
    if (p == null) return;
    setState(() {
      if (p.name.isEmpty) {
        _phases.removeAt(i); // deleted
      } else {
        _phases[i] = p;
      }
    });
  }

  String _dates(JobPhase p) {
    if (p.start == null && p.finish == null) return 'No dates yet';
    final a = p.start == null ? '?' : fmtDate(p.start!);
    final b = p.finish == null ? '?' : fmtDate(p.finish!);
    return '$a → $b';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Phases'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(_phases),
            child: const Text('Done',
                style: TextStyle(color: kGold, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: kGold,
        foregroundColor: Colors.black,
        icon: const Icon(Icons.add),
        label: Text('Add ${_suggestName()}'),
        onPressed: _add,
      ),
      body: _phases.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Bigger job? Split it into phases, like Phase 1 → Phase 2, '
                  'each with its own dates, areas and roles.\n\n'
                  'Small jobs can skip this.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white54, height: 1.5),
                ),
              ),
            )
          : ReorderableListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
              itemCount: _phases.length,
              onReorderItem: (from, to) => setState(() {
                _phases.insert(to, _phases.removeAt(from));
              }),
              itemBuilder: (_, i) {
                final p = _phases[i];
                return Card(
                  key: ValueKey(p.id),
                  color: kPanel,
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: kGold,
                      child: Text('${i + 1}',
                          style: const TextStyle(
                              color: Colors.black, fontWeight: FontWeight.bold)),
                    ),
                    title: Text(p.name,
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      '${_dates(p)}\n'
                      '${p.areas.length} areas · '
                      '${p.trades.isEmpty ? 'all trades' : '${p.trades.length} trades'}',
                      style: const TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                    isThreeLine: true,
                    onTap: () => _edit(i),
                    trailing: const Icon(Icons.drag_handle, color: Colors.white38),
                  ),
                );
              },
            ),
    );
  }
}

/// One phase. Pops with the phase, or with an empty name if deleted.
class PhaseEditScreen extends StatefulWidget {
  final JobPhase phase;
  final List<String> jobTrades;
  final bool isNew;
  const PhaseEditScreen({
    super.key,
    required this.phase,
    required this.jobTrades,
    this.isNew = false,
  });

  @override
  State<PhaseEditScreen> createState() => _PhaseEditScreenState();
}

class _PhaseEditScreenState extends State<PhaseEditScreen> {
  late final _name = TextEditingController(text: widget.phase.name);
  late DateTime? _start = widget.phase.start;
  late DateTime? _finish = widget.phase.finish;
  late List<String> _areas = [...widget.phase.areas];
  late final Set<String> _trades = {...widget.phase.trades};

  static const _namePresets = [
    'Phase 1', 'Phase 2', 'Phase 3', 'Phase 4', 'Phase 5', 'Phase 6',
  ];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick(bool start) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: (start ? _start : _finish) ??
          (start ? now : (_start ?? now).add(const Duration(days: 30))),
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 6),
      helpText: start ? 'Phase start' : 'Phase finish',
    );
    if (d == null) return;
    setState(() {
      if (start) {
        _start = d;
      } else {
        _finish = d;
      }
    });
  }

  Future<void> _editAreas() async {
    final a = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute(builder: (_) => AreasEditorScreen(initial: _areas)),
    );
    if (a != null) setState(() => _areas = a);
  }

  void _save() {
    final n = _name.text.trim();
    if (n.isEmpty) {
      toast(context, 'Give it a name, like Phase 1.');
      return;
    }
    if (_start != null && _finish != null && _finish!.isBefore(_start!)) {
      toast(context, 'Finish is before start. Check the dates.');
      return;
    }
    Navigator.of(context).pop(widget.phase.copyWith(
      name: n,
      start: _start,
      finish: _finish,
      clearStart: _start == null,
      clearFinish: _finish == null,
      areas: _areas,
      trades: [for (final t in widget.jobTrades) if (_trades.contains(t)) t],
    ));
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text('Delete ${widget.phase.name}?'),
        content: const Text('Its dates and areas come off the job.'),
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
    if (ok == true && mounted) {
      Navigator.of(context).pop(widget.phase.copyWith(name: ''));
    }
  }

  Widget _row(IconData icon, String title, String value, VoidCallback onTap,
          {VoidCallback? onClear}) =>
      Card(
        color: kPanel,
        margin: const EdgeInsets.only(bottom: 10),
        child: ListTile(
          leading: Icon(icon, color: kGold),
          title: Text(title),
          subtitle: Text(value, maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: onClear == null
              ? const Icon(Icons.chevron_right)
              : IconButton(
                  icon: const Icon(Icons.close, color: Colors.white54),
                  onPressed: onClear,
                ),
          onTap: onTap,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isNew ? 'Add phase' : 'Edit phase'),
        actions: [
          if (!widget.isNew)
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
              onPressed: _delete,
            ),
          TextButton(
            onPressed: _save,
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
            sectionLabel('Name'),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: -6,
              children: [
                for (final n in _namePresets)
                  ActionChip(
                    label: Text(n, style: const TextStyle(fontSize: 11)),
                    onPressed: () => setState(() => _name.text = n),
                  ),
              ],
            ),
            sectionLabel('Dates'),
            _row(Icons.play_circle_outline, 'Start',
                _start == null ? 'Tap to set (optional)' : fmtDate(_start!),
                () => _pick(true),
                onClear: _start == null ? null : () => setState(() => _start = null)),
            _row(Icons.flag_outlined, 'Finish',
                _finish == null ? 'Tap to set (optional)' : fmtDate(_finish!),
                () => _pick(false),
                onClear:
                    _finish == null ? null : () => setState(() => _finish = null)),
            sectionLabel('Areas in this phase'),
            _row(
              Icons.layers_outlined,
              'Areas, in task',
              _areas.isEmpty
                  ? 'e.g. Rooms 101–110, Corridor A'
                  : '${_areas.length}: ${_areas.take(3).join(' → ')}${_areas.length > 3 ? '…' : ''}',
              _editAreas,
            ),
            sectionLabel('Roles working this phase'),
            const Text('Leave all unchecked if every role works it.',
                style: TextStyle(color: Colors.white38, fontSize: 12)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in widget.jobTrades)
                  FilterChip(
                    label: Text(t, style: const TextStyle(fontSize: 12)),
                    selected: _trades.contains(t),
                    onSelected: (on) =>
                        setState(() => on ? _trades.add(t) : _trades.remove(t)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
