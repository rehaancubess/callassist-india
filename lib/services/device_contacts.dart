import 'package:flutter/foundation.dart';
import 'package:flutter_contacts/flutter_contacts.dart' as device;

import '../models/models.dart';

/// Brings in the people already on the phone.
///
/// The assistant matches a request against this list — "call Amma", "ring the
/// dentist" — so a name that is not here cannot be called by name at all.
/// Asking someone to retype a contact list they already have is the kind of
/// setup cost that decides whether an app gets used twice.
///
/// Nothing is uploaded on its own. The user picks who comes in, and only what
/// is needed to place a call travels: a name and a number.
class DeviceContacts {
  const DeviceContacts();

  /// Whether the user has let us read their address book.
  Future<bool> canRead() async {
    try {
      final status = await device.FlutterContacts.permissions.request(
        device.PermissionType.read,
      );
      return status == device.PermissionStatus.granted ||
          status == device.PermissionStatus.limited;
    } catch (error) {
      debugPrint('[contacts] permission request failed: $error');
      return false;
    }
  }

  /// Whether reading is already allowed, without asking. Used when the app
  /// opens: a permission prompt nobody asked for is not a good first screen.
  Future<bool> allowed() async {
    try {
      final status = await device.FlutterContacts.permissions.check(
        device.PermissionType.read,
      );
      return status == device.PermissionStatus.granted ||
          status == device.PermissionStatus.limited;
    } catch (error) {
      debugPrint('[contacts] permission check failed: $error');
      return false;
    }
  }

  /// Everyone on the phone who has a number, as CallCentral contacts.
  ///
  /// Returns an empty list rather than throwing. A phone with a locked-down
  /// address book, or none at all, is a phone that should still work — the user
  /// falls back to adding people by hand.
  Future<List<Contact>> read() async {
    try {
      // Names and numbers only. An address book holds birthdays, addresses
      // and notes; none of that is needed to place a call, so none of it is
      // read.
      final people = await device.FlutterContacts.getAll(
        properties: {device.ContactProperty.name, device.ContactProperty.phone},
      );
      final seen = <String>{};
      final out = <Contact>[];
      for (final person in people) {
        final name = (person.displayName ?? '').trim();
        final number = person.phones.isEmpty ? '' : person.phones.first.number;
        if (name.isEmpty || number.trim().isEmpty) continue;
        // One entry per number: address books are full of the same person
        // saved twice, and a duplicate makes the assistant ask which one.
        // Keyed on the last ten digits, so +91 and 0 prefixes are one number.
        final key = _digits(number);
        if (key.length < 6) continue;
        final tail = key.length > 10 ? key.substring(key.length - 10) : key;
        if (!seen.add(tail)) continue;
        out.add(
          Contact(
            id: 'device-${person.id}',
            name: name,
            phone: number.trim(),
            role: null,
          ),
        );
      }
      out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return out;
    } catch (error) {
      debugPrint('[contacts] could not read the address book: $error');
      return const [];
    }
  }

  static String _digits(String value) => value.replaceAll(RegExp(r'\D'), '');
}
