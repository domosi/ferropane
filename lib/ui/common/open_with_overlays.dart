import 'package:flutter/widgets.dart';
import '../../core/models.dart';
import '../../core/theme_palette.dart';
import '../../state/commander_controller.dart';

class OpenWithPaletteCard extends StatelessWidget {
  final CommanderController controller;

  const OpenWithPaletteCard({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final entry = controller.openWithTargetEntry ?? controller.focusedEntry;
    if (entry == null) return const SizedBox.shrink();

    final apps = controller.openWithApps;
    final selectedIdx = controller.openWithSelectedIndex;
    final extLabel = entry.ext.isEmpty ? 'file' : '.${entry.ext}';

    return Container(
      width: 650,
      constraints: const BoxConstraints(maxHeight: 520),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: p.toolbarBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.activeBorder, width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0xBB000000),
            blurRadius: 28,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Open "${entry.name}" With…',
                      style: TextStyle(
                        color: p.fileImportantText,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '[1]–[9] or [Enter] Launch • [O] Default Open • [E/Space] Default F4 Edit • [Esc] Cancel',
                      style: TextStyle(
                        color: p.mutedText,
                        fontSize: 10.5,
                        fontFamily: 'Menlo',
                      ),
                    ),
                  ],
                ),
              ),
              GestureDetector(
                onTap: controller.openDefaultAppsModal,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: p.execText.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: p.execText.withValues(alpha: 0.5),
                      width: 1,
                    ),
                  ),
                  child: Text(
                    '⚙ All Default Apps (⌘,)',
                    style: TextStyle(
                      color: p.execText,
                      fontSize: 10.5,
                      fontFamily: 'Menlo',
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(height: 1, color: p.dividerColor),
          const SizedBox(height: 8),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: apps.length,
              itemBuilder: (context, idx) {
                final app = apps[idx];
                final isSelected = idx == selectedIdx;
                final keyBadge = idx < 9 ? '${idx + 1}' : '·';

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => controller.launchOpenWithIndex(idx),
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 2),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected ? p.cursorActiveBg : p.paneBgEven,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSelected
                            ? p.cursorActiveBorder
                            : p.dividerColor,
                        width: isSelected ? 1.4 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 22,
                          height: 22,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? p.cursorActiveText.withValues(alpha: 0.18)
                                : p.headerBg,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: isSelected
                                  ? p.cursorActiveText
                                  : p.primaryAccent.withValues(alpha: 0.6),
                              width: 1,
                            ),
                          ),
                          child: Text(
                            keyBadge,
                            style: TextStyle(
                              color: isSelected
                                  ? p.cursorActiveText
                                  : p.primaryAccent,
                              fontSize: 11.5,
                              fontFamily: 'Menlo',
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                app.name,
                                style: TextStyle(
                                  color: isSelected
                                      ? p.cursorActiveText
                                      : p.fileImportantText,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                app.path,
                                style: TextStyle(
                                  color: isSelected
                                      ? p.cursorActiveText.withValues(
                                          alpha: 0.8,
                                        )
                                      : p.mutedText,
                                  fontSize: 10.5,
                                  fontFamily: 'Menlo',
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        if (app.isRememberedOpen)
                          _roleBadge(
                            label: '★ Open',
                            bg: p.primaryAccent.withValues(alpha: 0.2),
                            fg: isSelected
                                ? p.cursorActiveText
                                : p.primaryAccent,
                          ),
                        if (app.isRememberedEdit)
                          _roleBadge(
                            label: '★ F4 Edit',
                            bg: p.execText.withValues(alpha: 0.22),
                            fg: isSelected ? p.cursorActiveText : p.execText,
                          ),
                        if (app.isDefault)
                          _roleBadge(
                            label: 'macOS Default',
                            bg: p.headerBg,
                            fg: p.semiHighlightedText,
                          ),
                        Text(
                          '↵',
                          style: TextStyle(
                            color: isSelected
                                ? p.cursorActiveText
                                : p.mutedText,
                            fontSize: 13,
                            fontFamily: 'Menlo',
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          Container(height: 1, color: p.dividerColor),
          const SizedBox(height: 10),
          if (entry.ext.isNotEmpty) ...[
            Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _rememberCheckbox(
                  p: p,
                  checked: controller.openWithRememberForOpen,
                  accent: p.primaryAccent,
                  label: 'Default Open ($extLabel)',
                  onTap: controller.toggleOpenWithRememberOpen,
                ),
                _rememberCheckbox(
                  p: p,
                  checked: controller.openWithRememberForEdit,
                  accent: p.execText,
                  label: 'Default F4 Edit ($extLabel)',
                  onTap: controller.toggleOpenWithRememberEdit,
                ),
                GestureDetector(
                  onTap: controller.applyMacosSystemDefaultForSelectedApp,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: p.headerBg,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: p.dividerColor, width: 1),
                    ),
                    child: Text(
                      'Set macOS Default',
                      style: TextStyle(
                        color: p.secondaryAccent,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              GestureDetector(
                onTap: controller.browseOtherAppForOpenWith,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: p.headerBg,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: p.dividerColor, width: 1),
                  ),
                  child: Text(
                    '+ Browse… (B)',
                    style: TextStyle(
                      color: p.primaryAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: controller.confirmActiveDialog,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: p.primaryAccent,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Open (Enter)',
                    style: TextStyle(
                      color: p.cursorActiveText,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _roleBadge({
    required String label,
    required Color bg,
    required Color fg,
  }) {
    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: fg.withValues(alpha: 0.55), width: 1),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _rememberCheckbox({
    required TcThemePalette p,
    required bool checked,
    required Color accent,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 15,
            height: 15,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: checked ? accent : p.paneBgEven,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: checked ? accent : p.mutedText,
                width: 1.2,
              ),
            ),
            child: checked
                ? Text(
                    '✓',
                    style: TextStyle(
                      color: p.cursorActiveText,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: checked ? accent : p.semiHighlightedText,
              fontSize: 11,
              fontWeight: checked ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// Full-window, measure-aware Context Menu Overlay that NEVER clips or cuts off
/// when overlapping pane boundaries, toolbars, or window edges.
class FileRowContextMenuOverlay extends StatelessWidget {
  final CommanderController controller;

  const FileRowContextMenuOverlay({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final globalPos = controller.contextMenuPosition;
    final entry = controller.contextMenuEntry;
    if (globalPos == null || entry == null) return const SizedBox.shrink();

    final p = controller.palette;
    final topApps = controller.openWithApps.take(3).toList();
    final sum = controller.activeTab.summary;
    final selCount = sum.selectedFiles + sum.selectedDirs;
    final isMultiSelected = entry.selected && selCount > 1;

    Widget menuRow({
      required String label,
      String? shortcut,
      Color? labelColor,
      required VoidCallback onTap,
    }) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5.5),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: labelColor ?? p.fileImportantText,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (shortcut != null)
                Text(
                  shortcut,
                  style: TextStyle(
                    color: p.mutedText,
                    fontSize: 10,
                    fontFamily: 'Menlo',
                  ),
                ),
            ],
          ),
        ),
      );
    }

    Widget copyPill({
      required String label,
      required String shortcut,
      required Color accent,
      required VoidCallback onTap,
    }) {
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4.5),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: p.isLight ? 0.1 : 0.14),
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: accent.withValues(alpha: 0.42),
                width: 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: accent,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  shortcut,
                  style: TextStyle(
                    color: p.mutedText,
                    fontSize: 9,
                    fontFamily: 'Menlo',
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final box = context.findRenderObject() as RenderBox?;
        final localAnchor = box != null && box.hasSize
            ? box.globalToLocal(globalPos)
            : globalPos;
        const menuWidth = 286.0;
        final maxMenuHeight = (constraints.maxHeight - 16.0).clamp(
          160.0,
          constraints.maxHeight,
        );

        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: controller.closeContextMenu,
                onSecondaryTap: controller.closeContextMenu,
                child: const SizedBox.expand(),
              ),
            ),
            CustomSingleChildLayout(
              delegate: _SafeContextMenuPositionDelegate(
                anchor: localAnchor,
                menuWidth: menuWidth,
                maxMenuHeight: maxMenuHeight,
              ),
              child: Container(
                width: menuWidth,
                constraints: BoxConstraints(maxHeight: maxMenuHeight),
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: p.toolbarBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.activeBorder, width: 1.3),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0xBB000000),
                      blurRadius: 24,
                      offset: Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Pinned Header
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 3,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              isMultiSelected
                                  ? '★ $selCount Selected (${sum.selectedFiles}F, ${sum.selectedDirs}D)'
                                  : entry.name,
                              style: TextStyle(
                                color: isMultiSelected
                                    ? p.selectedText
                                    : p.resolveCategoryColor(entry),
                                fontSize: 11.5,
                                fontFamily: 'Menlo',
                                fontWeight: FontWeight.w800,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            isMultiSelected
                                ? formatBytes(sum.selectedBytes)
                                : entry.displaySize,
                            style: TextStyle(
                              color: p.mutedText,
                              fontSize: 10,
                              fontFamily: 'Menlo',
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      height: 1,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: p.dividerColor,
                    ),

                    // Scrollable Body so even on tiny windows nothing is ever cut off
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            menuRow(
                              label: entry.isAppBundle
                                  ? '🚀 Launch Application'
                                  : entry.isArchive
                                  ? '📦 Browse Inside Archive'
                                  : entry.isDiskImage
                                  ? '💿 Mount Disk Image & Open'
                                  : entry.isExecutableScript
                                  ? '⚡ Run in Terminal'
                                  : 'Open Default',
                              shortcut: 'Enter',
                              labelColor:
                                  (entry.isAppBundle ||
                                      entry.isArchive ||
                                      entry.isDiskImage ||
                                      entry.isExecutableScript)
                                  ? p.primaryAccent
                                  : p.fileImportantText,
                              onTap: () {
                                controller.closeContextMenu();
                                controller.activateFocusedEntry();
                              },
                            ),
                            if (!entry.isDir)
                              menuRow(
                                label: '✎ Edit File (F4 Default)',
                                shortcut: 'F4',
                                labelColor: p.execText,
                                onTap: () {
                                  controller.closeContextMenu();
                                  controller.triggerSmartF4();
                                },
                              ),
                            if (entry.isDir &&
                                !entry.isAppBundle &&
                                entry.hasChildren)
                              menuRow(
                                label: entry.isExpanded
                                    ? '▾ Collapse Child Folder'
                                    : '▸ Expand Child Folder',
                                shortcut: entry.isExpanded ? '←' : '→',
                                labelColor: p.dirText,
                                onTap: () {
                                  controller.closeContextMenu();
                                  controller.toggleFolderExpandAtRow();
                                },
                              ),
                            if (entry.isAppBundle)
                              menuRow(
                                label: '📂 Show Package Contents',
                                shortcut: '⌘↓',
                                onTap: () => controller
                                    .enterDirectoryOrPackageContents(
                                      target: entry,
                                    ),
                              ),
                            if (entry.isArchive) ...[
                              menuRow(
                                label: '📦 Extract Archive Here',
                                onTap: () => controller.extractArchive(
                                  entry,
                                  toOtherPane: false,
                                ),
                              ),
                              menuRow(
                                label: '📦 Extract Archive to Other Pane',
                                onTap: () => controller.extractArchive(
                                  entry,
                                  toOtherPane: true,
                                ),
                              ),
                            ],
                            if (entry.isDir &&
                                entry.fullPath.startsWith('/Volumes/') &&
                                entry.fullPath != '/Volumes/Macintosh HD')
                              menuRow(
                                label: '⏏ Eject / Unmount Volume',
                                labelColor: p.selectedText,
                                onTap: () =>
                                    controller.ejectVolumePath(entry.fullPath),
                              ),
                            menuRow(
                              label: 'Open With Palette…',
                              shortcut: '⇧Enter / ⌘O',
                              labelColor: p.primaryAccent,
                              onTap: () => controller.openOpenWithPalette(
                                target: entry,
                              ),
                            ),
                            menuRow(
                              label: '⚙ Default Open & Edit Apps…',
                              shortcut: '⌘,',
                              labelColor: p.secondaryAccent,
                              onTap: controller.openDefaultAppsModal,
                            ),
                            if (topApps.isNotEmpty) ...[
                              for (int i = 0; i < topApps.length; i++)
                                menuRow(
                                  label: '  ▸ ${topApps[i].name}',
                                  shortcut: topApps[i].isRememberedEdit
                                      ? 'F4'
                                      : topApps[i].isDefault
                                      ? 'Default'
                                      : null,
                                  labelColor: p.semiHighlightedText,
                                  onTap: () => controller.launchOpenWithIndex(i),
                                ),
                            ],

                            Container(
                              height: 1,
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              color: p.dividerColor,
                            ),

                            // Copy & Paste Section
                            menuRow(
                              label: isMultiSelected
                                  ? '📋 Copy $selCount Selected Items'
                                  : '📋 Copy File / Folder',
                              shortcut: '⌘C',
                              labelColor: p.primaryAccent,
                              onTap: () => controller.copyItemsToClipboard(
                                target: entry,
                                isCut: false,
                              ),
                            ),
                            menuRow(
                              label: isMultiSelected
                                  ? '✂️ Cut $selCount Selected Items'
                                  : '✂️ Cut (Move on Paste)',
                              shortcut: '⌘X',
                              labelColor: p.systemsCodeText,
                              onTap: () => controller.copyItemsToClipboard(
                                target: entry,
                                isCut: true,
                              ),
                            ),
                            if (isMultiSelected) ...[
                              menuRow(
                                label: '📦 Copy $selCount Items to Other Pane…',
                                shortcut: 'F5',
                                labelColor: p.primaryAccent,
                                onTap: () {
                                  controller.closeContextMenu();
                                  controller.openCopyDialog();
                                },
                              ),
                              menuRow(
                                label: '➜ Move $selCount Items to Other Pane…',
                                shortcut: 'F6',
                                labelColor: p.archiveText,
                                onTap: () {
                                  controller.closeContextMenu();
                                  controller.openMoveDialog();
                                },
                              ),
                            ],
                            menuRow(
                              label: '📥 Paste Into Current Folder',
                              shortcut: '⌘V',
                              labelColor: p.execText,
                              onTap: () => controller.pasteFromClipboard(),
                            ),
                            if (entry.isDir && !entry.isAppBundle)
                              menuRow(
                                label: '📥 Paste Into "${entry.name}"',
                                labelColor: p.execText,
                                onTap: () => controller.pasteFromClipboard(
                                  intoDirectoryPath: entry.fullPath,
                                ),
                              ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 3, 10, 3),
                              child: Row(
                                children: [
                                  copyPill(
                                    label: 'Copy Name',
                                    shortcut: '⇧⌘C',
                                    accent: p.codeText,
                                    onTap: () => controller
                                        .copyNamesToClipboard(target: entry),
                                  ),
                                  const SizedBox(width: 5),
                                  copyPill(
                                    label: 'Copy Rel Path',
                                    shortcut: '⌥⌘C',
                                    accent: p.primaryAccent,
                                    onTap: () => controller
                                        .copyRelativePathsToClipboard(
                                          target: entry,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 2, 10, 4),
                              child: Row(
                                children: [
                                  copyPill(
                                    label: 'Copy Full Path',
                                    shortcut: '⌃⌘C',
                                    accent: p.secondaryAccent,
                                    onTap: () => controller
                                        .copyFullPathsToClipboard(
                                          target: entry,
                                        ),
                                  ),
                                  if (!entry.isDir) ...[
                                    const SizedBox(width: 5),
                                    copyPill(
                                      label: 'Copy Content',
                                      shortcut: '⇧⌥⌘C',
                                      accent: p.archiveText,
                                      onTap: () => controller
                                          .copyFileContentToClipboard(
                                            target: entry,
                                          ),
                                    ),
                                  ],
                                ],
                              ),
                            ),

                            Container(
                              height: 1,
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              color: p.dividerColor,
                            ),
                            menuRow(
                              label: '✎ Rename In-Place…',
                              shortcut: 'F2 / ⇧F6',
                              labelColor: p.primaryAccent,
                              onTap: () => controller.startInlineRename(),
                            ),
                            menuRow(
                              label: '📄 Create New Empty File…',
                              shortcut: '⇧F4',
                              labelColor: p.execText,
                              onTap: controller.openCreateFileDialog,
                            ),
                            if (!entry.isDir)
                              menuRow(
                                label: '⇄ Compare File Content…',
                                shortcut: '⇧⌘D',
                                labelColor: p.secondaryAccent,
                                onTap: () => controller.openContentDiff(),
                              ),
                            menuRow(
                              label: '📦 Pack into Archive…',
                              shortcut: '⌥F5',
                              labelColor: p.archiveText,
                              onTap: controller.openPackArchiveDialog,
                            ),
                            if (entry.isArchive)
                              menuRow(
                                label: '📦 Unpack Archive Dialog…',
                                shortcut: '⌥F9',
                                labelColor: p.primaryAccent,
                                onTap: controller.openUnpackArchiveDialog,
                              ),
                            menuRow(
                              label: '⚙ Permissions & Quarantine…',
                              shortcut: '⌘I / ⌥↵',
                              labelColor: p.codeText,
                              onTap: () =>
                                  controller.openAttributesModal(target: entry),
                            ),
                            if (!entry.isDir)
                              menuRow(
                                label: entry.isChecksumManifest
                                    ? '🔐 Verify Checksum Manifest…'
                                    : '🔐 Checksums (SHA-256 / MD5 / CRC32)…',
                                shortcut: '⇧⌘K',
                                labelColor: p.primaryAccent,
                                onTap: () =>
                                    controller.openChecksumModal(target: entry),
                              ),
                            if (!entry.isDir)
                              menuRow(
                                label: 'View in Lister (mmap)',
                                shortcut: 'F3',
                                onTap: () {
                                  controller.closeContextMenu();
                                  controller.openLister();
                                },
                              ),
                            menuRow(
                              label: 'Quick Look Preview',
                              shortcut: '⌘Y',
                              onTap: () {
                                controller.closeContextMenu();
                                controller.triggerQuickLook();
                              },
                            ),
                            menuRow(
                              label: isMultiSelected
                                  ? 'Reveal $selCount Selected in Finder'
                                  : 'Reveal in Finder',
                              onTap: () {
                                controller.closeContextMenu();
                                controller.revealFocusedInFinder();
                              },
                            ),
                            if (isMultiSelected)
                              menuRow(
                                label: '✕ Clear Selection',
                                shortcut: '⇧⌘A',
                                labelColor: p.selectedText,
                                onTap: () {
                                  controller.closeContextMenu();
                                  controller.selectAll(false);
                                },
                              ),
                            if (entry.isDir && !entry.isParent && !isMultiSelected)
                              menuRow(
                                label: controller.isPathPinned(entry.fullPath)
                                    ? '★ Unpin Folder from Favorites'
                                    : '★ Pin Folder to Favorites',
                                labelColor: p.selectedText,
                                onTap: () {
                                  controller.closeContextMenu();
                                  controller.togglePinFolder(entry.fullPath);
                                },
                              ),
                            Container(
                              height: 1,
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              color: p.dividerColor,
                            ),
                            menuRow(
                              label: isMultiSelected
                                  ? 'Move $selCount Selected to Trash…'
                                  : 'Move to Trash…',
                              shortcut: 'F8',
                              labelColor: p.dangerColor,
                              onTap: () {
                                controller.closeContextMenu();
                                controller.openDeleteDialog(useTrash: true);
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SafeContextMenuPositionDelegate extends SingleChildLayoutDelegate {
  final Offset anchor;
  final double menuWidth;
  final double maxMenuHeight;

  const _SafeContextMenuPositionDelegate({
    required this.anchor,
    required this.menuWidth,
    required this.maxMenuHeight,
  });

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints(
      minWidth: menuWidth,
      maxWidth: menuWidth,
      minHeight: 0,
      maxHeight: maxMenuHeight,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    const margin = 8.0;
    final maxX = (size.width - childSize.width - margin).clamp(
      margin,
      size.width,
    );
    final maxY = (size.height - childSize.height - margin).clamp(
      margin,
      size.height,
    );

    // Flip horizontally to the left of the cursor if overflowing the right window edge
    double dx = anchor.dx;
    if (dx + childSize.width + margin > size.width) {
      final flippedLeft = anchor.dx - childSize.width;
      dx = flippedLeft >= margin ? flippedLeft : maxX;
    }
    dx = dx.clamp(margin, maxX);

    // Flip/shift vertically upward if overflowing the bottom window edge
    double dy = anchor.dy;
    if (dy + childSize.height + margin > size.height) {
      final flippedUp = anchor.dy - childSize.height;
      dy = flippedUp >= margin ? flippedUp : maxY;
    }
    dy = dy.clamp(margin, maxY);

    return Offset(dx, dy);
  }

  @override
  bool shouldRelayout(covariant _SafeContextMenuPositionDelegate oldDelegate) {
    return oldDelegate.anchor != anchor ||
        oldDelegate.menuWidth != menuWidth ||
        oldDelegate.maxMenuHeight != maxMenuHeight;
  }
}
