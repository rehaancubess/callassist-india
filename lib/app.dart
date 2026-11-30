import 'dart:async';

import 'package:flutter/material.dart';

import 'screens/onboarding/onboarding_flow.dart';
import 'screens/shell.dart';
import 'config/pbx_config.dart';
import 'models/models.dart';
import 'services/cloud_store.dart';
import 'services/device_contacts.dart';
import 'services/account_service.dart';
import 'services/firebase_gateway.dart';
import 'services/native_calls.dart';
import 'screens/call/live_call_screen.dart';
import 'services/line_allocator.dart';
import 'services/phone_auth.dart';
import 'services/purchase_service.dart';
import 'services/sip_service.dart';
import 'state/app_state.dart';
import 'state/session_store.dart';
import 'theme/app_theme.dart';
import 'data/film_script.dart';
import 'widgets/cove.dart';

class CallCentralApp extends StatefulWidget {
  const CallCentralApp({
    super.key,
    this.connectToPbx = true,
    this.purchaseService,
  });

  /// Whether to register with the PBX on its own. Off in widget tests, where a
  /// live WebSocket and its reconnect timers outlive the test that started it.
  final bool connectToPbx;

  /// Injectable so purchase behavior can be exercised without a live store.
  final PurchaseService? purchaseService;

  @override
  State<CallCentralApp> createState() => _CallCentralAppState();
}

