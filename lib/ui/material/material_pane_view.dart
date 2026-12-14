import 'package:flutter/material.dart';
import '../../core/models.dart';
import '../../core/theme_palette.dart';
import '../../state/commander_controller.dart';
import '../common/drag_drop_widgets.dart';
import '../common/file_search_modal.dart';
import '../common/quick_view_pane.dart';
import '../common/tree_depth_widgets.dart';

class MaterialPaneView extends StatelessWidget {
  final CommanderController controller;
  final PaneSide side;

  const MaterialPaneView({
    super.key,
    required this.controller,
    required this.side,
  });

  bool get isActive => controller.activeSide == side;
  PaneTabController get tab => controller.tabFor(side);

  @override
  Widget build(BuildContext context) {
    if (controller.isPaneShowingQuickView(side)) {
      return Padding(
        padding: const EdgeInsets.all(5),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: QuickViewPane(controller: controller),
        ),
      );
    }
    final p = controller.palette;
    final summary = tab.summary;
    final paneDropHover = controller.dropHoverForPane(side);
    final borderColor = paneDropHover != null
        ? resolveDropHoverColor(p, paneDropHover)
        : (isActive
              ? p.activeBorder.withValues(alpha: p.isLight ? 0.85 : 0.45)
              : p.inactiveBorder);
    final borderWidth = paneDropHover != null ? 2.4 : (isActive ? 1.2 : 1.0);
    final sideTitle = side == PaneSide.left ? 'Left Pane' : 'Right Pane';

