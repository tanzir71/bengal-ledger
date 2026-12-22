import 'package:flutter/material.dart';
import '../widgets/parts.dart';
import 'ledger_store.dart';

/// Main 4-tab + center Add button shell with 150ms fade transition (05-design.md).
class LedgerShell extends StatefulWidget {
  final LedgerStore store;
  final List<Widget> tabViews; // [Home, Ledger, People, Reports]
  final VoidCallback onAdd;
  final int initialIndex;

  const LedgerShell({
    super.key,
    required this.store,
    required this.tabViews,
    required this.onAdd,
    this.initialIndex = 0,
  });

  @override
  State<LedgerShell> createState() => _LedgerShellState();
}

class _LedgerShellState extends State<LedgerShell> {
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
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
        onSelectTab: (i) => setState(() => _index = i),
        onAdd: widget.onAdd,
        labels: [
          s.t('tab_home'),
          s.t('tab_ledger'),
          s.t('tab_people'),
          s.t('tab_reports'),
        ],
      ),
    );
  }
}
