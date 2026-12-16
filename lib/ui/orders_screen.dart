import 'package:material_ui/material_ui.dart';
import '../core/key_store.dart';
import '../data/contacts.dart';
import '../data/feed_store.dart';
import '../data/job_orders.dart';
import '../data/job_store.dart';
import '../data/profile.dart';
import '../services/feed_service.dart';
import '../services/order_service.dart';
import 'brand.dart';

/// Every Schedule Change and Task on the job, in one place.
/// Administrator, Directors, Department Heads and Team Leads add them; Team Members and
/// Trainees can look but not change anything.
class OrdersScreen extends StatefulWidget {
  final JobInfo job;
  final bool finished; // finished (or held) jobs are read-only

  const OrdersScreen({super.key, required this.job, this.finished = false});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  late JobInfo _job = widget.job;
  List<JobOrder> _all = [];
  Map<String, CrewContact> _people = {};
  String _meId = '';
  String _myTitle = '';
  String _myName = '';
  String? _filter; // null = both, 'co' or 'wo'
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load(pull: true);
  }

  Future<void> _load({bool pull = false}) async {
    final crew = await ContactCache.load(_job.jobId);
    final me = (await KeyStore.load(_job.jobId))?.memberId ?? '';
    final prof = await ProfileStore.load();
    final stored = await JobStore.load(_job.jobId);
    if (stored != null) _job = stored;
    var feed = await FeedStore.load(_job.jobId);
    _people = {for (final c in crew) c.id: c};
    _meId = me;
    final card = _people[me];
    _myTitle = card?.title ?? prof?.title ?? '';
    _myName = card?.displayName ?? prof?.name ?? '';
    if (mounted) _rebuild(feed);
    if (pull) {
      try {
        feed = await FeedService.sync(_job);
        if (mounted) _rebuild(feed);
      } catch (_) {}
    }
    if (mounted) setState(() => _loading = false);
  }

  void _rebuild(FeedState feed) => setState(() {
        _all = OrderBook.build(_job.orders, feed.items, _people);
      });

  bool get _canAdd =>
      !widget.finished && OrderBook.canAdd(_job.myRole, _myTitle);

  bool _canEdit(JobOrder o) =>
      !widget.finished && OrderBook.canEdit(_meId, _job.myRole, _myTitle, o);

  String _name(String id) =>
      id == _meId ? 'you' : (_people[id]?.displayName ?? 'someone');

  static String heading(JobOrder o) {
    final n = o.number;
    return RegExp(r'^\d+$').hasMatch(n) ? '${o.kindLabel} #$n' : '${o.kindLabel} $n';
  }

  Color _statusColor(String s) => switch (s) {
        'approved' => Colors.lightGreenAccent,
        'done' => Colors.white54,
        'void' => Colors.redAccent,
        _ => kGold,
      };

  Future<void> _save(JobOrder o, String done) async {
    setState(() => _busy = true);
    try {
      _job = await OrderService.save(_job, o);
      if (!mounted) return;
      toast(context, done);
      await _load();
    } catch (e) {
      if (mounted) toast(context, friendlyError(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  // ── Add / change ────────────────────────────────────────────────────────

  Future<void> _edit([JobOrder? existing]) async {
    final number = TextEditingController(text: existing?.number ?? '');
    final title = TextEditingController(text: existing?.title ?? '');
    var kind = existing?.kind ?? (_filter ?? JobOrder.changeOrder);
    var status = existing?.status ?? 'open';
    var date = existing?.dateTime ?? DateTime.now();

    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kPanel,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final kindName =
              kind == JobOrder.changeOrder ? 'Schedule Change' : 'Task';
          return Padding(
            padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(existing == null ? 'Add an order' : 'Change $kindName',
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final k in [JobOrder.changeOrder, JobOrder.workOrder])
                          ChoiceChip(
                            label: Text(k == JobOrder.changeOrder
                                ? 'Schedule Change'
                                : 'Task'),
                            selected: kind == k,
                            onSelected: (_) => setSheet(() => kind = k),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: number,
                      maxLength: 40,
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        labelText: '$kindName number',
                        hintText: kind == JobOrder.changeOrder
                            ? 'e.g. CO-012'
                            : 'e.g. 4471',
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) => setSheet(() {}),
                    ),
                    const SizedBox(height: 4),
                    TextField(
                      controller: title,
                      minLines: 2,
                      maxLines: 5,
                      maxLength: 500,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'What it\'s for',
                        hintText: 'e.g. Add 6 outlets in Room 204',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final now = DateTime.now();
                        final d = await showDatePicker(
                          context: ctx,
                          initialDate: date,
                          firstDate: DateTime(now.year - 5),
                          lastDate: DateTime(now.year + 5),
                          helpText: '$kindName date',
                        );
                        if (d != null) setSheet(() => date = d);
                      },
                      icon: const Icon(Icons.event_outlined, color: kGold),
                      label: Text('Date: ${fmtDate(date)}'),
                      style: OutlinedButton.styleFrom(
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 14),
                      ),
                    ),
                    sectionLabel('Status'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final s in JobOrder.statuses)
                          ChoiceChip(
                            label: Text(JobOrder.statusName(s)),
                            selected: status == s,
                            onSelected: (_) => setSheet(() => status = s),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: number.text.trim().isEmpty
                          ? null
                          : () => Navigator.of(ctx).pop('save'),
                      style: FilledButton.styleFrom(
                        backgroundColor: kGold,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      icon: const Icon(Icons.check),
                      label: Text(existing == null ? 'Add $kindName' : 'Save'),
                    ),
                    if (existing != null) ...[
                      const SizedBox(height: 6),
                      TextButton.icon(
                        onPressed: () => Navigator.of(ctx).pop('remove'),
                        icon: const Icon(Icons.delete_outline,
                            color: Colors.redAccent),
                        label: const Text('Remove',
                            style: TextStyle(color: Colors.redAccent)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    final n = number.text.trim();
    final t = title.text.trim();
    if (result == null || !mounted) return;
    final now = DateTime.now().millisecondsSinceEpoch;

    if (result == 'remove' && existing != null) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Remove ${heading(existing)}?'),
          content: const Text('It comes off the list for everyone on the job.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Keep')),
            TextButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Remove',
                    style: TextStyle(color: Colors.redAccent))),
          ],
        ),
      );
      if (ok != true) return;
      await _save(existing.copyWith(deleted: true, at: now, editedBy: _meId),
          'Removed');
      return;
    }

    final day = DateTime(date.year, date.month, date.day).millisecondsSinceEpoch;
    if (existing == null) {
      await _save(
        JobOrder(
          id: JobOrder.newId(),
          kind: kind,
          number: n,
          title: t,
          status: status,
          date: day,
          by: _meId,
          byName: _myName,
          at: now,
          editedBy: _meId,
        ),
        'Added for the whole team',
      );
    } else {
      await _save(
        existing.copyWith(
            kind: kind,
            number: n,
            title: t,
            status: status,
            date: day,
            at: now,
            editedBy: _meId),
        'Saved',
      );
    }
  }

  // ── Look only ───────────────────────────────────────────────────────────

  void _view(JobOrder o) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: kPanel,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(heading(o),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              pill(o.statusLabel, color: _statusColor(o.status)),
              if (o.title.isNotEmpty) ...[
                const SizedBox(height: 12),
                SelectableText(o.title, style: const TextStyle(fontSize: 15)),
              ],
              const SizedBox(height: 12),
              if (o.dateTime != null)
                Text('Date: ${fmtDate(o.dateTime!)}',
                    style: const TextStyle(color: Colors.white70)),
              Text(_byLine(o),
                  style: const TextStyle(color: Colors.white54, fontSize: 13)),
            ],
          ),
        ),
      ),
    );
  }

  String _byLine(JobOrder o) {
    final added =
        'Added by ${o.by == _meId ? 'you' : (o.byName.isNotEmpty ? o.byName : _name(o.by))}';
    if (o.editedBy.isEmpty || o.editedBy == o.by) return added;
    return '$added · changed by ${_name(o.editedBy)}';
  }

  // ── The list ────────────────────────────────────────────────────────────

  Widget _card(JobOrder o) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: panelCard(
          onTap: _busy ? null : () => _canEdit(o) ? _edit(o) : _view(o),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                    o.isChange
                        ? Icons.request_quote_outlined
                        : Icons.assignment_outlined,
                    color: kGold,
                    size: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(heading(o),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15)),
                      if (o.title.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(o.title,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white70)),
                      ],
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          pill(o.statusLabel, color: _statusColor(o.status)),
                          if (o.dateTime != null)
                            Text(fmtDate(o.dateTime!),
                                style: const TextStyle(
                                    color: Colors.white54, fontSize: 12)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(_byLine(o),
                          style: const TextStyle(
                              color: Colors.white38, fontSize: 12)),
                    ],
                  ),
                ),
                if (_canEdit(o))
                  const Icon(Icons.edit_outlined, size: 18, color: Colors.white38),
              ],
            ),
          ),
        ),
      );

  Widget _chip(String? kind, String label, int n) => ChoiceChip(
        label: Text('$label ($n)'),
        selected: _filter == kind,
        onSelected: (_) => setState(() => _filter = kind),
      );

  @override
  Widget build(BuildContext context) {
    final co = OrderBook.visible(_all, kind: JobOrder.changeOrder).length;
    final wo = OrderBook.visible(_all, kind: JobOrder.workOrder).length;
    final list = OrderBook.visible(_all, kind: _filter);
    return Scaffold(
      appBar: AppBar(title: const Text('Tasks / Schedule Changes')),
      floatingActionButton: _canAdd
          ? FloatingActionButton.extended(
              onPressed: _busy ? null : () => _edit(),
              backgroundColor: kGold,
              foregroundColor: Colors.black,
              icon: const Icon(Icons.add),
              label: const Text('Add'),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: () => _load(pull: true),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _chip(null, 'All', co + wo),
                _chip(JobOrder.changeOrder, 'Schedule Changes', co),
                _chip(JobOrder.workOrder, 'Tasks', wo),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              widget.finished
                  ? 'This job is finished or on hold, so the list is read-only.'
                  : _canAdd
                      ? 'Everyone on the job sees this list. Tap one to change it.'
                      : 'The Administrator, Directors, Department Heads and Team Leads '
                          'add these. Tap one to see it.',
              style: const TextStyle(color: Colors.white38, fontSize: 12),
            ),
            const SizedBox(height: 12),
            if (_loading && _all.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 40),
                child: Center(child: CircularProgressIndicator(color: kGold)),
              )
            else if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 40),
                child: Column(
                  children: [
                    const Icon(Icons.assignment_outlined,
                        size: 48, color: Colors.white24),
                    const SizedBox(height: 10),
                    Text(
                      _filter == JobOrder.changeOrder
                          ? 'No Schedule Changes yet.'
                          : _filter == JobOrder.workOrder
                              ? 'No Tasks yet.'
                              : 'No Schedule Changes or Tasks yet.',
                      style: const TextStyle(color: Colors.white54),
                    ),
                    if (_canAdd) ...[
                      const SizedBox(height: 6),
                      const Text('Tap Add to put the first one in.',
                          style: TextStyle(color: Colors.white38, fontSize: 12)),
                    ],
                  ],
                ),
              )
            else
              for (final o in list) _card(o),
            const SizedBox(height: 8),
            const Text(
              'Information for the team only: not signed paperwork, a time '
              'sheet or proof of work. Keep the paperwork in your own files.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white24, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}
