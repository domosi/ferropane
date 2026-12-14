import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import '../../core/theme_palette.dart';
import '../../state/commander_controller.dart';

/// Total Commander Interactive Bottom Command-Line Bar + Collapsible Shell Output Drawer.
/// Uses pure Flutter `EditableText` so it renders identically in both `CupertinoApp` and `MaterialApp`
/// without interfering with modal `CupertinoTextField` / `TextField` widget finders.
class CommandPromptBar extends StatelessWidget {
  final CommanderController controller;

  const CommandPromptBar({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final activePath = controller.activeTab.summary.currentPath;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (controller.commandOutputVisible) _buildOutputDrawer(p),
        Container(
          height: 29,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: p.headerBg,
            border: Border(top: BorderSide(color: p.dividerColor, width: 1)),
          ),
          child: Row(
            children: [
              GestureDetector(
                onTap: controller.openGotoPathDialog,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: Text(
                    '$activePath \$',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.semiHighlightedText,
                      fontSize: 11.5,
                      fontFamily: 'Menlo',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: controller.focusCommandPrompt,
                  child: Container(
                    height: 22,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    alignment: Alignment.centerLeft,
                    decoration: BoxDecoration(
                      color: p.paneBgEven,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: controller.commandLineFocusNode.hasFocus
                            ? p.primaryAccent
                            : p.dividerColor.withValues(alpha: 0.8),
                        width: 1,
                      ),
                    ),
                    child: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: controller.commandLineController,
                      builder: (context, val, _) {
                        return Stack(
                          alignment: Alignment.centerLeft,
                          children: [
                            if (val.text.isEmpty)
                              IgnorePointer(
                                child: Text(
                                  'Shell command or cd <dir>  (⌃Enter: insert file • ⌘;: focus • ⌘G: go to path)',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: p.mutedText,
                                    fontSize: 11,
                                    fontFamily: 'Menlo',
                                  ),
                                ),
                              ),
                            EditableText(
                              controller: controller.commandLineController,
                              focusNode: controller.commandLineFocusNode,
                              autofocus: false,
                              style: TextStyle(
                                color: p.fileImportantText,
                                fontSize: 11.5,
                                fontFamily: 'Menlo',
                              ),
                              cursorColor: p.primaryAccent,
                              backgroundCursorColor: p.mutedText,
                              maxLines: 1,
                              onSubmitted: (_) =>
                                  controller.executeBottomCommand(),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _miniBtn(
                p: p,
                label: '+File (⌃↵)',
                accent: p.semiHighlightedText,
                onTap: () => controller.insertFocusedIntoCommandPrompt(
                  fullPath: false,
                ),
              ),
              const SizedBox(width: 4),
              _miniBtn(
                p: p,
                label: controller.isCommandRunning ? '...' : 'Run ↵',
                accent: p.execText,
                onTap: controller.executeBottomCommand,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOutputDrawer(TcThemePalette p) {
    final code = controller.lastCommandExitCode ?? 0;
    final ok = code == 0;

    return Container(
      constraints: const BoxConstraints(maxHeight: 165),
      decoration: BoxDecoration(
        color: p.windowBg,
        border: Border(
          top: BorderSide(
            color: ok ? p.execText : p.dangerColor,
            width: 1.5,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            color: p.toolbarBg,
            child: Row(
              children: [
                Text(
                  ok
                      ? '✓ \$ ${controller.lastExecutedCommand} (exit 0)'
                      : '✗ \$ ${controller.lastExecutedCommand} (exit $code)',
                  style: TextStyle(
                    color: ok ? p.execText : p.dangerColor,
                    fontSize: 11,
                    fontFamily: 'Menlo',
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                _miniBtn(
                  p: p,
                  label: '📋 Copy',
                  accent: p.primaryAccent,
                  onTap: () {
                    Clipboard.setData(
                      ClipboardData(text: controller.lastCommandOutput),
                    );
                  },
                ),
                const SizedBox(width: 5),
                _miniBtn(
                  p: p,
                  label: 'Terminal',
                  accent: p.execText,
                  onTap: controller.openTerminalInActivePane,
                ),
                const SizedBox(width: 5),
                _miniBtn(
                  p: p,
                  label: '✕ Esc',
                  accent: p.mutedText,
                  onTap: controller.dismissCommandOutput,
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Text(
                controller.lastCommandOutput,
                style: TextStyle(
                  color: p.fileImportantText,
                  fontSize: 11,
                  height: 1.35,
                  fontFamily: 'Menlo',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniBtn({
    required TcThemePalette p,
    required String label,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: accent.withValues(alpha: 0.55), width: 1),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: accent,
            fontSize: 10,
            fontFamily: 'Menlo',
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
