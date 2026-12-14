import 'package:flutter/cupertino.dart';
import '../../core/models.dart';
import '../../core/theme_palette.dart';
import '../../state/commander_controller.dart';

class FavoritesHotlistModal extends StatefulWidget {
  final CommanderController controller;

  const FavoritesHotlistModal({super.key, required this.controller});

  @override
  State<FavoritesHotlistModal> createState() => _FavoritesHotlistModalState();
}

class _FavoritesHotlistModalState extends State<FavoritesHotlistModal> {
  String? _editingBookmarkId;
  bool _editAlsoSaveTarget = false;
  final TextEditingController _aliasCtrl = TextEditingController();
  final TextEditingController _groupCtrl = TextEditingController();

  @override
  void dispose() {
    _aliasCtrl.dispose();
    _groupCtrl.dispose();
    super.dispose();
  }

  void _beginEditing(FavoriteFolderItem item) {
    if (item.bookmarkId == null) return;
    setState(() {
      if (_editingBookmarkId == item.bookmarkId) {
        _editingBookmarkId = null;
        return;
      }
      _editingBookmarkId = item.bookmarkId;
      _aliasCtrl.text = item.label;
      _groupCtrl.text = item.group;
      _editAlsoSaveTarget = item.isWorkspacePair;
    });
  }

