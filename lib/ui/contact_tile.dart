import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../data/contacts.dart';
import 'brand.dart';

/// One tap to call, text, or email — straight from the phone's own apps.
class ContactActions {
  static Future<void> call(BuildContext context, CrewContact c) => _go(
      context, Uri(scheme: 'tel', path: c.phoneDigits), c.phone, 'calls');

  static Future<void> text(BuildContext context, CrewContact c) => _go(
      context, Uri(scheme: 'sms', path: c.phoneDigits), c.phone, 'texting');

  static Future<void> email(BuildContext context, CrewContact c) => _go(
      context, Uri(scheme: 'mailto', path: c.email.trim()), c.email.trim(), 'email');

  /// If the phone can't open it (no SIM, no mail app), copy it instead so
  /// it's never a dead end.
  static Future<void> _go(
      BuildContext context, Uri uri, String value, String what) async {
    var ok = false;
    try {
      ok = await launchUrl(uri);
    } catch (_) {}
    if (!ok && context.mounted) {
      await Clipboard.setData(ClipboardData(text: value));
      if (context.mounted) {
        toast(context, 'This phone can\'t do $what right now. Copied: $value');
      }
    }
  }
}

/// A contact card: name, title · role · company, role tag, optional job
/// tags, and call / text / email buttons.
class ContactTile extends StatelessWidget {
  final CrewContact contact;
  final List<String> jobNames; // shown on the main list
  final ValueChanged<String>? onJobTap;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool isMe;

  const ContactTile({
    super.key,
    required this.contact,
    this.jobNames = const [],
    this.onJobTap,
    this.onTap,
    this.trailing,
    this.isMe = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = contact;
    return panelCard(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isMe ? '${c.displayName} (you)' : c.displayName,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      if (c.subtitle.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(c.subtitle,
                            style: const TextStyle(
                                color: Colors.white60, fontSize: 13)),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                pill(roleShort(c.role),
                    color: c.role == 'other' ? Colors.white54 : kGold),
                ?trailing,
              ],
            ),
            if (jobNames.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final n in jobNames)
                    InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: onJobTap == null ? null : () => onJobTap!(n),
                      child: pill(n,
                          color: Colors.white70, icon: Icons.apartment),
                    ),
                ],
              ),
            ],
            if (!isMe && (c.hasPhone || c.hasEmail)) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  if (c.hasPhone) ...[
                    _btn(Icons.call, 'Call',
                        () => ContactActions.call(context, c)),
                    _btn(Icons.sms_outlined, 'Text',
                        () => ContactActions.text(context, c)),
                  ],
                  if (c.hasEmail)
                    _btn(Icons.email_outlined, 'Email',
                        () => ContactActions.email(context, c)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _btn(IconData icon, String label, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: TextButton.icon(
          onPressed: onTap,
          icon: Icon(icon, size: 18, color: kGold),
          label: Text(label, style: const TextStyle(color: Colors.white)),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            visualDensity: VisualDensity.compact,
          ),
        ),
      );
}
