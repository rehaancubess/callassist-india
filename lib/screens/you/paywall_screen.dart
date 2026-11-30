import 'package:flutter/material.dart';
import 'package:purchases_ui_flutter/purchases_ui_flutter.dart';

import '../../models/models.dart';
import '../../services/purchase_service.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_widgets.dart';
import 'impact_screen.dart';

/// Presents the paywall designed and published in RevenueCat.
///
/// Keeping this as a route means every existing upgrade entry point can stay
/// simple, while the actual layout, copy, products and experiments remain
/// remotely controlled in the RevenueCat dashboard.
class PaywallScreen extends StatefulWidget {
  const PaywallScreen({super.key});

  @override
  State<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends State<PaywallScreen> {
  bool _presenting = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _present());
  }

  Future<void> _present() async {
    if (_presenting) return;
    final purchases = PurchaseScope.maybeOf(context);
    if (purchases == null || !purchases.configured) {
      setState(() {
        _problem = 'Subscriptions are not configured in this build yet.';
      });
      return;
    }

    setState(() {
      _presenting = true;
      _problem = null;
    });

    try {
      final result = await RevenueCatUI.presentPaywall(
        displayCloseButton: true,
        presentationConfiguration: PaywallPresentationConfiguration.fullScreen,
      );
      await purchases.refresh();
      if (!mounted) return;

      switch (result) {
        case PaywallResult.purchased:
        case PaywallResult.restored:
          if (purchases.plan == PlanTier.access) {
            setState(() {
              _presenting = false;
              _problem =
                  'Your purchase is still being confirmed. Try again shortly.';
            });
            return;
          }
          context.app.syncSubscription(purchases.plan);
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (_) => ImpactScreen(
                justSubscribed: result == PaywallResult.purchased,
              ),
            ),
          );
        case PaywallResult.cancelled:
        case PaywallResult.notPresented:
          Navigator.of(context).maybePop();
        case PaywallResult.error:
          setState(() {
            _presenting = false;
            _problem = 'The subscription screen could not be opened.';
          });
      }
    } catch (error) {
      if (!mounted) return;
      debugPrint('[purchases] could not present RevenueCat paywall: $error');
      setState(() {
        _presenting = false;
        _problem = 'The subscription screen could not be opened.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      body: AppBackground(
        tint: p.assist,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppGap.xl),
            child: Column(
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: SoftBackButton(
                    icon: Icons.close_rounded,
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_problem == null)
                            const CircularProgressIndicator()
                          else ...[
                            Icon(
                              Icons.storefront_rounded,
                              size: 54,
                              color: p.assist,
                            ),
                            const SizedBox(height: AppGap.xl),
                            Text(
                              'Subscriptions are unavailable',
                              style: context.type.headlineSmall,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: AppGap.sm),
                            Text(
                              _problem!,
                              style: context.type.bodyMedium,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: AppGap.xl),
                            BigButton(
                              label: 'Try again',
                              icon: Icons.refresh_rounded,
                              color: p.assist,
                              foreground: Colors.white,
                              onPressed: _present,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
