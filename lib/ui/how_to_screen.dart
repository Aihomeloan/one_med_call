import 'package:material_ui/material_ui.dart';
import '../data/profile.dart';
import 'brand.dart';
import 'legal_screen.dart';
import 'my_jobs_screen.dart';

class _Step {
  final IconData icon;
  final String title;
  final String body;
  const _Step(this.icon, this.title, this.body);
}

const _bossSteps = [
  _Step(Icons.add_business_outlined, 'Make the job',
      'Tap + New job on My Jobs. Add the name, address, the roles on the '
          'job, the areas or units, and how long it will run (30 days '
          'up to years, or no end date). Bigger job? Add Phase 1, Phase 2… '
          'any time in Edit job.'),
  _Step(Icons.star_outline, 'Start your plan',
      'After you make your first job, tap ⭐ Your plan on My Jobs. The first '
          '7 days are free. Seats are '
          'shared across all your jobs, and the same person on two jobs '
          'only takes one seat. The team never pays.'),
  _Step(Icons.qr_code_2, 'Bring in your people with Meeting Mode',
      'Open the job and tap Meeting Mode. Each person opens 1MedCall, taps '
          'Join with code, scans your screen and taps their role. Done. '
          'You see "✅ Mike · Radiology" pop up as they join. Someone not '
          'there? Tap Text a code and send it to them.'),
  _Step(Icons.add_circle_outline, 'Missed a role? No problem',
      'If someone\'s role isn\'t on the job, they tap "My role isn\'t '
          'listed" and type it in. It\'s added to the job for everyone. '
          'Don\'t want it? Take it off in Edit job and it stays off.'),
  _Step(Icons.engineering_outlined, 'Choose who runs things',
      'Everyone joins as a team member. In Team, tap ⋮ on a person to make them a '
          'Department Head or Director, or back to team member. A Department Head runs the '
          'people who joined with their code; a Director runs their whole '
          'group. Only the Administrator decides.'),
  _Step(Icons.workspace_premium_outlined, 'Hand over the lead',
      'Paying for the job but want a Department Head or Director to run it? In Team, tap ⋮ '
          '→ Hand over the lead. They run everything; you stay on as '
          'Director and keep paying. Take it back any time from the '
          'job screen.'),
  _Step(Icons.medical_services_outlined, 'Role chips: who\'s on what',
      'Tap a role on the job screen (Radiology, Pharmacy…) to see who\'s on '
          'it and call, text or email them. Tap "Ask Radiology a question" and '
          'only that role gets the alert. They answer Go ahead, 30 min or '
          'Not today.'),
  _Step(Icons.campaign_outlined, 'Send an All Staff Update',
      'In the Job Feed, pick All Staff Update for anything everyone needs '
          'to know. Every phone on the job gets the alert, and each person '
          'taps Got it so you can see who read it.'),
  _Step(Icons.local_shipping_outlined, 'Team Call',
      'Need people somewhere now? Tap Team Call, pick who you need and '
          'send. It comes in as a priority alert, and they answer On my way '
          'or Can\'t. On iPhone, just say "Hey Siri, Team Call with '
          '1MedCall" and speak your message.'),
  _Step(Icons.cleaning_services_outlined, 'Clean-up calls',
      'Set a daily or weekly clean-up time, like 3:15 PM, and the app calls '
          'clean-up for you. Turn it on or off any time. Each person can '
          'mute it in Job alerts.'),
  _Step(Icons.how_to_reg_outlined, 'I\'m On The Job',
      'Tap I\'m On The Job when you start work and I\'m off the job when you\'re done, so the team can see who is on the premises. It only shows what people tap, not where they are. It is not a time clock, it keeps no hours or history, and it clears itself at midnight.'),
  _Step(Icons.contacts_outlined, 'Contacts',
      'Everyone\'s card lands in the job\'s contact booklet, by role or by '
          'name. Add an outside vendor, a surveyor or anyone else by hand. A '
          'lead can fix the cards of their own team; the person gets a '
          'heads-up and the card shows who changed it.'),
  _Step(Icons.date_range, 'Job timeline & finishing up',
      'The job screen shows "Day 45 of 180". You get a reminder a week '
          'before the end date, and the job keeps running until you say '
          'so. Running long? ⋮ → Job timeline → Extend. All done? Finish '
          'job: everyone keeps their copy, and the seats free up.'),
  _Step(Icons.groups_outlined, 'Team & seats',
      'Team shows who\'s on the job and how many seats you\'re using. '
          'Remove someone and they\'re locked out right away. The job gets '
          'a new lock key.'),
];

