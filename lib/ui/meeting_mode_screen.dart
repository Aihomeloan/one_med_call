import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../data/job_store.dart';
import '../services/crew_service.dart';
import 'brand.dart';
import 'invite_code_screen.dart';

/// Meeting Mode: one big QR on the lead's phone. Each person scans it, taps
/// their role, and shows up right here ("✅ Mike Lopez · Flooring"). As soon
/// as one joins, a fresh single-use code takes its place. Everyone joins as
/// team; the Administrator can give someone more access later from the Team list.
class MeetingModeScreen extends StatefulWidget {
  final JobInfo job;
  const MeetingModeScreen({super.key, required this.job});

  @override
  State<MeetingModeScreen> createState() => _MeetingModeScreenState();
}

class _MeetingModeScreenState extends State<MeetingModeScreen> {
  NewInvite? _current;
  int _joined = 0;
  bool _making = false;
  bool _full = false;
  bool _checking = false;
  String? _error;
  Timer? _poll;
  late JobInfo _job = widget.job;
  Set<String>? _before; // who was already on the job when this opened
  List<Member> _new = []; // who joined while it's been open

  @override
  void initState() {
    super.initState();
    _next();
    _people();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _check());
  }

  @override
  void dispose() {
    _poll?.cancel();
    // Don't leave an unused code holding a seat.
    final c = _current;
    if (c != null) {
      CrewService.cancelInvite(widget.job, c.code.lookupId).catchError((_) {});
    }
    super.dispose();
  }

  Future<void> _next() async {
    if (_making) return;
    setState(() {
      _making = true;
      _error = null;
    });
    try {
      final inv = await CrewService.createInvite(widget.job, role: 'sub');
      if (!mounted) {
        CrewService.cancelInvite(widget.job, inv.code.lookupId)
            .catchError((_) {});
        return;
      }
      setState(() {
        _current = inv;
        _making = false;
        _full = false;
      });
    } catch (e) {
      if (!mounted) return;
      final msg = friendlyError(e);
      setState(() {
        _current = null;
        _making = false;
        _full = e.toString().contains('no_seats_left');
        _error = _full ? null : msg;
      });
    }
  }

  /// Has the code on screen been used yet?
  Future<void> _check() async {
    final c = _current;
    if (c == null || _making || _checking) return;
    _checking = true;
    try {
      final pending = await CrewService.pendingInvites(widget.job);
      final stillWaiting = pending.any((p) => p.lookupId == c.code.lookupId);
      if (!stillWaiting && mounted && _current == c) {
        setState(() {
          _joined++;
          _current = null;
        });
        _next();
      }
    } catch (_) {
      // No signal for a moment — keep showing the same code.
    }
    // Someone joined but their name or role isn't in yet: look again.
    final waiting = _new.length < _joined ||
        _new.any((m) => !m.hasProfile || m.contact.trade.trim().isEmpty);
    if (waiting) await _people();
    _checking = false;
  }

  /// Everyone on the job now, so the new ones can be listed by name.
  Future<void> _people() async {
    try {
      final c = await CrewService.creds(widget.job.jobId);
      final ms = await CrewService.members(c, edits: _job.cardEdits);
      // Someone tapped "my role isn't listed" and typed theirs: add it to
      // the job for everyone, right now.
      try {
        final j = await CrewService.adoptTrades(_job, ms);
        if (j != null) _job = j;
      } catch (_) {}
      if (!mounted) return;
      if (_before == null) {
        setState(() => _before = {for (final m in ms) m.memberId});
        return;
      }
      setState(() => _new = [
            for (final m in ms)
              if (!_before!.contains(m.memberId)) m
          ]);
    } catch (_) {}
  }

  Future<void> _newCode() async {
    final c = _current;
    setState(() => _current = null);
    if (c != null) {
      try {
        await CrewService.cancelInvite(widget.job, c.code.lookupId);
      } catch (_) {}
    }
    await _next();
  }

  @override
  Widget build(BuildContext context) {
    final c = _current;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Meeting Mode'),
        actions: [homeButton(context)],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          children: [
            Text(widget.job.name,
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            const Text(
              'Team: open 1MedCall → Join with code → Scan',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 20),
            Center(
              child: Container(
                width: 300,
                height: 300,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                ),
                padding: const EdgeInsets.all(14),
                child: c != null
                    ? QrImageView(
                        data: qrDataFor(c.code.display),
                        version: QrVersions.auto,
                        backgroundColor: Colors.white,
                      )
                    : Center(
                        child: _full
                            ? const Text('All seats are used',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: Colors.black,
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold))
                            : _error != null
                                ? Text(_error!,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: Colors.black))
                                : const CircularProgressIndicator(
                                    color: Colors.black),
                      ),
              ),
            ),
            const SizedBox(height: 14),
            if (c != null)
              SelectableText(
                c.code.display,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: kGold,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                  fontFamily: 'Courier',
                ),
              ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: kPanel,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: kGold.withValues(alpha: 0.5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.how_to_reg, color: kGold),
                      const SizedBox(width: 8),
                      Text(
                        _joined == 1 ? '1 person joined' : '$_joined people joined',
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  for (final m in _new.reversed)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          const Icon(Icons.check_circle, color: kGold, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              m.hasProfile && m.contact.name.isNotEmpty
                                  ? m.contact.displayName
                                  : 'Joining…',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            m.contact.trade.trim().isEmpty
                                ? 'picking role…'
                                : m.contact.trade,
                            style: TextStyle(
                                color: m.contact.trade.trim().isEmpty
                                    ? Colors.white38
                                    : kGold),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _making ? null : _newCode,
                    icon: const Icon(Icons.refresh),
                    label: const Text('New code'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.check),
                    label: const Text('Done'),
                    style: FilledButton.styleFrom(
                      backgroundColor: kGold,
                      foregroundColor: Colors.black,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: () => textACode(context, widget.job),
              icon: const Icon(Icons.sms_outlined, color: kGold),
              label: const Text('Someone not here? Text them a code',
                  style: TextStyle(color: kGold)),
            ),
            const SizedBox(height: 6),
            const Text(
              'Each code works once. A new one appears after each person joins. '
              'When you tap Done, the unused code is canceled so it doesn\'t '
              'hold a seat. Turn your screen brightness up for easy scanning.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white38, fontSize: 12, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}
