import 'package:flutter/cupertino.dart';
import '../../state/commander_controller.dart';
import '../common/content_diff_modal.dart';
import '../common/deep_compare_modal.dart';
import '../common/default_apps_modal.dart';
import '../common/favorites_hotlist_modal.dart';
import '../common/file_ops_modals.dart';
import '../common/file_search_modal.dart';
import '../common/lister_modal.dart';
import '../common/open_with_overlays.dart';
import '../common/quick_toolbar_customizer_modal.dart';
import '../common/remote_vfs_modal.dart';

class MacosDialogOverlay extends StatelessWidget {
  final CommanderController controller;

  const MacosDialogOverlay({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    if (controller.activeDialog == ActiveDialog.none) {
      return const SizedBox.shrink();
    }

    return Container(
      color: const Color(0x99000000),
      alignment: Alignment.center,
      child: GestureDetector(
        onTap: () {},
        child: _buildDialogCard(controller),
      ),
    );
  }

  Widget _buildDialogCard(CommanderController ctrl) {
    switch (ctrl.activeDialog) {
      case ActiveDialog.lister:
        return ListerModal(controller: ctrl);
      case ActiveDialog.openWithPalette:
        return OpenWithPaletteCard(controller: ctrl);
      case ActiveDialog.defaultApps:
        return DefaultAppsModal(controller: ctrl);
      case ActiveDialog.favoritesHotlist:
        return FavoritesHotlistModal(controller: ctrl);
      case ActiveDialog.fileSearch:
        return FileSearchModal(controller: ctrl);
      case ActiveDialog.deepCompare:
        return DeepCompareModal(controller: ctrl);
      case ActiveDialog.contentDiff:
        return ContentDiffModal(controller: ctrl);
      case ActiveDialog.overwriteConflict:
        return OverwriteConflictModal(controller: ctrl);
      case ActiveDialog.packArchive:
        return ArchivePackModal(controller: ctrl);
      case ActiveDialog.unpackArchive:
        return ArchiveUnpackModal(controller: ctrl);
      case ActiveDialog.attributesModal:
        return AttributesPermissionsModal(controller: ctrl);
      case ActiveDialog.checksumModal:
        return ChecksumModal(controller: ctrl);
      case ActiveDialog.remoteConnections:
        return RemoteVfsModal(controller: ctrl);
      case ActiveDialog.customizeToolbar:
        return QuickToolbarCustomizerModal(controller: ctrl);
      default:
        break;
    }

    final p = ctrl.palette;
    final targets = ctrl.getActionTargetPaths();
    String title = '';
    String subtitle = '';
    String primaryLabel = 'OK (Enter)';
    Color accentColor = p.primaryAccent;
    bool isDestructive = false;
    bool showInput = true;
    bool supportsBackgroundQueue = false;

    switch (ctrl.activeDialog) {
      case ActiveDialog.copyConfirm:
        title = 'F5 — Copy ${targets.length} item(s)';
        subtitle = 'Copy selected item(s) (APFS clonefile/copyfile) to:';
        primaryLabel = 'Copy (Enter)';
        accentColor = p.primaryAccent;
        supportsBackgroundQueue = true;
        break;
      case ActiveDialog.moveConfirm:
        title = 'F6 — Move / Rename ${targets.length} item(s)';
        subtitle = 'Move or rename selected item(s) to:';
        primaryLabel = 'Move (Enter)';
        accentColor = p.archiveText;
        supportsBackgroundQueue = true;
        break;
      case ActiveDialog.mkdirPrompt:
        title = 'F7 — Create New Folder';
        subtitle = 'In ${ctrl.activeTab.summary.currentPath}:';
        primaryLabel = 'Create (Enter)';
        accentColor = p.codeText;
        break;
      case ActiveDialog.createFilePrompt:
        title = 'Shift+F4 — Create & Edit New File';
        subtitle =
            'Enter filename or nested path in ${ctrl.activeTab.summary.currentPath}:';
        primaryLabel = 'Create File (Enter)';
        accentColor = p.execText;
        break;
      case ActiveDialog.deleteConfirm:
        showInput = false;
        isDestructive = true;
        supportsBackgroundQueue = true;
        accentColor = p.dangerColor;
        title = ctrl.deleteUseTrash
            ? 'F8 — Move ${targets.length} item(s) to macOS Trash?'
            : 'Shift+F8 — Permanently Delete ${targets.length} item(s)?';
        subtitle =
            targets.take(4).join('\n') +
            (targets.length > 4 ? '\n...and ${targets.length - 4} more' : '');
        primaryLabel = ctrl.deleteUseTrash
            ? 'Move to Trash (Enter)'
            : 'Delete Forever (Enter)';
        break;
      case ActiveDialog.selectPattern:
        title = ctrl.patternSelectMode
            ? 'Select Files & Folders by Pattern (+)'
            : 'Unselect Files & Folders by Pattern (-)';
        subtitle = 'Enter wildcard mask(s), e.g. *.dart; *.rs, *test*, or *.*:';
        primaryLabel = ctrl.patternSelectMode
            ? 'Select (Enter)'
            : 'Unselect (Enter)';
        accentColor = ctrl.patternSelectMode
            ? p.secondaryAccent
            : p.archiveText;
        break;
      case ActiveDialog.gotoPath:
        title = 'Go to Directory (Cmd+G)';
        subtitle = 'Enter directory path:';
        primaryLabel = 'Open (Enter)';
        accentColor = p.primaryAccent;
        break;
      default:
        break;
    }

    return Container(
      width: 520,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: p.toolbarBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accentColor, width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0xAA000000),
            blurRadius: 24,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: isDestructive ? p.dangerColor : p.fileImportantText,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: TextStyle(
              color: p.semiHighlightedText,
              fontSize: 12,
              fontFamily: 'Menlo',
            ),
          ),
          if (showInput) ...[
            const SizedBox(height: 12),
            CupertinoTextField(
              controller: ctrl.dialogTextController,
              focusNode: ctrl.dialogInputFocusNode,
              autofocus: true,
              style: TextStyle(
                color: p.fileImportantText,
                fontSize: 13,
                fontFamily: 'Menlo',
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: p.paneBgEven,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: accentColor, width: 1.3),
              ),
              onSubmitted: (_) => ctrl.confirmActiveDialog(),
            ),
          ],
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              CupertinoButton(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                minimumSize: const Size(0, 28),
                color: p.headerBg,
                onPressed: ctrl.closeDialog,
                child: Text(
                  'Cancel (Esc)',
                  style: TextStyle(color: p.fileImportantText, fontSize: 12),
                ),
              ),
              if (supportsBackgroundQueue) ...[
                const SizedBox(width: 8),
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  minimumSize: const Size(0, 28),
                  color: p.paneBgOdd,
                  onPressed: ctrl.queueActiveDialogInBackground,
                  child: Text(
                    'F2 Queue',
                    style: TextStyle(
                      color: p.secondaryAccent,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 8),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 6,
                ),
                minimumSize: const Size(0, 28),
                color: isDestructive ? p.dangerColor : accentColor,
                onPressed: ctrl.confirmActiveDialog,
                child: Text(
                  primaryLabel,
                  style: TextStyle(
                    color: isDestructive
                        ? CupertinoColors.white
                        : p.cursorActiveText,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
