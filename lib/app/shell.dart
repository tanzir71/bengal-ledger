import 'package:flutter/material.dart';
import '../widgets/parts.dart';
import 'ledger_store.dart';

/// Main 4-tab + center Add button shell with 150ms fade transition (05-design.md).
class LedgerShell extends StatefulWidget {
  final LedgerStore store;
  final List<Widget> tabViews; // [Home, Ledger, People, Reports]
  final VoidCallback onAdd;
  final int initialIndex;

  /// Lets a screen ask for a tab, as "See reports" on Home does.
  /// 0 = Home, 1 = Ledger, 2 = People, 3 = Reports.
  final ValueNotifier<int>? tab;

  const LedgerShell({
    super.key,
    required this.store,
    required this.tabViews,
    required this.onAdd,
    this.initialIndex = 0,
    this.tab,
  });

  @override
  State<LedgerShell> createState() => _LedgerShellState();
}

class _LedgerShellState extends State<LedgerShell> {
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.tab?.value ?? widget.initialIndex;
    widget.tab?.addListener(_onTabAsked);
  }

  @override
  void dispose() {
    widget.tab?.removeListener(_onTabAsked);
    super.dispose();
  }

  void _onTabAsked() {
    final asked = widget.tab!.value;
    if (asked != _index && asked >= 0 && asked < widget.tabViews.length) {
      setState(() => _index = asked);
    }
  }

  void _select(int index) {
    setState(() => _index = index);
    widget.tab?.value = index;
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final s = widget.store.strings;

    return Scaffold(
      body: AnimatedSwitcher(
        duration: reducedMotion ? Duration.zero : const Duration(milliseconds: 150),
        child: KeyedSubtree(
          key: ValueKey(_index),
          child: widget.tabViews[_index],
        ),
      ),
      bottomNavigationBar: LedgerTabBar(
        currentIndex: _index,
        onSelectTab: _select,
        onAdd: widget.onAdd,
        labels: [
          s.t('tab_home'),
          s.t('tab_ledger'),
          s.t('tab_people'),
          s.t('tab_reports'),
        ],
        addLabel: s.t('nav_add'),
      ),
    );
  }
}
