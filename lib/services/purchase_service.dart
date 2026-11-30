import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../config/purchase_config.dart';
import '../models/models.dart';

/// The result of asking the store to start a purchase.
enum PurchaseStatus { purchased, cancelled, pending }

class PurchaseOutcome {
  const PurchaseOutcome(this.status, this.plan);

  final PurchaseStatus status;
  final PlanTier plan;
}

class PurchaseFailure implements Exception {
  const PurchaseFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// RevenueCat is the source of truth for paid access.
///
/// The app may display the last known plan while offline, but as soon as
/// RevenueCat returns CustomerInfo this service replaces that cached value.
class PurchaseService extends ChangeNotifier {
  PurchaseService({String? apiKey}) : _apiKey = apiKey ?? PurchaseConfig.apiKey;

  static const assistantEntitlement = 'assistant';

  /// The retired second tier. Still honoured, never sold.
  ///
  /// CallAssist shipped with Assistant and Assistant Plus, which differed only
  /// by a minutes allowance. One plan is easier to explain and halves the
  /// store products to keep in step, so Plus is no longer offered — but anyone
  /// holding the entitlement keeps a paid plan rather than silently dropping
  /// to free.
  static const legacyAssistantPlusEntitlement = 'assistant_plus';

  static const _assistantMonthlyPackage = 'assistant_monthly';
  static const _assistantYearlyPackage = 'assistant_yearly';

  final String _apiKey;

  bool _configured = false;
  bool get configured => _configured;

  bool _hasCustomerInfo = false;
  bool get hasCustomerInfo => _hasCustomerInfo;

  bool _loading = false;
  bool get loading => _loading;

  PlanTier _plan = PlanTier.access;
  PlanTier get plan => _plan;

  Offering? _offering;
  String? _identifiedUserId;

  String? _problem;
  String? get problem => _problem;

  late final CustomerInfoUpdateListener _customerInfoListener = _acceptInfo;

  Future<bool> start({String? appUserId}) async {
    if (_configured) {
      if (appUserId != null) await identify(appUserId);
      return true;
    }
    if (_apiKey.isEmpty || kIsWeb) return false;

    // A Test Store key that survives into a release build is the one failure
    // here with no symptom: purchases keep succeeding, against products that
    // charge nobody, so every subscription is quietly worthless. Refuse the
    // key rather than configure with it. Not a crash — someone who cannot
    // speak still needs to be able to place a call on this build.
    if (PurchaseConfig.testStoreWouldShip) {
      debugPrint(
        '[purchases] REFUSING a RevenueCat Test Store key in a release '
        'build. Rebuild without --dart-define=REVENUECAT_IOS_API_KEY=test_...',
      );
      _problem = 'Subscriptions are unavailable in this build.';
      return false;
    }
    if (PurchaseConfig.usingTestStore) {
      debugPrint(
        '[purchases] RevenueCat Test Store key in use — purchases are not '
        'real and no App Store product is involved.',
      );
    }

    _setLoading(true);
    try {
      await Purchases.setLogLevel(kDebugMode ? LogLevel.debug : LogLevel.warn);
      final configuration = PurchasesConfiguration(_apiKey)
        ..appUserID = appUserId;
      await Purchases.configure(configuration);
      _configured = true;
      _identifiedUserId = appUserId;
      Purchases.addCustomerInfoUpdateListener(_customerInfoListener);
      await refresh();
      return true;
    } catch (error) {
      debugPrint('[purchases] RevenueCat setup failed: $error');
      _problem = 'Subscriptions are unavailable right now.';
      return false;
    } finally {
      _setLoading(false);
    }
  }

  Future<void> refresh() async {
    if (!_configured) return;
    try {
      final customerInfo = await Purchases.getCustomerInfo();
      final offerings = await Purchases.getOfferings();
      _offering = offerings.current;
      _describeOffering(offerings);
      _problem = null;
      _acceptInfo(customerInfo);
    } catch (error) {
      debugPrint('[purchases] refresh failed: $error');
      _problem = 'Could not load subscription options. Check your connection.';
      notifyListeners();
    }
  }

  Future<void> identify(String appUserId) async {
    if (!_configured || appUserId == _identifiedUserId) return;
    try {
      final result = await Purchases.logIn(appUserId);
      _identifiedUserId = appUserId;
      _acceptInfo(result.customerInfo);
      await _refreshOffering();
    } catch (error) {
      debugPrint('[purchases] could not identify customer: $error');
    }
  }

  Future<void> clearIdentity() async {
    if (!_configured || _identifiedUserId == null) return;
    try {
      _identifiedUserId = null;
      _acceptInfo(await Purchases.logOut());
      await _refreshOffering();
    } catch (error) {
      // RevenueCat throws if this installation is already anonymous. That is
      // the desired signed-out state, so there is nothing for the user to fix.
      debugPrint('[purchases] customer was already signed out: $error');
    }
  }

  Package? packageFor(PlanTier tier, BillingPeriod period) {
    final identifier = _packageIdentifier(tier, period);
    if (identifier == null) return null;
    return _offering?.getPackage(identifier);
  }

  String? priceFor(PlanTier tier, BillingPeriod period) =>
      packageFor(tier, period)?.storeProduct.priceString;

  String? monthlyEquivalentFor(PlanTier tier) =>
      packageFor(tier, BillingPeriod.yearly)?.storeProduct.pricePerMonthString;

