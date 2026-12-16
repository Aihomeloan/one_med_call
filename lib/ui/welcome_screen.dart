import 'package:material_ui/material_ui.dart';
import '../data/profile.dart';
import 'brand.dart';
import 'profile_screen.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  Widget _card(BuildContext context, CrewRole role, IconData icon, String blurb) {
    return Card(
      color: kPanel,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: kLine),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ProfileScreen(role: role, firstRun: true),
        )),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(icon, color: kGold, size: 32),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(role.label,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text(blurb,
                        style: const TextStyle(
                            fontSize: 13, color: Colors.white70, height: 1.35)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Colors.white38),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Image.asset(
              'assets/branding/header.png',
              width: double.infinity,
              fit: BoxFit.fitWidth,
            ),
            const SizedBox(height: 8),
            const Text('Who are you on the job?',
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Colors.white, fontSize: 20, fontWeight: FontWeight.w600)),
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: [
                  _card(context, CrewRole.gc, Icons.business_center_outlined,
                      'Make jobs, pick the roles, set the schedule and run the plan.'),
                  _card(context, CrewRole.superintendent, Icons.apartment_outlined,
                      'Run the job with the Administrator. Bring in Department Heads and teams.'),
                  _card(context, CrewRole.gf, Icons.groups_outlined,
                      'Run your department. Send All Staff Updates, Team Calls and clean-up calls.'),
                  _card(context, CrewRole.foreman, Icons.medical_services_outlined,
                      'Join a job with a code. See your scope and post updates.'),
                  _card(context, CrewRole.journeyman, Icons.badge_outlined,
                      'Join with a code. Get every update and answer Team Calls.'),
                  _card(context, CrewRole.apprentice, Icons.school_outlined,
                      'Learning the role. Join with a code and stay in the loop.'),
                  const SizedBox(height: 12),
                  const Text(
                    'No ads. No tracking. Your job info is locked on your phone and shared only with your team.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white38, fontSize: 12, height: 1.4),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
