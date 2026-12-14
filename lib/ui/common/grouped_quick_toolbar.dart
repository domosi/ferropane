import 'package:flutter/cupertino.dart';
import '../../core/models.dart';
import '../../core/native_macos.dart';
import '../../core/quick_commands.dart';
import '../../core/theme_palette.dart';
import '../../state/commander_controller.dart';

class SplitMenuEntry {
  final String label;
  final String? shortcut;
  final IconData? icon;
  final bool isDividerAbove;
  final bool checked;
  final VoidCallback? onTap;

  const SplitMenuEntry({
    required this.label,
    this.shortcut,
    this.icon,
    this.isDividerAbove = false,
    this.checked = false,
    required this.onTap,
  });
}

/// Option 1 Grouped Segmented Quick Toolbar:
/// - Automatically clusters adjacent quick items by semantic category (`Navigate`,
///   `Find & Select`, `Compare & Sync`, `Files, Archive & Tools`, `View & Panels`).
/// - Uses clean neutral surface chrome; reserves bright accent background strictly
///   for active toggles/states.
/// - Provides split `▾` dropdown menus on `Remote`, `Select`, `Pack`, and `Tools`.
/// - Includes a 1-click `+ Pins` customizer trigger so the user decides exactly
///   which commands appear in the Quick Section.
class GroupedQuickToolbar extends StatefulWidget {
  final CommanderController controller;

  const GroupedQuickToolbar({super.key, required this.controller});

  @override
  State<GroupedQuickToolbar> createState() => _GroupedQuickToolbarState();
}

class _GroupedQuickToolbarState extends State<GroupedQuickToolbar> {
  String? _openSplitMenuId;
  final Map<String, LayerLink> _links = <String, LayerLink>{};
  final OverlayPortalController _portalController = OverlayPortalController();
  final Object _tapRegionGroup = Object();

  LayerLink _linkFor(String id) => _links.putIfAbsent(id, LayerLink.new);

  void _toggleSplitMenu(String id) {
    if (_openSplitMenuId == id && _portalController.isShowing) {
      _closeSplitMenu();
      return;
    }
    _openSplitMenuId = id;
    if (!_portalController.isShowing) {
      _portalController.show();
    }
    setState(() {});
  }

  void _closeSplitMenu() {
    _openSplitMenuId = null;
    if (_portalController.isShowing) {
      _portalController.hide();
    }
    if (mounted) {
      setState(() {});
    }
  }

  List<List<QuickCommandDef>> _buildClusters(List<QuickCommandDef> items) {
    final clusters = <List<QuickCommandDef>>[];
    for (final item in items) {
      if (clusters.isEmpty || clusters.last.last.group != item.group) {
        clusters.add(<QuickCommandDef>[item]);
      } else {
        clusters.last.add(item);
      }
    }
    return clusters;
  }