  bool hasFreeTrial(PlanTier tier, BillingPeriod period) {
    final product = packageFor(tier, period)?.storeProduct;
    if (product == null) return false;
    if (product.introductoryPrice?.price == 0) return true;
    final phases = product.defaultOption?.pricingPhases;
    return phases?.any((phase) => phase.price.amountMicros == 0) ?? false;
  }

  Future<PurchaseOutcome> purchase(PlanTier tier, BillingPeriod period) async {
    if (!_configured) {
      throw const PurchaseFailure(
        'Subscriptions are not configured in this build yet.',
      );
    }
    final package = packageFor(tier, period);
    if (package == null) {
      throw const PurchaseFailure(
        'That subscription is not available right now. Try again shortly.',
      );
    }

    try {
      final result = await Purchases.purchase(PurchaseParams.package(package));
      _acceptInfo(result.customerInfo);
      return PurchaseOutcome(PurchaseStatus.purchased, _plan);
    } on PlatformException catch (error) {
      final code = PurchasesErrorHelper.getErrorCode(error);
      if (code == PurchasesErrorCode.purchaseCancelledError) {
        return PurchaseOutcome(PurchaseStatus.cancelled, _plan);
      }
      if (code == PurchasesErrorCode.paymentPendingError) {
        return PurchaseOutcome(PurchaseStatus.pending, _plan);
      }
      debugPrint('[purchases] purchase failed ($code): $error');
      throw PurchaseFailure(_plainError(code));
    }
  }

  Future<PlanTier> restore() async {
    if (!_configured) {
      throw const PurchaseFailure(
        'Subscriptions are not configured in this build yet.',
      );
    }
    try {
      _acceptInfo(await Purchases.restorePurchases());
      return _plan;
    } on PlatformException catch (error) {
      final code = PurchasesErrorHelper.getErrorCode(error);
      debugPrint('[purchases] restore failed ($code): $error');
      throw PurchaseFailure(_plainError(code));
    }
  }

  Future<void> _refreshOffering() async {
    try {
      _offering = (await Purchases.getOfferings()).current;
      notifyListeners();
    } catch (error) {
      debugPrint('[purchases] offering refresh failed: $error');
    }
  }

  void _acceptInfo(CustomerInfo customerInfo) {
    _hasCustomerInfo = true;
    _plan = planForEntitlements(customerInfo.entitlements.active.keys);
    _problem = null;
    notifyListeners();
  }

  @visibleForTesting
  static PlanTier planForEntitlements(Iterable<String> active) {
    final entitlements = active.toSet();
    final paid =
        entitlements.contains(assistantEntitlement) ||
        entitlements.contains(legacyAssistantPlusEntitlement);
    return paid ? PlanTier.assistant : PlanTier.access;
  }

  static String? _packageIdentifier(PlanTier tier, BillingPeriod period) =>
      switch ((tier, period)) {
        (PlanTier.assistant, BillingPeriod.monthly) => _assistantMonthlyPackage,
        (PlanTier.assistant, BillingPeriod.yearly) => _assistantYearlyPackage,
        (PlanTier.access, _) => null,
      };

  static String _plainError(PurchasesErrorCode code) => switch (code) {
    PurchasesErrorCode.networkError ||
    PurchasesErrorCode.offlineConnectionError =>
      'No connection. Check your internet and try again.',
    PurchasesErrorCode.purchaseNotAllowedError ||
    PurchasesErrorCode.insufficientPermissionsError =>
      'Purchases are not allowed on this device.',
    PurchasesErrorCode.productNotAvailableForPurchaseError =>
      'That subscription is not available in your region right now.',
    PurchasesErrorCode.productAlreadyPurchasedError =>
      'This subscription is already active. Try Restore instead.',
    _ => 'The purchase could not be completed. Please try again.',
  };

  /// Prints what the store actually returned, in debug builds only.
  ///
  /// A paywall that fails with "there is an issue with your configuration"
  /// gives no clue whether the products were missing, or present but from a
  /// store this key cannot buy from. The identifiers say which immediately:
  /// a Test Store key must return the same package names the app asks for
  /// ([_assistantMonthlyPackage] and friends), or nothing is purchasable.
  void _describeOffering(Offerings offerings) {
    if (!kDebugMode) return;
    final store = PurchaseConfig.usingTestStore ? 'Test Store' : 'live store';
    final current = offerings.current;
    if (current == null) {
      debugPrint(
        '[purchases] $store returned no current offering '
        '(${offerings.all.length} offering(s) exist: '
        '${offerings.all.keys.join(", ")}). Nothing can be bought.',
      );
      return;
    }
    debugPrint(
      '[purchases] $store offering "${current.identifier}" '
      'has ${current.availablePackages.length} package(s):',
    );
    for (final package in current.availablePackages) {
      debugPrint(
        '[purchases]   package "${package.identifier}" -> product '
        '"${package.storeProduct.identifier}" '
        '(${package.storeProduct.priceString})',
      );
    }
  }

  void _setLoading(bool value) {
    _loading = value;
    notifyListeners();
  }

  @override
  void dispose() {
    if (_configured) {
      Purchases.removeCustomerInfoUpdateListener(_customerInfoListener);
    }
    super.dispose();
  }
}

class PurchaseScope extends InheritedNotifier<PurchaseService> {
  const PurchaseScope({
    super.key,
    required PurchaseService purchases,
    required super.child,
  }) : super(notifier: purchases);

  static PurchaseService? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PurchaseScope>()?.notifier;
}
