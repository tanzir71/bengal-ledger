import 'package:flutter/material.dart';
import '../app/tokens.dart';
import 'ledger_chart.dart';

/// App brand mark: black block with three square bars (05-design.md).
class BrandMark extends StatelessWidget {
  final double size;
  const BrandMark({super.key, this.size = 32});

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: p.ink,
        borderRadius: BorderRadius.circular(size * 0.2),
      ),
      padding: EdgeInsets.all(size * 0.2),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FractionallySizedBox(
            widthFactor: 1.0,
            child: Container(height: size * 0.14, color: p.onInk),
          ),
          FractionallySizedBox(
            widthFactor: 0.72,
            child: Container(height: size * 0.14, color: p.onInk),
          ),
          FractionallySizedBox(
            widthFactor: 0.45,
            child: Container(height: size * 0.14, color: p.onInk),
          ),
        ],
      ),
    );
  }
}

enum LedgerButtonKind { primary, quiet, plain }

class LedgerButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final LedgerButtonKind kind;
  final bool expand;

  const LedgerButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.kind = LedgerButtonKind.primary,
    this.expand = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final disabled = onPressed == null;
    final Color bg;
    final Color fg;
    final BorderSide? border;

    switch (kind) {
      case LedgerButtonKind.primary:
        bg = disabled ? p.barMuted : p.ink;
        fg = p.onInk;
        border = null;
        break;
      case LedgerButtonKind.quiet:
        bg = p.surface;
        fg = disabled ? p.ink3 : p.ink;
        border = BorderSide(color: p.lineStrong, width: 1);
        break;
      case LedgerButtonKind.plain:
        bg = Colors.transparent;
        fg = disabled ? p.ink3 : p.ink;
        border = null;
        break;
    }

    final child = Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LedgerTokens.radiusControl),
        side: border ?? BorderSide.none,
      ),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(LedgerTokens.radiusControl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Center(
              widthFactor: expand ? null : 1,
              heightFactor: 1,
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: LedgerTokens.strong(fg),
              ),
            ),
          ),
        ),
      ),
    );

    return expand ? SizedBox(width: double.infinity, child: child) : child;
  }
}

class LedgerChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  const LedgerChip({
    super.key,
    required this.label,
    required this.selected,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    return Material(
      color: selected ? p.ink : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LedgerTokens.radiusControl),
        side: BorderSide(
          color: selected ? p.ink : p.lineStrong,
          width: 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(LedgerTokens.radiusControl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                label,
                style: LedgerTokens.smallStrong(selected ? p.onInk : p.ink),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class LedgerSwitchRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const LedgerSwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    return InkWell(
      onTap: () => onChanged(!value),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.line)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: LedgerTokens.body(p.ink)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(subtitle!, style: LedgerTokens.small(p.ink2)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Switch(
              value: value,
              onChanged: onChanged,
              activeTrackColor: p.ink,
              activeThumbColor: p.onInk,
              inactiveTrackColor: p.sunken,
              inactiveThumbColor: p.ink2,
            ),
          ],
        ),
      ),
    );
  }
}