    return FerroDropZone(
      controller: controller,
      zoneId: 'pane:${side.name}',
      side: side,
      kind: DropTargetKind.pane,
      targetDirPath: summary.currentPath,
      label: '$sideTitle (${tab.title})',
      isReadOnlyArchive: tab.isInsideArchive,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => controller.setActiveSide(side),
        child: Card(
          margin: const EdgeInsets.all(5),
          elevation: paneDropHover != null ? 4 : (isActive ? 1 : 0),
          surfaceTintColor: Colors.transparent,
          color: p.paneBgEven,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: borderColor, width: borderWidth),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildMaterialTabBar(context, p),
              _buildMaterialPathHeader(context, p, summary),
              _buildMaterialColumnHeaders(context, p, summary),
              if (tab.isLoadingRemote) _buildMaterialRemoteLoadingStrip(p),
              Expanded(
                child: _buildMaterialFileList(
                  context,
                  p,
                  summary,
                  paneDropHover,
                ),
              ),
              if (isActive && controller.typeAheadQuery.isNotEmpty)
                TypeAheadJumpBar(controller: controller),
              if (isActive &&
                  (controller.filterBarVisible ||
                      summary.filterQuery.isNotEmpty))
                _buildMaterialFilterBar(context, p, summary),
              _buildMaterialFooter(context, p, summary),
            ],
          ),
        ),
      ),
    );
  }

  IconData _iconForTabPath(String path, bool isArchive) {
    if (isArchive) return Icons.folder_zip_rounded;
    if (isRemoteVfsUri(path)) return Icons.cloud_rounded;
    final lower = path.toLowerCase();
    if (lower.endsWith('/downloads')) return Icons.download_rounded;
    if (lower.endsWith('/desktop')) return Icons.desktop_mac_rounded;
    if (lower.endsWith('/documents')) return Icons.description_rounded;
    if (lower == '/applications') return Icons.apps_rounded;
    if (lower.startsWith('/volumes')) return Icons.storage_rounded;
    if (lower.split('/').where((s) => s.isNotEmpty).length <= 2) {
      return Icons.home_rounded;
    }
    return Icons.folder_rounded;
  }

  Widget _buildMaterialTabBar(BuildContext context, TcThemePalette p) {
    final tabs = controller.tabsFor(side);
    final activeIdx = controller.activeTabIndexFor(side);
    final activeSurface = isActive ? p.headerBg : p.paneBgEven;

    return Container(
      height: 46,
      padding: const EdgeInsets.only(left: 6, right: 4, top: 4),
      color: p.windowBg,
      child: Row(
        children: [
          Expanded(
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: tabs.length,
              itemBuilder: (context, idx) {
                final t = tabs[idx];
                final selected = idx == activeIdx;
                final tabIcon = _iconForTabPath(
                  t.displayPath,
                  t.isInsideArchive,
                );
                final tabAccent = selected && isActive
                    ? p.primaryAccent
                    : p.mutedText.withValues(alpha: 0.4);

                return FerroDropZone(
                  controller: controller,
                  zoneId: 'tab:${side.name}:$idx',
                  side: side,
                  kind: DropTargetKind.tab,
                  targetDirPath: t.summary.currentPath,
                  label: 'Tab ${idx + 1} (${t.title})',
                  isReadOnlyArchive: t.isInsideArchive,
                  tabIndex: idx,
                  builder: (context, tabHover, _) {
                    final hoverColor = tabHover != null
                        ? resolveDropHoverColor(p, tabHover)
                        : null;
                    final bSide = BorderSide(
                      color: hoverColor ?? p.dividerColor,
                      width: hoverColor != null ? 1.6 : 1.0,
                    );
                    return Opacity(
                      opacity: (selected || hoverColor != null) ? 1.0 : 0.72,
                      child: InkWell(
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(10),
                        ),
                        onTap: () => controller.selectTab(side, idx),
                        child: Container(
                          constraints: const BoxConstraints(
                            minWidth: 140,
                            maxWidth: 240,
                          ),
                          margin: const EdgeInsets.only(right: 4),
                          decoration: BoxDecoration(
                            color: hoverColor != null
                                ? hoverColor.withValues(alpha: 0.18)
                                : (selected ? activeSurface : p.footerBg),
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(10),
                            ),
                            border: Border(
                              top: bSide,
                              left: bSide,
                              right: bSide,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(9),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Container(
                                  height: 2.5,
                                  color: hoverColor ??
                                      (selected
                                          ? tabAccent
                                          : Colors.transparent),
                                ),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: p.paneBgOdd,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: p.dividerColor,
                                          width: 0.8,
                                        ),
                                      ),
                                      child: Text(
                                        '${idx + 1}',
                                        style: TextStyle(
                                          fontFamily: 'Menlo',
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: selected
                                              ? p.semiHighlightedText
                                              : p.mutedText,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Icon(
                                      tabIcon,
                                      size: 15,
                                      color: selected ? p.dirIcon : p.mutedText,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  t.title,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: selected
                                                        ? FontWeight.w600
                                                        : FontWeight.w400,
                                                    color: selected
                                                        ? p.fileImportantText
                                                        : p.semiHighlightedText,
                                                  ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                              const SizedBox(width: 5),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 5,
                                                      vertical: 0.5,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: p.paneBgOdd,
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  '${t.itemCount}',
                                                  style: TextStyle(
                                                    fontFamily: 'Menlo',
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: p.mutedText,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          Text(
                                            t.parentContextLabel,
                                            style: TextStyle(
                                              fontFamily: 'Menlo',
                                              fontSize: 9.5,
                                              color: p.mutedText,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (tabs.length > 1) ...[
                                      const SizedBox(width: 6),
                                      InkWell(
                                        onTap: () =>
                                            controller.closeTab(side, idx),
                                        child: Icon(
                                          Icons.close_rounded,
                                          size: 13,
                                          color: p.mutedText,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
                  },
                );
              },
            ),
          ),
          IconButton(
            tooltip: 'New Tab (Cmd+T)',
            visualDensity: VisualDensity.compact,
            icon: Icon(
              Icons.add_circle_outline_rounded,
              size: 17,
              color: p.semiHighlightedText,
            ),
            onPressed: () => controller.addNewTab(side: side),
          ),
        ],
      ),
    );
  }

  Widget _buildMaterialPathHeader(
    BuildContext context,
    TcThemePalette p,
    PaneSummaryModel summary,
  ) {
    final isRemote = tab.isRemoteVfs;
    String rootTargetPath = '/';
    String rootLabel = '/';
    List<String> segments;
    if (isRemote) {
      final raw = tab.displayPath;
      final schemeIdx = raw.indexOf('://');
      final rest = raw.substring(schemeIdx + 3);
      final slashIdx = rest.indexOf('/');
      final profileId = slashIdx < 0 ? rest : rest.substring(0, slashIdx);
      final scheme = raw.substring(0, schemeIdx);
      rootTargetPath = '$scheme://$profileId/';
      rootLabel = '☁ ${remoteProtocolBadge(scheme)}:$profileId';
      final remPath = slashIdx < 0 ? '' : rest.substring(slashIdx + 1);
      segments = remPath.split('/').where((s) => s.isNotEmpty).toList();
    } else {
      segments = tab.displayPath
          .split('/')
          .where((s) => s.isNotEmpty)
          .toList();
    }
    final sideLabel = side == PaneSide.left ? 'LEFT' : 'RIGHT';

    return LayoutBuilder(
      builder: (context, barConstraints) {
        final showVolume = !isRemote && barConstraints.maxWidth >= 560;
        return Container(
          height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: isActive ? p.headerBg : p.footerBg,
        border: Border(bottom: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        children: [
          Container(
            margin: const EdgeInsets.only(right: 6),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: isActive ? p.paneBgEven : p.paneBgOdd,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: isActive
                    ? p.primaryAccent.withValues(alpha: 0.55)
                    : p.dividerColor,
                width: 1,
              ),
            ),
            child: Text(
              isActive ? '● $sideLabel' : '○ $sideLabel',
              style: TextStyle(
                fontFamily: 'Menlo',
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: isActive ? p.fileImportantText : p.mutedText,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Parent Directory (Backspace)',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
            icon: Icon(
              Icons.drive_folder_upload_rounded,
              size: 16,
              color: p.semiHighlightedText,
            ),
            onPressed: () {
              controller.setActiveSide(side);
              controller.navigateUp();
            },
          ),
          const SizedBox(width: 4),
          if (tab.isInsideArchive)
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () {
                controller.setActiveSide(side);
                if (tab.archiveFilePath != null) {
                  final host = tab.archiveFilePath!;
                  final parentDir = host.substring(0, host.lastIndexOf('/'));
                  final name = host.split('/').last;
                  tab.cleanupArchiveStaging();
                  controller.navigateToPath(
                    parentDir.isEmpty ? '/' : parentDir,
                    side: side,
                    selectChildName: name,
                  );
                }
              },
              child: Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: p.selectedRowBg,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: p.selectedText, width: 1),
                ),
                child: Text(
                  '📦 Exit ZIP',
                  style: TextStyle(
                    fontFamily: 'Menlo',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: p.selectedText,
                  ),
                ),
              ),
            ),
          if (isRemote)
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => controller.disconnectRemotePane(side: side),
              child: Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: p.primaryAccent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: p.primaryAccent, width: 1),
                ),
                child: Text(
                  '⏏ Disconnect',
                  style: TextStyle(
                    fontFamily: 'Menlo',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: p.primaryAccent,
                  ),
                ),
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  FerroDropZone(
                    controller: controller,
                    zoneId: 'crumb:${side.name}:$rootTargetPath',
                    side: side,
                    kind: DropTargetKind.breadcrumb,
                    targetDirPath: rootTargetPath,
                    label: rootLabel,
                    enabled: !tab.isInsideArchive,
                    builder: (context, crumbHover, _) {
                      final hCol = crumbHover != null
                          ? resolveDropHoverColor(p, crumbHover)
                          : null;
                      return InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => controller.navigateToPath(
                          rootTargetPath,
                          side: side,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: hCol != null
                                ? hCol.withValues(alpha: 0.22)
                                : p.paneBgOdd,
                            borderRadius: BorderRadius.circular(6),
                            border: hCol != null
                                ? Border.all(color: hCol, width: 1.2)
                                : null,
                          ),
                          child: Text(
                            rootLabel,
                            style: TextStyle(
                              fontFamily: 'Menlo',
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: hCol ?? p.semiHighlightedText,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  for (int i = 0; i < segments.length; i++) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Icon(
                        Icons.chevron_right_rounded,
                        size: 14,
                        color: p.mutedText,
                      ),
                    ),
                    Builder(
                      builder: (context) {
                        final joined = segments.take(i + 1).join('/');
                        final targetPath = isRemote
                            ? '$rootTargetPath$joined'
                            : '/$joined';
                        return FerroDropZone(
                          controller: controller,
                          zoneId: 'crumb:${side.name}:$targetPath',
                          side: side,
                          kind: DropTargetKind.breadcrumb,
                          targetDirPath: targetPath,
                          label: segments[i],
                          enabled: !tab.isInsideArchive,
                          builder: (context, crumbHover, _) {
                            final hCol = crumbHover != null
                                ? resolveDropHoverColor(p, crumbHover)
                                : null;
                            return InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: () {
                                controller.navigateToPath(
                                  targetPath,
                                  side: side,
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: hCol != null
                                      ? hCol.withValues(alpha: 0.22)
                                      : (i == segments.length - 1 && isActive
                                            ? p.paneBgEven
                                            : p.paneBgOdd),
                                  borderRadius: BorderRadius.circular(6),
                                  border: hCol != null
                                      ? Border.all(color: hCol, width: 1.2)
                                      : (i == segments.length - 1 && isActive
                                            ? Border.all(
                                                color: p.dividerColor,
                                                width: 1,
                                              )
                                            : null),
                                ),
                                child: Text(
                                  segments[i],
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: (i == segments.length - 1 ||
                                            hCol != null)
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                    color: hCol != null
                                        ? p.fileImportantText
                                        : (i == segments.length - 1
                                              ? p.fileImportantText
                                              : p.semiHighlightedText),
                                  ),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (!isRemote) ...[
            const SizedBox(width: 5),
            TreeDepthSelector(
              currentDepth: summary.maxDepth,
              treeTruncated: summary.treeTruncated,
              palette: p,
              onSelectDepth: (d) => controller.setTreeDepth(d, side: side),
            ),
            const SizedBox(width: 4),
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => controller.toggleBranchView(side: side),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: summary.branchView
                      ? p.execText.withValues(alpha: 0.22)
                      : p.paneBgOdd,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: summary.branchView ? p.execText : p.dividerColor,
                    width: 1,
                  ),
                ),
                child: Text(
                  'Branch',
                  style: TextStyle(
                    fontFamily: 'Menlo',
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: summary.branchView ? p.execText : p.mutedText,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: 5),
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => controller.openFavoritesHotlist(side: side),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
              decoration: BoxDecoration(
                color: controller.isPathPinned(summary.currentPath)
                    ? p.selectedRowBg
                    : p.archiveText.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: controller.isPathPinned(summary.currentPath)
                      ? p.selectedText
                      : p.archiveText.withValues(alpha: 0.5),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    controller.isPathPinned(summary.currentPath)
                        ? Icons.star_rounded
                        : Icons.star_border_rounded,
                    size: 13,
                    color: controller.isPathPinned(summary.currentPath)
                        ? p.selectedText
                        : p.archiveText,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    'Favs',
                    style: TextStyle(
                      fontFamily: 'Menlo',
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: controller.isPathPinned(summary.currentPath)
                          ? p.selectedText
                          : p.archiveText,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (showVolume) ...[
            const SizedBox(width: 6),
            VolumeSpaceIndicator(
              freeBytes: summary.volumeFreeBytes,
              totalBytes: summary.volumeTotalBytes,
              palette: p,
            ),
          ],
        ],
      ),
        );
      },
    );
  }

  Widget _buildMaterialColumnHeaders(
    BuildContext context,
    TcThemePalette p,
    PaneSummaryModel summary,
  ) {
    Widget colHeader(
      String label,
      SortField field, {
      int flex = 1,
      double? width,
      Alignment alignment = Alignment.centerLeft,
    }) {
      final sorted = summary.sortField == field;
      final icon = sorted
          ? (summary.sortAscending
                ? Icons.arrow_upward_rounded
                : Icons.arrow_downward_rounded)
          : null;

      final cell = InkWell(
        onTap: () => controller.toggleSort(side, field),
        child: Container(
          alignment: alignment,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: sorted ? FontWeight.w700 : FontWeight.w500,
                    color: sorted ? p.fileImportantText : p.mutedText,
                  ),
                ),
              ),
              if (icon != null) ...[
                const SizedBox(width: 3),
                Icon(icon, size: 12, color: p.fileImportantText),
              ],
            ],
          ),
        ),
      );

      if (width != null) return SizedBox(width: width, child: cell);
      return Expanded(flex: flex, child: cell);
    }

    final nameTitle = summary.isVirtualFeed
        ? 'Search Listbox (${summary.virtualTitle})'
        : summary.branchView
        ? 'Flat Branch View (All Subdir Files)'
        : summary.maxDepth > 0
        ? 'Name / Tree (L${summary.maxDepth})'
        : 'Name';

    return Container(
      height: 26,
      decoration: BoxDecoration(
        color: p.headerBg,
        border: Border(bottom: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        children: [
          colHeader(nameTitle, SortField.name, flex: 5),
          colHeader(
            'Ext',
            SortField.extension,
            width: 58,
            alignment: Alignment.center,
          ),
          colHeader(
            'Size',
            SortField.size,
            width: 90,
            alignment: Alignment.centerRight,
          ),
          colHeader(
            'Modified',
            SortField.modified,
            width: 134,
            alignment: Alignment.centerRight,
          ),
        ],
      ),
    );
  }

  Widget _buildMaterialRemoteLoadingStrip(TcThemePalette p) {
    final uri = tab.loadingRemoteUri ?? '';
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: p.primaryAccent.withValues(alpha: 0.14),
        border: Border(bottom: BorderSide(color: p.primaryAccent, width: 1)),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_download_rounded, size: 15, color: p.primaryAccent),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              'Loading remote directory $uri...',
              style: TextStyle(
                fontFamily: 'Menlo',
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: p.fileImportantText,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            onTap: () => controller.cancelRemoteLoad(side: side),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: p.dangerColor.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: p.dangerColor, width: 1),
              ),
              child: Text(
                '✕ Cancel',
                style: TextStyle(
                  fontFamily: 'Menlo',
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: p.dangerColor,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMaterialFileList(
    BuildContext context,
    TcThemePalette p,
    PaneSummaryModel summary,
    ActiveDropHoverState? paneDropHover,
  ) {
    if (summary.errorMessage != null) {
      return Center(
        child: Text(
          summary.errorMessage!,
          style: TextStyle(color: p.dangerColor),
        ),
      );
    }

    final listView = ListView.builder(
      controller: tab.scrollController,
      itemExtent: CommanderController.rowExtent,
      itemCount: summary.totalRows,
      itemBuilder: (context, index) {
        final entry = controller.getRow(tab, index);
        if (entry == null) return const SizedBox.shrink();
        final isCursor = index == tab.cursorIndex;
        final isRenaming = controller.isRowRenaming(side, index);
        final activeCur = isCursor && isActive && !isRenaming;
        final isCut = controller.isPathCut(entry.fullPath);

        final isFolderTarget =
            (entry.isDir && !entry.isAppBundle) || entry.isParent;
        String? rowDropDir;
        bool rowIsArchive = tab.isInsideArchive;
        if (isFolderTarget) {
          if (entry.isParent &&
              tab.isInsideArchive &&
              summary.currentPath == tab.archiveMountDir &&
              tab.archiveFilePath != null) {
            final host = tab.archiveFilePath!;
            final slash = host.lastIndexOf('/');
            rowDropDir = slash <= 0 ? '/' : host.substring(0, slash);
            rowIsArchive = false;
          } else {
            rowDropDir = entry.fullPath;
          }
        }
        final rowZoneId = isFolderTarget
            ? 'row:${side.name}:${entry.isParent ? "parent" : entry.fullPath}'
            : null;
        final rowDropHover =
            (rowZoneId != null && controller.isZoneDropHovered(rowZoneId))
            ? controller.activeDropHover
            : null;
        final dropAccent = rowDropHover != null
            ? resolveDropHoverColor(p, rowDropHover)
            : null;

        Color rowBg;
        if (dropAccent != null) {
          rowBg = dropAccent.withValues(alpha: 0.22);
        } else if (isRenaming) {
          rowBg = p.selectedRowBg;
        } else if (activeCur && entry.selected) {
          rowBg = Color.lerp(p.rowCursorBg, p.selectedRowBg, 0.45)!;
        } else if (activeCur) {
          rowBg = p.rowCursorBg;
        } else if (isCursor && !isActive) {
          rowBg = entry.selected
              ? p.selectedRowBg
              : p.cursorInactiveBg.withValues(alpha: 0.45);
        } else if (entry.selected) {
          rowBg = p.selectedRowBg;
        } else {
          rowBg = index.isEven ? p.paneBgEven : p.paneBgOdd;
        }

        final nameColor = p.resolveEntryNameColor(
          entry,
          isActiveCursor: activeCur,
        );
        final extColor = p.resolveExtColor(entry, isActiveCursor: activeCur);
        final sizeColor = p.resolveSizeColor(entry, isActiveCursor: activeCur);
        final dateColor = p.resolveDateColor(entry);

        final icon = entry.isParent
            ? Icons.subdirectory_arrow_left_rounded
            : entry.isAppBundle
            ? Icons.apps_rounded
            : entry.isDir
            ? (entry.isExpanded
                  ? Icons.folder_open_rounded
                  : Icons.folder_rounded)
            : entry.isArchive
            ? Icons.folder_zip_rounded
            : entry.isDiskImage
            ? Icons.album_rounded
            : entry.isExecutableScript
            ? Icons.terminal_rounded
            : entry.isSymlink
            ? Icons.link_rounded
            : Icons.insert_drive_file_rounded;

        final iconColor = p.resolveEntryIconColor(entry);

        final highlightQuery =
            (isActive && controller.typeAheadQuery.isNotEmpty)
            ? controller.typeAheadQuery
            : summary.filterQuery;

        Offset? lastTapGlobalPos;
        Widget rowWidget = InkWell(
          onTapDown: (details) => lastTapGlobalPos = details.globalPosition,
          onTap: () => controller.handleRowTap(
            side,
            index,
            globalPosition: lastTapGlobalPos,
          ),
          child: Opacity(
            opacity: isCut ? 0.55 : 1.0,
            child: Ink(
              decoration: BoxDecoration(
                color: rowBg,
                border: dropAccent != null
                    ? Border.all(color: dropAccent, width: 1.4)
                    : (activeCur || isRenaming)
                    ? Border(
                        left: BorderSide(
                          color: (isRenaming || entry.selected)
                              ? p.selectedText
                              : p.primaryAccent,
                          width: 3.0,
                        ),
                      )
                    : null,
              ),
              padding: EdgeInsets.only(
                left: (activeCur || isRenaming) && dropAccent == null
                    ? 6.0
                    : 10,
                right: 10,
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: isRenaming
                        ? _buildMaterialInlineRenameEditor(p, icon)
                        : Row(
                            children: [
                              TreeRowHierarchyPrefix(
                                entry: entry,
                                paneMaxDepth: summary.maxDepth,
                                palette: p,
                                onToggleExpand: () => controller
                                    .toggleFolderExpandAtRow(
                                      side: side,
                                      rowIndex: index,
                                    ),
                              ),
                              if (entry.selected && !entry.isParent)
                                SelectionCheckBadge(palette: p),
                              Icon(icon, size: 16, color: iconColor),
                              const SizedBox(width: 7),
                              Flexible(
                                child: buildHighlightedNameText(
                                  displayText: entry.isDir
                                      ? entry.name
                                      : entry.stem,
                                  extSuffix: (!entry.isDir && !entry.isParent)
                                      ? entry.ext
                                      : '',
                                  extColor: extColor,
                                  query: entry.isParent ? '' : highlightQuery,
                                  palette: p,
                                  isActiveCursor: activeCur,
                                  baseStyle: TextStyle(
                                    fontSize: 12.5,
                                    color: nameColor,
                                    fontWeight:
                                        entry.isDir ||
                                            entry.selected ||
                                            activeCur
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ),
                              SemanticEntryBadges(
                                entry: entry,
                                isCut: isCut,
                                palette: p,
                              ),
                              if (rowDropHover != null)
                                RowDropTargetBadge(
                                  hover: rowDropHover,
                                  palette: p,
                                ),
                              if (activeCur &&
                                  !entry.isParent &&
                                  rowDropHover == null) ...[
                                const SizedBox(width: 6),
                                InkWell(
                                  onTap: () => controller.startInlineRename(
                                    side: side,
                                    rowIndex: index,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: p.paneBgEven,
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: p.dividerColor,
                                        width: 1,
                                      ),
                                    ),
                                    child: Text(
                                      '✎ Rename',
                                      style: TextStyle(
                                        fontFamily: 'Menlo',
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w600,
                                        color: p.semiHighlightedText,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                  ),
                  SizedBox(
                    width: 90,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        entry.displaySize,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontFamily: 'Menlo',
                          fontSize: 11.5,
                          color: sizeColor,
                          fontWeight: entry.size >= 10 * 1024 * 1024
                              ? FontWeight.w700
                              : FontWeight.w400,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 134,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text(
                        entry.displayDate,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontFamily: 'Menlo',
                          fontSize: 11,
                          color: dateColor,
                          fontWeight: entry.isModifiedToday
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        rowWidget = FerroDraggableRow(
          controller: controller,
          side: side,
          rowIndex: index,
          entry: entry,
          enabled: !entry.isParent && !isRenaming,
          child: rowWidget,
        );

        if (isFolderTarget && rowZoneId != null && rowDropDir != null) {
          rowWidget = FerroDropZone(
            controller: controller,
            zoneId: rowZoneId,
            side: side,
            kind: entry.isParent
                ? DropTargetKind.parentRow
                : DropTargetKind.folderRow,
            targetDirPath: rowDropDir,
            label: entry.isParent ? '.. (Parent)' : entry.relPath,
            isReadOnlyArchive: rowIsArchive,
            clipToScrollableViewport: true,
            child: rowWidget,
          );
        }

        return rowWidget;
      },
    );

    final interactiveList = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => controller.handleEmptyAreaClick(side),
      child: listView,
    );

    if (paneDropHover == null) {
      return interactiveList;
    }

    return Stack(
      children: [
        interactiveList,
        Positioned(
          top: 6,
          left: 8,
          right: 8,
          child: PaneDropOverlayBanner(hover: paneDropHover, palette: p),
        ),
      ],
    );
  }

  Widget _buildMaterialInlineRenameEditor(TcThemePalette p, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 16, color: p.selectedText),
        const SizedBox(width: 6),
        Expanded(
          child: SizedBox(
            height: 23,
            child: TextField(
              controller: controller.inlineRenameController,
              focusNode: controller.inlineRenameFocusNode,
              autofocus: true,
              style: TextStyle(
                color: p.fileImportantText,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: p.paneBgEven,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 3,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(4),
                  borderSide: BorderSide(color: p.primaryAccent, width: 1.5),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(4),
                  borderSide: BorderSide(color: p.primaryAccent, width: 1.5),
                ),
              ),
              onSubmitted: (_) => controller.commitInlineRename(),
            ),
          ),
        ),
        const SizedBox(width: 5),
        InkWell(
          onTap: controller.commitInlineRename,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
            decoration: BoxDecoration(
              color: p.primaryAccent,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              '↵ Save',
              style: TextStyle(
                color: p.cursorActiveText,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        InkWell(
          onTap: controller.cancelInlineRename,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
            decoration: BoxDecoration(
              color: p.headerBg,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: p.dividerColor, width: 1),
            ),
            child: Text(
              'Esc',
              style: TextStyle(
                color: p.mutedText,
                fontSize: 10,
                fontFamily: 'Menlo',
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMaterialFilterBar(
    BuildContext context,
    TcThemePalette p,
    PaneSummaryModel summary,
  ) {
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: p.headerBg,
        border: Border(top: BorderSide(color: p.primaryAccent, width: 1.5)),
      ),
      child: Row(
        children: [
          Icon(Icons.filter_list_rounded, size: 15, color: p.primaryAccent),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              autofocus: true,
              style: TextStyle(
                fontFamily: 'Menlo',
                fontSize: 12,
                color: p.fileImportantText,
              ),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Quick filter files (Esc to clear)...',
                hintStyle: TextStyle(fontSize: 12, color: p.mutedText),
                border: InputBorder.none,
              ),
              onChanged: controller.setQuickFilter,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMaterialFooter(
    BuildContext context,
    TcThemePalette p,
    PaneSummaryModel summary,
  ) {
    final hasSel = summary.selectedFiles > 0 || summary.selectedDirs > 0;
    final text = hasSel
        ? '★ Selected: ${formatBytes(summary.selectedBytes)} in ${summary.selectedFiles} file(s), ${summary.selectedDirs} folder(s)'
        : '${summary.totalDirs} folder(s), ${summary.totalFiles} file(s) (${formatBytes(summary.totalBytes)})';

    final rightHint = summary.maxDepth > 0
        ? 'Tree L${summary.maxDepth} (←/→ Fold)'
        : 'Drag•Drop | ⌘C/⌘V';

    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: p.footerBg,
        border: Border(top: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    text,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: hasSel ? FontWeight.w700 : FontWeight.w500,
                      color: hasSel ? p.selectedText : p.semiHighlightedText,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (hasSel) ...[
                  const SizedBox(width: 7),
                  InkWell(
                    borderRadius: BorderRadius.circular(4),
                    onTap: () => controller.selectAll(false, side: side),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: p.selectedRowBg,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: p.selectedText.withValues(alpha: 0.6),
                          width: 1,
                        ),
                      ),
                      child: Text(
                        '✕ Clear',
                        style: TextStyle(
                          fontFamily: 'Menlo',
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: p.selectedText,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Text(
            rightHint,
            style: TextStyle(
              fontFamily: 'Menlo',
              fontSize: 10.5,
              fontWeight: summary.maxDepth > 0
                  ? FontWeight.w600
                  : FontWeight.w400,
              color: summary.maxDepth > 0 ? p.primaryAccent : p.mutedText,
            ),
          ),
        ],
      ),
    );
  }
}