  void _commitBookmarkEdit(String bookmarkId) {
    widget.controller.updateHotlistBookmark(
      bookmarkId,
      label: _aliasCtrl.text,
      group: _groupCtrl.text,
      alsoSaveTargetDir: _editAlsoSaveTarget,
    );
    setState(() {
      _editingBookmarkId = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final p = controller.palette;
    final items = controller.favoriteHotlistItems;
    final targetSide = controller.favoritesTargetSide;
    final targetTab = controller.tabFor(targetSide);
    final currentPath = targetTab.summary.currentPath;
    final isCurrentPinned = controller.isPathPinned(currentPath);
    final isPairPinned = controller.isCurrentWorkspacePairPinned();

    return Container(
      width: 720,
      constraints: const BoxConstraints(maxWidth: 720, maxHeight: 560),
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
          _buildHeader(
            p,
            targetSide,
            currentPath,
            isCurrentPinned,
            isPairPinned,
          ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                final prevCategory = index > 0
                    ? items[index - 1].category
                    : null;
                final showCategoryHeader = item.category != prevCategory;
                final isCollapsed = controller.collapsedHotlistGroups.contains(
                  item.category,
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (showCategoryHeader)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => controller.toggleHotlistGroupCollapsed(
                          item.category,
                        ),
                        child: Padding(
                          padding: EdgeInsets.only(
                            top: index == 0 ? 2 : 10,
                            bottom: 4,
                            left: 4,
                          ),
                          child: Row(
                            children: [
                              Text(
                                isCollapsed ? '▸ ' : '▾ ',
                                style: TextStyle(
                                  color: p.primaryAccent,
                                  fontSize: 10,
                                  fontFamily: 'Menlo',
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  item.category.toUpperCase(),
                                  style: TextStyle(
                                    color: p.mutedText,
                                    fontSize: 10,
                                    fontFamily: 'Menlo',
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.7,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (!isCollapsed) ...[
                      _buildFavoriteRow(p, item, index, currentPath),
                      if (item.bookmarkId != null &&
                          _editingBookmarkId == item.bookmarkId)
                        _buildInlineBookmarkEditor(p, item),
                    ],
                  ],
                );
              },
            ),
          ),
          _buildFooter(p),
        ],
      ),
    );
  }

  Widget _buildHeader(
    TcThemePalette p,
    PaneSide targetSide,
    String currentPath,
    bool isCurrentPinned,
    bool isPairPinned,
  ) {
    final controller = widget.controller;
    final sideLabel = targetSide == PaneSide.left ? 'LEFT PANE' : 'RIGHT PANE';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: p.headerBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(10.5)),
        border: Border(bottom: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                CupertinoIcons.star_fill,
                size: 16,
                color: p.selectedText,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Directory Hotlist & Workspace Pairs',
                  style: TextStyle(
                    color: p.fileImportantText,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              GestureDetector(
                onTap: controller.toggleFavoritesTargetSide,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: p.primaryAccent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: p.primaryAccent, width: 1),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CupertinoIcons.arrow_right_arrow_left,
                        size: 11,
                        color: p.primaryAccent,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Target: $sideLabel (Tab)',
                        style: TextStyle(
                          color: p.primaryAccent,
                          fontSize: 11,
                          fontFamily: 'Menlo',
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: controller.closeDialog,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: p.paneBgOdd,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Esc',
                    style: TextStyle(
                      color: p.mutedText,
                      fontSize: 11,
                      fontFamily: 'Menlo',
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Current: $currentPath',
                  style: TextStyle(
                    color: p.semiHighlightedText,
                    fontSize: 11.5,
                    fontFamily: 'Menlo',
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => controller.pinCurrentWorkspacePair(),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: isPairPinned ? p.selectedRowBg : p.paneBgEven,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: isPairPinned ? p.selectedText : p.primaryAccent,
                      width: 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CupertinoIcons.square_split_2x1_fill,
                        size: 12,
                        color: isPairPinned ? p.selectedText : p.primaryAccent,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        isPairPinned
                            ? 'Unpin L+R Pair [W]'
                            : '+ Pin L+R Pair [W]',
                        style: TextStyle(
                          color: isPairPinned
                              ? p.selectedText
                              : p.fileImportantText,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => controller.togglePinFolder(currentPath),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: isCurrentPinned
                        ? p.selectedRowBg
                        : p.primaryAccent,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: isCurrentPinned
                          ? p.selectedText
                          : p.primaryAccent,
                      width: 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isCurrentPinned
                            ? CupertinoIcons.star_slash_fill
                            : CupertinoIcons.star_fill,
                        size: 12,
                        color: isCurrentPinned
                            ? p.selectedText
                            : p.cursorActiveText,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        isCurrentPinned
                            ? 'Unpin Current Folder [P]'
                            : '+ Pin Current Folder [P]',
                        style: TextStyle(
                          color: isCurrentPinned
                              ? p.selectedText
                              : p.cursorActiveText,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFavoriteRow(
    TcThemePalette p,
    FavoriteFolderItem item,
    int index,
    String currentPath,
  ) {
    final controller = widget.controller;
    final isSelected = index == controller.favoritesSelectedIndex;
    final isCurrent = item.path == currentPath && !item.isWorkspacePair;
    final keyBadge = index < 9 ? '${index + 1}' : '·';

    IconData rowIcon = CupertinoIcons.folder_fill;
    if (item.isWorkspacePair) {
      rowIcon = CupertinoIcons.square_split_2x1_fill;
    } else if (item.isRemote) {
      rowIcon = CupertinoIcons.cloud_fill;
    } else if (item.isCustomPinned) {
      rowIcon = CupertinoIcons.star_fill;
    } else if (item.label.startsWith('Home')) {
      rowIcon = CupertinoIcons.house_fill;
    } else if (item.label.startsWith('Desktop')) {
      rowIcon = CupertinoIcons.desktopcomputer;
    } else if (item.label.startsWith('Downloads')) {
      rowIcon = CupertinoIcons.arrow_down_circle_fill;
    } else if (item.label.startsWith('Documents')) {
      rowIcon = CupertinoIcons.doc_text_fill;
    } else if (item.label.startsWith('Applications')) {
      rowIcon = CupertinoIcons.app_badge_fill;
    } else if (item.category == 'Cloud Drives' || item.label.startsWith('iCloud')) {
      rowIcon = CupertinoIcons.cloud_fill;
    } else if (item.category == 'Volumes & Drives') {
      rowIcon = CupertinoIcons.device_laptop;
    }

    final displayPathText = item.isWorkspacePair
        ? '${item.path}  ⇄  ${item.targetPath}'
        : item.path;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => controller.launchFavoriteAtIndex(index),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? p.cursorActiveBg : p.paneBgEven,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: isSelected
                ? p.cursorActiveBorder
                : isCurrent
                ? p.primaryAccent.withValues(alpha: 0.6)
                : p.dividerColor,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 22,
              height: 20,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isSelected
                    ? p.cursorActiveText.withValues(alpha: 0.2)
                    : p.headerBg,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: isSelected ? p.cursorActiveText : p.dividerColor,
                  width: 1,
                ),
              ),
              child: Text(
                keyBadge,
                style: TextStyle(
                  color: isSelected ? p.cursorActiveText : p.primaryAccent,
                  fontSize: 11,
                  fontFamily: 'Menlo',
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              rowIcon,
              size: 14,
              color: isSelected
                  ? p.cursorActiveText
                  : item.isCustomPinned
                  ? p.selectedText
                  : p.dirIcon,
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 165,
              child: Row(
                children: [
                  if (item.isWorkspacePair)
                    Container(
                      margin: const EdgeInsets.only(right: 5),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? p.cursorActiveText.withValues(alpha: 0.2)
                            : p.primaryAccent.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Text(
                        'L+R',
                        style: TextStyle(
                          color: isSelected
                              ? p.cursorActiveText
                              : p.primaryAccent,
                          fontSize: 9,
                          fontFamily: 'Menlo',
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  Expanded(
                    child: Text(
                      item.label,
                      style: TextStyle(
                        color: isSelected
                            ? p.cursorActiveText
                            : p.fileImportantText,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                displayPathText,
                style: TextStyle(
                  color: isSelected
                      ? p.cursorActiveText.withValues(alpha: 0.85)
                      : p.semiHighlightedText,
                  fontSize: 11,
                  fontFamily: 'Menlo',
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 6),
            _miniActionBtn(
              p: p,
              isSelected: isSelected,
              label: '+Tab',
              onTap: () =>
                  controller.launchFavoriteAtIndex(index, inNewTab: true),
            ),
            if (!item.isWorkspacePair) ...[
              const SizedBox(width: 4),
              _miniActionBtn(
                p: p,
                isSelected: isSelected,
                label: '⇄ Other',
                onTap: () =>
                    controller.launchFavoriteAtIndex(index, inOtherPane: true),
              ),
            ],
            if (item.bookmarkId != null) ...[
              const SizedBox(width: 4),
              _miniActionBtn(
                p: p,
                isSelected: isSelected,
                label: '▲',
                onTap: () =>
                    controller.moveHotlistBookmark(item.bookmarkId!, -1),
              ),
              const SizedBox(width: 3),
              _miniActionBtn(
                p: p,
                isSelected: isSelected,
                label: '▼',
                onTap: () =>
                    controller.moveHotlistBookmark(item.bookmarkId!, 1),
              ),
              const SizedBox(width: 3),
              _miniActionBtn(
                p: p,
                isSelected: isSelected,
                label: '✎',
                onTap: () => _beginEditing(item),
              ),
            ],
            if (item.isCustomPinned) ...[
              const SizedBox(width: 4),
              GestureDetector(
                onTap: () {
                  if (item.bookmarkId != null) {
                    controller.removeHotlistBookmarkById(item.bookmarkId!);
                  } else {
                    controller.togglePinFolder(item.path);
                  }
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: p.dangerColor.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Icon(
                    CupertinoIcons.xmark,
                    size: 11,
                    color: isSelected ? p.cursorActiveText : p.dangerColor,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildInlineBookmarkEditor(TcThemePalette p, FavoriteFolderItem item) {
    final bmId = item.bookmarkId!;
    return Container(
      margin: const EdgeInsets.only(bottom: 6, left: 16, right: 4),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: p.headerBg,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: p.primaryAccent, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: CupertinoTextField(
                  controller: _aliasCtrl,
                  placeholder: 'Custom Display Alias',
                  placeholderStyle: TextStyle(color: p.mutedText, fontSize: 11),
                  style: TextStyle(
                    color: p.fileImportantText,
                    fontSize: 11.5,
                    fontFamily: 'Menlo',
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: p.paneBgOdd,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: p.dividerColor, width: 1),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: CupertinoTextField(
                  controller: _groupCtrl,
                  placeholder: 'Submenu Group (e.g. Work)',
                  placeholderStyle: TextStyle(color: p.mutedText, fontSize: 11),
                  style: TextStyle(
                    color: p.fileImportantText,
                    fontSize: 11.5,
                    fontFamily: 'Menlo',
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: p.paneBgOdd,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: p.dividerColor, width: 1),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              GestureDetector(
                onTap: () => setState(
                  () => _editAlsoSaveTarget = !_editAlsoSaveTarget,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _editAlsoSaveTarget
                          ? CupertinoIcons.checkmark_square_fill
                          : CupertinoIcons.square,
                      size: 14,
                      color: _editAlsoSaveTarget
                          ? p.primaryAccent
                          : p.mutedText,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Also save target dir (Dual-Pane L+R Pair)',
                      style: TextStyle(
                        color: p.semiHighlightedText,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => setState(() => _editingBookmarkId = null),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    'Cancel',
                    style: TextStyle(color: p.mutedText, fontSize: 11),
                  ),
                ),
              ),
              GestureDetector(
                onTap: () => _commitBookmarkEdit(bmId),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: p.primaryAccent,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    'Save Bookmark',
                    style: TextStyle(
                      color: p.cursorActiveText,
                      fontSize: 11,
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

  Widget _miniActionBtn({
    required TcThemePalette p,
    required bool isSelected,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
        decoration: BoxDecoration(
          color: isSelected
              ? p.cursorActiveText.withValues(alpha: 0.18)
              : p.headerBg,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: isSelected
                ? p.cursorActiveText.withValues(alpha: 0.45)
                : p.dividerColor,
            width: 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? p.cursorActiveText : p.semiHighlightedText,
            fontSize: 10,
            fontFamily: 'Menlo',
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildFooter(TcThemePalette p) {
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
              '[1–9] Jump • [Enter] Open • [⇧Enter] +Tab • [P] Pin Folder • [W] Pin L+R Pair • [⌥↑/↓] Reorder',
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
            '⌘B / Ctrl+D',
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
