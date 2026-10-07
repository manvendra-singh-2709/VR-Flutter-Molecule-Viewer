import 'dart:ui' show PathMetric;

import 'package:flutter/gestures.dart' show PointerEnterEvent, PointerExitEvent;
import 'package:flutter/material.dart';

import '../theme.dart';
import '../models/bond.dart';
import '../models/structure.dart';

typedef HoverWidgetBuilder = Widget Function(BuildContext context, bool isHovered);

/// Rebuilds [builder] with the hover state (CSS :hover). The Quest
/// controller ray produces hover events in 2D apps, so these work in-headset.
class HoverBuilder extends StatefulWidget {
  const HoverBuilder({super.key, required this.builder, this.onTap, this.cursor});

  final HoverWidgetBuilder builder;
  final VoidCallback? onTap;
  final MouseCursor? cursor;

  @override
  State<HoverBuilder> createState() => _HoverBuilderState();
}

class _HoverBuilderState extends State<HoverBuilder> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final MouseCursor defaultCursor = widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer;
    return MouseRegion(
      cursor: widget.cursor ?? defaultCursor,
      onEnter: (PointerEnterEvent _) => setState(() => _isHovered = true),
      onExit: (PointerExitEvent _) => setState(() => _isHovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: widget.builder(context, _isHovered),
      ),
    );
  }
}

/// CSS `transition: ... 0.2s`.
const Duration hoverTransitionDuration = Duration(milliseconds: 200);

/// `.back-btn` from upload/browse/structure/view.css.
class HeaderBackButton extends StatelessWidget {
  const HeaderBackButton({
    super.key,
    required this.onTap,
    this.hoverBackgroundColor,
    this.verticalPadding = 8,
  });

  final VoidCallback onTap;
  final Color? hoverBackgroundColor;
  final double verticalPadding;

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      onTap: onTap,
      builder: (BuildContext context, bool isHovered) => AnimatedContainer(
        duration: hoverTransitionDuration,
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: verticalPadding),
        decoration: BoxDecoration(
          color: isHovered && hoverBackgroundColor != null
              ? hoverBackgroundColor
              : AppColors.buttonBackground,
          border: Border.all(color: isHovered ? AppColors.accent : AppColors.border),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text('← Back', style: geistText(13, isHovered ? AppColors.text : AppColors.mutedText)),
      ),
    );
  }
}

/// `.top-chrome` header bar.
class TopChrome extends StatelessWidget {
  const TopChrome({
    super.key,
    required this.child,
    this.height = 76,
    this.backgroundColor = AppColors.headerBackground,
    this.padding = const EdgeInsets.symmetric(horizontal: 32),
  });

  final Widget child;
  final double height;
  final Color backgroundColor;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor,
        border: const Border(bottom: BorderSide(color: AppColors.border)),
      ),
      alignment: Alignment.centerLeft,
      child: child,
    );
  }
}

/// `.header-title` with `.header-main` and `.header-sub`.
class HeaderTitle extends StatelessWidget {
  const HeaderTitle(
    this.title,
    this.subtitle, {
    super.key,
    this.isCentered = false,
    this.titleFontSize = 15,
    this.subtitleSpacing = 2,
    this.subtitleColor = AppColors.dimText,
  });

  final String title;
  final String subtitle;
  final bool isCentered;
  final double titleFontSize;
  final double subtitleSpacing;
  final Color subtitleColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: isCentered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: outfitText(titleFontSize, 600, AppColors.text)),
        SizedBox(height: subtitleSpacing),
        Text(subtitle, style: geistText(11, subtitleColor)),
      ],
    );
  }
}

/// `.view-footer`.
class Footer extends StatelessWidget {
  const Footer({
    super.key,
    this.rightText,
    this.height = 42,
    this.horizontalPadding = 32,
    this.fontSize = 9,
    this.textColor = AppColors.dimText,
    this.backgroundColor,
  });