class SectionHead extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  const SectionHead({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Text(title, style: LedgerTokens.strong(p.ink)),
          if (actionLabel != null)
            InkWell(
              onTap: onAction,
              borderRadius: BorderRadius.circular(LedgerTokens.radiusControl),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Align(
                  alignment: Alignment.centerRight,
                  widthFactor: 1,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(actionLabel!, style: LedgerTokens.small(p.ink2)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class PageTabs extends StatelessWidget {
  final List<String> tabs;
  final int index;
  final ValueChanged<int> onChanged;

  const PageTabs({
    super.key,
    required this.tabs,
    required this.index,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.line)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (int i = 0; i < tabs.length; i++)
              InkWell(
                onTap: () => onChanged(i),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: i == index ? p.ink : Colors.transparent,
                          width: 2,
                        ),
                      ),
                    ),
                    child: Text(
                      tabs[i],
                      style: i == index
                          ? LedgerTokens.strong(p.ink)
                          : LedgerTokens.body(p.ink3),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class RangeSelector extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  const RangeSelector({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (int i = 0; i < labels.length; i++)
          Material(
            color: i == index ? p.sunken : Colors.transparent,
            borderRadius: BorderRadius.circular(LedgerTokens.radiusControl),
            child: InkWell(
              onTap: () => onChanged(i),
              borderRadius: BorderRadius.circular(LedgerTokens.radiusControl),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Text(
                      labels[i],
                      style: i == index
                          ? LedgerTokens.smallStrong(p.ink)
                          : LedgerTokens.small(p.ink3),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

enum EntryRowType { outFlow, inFlow, moved, ask }

class EntryRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final String amountText;
  final String? balanceAfterText;
  final EntryRowType type;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const EntryRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.amountText,
    this.balanceAfterText,
    this.type = EntryRowType.outFlow,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final isLargeText = MediaQuery.textScalerOf(context).scale(14) >= 22;

    final TextStyle amountStyle;
    switch (type) {
      case EntryRowType.inFlow:
        amountStyle = LedgerTokens.strong(p.inColor);
        break;
      case EntryRowType.moved:
        amountStyle = LedgerTokens.body(p.ink3);
        break;
      case EntryRowType.ask:
        amountStyle = LedgerTokens.strong(p.alert);
        break;
      case EntryRowType.outFlow:
        amountStyle = LedgerTokens.strong(p.ink);
        break;
    }

    final titleWidget = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: type == EntryRowType.ask
              ? LedgerTokens.strong(p.alert)
              : LedgerTokens.strong(p.ink),
        ),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(subtitle, style: LedgerTokens.small(p.ink2)),
        ],
      ],
    );

    final amountWidget = Column(
      crossAxisAlignment:
          isLargeText ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      children: [
        Text(amountText, style: amountStyle),
        if (balanceAfterText != null && balanceAfterText!.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(balanceAfterText!, style: LedgerTokens.label(p.ink3)),
        ],
      ],
    );

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.line)),
        ),
        child: isLargeText
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  titleWidget,
                  const SizedBox(height: 4),
                  amountWidget,
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: titleWidget),
                  const SizedBox(width: 12),
                  amountWidget,
                ],
              ),
      ),
    );
  }
}

class AccountRow extends StatelessWidget {
  final String name;
  final String statusLine;
  final bool isAlert;
  final String balanceText;
  final String? changeText;
  final List<double>? sparklineValues;
  final bool quieter;
  final String? semanticsLabel;
  final VoidCallback? onTap;
  final VoidCallback? onAlertTap;

  const AccountRow({
    super.key,
    required this.name,
    required this.statusLine,
    this.isAlert = false,
    required this.balanceText,
    this.changeText,
    this.sparklineValues,
    this.quieter = false,
    this.semanticsLabel,
    this.onTap,
    this.onAlertTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final isLargeText = MediaQuery.textScalerOf(context).scale(14) >= 22;

    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          style: quieter ? LedgerTokens.body(p.ink2) : LedgerTokens.strong(p.ink),
        ),
        const SizedBox(height: 2),
        GestureDetector(
          onTap: isAlert ? (onAlertTap ?? onTap) : null,
          child: Text(
            statusLine,
            style: LedgerTokens.small(isAlert ? p.alert : p.ink2),
          ),
        ),
      ],
    );

    final right = Column(
      crossAxisAlignment:
          isLargeText ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      children: [
        Text(
          balanceText,
          style: quieter ? LedgerTokens.body(p.ink3) : LedgerTokens.strong(p.ink),
        ),
        if (changeText != null && changeText!.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            changeText!,
            style: LedgerTokens.small(
              changeText!.startsWith('+') ? p.inColor : p.ink3,
            ),
          ),
        ],
      ],
    );

    return Semantics(
      label: semanticsLabel ?? '$name, $balanceText, $statusLine',
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: p.line)),
          ),
          child: isLargeText
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    left,
                    const SizedBox(height: 4),
                    right,
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: left),
                    if (!quieter &&
                        sparklineValues != null &&
                        sparklineValues!.length >= 2) ...[
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 72,
                        height: 24,
                        child: LedgerChart.sparkline(values: sparklineValues!),
                      ),
                    ],
                    const SizedBox(width: 12),
                    right,
                  ],
                ),
        ),
      ),
    );
  }
}

enum LedgerTableRowKind { head, line, sub, total }

class LedgerTableRow extends StatelessWidget {
  final String label;
  final String primaryValue;
  final String? compareValue;
  final LedgerTableRowKind kind;
  final VoidCallback? onTap;

