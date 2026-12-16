import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'brand.dart';
import 'delete_info_screen.dart';
import 'paywall_screen.dart' show kPrivacyUrl, kTermsUrl;

/// Privacy & Terms in plain English, with links to the full versions on
/// goldenapexapps.com.
class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key});

  Future<void> _open(BuildContext context, String url) async {
    final ok = await launchUrl(Uri.parse(url),
        mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      toast(context, 'Couldn\'t open the page. Visit goldenapexapps.com.');
    }
  }

  Widget _point(IconData icon, String title, String body) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: kGold, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 3),
                  Text(body,
                      style: const TextStyle(
                          color: Colors.white70, fontSize: 13.5, height: 1.4)),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _linkButton(BuildContext context, String label, String url) =>
      OutlinedButton.icon(
        onPressed: () => _open(context, url),
        icon: const Icon(Icons.open_in_new, size: 18, color: kGold),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 14),
          side: const BorderSide(color: kGold),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Privacy & Terms'),
        actions: [homeButton(context)],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          sectionLabel('Privacy, in plain English'),
          _point(Icons.phone_iphone, 'Your info lives on your phone',
              'Your profile, your jobs, contacts and the feed are kept on '
                  'your phone.'),
          _point(Icons.lock_outline, 'Locked end-to-end',
              'Job details and posts are locked on your phone before they '
                  'leave it. Our relay only passes along locked copies so '
                  'team phones can catch up. Posts are cleared off it within '
                  '30 days, and finished jobs 90 days after they\'re '
                  'finished. We can\'t open them.'),
          _point(Icons.notifications_outlined, 'Alerts say nothing private',
              'Alerts go through Apple and Google and only say something like '
                  '"New update on your job." To send them we keep your '
                  'phone\'s alert token, your alert hours and time zone.'),
          _point(Icons.reply, 'Quick answers',
              'Got it, On my way and Can\'t, sent from an alert button, travel '
                  'as a short code so they work from the lock screen. They '
                  'carry no names or job details.'),
          _point(Icons.mic_none, 'Hey Siri (iPhone)',
              'Siri turns your words into text, and Apple handles that. '
                  '1MedCall only gets the text as a draft. Nothing is sent '
                  'until you check it and tap Send.'),
          _point(Icons.credit_card, 'Payments',
              'Apple or Google handles all payments. We only check with them '
                  'that a plan is active and how many seats it has. We never '
                  'see your card.'),
          _point(Icons.block, 'No ads. No tracking. Never sold.',
              'No ad networks, no tracking, no selling or sharing your info.'),
          _point(Icons.delete_outline, 'Removing your info',
              'Tap 👤 Your profile, then Delete my info, to erase everything '
                  'on this phone and take you off every job. If the Administrator who '
                  'pays leaves or deletes a job others are on, it\'s held '
                  'read-only for 30 days in case someone needs to take it '
                  'over, then deleted. Questions? Email '
                  'info@goldenapexapps.com.'),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const DeleteInfoScreen())),
              icon: const Icon(Icons.delete_forever_outlined,
                  size: 18, color: Colors.redAccent),
              label: const Text('Delete my info',
                  style: TextStyle(color: Colors.redAccent)),
            ),
          ),
          _linkButton(context, 'Read the full Privacy Policy', kPrivacyUrl),
          const SizedBox(height: 8),
          sectionLabel('Terms, in plain English'),
          _point(Icons.star_outline, 'Plans',
              'The person who buys the plan pays. The team is free. Plans '
                  'renew automatically through Apple or Google. After the 7-day free trial you\'re '
                  'charged unless you cancel at least 24 hours before it ends. '
                  'Manage or cancel in your Apple ID or Google Play '
                  'subscriptions.'),
          _point(Icons.pause_circle_outline, 'If a plan ends',
              'Jobs on that plan pause. You can still read them, but '
                  'posting and inviting stop until the plan is renewed.'),
          _point(Icons.health_and_safety_outlined, 'Not a safety system',
              'Alerts can be late or missed. Don\'t count on 1MedCall for '
                  'emergencies or safety-critical warnings. In an emergency, '
                  'call 911 and follow your site\'s safety plan.'),
          _point(Icons.medical_information_outlined, 'Not a medical device',
              '1MedCall is a messaging app for your team. It is not a medical '
                  'device, it gives no medical advice, and it does not replace '
                  'your facility\'s paging, emergency, scheduling or records '
                  'systems. Please don\'t send patient names, health details '
                  'or records in it.'),
          _point(Icons.description_outlined, 'Messages only',
              'Posts here help the team stay in touch. There is no time '
                  'keeping, and no documents or records are stored or handled. '
                  'The I\'m On The Job list only shows what people tap, keeps '
                  'no hours and clears at midnight. It isn\'t proof that '
                  'anyone worked or is owed pay. Posts are cleared after 30 '
                  'days and there are no backups.'),
          _point(Icons.how_to_reg_outlined, 'I\'m On The Job check-in',
              'Checking in is voluntary and only tells the team you\'re '
                  'here. No location is read and no hours or history are '
                  'kept; it clears at midnight. Owners and leads shouldn\'t '
                  'use it as a time clock, attendance record, or for pay, '
                  'scheduling decisions or discipline.'),
          _point(Icons.gavel, 'What you post',
              'You\'re responsible for what you post. Keep it lawful and '
                  'about the work. Tap ⋮ on any post to report it or mute '
                  'someone. The Administrator can remove anyone; Supers and General '
                  'Team Leads can remove people in their own team. Reports '
                  'emailed to us are '
                  'reviewed within 24 hours.'),
          _linkButton(context, 'Read the full Terms of Service', kTermsUrl),
          const SizedBox(height: 24),
          const Text(
            'GoldenApexApps LLC · Newcastle, California\n'
            'info@goldenapexapps.com',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white38, fontSize: 12, height: 1.5),
          ),
        ],
      ),
    );
  }
}
