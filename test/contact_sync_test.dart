import 'package:flutter_test/flutter_test.dart';

import 'package:callcentral/models/models.dart';

/// Contacts are what the assistant matches a request against — "call Amma",
/// "ring the dentist". Until this worked they were sample data compiled into
/// the app, so every name resolved to a placeholder number.
void main() {
  const priya = Contact(
    id: 'c1',
    name: 'Priya',
    phone: '+91 98450 11234',
    role: 'Sister',
    speaksLanguage: 'hi',
    favourite: true,
  );

  group('keeping a contact across devices and restarts', () {
    test('everything that matters survives the round trip', () {
      final back = Contact.fromJson(priya.toJson())!;
      expect(back.id, 'c1');
      expect(back.name, 'Priya');
      expect(back.phone, '+91 98450 11234');
      expect(back.role, 'Sister');
      expect(back.speaksLanguage, 'hi');
      expect(back.favourite, isTrue);
    });

    test('a contact with no role is fine', () {
      const plain = Contact(id: 'c2', name: 'Ashwin', phone: '+919845004028');
      expect(Contact.fromJson(plain.toJson())!.role, isNull);
    });

    test('auto-translate defaults on rather than silently off', () {
      // Off by accident would mean a call in a language the user cannot read.
      expect(
        Contact.fromJson(const {'id': 'c3', 'name': 'X'})!.autoTranslate,
        isTrue,
      );
    });

    test('a contact with no name is dropped, not restored blank', () {
      // A nameless contact cannot be matched by the assistant and shows as an
      // empty row, which looks like data loss.
      expect(Contact.fromJson(const {'id': 'c4', 'phone': '+91'}), isNull);
      expect(Contact.fromJson(const {'name': 'No id'}), isNull);
    });

    test('junk fields do not throw', () {
      expect(
        Contact.fromJson(const {
          'id': 'c5',
          'name': 'Odd',
          'accent': 'purple',
          'favourite': 'yes',
        })!.accent,
        0,
      );
    });

    test('editing keeps the id, so it updates rather than duplicates', () {
      final renamed = priya.copyWith(name: 'Priya Nair');
      expect(renamed.id, priya.id);
      expect(renamed.phone, priya.phone);
    });
  });
}
