import 'package:flutter_test/flutter_test.dart';

import 'package:callcentral/models/models.dart';
import 'package:callcentral/state/app_state.dart';

/// Contacts are what the assistant matches names against. These cover the
/// rules that decide whether "call Amma" reaches the right person.
void main() {
  Contact person(String id, String name, String phone) =>
      Contact(id: id, name: name, phone: phone);

  group('a fresh account', () {
    test('starts with nobody, rather than strangers', () {
      // Sample contacts used to be seeded here, so the assistant matched
      // requests against people who do not exist and dialled placeholders.
      expect(AppState().contacts, isEmpty);
      expect(AppState().calls, isEmpty);
      expect(AppState().tasks, isEmpty);
    });
  });

  group('adding people', () {
    test('a new person is kept', () {
      final app = AppState()
        ..addContact(person('c1', 'Priya', '+919845011234'));
      expect(app.contacts.single.name, 'Priya');
    });

    test('the same id replaces rather than duplicates', () {
      final app = AppState()
        ..addContact(person('c1', 'Priya', '+919845011234'))
        ..addContact(person('c1', 'Priya Nair', '+919845011234'));
      expect(app.contacts.length, 1);
      expect(app.contacts.single.name, 'Priya Nair');
    });

    test('people are listed by name, so the picker is scannable', () {
      final app = AppState()
        ..addContact(person('c1', 'Zara', '+911'))
        ..addContact(person('c2', 'Amma', '+912'))
        ..addContact(person('c3', 'priya', '+913'));
      expect(app.contacts.map((c) => c.name).toList(), [
        'Amma',
        'priya',
        'Zara',
      ]);
    });

    test('removing someone removes exactly them', () {
      final app = AppState()
        ..addContact(person('c1', 'Priya', '+911'))
        ..addContact(person('c2', 'Amma', '+912'))
        ..removeContact('c1');
      expect(app.contacts.single.name, 'Amma');
    });

    test('a save is reported, so it can be mirrored to the cloud', () {
      final saved = <String>[];
      final app = AppState()..onContactSaved = (c) => saved.add(c.name);
      app.addContact(person('c1', 'Priya', '+911'));
      expect(saved, ['Priya']);
    });
  });

  group('taking the cloud copy', () {
    test('a contact deleted elsewhere actually disappears', () {
      // Merging instead of replacing would resurrect every contact anyone had
      // ever removed, on every sync.
      final app = AppState()
        ..addContact(person('c1', 'Priya', '+911'))
        ..addContact(person('c2', 'Amma', '+912'));
      app.mergeContacts([person('c2', 'Amma', '+912')]);
      expect(app.contacts.single.name, 'Amma');
    });

    test('an empty snapshot is ignored, not obeyed', () {
      // Firestore emits an empty first frame before the data arrives. Taking
      // that literally would blank the list every time the app opened.
      final app = AppState()..addContact(person('c1', 'Priya', '+911'));
      app.mergeContacts(const []);
      expect(app.contacts, isNotEmpty);
    });
  });
}
