import 'package:material_ui/material_ui.dart';
import '../data/job_store.dart';
import '../data/profile.dart';
import '../data/trades.dart';
import '../services/crew_service.dart';
import 'brand.dart';
import 'invite_code_screen.dart';

/// Administrator / Director / Department Head: make a one-time code for one
/// person on the job.
class InviteNewScreen extends StatefulWidget {
  final JobInfo job;
  const InviteNewScreen({super.key, required this.job});

  @override
  State<InviteNewScreen> createState() => _InviteNewScreenState();
}

class _InviteNewScreenState extends State<InviteNewScreen> {
  CrewRole _pos = CrewRole.foreman;
  String _trade = '';
  late final _title = TextEditingController(text: _pos.defaultTitle);
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  bool get _isCrew => _pos.access == 'sub';

  void _pick(CrewRole r) {
    setState(() {
      final t = _title.text.trim();
      if (t.isEmpty || t == _pos.defaultTitle) _title.text = r.defaultTitle;
      _pos = r;
    });
  }

  Future<void> _make() async {
    setState(() => _busy = true);
    try {
      final inv = await CrewService.createInvite(
        widget.job,
        role: _pos.access,
        slot: SlotInfo(
          trade: _isCrew ? _trade : '',
          title: _title.text.trim(),
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => InviteCodeScreen(
          job: widget.job,
          display: inv.code.display,
          role: inv.role,
          slot: inv.slot,
          expiresAt: inv.expiresAt,
        ),
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      toast(context, friendlyError(e));
    }
  }

  Widget _chip(CrewRole r) => ChoiceChip(
        label: Text(r.short),
        selected: _pos == r,
        onSelected: (_) => _pick(r),
      );

  @override
  Widget build(BuildContext context) {
    final top = widget.job.isTop;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Invite to the job'),
        actions: [homeButton(context)],
      ),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
          children: [
            sectionLabel('Who is this for?'),
            if (top) ...[
              const Text('Runs the job with you',
                  style: TextStyle(color: Colors.white54, fontSize: 12)),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  _chip(CrewRole.superintendent),
                  _chip(CrewRole.gf),
                ],
              ),
              const SizedBox(height: 10),
              const Text('Team',
                  style: TextStyle(color: Colors.white54, fontSize: 12)),
              const SizedBox(height: 4),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                _chip(CrewRole.foreman),
                _chip(CrewRole.journeyman),
                _chip(CrewRole.apprentice),
              ],
            ),
            if (_isCrew) ...[
              sectionLabel('Role'),
              if (widget.job.trades.isEmpty)
                const Text('No roles on this job yet.',
                    style: TextStyle(color: Colors.white38))
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('Any / let them pick'),
                      selected: _trade.isEmpty,
                      onSelected: (_) => setState(() => _trade = ''),
                    ),
                    for (final t in widget.job.trades)
                      ChoiceChip(
                        label: Text(t, style: const TextStyle(fontSize: 12)),
                        selected: _trade == t,
                        onSelected: (_) => setState(() => _trade = t),
                      ),
                  ],
                ),
            ],
            sectionLabel('Title'),
            TextField(
              controller: _title,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Title',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: -6,
              children: [
                for (final t in kTitleSuggestions)
                  ActionChip(
                    label: Text(t, style: const TextStyle(fontSize: 11)),
                    onPressed: () => setState(() => _title.text = t),
                  ),
              ],
            ),
            const SizedBox(height: 28),
            FilledButton.icon(
              onPressed: _busy ? null : _make,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.vpn_key_outlined),
              label: Text(_busy ? 'Making code…' : 'Make one-time code'),
              style: FilledButton.styleFrom(
                backgroundColor: kGold,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Each code works for one person, one time, and uses one seat '
              'until it\'s used or canceled. Codes expire after 7 days.'
              '${top ? '' : ' Directors and Department Heads are brought in by the Administrator or a Director.'}',
              style: const TextStyle(
                  color: Colors.white38, fontSize: 12, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}
