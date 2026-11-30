import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'assistant/assistant_tab.dart';
import 'calls/calls_tab.dart';
import 'home/home_tab.dart';
import 'you/paywall_screen.dart';
import 'you/you_tab.dart';

/// The tabs the app knows about. Which of them are actually shown depends on
/// the account: an Access user never sees [AppTab.assistant].
enum AppTab { home, assistant, calls, you }

/// Lets any descendant move between tabs by name rather than by index, so the
/// two navigation layouts cannot drift apart.
class ShellController extends InheritedWidget {
  const ShellController({super.key, required this.goTo, required super.child});

  final void Function(AppTab tab) goTo;

  static ShellController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellController>();

  @override
  bool updateShouldNotify(ShellController oldWidget) => false;
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  AppTab _current = AppTab.home;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (AppScope.read(context).consumePaywallPending()) {
        Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const PaywallScreen()));
      }
    });
  }

  List<AppTab> get _tabs => context.app.path.hasAssistant
      ? const [AppTab.home, AppTab.assistant, AppTab.calls, AppTab.you]
      : const [AppTab.home, AppTab.calls, AppTab.you];

  void _go(AppTab tab) {
    if (tab == _current || !_tabs.contains(tab)) return;
    if (context.app.haptics) HapticFeedback.selectionClick();
    setState(() => _current = tab);
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs;
    // Guard against a tab disappearing underneath the selection.
    final selected = tabs.indexOf(_current);
    final index = selected < 0 ? 0 : selected;

    return ShellController(
      goTo: _go,
      child: Scaffold(
        extendBody: true,
        body: IndexedStack(
          index: index,
          children: [for (final tab in tabs) _viewFor(tab)],
        ),
        bottomNavigationBar: _NavBar(
          tabs: tabs,
          current: tabs[index],
          onTap: _go,
        ),
      ),
    );
  }

  Widget _viewFor(AppTab tab) => switch (tab) {
    AppTab.home => const HomeTab(),
    AppTab.assistant => const AssistantTab(),
    AppTab.calls => const CallsTab(),
    AppTab.you => const YouTab(),
  };
}

extension on AppTab {
  String get label => switch (this) {
    AppTab.home => 'Home',
    AppTab.assistant => 'Assistant',
    AppTab.calls => 'Calls',
    AppTab.you => 'You',
  };

  IconData get icon => switch (this) {
    AppTab.home => Icons.home_outlined,
    AppTab.assistant => Icons.auto_awesome_outlined,
    AppTab.calls => Icons.forum_outlined,
    AppTab.you => Icons.person_outline_rounded,
  };

  IconData get activeIcon => switch (this) {
    AppTab.home => Icons.home_rounded,
    AppTab.assistant => Icons.auto_awesome_rounded,
    AppTab.calls => Icons.forum_rounded,
    AppTab.you => Icons.person_rounded,
  };
}

class _NavBar extends StatelessWidget {
  const _NavBar({
    required this.tabs,
    required this.current,
    required this.onTap,
  });

  final List<AppTab> tabs;
  final AppTab current;
  final ValueChanged<AppTab> onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: EdgeInsets.only(
        left: 14,
        right: 14,
        top: 10,
        bottom: MediaQuery.of(context).padding.bottom + 10,
      ),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(top: BorderSide(color: p.outline)),
      ),
      child: Row(
        children: [
          for (final tab in tabs)
            Expanded(
              child: _NavItem(
                tab: tab,
                selected: tab == current,
                tone: tab == AppTab.assistant ? p.assist : p.brand,
                onTap: () => onTap(tab),
              ),
            ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.tab,
    required this.selected,
    required this.tone,
    required this.onTap,
  });

  final AppTab tab;
  final bool selected;
  final Color tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.chip),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: AppMotion.quick,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 5),
              decoration: BoxDecoration(
                color: selected
                    ? tone.withValues(alpha: context.isDark ? 0.22 : 0.12)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadius.chip),
              ),
              child: Icon(
                selected ? tab.activeIcon : tab.icon,
                size: 24,
                color: selected ? tone : p.inkSoft,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              tab.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.type.labelSmall?.copyWith(
                color: selected ? tone : p.inkSoft,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
