import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/models.dart';
import 'firebase_gateway.dart';

/// The user's own data, kept where it survives the phone.
///
/// Two things make this worth having rather than just storing locally:
///
/// * An assistant call the user booked for eight o'clock is placed by the PBX
///   whether or not the app is open. Its result has to land somewhere that is
///   still there when they next look.
/// * Contacts and call history are the things people lose when they change
///   phone, and this is an app you would recommend to a relative.
///
/// Everything is under the signed-in user and nowhere else. There is no shared
/// collection and no path that reads another account's data, so the security
/// rules are a single ownership check rather than a document to reason about.
class CloudStore {
  CloudStore({FirebaseFirestore? firestore}) : _db = firestore;

  final FirebaseFirestore? _db;

  FirebaseFirestore? get _instance {
    if (!FirebaseGateway.ready) return null;
    return _db ?? FirebaseFirestore.instance;
  }

  bool get available => _instance != null;

  DocumentReference<Map<String, dynamic>>? _user(String uid) =>
      uid.isEmpty ? null : _instance?.collection('users').doc(uid);

  Stream<Map<String, dynamic>> watchProfile(String uid) =>
      _user(
        uid,
      )?.snapshots().map((s) => s.data() ?? {}).handleError((Object _) {}) ??
      const Stream.empty();

  // --- Profile -------------------------------------------------------------

