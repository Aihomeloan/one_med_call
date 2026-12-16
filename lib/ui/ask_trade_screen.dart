import 'package:material_ui/material_ui.dart';
import '../data/contacts.dart';
import '../data/feed_store.dart';
import '../data/job_store.dart';
import '../services/feed_service.dart';
import 'brand.dart';

/// "Ask Flooring": a quick question to everyone on the app in one role.
/// Only they get the alert. It shows in the Job Feed as a question, and they
/// answer with one tap (Go ahead · Give me 30 min · Not today) or a note.
/// Pops with true once it's sent.
class AskTradeScreen extends StatefulWidget {
  final JobInfo job;
  final String trade;
  final List<CrewContact> people; // app users in this role (not you)

  const AskTradeScreen({
    super.key,
    required this.job,
    required this.trade,
    required this.people,
  });

  @override
  State<AskTradeScreen> createState() => _AskTradeScreenState();
}

class _AskTradeScreenState extends State<AskTradeScreen> {
  final _text = TextEditingController();
  String _area = '';
  bool _sending = false;

  static const _quick = [
    'When are you starting here?',
    'I have about an hour of work here. OK if I go in first?',
    'Are you done in here?',
    'Can you move your material so I can get in?',
  ];

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// Every area on the job, including the ones inside phases.
  List<String> get _areas => [
        for (final ph in widget.job.phases)
          for (final a in ph.areas) '${ph.name} · $a',
        ...widget.job.areas,
      ];

  Future<void> _sendIt() async {
    final t = _text.text.trim();
    if (t.isEmpty || widget.people.isEmpty) return;
    setState(() => _sending = true);
    try {
      await FeedService.send(widget.job, {
        't': FeedType.question,
        'text': t,
        'trade': widget.trade,
        if (_area.isNotEmpty) 'area': _area,
        'targets': [for (final c in widget.people) c.id],
        'names': {for (final c in widget.people) c.id: c.displayName},
      });
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _sending = false);
        toast(context, friendlyError(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.people.length;
    final areas = _areas;
    final ready = _text.text.trim().isNotEmpty && n > 0 && !_sending;
    return Scaffold(
      appBar: AppBar(title: Text('Ask ${widget.trade}')),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
          children: [
            Text(
              n == 1
                  ? 'Goes to 1 person in ${widget.trade}. Only they get the alert.'
                  : 'Goes to $n people in ${widget.trade}. Only they get the alert.',
              style: const TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final c in widget.people)
                  pill(c.displayName, icon: Icons.person_outline),
              ],
            ),
            if (areas.isNotEmpty) ...[
              sectionLabel('Where?'),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('No spot', style: TextStyle(fontSize: 12)),
                    selected: _area.isEmpty,
                    onSelected: (_) => setState(() => _area = ''),
                  ),
                  for (final a in areas)
                    ChoiceChip(
                      avatar: const Icon(Icons.place_outlined, size: 16, color: kGold),
                      label: Text(a, style: const TextStyle(fontSize: 12)),
                      selected: _area == a,
                      onSelected: (_) => setState(() => _area = a),
                    ),
                ],
              ),
            ],
            sectionLabel('Pick a question or write your own'),
            for (final q in _quick)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: OutlinedButton(
                  onPressed: () => _text.text = q,
                  style: OutlinedButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    foregroundColor: Colors.white,
                    backgroundColor:
                        _text.text == q ? kGold.withValues(alpha: 0.15) : null,
                    side: BorderSide(color: _text.text == q ? kGold : kLine),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                  child: Text(q, style: const TextStyle(fontSize: 14)),
                ),
              ),
            const SizedBox(height: 8),
            TextField(
              controller: _text,
              minLines: 2,
              maxLines: 5,
              maxLength: 300,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Your question…',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: ready ? _sendIt : null,
              style: FilledButton.styleFrom(
                backgroundColor: kGold,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: _sending
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.black))
                  : const Icon(Icons.send),
              label: Text(n == 1 ? 'Send to 1 person' : 'Send to $n people'),
            ),
            const SizedBox(height: 10),
            const Text(
              'They answer with one tap: Go ahead · Give me 30 min · Not today, '
              'or a short note. You get an alert when they answer, and it all '
              'shows in the Job Feed.',
              style: TextStyle(color: Colors.white38, fontSize: 12, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}
