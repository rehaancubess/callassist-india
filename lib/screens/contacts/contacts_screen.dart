import 'package:flutter/material.dart';

import '../../data/languages.dart';
import '../../models/models.dart';
import '../../services/device_contacts.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_widgets.dart';
import 'contact_detail_screen.dart';

class ContactsScreen extends StatelessWidget {
  const ContactsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      body: AppBackground(
        child: SafeArea(
          child: Column(
            children: [
              ScreenHeader(title: 'Contacts'),
              const Expanded(
                child: ContactList(
                  padding: EdgeInsets.fromLTRB(20, AppGap.xl, 20, 90),
                ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: Wrap(
        alignment: WrapAlignment.end,
        spacing: AppGap.md,
        runSpacing: AppGap.md,
        children: [
          FloatingActionButton.extended(
            heroTag: 'import',
            onPressed: () => importDeviceContacts(context),
            backgroundColor: p.surface,
            foregroundColor: p.ink,
            icon: const Icon(Icons.download_rounded),
            label: const Text('Import'),
          ),
          FloatingActionButton.extended(
            heroTag: 'add',
            onPressed: () => editContact(context),
            backgroundColor: p.brand,
            foregroundColor: Colors.white,
            icon: const Icon(Icons.person_add_rounded),
            label: const Text('Add'),
          ),
        ],
      ),
    );
  }
}

/// Brings the phone's own contacts in.
///
/// The assistant can only call someone by name if that name is here, and
/// retyping an address book is the kind of setup cost that stops an app being
/// opened a second time. Names and numbers only — nothing else is read, and
/// nothing leaves the phone until the user says yes.
Future<void> importDeviceContacts(BuildContext context) async {
  final app = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);

  const reader = DeviceContacts();
  if (!await reader.canRead()) {
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'CallAssist India needs permission to read your contacts. You can turn '
          'it on in Settings.',
        ),
      ),
    );
    return;
  }

  final found = await reader.read();
  if (found.isEmpty) {
    messenger.showSnackBar(
      const SnackBar(content: Text('No contacts with a phone number found.')),
    );
    return;
  }

  // Matched however the number is written — "+91 98450 11234" is the same
  // person as "098450 11234" — so nobody comes in twice.
  final fresh = found
      .where(
        (c) => app.contacts.every((known) => !samePhone(known.phone, c.phone)),
      )
      .toList();

  if (fresh.isEmpty) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Everyone is already here.')),
    );
    return;
  }

  if (!context.mounted) return;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Import ${fresh.length} contacts?'),
      content: const Text(
        'These names and phone numbers will be saved in CallAssist and synced to your account. You can add individual people manually instead.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Import contacts'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  for (final contact in fresh) {
    app.addContact(contact);
  }
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        'Added ${fresh.length} ${fresh.length == 1 ? 'person' : 'people'}.',
      ),
    ),
  );
}

/// Adds a contact, or edits [existing].
///
/// The assistant matches names in a request against this list — "call Amma",
/// "ring the dentist" — so until someone is in here they cannot be called by
/// name at all. That is why this exists: there was previously no way to add
/// anyone, and the list was sample data.
Future<void> editContact(BuildContext context, {Contact? existing}) async {
  final name = TextEditingController(text: existing?.name ?? '');
  final phone = TextEditingController(text: existing?.phone ?? '');
  final role = TextEditingController(text: existing?.role ?? '');
  final app = AppScope.read(context);

  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      final p = sheetContext.palette;
      return Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          MediaQuery.of(sheetContext).viewInsets.bottom + AppGap.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              existing == null ? 'Add someone' : 'Edit ${existing.name}',
              style: sheetContext.type.headlineSmall,
            ),
            const SizedBox(height: AppGap.lg),
            TextField(
              controller: name,
              autofocus: existing == null,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: AppGap.md),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Phone number',
                hintText: '98450 11234',
              ),
            ),
            const SizedBox(height: AppGap.md),
            TextField(
              controller: role,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Who they are (optional)',
                hintText: 'Amma, dentist, delivery partner',
              ),
            ),
            const SizedBox(height: AppGap.xl),
            BigButton(
              label: 'Save',
              icon: Icons.check_rounded,
              color: p.brand,
              foreground: Colors.white,
              onPressed: () => Navigator.of(sheetContext).pop(true),
            ),
          ],
        ),
      );
    },
  );

  if (saved != true) return;
  final trimmedName = name.text.trim();
  final trimmedPhone = phone.text.trim();
  if (trimmedName.isEmpty || trimmedPhone.isEmpty) return;

  app.addContact(
    Contact(
      id: existing?.id ?? 'c${DateTime.now().microsecondsSinceEpoch}',
      name: trimmedName,
      phone: trimmedPhone,
      role: role.text.trim().isEmpty ? null : role.text.trim(),
      speaksLanguage: existing?.speaksLanguage ?? 'en',
      accent: existing?.accent ?? 0,
      autoTranslate: existing?.autoTranslate ?? true,
      favourite: existing?.favourite ?? false,
    ),
  );
}

