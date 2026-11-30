import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/countries.dart';
import '../../data/film_script.dart';
import '../../data/languages.dart';
import '../../models/models.dart';
import '../../services/phone_auth.dart';
import '../../widgets/cove.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_widgets.dart';

class OnboardingFlow extends StatefulWidget {
  const OnboardingFlow({super.key});

  @override
  State<OnboardingFlow> createState() => _OnboardingFlowState();
}

class _OnboardingFlowState extends State<OnboardingFlow> {
  int _step = 0;

  /// True while the account behind a just-verified number is being read.
  bool _checking = false;

  /// Set when that number already has a finished account: the flow shows a
  /// welcome back instead of asking setup questions it already has answers to.
  ReturningAccount? _returning;

  /// Steps after the path choice depend on what the person signed up for, so
  /// assistant-only users never sit through the accessibility profile.
  List<_Step> get _steps {
    final app = context.app;
    return [
      _Step.welcome,
      // Filming never signs in. The number and code steps need a live OTP, and
      // what the film has to show is the setup the app actually asks about.
      if (!kFilmMode) ...[_Step.phone, _Step.otp],
      _Step.name,
      _Step.path,
      if (app.path.hasAccess) ...[
        _Step.skills,
        _Step.languages,
        _Step.voice,
        _Step.declaration,
      ] else
        // Assistant users skip the accessibility profile, but languages still
        // matter — that is what lets the assistant call in the local one.
        _Step.languages,
      _Step.ready,
    ];
  }

  void _next() {
    final steps = _steps;
    if (steps[_step] == _Step.otp) {
      _checkForAccount();
      return;
    }
    if (_step >= steps.length - 1) {
      // The root route is chosen from state, not pushed. Replacing it here
      // would tear out the route that signing out later needs to swap back.
      context.app.completeOnboarding();
      return;
    }
    setState(() => _step++);
  }

  void _back() {
    if (_step == 0) return;
    setState(() => _step--);
  }

