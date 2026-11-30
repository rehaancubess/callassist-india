import 'package:callcentral/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('indian digit grouping', () {
    expect(rupees(499), '₹499');
    expect(rupees(4990), '₹4,990');
    expect(rupees(9990), '₹9,990');
    expect(rupees(149900), '₹1,49,900');
    expect(rupees(10000000), '₹1,00,00,000');
  });
}