  final String? rightText;
  final double height;
  final double horizontalPadding;
  final double fontSize;
  final Color textColor;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final TextStyle footerStyle = geistText(fontSize, textColor);
    return Container(
      height: height,
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      decoration: BoxDecoration(
        color: backgroundColor,
        border: const Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: <Widget>[
          Text('All permissions governed under local cryptographic key.', style: footerStyle),
          const Spacer(),
          if (rightText != null) Text(rightText!, style: footerStyle),
        ],
      ),
    );
  }
}

/// A `.folder-panel` / `.structure-panel` card with its `.panel-header`.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
    this.headerHorizontalPadding = 18,
  });

  final String title;
  final String subtitle;
  final Widget child;
  final double headerHorizontalPadding;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.panel,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            height: 68,
            padding: EdgeInsets.symmetric(horizontal: headerHorizontalPadding),
            decoration: const BoxDecoration(
              color: AppColors.panelHeader,
              border: Border(bottom: BorderSide(color: AppColors.border)),
            ),
            alignment: Alignment.centerLeft,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: outfitText(14, 600, AppColors.text), overflow: TextOverflow.ellipsis),
                const SizedBox(height: 3),
                Text(subtitle, style: geistText(10, AppColors.dimText), overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// `.empty-state` with optional `.empty-icon` and `.empty-sub`.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, this.icon, required this.title, this.subtitle});

  final String? icon;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Text(icon!, style: TextStyle(fontSize: 25, color: AppColors.accent.withValues(alpha: 0.7))),
              const SizedBox(height: 12),
            ],
            Text(title, style: outfitText(12, 600, AppColors.text)),
            if (subtitle != null) ...<Widget>[
              const SizedBox(height: 5),
              Text(subtitle!, style: geistText(10, AppColors.dimText), textAlign: TextAlign.center),
            ],
          ],
        ),
      ),
    );
  }
}

/// `.loading` / `.error-state` centred message.
class MessageState extends StatelessWidget {
  const MessageState(this.message, {super.key, this.isError = false});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: geistText(isError ? 11 : 10, isError ? AppColors.error : AppColors.dimText),
        ),
      ),
    );
  }
}

/// Dimensions that differ between browse.css and structure.css.
class StructureDetailsLayout {
  const StructureDetailsLayout({
    required this.summaryColumnCount,
    required this.summarySpacing,
    required this.summaryPadding,
    required this.summaryCornerRadius,
    required this.summaryValueFontSize,
    required this.summaryLabelSpacing,
    required this.summaryBottomMargin,
    required this.sectionTitleBottomMargin,
    required this.atomRowHeight,
    required this.atomRowHorizontalPadding,
    required this.indexColumnWidth,
    required this.speciesColumnWidth,
    required this.tableCornerRadius,
    required this.atomSectionBottomMargin,
    required this.bondChipPadding,
    required this.bondChipSpacing,
    required this.bondChipCornerRadius,
    required this.hasHoverEffects,
  });

  final int summaryColumnCount;
  final double summarySpacing;
  final double summaryPadding;
  final double summaryCornerRadius;
  final double summaryValueFontSize;
  final double summaryLabelSpacing;
  final double summaryBottomMargin;
  final double sectionTitleBottomMargin;
  final double atomRowHeight;
  final double atomRowHorizontalPadding;
  final double indexColumnWidth;
  final double speciesColumnWidth;
  final double tableCornerRadius;
  final double atomSectionBottomMargin;
  final EdgeInsets bondChipPadding;
  final double bondChipSpacing;
  final double bondChipCornerRadius;

  /// structure.css adds row and bond-chip hover styles; browse.css does not.
  final bool hasHoverEffects;

  /// browse.css (third column of the Browse screen).
  static const StructureDetailsLayout browse = StructureDetailsLayout(
    summaryColumnCount: 2,
    summarySpacing: 8,
    summaryPadding: 12,
    summaryCornerRadius: 7,
    summaryValueFontSize: 12,
    summaryLabelSpacing: 5,
    summaryBottomMargin: 24,
    sectionTitleBottomMargin: 8,
    atomRowHeight: 32,
    atomRowHorizontalPadding: 10,
    indexColumnWidth: 55,
    speciesColumnWidth: 70,
    tableCornerRadius: 7,
    atomSectionBottomMargin: 24,
    bondChipPadding: EdgeInsets.symmetric(horizontal: 9, vertical: 6),
    bondChipSpacing: 6,
    bondChipCornerRadius: 5,
    hasHoverEffects: false,
  );

