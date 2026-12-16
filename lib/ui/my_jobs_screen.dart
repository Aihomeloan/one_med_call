import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';
import '../core/key_store.dart';
import '../data/contacts.dart';
import '../data/feed_store.dart';
import '../data/job_store.dart';
import '../data/profile.dart';
import '../services/feed_service.dart';
import '../services/billing_service.dart';
import '../services/crew_service.dart';
import '../services/push_service.dart';
import '../services/voice_service.dart';
import 'alerts_screen.dart';
import '../dev/self_test_screen.dart';
import 'all_contacts_screen.dart';
import 'brand.dart';
import 'create_job_screen.dart';
import 'crew_call_screen.dart';
import 'how_to_screen.dart';
import 'job_feed_screen.dart';
import 'job_home_screen.dart';
import 'join_screen.dart';
import 'paywall_screen.dart';
import 'profile_screen.dart';

/// Home screen. Every job you're on — as Administrator on some, team lead on others —
/// with + New job and Join with code always at the bottom.
class MyJobsScreen extends StatefulWidget {
  const MyJobsScreen({super.key});

  @override
  State<MyJobsScreen> createState() => _MyJobsScreenState();
}

class _MyJobsScreenState extends State<MyJobsScreen>
    with WidgetsBindingObserver {
  Profile? _me;
  List<JobInfo> _jobs = [];
  Map<String, int> _crewCount = {};
  Map<String, int> _unread = {};
  bool _loading = true;
  bool _showAlertsCard = false;
  bool _isGc = false; // Administrator on at least one job
  JobStatus? _planStatus; // plan + seats, from one of your Administrator jobs

  @override
  void initState() {
    super.initState();
    // Tapping an alert opens that job's feed.
    PushService.onOpenJob = _openFromAlert;
    _load().then((_) {
      final pending = PushService.takePending();
      if (pending != null) _openFromAlert(pending);
      _checkVoice();
    });
    // "Hey Siri, Team Call with 1MedCall"
    WidgetsBinding.instance.addObserver(this);
    VoiceService.listen(_checkVoice);
  }

  @override
  void dispose() {
    if (PushService.onOpenJob == _openFromAlert) PushService.onOpenJob = null;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkVoice();
  }

  bool _voiceBusy = false;

  /// Siri heard a Team Call message: open a Team Call with it filled in.
  /// More than one job you run? Pick which one first.
  Future<void> _checkVoice() async {
    if (_voiceBusy) return;
    _voiceBusy = true;
    try {
      final msg = await VoiceService.takePending();
      if (msg == null || !mounted) return;
      final mine = _jobs.isEmpty ? await JobStore.list() : _jobs;
      final runs = mine.where((j) => j.isBoss).toList();
      if (!mounted) return;
      if (runs.isEmpty) {
        toast(context,
            'Team Calls come from the Administrator, Director or Department Head.');
        return;
      }
      JobInfo? job = runs.length == 1 ? runs.first : null;
      job ??= await showModalBottomSheet<JobInfo>(
        context: context,
        backgroundColor: kPanel,
        builder: (sc) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              const Text('Team Call on which job?',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text('"$msg"', style: const TextStyle(color: Colors.white60)),
              const SizedBox(height: 8),
              for (final j in runs)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.campaign_outlined, color: kGold),
                  title: Text(j.name),
                  onTap: () => Navigator.of(sc).pop(j),
                ),
            ],
          ),
        ),
      );
      final picked = job;
      if (picked == null || !mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => CrewCallScreen(job: picked, note: msg),
      ));
    } finally {
      _voiceBusy = false;
    }
  }

  Future<void> _openFromAlert(String jobId) async {
    final job = await JobStore.load(jobId);
    if (job == null || !mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => JobFeedScreen(job: job),
    ));
    _load();
  }

  Future<void> _openAlerts() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AlertsScreen()),
    );
    _load();
  }

  Future<void> _load() async {
    final me = await ProfileStore.load();
    final jobs = await JobStore.list();
    final counts = <String, int>{};
    final unread = <String, int>{};
    for (final j in jobs) {
      counts[j.jobId] = (await ContactCache.load(j.jobId)).length;
      final me = (await KeyStore.load(j.jobId))?.memberId ?? '';
      unread[j.jobId] = FeedService.unread(await FeedStore.load(j.jobId), me);
    }
    final isGc = jobs.any((j) => j.myRole == 'gc');
    final showAlerts = jobs.isNotEmpty &&
        !await PushService.isAllowed() &&
        !await PushService.askedBefore();
    if (!mounted) return;
    setState(() {
      _showAlertsCard = showAlerts;
      _isGc = isGc;
      _me = me;
      _jobs = jobs;
      _crewCount = counts;
      _unread = unread;
      _loading = false;
    });
    if (isGc) _loadPlan();
  }

  Future<void> _openJob(JobInfo j) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => JobHomeScreen(job: j)),
    );
    _load();
  }

  Future<void> _newJob() async {
    if (_me == null) return;
    final job = await Navigator.of(context).push<JobInfo>(
      MaterialPageRoute(builder: (_) => CreateJobScreen(me: _me!)),
    );
    await _load();
    if (job != null) PushService.registerAll();
    if (job != null && mounted) {
      toast(context, '"${job.name}" created.');
      // Attach the Administrator's plan to the new job. No plan yet (and plans are
      // required)? Offer the free trial before they invite anyone.
      await BillingService.verifyAll();
      var needsPlan = false;
      try {
        final c = await CrewService.creds(job.jobId);
        needsPlan = (await CrewService.status(c)).needsPlan;
      } catch (_) {}
      if (needsPlan && mounted) {
        await Navigator.of(context).push<bool>(MaterialPageRoute(
          builder: (_) => const PaywallScreen(
              reason: 'Start your free 7-day trial to invite your team'),
        ));
      }
      if (mounted) _openJob(job);
    }
  }

  Future<void> _join() async {
    final job = await Navigator.of(context).push<JobInfo>(
      MaterialPageRoute(builder: (_) => const JoinScreen()),
    );
    await _load();
    if (job != null) PushService.registerAll();
    if (job != null && mounted) _openJob(job);
  }

  void _openHowTo() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => HowToScreen(role: _me?.role ?? CrewRole.gc),
    ));
  }

  Future<void> _editProfile() async {
    if (_me == null) return;
    final p = await Navigator.of(context).push<Profile>(
      MaterialPageRoute(
          builder: (_) => ProfileScreen(role: _me!.role, existing: _me)),
    );
    if (p != null) setState(() => _me = p);
  }

  String _countdown(JobInfo j) {
    final d = j.daysToMoveIn;
    if (d == null) return 'No move-in date';
    if (d > 1) return '$d days to move-in';
    if (d == 1) return 'Move-in tomorrow';
    if (d == 0) return 'Move-in today';
    return 'Move-in was ${-d} days ago';
  }

  Widget _jobCard(JobInfo j) {
    final d = j.daysToMoveIn;
    final crew = _crewCount[j.jobId] ?? 0;
    return panelCard(
      onTap: () => _openJob(j),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(j.name,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.bold)),
                ),
                if ((_unread[j.jobId] ?? 0) > 0) ...[
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: kGold,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text('${_unread[j.jobId]} new',
                        style: const TextStyle(
                            color: Colors.black,
                            fontSize: 11,
                            fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(width: 6),
                ],
                pill(roleLabel(j.myRole)),
              ],
            ),
            if (j.address.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(j.address,
                  style: const TextStyle(color: Colors.white54, fontSize: 13)),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.timer_outlined,
                    size: 16,
                    color: d != null && d < 0 ? Colors.redAccent : kGold),
                const SizedBox(width: 6),
                Text(_countdown(j), style: const TextStyle(fontSize: 13)),
                const Spacer(),
                const Icon(Icons.groups_outlined, size: 16, color: Colors.white54),
                const SizedBox(width: 4),
                Text(crew == 1 ? '1 person' : '$crew people',
                    style: const TextStyle(color: Colors.white54, fontSize: 12)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Plan + seats from one of your Administrator jobs (they all share the same plan).
  Future<void> _loadPlan() async {
    for (final j in _jobs) {
      if (j.myRole != 'gc') continue;
      try {
        final c = await CrewService.creds(j.jobId);
        final st = await CrewService.status(c);
        if (mounted) setState(() => _planStatus = st);
        return;
      } catch (_) {}
    }
  }

  Future<void> _openPlans() async {
    // A plan hangs on a job you run, so make the first job first.
    if (!_jobs.any((j) => j.myRole == 'gc')) {
      toast(context, 'Make your first job first, then start your plan.');
      return;
    }
    final st = _planStatus;
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => PaywallScreen(
        reason: st?.plan == null ? 'Get your whole team on 1MedCall' : 'Your plan',
        seatsNeeded: (st?.seatsUsed ?? 0) + 1,
        current: st?.plan,
      ),
    ));
    if (ok == true) _loadPlan();
  }

  Widget _planCard() {
    final st = _planStatus;
    final plan = st?.plan;
    final String title;
    final String sub;
    if (plan != null && plan.isActive && !(st?.paused ?? false)) {
      title = '⭐ ${plan.seats}-seat plan${plan.status == 'trial' ? ' · free trial' : ''}';
      sub = '${st!.seatsUsed} of ${st.seatLimit} seats used across your jobs';
    } else if (st?.paused ?? false) {
      title = '⭐ Plan ended';
      sub = 'Your jobs are paused. Tap to renew.';
    } else {
      title = '⭐ Your plan';
      sub = 'No plan yet. Start your free 7-day trial.';
    }
    return panelCard(
      border: kGold,
      onTap: _openPlans,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 2),
                  Text(sub,
                      style: const TextStyle(color: Colors.white60, fontSize: 13)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: kGold),
          ],
        ),
      ),
    );
  }

  Widget _alertsCard() => panelCard(
        border: kGold,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
          child: Row(
            children: [
              const Icon(Icons.notifications_active, color: kGold),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Turn on job alerts so you never miss an All Staff Update or a Team Call.',
                  style: TextStyle(height: 1.35),
                ),
              ),
              TextButton(
                onPressed: () async {
                  await PushService.requestPermission();
                  if (mounted) _openAlerts();
                },
                child: const Text('Turn on', style: TextStyle(color: kGold)),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Jobs'),
        actions: [
          Tooltip(
            message: 'Plans',
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Center(
                child: InkWell(
                  onTap: _openPlans,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(
                      border: Border.all(color: kGold),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Text('\$',
                        style: TextStyle(
                            color: kGold, fontWeight: FontWeight.bold, fontSize: 16)),
                  ),
                ),
              ),
            ),
          ),
          if (kDebugMode)
            IconButton(
              tooltip: 'Security self-test',
              icon: const Icon(Icons.verified_user_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SelfTestScreen()),
              ),
            ),
          IconButton(
            tooltip: 'How to use',
            icon: const Icon(Icons.help_outline),
            onPressed: _openHowTo,
          ),
          IconButton(
            tooltip: 'Job alerts',
            icon: const Icon(Icons.notifications_outlined),
            onPressed: _openAlerts,
          ),
          IconButton(
            tooltip: 'All contacts',
            icon: const Icon(Icons.contacts_outlined),
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AllContactsScreen()),
              );
              _load();
            },
          ),
          IconButton(
            tooltip: 'Your profile',
            icon: const Icon(Icons.person_outline),
            onPressed: _editProfile,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: _jobs.isEmpty
                  ? ListView(
                      children: [
                        const SizedBox(height: 56),
                        // Show off the logo: big, rounded, with a soft gold glow.
                        Center(
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(36),
                              boxShadow: [
                                BoxShadow(
                                  color: kGold.withValues(alpha: 0.35),
                                  blurRadius: 40,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(36),
                              child: Image.asset('assets/branding/icon.png',
                                  width: 220, height: 220, fit: BoxFit.cover),
                            ),
                          ),
                        ),
                        const SizedBox(height: 28),
                        const Text(
                          'No jobs yet.\nCreate one, or join with the code from your Administrator.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white54, height: 1.5),
                        ),
                        const SizedBox(height: 12),
                        Center(
                          child: TextButton.icon(
                            onPressed: _openHowTo,
                            icon: const Icon(Icons.help_outline, color: kGold),
                            label: const Text('How 1MedCall works',
                                style: TextStyle(color: kGold)),
                          ),
                        ),
                      ],
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      children: [
                        if (_isGc) _planCard(),
                        if (_showAlertsCard) _alertsCard(),
                        for (final j in _jobs) _jobCard(j),
                      ],
                    ),
            ),
      bottomNavigationBar: _me == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _newJob,
                        icon: const Icon(Icons.add),
                        label: const Text('New job'),
                        style: FilledButton.styleFrom(
                          backgroundColor: kGold,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _join,
                        icon: const Icon(Icons.qr_code_scanner, color: kGold),
                        label: const Text('Join with code'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          side: const BorderSide(color: kGold),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
