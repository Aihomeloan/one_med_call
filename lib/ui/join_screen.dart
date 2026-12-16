import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../data/job_store.dart';
import '../data/profile.dart';
import '../data/trades.dart';
import '../services/crew_service.dart';
import 'brand.dart';
import 'scan_screen.dart';

/// Join a job with the one-time code from the Administrator: type it or scan it.
/// Pops with the joined JobInfo.
class JoinScreen extends StatefulWidget {
  const JoinScreen({super.key});

  @override
  State<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends State<JoinScreen> {
  final _code = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const ScanScreen()),
    );
    if (raw == null || !mounted) return;
    final code = CrewService.parseAny(raw);
    if (code == null) {
      toast(context, 'That QR isn\'t a 1MedCall code.');
      return;
    }
    _code.text = code.display;
    await _join();
  }

  Future<void> _join() async {
    FocusScope.of(context).unfocus();
    final code = CrewService.parseAny(_code.text);
    if (code == null) {
      toast(context, 'Codes are 20 letters and numbers, like ABCD-EFGH-JKMN-PQRS-TUVW.');
      return;
    }
    final me = await ProfileStore.load();
    if (!mounted) return;
    if (me == null || !me.isComplete) {
      toast(context, 'Finish your profile first.');
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await CrewService.join(code);
      if (!mounted) return;
      final JobInfo job = res.job;
      // One tap: which of this job's roles is yours? It goes on your card
      // and the Administrator sees it right away.
      final slotTrade = res.slot?.trade ?? '';
      var trade = slotTrade.isNotEmpty ? slotTrade : me.trade;
      final ask = slotTrade.isEmpty && job.trades.isNotEmpty;
      if (ask) {
        final picked = await _pickTrade(job, me.trade);
        if (picked != null) trade = picked;
      }
      if (trade.trim().isNotEmpty && trade != me.trade) {
        await ProfileStore.save(me.withTrade(trade));
        await CrewService.pushMyProfileEverywhere();
      }
      if (!mounted) return;
      final spot = res.slot == null || res.slot!.isEmpty
          ? (trade.isEmpty ? '' : ' · $trade')
          : ' as ${res.slot!.label}';
      if (ask) {
        // They already saw "You're on the job" with the role chips.
        toast(context, 'Joined "${job.name}"$spot. Your card is shared with this team only.');
        Navigator.of(context).pop(job);
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (dc) => AlertDialog(
          icon: const Icon(Icons.check_circle, color: kGold, size: 48),
          title: const Text('You\'re on the job'),
          content: Text('You joined "${job.name}"$spot.\n\n'
              'Your contact card was shared with this team only, locked end-to-end.'),
          actions: [
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: kGold, foregroundColor: Colors.black),
              onPressed: () => Navigator.of(dc).pop(),
              child: const Text('Open job'),
            ),
          ],
        ),
      );
      if (mounted) Navigator.of(context).pop(job);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      toast(context, friendlyError(e));
    }
  }

  /// "What's your role on this job?" — the job's roles as big chips, with
  /// the one from your profile already picked. Null = keep what you have.
  Future<String?> _pickTrade(JobInfo job, String current) {
    final cur = current.trim().toLowerCase();
    return showModalBottomSheet<String>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: kPanel,
      builder: (sc) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          children: [
            const Icon(Icons.check_circle, color: kGold, size: 40),
            const SizedBox(height: 8),
            Text('You\'re on "${job.name}"',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            const Text('Tap your role',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final t in job.trades)
                  ChoiceChip(
                    label: Text(t),
                    selected: t.trim().toLowerCase() == cur,
                    selectedColor: kGold,
                    labelStyle: TextStyle(
                        color: t.trim().toLowerCase() == cur
                            ? Colors.black
                            : Colors.white),
                    onSelected: (_) => Navigator.of(sc).pop(t),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () async {
                final typed = await _typeTrade(sc);
                if (typed != null && sc.mounted) Navigator.of(sc).pop(typed);
              },
              icon: const Icon(Icons.add, color: kGold),
              label: const Text('My role isn\'t listed'),
            ),
            TextButton(
              onPressed: () => Navigator.of(sc).pop(),
              child: Text(current.isNotEmpty ? 'Keep "$current"' : 'Skip for now'),
            ),
          ],
        ),
      ),
    );
  }

  /// Type your role (with matches from the full role list as you type).
  /// It goes on your card and gets added to the job for everyone.
  Future<String?> _typeTrade(BuildContext ctx) {
    final c = TextEditingController();
    final all = allTrades();
    return showDialog<String>(
      context: ctx,
      builder: (dc) => StatefulBuilder(
        builder: (dc, set) {
          final q = c.text.trim().toLowerCase();
          final hits = q.length < 2
              ? const <String>[]
              : [for (final t in all) if (t.toLowerCase().contains(q)) t]
                  .take(6)
                  .toList();
          return AlertDialog(
            title: const Text('Your role'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: c,
                  autofocus: true,
                  maxLength: 40,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(hintText: 'e.g. Firestopping'),
                  onChanged: (_) => set(() {}),
                ),
                if (hits.isNotEmpty)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final t in hits)
                        ActionChip(
                          label: Text(t, style: const TextStyle(fontSize: 12)),
                          onPressed: () => Navigator.of(dc).pop(t),
                        ),
                    ],
                  ),
                const SizedBox(height: 8),
                const Text(
                  'It\'s added to this job\'s roles for everyone.',
                  style: TextStyle(color: Colors.white38, fontSize: 12),
                ),
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(dc).pop(),
                  child: const Text('Cancel')),
              FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: kGold, foregroundColor: Colors.black),
                onPressed: () {
                  final t = c.text.trim();
                  if (t.isNotEmpty) Navigator.of(dc).pop(t);
                },
                child: const Text('Add'),
              ),
            ],
          );
        },
      ),
    ).whenComplete(() => Future.delayed(const Duration(seconds: 1), c.dispose));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Join a job'),
        actions: [homeButton(context)],
      ),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 40),
          children: [
            const Icon(Icons.groups_2_outlined, color: kGold, size: 56),
            const SizedBox(height: 12),
            const Text(
              'Get the code from your Administrator or Department Head.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _busy ? null : _scan,
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Scan QR code'),
              style: FilledButton.styleFrom(
                backgroundColor: kGold,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
            const SizedBox(height: 22),
            const Row(
              children: [
                Expanded(child: Divider(color: kLine)),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: Text('or type it', style: TextStyle(color: Colors.white38)),
                ),
                Expanded(child: Divider(color: kLine)),
              ],
            ),
            const SizedBox(height: 22),
            TextField(
              controller: _code,
              textAlign: TextAlign.center,
              textCapitalization: TextCapitalization.characters,
              autocorrect: false,
              enableSuggestions: false,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\- ]')),
                LengthLimitingTextInputFormatter(30),
              ],
              style: const TextStyle(
                  fontSize: 18, letterSpacing: 1.5, fontFamily: 'Courier'),
              decoration: const InputDecoration(
                hintText: 'ABCD-EFGH-JKMN-PQRS-TUVW',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => _join(),
            ),
            const SizedBox(height: 14),
            OutlinedButton(
              onPressed: _busy ? null : _join,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: _busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Join'),
            ),
            const SizedBox(height: 20),
            const Text(
              'Each code works once. No 0, O, 1, I or L in codes, so they\'re '
              'easy to read out loud.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white38, fontSize: 12, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}
