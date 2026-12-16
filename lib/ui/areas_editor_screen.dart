import 'package:material_ui/material_ui.dart';
import 'brand.dart';

/// Areas of the job in the order work should happen. Drag to reorder.
class AreasEditorScreen extends StatefulWidget {
  final List<String> initial;
  const AreasEditorScreen({super.key, this.initial = const []});

  @override
  State<AreasEditorScreen> createState() => _AreasEditorScreenState();
}

class _AreasEditorScreenState extends State<AreasEditorScreen> {
  late final List<String> _areas;
  final _input = TextEditingController();

  static const _quick = [
    'Site', 'Parking Lot', '1st Floor', '2nd Floor', '3rd Floor',
    'Roof', 'Basement', 'Core / Restrooms', 'Lobby',
  ];

  @override
  void initState() {
    super.initState();
    _areas = [...widget.initial];
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _add(String raw) {
    final a = raw.trim();
    if (a.isEmpty) return;
    if (_areas.any((x) => x.toLowerCase() == a.toLowerCase())) {
      toast(context, '"$a" is already on the list.');
      return;
    }
    setState(() {
      _areas.add(a);
      _input.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Areas, in task')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      hintText: 'e.g. 1st Floor SW Corner, Suite 200',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: _add,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  style: IconButton.styleFrom(
                      backgroundColor: kGold, foregroundColor: Colors.black),
                  icon: const Icon(Icons.add),
                  onPressed: () => _add(_input.text),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final q in _quick)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ActionChip(label: Text(q), onPressed: () => _add(q)),
                  ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text('Drag ☰ to change the order. Work starts at #1.',
                style: TextStyle(color: Colors.white54, fontSize: 12)),
          ),
          Expanded(
            child: _areas.isEmpty
                ? const Center(
                    child: Text('No areas yet',
                        style: TextStyle(color: Colors.white38)))
                : ReorderableListView(
                    padding: const EdgeInsets.only(bottom: 80),
                    onReorderItem: (oldI, newI) => setState(() {
                      final a = _areas.removeAt(oldI);
                      _areas.insert(newI, a);
                    }),
                    children: [
                      for (var i = 0; i < _areas.length; i++)
                        ListTile(
                          key: ValueKey(_areas[i]),
                          leading: CircleAvatar(
                            radius: 14,
                            backgroundColor: kGold,
                            child: Text('${i + 1}',
                                style: const TextStyle(
                                    color: Colors.black,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold)),
                          ),
                          title: Text(_areas[i]),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: () =>
                                    setState(() => _areas.removeAt(i)),
                              ),
                              ReorderableDragStartListener(
                                index: i,
                                child: const Icon(Icons.drag_handle),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: kGold,
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: () => Navigator.of(context).pop(_areas),
            child: Text('Done — ${_areas.length} areas'),
          ),
        ),
      ),
    );
  }
}