/// Pulls the phone's address book in again: new people are added and changed
/// names or numbers updated. Nobody is removed.
Future<void> refreshDeviceContacts(BuildContext context) async {
  final app = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final result = await app.syncContacts(ask: true);
  if (result == null) {
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'CallAssist India needs permission to read your contacts. You can '
          'turn it on in Settings.',
        ),
      ),
    );
    return;
  }
  final (:added, :updated) = result;
  messenger.showSnackBar(
    SnackBar(
      content: Text(switch ((added, updated)) {
        (0, 0) => 'Your contacts are up to date.',
        (_, 0) => 'Added $added from your phone.',
        (0, _) => 'Updated $updated from your phone.',
        _ => 'Added $added and updated $updated from your phone.',
      }),
    ),
  );
}

/// The contact list on the Contacts screen.
class ContactList extends StatelessWidget {
  const ContactList({super.key, this.padding = EdgeInsets.zero});

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final favourites = app.favourites;
    final others = app.contacts.where((c) => !c.favourite).toList();

    return RefreshIndicator(
      onRefresh: () => refreshDeviceContacts(context),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: padding,
        children: [
          if (favourites.isNotEmpty) ...[
            const SectionLabel('Favourites'),
            for (final contact in favourites) ...[
              ContactRow(contact: contact),
              const SizedBox(height: AppGap.sm),
            ],
            const SizedBox(height: AppGap.xl),
          ],
          const SectionLabel('All contacts'),
          for (final contact in others) ...[
            ContactRow(contact: contact),
            const SizedBox(height: AppGap.sm),
          ],
          const SizedBox(height: AppGap.xl),
          SoftCard(
            color: context.palette.surfaceSoft,
            elevated: false,
            child: Row(
              children: [
                Icon(
                  Icons.lightbulb_rounded,
                  size: 20,
                  color: context.palette.sun,
                ),
                const SizedBox(width: AppGap.md),
                Expanded(
                  child: Text(
                    'Tap anyone to set the language they speak. Pull down to '
                    'bring in new contacts from your phone.',
                    style: context.type.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ContactRow extends StatelessWidget {
  const ContactRow({super.key, required this.contact});

  final Contact contact;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final translates =
        contact.autoTranslate && contact.speaksLanguage != app.readingLanguage;

    return SoftCard(
      elevated: false,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ContactDetailScreen(contactId: contact.id),
        ),
      ),
      child: Row(
        children: [
          Monogram(initials: contact.initials, accent: contact.accent),
          const SizedBox(width: AppGap.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(contact.name, style: context.type.titleMedium),
                const SizedBox(height: 2),
                Text(
                  contact.role ?? contact.phone,
                  style: context.type.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Flexible(
            child: translates
                ? Pill(
                    '${languageNative(contact.speaksLanguage)} → '
                    '${languageNative(app.readingLanguage)}',
                    color: context.palette.talk,
                    dense: true,
                  )
                : Pill(languageName(contact.speaksLanguage), dense: true),
          ),
        ],
      ),
    );
  }
}