  /// Writes the profile, leaving out anything this device does not know yet.
  ///
  /// A phone that has just installed the app has an empty name and a default
  /// path, and it saves before it has read what is already stored. Writing
  /// those blanks would erase the real profile and send the user back through
  /// onboarding — so an empty field is omitted rather than sent.
  Future<void> saveProfile(
    String uid, {
    String? name,
    String? phone,
    UserPath? path,
    PlanTier? plan,
    bool? onboarded,
    Map<String, dynamic>? communication,
  }) async {
    final doc = _user(uid);
    if (doc == null) return;
    final data = <String, dynamic>{
      if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
      'path': ?path?.name,
      'plan': ?plan?.name,
      'onboarded': ?onboarded,
      'communication': ?communication,
    };
    if (data.isEmpty) return;
    await _guard(
      'save the profile',
      () => doc.set({
        ...data,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
    );
  }

  /// The profile as the server has it, read once — used at sign-in to tell an
  /// existing account from a new one. Empty for a number with no account yet;
  /// null when it could not be read.
  Future<Map<String, dynamic>?> fetchProfile(String uid) async {
    final doc = _user(uid);
    if (doc == null) return null;
    try {
      final snapshot = await doc.get(const GetOptions(source: Source.server));
      return snapshot.data() ?? <String, dynamic>{};
    } catch (error) {
      debugPrint('[firestore] could not read the profile: $error');
      return null;
    }
  }

  // --- Assistant tasks -----------------------------------------------------

  Future<void> saveTask(String uid, AssistantTask task) async {
    final doc = _user(uid);
    if (doc == null) return;
    await _guard(
      'save a task',
      () => doc.collection('tasks').doc(task.id).set({
        ...task.toJson(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
    );
  }

  Future<void> deleteTask(String uid, String taskId) async {
    final doc = _user(uid);
    if (doc == null) return;
    await _guard(
      'remove a task',
      () => doc.collection('tasks').doc(taskId).delete(),
    );
  }

  /// The user's assistant jobs, kept up to date as they change.
  ///
  /// A stream rather than a fetch: a call placed from this phone can finish
  /// while the app is closed, or be answered while the user is on another
  /// screen, and the result should simply appear.
  Stream<List<AssistantTask>> watchTasks(String uid) {
    final doc = _user(uid);
    if (doc == null) return const Stream.empty();
    return doc
        .collection('tasks')
        .orderBy('updatedAt', descending: true)
        .snapshots()
        .map(
          (snapshot) => [
            for (final entry in snapshot.docs)
              ?AssistantTask.fromJson(entry.data()),
          ],
        )
        .handleError((Object error) {
          debugPrint('[firestore] could not read tasks: $error');
        });
  }

  /// The tasks as the server has them right now — pull to refresh. Null when
  /// the server cannot be reached, so a failed refresh changes nothing.
  Future<List<AssistantTask>?> fetchTasks(String uid) async {
    final doc = _user(uid);
    if (doc == null) return null;
    try {
      final snapshot = await doc
          .collection('tasks')
          .orderBy('updatedAt', descending: true)
          .get(const GetOptions(source: Source.server));
      return [
        for (final entry in snapshot.docs)
          ?AssistantTask.fromJson(entry.data()),
      ];
    } catch (error) {
      debugPrint('[firestore] could not refresh tasks: $error');
      return null;
    }
  }

  // --- Contacts ------------------------------------------------------------

  Future<void> saveContact(String uid, Contact contact) async {
    final doc = _user(uid);
    if (doc == null) return;
    await _guard(
      'save a contact',
      () => doc.collection('contacts').doc(contact.id).set({
        'id': contact.id,
        'name': contact.name,
        'phone': contact.phone,
        'role': contact.role,
        'speaksLanguage': contact.speaksLanguage,
        'accent': contact.accent,
        'autoTranslate': contact.autoTranslate,
        'favourite': contact.favourite,
      }, SetOptions(merge: true)),
    );
  }

  Future<void> deleteContact(String uid, String contactId) async {
    final doc = _user(uid);
    if (doc == null) return;
    await _guard(
      'remove a contact',
      () => doc.collection('contacts').doc(contactId).delete(),
    );
  }

  Stream<List<Contact>> watchContacts(String uid) {
    final doc = _user(uid);
    if (doc == null) return const Stream.empty();
    return doc
        .collection('contacts')
        .snapshots()
        .map(
          (snapshot) => [
            for (final entry in snapshot.docs) _contactOf(entry.data()),
          ],
        )
        .handleError((Object error) {
          debugPrint('[firestore] could not read contacts: $error');
        });
  }

  static Contact _contactOf(Map<String, dynamic> data) => Contact(
    id: (data['id'] as Object?)?.toString() ?? '',
    name: (data['name'] as Object?)?.toString() ?? '',
    phone: (data['phone'] as Object?)?.toString() ?? '',
    role: data['role'] as String?,
    speaksLanguage: (data['speaksLanguage'] as Object?)?.toString() ?? 'en',
    accent: data['accent'] is num ? (data['accent'] as num).toInt() : 0,
    autoTranslate: data['autoTranslate'] != false,
    favourite: data['favourite'] == true,
  );

  // --- Call history --------------------------------------------------------

  Future<void> saveCall(String uid, CallRecord call) async {
    final doc = _user(uid);
    if (doc == null) return;
    await _guard(
      'save a call',
      () => doc.collection('calls').doc(call.id).set({
        ...call.toCloudJson(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
    );
  }

  Future<void> deleteCall(String uid, String callId) async {
    final doc = _user(uid);
    if (doc == null) return;
    await _guard(
      'remove a call',
      () => doc.collection('calls').doc(callId).delete(),
    );
  }

  Stream<List<CallRecord>> watchCalls(String uid) {
    final doc = _user(uid);
    if (doc == null) return const Stream.empty();
    return doc
        .collection('calls')
        .orderBy('startedAt', descending: true)
        .limit(200)
        .snapshots()
        .map(
          (snapshot) => [
            for (final entry in snapshot.docs)
              ?CallRecord.fromJson(entry.data()),
          ],
        )
        .handleError((Object error) {
          debugPrint('[firestore] could not read calls: $error');
        });
  }

  /// Call history as the server has it right now — pull to refresh.
  Future<List<CallRecord>?> fetchCalls(String uid) async {
    final doc = _user(uid);
    if (doc == null) return null;
    try {
      final snapshot = await doc
          .collection('calls')
          .orderBy('startedAt', descending: true)
          .limit(200)
          .get(const GetOptions(source: Source.server));
      return [
        for (final entry in snapshot.docs) ?CallRecord.fromJson(entry.data()),
      ];
    } catch (error) {
      debugPrint('[firestore] could not refresh calls: $error');
      return null;
    }
  }

  /// Writes are best effort. Losing a sync is recoverable — the local copy is
  /// still the one the user is looking at — and a thrown error mid-call is not.
  Future<void> _guard(String what, Future<void> Function() write) async {
    try {
      await write();
    } catch (error) {
      debugPrint('[firestore] could not $what: $error');
    }
  }
}
