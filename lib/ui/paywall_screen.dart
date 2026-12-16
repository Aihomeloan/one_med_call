import 'dart:async';
import 'dart:io' show Platform;
import 'package:material_ui/material_ui.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/billing_service.dart';
import 'brand.dart';

const kTermsUrl = 'https://goldenapexapps.com/terms-of-service.html#onemedcall';
const kPrivacyUrl = 'https://goldenapexapps.com/privacy-policy.html#onemedcall';

/// The Administrator's plan picker: seats shared across all their jobs, 7 days free.
/// Pops with true once a plan is confirmed.
class PaywallScreen extends StatefulWidget {
  final String? reason; // e.g. "Invite your team"
  final int seatsNeeded; // highlight the smallest plan that fits
  final PlanInfo? current;

  const PaywallScreen({super.key, this.reason, this.seatsNeeded = 0, this.current});

  @override
  State<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends State<PaywallScreen> {
  Map<String, ProductDetails> _products = {};
  bool _loading = true;
  bool _yearly = false;
  late int _seats = _startSeats();
  bool _busy = false;
  StreamSubscription<PlanInfo?>? _planSub;
  StreamSubscription<String>? _errSub;

  int _startSeats() {
    for (final p in kPlans) {
      if (p.seats >= widget.seatsNeeded &&
          p.seats > (widget.current?.seats ?? 0)) {
        return p.seats;
      }
    }
    return 10;
  }

  @override
  void initState() {
    super.initState();
    _planSub = BillingService.planUpdates.stream.listen((plan) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (plan != null && plan.isActive) {
        toast(context, plan.status == 'trial'
            ? 'Your 7-day free trial is on: ${plan.seats} seats.'
            : 'Your plan is on: ${plan.seats} seats.');
        Navigator.of(context).pop(true);
      } else {
        toast(context,
            'Couldn\'t confirm the plan yet (${BillingService.lastDiag}). Tap Restore.');
      }
    });
    _errSub = BillingService.errors.stream.listen((m) {
      if (!mounted) return;
      setState(() => _busy = false);
      toast(context, m);
    });
    _load();
  }

  @override
  void dispose() {
    _planSub?.cancel();
    _errSub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await BillingService.loadProducts();
    if (!mounted) return;
    setState(() {
      _products = {for (final p in list) p.id: p};
      _loading = false;
    });
  }

  PlanOption get _plan => kPlans.firstWhere((p) => p.seats == _seats);

  /// Yearly applies only to packs that have a yearly plan in the store.
  bool _useYearly(PlanOption p) => _yearly && p.hasYearly;

  String _price(PlanOption p, bool yearly) {
    final prod = _products[p.id(yearly)];
    if (prod != null) return prod.price;
    return fmtPrice(yearly ? p.yearly : p.monthly);
  }

