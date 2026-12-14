import 'package:flutter/material.dart';
import '../../core/models.dart';
import '../../core/theme_palette.dart';
import '../../state/commander_controller.dart';
import '../../state/keyboard_handler.dart';
import '../common/command_prompt_bar.dart';
import '../common/drag_drop_widgets.dart';
import '../common/file_ops_modals.dart';
import '../common/grouped_quick_toolbar.dart';
import '../common/open_with_overlays.dart';
import '../common/toolbar_dropdown.dart';
import 'material_dialogs.dart';
import 'material_pane_view.dart';

class MaterialCommanderShell extends StatelessWidget {
  final CommanderController controller;

  const MaterialCommanderShell({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return CommanderKeyboardScope(
      controller: controller,
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final p = controller.palette;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Scaffold(
                backgroundColor: p.windowBg,
                appBar: _buildMaterialAppBar(context, p),
                body: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _buildDualPanes(context, p)),
                    BackgroundTransferBar(controller: controller),
                    CommandPromptBar(controller: controller),
                    _buildBottomActionBar(context, p),
                    _buildStatusBar(context, p),
                  ],
                ),
              ),
              Material(
                type: MaterialType.transparency,
                child: FileRowContextMenuOverlay(controller: controller),
              ),
              Material(
                type: MaterialType.transparency,
                child: MaterialDialogOverlay(controller: controller),
              ),
              FallbackDragGhostOverlay(controller: controller),
            ],
          );
        },
      ),
    );
  }

  PreferredSizeWidget _buildMaterialAppBar(
    BuildContext context,
    TcThemePalette p,
  ) {
    return AppBar(
      toolbarHeight: 46,
      backgroundColor: p.toolbarBg,
      surfaceTintColor: Colors.transparent,
      titleSpacing: 10,
      title: Row(
        children: [
          Icon(Icons.view_column_rounded, color: p.primaryAccent, size: 20),
          const SizedBox(width: 7),
          Text(
            'FerroPane',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 15,
              color: p.primaryAccent,
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: p.secondaryAccent.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: p.secondaryAccent.withValues(alpha: 0.5),
                width: 1,
              ),
            ),
            child: Text(
              'M3',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: p.secondaryAccent,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GroupedQuickToolbar(controller: controller),
          ),
        ],
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 10),
          child: _buildThemeAndUiDropdowns(p),
        ),
      ],
    );
  }

  Widget _buildThemeAndUiDropdowns(TcThemePalette p) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ToolbarDropdownPicker<TcThemeId>(
          prefixLabel: 'Theme',
          selectedValue: controller.themeId,
          palette: p,
          menuWidth: 195,
          items: [
            for (final t in TcThemeId.values)
              ToolbarDropdownItem<TcThemeId>(
                value: t,
                label: t.shortLabel,
                swatchColor: t.swatch,
              ),
          ],
          onChanged: controller.setTheme,
        ),
        const SizedBox(width: 6),
        ToolbarDropdownPicker<UiFrameworkMode>(
          prefixLabel: 'UI',
          selectedValue: controller.uiFramework,
          palette: p,
          menuWidth: 185,
          items: const [
            ToolbarDropdownItem(
              value: UiFrameworkMode.macos,
              label: 'macOS UI',
              subtitle: 'Cupertino / AppKit style',
              icon: Icons.desktop_mac_rounded,
            ),
            ToolbarDropdownItem(
              value: UiFrameworkMode.material3,
              label: 'Material 3',
              subtitle: 'Google M3 surfaces & chips',
              icon: Icons.layers_rounded,
            ),
          ],
          onChanged: controller.setUiFramework,
        ),
      ],
    );
  }

  Widget _buildDualPanes(BuildContext context, TcThemePalette p) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        const dividerWidth = 8.0;
        final usableWidth = (totalWidth - dividerWidth).clamp(200.0, 10000.0);
        final leftWidth = usableWidth * controller.splitRatio;
        final rightWidth = usableWidth - leftWidth;

        return Row(
          children: [
            SizedBox(
              width: leftWidth,
              child: MaterialPaneView(
                controller: controller,
                side: PaneSide.left,
              ),
            ),
            MouseRegion(
              cursor: SystemMouseCursors.resizeColumn,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragUpdate: (details) {
                  final delta = details.delta.dx / usableWidth;
                  controller.setSplitRatio(controller.splitRatio + delta);
                },
                onDoubleTap: () => controller.setSplitRatio(0.5),
                child: SizedBox(
                  width: dividerWidth,
                  child: Center(
                    child: Container(
                      width: 4,
                      height: 48,
                      decoration: BoxDecoration(
                        color: p.primaryAccent.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              width: rightWidth,
              child: MaterialPaneView(
                controller: controller,
                side: PaneSide.right,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBottomActionBar(BuildContext context, TcThemePalette p) {
    Widget m3KeyButton(
      IconData icon,
      String keyBadge,
      String label,
      Color accent,
      VoidCallback onTap,
    ) {
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3.5, vertical: 5),
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              backgroundColor: p.headerBg,
              foregroundColor: p.fileImportantText,
              side: BorderSide(
                color: accent.withValues(alpha: p.isLight ? 0.35 : 0.45),
                width: 1,
              ),
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            ),
            onPressed: onTap,
            icon: Icon(icon, size: 15, color: accent),
            label: RichText(
              overflow: TextOverflow.ellipsis,
              text: TextSpan(
                style: const TextStyle(fontFamily: 'Menlo', fontSize: 11.5),
                children: [
                  TextSpan(
                    text: '$keyBadge ',
                    style: TextStyle(
                      color: accent,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  TextSpan(
                    text: label,
                    style: TextStyle(
                      color: p.fileImportantText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: p.toolbarBg,
        border: Border(top: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        children: [
          m3KeyButton(
            Icons.edit_rounded,
            'F2',
            'Rename',
            p.secondaryAccent,
            controller.startInlineRename,
          ),
          m3KeyButton(
            Icons.visibility_outlined,
            'F3',
            'View (mmap)',
            p.dirText,
            controller.openLister,
          ),
          m3KeyButton(
            Icons.open_in_new_rounded,
            'F4',
            'Edit ▾',
            p.execText,
            () => controller.triggerSmartF4(forcePicker: false),
          ),
          m3KeyButton(
            Icons.copy_all_rounded,
            'F5',
            'Copy (APFS)',
            p.primaryAccent,
            controller.openCopyDialog,
          ),
          m3KeyButton(
            Icons.drive_file_move_outline,
            'F6',
            'Move',
            p.archiveText,
            controller.openMoveDialog,
          ),
          m3KeyButton(
            Icons.create_new_folder_outlined,
            'F7',
            'MkDir',
            p.codeText,
            controller.openMkdirDialog,
          ),
          m3KeyButton(
            Icons.delete_outline_rounded,
            'F8',
            'Trash',
            p.dangerColor,
            () => controller.openDeleteDialog(useTrash: true),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBar(BuildContext context, TcThemePalette p) {
    return Container(
      height: 23,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: p.windowBg,
        border: Border(top: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              controller.statusBanner,
              style: TextStyle(
                fontFamily: 'Menlo',
                fontSize: 11,
                color: p.semiHighlightedText,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            'Theme: ${p.id.shortLabel} • Rust Core • Material 3 UI (⌘U)',
            style: TextStyle(
              fontFamily: 'Menlo',
              fontSize: 10.5,
              color: p.mutedText,
            ),
          ),
        ],
      ),
    );
  }
}
