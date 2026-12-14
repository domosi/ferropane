import 'package:flutter/cupertino.dart';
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
import 'macos_dialogs.dart';
import 'macos_pane_view.dart';

class MacosCommanderShell extends StatelessWidget {
  final CommanderController controller;

  const MacosCommanderShell({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    return CommanderKeyboardScope(
      controller: controller,
      child: CupertinoPageScaffold(
        backgroundColor: p.windowBg,
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final pal = controller.palette;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildTopToolbar(pal),
                    Expanded(child: _buildDualPanes(pal)),
                    BackgroundTransferBar(controller: controller),
                    CommandPromptBar(controller: controller),
                    _buildFunctionKeyBar(pal),
                    _buildStatusBar(pal),
                  ],
                ),
                FileRowContextMenuOverlay(controller: controller),
                MacosDialogOverlay(controller: controller),
                FallbackDragGhostOverlay(controller: controller),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildTopToolbar(TcThemePalette p) {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: p.toolbarBg,
        border: Border(bottom: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        children: [
          Icon(
            CupertinoIcons.square_split_2x1_fill,
            size: 15,
            color: p.semiHighlightedText,
          ),
          const SizedBox(width: 6),
          Text(
            'FerroPane',
            style: TextStyle(
              color: p.fileImportantText,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: GroupedQuickToolbar(controller: controller),
          ),
          const SizedBox(width: 6),
          _buildThemeAndUiDropdowns(p),
        ],
      ),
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
              icon: CupertinoIcons.desktopcomputer,
            ),
            ToolbarDropdownItem(
              value: UiFrameworkMode.material3,
              label: 'Material 3',
              subtitle: 'Google M3 surfaces & chips',
              icon: CupertinoIcons.layers_alt_fill,
            ),
          ],
          onChanged: controller.setUiFramework,
        ),
      ],
    );
  }

  Widget _buildDualPanes(TcThemePalette p) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        const dividerWidth = 6.0;
        final usableWidth = (totalWidth - dividerWidth).clamp(200.0, 10000.0);
        final leftWidth = usableWidth * controller.splitRatio;
        final rightWidth = usableWidth - leftWidth;

        return Row(
          children: [
            SizedBox(
              width: leftWidth,
              child: MacosPaneView(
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
                child: Container(
                  width: dividerWidth,
                  color: p.toolbarBg,
                  alignment: Alignment.center,
                  child: Container(
                    width: 2,
                    height: 36,
                    color: p.dividerColor,
                  ),
                ),
              ),
            ),
            SizedBox(
              width: rightWidth,
              child: MacosPaneView(
                controller: controller,
                side: PaneSide.right,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildFunctionKeyBar(TcThemePalette p) {
    Widget fKeyBtn(
      String keyNum,
      String label,
      VoidCallback onTap, {
      bool isDanger = false,
    }) {
      final badgeColor = isDanger ? p.dangerColor : p.semiHighlightedText;
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Container(
              height: 26,
              decoration: BoxDecoration(
                color: p.paneBgEven,
                borderRadius: BorderRadius.circular(4.5),
                border: Border.all(
                  color: isDanger
                      ? p.dangerColor.withValues(alpha: 0.35)
                      : p.dividerColor,
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: isDanger
                          ? p.dangerColor.withValues(alpha: 0.12)
                          : p.headerBg,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      keyNum,
                      style: TextStyle(
                        color: badgeColor,
                        fontSize: 10.5,
                        fontFamily: 'Menlo',
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: p.fileImportantText,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                      overflow: TextOverflow.ellipsis,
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
      height: 33,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: p.toolbarBg,
        border: Border(top: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        children: [
          fKeyBtn('F2', 'Rename', controller.startInlineRename),
          fKeyBtn('F3', 'View (mmap)', controller.openLister),
          fKeyBtn(
            'F4',
            'Edit ▾',
            () => controller.triggerSmartF4(forcePicker: false),
          ),
          fKeyBtn('F5', 'Copy (APFS)', controller.openCopyDialog),
          fKeyBtn('F6', 'Move', controller.openMoveDialog),
          fKeyBtn('F7', 'MkDir', controller.openMkdirDialog),
          fKeyBtn(
            'F8',
            'Trash',
            () => controller.openDeleteDialog(useTrash: true),
            isDanger: true,
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBar(TcThemePalette p) {
    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 10),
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
                color: p.semiHighlightedText,
                fontSize: 11,
                fontFamily: 'Menlo',
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            'Theme: ${p.id.shortLabel} • Rust Core • macOS UI (⌘U)',
            style: TextStyle(
              color: p.mutedText,
              fontSize: 10.5,
              fontFamily: 'Menlo',
            ),
          ),
        ],
      ),
    );
  }
}
