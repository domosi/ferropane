import 'package:flutter/widgets.dart';
import '../../core/models.dart';
import '../../core/theme_palette.dart';

/// Compact `[0 | L1 | L2 | L3]` depth selector rendered in each pane's Path Bar.
class TreeDepthSelector extends StatelessWidget {
  final int currentDepth;
  final bool treeTruncated;
  final TcThemePalette palette;
  final ValueChanged<int> onSelectDepth;

  const TreeDepthSelector({
    super.key,
    required this.currentDepth,
    required this.treeTruncated,
    required this.palette,
    required this.onSelectDepth,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1.5),
      decoration: BoxDecoration(
        color: palette.paneBgOdd,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: currentDepth > 0
              ? palette.resolveDepthColor(currentDepth).withValues(alpha: 0.65)
              : palette.dividerColor,
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 3, right: 4),
            child: Text(
              treeTruncated ? '🌲!' : '🌲',
              style: TextStyle(
                fontSize: 10,
                color: treeTruncated
                    ? palette.archiveText
                    : (currentDepth > 0
                          ? palette.primaryAccent
                          : palette.mutedText),
              ),
            ),
          ),
          for (final d in const [0, 1, 2, 3])
            _buildDepthChip(d, currentDepth == d),
        ],
      ),
    );
  }

  Widget _buildDepthChip(int depth, bool active) {
    final isZero = depth == 0;
    final fillCol = !active
        ? const Color(0x00000000)
        : (isZero ? palette.headerBg : palette.resolveDepthColor(depth));
    final fgCol = !active
        ? palette.mutedText
        : (isZero ? palette.fileImportantText : palette.cursorActiveText);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onSelectDepth(depth),
      child: Container(
        margin: const EdgeInsets.only(left: 1.5),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
        decoration: BoxDecoration(
          color: fillCol,
          borderRadius: BorderRadius.circular(3.5),
        ),
        child: Text(
          isZero ? '0' : 'L$depth',
          style: TextStyle(
            color: fgCol,
            fontSize: 9.5,
            fontFamily: 'Menlo',
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

/// Visual Volume Free Space Gauge + label for the pane Path Bar.
class VolumeSpaceIndicator extends StatelessWidget {
  final int freeBytes;
  final int totalBytes;
  final TcThemePalette palette;

  const VolumeSpaceIndicator({
    super.key,
    required this.freeBytes,
    required this.totalBytes,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    final usedFraction = totalBytes > 0
        ? ((totalBytes - freeBytes) / totalBytes).clamp(0.05, 1.0)
        : 0.35;
    final barColor = usedFraction > 0.90
        ? palette.dangerColor
        : usedFraction > 0.75
        ? palette.archiveText
        : palette.execText;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 38,
          height: 6,
          decoration: BoxDecoration(
            color: palette.paneBgEven,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: palette.dividerColor, width: 0.8),
          ),
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: usedFraction,
            child: Container(
              decoration: BoxDecoration(
                color: barColor,
                borderRadius: BorderRadius.circular(2.5),
              ),
            ),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          '${formatBytes(freeBytes)} free',
          style: TextStyle(
            color: palette.codeText,
            fontSize: 10.5,
            fontFamily: 'Menlo',
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// Indented tree guide lines (`│`, `├─`, `└─`) and interactive folder expand/collapse toggle (`▾`/`▸`).
class TreeRowHierarchyPrefix extends StatelessWidget {
  final DirEntryModel entry;
  final int paneMaxDepth;
  final TcThemePalette palette;
  final VoidCallback onToggleExpand;

  const TreeRowHierarchyPrefix({
    super.key,
    required this.entry,
    required this.paneMaxDepth,
    required this.palette,
    required this.onToggleExpand,
  });

  @override
  Widget build(BuildContext context) {
    if (entry.isParent) return const SizedBox.shrink();

    final showChevronsCol =
        paneMaxDepth > 0 || entry.depth > 0 || entry.isExpanded;
    final canToggleDir = entry.isDir && !entry.isAppBundle && entry.hasChildren;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (entry.depth > 0) ...[
          for (int g = 0; g < entry.treeGuides.length; g++)
            SizedBox(
              width: 14,
              child: Text(
                entry.treeGuides[g] ? '│' : ' ',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: palette
                      .resolveDepthColor(g + 1)
                      .withValues(alpha: 0.55),
                  fontSize: 11.5,
                  fontFamily: 'Menlo',
                ),
              ),
            ),
          SizedBox(
            width: 18,
            child: Text(
              entry.isLastSibling ? '└─' : '├─',
              style: TextStyle(
                color: palette
                    .resolveDepthColor(entry.depth)
                    .withValues(alpha: 0.8),
                fontSize: 11,
                fontFamily: 'Menlo',
              ),
            ),
          ),
        ],
        if (canToggleDir)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onToggleExpand,
            child: Container(
              width: 16,
              height: 18,
              margin: const EdgeInsets.only(right: 3),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: entry.isExpanded
                    ? palette.primaryAccent.withValues(alpha: 0.16)
                    : const Color(0x00000000),
                borderRadius: BorderRadius.circular(3),
              ),
              child: Text(
                entry.isExpanded ? '▾' : '▸',
                style: TextStyle(
                  color: entry.isExpanded
                      ? palette.primaryAccent
                      : palette.semiHighlightedText,
                  fontSize: 11,
                  fontFamily: 'Menlo',
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          )
        else if (showChevronsCol)
          const SizedBox(width: 19),
      ],
    );
  }
}

/// Plan A color-tinted semantic type badge + optional depth (`L1..L5`) & Cut (`✂`) indicators.
class SemanticEntryBadges extends StatelessWidget {
  final DirEntryModel entry;
  final bool isCut;
  final TcThemePalette palette;

  const SemanticEntryBadges({
    super.key,
    required this.entry,
    required this.isCut,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    if (entry.isParent) return const SizedBox.shrink();

    final catColor = palette.resolveCategoryColor(entry);
    final badgeTextCol = (entry.isDir && !entry.isAppBundle)
        ? palette.mutedText
        : catColor;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isCut) ...[
          const SizedBox(width: 5),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: palette.systemsCodeText.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: palette.systemsCodeText, width: 1),
            ),
            child: Text(
              '✂ CUT',
              style: TextStyle(
                color: palette.systemsCodeText,
                fontSize: 9,
                fontFamily: 'Menlo',
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
        if (entry.depth > 0) ...[
          const SizedBox(width: 5),
          Builder(
            builder: (context) {
              final dCol = palette.resolveDepthColor(entry.depth);
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 4.5,
                  vertical: 1,
                ),
                decoration: BoxDecoration(
                  color: dCol.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(3.5),
                ),
                child: Text(
                  'L${entry.depth}',
                  style: TextStyle(
                    color: dCol,
                    fontSize: 9,
                    fontFamily: 'Menlo',
                    fontWeight: FontWeight.w700,
                  ),
                ),
              );
            },
          ),
        ],
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1),
          decoration: BoxDecoration(
            color: palette.paneBgOdd,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: palette.dividerColor,
              width: 1,
            ),
          ),
          child: Text(
            entry.typeBadge,
            style: TextStyle(
              color: badgeTextCol,
              fontSize: 9.5,
              fontFamily: 'Menlo',
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