  /// Signing in to an existing account is not signing up: before any setup
  /// question, find out whether this number already has one.
  Future<void> _checkForAccount() async {
    setState(() => _checking = true);
    final account = await context.app.findReturningAccount();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _returning = account;
      if (account == null) _step++;
    });
  }

  /// Wrong number, or someone else's phone: sign out and ask again.
  void _notThem() {
    context.app.signOut();
    setState(() {
      _returning = null;
      _step = _steps.indexOf(_Step.phone);
    });
  }

  @override
  Widget build(BuildContext context) {
    final steps = _steps;
    final current = steps[_step.clamp(0, steps.length - 1)];
    final returning = _returning;

    if (_checking || returning != null) {
      return Scaffold(
        body: AppBackground(
          child: SafeArea(
            child: AnimatedSwitcher(
              duration: AppMotion.base,
              switchInCurve: AppMotion.curve,
              child: returning == null
                  ? const _CheckingStep(key: ValueKey('checking'))
                  : _WelcomeBackStep(
                      key: const ValueKey('welcome-back'),
                      account: returning,
                      onContinue: () => context.app.resumeAccount(returning),
                      onNotThem: _notThem,
                    ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: AppBackground(
        child: SafeArea(
          child: Column(
            children: [
              if (current != _Step.welcome)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Row(
                    children: [
                      SoftBackButton(onTap: _back),
                      Expanded(
                        child: StepDots(
                          count: steps.length - 1,
                          index: _step - 1,
                        ),
                      ),
                      const SizedBox(width: 44),
                    ],
                  ),
                ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: AppMotion.base,
                  switchInCurve: AppMotion.curve,
                  child: KeyedSubtree(
                    key: ValueKey(current),
                    child: switch (current) {
                      _Step.welcome => _WelcomeStep(onNext: _next),
                      _Step.phone => _PhoneStep(onNext: _next),
                      _Step.otp => _OtpStep(onNext: _next),
                      _Step.name => _NameStep(onNext: _next),
                      _Step.path => _PathStep(onNext: _next),
                      _Step.skills => _SkillsStep(onNext: _next),
                      _Step.languages => _LanguagesStep(onNext: _next),
                      _Step.voice => _VoiceStep(onNext: _next),
                      _Step.declaration => _DeclarationStep(onNext: _next),
                      _Step.ready => _ReadyStep(onNext: _next),
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _Step {
  welcome,
  phone,
  otp,
  name,
  path,
  skills,
  languages,
  voice,
  declaration,
  ready,
}

/// Shown for the moment it takes to read the account behind a number.
class _CheckingStep extends StatelessWidget {
  const _CheckingStep({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Cove(size: 110),
          const SizedBox(height: AppGap.xl),
          Text('Checking your account…', style: context.type.titleLarge),
        ],
      ),
    );
  }
}

/// An existing account, recognised at sign-in. One screen and a Continue,
/// rather than setup questions it already has the answers to — with a way
/// out for someone who typed the wrong number or picked up the wrong phone.
class _WelcomeBackStep extends StatelessWidget {
  const _WelcomeBackStep({
    super.key,
    required this.account,
    required this.onContinue,
    required this.onNotThem,
  });

  final ReturningAccount account;
  final VoidCallback onContinue;
  final VoidCallback onNotThem;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final app = context.app;
    final assistant = account.path.hasAssistant;
    final number = app.phone.isEmpty ? '' : prettyPhone(app.phone);

    return SpaciousBody(
      padding: const EdgeInsets.fromLTRB(26, 0, 26, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Spacer(flex: 3),
          const Cove(size: 130),
          const SizedBox(height: AppGap.xl),
          Text(
            'Welcome back,\n${account.name}',
            style: context.type.displayMedium,
          ),
          const SizedBox(height: AppGap.md),
          Text(
            'Your account is ready — everything is where you left it.',
            style: context.type.bodyLarge?.copyWith(color: p.inkSoft),
          ),
          const SizedBox(height: AppGap.xxl),
          RowGroup(
            children: [
              if (number.isNotEmpty)
                AppRow(
                  title: 'Signed in as',
                  value: number,
                  icon: Icons.smartphone_rounded,
                  tone: p.brand,
                ),
              AppRow(
                title: 'Account',
                value: assistant ? 'Calling assistant' : 'Accessible calling',
                icon: assistant
                    ? Icons.auto_awesome_rounded
                    : Icons.closed_caption_rounded,
                tone: assistant ? p.assist : p.talk,
              ),
            ],
          ),
          const Spacer(flex: 4),
          BigButton(
            label: 'Continue',
            icon: Icons.arrow_forward_rounded,
            color: assistant ? p.assist : p.brand,
            foreground: assistant ? Colors.white : p.onBrand,
            onPressed: onContinue,
          ),
          const SizedBox(height: AppGap.sm),
          Center(
            child: TextButton(
              onPressed: onNotThem,
              child: const Text('Not you? Use a different number'),
            ),
          ),
          const Spacer(),
        ],
      ),
    );
  }
}

/// Shared frame: scrolling content with the primary action pinned at the base
/// so the next step is always reachable without hunting.
class _StepFrame extends StatelessWidget {
  const _StepFrame({
    required this.title,
    required this.children,
    required this.actionLabel,
    required this.onAction,
    this.subtitle,
    this.actionEnabled = true,
    this.footnote,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;
  final String actionLabel;
  final VoidCallback? onAction;
  final bool actionEnabled;
  final Widget? footnote;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, AppGap.xxl),
            children: [
              ScreenTitle(title, subtitle: subtitle),
              const SizedBox(height: AppGap.xxl),
              ...children,
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            22,
            10,
            22,
            18 + MediaQuery.of(context).viewInsets.bottom * 0,
          ),
          child: Column(
            children: [
              if (footnote != null) ...[
                footnote!,
                const SizedBox(height: AppGap.md),
              ],
              BigButton(
                label: actionLabel,
                enabled: actionEnabled,
                onPressed: onAction,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// --- 1. Welcome --------------------------------------------------------------

class _WelcomeStep extends StatelessWidget {
  const _WelcomeStep({required this.onNext});

  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SpaciousBody(
      padding: const EdgeInsets.fromLTRB(26, 0, 26, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Spacer(flex: 3),
          // Cove, at the size the brief calls an onboarding illustration.
          // The first thing anyone sees of this app should be a face, not a
          // logo — most people arrive here on someone else's recommendation.
          const Cove(size: 150),
          const SizedBox(height: AppGap.xl),
          Text('CallAssist India', style: context.type.displayLarge),
          const SizedBox(height: AppGap.md),
          Text(
            'Call anyone.\nIn your language.\nIn your way.',
            style: context.type.headlineMedium?.copyWith(
              color: p.inkSoft,
              fontWeight: FontWeight.w600,
              fontVariations: appFontWeight(FontWeight.w600),
            ),
          ),
          const Spacer(flex: 4),
          BigButton(
            label: 'Continue with phone number',
            icon: Icons.smartphone_rounded,
            onPressed: onNext,
          ),
          const SizedBox(height: AppGap.lg),
          Text(
            'No email. No password. Just your number.',
            textAlign: TextAlign.center,
            style: context.type.bodySmall,
          ),
          const Spacer(),
        ],
      ),
    );
  }
}

// --- 2. Phone ----------------------------------------------------------------

class _PhoneStep extends StatefulWidget {
  const _PhoneStep({required this.onNext});

  final VoidCallback onNext;

  @override
  State<_PhoneStep> createState() => _PhoneStepState();
}

class _PhoneStepState extends State<_PhoneStep> {
  final _controller = TextEditingController();
  bool _sending = false;
  // India unless they say otherwise: most people signing in are there, and
  // the App Review accounts are +91.
  Country _country = kIndia;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _valid => signInNumber(_country, _controller.text) != null;

  Future<void> _pickCountry() async {
    final picked = await showModalBottomSheet<Country>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CountrySheet(selected: _country),
    );
    if (picked != null && mounted) setState(() => _country = picked);
  }

  Future<void> _send() async {
    final number = signInNumber(_country, _controller.text)!;
    context.app.signIn('+${number.countryCode} ${number.nsn}');

    final auth = PhoneAuthScope.read(context);
    // Without cloud config there is no code to send. The app still works —
    // locally — so onboarding continues rather than dead-ending on a service
    // the user has never heard of.
    if (!auth.available) {
      widget.onNext();
      return;
    }

    setState(() => _sending = true);
    final sent = await auth.sendCode(number.international);
    if (!mounted) return;
    setState(() => _sending = false);
    if (sent) {
      widget.onNext();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(auth.problem ?? 'We could not send that code.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return _StepFrame(
      title: "What's your number?",
      subtitle: "We'll send you a code to check it's really you.",
      actionLabel: _sending ? 'Sending…' : 'Send code',
      actionEnabled: _valid && !_sending,
      onAction: _send,
      footnote: Text(
        'Standard SMS charges may apply.',
        textAlign: TextAlign.center,
        style: context.type.bodySmall,
      ),
      children: [
        SoftCard(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          child: Row(
            children: [
              // Visitors sign in with the number they arrived with, so the
              // country has to be changeable, and say so to a screen reader.
              Semantics(
                button: true,
                label:
                    'Country code, ${_country.name}, plus ${_country.dialCode}. '
                    'Double tap to change.',
                excludeSemantics: true,
                onTap: _pickCountry,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _pickCountry,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      children: [
                        Text(_country.flag, style: context.type.headlineSmall),
                        const SizedBox(width: AppGap.sm),
                        Text(
                          '+${_country.dialCode}',
                          style: context.type.headlineSmall?.copyWith(
                            color: p.inkSoft,
                          ),
                        ),
                        Icon(
                          Icons.expand_more_rounded,
                          size: 20,
                          color: p.inkSoft,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppGap.sm),
              Container(width: 1, height: 30, color: p.outline),
              const SizedBox(width: AppGap.md),
              Expanded(
                child: TextField(
                  controller: _controller,
                  autofocus: true,
                  keyboardType: TextInputType.phone,
                  style: context.type.headlineSmall,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(_country.maxDigits),
                  ],
                  decoration: InputDecoration(
                    hintText: _country.iso == kIndia.iso
                        ? '98450 11234'
                        : _country.example,
                    hintStyle: context.type.headlineSmall?.copyWith(
                      color: p.inkFaint,
                    ),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 20),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Chooses the country of the number they are signing in with.
class _CountrySheet extends StatefulWidget {
  const _CountrySheet({required this.selected});

  final Country selected;

  @override
  State<_CountrySheet> createState() => _CountrySheetState();
}

class _CountrySheetState extends State<_CountrySheet> {
  List<Country> _shown = kCountries;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final media = MediaQuery.of(context);
    return Padding(
      // Keeps the list above the keyboard while they search.
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: SafeArea(
        child: SizedBox(
          height: media.size.height * 0.8,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Where is your number from?',
                  style: context.type.headlineSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  'Use the number you already have. Visiting India? Your '
                  'home number works.',
                  style: context.type.bodyMedium,
                ),
                const SizedBox(height: AppGap.lg),
                TextField(
                  autofocus: false,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    hintText: 'Search country or code',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                  onChanged: (query) =>
                      setState(() => _shown = searchCountries(query)),
                ),
                const SizedBox(height: AppGap.md),
                Expanded(
                  child: _shown.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.only(top: AppGap.lg),
                          child: Text(
                            'No country matches that.',
                            style: context.type.bodyMedium,
                          ),
                        )
                      : ListView.separated(
                          itemCount: _shown.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: AppGap.sm),
                          itemBuilder: (context, i) {
                            final country = _shown[i];
                            final chosen = country.iso == widget.selected.iso;
                            void pick() => Navigator.of(context).pop(country);
                            // Read as "United Kingdom, plus 44", not as flag
                            // emoji — and excluding the card's own semantics
                            // drops its tap, so this node needs one of its own.
                            return Semantics(
                              button: true,
                              selected: chosen,
                              label:
                                  '${country.name}, plus ${country.dialCode}',
                              excludeSemantics: true,
                              onTap: pick,
                              child: SoftCard(
                                elevated: false,
                                color: chosen ? p.talkSoft : p.surfaceSoft,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 14,
                                ),
                                onTap: pick,
                                child: Row(
                                  children: [
                                    Text(
                                      country.flag,
                                      style: context.type.titleLarge,
                                    ),
                                    const SizedBox(width: AppGap.md),
                                    Expanded(
                                      child: Text(
                                        country.name,
                                        style: context.type.bodyLarge,
                                      ),
                                    ),
                                    Text(
                                      '+${country.dialCode}',
                                      style: context.type.bodyLarge?.copyWith(
                                        color: p.inkSoft,
                                      ),
                                    ),
                                    if (chosen) ...[
                                      const SizedBox(width: AppGap.sm),
                                      Icon(
                                        Icons.check_circle_rounded,
                                        size: 20,
                                        color: p.talk,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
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

// --- 4. Name -----------------------------------------------------------------

/// Asks what to call them.
///
/// Not a nicety. The assistant introduces itself on every call it makes — "Hi,
/// I'm [their name]'s assistant" — so without a name it either says nothing, or says
/// whatever the app was seeded with, to a real stranger, on the user's behalf.
class _NameStep extends StatefulWidget {
  const _NameStep({required this.onNext});

  final VoidCallback onNext;

  @override
  State<_NameStep> createState() => _NameStepState();
}

class _NameStepState extends State<_NameStep> {
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    // read, not context.app: subscribing to an inherited widget during
    // initState is illegal, and the name here never changes underneath us.
    _controller.text = AppScope.read(context).displayName;
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _name => _controller.text.trim();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return _StepFrame(
      title: "What's your name?",
      subtitle:
          "Your assistant introduces itself with it — \"Hi, I'm "
          "${_name.isEmpty ? 'your' : "$_name's"} assistant\".",
      actionLabel: 'Continue',
      actionEnabled: _name.length > 1,
      onAction: () {
        context.app.setDisplayName(_name);
        widget.onNext();
      },
      children: [
        SoftCard(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          child: Row(
            children: [
              Icon(Icons.person_rounded, color: p.brand, size: 24),
              const SizedBox(width: AppGap.md),
              Expanded(
                child: TextField(
                  controller: _controller,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  style: context.type.headlineSmall,
                  decoration: InputDecoration(
                    hintText: 'Your first name',
                    hintStyle: context.type.headlineSmall?.copyWith(
                      color: p.inkFaint,
                    ),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 20),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// --- 3. OTP ------------------------------------------------------------------

class _OtpStep extends StatefulWidget {
  const _OtpStep({required this.onNext});

  final VoidCallback onNext;

  @override
  State<_OtpStep> createState() => _OtpStepState();
}

class _OtpStepState extends State<_OtpStep> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  static const _length = 6;
  bool _checking = false;
  bool _moved = false;
  PhoneAuth? _auth;

  @override
  void initState() {
    super.initState();
    // The step transition steals focus, so claim it once the frame settles.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
    _controller.addListener(() {
      setState(() {});
      if (_controller.text.length == _length) {
        FocusScope.of(context).unfocus();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _auth = PhoneAuthScope.read(context)..addListener(_maybeAlreadyIn);
    });
  }

  /// Android can confirm some numbers without any SMS at all, so this screen
  /// may be satisfied before the user types anything.
  void _maybeAlreadyIn() {
    if (_auth?.stage == PhoneAuthStage.signedIn) _goOn();
  }

  /// Moves to the next step, once.
  ///
  /// Signing in can be reported twice: the call that did it returns, and the
  /// listener above fires on the same state change. Advancing on both skips the
  /// step after this one entirely — which is how someone ends up past the
  /// account-type choice without ever having seen it.
  void _goOn() {
    if (_moved || !mounted) return;
    _moved = true;
    widget.onNext();
  }

  Future<void> _verify() async {
    final auth = _auth ?? PhoneAuthScope.read(context);
    if (!auth.available) {
      _goOn();
      return;
    }
    setState(() => _checking = true);
    final ok = await auth.confirmCode(_controller.text);
    if (!mounted) return;
    setState(() => _checking = false);
    if (ok) {
      _goOn();
    } else {
      _controller.clear();
      _focus.requestFocus();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(auth.problem ?? 'That code was not right.')),
      );
    }
  }

  Future<void> _resend() async {
    final auth = _auth ?? PhoneAuthScope.read(context);
    if (!auth.available) return;
    await auth.sendCode(auth.number);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(auth.problem ?? 'Sent another code to ${auth.number}.'),
      ),
    );
  }

  @override
  void dispose() {
    _auth?.removeListener(_maybeAlreadyIn);
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final digits = _controller.text;
    return _StepFrame(
      title: 'Enter your code',
      subtitle: 'Sent to ${context.app.phone}.',
      actionLabel: _checking ? 'Checking…' : 'Verify',
      actionEnabled: digits.length == _length && !_checking,
      onAction: _verify,
      footnote: TextButton(
        onPressed: _checking ? null : _resend,
        child: const Text("Didn't get it? Send again"),
      ),
      children: [
        GestureDetector(
          onTap: () => _focus.requestFocus(),
          child: Stack(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = 0; i < _length; i++)
                    AnimatedContainer(
                      duration: AppMotion.quick,
                      width: 48,
                      height: 62,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: i == digits.length
                              ? p.brand
                              : (i < digits.length
                                    ? p.brand.withValues(alpha: 0.4)
                                    : p.outline),
                          width: i == digits.length ? 2 : 1.5,
                        ),
                      ),
                      child: Text(
                        i < digits.length ? digits[i] : '',
                        style: context.type.headlineMedium,
                      ),
                    ),
                ],
              ),
              Positioned.fill(
                child: Opacity(
                  opacity: 0,
                  child: TextField(
                    controller: _controller,
                    focusNode: _focus,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(_length),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// --- 4. Path -----------------------------------------------------------------

class _PathStep extends StatelessWidget {
  const _PathStep({required this.onNext});

  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;
    return _StepFrame(
      title: 'How would you like to use CallAssist?',
      subtitle: 'Pick the one that fits. This sets up the whole app for you.',
      actionLabel: 'Continue',
      onAction: onNext,
      children: [
        ChoiceTile(
          title: UserPath.access.title,
          blurb: UserPath.access.blurb,
          icon: Icons.record_voice_over_rounded,
          accent: p.talk,
          selected: app.path == UserPath.access,
          onTap: () => app.choosePath(UserPath.access),
          badge: Pill('Free', color: p.talk),
        ),
        const SizedBox(height: AppGap.md),
        ChoiceTile(
          title: UserPath.assistant.title,
          blurb: UserPath.assistant.blurb,
          icon: Icons.auto_awesome_rounded,
          accent: p.assist,
          selected: app.path == UserPath.assistant,
          onTap: () => app.choosePath(UserPath.assistant),
          badge: Pill('Paid', color: p.assist),
        ),
        const SizedBox(height: AppGap.xl),
        SoftCard(
          color: p.surfaceSoft,
          elevated: false,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_rounded, size: 18, color: p.inkSoft),
              const SizedBox(width: AppGap.md),
              Expanded(
                child: Text(
                  'CallAssist works as one or the other, not both. Choose '
                  'carefully — this is set up once and stays that way.',
                  style: context.type.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// --- 5. Communication skills -------------------------------------------------

class _SkillsStep extends StatelessWidget {
  const _SkillsStep({required this.onNext});

  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return _StepFrame(
      title: 'How do you communicate?',
      subtitle:
          'Pick everything that applies. This shapes how calls work for you.',
      actionLabel: 'Continue',
      actionEnabled: app.skills.isNotEmpty,
      onAction: onNext,
      children: [
        for (final skill in CommunicationSkill.values.where(
          (skill) => skill != CommunicationSkill.signs,
        )) ...[
          ChoiceTile(
            title: skill.label,
            blurb: skill.blurb,
            multi: true,
            selected: app.hasSkill(skill),
            onTap: () => app.toggleSkill(skill),
          ),
          const SizedBox(height: AppGap.md),
        ],
      ],
    );
  }
}

// --- 6. Languages ------------------------------------------------------------

class _LanguagesStep extends StatelessWidget {
  const _LanguagesStep({required this.onNext});

  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;
    return _StepFrame(
      title: 'What languages do you use?',
      subtitle:
          'CallAssist can read a call to you in one language while the other person speaks another.',
      actionLabel: 'Continue',
      onAction: onNext,
      children: [
        const SectionLabel('I prefer to read'),
        Wrap(
          spacing: AppGap.sm,
          runSpacing: AppGap.sm,
          children: [
            for (final language in kLanguages)
              SelectChip(
                label: language.name,
                sublabel: language.nativeName == language.name
                    ? null
                    : language.nativeName,
                selected: app.readingLanguage == language.code,
                onTap: () => app.readingLanguage = language.code,
              ),
          ],
        ),
        const SizedBox(height: AppGap.xxl),
        const SectionLabel('People I call usually speak'),
        Wrap(
          spacing: AppGap.sm,
          runSpacing: AppGap.sm,
          children: [
            for (final language in kLanguages)
              SelectChip(
                label: language.name,
                sublabel: language.isPreview ? 'beta' : null,
                tone: p.talk,
                selected: app.theirLanguages.contains(language.code),
                onTap: () => app.toggleTheirLanguage(language.code),
              ),
          ],
        ),
        const SizedBox(height: AppGap.xl),
        _TranslationPreview(),
      ],
    );
  }
}

/// Shows the translation promise concretely instead of describing it.
class _TranslationPreview extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;
    final theirCode = app.theirLanguages.isEmpty
        ? 'hi'
        : app.theirLanguages.first;
    final their = languageOf(theirCode);
    final yours = languageOf(app.readingLanguage);

    return SoftCard(
      color: p.talkSoft,
      elevated: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeading(
            icon: Icons.translate_rounded,
            label: 'They speak ${their.name}, you read ${yours.name}',
            color: p.talk,
          ),
          const SizedBox(height: AppGap.lg),
          Text(
            their.sample,
            style: context.type.bodyMedium?.copyWith(color: p.inkSoft),
          ),
          const SizedBox(height: AppGap.sm),
          Row(
            children: [
              Icon(
                Icons.subdirectory_arrow_right_rounded,
                size: 16,
                color: p.talk,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  yours.sample,
                  style: context.type.bodyLarge?.copyWith(color: p.ink),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// --- 7. Voice ----------------------------------------------------------------

class _VoiceStep extends StatelessWidget {
  const _VoiceStep({required this.onNext});

  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;
    return _StepFrame(
      title: 'How should CallAssist speak for you?',
      subtitle: 'This is the voice the other person hears when you type.',
      actionLabel: 'Continue',
      onAction: onNext,
      children: [
        for (final voice in SpeakingVoice.values) ...[
          ChoiceTile(
            title: voice.label,
            blurb: voice.blurb,
            icon: voice == SpeakingVoice.custom
                ? Icons.mic_rounded
                : Icons.graphic_eq_rounded,
            selected: app.voice == voice,
            onTap: () => app.voice = voice,
            badge: voice == SpeakingVoice.custom
                ? Pill('Later', color: p.inkFaint, dense: true)
                : IconButton(
                    onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('${voice.label} would play here')),
                    ),
                    icon: Icon(
                      Icons.play_circle_fill_rounded,
                      color: p.brand,
                      size: 32,
                    ),
                  ),
          ),
          const SizedBox(height: AppGap.md),
        ],
      ],
    );
  }
}

// --- 8. Self declaration (scope 22) ------------------------------------------

class _DeclarationStep extends StatefulWidget {
  const _DeclarationStep({required this.onNext});

  final VoidCallback onNext;

  @override
  State<_DeclarationStep> createState() => _DeclarationStepState();
}

class _DeclarationStepState extends State<_DeclarationStep> {
  bool _agreed = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return _StepFrame(
      title: 'Accessible calling is free',
      subtitle:
          'CallAssist Access is provided free for people who need communication accessibility. We take your word for it — no paperwork, no proof.',
      actionLabel: 'Continue',
      actionEnabled: _agreed,
      onAction: widget.onNext,
      children: [
        ChoiceTile(
          title: 'That describes me',
          blurb:
              'I use CallAssist because I have difficulty hearing or speaking during traditional phone calls.',
          multi: true,
          selected: _agreed,
          accent: p.talk,
          onTap: () => setState(() => _agreed = !_agreed),
        ),
        const SizedBox(height: AppGap.xl),
        SoftCard(
          color: p.surfaceSoft,
          elevated: false,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.favorite_rounded, size: 18, color: p.brand),
              const SizedBox(width: AppGap.md),
              Expanded(
                child: Text(
                  'People who subscribe to the paid assistant help keep this side of CallAssist free.',
                  style: context.type.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// --- 9. Ready ----------------------------------------------------------------

class _ReadyStep extends StatelessWidget {
  const _ReadyStep({required this.onNext});

  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final p = context.palette;
    final assistant = app.path.hasAssistant;

    return SpaciousBody(
      padding: const EdgeInsets.fromLTRB(26, 0, 26, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Spacer(flex: 2),
          IconTile(
            icon: assistant
                ? Icons.auto_awesome_rounded
                : Icons.celebration_rounded,
            color: assistant ? p.assist : p.brand,
            size: 78,
          ),
          const SizedBox(height: AppGap.xl),
          Text(
            assistant ? 'Ready when you are' : "You're all set",
            style: context.type.displayMedium,
          ),
          const SizedBox(height: AppGap.md),
          Text(
            assistant
                ? 'Here is what your assistant will do on a call.'
                : 'Here is how your calls will work.',
            style: context.type.bodyLarge?.copyWith(color: p.inkSoft),
          ),
          const SizedBox(height: AppGap.xxl),
          RowGroup(
            children: assistant
                ? [
                    AppRow(
                      title: 'It calls in',
                      value: app.theirLanguages.isEmpty
                          ? languageName(app.readingLanguage)
                          : languageName(app.theirLanguages.first),
                      icon: Icons.record_voice_over_rounded,
                      tone: p.assist,
                    ),
                    AppRow(
                      title: 'It reports back in',
                      value: languageName(app.readingLanguage),
                      icon: Icons.summarize_rounded,
                      tone: p.talk,
                    ),
                    AppRow(
                      title: 'It asks you',
                      value: 'Before anything big',
                      icon: Icons.pan_tool_alt_rounded,
                      tone: p.sun,
                    ),
                  ]
                : [
                    AppRow(
                      title: 'You read calls in',
                      value: languageName(app.readingLanguage),
                      icon: Icons.closed_caption_rounded,
                      tone: p.talk,
                    ),
                    AppRow(
                      title: 'You reply by',
                      value: app.resolveMode(CallMode.automatic).you,
                      icon: Icons.keyboard_rounded,
                      tone: p.brand,
                    ),
                    AppRow(
                      title: 'Your voice',
                      value: app.voice.label,
                      icon: Icons.graphic_eq_rounded,
                      tone: p.assist,
                    ),
                  ],
          ),
          const Spacer(flex: 3),
          BigButton(
            label: assistant ? 'Choose your plan' : 'Start using CallAssist',
            icon: Icons.arrow_forward_rounded,
            color: assistant ? p.assist : p.brand,
            foreground: assistant ? Colors.white : p.onBrand,
            onPressed: onNext,
          ),
          const SizedBox(height: AppGap.lg),
          Text(
            assistant
                ? 'The assistant needs a subscription. Accessible calling is a '
                      'separate, free plan.'
                : 'You can change all of this in You \u2192 Communication.',
            textAlign: TextAlign.center,
            style: context.type.bodySmall,
          ),
          const Spacer(),
        ],
      ),
    );
  }
}
