import 'package:flutter/cupertino.dart';
import '../../core/models.dart';
import '../../core/theme_palette.dart';
import '../../state/commander_controller.dart';

/// Built-in Two-Pane File Content Diff Viewer (`⇧⌘D`, Context Menu, or Synchronize Dirs).
/// Supports line-by-line LCS text diff and 16-byte aligned Hex diff for binary files.
class ContentDiffModal extends StatelessWidget {
  final CommanderController controller;

  const ContentDiffModal({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final res = controller.activeDiffResult;
    if (res == null) return const SizedBox.shrink();

    final displayedRows = controller.diffOnlyChanges
        ? res.rows.where((r) => r.kind != 'equal').toList(growable: false)
        : res.rows;

    return Container(
      width: 1100,
      height: 680,
      decoration: BoxDecoration(
        color: p.toolbarBg,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: p.activeBorder, width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0xDD000000),
            blurRadius: 32,
            offset: Offset(0, 14),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(p, res),
          _buildPathSubHeader(p, res),
          Expanded(
            child: res.error != null
                ? Center(
                    child: Text(
                      res.error!,
                      style: TextStyle(color: p.dangerColor, fontSize: 13),
                    ),
                  )
                : res.identical
                ? Center(
                    child: Text(
                      '✓ Files are byte/line identical (${formatBytes(res.leftSize)})',
                      style: TextStyle(
                        color: p.execText,
                        fontSize: 14,
                        fontFamily: 'Menlo',
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: controller.diffScrollController,
                    itemExtent: 24.0,
                    itemCount: displayedRows.length,
                    itemBuilder: (context, idx) =>
                        _buildDiffRow(p, displayedRows[idx], idx),
                  ),
          ),
          _buildFooter(p, res, displayedRows.length),
        ],
      ),
    );
  }

  Widget _buildHeader(TcThemePalette p, FileContentDiffResultModel res) {
    Widget chip({
      required String label,
      required bool active,
      required Color accent,
      required VoidCallback onTap,
    }) {
      return Padding(
        padding: const EdgeInsets.only(left: 5),
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
            decoration: BoxDecoration(
              color: active ? accent.withValues(alpha: 0.2) : p.paneBgEven,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: active ? accent : p.dividerColor,
                width: active ? 1.3 : 1.0,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: active ? accent : p.fileImportantText,
                fontSize: 11,
                fontFamily: 'Menlo',
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: p.headerBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
        border: Border(bottom: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        children: [
          Icon(
            CupertinoIcons.arrow_right_arrow_left_square_fill,
            size: 17,
            color: p.primaryAccent,
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: Text(
              res.isBinary
                  ? 'Compare Files by Content (Binary Hex) — ${res.diffBlockCount} diff block(s)'
                  : 'Compare Files by Content — ${res.identical ? "Identical" : "${res.diffBlockCount} diff block(s)"}',
              style: TextStyle(
                color: p.fileImportantText,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            flex: 5,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!res.isBinary) ...[
                    chip(
                      label: 'Ignore Spaces',
                      active: controller.diffIgnoreWhitespace,
                      accent: p.primaryAccent,
                      onTap: controller.toggleDiffIgnoreWhitespace,
                    ),
                    chip(
                      label: 'Ignore Case',
                      active: controller.diffIgnoreCase,
                      accent: p.primaryAccent,
                      onTap: controller.toggleDiffIgnoreCase,
                    ),
                  ],
                  chip(
                    label: 'Changes Only',
                    active: controller.diffOnlyChanges,
                    accent: p.selectedText,
                    onTap: controller.toggleDiffOnlyChanges,
                  ),
                  if (res.diffBlockCount > 0) ...[
                    chip(
                      label: '◀ Prev (P)',
                      active: false,
                      accent: p.secondaryAccent,
                      onTap: () => controller.stepDiffHunk(-1),
                    ),
                    chip(
                      label:
                          'Next ▶ (${controller.currentDiffHunkPos + 1}/${res.diffBlockCount})',
                      active: true,
                      accent: p.secondaryAccent,
                      onTap: () => controller.stepDiffHunk(1),
                    ),
                  ],
                  chip(
                    label: 'Copy L→R',
                    active: false,
                    accent: p.execText,
                    onTap: () =>
                        controller.copyDiffFileSide(leftToRight: true),
                  ),
                  chip(
                    label: 'Copy R→L',
                    active: false,
                    accent: p.archiveText,
                    onTap: () =>
                        controller.copyDiffFileSide(leftToRight: false),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: controller.closeContentDiff,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
              decoration: BoxDecoration(
                color: p.dangerColor,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                controller.returnToDeepCompareAfterDiff
                    ? '← Sync (Esc)'
                    : 'Close (Esc)',
                style: const TextStyle(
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

  Widget _buildPathSubHeader(
    TcThemePalette p,
    FileContentDiffResultModel res,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: p.footerBg,
        border: Border(bottom: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'LEFT (${formatBytes(res.leftSize)}): ${res.leftPath}',
              style: TextStyle(
                color: p.execText,
                fontSize: 11,
                fontFamily: 'Menlo',
                fontWeight: FontWeight.w700,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Container(width: 1, height: 14, color: p.dividerColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'RIGHT (${formatBytes(res.rightSize)}): ${res.rightPath}',
              style: TextStyle(
                color: p.primaryAccent,
                fontSize: 11,
                fontFamily: 'Menlo',
                fontWeight: FontWeight.w700,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDiffRow(TcThemePalette p, DiffRowModel row, int idx) {
    Color leftBg = idx.isEven ? p.paneBgEven : p.paneBgOdd;
    Color rightBg = leftBg;
    Color leftFg = p.fileImportantText;
    Color rightFg = p.fileImportantText;

    if (row.kind == 'modified') {
      leftBg = p.selectedText.withValues(alpha: 0.16);
      rightBg = p.primaryAccent.withValues(alpha: 0.16);
      leftFg = p.selectedText;
      rightFg = p.primaryAccent;
    } else if (row.kind == 'only_left') {
      leftBg = p.dangerColor.withValues(alpha: 0.17);
      leftFg = p.dangerColor;
      rightBg = p.windowBg;
    } else if (row.kind == 'only_right') {
      leftBg = p.windowBg;
      rightBg = p.execText.withValues(alpha: 0.17);
      rightFg = p.execText;
    }

    return Row(
      children: [
        Expanded(
          child: Container(
            color: leftBg,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 44,
                  child: Text(
                    row.leftLineNo > 0 ? '${row.leftLineNo}' : '',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: p.mutedText,
                      fontSize: 10.5,
                      fontFamily: 'Menlo',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    row.leftText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: leftFg,
                      fontSize: 11.5,
                      fontFamily: 'Menlo',
                      fontWeight: row.kind != 'equal'
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Container(width: 1.5, color: p.dividerColor),
        Expanded(
          child: Container(
            color: rightBg,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 44,
                  child: Text(
                    row.rightLineNo > 0 ? '${row.rightLineNo}' : '',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: p.mutedText,
                      fontSize: 10.5,
                      fontFamily: 'Menlo',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    row.rightText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: rightFg,
                      fontSize: 11.5,
                      fontFamily: 'Menlo',
                      fontWeight: row.kind != 'equal'
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFooter(
    TcThemePalette p,
    FileContentDiffResultModel res,
    int shownRows,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      decoration: BoxDecoration(
        color: p.headerBg,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
        border: Border(top: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Text(
        'Showing $shownRows row(s)${res.truncated ? " (truncated at 5,000 lines)" : ""}  •  Keys: [F7 / N] Next Difference  [Shift+F7 / P] Prev Difference  [Esc] Close',
        style: TextStyle(
          color: p.mutedText,
          fontSize: 11,
          fontFamily: 'Menlo',
        ),
      ),
    );
  }
}