  Future<void> _buy() async {
    final prod = _products[_plan.id(_useYearly(_plan))];
    if (prod == null) {
      toast(context, 'This plan isn\'t available in the store yet.');
      return;
    }
    setState(() => _busy = true);
    try {
      await BillingService.buy(prod);
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        toast(context, 'The store didn\'t open. Try again.');
      }
    }
    // The answer arrives on planUpdates / errors. If they back out of the
    // store sheet, nothing arrives, so free the button after a bit.
    Future<void>.delayed(const Duration(seconds: 20), () {
      if (mounted && _busy) setState(() => _busy = false);
    });
  }

  Future<void> _restore() async {
    setState(() => _busy = true);
    try {
      await BillingService.restore();
    } catch (_) {}
    final plan = await BillingService.verifyAll();
    if (!mounted) return;
    setState(() => _busy = false);
    if (plan != null && plan.isActive) {
      toast(context, 'Plan restored: ${plan.seats} seats.');
      Navigator.of(context).pop(true);
    } else {
      toast(context,
          'No active plan found (${BillingService.lastDiag}).');
    }
  }

  Future<void> _open(String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  Widget _planTile(PlanOption p) {
    final sel = p.seats == _seats;
    final y = _useYearly(p);
    final perSeat = (y ? p.yearly / 12 : p.monthly) / p.seats;
    final isCurrent = widget.current != null &&
        widget.current!.seats == p.seats &&
        widget.current!.isYearly == y;
    return panelCard(
      border: sel ? kGold : null,
      onTap: () => setState(() => _seats = p.seats),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          children: [
            Icon(sel ? Icons.radio_button_checked : Icons.radio_button_off,
                color: sel ? kGold : Colors.white38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('${p.seats} seats',
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.bold)),
                      if (isCurrent) ...[
                        const SizedBox(width: 8),
                        pill('Your plan'),
                      ],
                      if (p.seats == 20 && !isCurrent) ...[
                        const SizedBox(width: 8),
                        pill('Popular', color: Colors.white70),
                      ],
                    ],
                  ),
                  Text('about \$${perSeat.toStringAsFixed(2)} per seat a month',
                      style: const TextStyle(color: Colors.white54, fontSize: 12)),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(_price(p, y),
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: sel ? kGold : Colors.white)),
                Text(
                    y
                        ? '/ year'
                        : (_yearly && !p.hasYearly ? '/ month · monthly only' : '/ month'),
                    style: const TextStyle(color: Colors.white54, fontSize: 12)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _plan;
    final y = _useYearly(p);
    final storeReady = _products.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('1MedCall plans')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
              children: [
                Text(widget.reason ?? 'Get your whole team on 1MedCall',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                const Text(
                  'Free for 7 days. One seat for each person on the app. Seats '
                  'are shared across all your jobs, and the same person on two '
                  'jobs uses one seat. The team downloads free. Contacts you add '
                  'by hand don\'t need a seat.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, height: 1.4),
                ),
                const SizedBox(height: 14),
                Center(
                  child: SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Monthly')),
                      ButtonSegment(value: true, label: Text('Yearly · 2 months free')),
                    ],
                    selected: {_yearly},
                    showSelectedIcon: false,
                    style: SegmentedButton.styleFrom(
                      selectedBackgroundColor: kGold,
                      selectedForegroundColor: Colors.black,
                    ),
                    onSelectionChanged: (s) => setState(() => _yearly = s.first),
                  ),
                ),
                if (_yearly)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Yearly is available on the 5 and 10 seat plans. Larger plans are monthly.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                  ),
                const SizedBox(height: 12),
                for (final o in kPlans) _planTile(o),
                const SizedBox(height: 4),
                const Text(
                  'Unlimited jobs, alerts, posts, Team Calls and clean-up calls '
                  'on every plan. Need more than 200 seats? Email '
                  'info@goldenapexapps.com.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.4),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _busy || !storeReady ? null : _buy,
                  style: FilledButton.styleFrom(
                    backgroundColor: kGold,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  child: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.black))
                      : Text(
                          widget.current == null
                              ? 'Start 7-day free trial · ${p.seats} seats'
                              : 'Switch to ${p.seats} seats',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 6),
                Text(
                  widget.current == null
                      ? 'Then ${_price(p, y)} ${y ? 'per year' : 'per month'}. Cancel anytime.'
                      : '${_price(p, y)} ${y ? 'per year' : 'per month'}.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70),
                ),
                if (!storeReady)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Plans aren\'t available from the store right now. Check '
                      'your connection, or try again later.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.redAccent, fontSize: 12),
                    ),
                  ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextButton(
                      onPressed: _busy ? null : _restore,
                      child: const Text('Restore purchases',
                          style: TextStyle(color: kGold)),
                    ),
                    TextButton(
                      onPressed: () => _open(BillingService.manageUrl()),
                      child: const Text('Manage subscription',
                          style: TextStyle(color: Colors.white70)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Payment is charged to your ${Platform.isIOS ? 'Apple ID' : 'Google account'} when the '
                  'free trial ends, unless you cancel before then. Plans renew '
                  'automatically unless canceled at least 24 hours before the end '
                  'of the current period. Manage or cancel any time in your '
                  '${Platform.isIOS ? 'Apple ID' : 'Google Play'} subscription settings.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white38, fontSize: 11, height: 1.4),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextButton(
                      onPressed: () => _open(kTermsUrl),
                      child: const Text('Terms of Use',
                          style: TextStyle(color: Colors.white54, fontSize: 12)),
                    ),
                    const Text('·', style: TextStyle(color: Colors.white38)),
                    TextButton(
                      onPressed: () => _open(kPrivacyUrl),
                      child: const Text('Privacy Policy',
                          style: TextStyle(color: Colors.white54, fontSize: 12)),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}
