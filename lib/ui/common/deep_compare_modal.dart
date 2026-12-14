import 'package:flutter/cupertino.dart';
import '../../core/models.dart';
import '../../core/theme_palette.dart';
import '../../state/commander_controller.dart';

class DeepCompareModal extends StatelessWidget {
  final CommanderController controller;

  const DeepCompareModal({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final res = controller.compareResult;
    if (res == null) return const SizedBox.shrink();

    final items = controller.filteredCompareItems;

    return Container(
      width: 1080,
      height: 670,
      decoration: BoxDecoration(
        color: p.toolbarBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.activeBorder, width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0xCC000000),
            blurRadius: 32,
            offset: Offset(0, 14),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(p, res),
          _buildFilterAndSyncBar(p, res),
          _buildTableColumnHeader(p),
          Expanded(
            child: res.error != null
                ? Center(
                    child: Text(
                      res.error!,
                      style: TextStyle(color: p.dangerColor, fontSize: 13),
                    ),
                  )
                : items.isEmpty
                ? Center(
                    child: Text(
                      res.identicalCount > 0 && !controller.compareShowIdentical
                          ? 'No differences found! (${res.identicalCount} identical item(s) hidden — click "= Identical" above to view)'
                          : 'No matching entries for active filters.',
                      style: TextStyle(
                        color: p.semiHighlightedText,
                        fontSize: 13,
                        fontFamily: 'Menlo',
                      ),
                    ),
                  )
                : ListView.builder(
                    itemExtent: 28.0,
                    itemCount: items.length,
                    itemBuilder: (context, idx) =>
                        _buildCompareRow(p, items[idx], idx),
                  ),
          ),
          _buildFooter(p, res, items.length),
        ],
      ),
    );
  }

  Widget _buildHeader(TcThemePalette p, DirCompareResultModel res) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      decoration: BoxDecoration(
        color: p.headerBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(13)),
        border: Border(bottom: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Folder Deep Compare & Synchronize (⌘D)',
                  style: TextStyle(
                    color: p.fileImportantText,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Left: ${res.leftRoot}   ⇄   Right: ${res.rightRoot}',
                  style: TextStyle(
                    color: p.primaryAccent,
                    fontSize: 11.5,
                    fontFamily: 'Menlo',
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          SizedBox(
            width: 175,
            child: CupertinoTextField(
              controller: controller.compareMaskController,
              placeholder: 'Mask: *.rs; -*.log',
              placeholderStyle: TextStyle(
                color: p.mutedText,
                fontSize: 11,
                fontFamily: 'Menlo',
              ),
              style: TextStyle(
                color: p.fileImportantText,
                fontSize: 11.5,
                fontFamily: 'Menlo',
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: p.paneBgEven,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: p.dividerColor, width: 1),
              ),
              onSubmitted: (_) => controller.openDeepCompare(),
            ),
          ),
          const SizedBox(width: 7),
          GestureDetector(
            onTap: controller.toggleCompareAsymmetric,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: controller.compareAsymmetric
                    ? p.dangerColor.withValues(alpha: 0.18)
                    : p.paneBgEven,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: controller.compareAsymmetric
                      ? p.dangerColor
                      : p.dividerColor,
                  width: 1.2,
                ),
              ),
              child: Text(
                controller.compareAsymmetric
                    ? '✓ Asymmetric'
                    : 'Asymmetric: OFF',
                style: TextStyle(
                  color: controller.compareAsymmetric
                      ? p.dangerColor
                      : p.semiHighlightedText,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(width: 7),
          GestureDetector(
            onTap: () => controller.openDeepCompare(
              byContent: !controller.deepCompareByContent,
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: controller.deepCompareByContent
                    ? p.primaryAccent.withValues(alpha: 0.2)
                    : p.paneBgEven,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: controller.deepCompareByContent
                      ? p.primaryAccent
                      : p.dividerColor,
                  width: 1.2,
                ),
              ),
              child: Text(
                controller.deepCompareByContent
                    ? '✓ Byte Content'
                    : 'Size+Time Only',
                style: TextStyle(
                  color: controller.deepCompareByContent
                      ? p.primaryAccent
                      : p.semiHighlightedText,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(width: 7),
          GestureDetector(
            onTap: () => controller.openDeepCompare(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: p.paneBgEven,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: p.dividerColor, width: 1),
              ),
              child: Text(
                '↻ Rescan',
                style: TextStyle(
                  color: p.fileImportantText,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(width: 7),
          GestureDetector(
            onTap: controller.closeDialog,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: p.dangerColor,
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Text(
                'Close (Esc)',
                style: TextStyle(
                  color: Color(0xFFFFFFFF),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterAndSyncBar(TcThemePalette p, DirCompareResultModel res) {
    Widget filterPill({
      required String label,
      required bool active,
      required Color accent,
      required VoidCallback onTap,
    }) {
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: active ? accent.withValues(alpha: 0.2) : p.paneBgEven,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: active ? accent : p.dividerColor,
                width: active ? 1.4 : 1.0,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: active ? accent : p.mutedText,
                fontSize: 11.5,
                fontFamily: 'Menlo',
                fontWeight: active ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: p.footerBg,
        border: Border(bottom: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Text(
                    'Show:',
                    style: TextStyle(
                      color: p.mutedText,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 8),
                  filterPill(
                    label: '→ Only Left (${res.onlyLeftCount})',
                    active: controller.compareShowOnlyLeft,
                    accent: p.execText,
                    onTap: () => controller.toggleCompareFilter(
                      onlyLeft: !controller.compareShowOnlyLeft,
                    ),
                  ),
                  filterPill(
                    label: '≠ Different (${res.differentCount})',
                    active: controller.compareShowDifferent,
                    accent: p.selectedText,
                    onTap: () => controller.toggleCompareFilter(
                      different: !controller.compareShowDifferent,
                    ),
                  ),
                  filterPill(
                    label: '← Only Right (${res.onlyRightCount})',
                    active: controller.compareShowOnlyRight,
                    accent: p.primaryAccent,
                    onTap: () => controller.toggleCompareFilter(
                      onlyRight: !controller.compareShowOnlyRight,
                    ),
                  ),
                  filterPill(
                    label: '= Identical (${res.identicalCount})',
                    active: controller.compareShowIdentical,
                    accent: p.semiHighlightedText,
                    onTap: () => controller.toggleCompareFilter(
                      identical: !controller.compareShowIdentical,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: controller.executeSynchronizePlan,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: p.secondaryAccent.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: p.secondaryAccent, width: 1.2),
              ),
              child: Text(
                '⚡ Execute Plan',
                style: TextStyle(
                  color: p.secondaryAccent,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: () => controller.syncAllCompare(leftToRight: true),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: p.execText.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: p.execText, width: 1),
              ),
              child: Text(
                'Sync Left → Right',
                style: TextStyle(
                  color: p.execText,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: () => controller.syncAllCompare(leftToRight: false),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: p.primaryAccent.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: p.primaryAccent, width: 1),
              ),
              child: Text(
                'Sync Right ← Left',
                style: TextStyle(
                  color: p.primaryAccent,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTableColumnHeader(TcThemePalette p) {
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: p.headerBg,
        border: Border(bottom: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: Text(
              'Left Pane Relative Path',
              style: TextStyle(
                color: p.semiHighlightedText,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          SizedBox(
            width: 82,
            child: Text(
              'Left Size',
              textAlign: TextAlign.right,
              style: TextStyle(
                color: p.semiHighlightedText,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          SizedBox(
            width: 170,
            child: Text(
              'Plan (Click to Cycle) / Diff',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: p.primaryAccent,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          SizedBox(
            width: 82,
            child: Text(
              'Right Size',
              style: TextStyle(
                color: p.semiHighlightedText,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            flex: 5,
            child: Text(
              'Right Pane Relative Path',
              style: TextStyle(
                color: p.semiHighlightedText,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompareRow(TcThemePalette p, CompareEntryModel item, int idx) {
    final bg = idx.isEven ? p.paneBgEven : p.paneBgOdd;
    final hasLeft = item.status != 'only_right';
    final hasRight = item.status != 'only_left';
    final action = controller.effectiveCompareAction(item);

    Color statusColor;
    String actionBadge;
    if (item.status == 'identical') {
      statusColor = p.mutedText;
      actionBadge = '= Equal';
    } else if (action == 'l2r') {
      statusColor = item.status == 'different' ? p.selectedText : p.execText;
      actionBadge = item.status == 'different' ? '≠ Copy →' : 'Copy →';
    } else if (action == 'r2l') {
      statusColor = p.primaryAccent;
      actionBadge = item.status == 'different' ? '≠ ← Copy' : '← Copy';
    } else if (action == 'delete_right') {
      statusColor = p.dangerColor;
      actionBadge = '🗑 Del R';
    } else {
      statusColor = p.mutedText;
      actionBadge = '✗ Skip';
    }

    final displayName = item.isDir ? '[${item.relPath}]' : item.relPath;
    final canDiff = !item.isDir && item.status == 'different';

    return GestureDetector(
      onDoubleTap: canDiff ? () => controller.openDiffForCompareItem(item) : null,
      child: Container(
        color: bg,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            Expanded(
              flex: 5,
              child: Text(
                hasLeft ? displayName : '—',
                style: TextStyle(
                  color: hasLeft ? statusColor : p.mutedText,
                  fontSize: 12,
                  fontFamily: 'Menlo',
                  fontWeight: item.status != 'identical'
                      ? FontWeight.w700
                      : FontWeight.w400,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            SizedBox(
              width: 82,
              child: Text(
                hasLeft
                    ? (item.isDir ? '<DIR>' : formatBytes(item.leftSize))
                    : '',
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: p.semiHighlightedText,
                  fontSize: 11.5,
                  fontFamily: 'Menlo',
                ),
              ),
            ),
            SizedBox(
              width: 170,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  GestureDetector(
                    onTap: item.status == 'identical'
                        ? null
                        : () => controller.cycleCompareItemAction(item),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: statusColor.withValues(alpha: 0.65),
                          width: 1,
                        ),
                      ),
                      child: Text(
                        actionBadge,
                        style: TextStyle(
                          color: statusColor,
                          fontSize: 10.5,
                          fontFamily: 'Menlo',
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  if (canDiff) ...[
                    const SizedBox(width: 5),
                    GestureDetector(
                      onTap: () => controller.openDiffForCompareItem(item),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: p.secondaryAccent.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: p.secondaryAccent,
                            width: 1,
                          ),
                        ),
                        child: Text(
                          'Diff',
                          style: TextStyle(
                            color: p.secondaryAccent,
                            fontSize: 10,
                            fontFamily: 'Menlo',
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(
              width: 82,
              child: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                  hasRight
                      ? (item.isDir ? '<DIR>' : formatBytes(item.rightSize))
                      : '',
                  style: TextStyle(
                    color: p.semiHighlightedText,
                    fontSize: 11.5,
                    fontFamily: 'Menlo',
                  ),
                ),
              ),
            ),
            Expanded(
              flex: 5,
              child: Text(
                hasRight ? displayName : '—',
                style: TextStyle(
                  color: hasRight ? statusColor : p.mutedText,
                  fontSize: 12,
                  fontFamily: 'Menlo',
                  fontWeight: item.status != 'identical'
                      ? FontWeight.w700
                      : FontWeight.w400,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFooter(TcThemePalette p, DirCompareResultModel res, int shown) {
    final total =
        res.onlyLeftCount +
        res.differentCount +
        res.onlyRightCount +
        res.identicalCount;
    final truncNote = res.truncated ? ' (capped at 250k/side)' : '';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: p.headerBg,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(13)),
        border: Border(top: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Text(
        'Showing $shown of $total entries$truncNote  •  Click badge to cycle (Copy → / ← Copy / Del R / Skip)  •  Click "Diff" or double-click ≠ row to compare lines',
        style: TextStyle(
          color: p.mutedText,
          fontSize: 11,
          fontFamily: 'Menlo',
        ),
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