  /// structure.css (Structure Information page).
  static const StructureDetailsLayout page = StructureDetailsLayout(
    summaryColumnCount: 4,
    summarySpacing: 10,
    summaryPadding: 14,
    summaryCornerRadius: 8,
    summaryValueFontSize: 13,
    summaryLabelSpacing: 6,
    summaryBottomMargin: 26,
    sectionTitleBottomMargin: 9,
    atomRowHeight: 36,
    atomRowHorizontalPadding: 14,
    indexColumnWidth: 80,
    speciesColumnWidth: 100,
    tableCornerRadius: 8,
    atomSectionBottomMargin: 28,
    bondChipPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    bondChipSpacing: 7,
    bondChipCornerRadius: 6,
    hasHoverEffects: true,
  );
}

/// The summary grid + ATOMIC INFORMATION table + BONDS list rendered by
/// browse.js and structure.js.
class StructureDetails extends StatelessWidget {
  const StructureDetails(this.structure, {super.key, required this.layout, this.padding = 18});

  final Structure structure;
  final StructureDetailsLayout layout;
  final double padding;

  @override
  Widget build(BuildContext context) {
    final List<(String, String, bool)> summaryLabelValueIsAccent = <(String, String, bool)>[
      ('FILE', structure.name, false),
      ('FORMAT', structure.format.isEmpty ? 'Unknown' : structure.format, true),
      ('ATOMS', '${structure.atomCount}', false),
      ('BONDS', '${structure.bonds.length}', false),
    ];
    return SingleChildScrollView(
      padding: EdgeInsets.all(padding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final double summaryCardWidth =
                  (constraints.maxWidth - layout.summarySpacing * (layout.summaryColumnCount - 1)) /
                  layout.summaryColumnCount;
              return Wrap(
                spacing: layout.summarySpacing,
                runSpacing: layout.summarySpacing,
                children: <Widget>[
                  for (final (String label, String value, bool isAccent) in summaryLabelValueIsAccent)
                    _summaryCard(summaryCardWidth, label, value, isAccent),
                ],
              );
            },
          ),
          SizedBox(height: layout.summaryBottomMargin),
          _sectionTitle('ATOMIC INFORMATION'),
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.border),
              borderRadius: BorderRadius.circular(layout.tableCornerRadius),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: <Widget>[
                _atomRow(<String>['INDEX', 'SPECIES', 'X', 'Y', 'Z'], isHeader: true),
                for (int rowIndex = 0; rowIndex < structure.atoms.length; rowIndex++)
                  _atomRow(<String>[
                    '${structure.atoms[rowIndex].index}',
                    structure.atoms[rowIndex].species,
                    structure.atoms[rowIndex].x.toStringAsFixed(5),
                    structure.atoms[rowIndex].y.toStringAsFixed(5),
                    structure.atoms[rowIndex].z.toStringAsFixed(5),
                  ], isLastRow: rowIndex == structure.atoms.length - 1),
              ],
            ),
          ),
          SizedBox(height: layout.atomSectionBottomMargin),
          _sectionTitle('BONDS'),
          Wrap(
            spacing: layout.bondChipSpacing,
            runSpacing: layout.bondChipSpacing,
            children: structure.bonds.isEmpty
                ? <Widget>[Text('No bonds detected', style: geistText(10, AppColors.dimText))]
                : <Widget>[for (final Bond bond in structure.bonds) _bondChip(bond)],
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _summaryCard(double width, String label, String value, bool isAccent) {
    return Container(
      width: width,
      padding: EdgeInsets.all(layout.summaryPadding),
      decoration: BoxDecoration(
        color: AppColors.cellBackground,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(layout.summaryCornerRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(label, style: geistText(8, AppColors.dimText, letterSpacing: 1)),
          SizedBox(height: layout.summaryLabelSpacing),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: outfitText(layout.summaryValueFontSize, 600, isAccent ? AppColors.accent : AppColors.text),
          ),
        ],
      ),
    );
  }

  Widget _bondChip(Bond bond) {
    return HoverBuilder(
      builder: (BuildContext context, bool isHovered) {
        final bool showHover = isHovered && layout.hasHoverEffects;
        return Container(
          padding: layout.bondChipPadding,
          decoration: BoxDecoration(
            color: AppColors.cellBackground,
            border: Border.all(color: showHover ? const Color(0xFF1E5060) : AppColors.border),
            borderRadius: BorderRadius.circular(layout.bondChipCornerRadius),
          ),
          child: Text(
            '${bond.atom1} — ${bond.atom2}',
            style: monoText(9, showHover ? AppColors.lightText : AppColors.mutedText),
          ),
        );
      },
    );
  }

  Widget _sectionTitle(String title) => Padding(
    padding: EdgeInsets.only(bottom: layout.sectionTitleBottomMargin),
    child: Text(title, style: geistText(9, AppColors.dimText, letterSpacing: 1)),
  );

  Widget _atomRow(List<String> cellTexts, {bool isHeader = false, bool isLastRow = false}) {
    Widget tableCell(int columnIndex, double? fixedWidth) {
      final TextStyle cellStyle = isHeader
          ? monoText(8, AppColors.dimText)
          : columnIndex == 1
          ? monoText(10, AppColors.accent, weight: 600)
          : monoText(10, AppColors.text);
      final Text cellText = Text(
        cellTexts[columnIndex],
        style: cellStyle,
        overflow: TextOverflow.clip,
        maxLines: 1,
      );
      return fixedWidth == null ? Expanded(child: cellText) : SizedBox(width: fixedWidth, child: cellText);
    }

    return HoverBuilder(
      builder: (BuildContext context, bool isHovered) => Container(
        height: layout.atomRowHeight,
        padding: EdgeInsets.symmetric(horizontal: layout.atomRowHorizontalPadding),
        decoration: BoxDecoration(
          color: isHeader
              ? AppColors.cellBackground
              : isHovered && layout.hasHoverEffects
              ? AppColors.accent.withValues(alpha: 0.025)
              : null,
          border: isLastRow ? null : const Border(bottom: BorderSide(color: AppColors.rowBorder)),
        ),
        child: Row(
          children: <Widget>[
            tableCell(0, layout.indexColumnWidth),
            tableCell(1, layout.speciesColumnWidth),
            tableCell(2, null),
            tableCell(3, null),
            tableCell(4, null),
          ],
        ),
      ),
    );
  }
}

/// CSS `border: 1px dashed <color>` with rounded corners, optionally filled.
class DashedBorderPainter extends CustomPainter {
  const DashedBorderPainter({required this.borderColor, required this.cornerRadius, this.fillColor});

  final Color borderColor;
  final double cornerRadius;
  final Color? fillColor;

  static const double _dashLength = 3;
  static const double _dashPeriod = 6;

  @override
  void paint(Canvas canvas, Size size) {
    final RRect outline = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(cornerRadius));
    if (fillColor != null) canvas.drawRRect(outline, Paint()..color = fillColor!);
    final Path borderPath = Path()..addRRect(outline.deflate(0.5));
    final Paint dashPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final PathMetric pathSegment in borderPath.computeMetrics()) {
      for (double dashStart = 0; dashStart < pathSegment.length; dashStart += _dashPeriod) {
        canvas.drawPath(pathSegment.extractPath(dashStart, dashStart + _dashLength), dashPaint);
      }
    }
  }

  @override
  bool shouldRepaint(DashedBorderPainter oldDelegate) =>
      oldDelegate.borderColor != borderColor ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.cornerRadius != cornerRadius;
}
