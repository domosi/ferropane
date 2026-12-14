import 'package:flutter/material.dart';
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

class MaterialDialogOverlay extends StatelessWidget {
  final CommanderController controller;

  const MaterialDialogOverlay({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    if (controller.activeDialog == ActiveDialog.none) {
      return const SizedBox.shrink();
    }

    Widget modal;
    switch (controller.activeDialog) {
      case ActiveDialog.lister:
        modal = ListerModal(controller: controller);
        break;
      case ActiveDialog.openWithPalette:
        modal = OpenWithPaletteCard(controller: controller);
        break;
      case ActiveDialog.defaultApps:
        modal = DefaultAppsModal(controller: controller);
        break;
      case ActiveDialog.favoritesHotlist:
        modal = FavoritesHotlistModal(controller: controller);
        break;
      case ActiveDialog.fileSearch:
        modal = FileSearchModal(controller: controller);
        break;
      case ActiveDialog.deepCompare:
        modal = DeepCompareModal(controller: controller);
        break;
      case ActiveDialog.contentDiff:
        modal = ContentDiffModal(controller: controller);
        break;
      case ActiveDialog.overwriteConflict:
        modal = OverwriteConflictModal(controller: controller);
        break;
      case ActiveDialog.packArchive:
        modal = ArchivePackModal(controller: controller);
        break;
      case ActiveDialog.unpackArchive:
        modal = ArchiveUnpackModal(controller: controller);
        break;
      case ActiveDialog.attributesModal:
        modal = AttributesPermissionsModal(controller: controller);
        break;
      case ActiveDialog.checksumModal:
        modal = ChecksumModal(controller: controller);
        break;
      case ActiveDialog.remoteConnections:
        modal = RemoteVfsModal(controller: controller);
        break;
      case ActiveDialog.customizeToolbar:
        modal = QuickToolbarCustomizerModal(controller: controller);
        break;
      default:
        modal = _buildMaterialActionDialog(context, controller);
    }

    return Container(
      color: Colors.black54,
      alignment: Alignment.center,
      child: GestureDetector(onTap: () {}, child: modal),
    );
  }

  Widget _buildMaterialActionDialog(
    BuildContext context,
    CommanderController ctrl,
  ) {
    final cs = Theme.of(context).colorScheme;
    final targets = ctrl.getActionTargetPaths();
    String title = '';
    String subtitle = '';
    String primaryLabel = 'Confirm (Enter)';
    IconData leadingIcon = Icons.folder_copy_outlined;
    bool isDestructive = false;
    bool showInput = true;
    bool supportsQueue = false;

    switch (ctrl.activeDialog) {
      case ActiveDialog.copyConfirm:
        leadingIcon = Icons.copy_all_rounded;
        title = 'Copy ${targets.length} item(s) (F5)';
        subtitle = 'Destination directory (APFS clonefile/copyfile):';
        primaryLabel = 'Copy (Enter)';
        supportsQueue = true;
        break;
      case ActiveDialog.moveConfirm:
        leadingIcon = Icons.drive_file_move_rounded;
        title = 'Move / Rename ${targets.length} item(s) (F6)';
        subtitle = 'Destination path:';
        primaryLabel = 'Move (Enter)';
        supportsQueue = true;
        break;
      case ActiveDialog.mkdirPrompt:
        leadingIcon = Icons.create_new_folder_rounded;
        title = 'Create Directory (F7)';
        subtitle = 'Parent: ${ctrl.activeTab.summary.currentPath}';
        primaryLabel = 'Create (Enter)';
        break;
      case ActiveDialog.createFilePrompt:
        leadingIcon = Icons.note_add_rounded;
        title = 'Create & Edit New File (Shift+F4)';
        subtitle =
            'Filename or nested path in ${ctrl.activeTab.summary.currentPath}:';
        primaryLabel = 'Create File (Enter)';
        break;
      case ActiveDialog.deleteConfirm:
        showInput = false;
        isDestructive = true;
        supportsQueue = true;
        leadingIcon = Icons.delete_outline_rounded;
        title = ctrl.deleteUseTrash
            ? 'Move ${targets.length} item(s) to Trash? (F8)'
            : 'Permanently delete ${targets.length} item(s)? (Shift+F8)';
        subtitle =
            targets.take(4).join('\n') +
            (targets.length > 4 ? '\n...and ${targets.length - 4} more' : '');
        primaryLabel = ctrl.deleteUseTrash
            ? 'Move to Trash (Enter)'
            : 'Delete Forever (Enter)';
        break;
      case ActiveDialog.selectPattern:
        leadingIcon = ctrl.patternSelectMode
            ? Icons.checklist_rounded
            : Icons.remove_done_rounded;
        title = ctrl.patternSelectMode
            ? 'Select Files & Folders by Pattern (+)'
            : 'Unselect Files & Folders by Pattern (-)';
        subtitle = 'Wildcard mask(s), e.g. *.dart; *.rs, *config*, or *.*:';
        primaryLabel = ctrl.patternSelectMode
            ? 'Select Matching (Enter)'
            : 'Unselect Matching (Enter)';
        break;
      case ActiveDialog.gotoPath:
        leadingIcon = Icons.directions_rounded;
        title = 'Go to Directory (Cmd+G)';
        subtitle = 'Enter absolute path:';
        primaryLabel = 'Navigate (Enter)';
        break;
      default:
        break;
    }

    return Card(
      elevation: 12,
      color: cs.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Container(
        width: 520,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: isDestructive
                      ? cs.errorContainer
                      : cs.primaryContainer,
                  child: Icon(
                    leadingIcon,
                    color: isDestructive
                        ? cs.onErrorContainer
                        : cs.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              subtitle,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontFamily: 'Menlo',
                color: cs.onSurfaceVariant,
              ),
            ),
            if (showInput) ...[
              const SizedBox(height: 14),
              TextField(
                controller: ctrl.dialogTextController,
                focusNode: ctrl.dialogInputFocusNode,
                autofocus: true,
                style: const TextStyle(fontFamily: 'Menlo', fontSize: 13),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: cs.surfaceContainerLowest,
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onSubmitted: (_) => ctrl.confirmActiveDialog(),
              ),
            ],
            const SizedBox(height: 22),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: ctrl.closeDialog,
                  child: const Text('Cancel (Esc)'),
                ),
                if (supportsQueue) ...[
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: ctrl.queueActiveDialogInBackground,
                    child: const Text('F2 Queue'),
                  ),
                ],
                const SizedBox(width: 10),
                FilledButton(
                  style: isDestructive
                      ? FilledButton.styleFrom(
                          backgroundColor: cs.error,
                          foregroundColor: cs.onError,
                        )
                      : null,
                  onPressed: ctrl.confirmActiveDialog,
                  child: Text(primaryLabel),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