  const LedgerTableRow({
    super.key,
    required this.label,
    required this.primaryValue,
    this.compareValue,
    this.kind = LedgerTableRowKind.line,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final isLargeText = MediaQuery.textScalerOf(context).scale(14) >= 22;

    final double minH;
    final TextStyle labelStyle;
    final TextStyle valStyle;
    double leftPad = 0;

    switch (kind) {
      case LedgerTableRowKind.head:
        minH = 28;
        labelStyle = LedgerTokens.label(p.ink3);
        valStyle = LedgerTokens.label(p.ink3);
        break;
      case LedgerTableRowKind.line:
        minH = 36;
        labelStyle = LedgerTokens.body(p.ink);
        valStyle = LedgerTokens.strong(p.ink);
        break;
      case LedgerTableRowKind.sub:
        minH = 30;
        leftPad = 12;
        labelStyle = LedgerTokens.small(p.ink2);
        valStyle = LedgerTokens.small(p.ink2);
        break;
      case LedgerTableRowKind.total:
        minH = 40;
        labelStyle = LedgerTokens.strong(p.ink);
        valStyle = LedgerTokens.strong(p.ink);
        break;
    }

    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: onTap != null ? 48 : minH),
        padding: EdgeInsets.only(left: leftPad, top: 6, bottom: 6),
        decoration: BoxDecoration(
          border: Border(
            top: kind == LedgerTableRowKind.total
                ? BorderSide(color: p.ink, width: 1.5)
                : BorderSide.none,
            bottom: kind == LedgerTableRowKind.line || kind == LedgerTableRowKind.head
                ? BorderSide(color: p.line)
                : BorderSide.none,
          ),
        ),
        child: isLargeText
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: labelStyle),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 12,
                    children: [
                      Text(primaryValue, style: valStyle),
                      if (compareValue != null)
                        Text(compareValue!, style: LedgerTokens.small(p.ink3)),
                    ],
                  ),
                ],
              )
            : Row(
                children: [
                  Expanded(child: Text(label, style: labelStyle)),
                  SizedBox(
                    width: 100,
                    child: Text(
                      primaryValue,
                      textAlign: TextAlign.right,
                      style: valStyle,
                    ),
                  ),
                  if (compareValue != null)
                    SizedBox(
                      width: 96,
                      child: Text(
                        compareValue!,
                        textAlign: TextAlign.right,
                        style: LedgerTokens.small(p.ink3),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

class DayGroup extends StatelessWidget {
  final String dayNumber;
  final String weekday;
  final List<Widget> children;

  const DayGroup({
    super.key,
    required this.dayNumber,
    required this.weekday,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final isLargeText = MediaQuery.textScalerOf(context).scale(14) >= 22;

    if (isLargeText) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(dayNumber, style: LedgerTokens.title(p.ink)),
                const SizedBox(width: 8),
                Text(weekday, style: LedgerTokens.label(p.ink3)),
              ],
            ),
            ...children,
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 44,
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(dayNumber, style: LedgerTokens.title(p.ink)),
                  Text(weekday, style: LedgerTokens.label(p.ink3)),
                ],
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ],
      ),
    );
  }
}

class SizeBarRow extends StatelessWidget {
  final String label;
  final double fraction; // 0.0..1.0
  final String amountText;
  final String? changeText;
  final Color? barColor;
  final double barHeight;
  final VoidCallback? onTap;

