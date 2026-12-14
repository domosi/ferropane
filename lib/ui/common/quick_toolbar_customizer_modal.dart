import 'package:flutter/cupertino.dart';
import '../../core/quick_commands.dart';
import '../../core/theme_palette.dart';
import '../../state/commander_controller.dart';

class QuickToolbarCustomizerModal extends StatelessWidget {
  final CommanderController controller;

  const QuickToolbarCustomizerModal({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final activeItems = controller.activeQuickCommands;

    return Container(
      width: 820,
      constraints: const BoxConstraints(maxWidth: 820, maxHeight: 545),
      decoration: BoxDecoration(
        color: p.toolbarBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.primaryAccent, width: 1.5),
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
          _buildHeader(p),
          Flexible(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 300,
                  child: _buildActiveOrderList(p, activeItems),
                ),
                Container(width: 1, color: p.dividerColor),
                Expanded(
                  child: _buildCatalogGrid(p),
                ),
              ],
            ),
          ),
          _buildFooter(p, activeItems.length),
        ],
      ),
    );
  }

  Widget _buildHeader(TcThemePalette p) {
    Widget presetBtn(String label, List<String> ids) {
      return GestureDetector(
        onTap: () =>
            controller.applyQuickToolbarPreset(ids, label: label),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: p.paneBgEven,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: p.dividerColor, width: 1),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: p.semiHighlightedText,
              fontSize: 11,
              fontFamily: 'Menlo',
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      decoration: BoxDecoration(
        color: p.headerBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(10.5)),
        border: Border(bottom: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        children: [
          Icon(
            CupertinoIcons.square_grid_2x2_fill,
            size: 16,
            color: p.primaryAccent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Customize Quick Toolbar Section',
              style: TextStyle(
                color: p.fileImportantText,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 6),
          presetBtn('Recommended', kDefaultQuickToolbarIds),
          const SizedBox(width: 5),
          presetBtn('Compact', kCompactQuickToolbarIds),
          const SizedBox(width: 5),
          presetBtn('Full TC', kPowerTcQuickToolbarIds),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: controller.closeDialog,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: p.primaryAccent,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'Done (Esc)',
                style: TextStyle(
                  color: p.cursorActiveText,
                  fontSize: 11,
                  fontFamily: 'Menlo',
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveOrderList(
    TcThemePalette p,
    List<QuickCommandDef> activeItems,
  ) {
    return ListView(
      padding: const EdgeInsets.all(10),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6, left: 2),
          child: Text(
            'ACTIVE QUICK BAR ORDER (${activeItems.length})',
            style: TextStyle(
              color: p.mutedText,
              fontSize: 10,
              fontFamily: 'Menlo',
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
            ),
          ),
        ),
        for (int i = 0; i < activeItems.length; i++)
          _buildActiveOrderRow(
            p,
            activeItems[i],
            i,
            activeItems.length,
            prevGroup: i > 0 ? activeItems[i - 1].group : null,
          ),
      ],
    );
  }

  Widget _buildActiveOrderRow(
    TcThemePalette p,
    QuickCommandDef item,
    int index,
    int total, {
    QuickClusterGroup? prevGroup,
  }) {
    final startsNewCluster = prevGroup == null || prevGroup != item.group;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (startsNewCluster)
          Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : 7, bottom: 3, left: 2),
            child: Text(
              '▾ ${item.group.title}',
              style: TextStyle(
                color: p.primaryAccent,
                fontSize: 10,
                fontFamily: 'Menlo',
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        Container(
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: p.paneBgEven,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: p.dividerColor, width: 1),
          ),
          child: Row(
            children: [
              Icon(item.icon, size: 13, color: p.primaryAccent),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  item.splitMenu != SplitMenuKind.none
                      ? '${item.label} ▾'
                      : item.label,
                  style: TextStyle(
                    color: p.fileImportantText,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              _iconOrderBtn(
                p: p,
                label: '▲',
                enabled: index > 0,
                onTap: () => controller.moveQuickToolbarItem(item.id, -1),
              ),
              const SizedBox(width: 3),
              _iconOrderBtn(
                p: p,
                label: '▼',
                enabled: index + 1 < total,
                onTap: () => controller.moveQuickToolbarItem(item.id, 1),
              ),
              const SizedBox(width: 4),
              GestureDetector(
                onTap: () => controller.toggleQuickToolbarItem(item.id),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: p.dangerColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Icon(
                    CupertinoIcons.xmark,
                    size: 11,
                    color: p.dangerColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _iconOrderBtn({
    required TcThemePalette p,
    required String label,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.35,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
          decoration: BoxDecoration(
            color: p.headerBg,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: p.dividerColor, width: 1),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: p.semiHighlightedText,
              fontSize: 9.5,
              fontFamily: 'Menlo',
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCatalogGrid(TcThemePalette p) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        for (final grp in QuickClusterGroup.values) ...[
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 6, left: 2),
            child: Text(
              grp.title.toUpperCase(),
              style: TextStyle(
                color: p.mutedText,
                fontSize: 10,
                fontFamily: 'Menlo',
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
              ),
            ),
          ),
          for (final cmd
              in QuickCommandsCatalog.all.where((c) => c.group == grp))
            _buildCatalogRow(p, cmd),
          const SizedBox(height: 6),
        ],
      ],
    );
  }

  Widget _buildCatalogRow(TcThemePalette p, QuickCommandDef cmd) {
    final enabled = controller.isQuickToolbarItemEnabled(cmd.id);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => controller.toggleQuickToolbarItem(cmd.id),
      child: Container(
        margin: const EdgeInsets.only(bottom: 5),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: enabled
              ? p.primaryAccent.withValues(alpha: 0.13)
              : p.paneBgEven,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: enabled ? p.primaryAccent : p.dividerColor,
            width: enabled ? 1.3 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(
              enabled
                  ? CupertinoIcons.checkmark_square_fill
                  : CupertinoIcons.square,
              size: 16,
              color: enabled ? p.primaryAccent : p.mutedText,
            ),
            const SizedBox(width: 8),
            Icon(
              cmd.icon,
              size: 14,
              color: enabled ? p.primaryAccent : p.semiHighlightedText,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          cmd.label,
                          style: TextStyle(
                            color: p.fileImportantText,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (cmd.splitMenu != SplitMenuKind.none) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: p.headerBg,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: p.primaryAccent.withValues(alpha: 0.6),
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            '▾ Split Menu',
                            style: TextStyle(
                              color: p.primaryAccent,
                              fontSize: 9.5,
                              fontFamily: 'Menlo',
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 1.5),
                  Text(
                    cmd.description,
                    style: TextStyle(color: p.mutedText, fontSize: 10.5),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (cmd.shortcut.isNotEmpty) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: p.headerBg,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: p.dividerColor, width: 1),
                ),
                child: Text(
                  cmd.shortcut,
                  style: TextStyle(
                    color: p.semiHighlightedText,
                    fontSize: 10,
                    fontFamily: 'Menlo',
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFooter(TcThemePalette p, int count) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: p.footerBg,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(10.5)),
        border: Border(top: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$count command(s) pinned • Adjacent items in the same category join automatically into clusters',
              style: TextStyle(
                color: p.mutedText,
                fontSize: 10.5,
                fontFamily: 'Menlo',
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '⌥⌘T',
            style: TextStyle(
              color: p.primaryAccent,
              fontSize: 10.5,
              fontFamily: 'Menlo',
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
