import 'package:material_ui/material_ui.dart';
import 'data/profile.dart';
import 'services/billing_service.dart';
import 'services/push_service.dart';
import 'ui/brand.dart';
import 'ui/my_jobs_screen.dart';
import 'ui/welcome_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await PushService.init();
  // Store purchases (the Administrator's plan) can arrive any time, even at launch.
  BillingService.init();
  runApp(const CrewCallApp());
  // Keep alert settings (and time zone) current with the relay.
  PushService.registerAll();
  // Keep the Administrator's plan attached to all of their jobs.
  BillingService.verifyAll();
}

class CrewCallApp extends StatelessWidget {
  const CrewCallApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '1MedCall',
      debugShowCheckedModeBanner: false,
      navigatorKey: PushService.navigatorKey,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: kGold,
        scaffoldBackgroundColor: kBlack,
        appBarTheme: const AppBarTheme(backgroundColor: kBlack, elevation: 0),
      ),
      home: const SplashScreen(),
    );
  }
}

/// Full splash art for ~2.5 seconds (tap to skip), then Welcome on first
/// launch, or straight to My Jobs once a profile exists.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  bool _left = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 2500), _goNext);
  }

  Future<void> _goNext() async {
    if (_left || !mounted) return;
    _left = true;
    final me = await ProfileStore.load();
    if (!mounted) return;
    final Widget next =
        (me != null && me.isComplete) ? const MyJobsScreen() : const WelcomeScreen();
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 600),
        pageBuilder: (_, _, _) => next,
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: _goNext,
      child: Container(
        color: kBlack,
        child: SizedBox.expand(
          child: Image.asset('assets/branding/splash.png', fit: BoxFit.cover),
        ),
      ),
    );
  }
}