  const SizeBarRow({
    super.key,
    required this.label,
    required this.fraction,
    required this.amountText,
    this.changeText,
    this.barColor,
    this.barHeight = 10,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    final isLargeText = MediaQuery.textScalerOf(context).scale(14) >= 22;
    final clamped = fraction.clamp(0.0, 1.0);
    final fillColor = barColor ?? p.ink;

    final bar = LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite ? constraints.maxWidth : 120.0;
        final w = clamped <= 0 ? 2.0 : (maxW * clamped).clamp(2.0, maxW);
        return Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: w,
            height: barHeight,
            color: fillColor,
          ),
        );
      },
    );

    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: isLargeText
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: LedgerTokens.body(p.ink)),
                  const SizedBox(height: 4),
                  bar,
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    children: [
                      Text(amountText, style: LedgerTokens.strong(p.ink)),
                      if (changeText != null)
                        Text(changeText!, style: LedgerTokens.small(p.ink3)),
                    ],
                  ),
                ],
              )
            : Row(
                children: [
                  SizedBox(
                    width: 96,
                    child: Text(
                      label,
                      style: LedgerTokens.body(p.ink),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: bar),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(amountText, style: LedgerTokens.strong(p.ink)),
                      if (changeText != null)
                        Text(changeText!, style: LedgerTokens.label(p.ink3)),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

class MessagePanel extends StatelessWidget {
  final String sender;
  final String timeText;
  final String body;
  final List<String> highlightTerms;

  const MessagePanel({
    super.key,
    required this.sender,
    required this.timeText,
    required this.body,
    this.highlightTerms = const [],
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border.all(color: p.line),
        borderRadius: BorderRadius.circular(LedgerTokens.radiusPanel),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 2,
            children: [
              Text(sender, style: LedgerTokens.smallStrong(p.ink)),
              Text(timeText, style: LedgerTokens.label(p.ink3)),
            ],
          ),
          const SizedBox(height: 8),
          Text.rich(
            _buildHighlightedText(body, highlightTerms, p),
          ),
        ],
      ),
    );
  }

  TextSpan _buildHighlightedText(
    String text,
    List<String> terms,
    LedgerPalette p,
  ) {
    if (terms.isEmpty) {
      return TextSpan(text: text, style: LedgerTokens.body(p.ink2));
    }
    final valid = terms.where((t) => t.trim().isNotEmpty).toList();
    if (valid.isEmpty) {
      return TextSpan(text: text, style: LedgerTokens.body(p.ink2));
    }
    final pattern = RegExp(valid.map(RegExp.escape).join('|'));
    final spans = <TextSpan>[];
    int cursor = 0;
    for (final m in pattern.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(TextSpan(
          text: text.substring(cursor, m.start),
          style: LedgerTokens.body(p.ink2),
        ));
      }
      spans.add(TextSpan(
        text: text.substring(m.start, m.end),
        style: LedgerTokens.messageHighlight(p.ink),
      ));
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(
        text: text.substring(cursor),
        style: LedgerTokens.body(p.ink2),
      ));
    }
    return TextSpan(children: spans);
  }
}

/// Renders a large figure with whole part in `ink` and decimal part in `ink3`.
class SplitMoneyText extends StatelessWidget {
  final String prefix;
  final String whole;
  final String decimal;
  final TextStyle style;

  const SplitMoneyText({
    super.key,
    required this.prefix,
    required this.whole,
    required this.decimal,
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$prefix$whole', style: style),
          if (decimal.isNotEmpty)
            TextSpan(text: decimal, style: style.copyWith(color: p.ink3)),
        ],
      ),
    );
  }
}

/// 5-slot tab bar: Home, Ledger, square black Add button (36x36 r8), People, Reports.
class LedgerTabBar extends StatelessWidget {
  final int currentIndex; // 0=Home, 1=Ledger, 2=People, 3=Reports
  final ValueChanged<int> onSelectTab;
  final VoidCallback onAdd;
  final List<String> labels; // [Home, Ledger, People, Reports]

  const LedgerTabBar({
    super.key,
    required this.currentIndex,
    required this.onSelectTab,
    required this.onAdd,
    required this.labels,
  });

  @override
  Widget build(BuildContext context) {
    final p = LedgerPalette.of(context);
    return Container(
      decoration: BoxDecoration(
        color: p.canvas,
        border: Border(top: BorderSide(color: p.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: Row(
            children: [
              _tabItem(context, 0, Icons.home_outlined, Icons.home, labels[0]),
              _tabItem(context, 1, Icons.receipt_long_outlined, Icons.receipt_long, labels[1]),
              Expanded(
                child: Semantics(
                  button: true,
                  label: 'Add an entry',
                  child: InkWell(
                    onTap: onAdd,
                    child: Center(
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: p.ink,
                          borderRadius: BorderRadius.circular(LedgerTokens.radiusAddButton),
                        ),
                        child: Icon(Icons.add, color: p.onInk, size: 22),
                      ),
                    ),
                  ),
                ),
              ),
              _tabItem(context, 2, Icons.people_outline, Icons.people, labels[2]),
              _tabItem(context, 3, Icons.bar_chart_outlined, Icons.bar_chart, labels[3]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabItem(
    BuildContext context,
    int tabIdx,
    IconData icon,
    IconData activeIcon,
    String label,
  ) {
    final p = LedgerPalette.of(context);
    final active = currentIndex == tabIdx;
    final color = active ? p.ink : p.ink3;
    return Expanded(
      child: InkWell(
        onTap: () => onSelectTab(tabIdx),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(active ? activeIcon : icon, size: 22, color: color),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: LedgerTokens.label(color),
            ),
          ],
        ),
      ),
    );
  }
}