class _CallCentralAppState extends State<CallCentralApp>
    with WidgetsBindingObserver {
  final AppState _state = AppState();
  final SipService _sip = SipService()..incomingEnabled = false;
  final PhoneAuth _auth = PhoneAuth();
  final CloudStore _cloud = CloudStore();
  final LineAllocator _lines = LineAllocator();
  String? _lastLineKey;
  bool _lineRequestRunning = false;
  bool _lineReady = false;
  Future<void>? _lineWork;
  NativeCalls? _nativeCalls;
  final _navigator = GlobalKey<NavigatorState>();
  StreamSubscription<Map<String, dynamic>>? _cloudProfile;
  String? _followingUid;
  bool _requestedCallPermissions = false;
  late final PurchaseService _purchases;
  late final bool _ownsPurchaseService;

  /// Until the saved session has been read we cannot tell whether to show
  /// onboarding or the app, so nothing is shown that we might have to undo.
  bool _restored = false;

  @override
  void initState() {
    super.initState();
    _ownsPurchaseService = widget.purchaseService == null;
    _purchases = widget.purchaseService ?? PurchaseService();
    _purchases.addListener(_syncSubscription);
    // A finished assistant call reports back whenever it ends, which is rarely
    // while the user is looking at that task. Wiring it here means the result
    // lands wherever they happen to be.
    _sip.onTaskUpdate = _state.applyTaskUpdate;
    // Mirror every task change to the user's own cloud copy. Best effort: the
    // local list is what they are looking at, and a failed sync must not stop
    // the app working offline.
    _state.onTaskSaved = (task) {
      final uid = _auth.uid;
      if (uid != null) unawaited(_cloud.saveTask(uid, task));
    };
    _state.onContactSaved = (contact) {
      final uid = _auth.uid;
      if (uid != null) unawaited(_cloud.saveContact(uid, contact));
    };
    _state.onContactRemoved = (id) {
      final uid = _auth.uid;
      if (uid != null) unawaited(_cloud.deleteContact(uid, id));
    };
    _state.onCallSaved = (call) {
      final uid = _auth.uid;
      if (uid != null) unawaited(_cloud.saveCall(uid, call));
    };
    _state.onCallRemoved = (id) {
      final uid = _auth.uid;
      if (uid != null) unawaited(_cloud.deleteCall(uid, id));
    };
    _state.prepareOutgoingCall = () async {
      _keepRegistered();
      await _lineWork;
      return mounted && _state.signedIn && _auth.uid != null && _lineReady;
    };
    _state.onRetryLine = () {
      _lastLineKey = null;
      _keepRegistered();
    };
    // Pull-to-refresh. Each screen reloads only its own data; the listeners
    // below already keep everything current, so these are for when the user
    // doubts it rather than for correctness.
    _state.onRefreshCalls = () async {
      final uid = _auth.uid;
      if (uid == null) return;
      // An assistant's calls are listed here too, and they are made from its
      // requests rather than stored as calls. Asking only for calls could never
      // bring in one that finished while this phone was not listening, so
      // pulling down did nothing until the app was restarted.
      final tasksLoading = _state.path.hasAssistant
          ? _cloud.fetchTasks(uid)
          : Future<List<AssistantTask>?>.value();
      final calls = await _cloud.fetchCalls(uid);
      final tasks = await tasksLoading;
      if (_auth.uid != uid) return;
      if (calls != null) _state.mergeCalls(calls);
      if (tasks != null) _state.mergeTasks(tasks);
    };
    _state.onRefreshTasks = () async {
      final uid = _auth.uid;
      if (uid == null) return;
      final tasks = await _cloud.fetchTasks(uid);
      if (tasks != null && _auth.uid == uid) _state.mergeTasks(tasks);
    };
    _state.onRefreshLine = () async {
      if (_hasLiveCall) return;
      _lastLineKey = null;
      _keepRegistered();
      await _lineWork;
    };
    // Asked once the code is confirmed, and waited for, so an existing account
    // is recognised before any setup question appears. Retried because the
    // very first read can race the sign-in reaching Firestore.
    _state.onLoadAccount = () async {
      final uid = _auth.uid;
      if (uid == null) return null;
      for (var attempt = 0; attempt < 3; attempt++) {
        final profile = await _cloud.fetchProfile(uid);
        if (profile != null) return ReturningAccount.fromProfile(profile);
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      return null;
    };
    _state.onSyncContacts = ({bool ask = false}) async {
      const reader = DeviceContacts();
      final allowed = ask ? await reader.canRead() : await reader.allowed();
      if (!allowed) return null;
      return _state.mergeDeviceContacts(await reader.read());
    };
    _state.addListener(_syncContactsOnOpen);
    _state.onSignedOut = () {
      _contactsSynced = false;
      _lastLineKey = null;
      _lineReady = false;
      _sip.incomingEnabled = false;
      _cloudTasks?.cancel();
      _cloudContacts?.cancel();
      _cloudProfile?.cancel();
      _cloudTasks = null;
      _cloudContacts = null;
      _cloudProfile = null;
      _cloudCalls?.cancel();
      _cloudCalls = null;
      _followingUid = null;
      unawaited(() async {
        await _nativeCalls?.signOut();
        await _sip.clearAccount();
        await _auth.signOut();
      }());
    };
    _auth.addListener(_followTheUser);
    // Onboarding finishing is what makes registering possible, and it happens
    // long after startup. Without this the app sits signed in and unregistered
    // until something else wakes it, which looks like every server-side feature
    // being broken.
    _state.addListener(_keepRegistered);
    _state.addListener(_keepProfileSaved);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_purchases.start(appUserId: _auth.uid));
    _restoreSession();
  }

  bool _contactsSynced = false;
  Timer? _contactsTimer;

  /// How long after the app is usable before the address book is read. The
  /// phone hands the whole book over in one piece — on an address book of a
  /// thousand-odd people that is a memory spike, and on a phone already short
  /// of memory it killed the app mid-startup. Nothing needs contacts in the
  /// first seconds, so it waits until everything else has settled.
  static const _contactsDelay = Duration(seconds: 5);

  /// Brings in the phone's contacts once per launch, as soon as there is an
  /// account to put them in — at startup, or the moment onboarding finishes.
  /// Only if reading them is already allowed: onboarding is where that is
  /// asked, not a surprise prompt on opening the app.
  void _syncContactsOnOpen() {
    if (_contactsSynced || !_restored || !widget.connectToPbx) return;
    if (!_state.signedIn || !_state.onboarded) return;
    _contactsSynced = true;
    _contactsTimer?.cancel();
    _contactsTimer = Timer(_contactsDelay, () {
      if (mounted && _state.signedIn) unawaited(_state.syncContacts());
    });
  }

  void _syncSubscription() {
    if (_purchases.hasCustomerInfo) {
      _state.syncSubscription(_purchases.plan);
      _lastLineKey = null;
      _keepRegistered();
    }
  }

  StreamSubscription<List<AssistantTask>>? _cloudTasks;
  StreamSubscription<List<Contact>>? _cloudContacts;
  StreamSubscription<List<CallRecord>>? _cloudCalls;

  /// Subscribes to the signed-in user's tasks, and drops them on sign-out.
  ///
  /// A call booked for eight o'clock is placed by the PBX whether the app is
  /// open or not, so its result arrives in Firestore rather than to a listening
  /// phone. This is what makes it show up.
  void _followTheUser() {
    final uid = _auth.uid;
    if (_followingUid != uid) {
      _cloudTasks?.cancel();
      _cloudContacts?.cancel();
      _cloudProfile?.cancel();
      _cloudTasks = null;
      _cloudContacts = null;
      _cloudProfile = null;
      _cloudCalls?.cancel();
      _cloudCalls = null;
      _followingUid = uid;
      _lastProfileKey = null;
    }
    if (uid == null) {
      unawaited(_purchases.clearIdentity());
      _cloudTasks?.cancel();
      _cloudContacts?.cancel();
      _cloudTasks = null;
      _cloudContacts = null;
      _cloudCalls?.cancel();
      _cloudCalls = null;
      return;
    }
    unawaited(_purchases.identify(uid));
    if (_cloudTasks != null) return;
    _cloudTasks = _cloud.watchTasks(uid).listen(_state.mergeTasks);
    _cloudContacts = _cloud.watchContacts(uid).listen(_state.mergeContacts);
    _cloudCalls = _cloud.watchCalls(uid).listen(_state.mergeCalls);
    _cloudProfile = _cloud.watchProfile(uid).listen((profile) {
      final retention = TranscriptRetention.values
          .where((v) => v.name == profile['retention'])
          .firstOrNull;
      if (retention != null && retention != _state.retention) {
        _state.retention = retention;
      }
      // The name and number are what this account is, not settings of this
      // handset. Whether setup is already done is asked at sign-in instead —
      // see onLoadAccount — because this stream arrives whenever it likes.
      _state.mergeProfile(
        name: profile['name'] as String?,
        phone: profile['phone'] as String?,
      );
    });
    unawaited(
      _nativeCalls?.registerDevice().catchError((Object _) {}) ??
          Future<void>.value(),
    );
    _keepRegistered();
    _keepProfileSaved();
  }

  String? _lastProfileKey;

  /// Pushes the profile up whenever the identity behind it changes.
  ///
  /// This used to run once, at sign-in, from whatever the phone happened to
  /// know at that moment — which on a fresh install is nothing at all. The
  /// name and path chosen during onboarding, seconds later, therefore never
  /// reached the account, and the next sign-in had nothing to restore.
  ///
  /// Nothing is written until onboarding is done, so a default path or a
  /// not-yet-onboarded flag cannot overwrite a real answer given elsewhere.
  void _keepProfileSaved() {
    if (!_state.signedIn) return;
    final uid = _auth.uid;
    if (uid == null) return;
    final communication = _state.communicationProfile;
    final key =
        '${_state.displayName}/${_state.phone}/${_state.path.name}'
        '/${_state.plan.name}/${_state.onboarded}/$communication';
    if (key == _lastProfileKey) return;
    _lastProfileKey = key;
    // Path, plan and communication settings only once setup is done: before
    // that they are this phone's defaults, and writing them would overwrite
    // the real ones an existing account is about to be recognised by.
    final done = _state.onboarded;
    unawaited(
      _cloud.saveProfile(
        uid,
        name: _state.displayName,
        phone: _state.phone,
        path: done ? _state.path : null,
        plan: done ? _state.plan : null,
        onboarded: done ? true : null,
        communication: done ? communication : null,
      ),
    );
  }

  Future<void> _restoreSession() async {
    final store = await SessionStore.open();
    await _state.restore(store);
    _syncSubscription();
    // Revalidate with the server before using any previously saved endpoint.
    // A cached number is not proof of ownership or an active subscription.
    if (!mounted) return;
    setState(() => _restored = true);
    if (widget.connectToPbx && FirebaseGateway.ready) {
      _nativeCalls = NativeCalls(
        _sip,
        onAnswered: (caller) {
          // Matched on the number rather than the exact string: caller ID
          // arrives as +91…, and the same person may be saved as 0… or with
          // spaces, which used to answer as a wall of digits.
          final contact =
              _state.contactForPhone(caller) ??
              Contact(id: caller, name: caller, phone: caller);
          _navigator.currentState?.push(
            MaterialPageRoute(
              builder: (_) => LiveCallScreen(
                contact: contact,
                mode: _state.resolveMode(CallMode.automatic),
                incoming: true,
                autoDial: false,
              ),
            ),
          );
        },
      );
      await _nativeCalls!.start();
    }
    // Filming the paid side: the account signs in as itself and is put on the
    // assistant path here, so the film does not need a second subscriber.
    if (kFilmAssistant) _state.choosePath(UserPath.assistant);
    if (kFilmAccess) _state.choosePath(UserPath.access);
    _followTheUser();
    _keepRegistered();
    _syncContactsOnOpen();
  }

  Future<void> _claimLine(String uid, String key) async {
    _lineRequestRunning = true;
    _lastLineKey = key;
    final mode = _state.path;
    if (kFilmMode) {
      _lineReady = true;
      _lineRequestRunning = false;
      if (mode.hasAssistant) {
        if (!_state.isSubscribed) _state.subscribe(PlanTier.assistant);
        _state.setCallingLine(
          kFilmAssistantNumber,
          'Your dedicated assistant number',
        );
      } else {
        _state.setCallingLine(
          kFilmNumber,
          'Shared number · Outgoing calls only',
        );
      }
      return;
    }
    _state.setCallingLine('', 'Setting up your calling line…', busy: true);
    try {
      final line =
          PbxConfig.developmentAccess &&
              mode == UserPath.access &&
              PbxConfig.isConfigured
          ? AssignedLine(
              extension: PbxConfig.extension,
              publicNumber: PbxConfig.extension,
              mode: UserPath.access,
            )
          : await _lines.lineFor(mode);
      if (!mounted ||
          _auth.uid != uid ||
          !_state.signedIn ||
          _state.path != mode) {
        return;
      }
      if (line.sipPassword != null) {
        await _sip.useAccount(
          line.extension,
          line.sipPassword!,
          line.sipHost!,
          line.sipWebSocketUrl!,
        );
      } else if (PbxConfig.developmentAccess) {
        await _sip.useExtension(line.extension);
      } else {
        throw const AccountFailure(
          'Your calling credentials are awaiting setup. Please retry.',
        );
      }
      if (!mounted || _auth.uid != uid || !_state.signedIn) {
        await _sip.disconnect();
        return;
      }
      _sip.incomingEnabled = line.incomingEnabled;
      _lineReady = true;
      _state.setCallingLine(
        line.publicNumber,
        PbxConfig.developmentAccess && mode == UserPath.access
            ? 'Development test line · Outgoing calls only'
            : line.incomingEnabled
            ? 'Your dedicated assistant number'
            : 'Shared number · Outgoing calls only',
      );
    } catch (error) {
      if (!mounted ||
          _auth.uid != uid ||
          !_state.signedIn ||
          _state.path != mode) {
        return;
      }
      _lineReady = false;
      _sip.incomingEnabled = false;
      if (!_hasLiveCall) await _sip.disconnect();
      if (!mounted || _auth.uid != uid || !_state.signedIn) return;
      _state.setCallingLine(
        '',
        error is AccountFailure
            ? error.message
            : 'Could not set up your calling line. Please retry.',
      );
    } finally {
      _lineRequestRunning = false;
      if (mounted) _keepRegistered();
    }
  }

  /// Registers with the PBX, and keeps doing so.
  ///
  /// There is no "connect" button any more. Someone who cannot use a phone
  /// should not have to know what a PBX is, let alone notice that they are
  /// signed out of one — the app is either able to make calls or it is not, and
  /// that is the app's problem to solve.
  bool _connecting = false;
  bool get _hasLiveCall => [
    LiveCallStatus.dialling,
    LiveCallStatus.ringing,
    LiveCallStatus.connected,
  ].contains(_sip.callStatus);

  void _keepRegistered() {
    if (!widget.connectToPbx) return;
    if (!_state.onboarded) return;
    // Filming skips sign-in, so there is no uid and no Firebase to wait for.
    // The film branch of _claimLine hands back a fixed number anyway.
    if (!kFilmMode && (!_state.signedIn || !FirebaseGateway.ready)) return;
    final uid = kFilmMode ? 'film' : _auth.uid;
    if (uid == null) return;
    final key = '$uid/${_state.path.name}/${_state.plan.name}';
    if (!_lineRequestRunning && key != _lastLineKey) {
      _lineWork = _claimLine(uid, key);
      unawaited(_lineWork);
    }
    if (!_lineReady || _lineRequestRunning) return;
    if (_sip.incomingEnabled &&
        !_requestedCallPermissions &&
        _nativeCalls != null) {
      _requestedCallPermissions = true;
      unawaited(_nativeCalls!.requestPermissions().catchError((Object _) {}));
    }
    if (!_sip.hasCredentials) return;
    if (_sip.isRegistered || _connecting) return;
    _connecting = true;
    unawaited(_sip.connect().whenComplete(() => _connecting = false));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // iOS tears the WebSocket down in the background, so a phone that has been
    // in a pocket comes back unregistered and cannot be called.
    if (state == AppLifecycleState.resumed) {
      if (!_hasLiveCall) {
        _lastLineKey = null;
        _keepRegistered();
      }
      unawaited(
        _nativeCalls?.recover().catchError((Object _) {}) ??
            Future<void>.value(),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _state.removeListener(_keepRegistered);
    _state.removeListener(_keepProfileSaved);
    _state.removeListener(_syncContactsOnOpen);
    _contactsTimer?.cancel();
    _nativeCalls?.dispose();
    _cloudProfile?.cancel();
    _cloudTasks?.cancel();
    _cloudContacts?.cancel();
    _cloudCalls?.cancel();
    _auth.removeListener(_followTheUser);
    _purchases.removeListener(_syncSubscription);
    if (_ownsPurchaseService) _purchases.dispose();
    _lines.dispose();
    _sip.dispose();
    _auth.dispose();
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PurchaseScope(
      purchases: _purchases,
      child: SipScope(
        service: _sip,
        child: PhoneAuthScope(
          auth: _auth,
          child: AppScope(
            state: _state,
            child: ListenableBuilder(
              listenable: _state,
              builder: (context, _) {
                return MaterialApp(
                  title: 'CallAssist India',
                  navigatorKey: _navigator,
                  debugShowCheckedModeBanner: false,
                  theme: buildAppTheme(Brightness.light),
                  darkTheme: buildAppTheme(Brightness.dark),
                  themeMode: _state.themeMode,
                  builder: (context, child) {
                    // Caption size is a first-class accessibility control, so it
                    // scales the whole app rather than just the call screen.
                    final media = MediaQuery.of(context);
                    return MediaQuery(
                      data: media.copyWith(
                        disableAnimations:
                            media.disableAnimations || _state.reduceMotion,
                        textScaler: ReadingTextScaler(
                          media.textScaler,
                          _state.captionScale,
                        ),
                      ),
                      child: child ?? const SizedBox.shrink(),
                    );
                  },
                  home: !_restored
                      ? const _Loading()
                      : (_state.onboarded
                            ? const AppShell()
                            : const OnboardingFlow()),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown for the moment it takes to read the saved session off disk. Kept
/// deliberately plain — a spinner here would look like something is wrong.
///
/// The same still Cove, size and colour as the native launch screen, so the
/// hand-over from splash to app is invisible.
class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.canvas,
      body: const Center(
        child: Cove(size: 200, animate: false, decorated: false),
      ),
    );
  }
}
