import 'package:flutter/cupertino.dart';
import '../../core/models.dart';
import '../../core/theme_palette.dart';
import '../../state/commander_controller.dart';
import '../common/drag_drop_widgets.dart';
import '../common/file_search_modal.dart';
import '../common/quick_view_pane.dart';
import '../common/tree_depth_widgets.dart';

class MacosPaneView extends StatelessWidget {
  final CommanderController controller;
  final PaneSide side;

  const MacosPaneView({
    super.key,
    required this.controller,
    required this.side,
  });

  bool get isActive => controller.activeSide == side;
  PaneTabController get tab => controller.tabFor(side);

  @override
  Widget build(BuildContext context) {
    if (controller.isPaneShowingQuickView(side)) {
      return QuickViewPane(controller: controller);
    }
    final p = controller.palette;
    final summary = tab.summary;
    final paneDropHover = controller.dropHoverForPane(side);
    final borderColor = paneDropHover != null
        ? resolveDropHoverColor(p, paneDropHover)
        : (isActive
              ? p.activeBorder.withValues(alpha: p.isLight ? 0.85 : 0.45)
              : p.inactiveBorder);
    final borderWidth = paneDropHover != null ? 2.2 : (isActive ? 1.2 : 1.0);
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
        child: Container(
          decoration: BoxDecoration(
            color: p.paneBgEven,
            border: Border.all(color: borderColor, width: borderWidth),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildTabBar(p),
              _buildPathBar(p, summary),
              _buildColumnHeaders(p, summary),
              if (tab.isLoadingRemote) _buildRemoteLoadingStrip(p),
              Expanded(child: _buildFileList(p, summary, paneDropHover)),
              if (isActive && controller.typeAheadQuery.isNotEmpty)
                TypeAheadJumpBar(controller: controller),
              if (isActive &&
                  (controller.filterBarVisible ||
                      summary.filterQuery.isNotEmpty))
                _buildQuickFilterBar(p, summary),
              _buildPaneFooter(p, summary),
            ],
          ),
        ),
      ),
    );
  }

  IconData _iconForTabPath(String path, bool isArchive) {
    if (isArchive) return CupertinoIcons.archivebox_fill;
    if (isRemoteVfsUri(path)) return CupertinoIcons.cloud_fill;
    final lower = path.toLowerCase();
    if (lower.endsWith('/downloads')) {
      return CupertinoIcons.arrow_down_circle_fill;
    }
    if (lower.endsWith('/desktop')) return CupertinoIcons.desktopcomputer;
    if (lower.endsWith('/documents')) return CupertinoIcons.doc_text_fill;
    if (lower == '/applications') return CupertinoIcons.app_badge_fill;
    if (lower.startsWith('/volumes')) return CupertinoIcons.device_laptop;
    if (lower.split('/').where((s) => s.isNotEmpty).length <= 2) {
      return CupertinoIcons.house_fill;
    }
    return CupertinoIcons.folder_fill;
  }

  Widget _buildTabBar(TcThemePalette p) {
    final tabs = controller.tabsFor(side);
    final activeIdx = controller.activeTabIndexFor(side);
    final activeSurface = isActive ? p.headerBg : p.paneBgEven;

    return Container(
      height: 44,
      padding: const EdgeInsets.only(left: 6, right: 4, top: 4),
      decoration: BoxDecoration(color: p.windowBg),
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
                final tabZoneId = 'tab:${side.name}:$idx';

                return FerroDropZone(
                  controller: controller,
                  zoneId: tabZoneId,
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
                    final borderSide = BorderSide(
                      color: hoverColor ?? p.dividerColor,
                      width: hoverColor != null ? 1.6 : 1.0,
                    );
                    return GestureDetector(
                      onTap: () => controller.selectTab(side, idx),
                      child: Opacity(
                        opacity: (selected || hoverColor != null) ? 1.0 : 0.72,
                        child: Container(
                          constraints: const BoxConstraints(
                            minWidth: 135,
                            maxWidth: 235,
                          ),
                          margin: const EdgeInsets.only(right: 4),
                          decoration: BoxDecoration(
                            color: hoverColor != null
                                ? hoverColor.withValues(alpha: 0.18)
                                : (selected ? activeSurface : p.footerBg),
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(8),
                            ),
                            border: Border(
                              top: borderSide,
                              left: borderSide,
                              right: borderSide,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(7),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Container(
                                  height: 2.5,
                                  color: hoverColor ??
                                      (selected
                                          ? tabAccent
                                          : const Color(0x00000000)),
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
                                        horizontal: 4.5,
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
                                          color: selected
                                              ? p.semiHighlightedText
                                              : p.mutedText,
                                          fontSize: 10,
                                          fontFamily: 'Menlo',
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Icon(
                                      tabIcon,
                                      size: 13.5,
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
                                                    color: selected
                                                        ? p.fileImportantText
                                                        : p.semiHighlightedText,
                                                    fontSize: 12,
                                                    fontWeight: selected
                                                        ? FontWeight.w600
                                                        : FontWeight.w400,
                                                  ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                              const SizedBox(width: 5),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 4.5,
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
                                                    color: p.mutedText,
                                                    fontSize: 9.5,
                                                    fontFamily: 'Menlo',
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          Text(
                                            t.parentContextLabel,
                                            style: TextStyle(
                                              color: p.mutedText,
                                              fontSize: 9.5,
                                              fontFamily: 'Menlo',
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (tabs.length > 1) ...[
                                      const SizedBox(width: 6),
                                      GestureDetector(
                                        onTap: () =>
                                            controller.closeTab(side, idx),
                                        child: Icon(
                                          CupertinoIcons.xmark,
                                          size: 10.5,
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
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            minimumSize: const Size(28, 28),
            onPressed: () => controller.addNewTab(side: side),
            child: Icon(
              CupertinoIcons.plus_circle,
              size: 15,
              color: p.semiHighlightedText,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPathBar(TcThemePalette p, PaneSummaryModel summary) {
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
          height: 32,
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
              borderRadius: BorderRadius.circular(4),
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
                color: isActive ? p.fileImportantText : p.mutedText,
                fontSize: 10,
                fontFamily: 'Menlo',
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          GestureDetector(
            onTap: () {
              controller.setActiveSide(side);
              controller.navigateUp();
            },
            child: Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Icon(
                CupertinoIcons.arrow_turn_up_left,
                size: 13,
                color: p.semiHighlightedText,
              ),
            ),
          ),
          if (tab.isInsideArchive)
            GestureDetector(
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
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: p.selectedText, width: 1),
                ),
                child: Text(
                  '📦 Exit ZIP',
                  style: TextStyle(
                    color: p.selectedText,
                    fontSize: 10.5,
                    fontFamily: 'Menlo',
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          if (isRemote)
            GestureDetector(
              onTap: () => controller.disconnectRemotePane(side: side),
              child: Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: p.primaryAccent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: p.primaryAccent, width: 1),
                ),
                child: Text(
                  '⏏ Disconnect',
                  style: TextStyle(
                    color: p.primaryAccent,
                    fontSize: 10.5,
                    fontFamily: 'Menlo',
                    fontWeight: FontWeight.w800,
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
                      return GestureDetector(
                        onTap: () =>
                            controller.navigateToPath(rootTargetPath, side: side),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: hCol != null
                                ? hCol.withValues(alpha: 0.22)
                                : p.paneBgOdd,
                            borderRadius: BorderRadius.circular(4),
                            border: hCol != null
                                ? Border.all(color: hCol, width: 1.2)
                                : null,
                          ),
                          child: Text(
                            rootLabel,
                            style: TextStyle(
                              color: hCol ?? p.semiHighlightedText,
                              fontSize: 11.5,
                              fontFamily: 'Menlo',
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  for (int i = 0; i < segments.length; i++) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Icon(
                        CupertinoIcons.chevron_right,
                        size: 10,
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
                            return GestureDetector(
                              onTap: () {
                                controller.navigateToPath(
                                  targetPath,
                                  side: side,
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: hCol != null
                                      ? hCol.withValues(alpha: 0.22)
                                      : (i == segments.length - 1 && isActive
                                            ? p.paneBgEven
                                            : p.paneBgOdd),
                                  borderRadius: BorderRadius.circular(4),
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
                                    color: hCol != null
                                        ? p.fileImportantText
                                        : (i == segments.length - 1
                                              ? p.fileImportantText
                                              : p.semiHighlightedText),
                                    fontSize: 11.5,
                                    fontWeight: (i == segments.length - 1 ||
                                            hCol != null)
                                        ? FontWeight.w600
                                        : FontWeight.w400,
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
            const SizedBox(width: 6),
            TreeDepthSelector(
              currentDepth: summary.maxDepth,
              treeTruncated: summary.treeTruncated,
              palette: p,
              onSelectDepth: (d) => controller.setTreeDepth(d, side: side),
            ),
            const SizedBox(width: 4),
            GestureDetector(
              onTap: () => controller.toggleBranchView(side: side),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: summary.branchView
                      ? p.execText.withValues(alpha: 0.22)
                      : p.paneBgOdd,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: summary.branchView ? p.execText : p.dividerColor,
                    width: 1,
                  ),
                ),
                child: Text(
                  'Branch',
                  style: TextStyle(
                    color: summary.branchView ? p.execText : p.mutedText,
                    fontSize: 10,
                    fontFamily: 'Menlo',
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: 5),
          GestureDetector(
            onTap: () => controller.openFavoritesHotlist(side: side),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: controller.isPathPinned(summary.currentPath)
                    ? p.selectedRowBg
                    : p.archiveText.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(4),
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
                        ? CupertinoIcons.star_fill
                        : CupertinoIcons.star,
                    size: 11.5,
                    color: controller.isPathPinned(summary.currentPath)
                        ? p.selectedText
                        : p.archiveText,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    'Favs',
                    style: TextStyle(
                      color: controller.isPathPinned(summary.currentPath)
                          ? p.selectedText
                          : p.archiveText,
                      fontSize: 10,
                      fontFamily: 'Menlo',
                      fontWeight: FontWeight.w700,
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

  Widget _buildColumnHeaders(TcThemePalette p, PaneSummaryModel summary) {
    Widget headerCell(
      String title,
      SortField field, {
      int flex = 1,
      double? width,
      Alignment alignment = Alignment.centerLeft,
    }) {
      final isSorted = summary.sortField == field;
      final arrow = isSorted ? (summary.sortAscending ? ' ▲' : ' ▼') : '';
      final content = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => controller.toggleSort(side, field),
        child: Container(
          alignment: alignment,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            border: Border(right: BorderSide(color: p.dividerColor, width: 1)),
          ),
          child: Text(
            '$title$arrow',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isSorted ? p.fileImportantText : p.mutedText,
              fontSize: 11,
              fontWeight: isSorted ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      );

      if (width != null) {
        return SizedBox(width: width, child: content);
      }
      return Expanded(flex: flex, child: content);
    }

    final nameTitle = summary.isVirtualFeed
        ? 'Search Listbox (${summary.virtualTitle})'
        : summary.branchView
        ? 'Flat Branch View (All Subdir Files)'
        : summary.maxDepth > 0
        ? 'Name / Tree (L${summary.maxDepth})'
        : 'Name';

    return Container(
      height: 25,
      decoration: BoxDecoration(
        color: p.headerBg,
        border: Border(bottom: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        children: [
          headerCell(nameTitle, SortField.name, flex: 5),
          headerCell(
            'Ext',
            SortField.extension,
            width: 56,
            alignment: Alignment.center,
          ),
          headerCell(
            'Size',
            SortField.size,
            width: 88,
            alignment: Alignment.centerRight,
          ),
          headerCell(
            'Modified',
            SortField.modified,
            width: 132,
            alignment: Alignment.centerRight,
          ),
        ],
      ),
    );
  }

  Widget _buildRemoteLoadingStrip(TcThemePalette p) {
    final uri = tab.loadingRemoteUri ?? '';
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: p.primaryAccent.withValues(alpha: 0.14),
        border: Border(bottom: BorderSide(color: p.primaryAccent, width: 1)),
      ),
      child: Row(
        children: [
          Icon(
            CupertinoIcons.cloud_download_fill,
            size: 13,
            color: p.primaryAccent,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              'Loading remote directory $uri...',
              style: TextStyle(
                color: p.fileImportantText,
                fontSize: 11,
                fontFamily: 'Menlo',
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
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
                  color: p.dangerColor,
                  fontSize: 10,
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

  Widget _buildFileList(
    TcThemePalette p,
    PaneSummaryModel summary,
    ActiveDropHoverState? paneDropHover,
  ) {
    if (summary.errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            summary.errorMessage!,
            style: TextStyle(color: p.dangerColor, fontSize: 12.5),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final listView = ListView.builder(
      controller: tab.scrollController,
      itemExtent: CommanderController.rowExtent,
      itemCount: summary.totalRows,
      itemBuilder: (context, index) {
        final entry = controller.getRow(tab, index);
        if (entry == null) {
          return const SizedBox.shrink();
        }
        final isCursor = index == tab.cursorIndex;
        final isRenaming = controller.isRowRenaming(side, index);
        final highlightQuery =
            (isActive && controller.typeAheadQuery.isNotEmpty)
            ? controller.typeAheadQuery
            : summary.filterQuery;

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

        Widget rowWidget = _MacosFileRow(
          controller: controller,
          side: side,
          palette: p,
          entry: entry,
          paneMaxDepth: summary.maxDepth,
          index: index,
          isCursor: isCursor,
          isPaneActive: isActive,
          isRenaming: isRenaming,
          highlightQuery: highlightQuery,
          dropHover: rowDropHover,
          onTapUp: (details) => controller.handleRowTap(
            side,
            index,
            globalPosition: details.globalPosition,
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

  Widget _buildQuickFilterBar(TcThemePalette p, PaneSummaryModel summary) {
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: p.headerBg,
        border: Border(top: BorderSide(color: p.primaryAccent, width: 1.5)),
      ),
      child: Row(
        children: [
          Icon(CupertinoIcons.search, size: 13, color: p.primaryAccent),
          const SizedBox(width: 6),
          Text(
            'Filter:',
            style: TextStyle(
              color: p.semiHighlightedText,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: CupertinoTextField(
              autofocus: true,
              placeholder: 'Type to filter files (Esc to clear)...',
              placeholderStyle: TextStyle(color: p.mutedText, fontSize: 12),
              style: TextStyle(
                color: p.fileImportantText,
                fontSize: 12,
                fontFamily: 'Menlo',
              ),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: p.paneBgEven,
                borderRadius: BorderRadius.circular(4),
              ),
              onChanged: controller.setQuickFilter,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaneFooter(TcThemePalette p, PaneSummaryModel summary) {
    final hasSel = summary.selectedFiles > 0 || summary.selectedDirs > 0;
    final text = hasSel
        ? '★ Selected: ${formatBytes(summary.selectedBytes)} in ${summary.selectedFiles} file(s), ${summary.selectedDirs} folder(s)'
        : '${summary.totalDirs} folder(s), ${summary.totalFiles} file(s) (${formatBytes(summary.totalBytes)})';

    final rightHint = summary.maxDepth > 0
        ? 'Tree L${summary.maxDepth} (←/→ Fold)'
        : 'Drag•Drop | ⌘C/⌘V';

    return Container(
      height: 25,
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
                      color: hasSel ? p.selectedText : p.semiHighlightedText,
                      fontSize: 11.5,
                      fontWeight: hasSel ? FontWeight.w700 : FontWeight.w500,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (hasSel) ...[
                  const SizedBox(width: 7),
                  GestureDetector(
                    onTap: () => controller.selectAll(false, side: side),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5.5,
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
                          color: p.selectedText,
                          fontSize: 9.5,
                          fontFamily: 'Menlo',
                          fontWeight: FontWeight.w700,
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
              color: summary.maxDepth > 0 ? p.primaryAccent : p.mutedText,
              fontSize: 10.5,
              fontFamily: 'Menlo',
              fontWeight: summary.maxDepth > 0
                  ? FontWeight.w600
                  : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

class _MacosFileRow extends StatelessWidget {
  final CommanderController controller;
  final PaneSide side;
  final TcThemePalette palette;
  final DirEntryModel entry;
  final int paneMaxDepth;
  final int index;
  final bool isCursor;
  final bool isPaneActive;
  final bool isRenaming;
  final String highlightQuery;
  final ActiveDropHoverState? dropHover;
  final GestureTapUpCallback onTapUp;

  const _MacosFileRow({
    required this.controller,
    required this.side,
    required this.palette,
    required this.entry,
    required this.paneMaxDepth,
    required this.index,
    required this.isCursor,
    required this.isPaneActive,
    required this.isRenaming,
    required this.highlightQuery,
    this.dropHover,
    required this.onTapUp,
  });

  @override
  Widget build(BuildContext context) {
    final activeCur = isCursor && isPaneActive;
    final isCut = controller.isPathCut(entry.fullPath);
    final dropAccent = dropHover != null
        ? resolveDropHoverColor(palette, dropHover!)
        : null;

    Color bgColor;
    if (dropAccent != null) {
      bgColor = dropAccent.withValues(alpha: 0.22);
    } else if (isRenaming) {
      bgColor = palette.selectedRowBg;
    } else if (activeCur && entry.selected) {
      bgColor = Color.lerp(palette.rowCursorBg, palette.selectedRowBg, 0.45)!;
    } else if (activeCur) {
      bgColor = palette.rowCursorBg;
    } else if (isCursor && !isPaneActive) {
      bgColor = entry.selected
          ? palette.selectedRowBg
          : palette.cursorInactiveBg.withValues(alpha: 0.45);
    } else if (entry.selected) {
      bgColor = palette.selectedRowBg;
    } else {
      bgColor = index.isEven ? palette.paneBgEven : palette.paneBgOdd;
    }

    final nameColor = palette.resolveEntryNameColor(
      entry,
      isActiveCursor: activeCur && !isRenaming,
    );
    final extColor = palette.resolveExtColor(
      entry,
      isActiveCursor: activeCur && !isRenaming,
    );
    final sizeColor = palette.resolveSizeColor(
      entry,
      isActiveCursor: activeCur && !isRenaming,
    );
    final dateColor = palette.resolveDateColor(entry);

    final iconData = entry.isParent
        ? CupertinoIcons.arrow_up_left_square_fill
        : entry.isAppBundle
        ? CupertinoIcons.app_badge_fill
        : entry.isDir
        ? (entry.isExpanded
              ? CupertinoIcons.folder_open
              : CupertinoIcons.folder_fill)
        : entry.isArchive
        ? CupertinoIcons.archivebox_fill
        : entry.isDiskImage
        ? CupertinoIcons.lessthan_circle_fill
        : entry.isExecutableScript
        ? CupertinoIcons.chevron_right_square_fill
        : entry.isSymlink
        ? CupertinoIcons.link
        : CupertinoIcons.doc_text_fill;

    final iconColor = palette.resolveEntryIconColor(entry);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: onTapUp,
      child: Opacity(
        opacity: isCut ? 0.55 : 1.0,
        child: Container(
          decoration: BoxDecoration(
            color: bgColor,
            border: dropAccent != null
                ? Border.all(color: dropAccent, width: 1.4)
                : (activeCur || isRenaming)
                ? Border(
                    left: BorderSide(
                      color: (isRenaming || entry.selected)
                          ? palette.selectedText
                          : palette.primaryAccent,
                      width: 3.0,
                    ),
                  )
                : null,
          ),
          padding: EdgeInsets.only(
            left: (activeCur || isRenaming) && dropAccent == null ? 6.0 : 10,
            right: 10,
          ),
          child: Row(
            children: [
              Expanded(
                flex: 5,
                child: isRenaming
                    ? _buildInlineRenameEditor(iconData)
                    : Row(
                        children: [
                          TreeRowHierarchyPrefix(
                            entry: entry,
                            paneMaxDepth: paneMaxDepth,
                            palette: palette,
                            onToggleExpand: () => controller
                                .toggleFolderExpandAtRow(
                                  side: side,
                                  rowIndex: index,
                                ),
                          ),
                          if (entry.selected && !entry.isParent)
                            SelectionCheckBadge(palette: palette),
                          Icon(iconData, size: 15, color: iconColor),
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
                              palette: palette,
                              isActiveCursor: activeCur,
                              baseStyle: TextStyle(
                                color: nameColor,
                                fontSize: 12.5,
                                fontWeight:
                                    entry.isDir || entry.selected || activeCur
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                          ),
                          SemanticEntryBadges(
                            entry: entry,
                            isCut: isCut,
                            palette: palette,
                          ),
                          if (dropHover != null)
                            RowDropTargetBadge(
                              hover: dropHover!,
                              palette: palette,
                            ),
                          if (activeCur &&
                              !entry.isParent &&
                              dropHover == null) ...[
                            const SizedBox(width: 6),
                            GestureDetector(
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
                                  color: palette.paneBgEven,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: palette.dividerColor,
                                    width: 1,
                                  ),
                                ),
                                child: Text(
                                  '✎ Rename',
                                  style: TextStyle(
                                    color: palette.semiHighlightedText,
                                    fontSize: 9.5,
                                    fontFamily: 'Menlo',
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
              ),
              SizedBox(
                width: 88,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    entry.displaySize,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: sizeColor,
                      fontSize: 11.5,
                      fontFamily: 'Menlo',
                      fontWeight: entry.size >= 10 * 1024 * 1024
                          ? FontWeight.w700
                          : FontWeight.w400,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              SizedBox(
                width: 132,
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(
                    entry.displayDate,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: dateColor,
                      fontSize: 11,
                      fontFamily: 'Menlo',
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
  }

  Widget _buildInlineRenameEditor(IconData iconData) {
    return Row(
      children: [
        Icon(iconData, size: 15, color: palette.selectedText),
        const SizedBox(width: 6),
        Expanded(
          child: SizedBox(
            height: 23,
            child: CupertinoTextField(
              controller: controller.inlineRenameController,
              focusNode: controller.inlineRenameFocusNode,
              autofocus: true,
              style: TextStyle(
                color: palette.fileImportantText,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: palette.paneBgEven,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: palette.primaryAccent, width: 1.5),
              ),
              onSubmitted: (_) => controller.commitInlineRename(),
            ),
          ),
        ),
        const SizedBox(width: 5),
        GestureDetector(
          onTap: controller.commitInlineRename,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
            decoration: BoxDecoration(
              color: palette.primaryAccent,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              '↵ Save',
              style: TextStyle(
                color: palette.cursorActiveText,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        GestureDetector(
          onTap: controller.cancelInlineRename,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
            decoration: BoxDecoration(
              color: palette.headerBg,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: palette.dividerColor, width: 1),
            ),
            child: Text(
              'Esc',
              style: TextStyle(
                color: palette.mutedText,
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
}
