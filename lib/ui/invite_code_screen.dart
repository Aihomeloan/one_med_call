import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import '../data/job_store.dart';
import '../services/crew_service.dart';
import 'brand.dart';

/// "Text a code": a one-time team code for someone who isn't standing there.
/// They join as team and tap their role; the Administrator can give them more access
/// later from the Team list.
Future<void> textACode(BuildContext context, JobInfo job) async {
  try {
    final inv = await CrewService.createInvite(job, role: 'sub');
    if (!context.mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => InviteCodeScreen(
        job: job,
        display: inv.code.display,
        role: inv.role,
        slot: inv.slot,
        expiresAt: inv.expiresAt,
      ),
    ));
  } catch (e) {
    if (context.mounted) toast(context, friendlyError(e));
  }
}

/// What goes inside the QR. The app pulls the code out of it.
String qrDataFor(String display) => '1CREWCALL $display';

/// Shows a one-time code big, as a QR, with Share and Copy.
class InviteCodeScreen extends StatelessWidget {
  final JobInfo job;
  final String display; // ABCD-EFGH-JKMN-PQRS-TUVW
  final String role;
  final SlotInfo slot;
  final DateTime? expiresAt;

  const InviteCodeScreen({
    super.key,
    required this.job,
    required this.display,
    required this.role,
    required this.slot,
    this.expiresAt,
  });

  String get _shareText =>
      'You\'re invited to "${job.name}" on 1MedCall'
      '${slot.isEmpty ? '' : ' as ${slot.label}'}.\n\n'
      '1. Install 1MedCall (free on the App Store and Google Play).\n'
      '2. Set up your profile.\n'
      '3. Tap "Join with code" and enter:\n\n'
      '$display\n\n'
      'This code works once and expires in 7 days.';

  Future<void> _share(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(ShareParams(
      text: _shareText,
      subject: '1MedCall invite: ${job.name}',
      sharePositionOrigin:
          box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Invite code'),
        actions: [homeButton(context)],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 40),
        children: [
          Text(job.name,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Center(
            child: pill('${roleLabel(role)} · ${slot.label}'),
          ),
          if (slot.note.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(slot.note,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white54, fontSize: 13)),
          ],
          const SizedBox(height: 20),
          Center(
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              padding: const EdgeInsets.all(12),
              child: QrImageView(
                data: qrDataFor(display),
                version: QrVersions.auto,
                size: 240,
                backgroundColor: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 20),
          SelectableText(
            display,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: kGold,
              fontSize: 22,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.5,
              fontFamily: 'Courier',
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Works once · expires ${expiresAt == null ? 'in 7 days' : fmtUntil(expiresAt!)}',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: () => _share(context),
            icon: const Icon(Icons.ios_share),
            label: const Text('Send by text or email'),
            style: FilledButton.styleFrom(
              backgroundColor: kGold,
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: display));
              if (context.mounted) toast(context, 'Code copied.');
            },
            icon: const Icon(Icons.copy),
            label: const Text('Copy code'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Standing next to them? Have them tap "Join with code" and scan '
            'this QR. Once it\'s used, this spot shows on your Team list.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white38, fontSize: 12, height: 1.4),
          ),
        ],
      ),
    );
  }
}
