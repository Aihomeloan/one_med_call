import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import '../core/key_store.dart';
import '../core/relay_client.dart';

/// A Administrator's plan, as the relay confirmed it with Apple / Google.
class PlanInfo {
  final int seats;
  final String productId;
  final String status; // trial | active | grace | retry | expired | revoked
  final DateTime expiresAt;

  const PlanInfo({
    required this.seats,
    required this.productId,
    required this.status,
    required this.expiresAt,
  });

  bool get isActive => status != 'expired' && status != 'revoked';
  bool get isYearly => productId.endsWith('.yearly');

  static PlanInfo? fromJson(Object? j) {
    if (j is! Map) return null;
    return PlanInfo(
      seats: ((j['seats'] ?? 0) as num).toInt(),
      productId: (j['productId'] ?? '') as String,
      status: (j['status'] ?? 'expired') as String,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(
          ((j['expiresAt'] ?? 0) as num).toInt() * 1000),
    );
  }
}

/// One seat pack. These are our list prices, shown only until the store's
/// real price loads (App Store Connect / Play Console are what people pay).
/// yearly == 0 means this pack is monthly-only (no yearly plan exists).
class PlanOption {
  final int seats;
  final double monthly;
  final double yearly; // 2 months free, or 0 when not offered
  const PlanOption(this.seats, this.monthly, [this.yearly = 0]);

  bool get hasYearly => yearly > 0;

  String id(bool yearly) => 'onemedcall.seats$seats.${yearly ? 'yearly' : 'monthly'}';
}

/// About $5 a seat from 10 to 50 seats, a little less on the biggest plans.
/// Yearly plans exist only for the 5 and 10 seat packs (store price caps).
const kPlans = [
  PlanOption(5, 24.99, 249.99), //   $5.00 a seat
  PlanOption(10, 49.99, 499.99), //  $5.00
  PlanOption(20, 99.99), //  $5.00
  PlanOption(30, 149.99), // $5.00
  PlanOption(40, 199.99), // $5.00
  PlanOption(50, 249.99), // $5.00
  PlanOption(100, 449.99), // $4.50
  PlanOption(200, 749.99), // $3.75
];

/// "$1,499.99"
String fmtPrice(double v) {
  final s = v.toStringAsFixed(2);
  final whole = s.split('.').first;
  final cents = s.split('.').last;
  final b = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) b.write(',');
    b.write(whole[i]);
  }
  return '\$$b.$cents';
}

/// Store purchases → checked by the relay → the Administrator's jobs get the plan.
/// The app never decides on its own who has paid.
class BillingService {
  static const _s = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );
  static const _refKey = 'crew_plan_ref';

  static final _iap = InAppPurchase.instance;
  static StreamSubscription<List<PurchaseDetails>>? _sub;

  /// New plan info after a purchase / restore was confirmed.
  static final planUpdates = StreamController<PlanInfo?>.broadcast();

  /// Purchase problems to show the Administrator.
  static final errors = StreamController<String>.broadcast();

  /// Short reason the last relay check didn't give a plan (shown to the Administrator).
  static String lastDiag = '';

  static Set<String> get productIds => {
        for (final p in kPlans) ...[
          p.id(false),
          if (p.hasYearly) p.id(true),
        ],
      };

  static String get _platform => Platform.isIOS ? 'ios' : 'android';

  /// Call once at app start.
  static void init() {
    _sub ??= _iap.purchaseStream.listen(
      _onPurchases,
      onError: (Object e) => errors.add('The store had a problem. Try again.'),
    );
  }

  static Future<List<ProductDetails>> loadProducts() async {
    try {
      if (!await _iap.isAvailable()) return [];
      final r = await _iap.queryProductDetails(productIds);
      return r.productDetails;
    } catch (_) {
      return [];
    }
  }

  static Future<void> buy(ProductDetails p) async {
    await _iap.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: p));
  }

  static Future<void> restore() => _iap.restorePurchases();

  static Future<void> _onPurchases(List<PurchaseDetails> list) async {
    var gotOne = false;
    for (final p in list) {
      switch (p.status) {
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          if (productIds.contains(p.productID)) {
            final ref = Platform.isIOS
                ? (p.purchaseID ?? '')
                : p.verificationData.serverVerificationData;
            if (ref.isNotEmpty) {
              await _s.write(key: _refKey, value: '$_platform|$ref');
              gotOne = true;
            }
          }
        case PurchaseStatus.error:
          errors.add(p.error?.message ?? 'The purchase didn\'t go through.');
        case PurchaseStatus.canceled:
        case PurchaseStatus.pending:
          break;
      }
      // Saved on this phone, so the relay check can always be retried.
      if (p.pendingCompletePurchase) {
        try {
          await _iap.completePurchase(p);
        } catch (_) {}
      }
    }
    if (gotOne) planUpdates.add(await verifyAll());
  }

  static Future<bool> hasSavedPurchase() async =>
      (await _s.read(key: _refKey)) != null;

  /// Show the plan on every job this phone runs as Administrator. Returns the plan, or
  /// null if there's no purchase on this phone (or the relay can't be reached).
  static Future<PlanInfo?> verifyAll() async {
    lastDiag = '';
    final raw = await _s.read(key: _refKey);
    if (raw == null) {
      lastDiag = 'no saved purchase on this phone';
      return null;
    }
    final parts = raw.split('|');
    if (parts.length != 2) {
      lastDiag = 'saved purchase looks wrong';
      return null;
    }
    PlanInfo? plan;
    var gcJobs = 0;
    for (final id in await KeyStore.jobIds()) {
      final c = await KeyStore.load(id);
      if (c == null || c.role != 'gc') continue;
      gcJobs++;
      try {
        final r = await RelayClient(c.token)
            .post('/account/verify', {'platform': parts[0], 'ref': parts[1]});
        plan = PlanInfo.fromJson(r['plan']) ?? plan;
      } on RelayException catch (e) {
        lastDiag = 'relay ${e.status} ${e.code}';
        if (e.code == 'purchase_not_found') {
          // Not a purchase the store knows about anymore.
          await _s.delete(key: _refKey);
          return null;
        }
      } catch (e) {
        lastDiag = 'app error: $e';
      }
    }
    if (plan == null && lastDiag.isEmpty) {
      lastDiag = gcJobs == 0
          ? 'no Administrator job on this phone'
          : 'relay sent no plan';
    }
    return plan;
  }

  static String manageUrl() => Platform.isIOS
      ? 'https://apps.apple.com/account/subscriptions'
      : 'https://play.google.com/store/account/subscriptions?package=com.goldenapexapps.onemedcall';
}