  List<SplitMenuEntry> _entriesForSplitMenu(
    CommanderController ctrl,
    SplitMenuKind kind,
  ) {
    switch (kind) {
      case SplitMenuKind.remote:
        final entries = <SplitMenuEntry>[
          SplitMenuEntry(
            label: 'Remote Connection Manager…',
            shortcut: '⌘K',
            icon: CupertinoIcons.cloud_fill,
            onTap: ctrl.openRemoteConnectionsModal,
          ),
        ];
        if (ctrl.vfsProfiles.isNotEmpty) {
          for (int i = 0; i < ctrl.vfsProfiles.length; i++) {
            final prof = ctrl.vfsProfiles[i];
            entries.add(
              SplitMenuEntry(
                label:
                    '${prof.name} (${remoteProtocolBadge(prof.protocol)})',
                shortcut: 'Connect',
                icon: CupertinoIcons.bolt_horizontal_circle_fill,
                isDividerAbove: i == 0,
                onTap: () =>
                    ctrl.connectVfsProfile(prof, side: ctrl.activeSide),
              ),
            );
          }
        }
        final clouds = NativeMacosBridge.discoverCloudStorageDrives();
        if (clouds.isNotEmpty) {
          for (int i = 0; i < clouds.length; i++) {
            final d = clouds[i];
            entries.add(
              SplitMenuEntry(
                label: d.label,
                shortcut: 'Cloud',
                icon: CupertinoIcons.cloud,
                isDividerAbove: i == 0,
                onTap: () => ctrl.navigateToPath(d.path),
              ),
            );
          }
        }
        if (ctrl.hasActiveRemoteEditSessions) {
          entries.add(
            SplitMenuEntry(
              label: 'Sync Modified F4 Remote Edits',
              shortcut: 'Upload',
              icon: CupertinoIcons.cloud_upload_fill,
              isDividerAbove: true,
              onTap: ctrl.syncModifiedRemoteEdits,
            ),
          );
        }
        if (ctrl.activeTab.isRemoteVfs) {
          entries.add(
            SplitMenuEntry(
              label: 'Disconnect Active Remote Pane',
              shortcut: '⏏',
              icon: CupertinoIcons.eject_fill,
              isDividerAbove: !ctrl.hasActiveRemoteEditSessions,
              onTap: ctrl.disconnectRemotePane,
            ),
          );
        }
        return entries;

      case SplitMenuKind.select:
        return <SplitMenuEntry>[
          SplitMenuEntry(
            label: 'Select by Wildcard Pattern…',
            shortcut: '+',
            icon: CupertinoIcons.plus_square_fill,
            onTap: () => ctrl.openSelectPatternDialog(select: true),
          ),
          SplitMenuEntry(
            label: 'Unselect by Wildcard Pattern…',
            shortcut: '−',
            icon: CupertinoIcons.minus_square_fill,
            onTap: () => ctrl.openSelectPatternDialog(select: false),
          ),
          SplitMenuEntry(
            label: 'Invert Selection (All)',
            shortcut: '*',
            icon: CupertinoIcons.arrow_2_squarepath,
            isDividerAbove: true,
            onTap: () => ctrl.invertSelection(includeDirs: true),
          ),
          SplitMenuEntry(
            label: 'Select Same Extension',
            shortcut: '⌥=',
            icon: CupertinoIcons.tag_fill,
            onTap: () => ctrl.selectSameExtension(select: true),
          ),
          SplitMenuEntry(
            label: 'Unselect Same Extension',
            shortcut: '⌥−',
            icon: CupertinoIcons.tag,
            onTap: () => ctrl.selectSameExtension(select: false),
          ),
          SplitMenuEntry(
            label: 'Select All Items',
            shortcut: '⌘A',
            icon: CupertinoIcons.checkmark_square_fill,
            isDividerAbove: true,
            onTap: () => ctrl.selectAll(true),
          ),
          SplitMenuEntry(
            label: 'Clear Selection',
            shortcut: '⇧⌘A',
            icon: CupertinoIcons.xmark_square,
            onTap: () => ctrl.selectAll(false),
          ),
          SplitMenuEntry(
            label: 'Save Selection to Memory',
            icon: CupertinoIcons.tray_arrow_down_fill,
            isDividerAbove: true,
            onTap: ctrl.saveCurrentSelectionToMemory,
          ),
          SplitMenuEntry(
            label: 'Restore Saved Selection',
            shortcut: '⌥/',
            icon: CupertinoIcons.arrow_counterclockwise,
            onTap: ctrl.restoreSelectionFromMemory,
          ),
        ];

      case SplitMenuKind.archive:
        return <SplitMenuEntry>[
          SplitMenuEntry(
            label: 'Pack Selected (.zip / .7z / .tar)…',
            shortcut: '⌥F5',
            icon: CupertinoIcons.archivebox_fill,
            onTap: ctrl.openPackArchiveDialog,
          ),
          SplitMenuEntry(
            label: 'Unpack Archive to Target Pane…',
            shortcut: '⌥F9',
            icon: CupertinoIcons.tray_arrow_up_fill,
            onTap: ctrl.openUnpackArchiveDialog,
          ),
          SplitMenuEntry(
            label: 'Create New Empty File…',
            shortcut: '⇧F4',
            icon: CupertinoIcons.doc_text_fill,
            isDividerAbove: true,
            onTap: ctrl.openCreateFileDialog,
          ),
          SplitMenuEntry(
            label: 'Create New Folder…',
            shortcut: 'F7',
            icon: CupertinoIcons.folder_badge_plus,
            onTap: ctrl.openMkdirDialog,
          ),
        ];

      case SplitMenuKind.tools:
        return <SplitMenuEntry>[
          SplitMenuEntry(
            label: 'Permissions, chmod & Quarantine…',
            shortcut: '⌘I',
            icon: CupertinoIcons.lock_shield_fill,
            onTap: ctrl.openAttributesModal,
          ),
          SplitMenuEntry(
            label: 'Checksums (CRC32 / MD5 / SHA-256)…',
            shortcut: '⇧⌘K',
            icon: CupertinoIcons.number_square_fill,
            onTap: ctrl.openChecksumModal,
          ),
          SplitMenuEntry(
            label: 'Calculate All Folder Sizes',
            shortcut: '⌃L',
            icon: CupertinoIcons.chart_pie_fill,
            onTap: ctrl.calculateAllFolderSizes,
          ),
          SplitMenuEntry(
            label: 'Flat Branch View (All Subfiles)',
            shortcut: '⌃B',
            icon: CupertinoIcons.arrow_branch,
            checked: ctrl.activeTab.summary.branchView,
            isDividerAbove: true,
            onTap: () => ctrl.toggleBranchView(),
          ),
          SplitMenuEntry(
            label: 'macOS Quick Look Preview',
            shortcut: '⌘Y',
            icon: CupertinoIcons.eye,
            onTap: ctrl.triggerQuickLook,
          ),
          SplitMenuEntry(
            label: 'Reveal in macOS Finder',
            icon: CupertinoIcons.folder_open,
            isDividerAbove: true,
            onTap: ctrl.revealFocusedInFinder,
          ),
          SplitMenuEntry(
            label: 'Open Terminal in Active Folder',
            icon: CupertinoIcons.chevron_right_2,
            onTap: ctrl.openTerminalInActivePane,
          ),
          SplitMenuEntry(
            label: 'Focus Bottom Command Prompt',
            shortcut: '⌘;',
            icon: CupertinoIcons.greaterthan_square_fill,
            onTap: ctrl.focusCommandPrompt,
          ),
          SplitMenuEntry(
            label: 'Default Open & F4 Edit Apps…',
            shortcut: '⌘,',
            icon: CupertinoIcons.slider_horizontal_3,
            isDividerAbove: true,
            onTap: ctrl.openDefaultAppsModal,
          ),
          SplitMenuEntry(
            label: 'Customize Quick Toolbar…',
            shortcut: '⌥⌘T',
            icon: CupertinoIcons.square_grid_2x2_fill,
            onTap: ctrl.openCustomizeToolbarModal,
          ),
        ];

      case SplitMenuKind.none:
        return const <SplitMenuEntry>[];
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final p = ctrl.palette;
    final clusters = _buildClusters(ctrl.activeQuickCommands);

    return OverlayPortal(
      controller: _portalController,
      overlayChildBuilder: (context) => _buildSplitMenuOverlay(ctrl, p),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int cIdx = 0; cIdx < clusters.length; cIdx++) ...[
              if (cIdx > 0) const SizedBox(width: 5),
              _buildClusterBox(ctrl, p, clusters[cIdx]),
            ],
            if (ctrl.hasActiveRemoteEditSessions) ...[
              const SizedBox(width: 5),
              _buildSyncF4Badge(ctrl, p),
            ],
            const SizedBox(width: 5),
            _buildCustomizePinButton(ctrl, p),
          ],
        ),
      ),
    );
  }

  Widget _buildClusterBox(
    CommanderController ctrl,
    TcThemePalette p,
    List<QuickCommandDef> cluster,
  ) {
    return Container(
      height: 27,
      decoration: BoxDecoration(
        color: p.windowBg.withValues(alpha: p.isLight ? 0.75 : 0.65),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: p.dividerColor, width: 1),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int i = 0; i < cluster.length; i++) ...[
              if (i > 0)
                Container(width: 1, height: 17, color: p.dividerColor),
              _buildCommandSegment(ctrl, p, cluster[i]),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCommandSegment(
    CommanderController ctrl,
    TcThemePalette p,
    QuickCommandDef cmd,
  ) {
    final active = cmd.isActive?.call(ctrl) ?? false;
    final menuOpen = _openSplitMenuId == cmd.id && _portalController.isShowing;
    final hasSplit = cmd.splitMenu != SplitMenuKind.none;
    // Pure menu launchers (`select_menu`, `tools_menu`) open dropdown on primary tap;
    // Hybrid buttons (`remote`, `pack`) fire primary action on label tap and open dropdown on `▾` tap.
    final isPureDropdownLauncher =
        cmd.id == 'select_menu' || cmd.id == 'tools_menu';

    final bgColor = active
        ? p.primaryAccent
        : (menuOpen
              ? p.primaryAccent.withValues(alpha: 0.18)
              : const Color(0x00000000));
    final fgColor = active
        ? p.cursorActiveText
        : (menuOpen ? p.primaryAccent : p.fileImportantText);
    final iconColor = active
        ? p.cursorActiveText
        : (menuOpen ? p.primaryAccent : p.semiHighlightedText);

    Widget segment = Container(
      height: 27,
      color: bgColor,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (isPureDropdownLauncher) {
                _toggleSplitMenu(cmd.id);
              } else {
                _closeSplitMenu();
                cmd.onTrigger(ctrl);
              }
            },
            child: Padding(
              padding: EdgeInsets.only(
                left: 5.5,
                right: hasSplit && !isPureDropdownLauncher ? 3.5 : 5.5,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(cmd.icon, size: 11.5, color: iconColor),
                  const SizedBox(width: 3.5),
                  Text(
                    cmd.label,
                    style: TextStyle(
                      color: fgColor,
                      fontSize: 11.0,
                      fontWeight: active || menuOpen
                          ? FontWeight.w700
                          : FontWeight.w600,
                    ),
                  ),
                  if (isPureDropdownLauncher) ...[
                    const SizedBox(width: 2.5),
                    Text(
                      menuOpen ? '▴' : '▾',
                      style: TextStyle(
                        color: active ? p.cursorActiveText : p.mutedText,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (hasSplit && !isPureDropdownLauncher)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _toggleSplitMenu(cmd.id),
              child: Container(
                height: 27,
                padding: const EdgeInsets.symmetric(horizontal: 3.5),
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: active
                          ? p.cursorActiveText.withValues(alpha: 0.25)
                          : p.dividerColor.withValues(alpha: 0.7),
                      width: 0.8,
                    ),
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  menuOpen ? '▴' : '▾',
                  style: TextStyle(
                    color: active ? p.cursorActiveText : p.mutedText,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    if (menuOpen) {
      segment = TapRegion(
        groupId: _tapRegionGroup,
        child: segment,
      );
    }

    if (hasSplit) {
      segment = CompositedTransformTarget(
        link: _linkFor(cmd.id),
        child: segment,
      );
    }
    return segment;
  }

  Widget _buildSyncF4Badge(CommanderController ctrl, TcThemePalette p) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        _closeSplitMenu();
        ctrl.syncModifiedRemoteEdits();
      },
      child: Container(
        height: 27,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: p.execText.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: p.execText, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CupertinoIcons.cloud_upload_fill, size: 12.5, color: p.execText),
            const SizedBox(width: 4.5),
            Text(
              'Sync F4',
              style: TextStyle(
                color: p.fileImportantText,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCustomizePinButton(CommanderController ctrl, TcThemePalette p) {
    final active = ctrl.activeDialog == ActiveDialog.customizeToolbar;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        _closeSplitMenu();
        ctrl.openCustomizeToolbarModal();
      },
      child: Container(
        height: 27,
        padding: const EdgeInsets.symmetric(horizontal: 7.5),
        decoration: BoxDecoration(
          color: active
              ? p.primaryAccent
              : p.windowBg.withValues(alpha: p.isLight ? 0.75 : 0.65),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: active ? p.primaryAccent : p.dividerColor,
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              CupertinoIcons.square_grid_2x2_fill,
              size: 12,
              color: active ? p.cursorActiveText : p.semiHighlightedText,
            ),
            const SizedBox(width: 4),
            Text(
              'Pins',
              style: TextStyle(
                color: active ? p.cursorActiveText : p.fileImportantText,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSplitMenuOverlay(CommanderController ctrl, TcThemePalette p) {
    final openId = _openSplitMenuId;
    final def = openId != null ? QuickCommandsCatalog.byId[openId] : null;
    if (openId == null || def == null || def.splitMenu == SplitMenuKind.none) {
      return const SizedBox.shrink();
    }
    final entries = _entriesForSplitMenu(ctrl, def.splitMenu);

    return Stack(
      children: [
        CompositedTransformFollower(
          link: _linkFor(openId),
          targetAnchor: Alignment.bottomLeft,
          followerAnchor: Alignment.topLeft,
          offset: const Offset(0, 5),
          child: TapRegion(
            groupId: _tapRegionGroup,
            onTapOutside: (_) => _closeSplitMenu(),
            child: Container(
              width: 268,
              padding: const EdgeInsets.symmetric(vertical: 5),
            decoration: BoxDecoration(
              color: p.toolbarBg,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: p.activeBorder, width: 1.2),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x99000000),
                  blurRadius: 18,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in entries) ...[
                  if (item.isDividerAbove)
                    Container(
                      height: 1,
                      margin: const EdgeInsets.symmetric(
                        vertical: 4,
                        horizontal: 8,
                      ),
                      color: p.dividerColor,
                    ),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      _closeSplitMenu();
                      item.onTap?.call();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        color: item.checked
                            ? p.primaryAccent.withValues(alpha: 0.16)
                            : const Color(0x00000000),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        children: [
                          if (item.icon != null) ...[
                            Icon(
                              item.icon,
                              size: 13.5,
                              color: item.checked
                                  ? p.primaryAccent
                                  : p.semiHighlightedText,
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              item.checked ? '✓ ${item.label}' : item.label,
                              style: TextStyle(
                                color: item.checked
                                    ? p.primaryAccent
                                    : p.fileImportantText,
                                fontSize: 12,
                                fontWeight: item.checked
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (item.shortcut != null &&
                              item.shortcut!.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Text(
                              item.shortcut!,
                              style: TextStyle(
                                color: p.mutedText,
                                fontSize: 10.5,
                                fontFamily: 'Menlo',
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          ),
        ),
      ],
    );
  }
}
