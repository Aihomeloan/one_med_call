import 'package:material_ui/material_ui.dart';
import '../data/trades.dart';
import 'brand.dart';

/// Checklist of every role, grouped by phase, with search.
/// Multi-select for a job (check 5, only 5 show). Single-select for a profile.
class TradePickerScreen extends StatefulWidget {
  final List<String> initial;
  final bool single;
  final String title;

  const TradePickerScreen({
    super.key,
    this.initial = const [],
    this.single = false,
    this.title = 'Roles on this job',
  });

  @override
  State<TradePickerScreen> createState() => _TradePickerScreenState();
}

class _TradePickerScreenState extends State<TradePickerScreen> {
  late final Set<String> _picked;
  final List<String> _custom = [];
  String _q = '';
  bool _onlyPicked = false;

  @override
  void initState() {
    super.initState();
    _picked = {...widget.initial};
    final known = allTrades().toSet();
    for (final t in widget.initial) {
      if (!known.contains(t) && t != 'Administrator') _custom.add(t);
    }
  }

  bool _show(String t) {
    if (_onlyPicked && !_picked.contains(t)) return false;
    if (_q.isEmpty) return true;
    return t.toLowerCase().contains(_q.toLowerCase());
  }

  void _toggle(String t) {
    if (widget.single) {
      Navigator.of(context).pop([t]);
      return;
    }
    setState(() => _picked.contains(t) ? _picked.remove(t) : _picked.add(t));
  }

  Future<void> _addCustom() async {
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dc) => AlertDialog(
        title: const Text('Add custom role'),
        content: TextField(
          controller: c,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'e.g. Cold Storage Panels'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dc).pop(), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.of(dc).pop(c.text.trim()),
              child: const Text('Add')),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    if (widget.single) {
      if (mounted) Navigator.of(context).pop([name]);
      return;
    }
    setState(() {
      if (!_custom.contains(name)) _custom.add(name);
      _picked.add(name);
    });
  }

  List<Widget> _group(String phase, List<String> trades) {
    final visible = trades.where(_show).toList();
    if (visible.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
        child: Text(phase.toUpperCase(),
            style: const TextStyle(
                color: kGold,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.1)),
      ),
      for (final t in visible)
        widget.single
            ? ListTile(
                dense: true,
                title: Text(t),
                trailing: _picked.contains(t)
                    ? const Icon(Icons.check, color: kGold)
                    : null,
                onTap: () => _toggle(t),
              )
            : CheckboxListTile(
                dense: true,
                value: _picked.contains(t),
                activeColor: kGold,
                checkColor: Colors.black,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(t),
                onChanged: (_) => _toggle(t),
              ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          if (!widget.single && _picked.isNotEmpty)
            TextButton(
              onPressed: () => setState(() => _picked.clear()),
              child: const Text('Clear'),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search roles',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _q = v.trim()),
            ),
          ),
          if (!widget.single)
            SwitchListTile(
              dense: true,
              title: const Text('Show only checked'),
              value: _onlyPicked,
              activeThumbColor: kGold,
              onChanged: (v) => setState(() => _onlyPicked = v),
            ),
          Expanded(
            child: ListView(
              children: [
                if (widget.single) ..._group('Your company', ['Administrator']),
                for (final g in kTradeGroups) ..._group(g.phase, g.trades),
                if (_custom.isNotEmpty) ..._group('Custom', _custom),
                ListTile(
                  leading: const Icon(Icons.add, color: kGold),
                  title: const Text('Add custom role'),
                  onTap: _addCustom,
                ),
                const SizedBox(height: 80),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: widget.single
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: kGold,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: () {
                    final ordered = [
                      for (final t in [...allTrades(), ..._custom])
                        if (_picked.contains(t)) t,
                    ];
                    Navigator.of(context).pop(ordered);
                  },
                  child: Text('Done — ${_picked.length} checked'),
                ),
              ),
            ),
    );
  }
}