const _crewSteps = [
  _Step(Icons.person_outline, 'Set up once',
      'Add your first and last name, your phone number and your position '
          '(Team Lead, Team Member, Trainee…). Email is optional. That card '
          'goes with you to every job you join.'),
  _Step(Icons.qr_code_scanner, 'Join with code',
      'At the meeting, tap Join with code and scan the QR on your Administrator, '
          'Director or Department Head\'s phone (or type the code they texted you). Then tap '
          'your role. Not listed? Tap "My role isn\'t listed" and type it. '
          '1MedCall is free for the team.'),
  _Step(Icons.home_work_outlined, 'Your job at a glance',
      'Open the job to see the roles, the areas or units, the phase '
          'being worked now, and how far along the job is.'),
  _Step(Icons.medical_services_outlined, 'Reach any role fast',
      'Tap a role chip to see who\'s on it and call or text them. Need to '
          'know if Radiology is free? Tap "Ask Radiology a '
          'question". Only they get the alert, and you get their answer.'),
  _Step(Icons.how_to_reg_outlined, 'I\'m On The Job',
      'Tap I\'m On The Job when you start work and I\'m off the job when you\'re done, so the team can see who is on the premises. It only shows what people tap, not where they are. It is not a time clock, it keeps no hours or history, and it clears itself at midnight.'),
  _Step(Icons.forum_outlined, 'Post to the Job Feed',
      'Post an Update, ask a Question, flag that you\'re Blocked, or mark '
          'something Done. Everyone on the job sees it. Something out of '
          'line? Tap ⋮ on the post to Report it or Mute that person.'),
  _Step(Icons.notifications_active_outlined, 'Answer the alert',
      'All Staff Updates need a Got it. Team Calls need On my way or '
          'Can\'t. Questions for your role need Go ahead, 30 min or Not '
          'today. On iPhone you can answer right from the alert.'),
  _Step(Icons.tune, 'Set your alert hours',
      'Tap 🔔 on My Jobs. Pick work hours, always, or quiet. Turn clean-up '
          'calls on or off, and send yourself a test alert.'),
  _Step(Icons.badge_outlined, 'Your card, your call',
      'Edit your profile (👤) any time: name, nickname, phone, role. It '
          'updates on every job you\'re on. Only you and your lead can change '
          'your card, and you\'re told if your lead does.'),
  _Step(Icons.lock_outline, 'Your info stays locked',
      'Posts and job details are locked end-to-end. Only phones on the job '
          'can open them. No ads, no tracking. 1MedCall is for team communication only: '
          'please don\'t send patient names, health details or records in it. It is not a medical device, '
          'it does not replace your facility\'s paging, emergency or records systems, and '
          'in an emergency call 911.'),
];

/// How to use 1MedCall — one tab for the Administrator / Department Head, one for
/// the team. Shown once after the first profile, and any time from ❓.
class HowToScreen extends StatelessWidget {
  final CrewRole role;
  final bool firstRun;

  const HowToScreen({super.key, this.role = CrewRole.gc, this.firstRun = false});

  Widget _stepCard(int n, _Step s) => panelCard(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: kGold,
                child: Text('$n',
                    style: const TextStyle(
                        color: Colors.black,
                        fontWeight: FontWeight.bold,
                        fontSize: 13)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(s.icon, color: kGold, size: 18),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(s.title,
                              style: const TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(s.body,
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 13.5, height: 1.4)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );

  Widget _list(BuildContext context, String intro, List<_Step> steps) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        Text(intro,
            style: const TextStyle(color: Colors.white70, height: 1.4)),
        const SizedBox(height: 14),
        for (var i = 0; i < steps.length; i++) _stepCard(i + 1, steps[i]),
        const SizedBox(height: 6),
        const Text(
          'Tip: pull down on My Jobs to refresh. Tap ⌂ on any screen to get '
          'back to My Jobs.',
          style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.4),
        ),
        const SizedBox(height: 14),
        panelCard(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const LegalScreen()),
          ),
          child: const ListTile(
            leading: Icon(Icons.shield_outlined, color: kGold),
            title: Text('Privacy & Terms'),
            subtitle: Text('What we keep, what we don\'t, and the rules'),
            trailing: Icon(Icons.chevron_right),
          ),
        ),
        const Text(
          'Questions? info@goldenapexapps.com',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white38, fontSize: 12),
        ),
      ],
    );
  }

  void _done(BuildContext context) {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const MyJobsScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      initialIndex: role.runsJobs ? 0 : 1,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('How 1MedCall works'),
          automaticallyImplyLeading: !firstRun,
          actions: [if (!firstRun) homeButton(context)],
          bottom: const TabBar(
            indicatorColor: kGold,
            labelColor: kGold,
            unselectedLabelColor: Colors.white60,
            tabs: [
              Tab(text: 'Administrator / Super / GF'),
              Tab(text: 'Team'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _list(
                context,
                'You run the job. Set it up once, bring your people in with '
                'one QR code, and keep every role on the same page.',
                _bossSteps),
            _list(
                context,
                'Team Leads, team members and trainees: your Administrator or Super sets up '
                'the job. You scan in, tap your role, and stay in the loop. '
                'It\'s free for the team.',
                _crewSteps),
          ],
        ),
        bottomNavigationBar: firstRun
            ? SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: FilledButton(
                    onPressed: () => _done(context),
                    style: FilledButton.styleFrom(
                      backgroundColor: kGold,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: const Text('Got it, let\'s go',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              )
            : null,
      ),
    );
  }
}
