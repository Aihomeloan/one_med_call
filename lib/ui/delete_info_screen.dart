import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/delete_service.dart';
import 'brand.dart';
import 'welcome_screen.dart';

/// Erase 1MedCall from this phone and take you off every job.
class DeleteInfoScreen extends StatefulWidget {
  const DeleteInfoScreen({super.key});

  @override
  State<DeleteInfoScreen> createState() => _DeleteInfoScreenState();
}

class _DeleteInfoScreenState extends State<DeleteInfoScreen> {
  int _gcJobs = 0;
  int _otherJobs = 0;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    DeleteService.summary().then((s) {
      if (!mounted) return;
      setState(() {
        _gcJobs = s.gcJobs;
        _otherJobs = s.otherJobs;
        _loading = false;
      });
    });
  }

  String _jobs(int n) => n == 1 ? '1 job' : '$n jobs';

  Future<void> _manageSubs() async {
    final url = Platform.isIOS
        ? 'https://apps.apple.com/account/subscriptions'
        : 'https://play.google.com/store/account/subscriptions';
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => AlertDialog(
        title: const Text('Delete everything?'),
        content: Text(_gcJobs > 0
            ? 'Your ${_jobs(_gcJobs)} as Administrator will close for the whole team. '
                'If others are on a job, it\'s held read-only for 30 days in '
                'case someone needs to take it over, then deleted.'
            : 'You\'ll be taken off every job and everything on this phone '
                'will be erased. This can\'t be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dc).pop(false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(dc).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await DeleteService.deleteEverything();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const WelcomeScreen()),
        (_) => false,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      toast(context,
          'No connection. Some of your info is still here. Try again when you have signal.');
    }
  }

  Widget _line(IconData icon, String text, {Color color = Colors.white70}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 12),
            Expanded(
                child: Text(text, style: TextStyle(color: color, height: 1.4))),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Delete my info')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              children: [
                const Text(
                  'This erases 1MedCall from this phone and takes you off '
                  'every job.',
                  style: TextStyle(fontSize: 16, height: 1.4),
                ),
                const SizedBox(height: 18),
                _line(Icons.phone_iphone,
                    'Your profile, jobs, contacts and feed on this phone are erased.'),
                if (_otherJobs > 0)
                  _line(Icons.person_remove_outlined,
                      'You\'re taken off ${_jobs(_otherJobs)}. Your card, keys and '
                      'alerts are removed from the relay. Posts you already made '
                      'stay in the feed for the team.'),
                if (_gcJobs > 0)
                  _line(Icons.warning_amber_rounded,
                      '${_jobs(_gcJobs)} where you\'re the Administrator will close for the '
                      'whole team. If others are on it, it\'s held read-only for '
                      '30 days in case someone needs to take it over, then deleted.',
                      color: Colors.redAccent),
                _line(Icons.star_outline,
                    'This doesn\'t cancel a plan you bought. Cancel it in your '
                    '${Platform.isIOS ? 'Apple ID' : 'Google Play'} subscriptions.'),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _manageSubs,
                    icon: const Icon(Icons.open_in_new, size: 18, color: kGold),
                    label: const Text('Manage subscriptions',
                        style: TextStyle(color: kGold)),
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _busy ? null : _delete,
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.delete_forever_outlined),
                  label: Text(_busy ? 'Deleting…' : 'Delete my info'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                ),
              ],
            ),
    );
  }
}
