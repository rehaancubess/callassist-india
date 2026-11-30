import 'package:callcentral/models/models.dart';
import 'package:callcentral/services/purchase_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RevenueCat entitlements', () {
    test('the retired Plus entitlement still pays for the Assistant plan', () {
      // Plus is no longer sold. Anyone still holding it bought something, so
      // it must not read as free.
      expect(
        PurchaseService.planForEntitlements(const [
          PurchaseService.legacyAssistantPlusEntitlement,
        ]),
        PlanTier.assistant,
      );
    });

    test('holding both entitlements is still one plan', () {
      expect(
        PurchaseService.planForEntitlements(const [
          PurchaseService.assistantEntitlement,
          PurchaseService.legacyAssistantPlusEntitlement,
        ]),
        PlanTier.assistant,
      );
    });

    test('Assistant maps to the Assistant plan', () {
      expect(
        PurchaseService.planForEntitlements(const [
          PurchaseService.assistantEntitlement,
        ]),
        PlanTier.assistant,
      );
    });

    test('No paid entitlement maps to Access', () {
      expect(PurchaseService.planForEntitlements(const []), PlanTier.access);
    });
  });
}
