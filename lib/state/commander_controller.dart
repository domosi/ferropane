import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../core/ffi_bridge.dart';
import '../core/models.dart';
import '../core/native_macos.dart';
import '../core/quick_commands.dart';
import '../core/session_store.dart';
import '../core/theme_palette.dart';

enum PaneSide { left, right }

enum DropTargetKind {
  pane,
  folderRow,
  parentRow,
  tab,
  breadcrumb,
}

enum DragOpMode {
  move,
  copy,
  noop,
  invalid,
}

class RegisteredDropZone {
  final String id;
  final PaneSide side;
  final DropTargetKind kind;
  final String targetDirPath;
  final String label;
  final bool isReadOnlyArchive;
  final int? tabIndex;
  final Rect? Function() boundsResolver;
  final Rect? Function()? scrollViewportResolver;

  const RegisteredDropZone({
    required this.id,
    required this.side,
    required this.kind,
    required this.targetDirPath,
    required this.label,
    this.isReadOnlyArchive = false,
    this.tabIndex,
    required this.boundsResolver,
    this.scrollViewportResolver,
  });

  int get specificity => kind == DropTargetKind.pane ? 1 : 10;
}

class ActiveDropHoverState {
  final String zoneId;
  final PaneSide side;
  final DropTargetKind kind;
  final String targetDirPath;
  final String targetLabel;
  final DragOpMode mode;
  final int itemCount;
  final String primaryItemName;
  final String? invalidReason;
  final Offset pointerPosition;

  const ActiveDropHoverState({
    required this.zoneId,
    required this.side,
    required this.kind,
    required this.targetDirPath,
    required this.targetLabel,
    required this.mode,
    required this.itemCount,
    required this.primaryItemName,
    this.invalidReason,
    required this.pointerPosition,
  });

  bool get isValid => mode == DragOpMode.move || mode == DragOpMode.copy;
}

enum ActiveDialog {
  none,
  lister,
  openWithPalette,
  defaultApps,
  favoritesHotlist,
  fileSearch,
  deepCompare,
  contentDiff,
  overwriteConflict,
  createFilePrompt,
  packArchive,
  unpackArchive,
  attributesModal,
  checksumModal,
  remoteConnections,
  customizeToolbar,
  copyConfirm,
  moveConfirm,
  mkdirPrompt,
  deleteConfirm,
  selectPattern,
  gotoPath,
}

class PaneTabController {
  final int rustPaneId;
  PaneSummaryModel summary;
  int cursorIndex = 0;
  int selectionAnchorIndex = 0;
  bool hasExplicitClickAnchor = false;
  final Set<int> activeShiftRangeRows = {};
  final ScrollController scrollController = ScrollController();

  /// When browsing inside a virtual .zip / .tar.gz / .7z archive:
  String? archiveFilePath;
  String? archiveMountDir;

  /// Saved selection paths for Total Commander Restore Selection (`Num /` / `⌥/`):
  List<String> savedSelectionPaths = [];

  /// Remote VFS async loading & local fallback state:
  String lastLocalPath = Platform.environment['HOME'] ?? '/';
  int activeRemoteLoadReqId = 0;
  String? loadingRemoteUri;
  String? pendingSelectChildName;

  bool get isRemoteVfs => isRemoteVfsUri(summary.currentPath);
  bool get isLoadingRemote =>
      activeRemoteLoadReqId > 0 && loadingRemoteUri != null;

  int _cachedStart = -1;
  int _cachedCount = 0;
  List<DirEntryModel> _cachedSlice = const [];

  PaneTabController({required this.rustPaneId, required this.summary});

  void cleanupArchiveStaging() {
    final mount = archiveMountDir;
    archiveFilePath = null;
    archiveMountDir = null;
    if (mount != null && mount.contains('/ferropane_vfs/')) {
      try {
        final dir = Directory(mount);
        if (dir.existsSync()) {
          dir.deleteSync(recursive: true);
        }
      } catch (_) {}
    }
  }

  bool get isInsideArchive =>
      archiveFilePath != null &&
      archiveMountDir != null &&
      summary.currentPath.startsWith(archiveMountDir!);

  String get displayPath {
    if (isInsideArchive) {
      final rel = summary.currentPath.substring(archiveMountDir!.length);
      return '${archiveFilePath!}$rel';
    }
    return summary.currentPath;
  }

  String get title {
    if (summary.isVirtualFeed) {
      return '🔍 ${summary.virtualTitle!}';
    }
    if (isInsideArchive) {
      final rel = summary.currentPath.substring(archiveMountDir!.length);
      final archiveName = archiveFilePath!.split('/').last;
      if (rel.isEmpty || rel == '/') {
        return '📦 $archiveName';
      }
      final sub = rel.split('/').where((s) => s.isNotEmpty).last;
      return '📦 $sub';
    }
    if (isRemoteVfs) {
      final badge = remoteProtocolBadge(summary.currentPath);
      final base = displayLocationBasename(summary.currentPath);
      return '☁ $badge:$base';
    }
    final p = summary.currentPath;
    final base = (p == '/' || p.isEmpty)
        ? '/'
        : (p.split('/').where((s) => s.isNotEmpty).lastOrNull ?? '/');
    return summary.branchView ? '🌿 $base' : base;
  }

  int get itemCount => summary.totalFiles + summary.totalDirs;

  String get parentContextLabel {
    if (isRemoteVfs) {
      final p = summary.currentPath;
      final idx = p.indexOf('://');
      if (idx > 0) {
        final rest = p.substring(idx + 3);
        final lastSlash = rest.lastIndexOf('/');
        if (lastSlash <= 0) return '${p.substring(0, idx + 3)}$rest';
        return '${p.substring(0, idx + 3)}${rest.substring(0, lastSlash)}/';
      }
    }
    final home = Platform.environment['HOME'] ?? '/Users';
    final p = displayPath;
    if (p == '/' || p.isEmpty) return 'Root /';
    if (p == home) return '/Users/';
    String clean = p;
    if (clean.startsWith('$home/')) {
      clean = '~/${clean.substring(home.length + 1)}';
    }
    final lastSlash = clean.lastIndexOf('/');
    if (lastSlash <= 0) return '/';
    return '${clean.substring(0, lastSlash)}/';
  }

  void invalidateCache() {
    _cachedStart = -1;
    _cachedCount = 0;
    _cachedSlice = const [];
  }

  DirEntryModel? getRow(TcRustBridge bridge, int index) {
    if (index < 0 || index >= summary.totalRows) return null;
    if (index < _cachedStart || index >= _cachedStart + _cachedCount) {
      _cachedStart = (index - 30).clamp(0, summary.totalRows);
      _cachedCount = 120;
      _cachedSlice = bridge.getVisibleSlice(
        rustPaneId,
        _cachedStart,
        _cachedCount,
      );
    }
    final offset = index - _cachedStart;
    if (offset >= 0 && offset < _cachedSlice.length) {
      return _cachedSlice[offset];
    }
    return null;
  }

  void dispose(TcRustBridge bridge) {
    if (activeRemoteLoadReqId > 0) {
      bridge.vfsListAsyncCancel(rustPaneId);
      activeRemoteLoadReqId = 0;
      loadingRemoteUri = null;
    }
    cleanupArchiveStaging();
    scrollController.dispose();
    bridge.destroyPane(rustPaneId);
  }
}

class CommanderController extends ChangeNotifier
    implements NativeDragDropDelegate {
  final TcRustBridge _bridge = TcRustBridge.instance;
  final ValueChanged<UiFrameworkMode> onUiFrameworkChanged;

  UiFrameworkMode _uiFramework;
  TcThemeId _themeId;
  PaneSide activeSide = PaneSide.left;
  double splitRatio = 0.5;
  bool showHidden = false;

  final List<PaneTabController> leftTabs = [];
  final List<PaneTabController> rightTabs = [];
  int activeLeftTabIndex = 0;
  int activeRightTabIndex = 0;

  ActiveDialog activeDialog = ActiveDialog.none;
  final TextEditingController dialogTextController = TextEditingController();
  final FocusNode dialogInputFocusNode = FocusNode(
    debugLabel: 'DialogInputFocus',
  );

  bool deleteUseTrash = true;
  bool patternSelectMode = true;

  // Built-in F3 Lister state (modeCode: 0 = Auto, 1 = Text, 3 = Hex)
  ListerSliceModel? listerSlice;
  bool listerHexMode = false;
  int listerModeCode = 0;
  String listerEncoding = 'auto';
  bool listerWrapLines = true;
  int listerOffset = 0;
  bool listerSearchBarVisible = false;
  bool listerSearchCaseSensitive = false;
  bool listerSearchRegex = false;
  bool listerSearchHex = false;
  String? listerSearchStatus;
  final TextEditingController listerSearchController = TextEditingController();
  final FocusNode listerSearchFocusNode = FocusNode(
    debugLabel: 'ListerSearchFocus',
  );

  // Embedded Quick View Panel (Ctrl+Q) state
  bool quickViewEnabled = false;
  bool quickViewForceHex = false;
  bool quickViewWrap = true;
  ListerSliceModel? quickViewSlice;
  ArchiveInspectResultModel? quickViewArchiveInfo;

  // Overwrite Conflict Resolution & Background Transfer Queue (F2) state
  ConflictCheckResultModel? activeConflictCheck;
  String pendingConflictOpKind = 'copy'; // 'copy' or 'move'
  List<String> pendingConflictSources = const [];
  String pendingConflictDestDir = '';
  bool pendingConflictUseQueue = false;
  bool pendingConflictClearPasteboardCut = false;
  TransferQueueStatusModel transferQueueStatus =
      const TransferQueueStatusModel();
  Timer? _transferPollTimer;
  int _lastSeenTransferEpoch = 0;

  // Archive Pack (Alt+F5) & Unpack (Alt+F9) state
  String packArchiveFormat = 'zip'; // 'zip', '7z', 'tar.gz', 'tar.xz', 'tar.bz2', 'tar'
  bool packOverwriteExisting = true;
  bool unpackEachToSubfolder = true;

  // Permissions / Attributes / Quarantine (⌘I / Alt+Enter) & Checksums (⇧⌘K) state
  FileAttributesModel? activeAttributesInfo;
  int editModeBits = 0x1A4; // 0644 octal
  bool attrsApplyMode = true;
  bool attrsApplyMtime = false;
  bool attrsClearQuarantine = false;
  bool attrsRecursive = false;
  final TextEditingController attrsOctalController = TextEditingController();
  final TextEditingController attrsMtimeController = TextEditingController();

  ChecksumBatchResultModel? activeChecksumBatch;
  ChecksumVerifyResultModel? activeChecksumVerify;
  final TextEditingController checksumExpectedController =
      TextEditingController();

  // Compare Files by Content (⇧⌘D) state
  FileContentDiffResultModel? activeDiffResult;
  bool diffIgnoreWhitespace = false;
  bool diffIgnoreCase = false;
  bool diffOnlyChanges = false;
  int currentDiffHunkPos = 0;
  bool returnToDeepCompareAfterDiff = false;
  final ScrollController diffScrollController = ScrollController();

  // Bottom Interactive Command-Line Prompt state
  final TextEditingController commandLineController = TextEditingController();
  final FocusNode commandLineFocusNode = FocusNode(
    debugLabel: 'CommandLineFocus',
  );
  final List<String> commandHistory = [];
  int commandHistoryCursor = -1;
  bool isCommandRunning = false;
  bool commandOutputVisible = false;
  String lastExecutedCommand = '';
  String lastCommandOutput = '';
  int? lastCommandExitCode;

  // Separate Default Apps for Open (Enter) vs Edit (F4) + Global Editor/Terminal
  final Map<String, String> defaultOpenAppsByExt = {};
  final Map<String, String> defaultEditAppsByExt = {};
  String defaultGlobalEditor = '';
  String defaultTerminalApp = '';

  DirEntryModel? openWithTargetEntry;
  List<OpenWithAppInfo> openWithApps = const [];
  int openWithSelectedIndex = 0;
  bool openWithForEditRole = false;
  bool openWithRememberForOpen = false;
  bool openWithRememberForEdit = false;

  // Right-mouse-button Total Commander paint-sweep selection & instant double-click state
  bool isRightPaintSelecting = false;
  bool _rightPaintTargetValue = true;
  PaneSide? _rightPaintSide;
  int? _lastRightPaintRow;
  double _rightPaintListViewportTopY = 0.0;
  Duration? lastRowPointerUpTimeStamp;
  Duration? _lastPrimaryRowTapStamp;
  PaneSide? _lastPrimaryRowTapSide;
  int? _lastPrimaryRowTapIndex;
  bool didLastPointerPressDrag = false;

  // Clipboard Cut/Copy visual state
  final Set<String> cutPaths = {};

  Offset? contextMenuPosition;
  DirEntryModel? contextMenuEntry;

  // Deep Compare (Synchronize Directories) state
  DirCompareResultModel? compareResult;
  bool deepCompareByContent = true;
  bool compareShowOnlyLeft = true;
  bool compareShowDifferent = true;
  bool compareShowOnlyRight = true;
  bool compareShowIdentical = false;
  bool compareAsymmetric = false;
  final TextEditingController compareMaskController = TextEditingController();
  final Map<String, String> compareActionOverrides = {};

  // ★ Directory Hotlist & macOS Favorites state (Dual-Pane Pairs, Groups, Aliases)
  final List<String> customFavorites = [];
  final List<HotlistBookmarkModel> hotlistBookmarks = [];
  final Set<String> collapsedHotlistGroups = {};
  PaneSide favoritesTargetSide = PaneSide.left;
  int favoritesSelectedIndex = 0;

  // ☁ Remote VFS (SFTP / FTP / FTPS / SMB / S3 / WebDAV) & F4 Auto-Upload state
  final List<VfsProfileModel> vfsProfiles = [];
  List<SshHostModel> discoveredSshHosts = const [];
  List<CloudStorageDriveInfo> discoveredCloudDrives = const [];
  PaneSide remoteModalTargetSide = PaneSide.left;
  Timer? _remotePollTimer;
  final Map<String, RemoteEditSessionModel> activeRemoteEdits = {};
  AppLifecycleListener? _appLifecycleListener;

  // ✎ User-Customizable Quick Toolbar Item IDs (Option 1 Clustered Bar)
  final List<String> quickToolbarIds = [];

  // Type-Ahead Prefix Jump & Inline Filename Highlighting state
  String typeAheadQuery = '';
  DateTime? _lastTypeAheadKeyTime;
  Timer? _typeAheadClearTimer;
  List<int> typeAheadMatchIndices = const [];
  int typeAheadCurrentMatchPos = 0;

  // Recursive Easy File Search (⌘F / Alt+F7) state
  final TextEditingController searchNameController = TextEditingController();
  final TextEditingController searchContentController = TextEditingController();
  final FocusNode searchNameFocusNode = FocusNode(
    debugLabel: 'SearchNameFocus',
  );
  bool searchRecursive = true;
  bool searchCaseSensitive = false;
  bool searchUseRegex = false;
  int searchMinSizeBytes = 0;
  int searchMaxAgeDays = 0;
  DirSearchResultModel? searchResult;
  int searchSelectedIndex = 0;

  // In-Place File & Folder Rename (F2 / Shift+F6) state
  PaneSide? inlineRenameSide;
  int? inlineRenameRowIndex;
  String? inlineRenameOriginalPath;
  final TextEditingController inlineRenameController = TextEditingController();
  final FocusNode inlineRenameFocusNode = FocusNode(
    debugLabel: 'InlineRenameFocus',
  );

  // Drag & Drop (Inter-Pane, Subfolder/Tab/Breadcrumb, External AppKit In/Out) state
  final Map<String, RegisteredDropZone> _dropZones = {};
  final Set<String> activeDragSourcePaths = {};
  PaneSide? activeDragSourceSide;
  ActiveDropHoverState? activeDropHover;
  bool isFallbackFlutterDragActive = false;
  Offset? fallbackDragPointerPosition;
  DateTime? _lastDragAutoScrollTime;

  String statusBanner =
      'Ready — ⌘C/⌘V: Copy & Paste | ⌥1–3: Child Dir Levels | ⌘,: Default Apps';
  bool filterBarVisible = false;

  static const double rowExtent = 28.0;
  static const int maxTextClipboardBytes = 10 * 1024 * 1024; // 10 MB

  CommanderController({
    required SessionData initialSession,
    required this.onUiFrameworkChanged,
  }) : _uiFramework = initialSession.uiFramework,
       _themeId = initialSession.themeId,
       showHidden = initialSession.showHidden,
       defaultGlobalEditor = initialSession.defaultGlobalEditor,
       defaultTerminalApp = initialSession.defaultTerminalApp {
    defaultOpenAppsByExt.addAll(initialSession.defaultOpenAppsByExt);
    defaultEditAppsByExt.addAll(initialSession.defaultEditAppsByExt);
    customFavorites.addAll(initialSession.favoriteFolders);
    hotlistBookmarks.addAll(initialSession.hotlistBookmarks);
    quickToolbarIds.addAll(
      QuickCommandsCatalog.sanitizeIds(initialSession.quickToolbarItems),
    );
    for (final p in initialSession.vfsProfiles) {
      vfsProfiles.add(p);
      _bridge.vfsUpsertProfile(p);
      _hydrateVfsSecretAsync(p.id);
    }
    for (final path in initialSession.leftTabs) {
      leftTabs.add(
        _createTab(path, initialDepth: initialSession.leftTreeDepth),
      );
    }
    for (final path in initialSession.rightTabs) {
      rightTabs.add(
        _createTab(path, initialDepth: initialSession.rightTreeDepth),
      );
    }
    if (leftTabs.isEmpty) {
      leftTabs.add(
        _createTab(
          Platform.environment['HOME'] ?? '/',
          initialDepth: initialSession.leftTreeDepth,
        ),
      );
    }
    if (rightTabs.isEmpty) {
      rightTabs.add(
        _createTab(
          Platform.environment['HOME'] ?? '/',
          initialDepth: initialSession.rightTreeDepth,
        ),
      );
    }
    activeLeftTabIndex = initialSession.activeLeftTab.clamp(
      0,
      leftTabs.length - 1,
    );
    activeRightTabIndex = initialSession.activeRightTab.clamp(
      0,
      rightTabs.length - 1,
    );
    NativeMacosBridge.bindDragDropDelegate(this);
    _appLifecycleListener = AppLifecycleListener(
      onResume: () {
        syncModifiedRemoteEdits();
      },
    );
  }

  UiFrameworkMode get uiFramework => _uiFramework;
  TcThemeId get themeId => _themeId;
  TcThemePalette get palette => TcThemePalette.of(_themeId);

  PaneTabController get leftTab => leftTabs[activeLeftTabIndex];
  PaneTabController get rightTab => rightTabs[activeRightTabIndex];

  PaneTabController get activeTab =>
      activeSide == PaneSide.left ? leftTab : rightTab;
  PaneTabController get inactiveTab =>
      activeSide == PaneSide.left ? rightTab : leftTab;

  List<PaneTabController> tabsFor(PaneSide side) =>
      side == PaneSide.left ? leftTabs : rightTabs;

  int activeTabIndexFor(PaneSide side) =>
      side == PaneSide.left ? activeLeftTabIndex : activeRightTabIndex;

  PaneTabController tabFor(PaneSide side) =>
      side == PaneSide.left ? leftTab : rightTab;

  bool isPathCut(String fullPath) => cutPaths.contains(fullPath);

  PaneTabController _createTab(String path, {int initialDepth = 0}) {
    final id = _bridge.createPane(path);
    if (showHidden) {
      _bridge.setShowHidden(id, true);
    }
    if (initialDepth > 0) {
      _bridge.setMaxDepth(id, initialDepth);
    }
    final summary = _bridge.getSummary(id);
    final tab = PaneTabController(rustPaneId: id, summary: summary);
    if (!isRemoteVfsUri(summary.currentPath)) {
      tab.lastLocalPath = summary.currentPath;
    } else if (isRemoteVfsUri(path)) {
      _startAsyncRemoteNavigation(tab, path);
    }
    return tab;
  }

  void _refreshTab(PaneTabController tab, {bool clampCursor = true}) {
    tab.invalidateCache();
    tab.summary = _bridge.getSummary(tab.rustPaneId);
    if (clampCursor) {
      if (tab.summary.totalRows == 0) {
        tab.cursorIndex = 0;
      } else if (tab.cursorIndex >= tab.summary.totalRows) {
        tab.cursorIndex = tab.summary.totalRows - 1;
      }
    }
  }

  void persistSession() {
    SessionStore.save(
      SessionData(
        uiFramework: _uiFramework,
        themeId: _themeId,
        leftTabs: leftTabs.map((t) => t.summary.currentPath).toList(),
        activeLeftTab: activeLeftTabIndex,
        rightTabs: rightTabs.map((t) => t.summary.currentPath).toList(),
        activeRightTab: activeRightTabIndex,
        showHidden: showHidden,
        leftTreeDepth: leftTab.summary.maxDepth,
        rightTreeDepth: rightTab.summary.maxDepth,
        defaultOpenAppsByExt: Map<String, String>.from(defaultOpenAppsByExt),
        defaultEditAppsByExt: Map<String, String>.from(defaultEditAppsByExt),
        defaultGlobalEditor: defaultGlobalEditor,
        defaultTerminalApp: defaultTerminalApp,
        favoriteFolders: List<String>.from(customFavorites),
        hotlistBookmarks: List<HotlistBookmarkModel>.from(hotlistBookmarks),
        vfsProfiles: List<VfsProfileModel>.from(vfsProfiles),
        quickToolbarItems: List<String>.from(quickToolbarIds),
      ),
    );
  }

  void setTheme(TcThemeId newTheme) {
    if (_themeId == newTheme) return;
    _themeId = newTheme;
    persistSession();
    statusBanner = 'Switched color theme to ${newTheme.shortLabel}';
    notifyListeners();
  }

  void setUiFramework(UiFrameworkMode mode) {
    if (_uiFramework == mode) return;
    _uiFramework = mode;
    persistSession();
    statusBanner = 'Switched UI framework to ${mode.label}';
    onUiFrameworkChanged(mode);
    notifyListeners();
  }

  void setSplitRatio(double ratio) {
    splitRatio = ratio.clamp(0.2, 0.8);
    notifyListeners();
  }

  void setActiveSide(PaneSide side) {
    if (activeSide == side) return;
    activeSide = side;
    filterBarVisible = activeTab.summary.filterQuery.isNotEmpty;
    _refreshQuickViewPreview();
    notifyListeners();
  }

  void toggleActiveSide() {
    setActiveSide(
      activeSide == PaneSide.left ? PaneSide.right : PaneSide.left,
    );
  }

  // --- Tab management ---
  void addNewTab({PaneSide? side, String? path}) {
    final targetSide = side ?? activeSide;
    final currentTab = tabFor(targetSide);
    final newTab = _createTab(
      path ?? currentTab.summary.currentPath,
      initialDepth: currentTab.summary.maxDepth,
    );
    if (targetSide == PaneSide.left) {
      leftTabs.add(newTab);
      activeLeftTabIndex = leftTabs.length - 1;
    } else {
      rightTabs.add(newTab);
      activeRightTabIndex = rightTabs.length - 1;
    }
    persistSession();
    notifyListeners();
  }

  void closeTab(PaneSide side, int index) {
    final list = tabsFor(side);
    if (list.length <= 1) return;
    final removed = list.removeAt(index);
    removed.dispose(_bridge);
    if (side == PaneSide.left) {
      activeLeftTabIndex = activeLeftTabIndex.clamp(0, leftTabs.length - 1);
    } else {
      activeRightTabIndex = activeRightTabIndex.clamp(0, rightTabs.length - 1);
    }
    persistSession();
    notifyListeners();
  }

  void selectTab(PaneSide side, int index) {
    activeSide = side;
    if (side == PaneSide.left) {
      activeLeftTabIndex = index.clamp(0, leftTabs.length - 1);
    } else {
      activeRightTabIndex = index.clamp(0, rightTabs.length - 1);
    }
    filterBarVisible = activeTab.summary.filterQuery.isNotEmpty;
    persistSession();
    notifyListeners();
  }

  // --- X-Level Child Directory Tree Controls (Option A: Indented Tree) ---
  void setTreeDepth(int depth, {PaneSide? side}) {
    final targetSide = side ?? activeSide;
    activeSide = targetSide;
    final tab = tabFor(targetSide);
    final clamped = depth.clamp(0, 5);
    final prevFocusedPath = getRow(tab, tab.cursorIndex)?.fullPath;

    _bridge.setMaxDepth(tab.rustPaneId, clamped);
    _refreshTab(tab, clampCursor: true);

    if (prevFocusedPath != null) {
      _restoreCursorToPath(tab, prevFocusedPath);
    }
    persistSession();
    statusBanner = clamped == 0
        ? '📁 Tree View: Flat (L0)'
        : '🌲 Tree View: Showing child directories up to level L$clamped${tab.summary.treeTruncated ? " (capped at 5,000 items)" : ""}';
    notifyListeners();
  }

  void toggleFolderExpandAtRow({PaneSide? side, int? rowIndex}) {
    final targetSide = side ?? activeSide;
    activeSide = targetSide;
    final tab = tabFor(targetSide);
    final idx = rowIndex ?? tab.cursorIndex;
    final entry = getRow(tab, idx);
    if (entry == null || entry.isParent || !entry.isDir) return;

    final targetPath = entry.fullPath;
    final nowExpanded = _bridge.toggleDirExpand(tab.rustPaneId, targetPath);
    _refreshTab(tab, clampCursor: true);
    _restoreCursorToPath(tab, targetPath);
    statusBanner = nowExpanded
        ? '▾ Expanded ${entry.relPath}'
        : '▸ Collapsed ${entry.relPath}';
    notifyListeners();
  }

  void expandOrStepRight() {
    final tab = activeTab;
    final entry = focusedEntry;
    if (entry == null || entry.isParent) return;
    if (entry.isDir && !entry.isAppBundle) {
      if (!entry.isExpanded && entry.hasChildren) {
        toggleFolderExpandAtRow();
      } else if (entry.isExpanded &&
          tab.cursorIndex + 1 < tab.summary.totalRows) {
        moveCursorBy(1);
      }
    }
  }

  void collapseOrStepLeft() {
    final tab = activeTab;
    final entry = focusedEntry;
    if (entry == null || entry.isParent) return;
    if (entry.isDir && entry.isExpanded) {
      toggleFolderExpandAtRow();
      return;
    }
    if (entry.depth > 0) {
      final parentPath = File(entry.fullPath).parent.path;
      _restoreCursorToPath(tab, parentPath);
      notifyListeners();
    }
  }

  void _restoreCursorToPath(PaneTabController tab, String fullPath) {
    for (int i = 0; i < tab.summary.totalRows; i++) {
      final row = getRow(tab, i);
      if (row != null && row.fullPath == fullPath) {
        tab.cursorIndex = i;
        _scrollCursorIntoView(tab);
        return;
      }
    }
  }

  // --- Navigation & Cursor ---
  DirEntryModel? getRow(PaneTabController tab, int index) {
    return tab.getRow(_bridge, index);
  }

  DirEntryModel? get focusedEntry => getRow(activeTab, activeTab.cursorIndex);

  void setCursor(
    PaneSide side,
    int index, {
    bool ensureVisible = true,
    bool updateAnchor = true,
  }) {
    activeSide = side;
    final tab = tabFor(side);
    if (tab.summary.totalRows == 0) {
      tab.cursorIndex = 0;
    } else {
      tab.cursorIndex = index.clamp(0, tab.summary.totalRows - 1);
    }
    if (updateAnchor) {
      tab.selectionAnchorIndex = tab.cursorIndex;
      tab.activeShiftRangeRows.clear();
    }
    if (ensureVisible) {
      _scrollCursorIntoView(tab);
    }
    _refreshQuickViewPreview();
    notifyListeners();
  }

  void moveCursorBy(int delta) {
    final tab = activeTab;
    tab.hasExplicitClickAnchor = false;
    setCursor(activeSide, tab.cursorIndex + delta);
  }

  void moveCursorToStart() {
    activeTab.hasExplicitClickAnchor = false;
    setCursor(activeSide, 0);
  }

  void moveCursorToEnd() {
    activeTab.hasExplicitClickAnchor = false;
    setCursor(activeSide, activeTab.summary.totalRows - 1);
  }

  void _scrollCursorIntoView(PaneTabController tab) {
    if (!tab.scrollController.hasClients) return;
    final pos = tab.scrollController.position;
    final itemTop = tab.cursorIndex * rowExtent;
    final itemBottom = itemTop + rowExtent;
    if (itemTop < pos.pixels) {
      tab.scrollController.jumpTo(itemTop);
    } else if (itemBottom > pos.pixels + pos.viewportDimension) {
      tab.scrollController.jumpTo(
        (itemBottom - pos.viewportDimension).clamp(0.0, pos.maxScrollExtent),
      );
    }
  }

  void navigateToPath(
    String path, {
    PaneSide? side,
    String? selectChildName,
  }) {
    clearTypeAhead();
    if (inlineRenameSide != null) {
      inlineRenameSide = null;
      inlineRenameRowIndex = null;
      inlineRenameOriginalPath = null;
    }
    final targetSide = side ?? activeSide;
    final tab = tabFor(targetSide);
    final prevPath = tab.summary.currentPath;

    // If stepping out of the root of a virtual archive via ".." or breadcrumb, return to the archive's parent folder
    if (tab.archiveMountDir != null &&
        tab.archiveFilePath != null &&
        !path.startsWith(tab.archiveMountDir!)) {
      final archiveParent = Directory(tab.archiveMountDir!).parent.path;
      final hostFile = File(tab.archiveFilePath!);
      final hostName = hostFile.uri.pathSegments.isNotEmpty
          ? hostFile.uri.pathSegments.last
          : null;
      final hostDir = hostFile.parent.path;
      tab.cleanupArchiveStaging();
      if (path == archiveParent) {
        navigateToPath(
          hostDir,
          side: targetSide,
          selectChildName: hostName,
        );
        statusBanner = 'Exited archive → $hostDir';
        return;
      }
    }

    if (isRemoteVfsUri(path)) {
      _startAsyncRemoteNavigation(
        tab,
        path,
        selectChildName: selectChildName,
      );
      return;
    }

    if (tab.isLoadingRemote) {
      _bridge.vfsListAsyncCancel(tab.rustPaneId);
      tab.activeRemoteLoadReqId = 0;
      tab.loadingRemoteUri = null;
      tab.pendingSelectChildName = null;
    }

    if (_bridge.loadDirectory(tab.rustPaneId, path)) {
      _refreshTab(tab, clampCursor: false);
      tab.lastLocalPath = tab.summary.currentPath;
      tab.cursorIndex = 0;
      tab.selectionAnchorIndex = 0;
      tab.hasExplicitClickAnchor = false;
      tab.activeShiftRangeRows.clear();
      final targetChild =
          selectChildName ??
          ((prevPath.startsWith(tab.summary.currentPath) &&
                  prevPath != tab.summary.currentPath)
              ? prevPath
                    .substring(tab.summary.currentPath.length)
                    .split('/')
                    .where((s) => s.isNotEmpty)
                    .firstOrNull
              : null);
      if (targetChild != null) {
        for (int i = 0; i < tab.summary.totalRows; i++) {
          final row = getRow(tab, i);
          if (row != null && row.name == targetChild && row.depth == 0) {
            tab.cursorIndex = i;
            break;
          }
        }
      }
      filterBarVisible = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollCursorIntoView(tab);
      });
      persistSession();
      statusBanner = tab.isInsideArchive
          ? '📦 Inside Archive: ${tab.displayPath}'
          : 'Opened ${tab.summary.currentPath}';
    } else {
      _refreshTab(tab);
      statusBanner = tab.summary.errorMessage ?? 'Cannot open $path';
    }
    _refreshQuickViewPreview();
    notifyListeners();
  }

  void navigateUp() {
    final tab = activeTab;
    if (tab.summary.isVirtualFeed) {
      final base = tab.summary.currentPath;
      navigateToPath(base);
      statusBanner = 'Exited search results → $base';
      return;
    }
    if (tab.summary.branchView) {
      toggleBranchView(selectedOnly: false);
      return;
    }
    if (tab.isInsideArchive && tab.summary.currentPath == tab.archiveMountDir) {
      final hostFile = File(tab.archiveFilePath!);
      final hostDir = hostFile.parent.path;
      final hostName = hostFile.path.split('/').last;
      tab.cleanupArchiveStaging();
      navigateToPath(hostDir, selectChildName: hostName);
      statusBanner = 'Exited archive $hostName';
      return;
    }
    final current = tab.summary.currentPath;
    if (isRemoteVfsUri(current)) {
      final firstRow = getRow(tab, 0);
      if (firstRow != null && firstRow.isParent) {
        final childSeg = current
            .replaceAll(RegExp(r'/+$'), '')
            .split('/')
            .where((s) => s.isNotEmpty)
            .lastOrNull;
        navigateToPath(firstRow.fullPath, selectChildName: childSeg);
      } else {
        statusBanner =
            'At root of remote VFS ($current) — click Disconnect to return to local disk';
        notifyListeners();
      }
      return;
    }
    final parent = Directory(current).parent.path;
    if (parent != current) {
      navigateToPath(parent);
    }
  }

  // --- Flat Branch View (Ctrl+B / Ctrl+Shift+B) ---
  void toggleBranchView({bool selectedOnly = false, PaneSide? side}) {
    final targetSide = side ?? activeSide;
    activeSide = targetSide;
    final tab = tabFor(targetSide);
    final nextEnabled = !tab.summary.branchView;
    final prevFocusedPath = getRow(tab, tab.cursorIndex)?.fullPath;

    _bridge.setBranchView(
      tab.rustPaneId,
      nextEnabled,
      selectedOnly: selectedOnly,
    );
    _refreshTab(tab, clampCursor: true);
    if (prevFocusedPath != null) {
      _restoreCursorToPath(tab, prevFocusedPath);
    }
    statusBanner = nextEnabled
        ? '🌿 Flat Branch View (${tab.summary.totalFiles} files${tab.summary.treeTruncated ? ", capped at 50k" : ""}) — Sort globally by Size/Date/Ext, Backspace or Ctrl+B to exit'
        : '📁 Exited Branch View → ${tab.summary.currentPath}';
    _refreshQuickViewPreview();
    notifyListeners();
  }

  /// Enters inside a directory or macOS .app bundle (Show Package Contents, Cmd+Down)
  Future<void> enterDirectoryOrPackageContents({DirEntryModel? target}) async {
    closeContextMenu();
    final entry = target ?? focusedEntry;
    if (entry == null) return;
    if (entry.isParent) {
      navigateUp();
      return;
    }
    if (entry.isDir) {
      navigateToPath(entry.fullPath);
      return;
    }
    if (entry.isArchive) {
      await browseArchiveInPane(entry);
    }
  }

  /// Opens a .zip / .tar.gz archive directly inside the pane as a virtual folder (Total Commander VFS mode)
  Future<void> browseArchiveInPane(
    DirEntryModel entry, {
    PaneSide? side,
  }) async {
    closeContextMenu();
    final targetSide = side ?? activeSide;
    final tab = tabFor(targetSide);
    statusBanner = '📦 Opening archive ${entry.name}...';
    notifyListeners();

    final safeKey =
        '${entry.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}_${entry.modifiedSec}_${entry.size}';
    final vfsBase = Directory('${Directory.systemTemp.path}/ferropane_vfs');
    final stagingDir = Directory('${vfsBase.path}/$safeKey');

    bool ready = stagingDir.existsSync() && stagingDir.listSync().isNotEmpty;
    if (!ready) {
      if (stagingDir.existsSync()) {
        try {
          stagingDir.deleteSync(recursive: true);
        } catch (_) {}
      }
      ready = await NativeMacosBridge.extractArchiveToDirectory(
        entry.fullPath,
        stagingDir.path,
      );
    }

    if (!ready || !stagingDir.existsSync()) {
      statusBanner = 'Failed to open archive ${entry.name}';
      notifyListeners();
      return;
    }

    final resolvedMount = stagingDir.resolveSymbolicLinksSync();
    tab.archiveFilePath = entry.fullPath;
    tab.archiveMountDir = resolvedMount;
    navigateToPath(resolvedMount, side: targetSide);
    statusBanner =
        '📦 Browsing ${entry.name} — Press F3 to view, F5 to extract selected, Backspace to exit';
    notifyListeners();
  }

  /// Extracts an archive either into a subfolder in the current pane or into the opposite pane
  Future<void> extractArchive(
    DirEntryModel entry, {
    required bool toOtherPane,
  }) async {
    closeContextMenu();
    final baseDir = toOtherPane
        ? inactiveTab.summary.currentPath
        : activeTab.summary.currentPath;
    final destDir = '$baseDir/${entry.archiveBaseName}';
    statusBanner = '📦 Extracting ${entry.name} to $destDir...';
    notifyListeners();

    final ok = await NativeMacosBridge.extractArchiveToDirectory(
      entry.fullPath,
      destDir,
    );
    reloadBothPanes();
    statusBanner = ok
        ? '📦 Extracted ${entry.name} → $destDir'
        : 'Failed to extract ${entry.name}';
    notifyListeners();
  }

  /// Mounts a .dmg disk image and navigates the pane directly into the mounted `/Volumes/<Disk>`
  Future<void> mountAndOpenDiskImage(
    DirEntryModel entry, {
    PaneSide? side,
  }) async {
    closeContextMenu();
    final targetSide = side ?? activeSide;
    statusBanner = '💿 Mounting disk image ${entry.name}...';
    notifyListeners();

    final mountPoint = await NativeMacosBridge.mountDiskImage(entry.fullPath);
    if (mountPoint != null && Directory(mountPoint).existsSync()) {
      navigateToPath(mountPoint, side: targetSide);
      statusBanner = '💿 Mounted ${entry.name} → $mountPoint';
    } else {
      await NativeMacosBridge.openFile(entry.fullPath);
      statusBanner = '💿 Opened ${entry.name} with DiskImageMounter';
    }
    notifyListeners();
  }

  /// Unmounts / ejects a mounted volume under /Volumes
  Future<void> ejectVolumePath(String volumePath) async {
    closeContextMenu();
    statusBanner = '⏏ Ejecting $volumePath...';
    notifyListeners();
    final ok = await NativeMacosBridge.ejectVolume(volumePath);
    if (ok) {
      if (leftTab.summary.currentPath.startsWith(volumePath)) {
        navigateToPath('/Volumes', side: PaneSide.left);
      }
      if (rightTab.summary.currentPath.startsWith(volumePath)) {
        navigateToPath('/Volumes', side: PaneSide.right);
      }
      reloadBothPanes();
      statusBanner = '⏏ Ejected $volumePath';
    } else {
      statusBanner = 'Could not eject $volumePath (volume may be busy)';
    }
    notifyListeners();
  }

  /// Smart Enter / Double-Click execution (uses defaultOpenAppsByExt, distinct from F4 Edit)
  Future<void> activateFocusedEntry() async {
    final entry = focusedEntry;
    if (entry == null) return;

    if (entry.isParent) {
      navigateUp();
      return;
    }

    if (entry.isAppBundle) {
      statusBanner =
          '🚀 Launching ${entry.name}... (Tip: Press ⌘↓ to browse Package Contents)';
      notifyListeners();
      await NativeMacosBridge.openFile(entry.fullPath);
      return;
    }

    if (entry.isDir) {
      navigateToPath(entry.fullPath);
      return;
    }

    if (isRemoteVfsUri(entry.fullPath)) {
      await _openOrEditRemoteFile(entry, forEdit: false);
      return;
    }

    // Check explicit Default Open app override for this extension first
    final extKey = entry.ext.toLowerCase();
    final rememberedOpenApp = defaultOpenAppsByExt[extKey];
    if (rememberedOpenApp != null &&
        rememberedOpenApp.isNotEmpty &&
        Directory(rememberedOpenApp).existsSync()) {
      final appName = rememberedOpenApp.split('/').last.replaceAll('.app', '');
      statusBanner = 'Opened ${entry.name} with $appName (Default Open)';
      notifyListeners();
      await NativeMacosBridge.openFileWithApp(
        entry.fullPath,
        rememberedOpenApp,
      );
      return;
    }

    if (entry.isChecksumManifest) {
      openChecksumModal(manifestToVerify: entry.fullPath);
      return;
    }

    if (entry.isArchive) {
      await browseArchiveInPane(entry);
      return;
    }

    if (entry.isDiskImage) {
      await mountAndOpenDiskImage(entry);
      return;
    }

    if (entry.isExecutableScript) {
      statusBanner =
          '⚡ Executing ${entry.name} in Terminal... (Press F4 to edit, F3 to view)';
      notifyListeners();
      final ran = await NativeMacosBridge.runExecutableInTerminal(
        entry.fullPath,
      );
      if (ran) return;
    }

    statusBanner = 'Opening ${entry.name}...';
    notifyListeners();
    final ok = await NativeMacosBridge.openFile(entry.fullPath);
    if (!ok) {
      openLister();
    }
  }

  void syncOtherPaneToActive() {
    navigateToPath(
      activeTab.summary.currentPath,
      side: activeSide == PaneSide.left ? PaneSide.right : PaneSide.left,
    );
  }

  void reloadBothPanes() {
    for (final t in leftTabs) {
      _bridge.reloadPane(t.rustPaneId);
      _refreshTab(t);
    }
    for (final t in rightTabs) {
      _bridge.reloadPane(t.rustPaneId);
      _refreshTab(t);
    }
    notifyListeners();
  }

  // --- Sorting, Hidden Files, Quick Filter ---
  void toggleSort(PaneSide side, SortField field) {
    activeSide = side;
    final tab = tabFor(side);
    final asc = (tab.summary.sortField == field)
        ? !tab.summary.sortAscending
        : (field == SortField.name || field == SortField.extension);
    _bridge.setSort(tab.rustPaneId, field, asc);
    _refreshTab(tab);
    notifyListeners();
  }

  void toggleHiddenFiles() {
    showHidden = !showHidden;
    for (final t in [...leftTabs, ...rightTabs]) {
      _bridge.setShowHidden(t.rustPaneId, showHidden);
      _refreshTab(t);
    }
    persistSession();
    statusBanner = showHidden ? 'Showing hidden dotfiles' : 'Hiding dotfiles';
    notifyListeners();
  }

  void setQuickFilter(String query) {
    final tab = activeTab;
    _bridge.setFilter(tab.rustPaneId, query);
    _refreshTab(tab);
    filterBarVisible = query.isNotEmpty || filterBarVisible;
    notifyListeners();
  }

  void toggleQuickFilterBar() {
    filterBarVisible = !filterBarVisible;
    if (!filterBarVisible && activeTab.summary.filterQuery.isNotEmpty) {
      setQuickFilter('');
    }
    notifyListeners();
  }

  // --- Multi-File & Multi-Folder Selection (macOS Finder + Total Commander) ---

  void _updateSelectionStatusBanner(PaneTabController tab) {
    final files = tab.summary.selectedFiles;
    final dirs = tab.summary.selectedDirs;
    final total = files + dirs;
    if (total == 0) {
      statusBanner = 'Selection cleared';
      return;
    }
    statusBanner =
        '★ Selected $total item(s): $files file(s), $dirs folder(s) (${formatBytes(tab.summary.selectedBytes)}) — ⌘Click toggle, ⇧Click/⇧↕ range, ⇧⌘A clear';
  }

  void toggleSelectionAtCursor({
    required bool advanceCursor,
    required bool calculateDirSize,
  }) {
    final tab = activeTab;
    if (tab.summary.totalRows == 0) return;
    _bridge.toggleSelect(
      tab.rustPaneId,
      tab.cursorIndex,
      calcDirSize: calculateDirSize,
    );
    if (advanceCursor && tab.cursorIndex < tab.summary.totalRows - 1) {
      tab.cursorIndex += 1;
    }
    tab.selectionAnchorIndex = tab.cursorIndex;
    tab.hasExplicitClickAnchor = false;
    tab.activeShiftRangeRows.clear();
    _refreshTab(tab);
    _scrollCursorIntoView(tab);
    _updateSelectionStatusBanner(tab);
    notifyListeners();
  }

  /// Extends or contracts a contiguous Shift-selection range `[anchor .. targetRow]`
  /// across both files and folders, preserving any disjoint items selected earlier via
  /// `⌘+Click`, `Space`, or `Insert`.
  void extendSelectionTo(
    PaneSide side,
    int targetRow, {
    bool ensureVisible = true,
  }) {
    activeSide = side;
    final tab = tabFor(side);
    final total = tab.summary.totalRows;
    if (total == 0) return;

    final anchor = tab.selectionAnchorIndex.clamp(0, total - 1);
    final end = targetRow.clamp(0, total - 1);
    final lo = anchor < end ? anchor : end;
    final hi = anchor > end ? anchor : end;

    // Deselect rows added by the previous active Shift-extension that now fall outside [lo..hi]
    for (final prevRow in tab.activeShiftRangeRows) {
      if (prevRow < lo || prevRow > hi) {
        _bridge.setRowSelect(tab.rustPaneId, prevRow, false);
      }
    }

    final nextShiftRows = <int>{};
    for (int r = lo; r <= hi; r++) {
      final entry = getRow(tab, r);
      if (entry == null || entry.isParent) continue;
      final wasIndependentlySelected =
          entry.selected && !tab.activeShiftRangeRows.contains(r);
      if (!wasIndependentlySelected) {
        _bridge.setRowSelect(tab.rustPaneId, r, true);
        nextShiftRows.add(r);
      }
    }

    tab.activeShiftRangeRows
      ..clear()
      ..addAll(nextShiftRows);
    tab.cursorIndex = end;
    _refreshTab(tab);
    if (ensureVisible) {
      _scrollCursorIntoView(tab);
    }
    _updateSelectionStatusBanner(tab);
    notifyListeners();
  }

  void extendSelectionByDelta(int delta) {
    final tab = activeTab;
    if (tab.summary.totalRows == 0) return;
    extendSelectionTo(activeSide, tab.cursorIndex + delta);
  }

  void extendSelectionToStart() {
    extendSelectionTo(activeSide, 0);
  }

  void extendSelectionToEnd() {
    final total = activeTab.summary.totalRows;
    if (total == 0) return;
    extendSelectionTo(activeSide, total - 1);
  }

  /// Handles macOS Finder & Total Commander primary clicks on a row:
  /// - `⇧ + Click`: contiguous range selection from anchor to `rowIndex` (files & folders)
  /// - `⌘ + Click`: individual toggle selection (promoting an explicitly clicked anchor row too)
  /// - Plain Click: clears previous multi-selection and focuses/anchors `rowIndex`
  void handleRowPrimaryClick(
    PaneSide side,
    int rowIndex, {
    required bool isCommand,
    required bool isShift,
  }) {
    if (isInlineRenaming && !isRowRenaming(side, rowIndex)) {
      commitInlineRename();
    }
    closeContextMenu();
    activeSide = side;
    final tab = tabFor(side);
    if (rowIndex < 0 || rowIndex >= tab.summary.totalRows) return;

    if (isShift) {
      extendSelectionTo(side, rowIndex, ensureVisible: false);
      return;
    }

    if (isCommand) {
      final entry = getRow(tab, rowIndex);
      if (entry == null || entry.isParent) {
        setCursor(side, rowIndex, ensureVisible: false);
        return;
      }
      final currentSelected =
          tab.summary.selectedFiles + tab.summary.selectedDirs;
      if (tab.hasExplicitClickAnchor &&
          currentSelected == 0 &&
          tab.selectionAnchorIndex != rowIndex) {
        final anchorEntry = getRow(tab, tab.selectionAnchorIndex);
        if (anchorEntry != null && !anchorEntry.isParent) {
          _bridge.setRowSelect(tab.rustPaneId, tab.selectionAnchorIndex, true);
        }
      }
      _bridge.toggleSelect(tab.rustPaneId, rowIndex, calcDirSize: false);
      tab.cursorIndex = rowIndex;
      tab.selectionAnchorIndex = rowIndex;
      tab.hasExplicitClickAnchor = true;
      tab.activeShiftRangeRows.clear();
      _refreshTab(tab);
      _updateSelectionStatusBanner(tab);
      notifyListeners();
      return;
    }

    // Plain left-click (released without dragging)
    final hadSelection =
        (tab.summary.selectedFiles + tab.summary.selectedDirs) > 0;
    if (hadSelection) {
      _bridge.selectAll(tab.rustPaneId, false);
      _refreshTab(tab);
    }
    tab.cursorIndex = rowIndex;
    tab.selectionAnchorIndex = rowIndex;
    tab.hasExplicitClickAnchor = true;
    tab.activeShiftRangeRows.clear();
    notifyListeners();
  }

  void handleEmptyAreaClick(PaneSide side) {
    if (isInlineRenaming) {
      commitInlineRename();
    }
    closeContextMenu();
    activeSide = side;
    final tab = tabFor(side);
    tab.activeShiftRangeRows.clear();
    tab.hasExplicitClickAnchor = false;
    if (tab.summary.selectedFiles > 0 || tab.summary.selectedDirs > 0) {
      _bridge.selectAll(tab.rustPaneId, false);
      _refreshTab(tab);
      statusBanner = 'Cleared selection';
    }
    notifyListeners();
  }

  /// Unified 0ms-latency row tap handler for both macOS and Material UIs:
  /// supports Plain Click, Double-Click, `⌘+Click`, `⇧+Click`, and `⌃+Click` context menu.
  void handleRowTap(
    PaneSide side,
    int rowIndex, {
    Offset? globalPosition,
  }) {
    if (didLastPointerPressDrag) {
      didLastPointerPressDrag = false;
      return;
    }
    if (isRowRenaming(side, rowIndex)) return;

    final kb = HardwareKeyboard.instance;
    final isCmd = kb.isMetaPressed;
    final isShift = kb.isShiftPressed;
    final isCtrl = kb.isControlPressed;

    if (isCtrl && !isCmd && !isShift && globalPosition != null) {
      _lastPrimaryRowTapStamp = null;
      showRowContextMenu(side, rowIndex, globalPosition);
      return;
    }

    final currentStamp = lastRowPointerUpTimeStamp;
    if (!isCmd && !isShift && !isCtrl && currentStamp != null) {
      final prevStamp = _lastPrimaryRowTapStamp;
      final deltaMs = prevStamp != null
          ? (currentStamp - prevStamp).inMilliseconds
          : 999999;
      if (prevStamp != null &&
          deltaMs >= 0 &&
          deltaMs <= 320 &&
          _lastPrimaryRowTapSide == side &&
          _lastPrimaryRowTapIndex == rowIndex) {
        _lastPrimaryRowTapStamp = null;
        setCursor(side, rowIndex, ensureVisible: false);
        activateFocusedEntry();
        return;
      }
      _lastPrimaryRowTapStamp = currentStamp;
      _lastPrimaryRowTapSide = side;
      _lastPrimaryRowTapIndex = rowIndex;
    } else {
      _lastPrimaryRowTapStamp = null;
    }

    handleRowPrimaryClick(
      side,
      rowIndex,
      isCommand: isCmd,
      isShift: isShift,
    );
  }

  Future<void> openSelectedItemsInMacos() async {
    closeContextMenu();
    final entries = getActionTargetEntries();
    if (entries.isEmpty) return;
    if (entries.length == 1) {
      await activateFocusedEntry();
      return;
    }
    int opened = 0;
    for (final e in entries) {
      if (e.isParent) continue;
      if (!e.isDir || e.isAppBundle) {
        final ok = await NativeMacosBridge.openFile(e.fullPath);
        if (ok) opened++;
      }
    }
    statusBanner = 'Opened $opened selected item(s)';
    notifyListeners();
  }
  /// Classic Total Commander right-mouse-button drag sweep across files and folders.
  void startRightDragSelection({
    required PaneSide side,
    required int startRow,
    required double rowTopGlobalY,
  }) {
    closeContextMenu();
    activeSide = side;
    final tab = tabFor(side);
    final entry = getRow(tab, startRow);
    if (entry == null) return;

    final scrollOffset = tab.scrollController.hasClients
        ? tab.scrollController.offset
        : 0.0;
    _rightPaintListViewportTopY =
        rowTopGlobalY - (startRow * rowExtent - scrollOffset);
    isRightPaintSelecting = true;
    _rightPaintSide = side;
    _rightPaintTargetValue = entry.isParent ? true : !entry.selected;
    _lastRightPaintRow = startRow;

    if (!entry.isParent) {
      _bridge.setRowSelect(tab.rustPaneId, startRow, _rightPaintTargetValue);
    }
    tab.cursorIndex = startRow;
    tab.selectionAnchorIndex = startRow;
    tab.hasExplicitClickAnchor = false;
    tab.activeShiftRangeRows.clear();
    _refreshTab(tab);
    _updateSelectionStatusBanner(tab);
    notifyListeners();
  }

  void updateRightDragSelection(Offset globalPosition) {
    final side = _rightPaintSide;
    if (!isRightPaintSelecting || side == null) return;
    final tab = tabFor(side);
    final total = tab.summary.totalRows;
    if (total == 0) return;

    final scrollOffset = tab.scrollController.hasClients
        ? tab.scrollController.offset
        : 0.0;
    final relY =
        (globalPosition.dy - _rightPaintListViewportTopY) + scrollOffset;
    final targetRow = (relY / rowExtent).floor().clamp(0, total - 1);
    final prevRow = _lastRightPaintRow ?? targetRow;
    if (targetRow == prevRow) return;

    _bridge.setRangeSelect(
      tab.rustPaneId,
      prevRow,
      targetRow,
      select: _rightPaintTargetValue,
      clearOthers: false,
    );
    _lastRightPaintRow = targetRow;
    tab.cursorIndex = targetRow;
    tab.selectionAnchorIndex = targetRow;
    _refreshTab(tab);
    _scrollCursorIntoView(tab);
    _updateSelectionStatusBanner(tab);
    notifyListeners();
  }

  void endRightDragSelection() {
    isRightPaintSelecting = false;
    _rightPaintSide = null;
    _lastRightPaintRow = null;
  }

  void _snapshotSelectionIfNonEmpty(PaneTabController tab) {
    if (tab.summary.selectedFiles > 0 || tab.summary.selectedDirs > 0) {
      final current = _bridge.getSelectedPaths(tab.rustPaneId);
      if (current.isNotEmpty) {
        tab.savedSelectionPaths = current;
      }
    }
  }

  void saveCurrentSelectionToMemory({PaneSide? side}) {
    final tab = tabFor(side ?? activeSide);
    final paths = _bridge.getSelectedPaths(tab.rustPaneId);
    if (paths.isEmpty) {
      statusBanner = 'No selected items to save';
      notifyListeners();
      return;
    }
    tab.savedSelectionPaths = paths;
    statusBanner =
        '💾 Saved selection (${paths.length} item(s)) — Press Num / or ⌥/ to restore';
    notifyListeners();
  }

  void restoreSelectionFromMemory({PaneSide? side}) {
    final targetSide = side ?? activeSide;
    activeSide = targetSide;
    final tab = tabFor(targetSide);
    if (tab.savedSelectionPaths.isEmpty) {
      statusBanner = 'No saved selection in memory for this tab';
      notifyListeners();
      return;
    }
    final count = _bridge.restoreSelection(
      tab.rustPaneId,
      tab.savedSelectionPaths,
    );
    tab.activeShiftRangeRows.clear();
    _refreshTab(tab);
    statusBanner = '↺ Restored selection: $count item(s)';
    notifyListeners();
  }

  void selectSameExtension({required bool select}) {
    final tab = activeTab;
    final entry = focusedEntry;
    if (entry == null || entry.isParent || entry.isDir) {
      statusBanner =
          'Focus a file first to ${select ? "select" : "unselect"} matching extension';
      notifyListeners();
      return;
    }
    _bridge.selectSameExtension(tab.rustPaneId, entry.ext, select);
    tab.activeShiftRangeRows.clear();
    _refreshTab(tab);
    _updateSelectionStatusBanner(tab);
    notifyListeners();
  }

  void calculateAllFolderSizes({PaneSide? side}) {
    final targetSide = side ?? activeSide;
    activeSide = targetSide;
    final tab = tabFor(targetSide);
    final count = _bridge.calculateAllDirSizes(tab.rustPaneId);
    _refreshTab(tab);
    statusBanner =
        '📊 Calculated sizes for $count folder(s) (${formatBytes(tab.summary.totalBytes)} files)';
    notifyListeners();
  }

  void selectAll(bool select, {PaneSide? side}) {
    final targetSide = side ?? activeSide;
    activeSide = targetSide;
    final tab = tabFor(targetSide);
    if (!select) {
      _snapshotSelectionIfNonEmpty(tab);
    }
    _bridge.selectAll(tab.rustPaneId, select);
    tab.activeShiftRangeRows.clear();
    tab.hasExplicitClickAnchor = false;
    _refreshTab(tab);
    _updateSelectionStatusBanner(tab);
    notifyListeners();
  }

  void invertSelection({bool includeDirs = true}) {
    final tab = activeTab;
    _bridge.invertSelection(tab.rustPaneId, includeDirs: includeDirs);
    tab.activeShiftRangeRows.clear();
    _refreshTab(tab);
    _updateSelectionStatusBanner(tab);
    notifyListeners();
  }

  void selectByPattern(String pattern, bool select) {
    final tab = activeTab;
    _bridge.selectByPattern(tab.rustPaneId, pattern, select);
    tab.activeShiftRangeRows.clear();
    _refreshTab(tab);
    activeDialog = ActiveDialog.none;
    _updateSelectionStatusBanner(tab);
    notifyListeners();
  }

  List<String> getActionTargetPaths({DirEntryModel? explicitTarget}) {
    if (explicitTarget != null && !explicitTarget.isParent) {
      if (!explicitTarget.selected) {
        return [explicitTarget.fullPath];
      }
    }
    final selected = _bridge.getSelectedPaths(activeTab.rustPaneId);
    if (selected.isNotEmpty) return selected;
    final entry = explicitTarget ?? focusedEntry;
    if (entry != null && !entry.isParent) {
      return [entry.fullPath];
    }
    return const [];
  }

  List<DirEntryModel> getActionTargetEntries({DirEntryModel? explicitTarget}) {
    if (explicitTarget != null &&
        !explicitTarget.isParent &&
        !explicitTarget.selected) {
      return [explicitTarget];
    }
    final tab = activeTab;
    final selectedEntries = <DirEntryModel>[];
    if (tab.summary.selectedFiles > 0 || tab.summary.selectedDirs > 0) {
      for (int i = 0; i < tab.summary.totalRows; i++) {
        final row = getRow(tab, i);
        if (row != null && row.selected && !row.isParent) {
          selectedEntries.add(row);
        }
      }
    }
    if (selectedEntries.isNotEmpty) return selectedEntries;
    final fallback = explicitTarget ?? focusedEntry;
    if (fallback != null && !fallback.isParent) {
      return [fallback];
    }
    return const [];
  }

  // --- Copy & Paste Suite (⌘C, ⌘X, ⌘V, Name, Relative Path, Full Path, File Content) ---
  Future<void> copyItemsToClipboard({
    DirEntryModel? target,
    bool isCut = false,
  }) async {
    closeContextMenu();
    final paths = getActionTargetPaths(explicitTarget: target);
    if (paths.isEmpty) return;

    final ok = await NativeMacosBridge.copyFilesToPasteboard(
      paths,
      isCut: isCut,
    );
    cutPaths
      ..clear()
      ..addAll(isCut ? paths : const <String>[]);
    if (ok) {
      final label = paths.length == 1
          ? paths.first.split('/').last
          : '${paths.length} items';
      statusBanner = isCut
          ? '✂ Cut $label — Press ⌘V in destination folder to move (Esc to cancel)'
          : '📋 Copied $label to clipboard — Press ⌘V to paste (Finder compatible)';
    } else {
      statusBanner = 'Failed to write files to system pasteboard';
    }
    notifyListeners();
  }

  Future<void> clearCutState() async {
    if (cutPaths.isEmpty) return;
    cutPaths.clear();
    await NativeMacosBridge.clearPasteboardCutFlag();
    statusBanner = 'Cleared cut clipboard state';
    notifyListeners();
  }

  Future<void> pasteFromClipboard({String? intoDirectoryPath}) async {
    closeContextMenu();
    final payload = await NativeMacosBridge.readFilesFromPasteboard();
    if (payload.paths.isEmpty) {
      statusBanner = 'Clipboard has no files or folders to paste';
      notifyListeners();
      return;
    }

    final destDir = intoDirectoryPath ?? activeTab.summary.currentPath;
    for (final src in payload.paths) {
      if (Directory(src).existsSync() && destDir.startsWith('$src/')) {
        statusBanner =
            'Cannot paste folder "${src.split('/').last}" into its own subfolder';
        notifyListeners();
        return;
      }
    }

    final check = _bridge.checkConflicts(
      payload.paths,
      destDir,
      isMove: payload.isCut,
    );
    if (check.hasConflicts) {
      _promptOverwriteConflict(
        opKind: payload.isCut ? 'move' : 'copy',
        sources: payload.paths,
        destDir: destDir,
        check: check,
        useQueue: false,
        clearPasteboardCut: payload.isCut,
      );
      return;
    }

    final res = payload.isCut
        ? _bridge.moveItems(payload.paths, destDir)
        : _bridge.copyItems(payload.paths, destDir);

    if (payload.isCut && res.ok) {
      cutPaths.clear();
      await NativeMacosBridge.clearPasteboardCutFlag();
    }
    reloadBothPanes();
    statusBanner = res.ok
        ? '${payload.isCut ? "Moved" : "Pasted"} ${payload.paths.length} item(s) → $destDir'
        : res.message;
    notifyListeners();
  }

  Future<void> copyNamesToClipboard({DirEntryModel? target}) async {
    closeContextMenu();
    final entries = getActionTargetEntries(explicitTarget: target);
    if (entries.isEmpty) return;
    final text = entries.map((e) => e.name).join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    statusBanner = entries.length == 1
        ? '🏷️ Copied name: $text'
        : '🏷️ Copied ${entries.length} filenames to clipboard';
    notifyListeners();
  }

  String computeRelativePathFor(DirEntryModel entry, {PaneSide? side}) {
    final root = tabFor(side ?? activeSide).summary.currentPath;
    if (entry.relPath.isNotEmpty && entry.relPath != '..') {
      return entry.relPath;
    }
    final prefix = root.endsWith('/') ? root : '$root/';
    if (entry.fullPath.startsWith(prefix)) {
      return entry.fullPath.substring(prefix.length);
    }
    return entry.name;
  }

  Future<void> copyRelativePathsToClipboard({DirEntryModel? target}) async {
    closeContextMenu();
    final entries = getActionTargetEntries(explicitTarget: target);
    if (entries.isEmpty) return;
    final text = entries.map((e) => computeRelativePathFor(e)).join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    statusBanner = entries.length == 1
        ? '🧭 Copied relative path: $text'
        : '🧭 Copied ${entries.length} relative paths to clipboard';
    notifyListeners();
  }

  Future<void> copyPathToClipboard(String path) async {
    closeContextMenu();
    await Clipboard.setData(ClipboardData(text: path));
    statusBanner = '📍 Copied full path: $path';
    notifyListeners();
  }

  Future<void> copyFullPathsToClipboard({DirEntryModel? target}) async {
    closeContextMenu();
    final paths = getActionTargetPaths(explicitTarget: target);
    if (paths.isEmpty) return;
    final text = paths.join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    statusBanner = paths.length == 1
        ? '📍 Copied full path: $text'
        : '📍 Copied ${paths.length} full paths to clipboard';
    notifyListeners();
  }

  Future<void> copyFileContentToClipboard({DirEntryModel? target}) async {
    closeContextMenu();
    final entry = target ?? focusedEntry;
    if (entry == null || entry.isParent) return;
    if (entry.isDir) {
      statusBanner =
          'Cannot copy text content of a folder — use ⌘C to copy folder';
      notifyListeners();
      return;
    }
    if (entry.size > maxTextClipboardBytes) {
      statusBanner =
          'File is ${formatBytes(entry.size)} (max 10 MB for text copy) — use ⌘C to copy file';
      notifyListeners();
      return;
    }
    final probe = _bridge.readListerSlice(
      entry.fullPath,
      offset: 0,
      maxBytes: 8192,
      hexMode: false,
    );
    if (!probe.ok) {
      statusBanner = probe.error ?? 'Could not read ${entry.name}';
      notifyListeners();
      return;
    }
    if (probe.isBinary) {
      statusBanner =
          'Binary file cannot be copied as plain text — use ⌘C to copy file';
      notifyListeners();
      return;
    }
    try {
      final content = File(entry.fullPath).readAsStringSync();
      await Clipboard.setData(ClipboardData(text: content));
      statusBanner =
          '📄 Copied full text content of ${entry.name} (${formatBytes(entry.size)})';
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: probe.content));
      statusBanner = '📄 Copied text content of ${entry.name}';
    }
    notifyListeners();
  }

  void _openDialogWithText(ActiveDialog dialog, String initialText) {
    activeDialog = dialog;
    dialogTextController.text = initialText;
    dialogTextController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: initialText.length,
    );
    notifyListeners();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (activeDialog != ActiveDialog.none &&
          activeDialog != ActiveDialog.deleteConfirm &&
          activeDialog != ActiveDialog.lister &&
          activeDialog != ActiveDialog.defaultApps) {
        dialogInputFocusNode.requestFocus();
      }
    });
  }

  /// Confirms whichever modal dialog is currently active when the user presses Enter or clicks the primary button.
  void confirmActiveDialog() {
    final input = dialogTextController.text.trim();
    switch (activeDialog) {
      case ActiveDialog.copyConfirm:
        executeCopy(input);
        break;
      case ActiveDialog.moveConfirm:
        executeMove(input);
        break;
      case ActiveDialog.mkdirPrompt:
        executeMkdir(input);
        break;
      case ActiveDialog.createFilePrompt:
        executeCreateFile(input);
        break;
      case ActiveDialog.packArchive:
        executePackArchive(input);
        break;
      case ActiveDialog.unpackArchive:
        executeUnpackArchive(input);
        break;
      case ActiveDialog.overwriteConflict:
        resolveOverwriteConflict('overwrite');
        break;
      case ActiveDialog.attributesModal:
        applyAttributesChanges();
        break;
      case ActiveDialog.deleteConfirm:
        executeDelete();
        break;
      case ActiveDialog.selectPattern:
        selectByPattern(input, patternSelectMode);
        break;
      case ActiveDialog.gotoPath:
        closeDialog();
        if (input.isNotEmpty) {
          navigateToPath(input);
        }
        break;
      case ActiveDialog.lister:
      case ActiveDialog.defaultApps:
      case ActiveDialog.deepCompare:
      case ActiveDialog.contentDiff:
      case ActiveDialog.checksumModal:
      case ActiveDialog.remoteConnections:
      case ActiveDialog.customizeToolbar:
        closeDialog();
        break;
      case ActiveDialog.openWithPalette:
        launchSelectedOpenWithApp();
        break;
      case ActiveDialog.favoritesHotlist:
        launchSelectedFavorite();
        break;
      case ActiveDialog.fileSearch:
        jumpToSearchHit();
        break;
      case ActiveDialog.none:
        break;
    }
  }

  // --- In-Place File & Folder Renaming (F2 / Shift+F6 / ✎) ---
  bool get isInlineRenaming =>
      inlineRenameSide != null && inlineRenameRowIndex != null;

  bool isRowRenaming(PaneSide side, int rowIndex) =>
      inlineRenameSide == side && inlineRenameRowIndex == rowIndex;

  void startInlineRename({PaneSide? side, int? rowIndex}) {
    closeContextMenu();
    clearTypeAhead();
    final targetSide = side ?? activeSide;
    activeSide = targetSide;
    final tab = tabFor(targetSide);
    final idx = rowIndex ?? tab.cursorIndex;
    if (rowIndex != null) {
      tab.cursorIndex = idx;
    }
    final entry = getRow(tab, idx);
    if (entry == null || entry.isParent) return;

    inlineRenameSide = targetSide;
    inlineRenameRowIndex = idx;
    inlineRenameOriginalPath = entry.fullPath;
    inlineRenameController.text = entry.name;

    final stemLen = (!entry.isDir && entry.ext.isNotEmpty)
        ? entry.stem.length
        : entry.name.length;
    inlineRenameController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: stemLen.clamp(0, entry.name.length),
    );
    statusBanner =
        '✎ Renaming "${entry.name}" — Press Enter to save, Esc to cancel';
    notifyListeners();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (isInlineRenaming) {
        inlineRenameFocusNode.requestFocus();
      }
    });
  }

  void cancelInlineRename() {
    if (!isInlineRenaming) return;
    inlineRenameSide = null;
    inlineRenameRowIndex = null;
    inlineRenameOriginalPath = null;
    statusBanner = 'Cancelled rename';
    notifyListeners();
  }

  void commitInlineRename() {
    if (!isInlineRenaming) return;
    final side = inlineRenameSide!;
    final oldPath = inlineRenameOriginalPath;
    final newName = inlineRenameController.text.trim();
    inlineRenameSide = null;
    inlineRenameRowIndex = null;
    inlineRenameOriginalPath = null;

    if (oldPath == null ||
        newName.isEmpty ||
        newName.contains('/') ||
        newName == '..' ||
        newName == '.') {
      statusBanner = 'Rename cancelled';
      notifyListeners();
      return;
    }

    final oldName = oldPath.split('/').last;
    if (newName == oldName) {
      statusBanner = 'Filename unchanged';
      notifyListeners();
      return;
    }

    final String targetPath;
    if (isRemoteVfsUri(oldPath)) {
      final trimmed = oldPath.replaceAll(RegExp(r'/+$'), '');
      final lastSlash = trimmed.lastIndexOf('/');
      final schemeIdx = trimmed.indexOf('://');
      if (lastSlash <= schemeIdx + 2) {
        targetPath = '$trimmed/$newName';
      } else {
        targetPath = '${trimmed.substring(0, lastSlash)}/$newName';
      }
    } else {
      final parentDir = File(oldPath).parent.path;
      targetPath = '$parentDir/$newName';
    }
    final res = _bridge.moveItems([oldPath], targetPath);
    reloadBothPanes();

    final tab = tabFor(side);
    _restoreCursorToPath(tab, targetPath);
    statusBanner = res.ok
        ? '✎ Renamed "$oldName" → "$newName"'
        : res.message;
    notifyListeners();
  }

  // --- Type-Ahead Prefix Jump & Inline Filename Highlighting ---
  void handleTypeAheadChar(String ch) {
    final clean = ch.toLowerCase();
    if (clean.isEmpty) return;

    final now = DateTime.now();
    final elapsedMs = _lastTypeAheadKeyTime == null
        ? 999999
        : now.difference(_lastTypeAheadKeyTime!).inMilliseconds;
    _lastTypeAheadKeyTime = now;

    if (elapsedMs > 1300 || typeAheadQuery.isEmpty) {
      typeAheadQuery = clean;
      _recomputeTypeAheadMatches(jumpToFirst: true);
    } else if (typeAheadQuery.length == 1 && typeAheadQuery == clean) {
      final doubled = '$typeAheadQuery$clean';
      final hasDoubledMatch = _findMatchesForQuery(doubled).isNotEmpty;
      if (hasDoubledMatch) {
        typeAheadQuery = doubled;
        _recomputeTypeAheadMatches(jumpToFirst: true);
      } else {
        cycleTypeAheadMatch(1);
        _scheduleTypeAheadAutoClear();
        return;
      }
    } else {
      typeAheadQuery = '$typeAheadQuery$clean';
      _recomputeTypeAheadMatches(jumpToFirst: true);
    }

    _scheduleTypeAheadAutoClear();
  }

  void backspaceTypeAhead() {
    if (typeAheadQuery.isEmpty) return;
    _lastTypeAheadKeyTime = DateTime.now();
    typeAheadQuery = typeAheadQuery.substring(0, typeAheadQuery.length - 1);
    if (typeAheadQuery.isEmpty) {
      clearTypeAhead();
      return;
    }
    _recomputeTypeAheadMatches(jumpToFirst: true);
    _scheduleTypeAheadAutoClear();
  }

  void clearTypeAhead() {
    _typeAheadClearTimer?.cancel();
    _typeAheadClearTimer = null;
    if (typeAheadQuery.isNotEmpty || typeAheadMatchIndices.isNotEmpty) {
      typeAheadQuery = '';
      typeAheadMatchIndices = const [];
      typeAheadCurrentMatchPos = 0;
      notifyListeners();
    }
  }

  void _scheduleTypeAheadAutoClear() {
    _typeAheadClearTimer?.cancel();
    _typeAheadClearTimer = Timer(const Duration(seconds: 5), () {
      clearTypeAhead();
    });
  }

  List<int> _findMatchesForQuery(String q) {
    if (q.isEmpty) return const [];
    final tab = activeTab;
    final total = tab.summary.totalRows;
    final prefixMatches = <int>[];
    final substringMatches = <int>[];

    for (int i = 0; i < total; i++) {
      final row = getRow(tab, i);
      if (row == null || row.isParent) continue;
      final lower = row.name.toLowerCase();
      if (lower.startsWith(q)) {
        prefixMatches.add(i);
      } else if (lower.contains(q)) {
        substringMatches.add(i);
      }
    }
    return prefixMatches.isNotEmpty ? prefixMatches : substringMatches;
  }

  void _recomputeTypeAheadMatches({required bool jumpToFirst}) {
    final matches = _findMatchesForQuery(typeAheadQuery);
    typeAheadMatchIndices = matches;
    if (matches.isEmpty) {
      typeAheadCurrentMatchPos = 0;
      statusBanner =
          '🔤 No file matching "$typeAheadQuery" in current folder (Press ⌘F to search subfolders)';
      notifyListeners();
      return;
    }
    if (jumpToFirst || typeAheadCurrentMatchPos >= matches.length) {
      typeAheadCurrentMatchPos = 0;
    }
    final targetRow = matches[typeAheadCurrentMatchPos];
    activeTab.cursorIndex = targetRow;
    _scrollCursorIntoView(activeTab);
    final matchedEntry = getRow(activeTab, targetRow);
    statusBanner =
        '🔤 Jump: "$typeAheadQuery" → ${matchedEntry?.name ?? ""} (${typeAheadCurrentMatchPos + 1}/${matches.length})';
    notifyListeners();
  }

  void cycleTypeAheadMatch(int delta) {
    if (typeAheadMatchIndices.isEmpty) return;
    final len = typeAheadMatchIndices.length;
    typeAheadCurrentMatchPos = (typeAheadCurrentMatchPos + delta) % len;
    if (typeAheadCurrentMatchPos < 0) {
      typeAheadCurrentMatchPos += len;
    }
    final targetRow = typeAheadMatchIndices[typeAheadCurrentMatchPos];
    activeTab.cursorIndex = targetRow;
    _scrollCursorIntoView(activeTab);
    final matchedEntry = getRow(activeTab, targetRow);
    statusBanner =
        '🔤 Jump: "$typeAheadQuery" → ${matchedEntry?.name ?? ""} (${typeAheadCurrentMatchPos + 1}/$len)';
    _scheduleTypeAheadAutoClear();
    notifyListeners();
  }

  void convertTypeAheadToFilter() {
    if (typeAheadQuery.isEmpty) {
      toggleQuickFilterBar();
      return;
    }
    final q = typeAheadQuery;
    clearTypeAhead();
    filterBarVisible = true;
    setQuickFilter(q);
    statusBanner = 'Filtered pane to "$q" (Press Esc to clear)';
  }

  // --- Easy Recursive File Search (⌘F / Alt+F7) ---
  void openFileSearch({String? initialQuery}) {
    closeContextMenu();
    final seed =
        initialQuery ?? (typeAheadQuery.isNotEmpty ? typeAheadQuery : '');
    clearTypeAhead();
    if (seed.isNotEmpty) {
      searchNameController.text = seed;
      searchNameController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: seed.length,
      );
    }
    activeDialog = ActiveDialog.fileSearch;
    runFileSearch();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (activeDialog == ActiveDialog.fileSearch) {
        searchNameFocusNode.requestFocus();
      }
    });
  }

  void runFileSearch() {
    final root = activeTab.summary.currentPath;
    searchResult = _bridge.searchDirectory(
      root,
      nameQuery: searchNameController.text,
      contentQuery: searchContentController.text,
      recursive: searchRecursive,
      showHidden: showHidden,
      caseSensitive: searchCaseSensitive,
      useRegex: searchUseRegex,
      minSize: searchMinSizeBytes,
      maxAgeDays: searchMaxAgeDays,
      maxResults: 2000,
    );
    final count = searchResult?.items.length ?? 0;
    searchSelectedIndex = count == 0
        ? 0
        : searchSelectedIndex.clamp(0, count - 1);
    final err = searchResult?.error;
    statusBanner = err != null
        ? '⚠ Search error: $err'
        : '🔍 Found $count matching item(s) in $root (${searchResult?.scannedCount ?? 0} scanned)';
    notifyListeners();
  }

  void toggleSearchCaseSensitive() {
    searchCaseSensitive = !searchCaseSensitive;
    runFileSearch();
  }

  void toggleSearchRegex() {
    searchUseRegex = !searchUseRegex;
    runFileSearch();
  }

  void setSearchMinSize(int bytes) {
    searchMinSizeBytes = bytes;
    runFileSearch();
  }

  void setSearchMaxAgeDays(int days) {
    searchMaxAgeDays = days;
    runFileSearch();
  }

  /// Total Commander "Feed to Listbox": pushes all search results directly into the active pane
  /// so standard selection, copy, move, delete, F3, F4, packing, and checksums work on them.
  void feedSearchToListbox() {
    final items = searchResult?.items ?? const [];
    if (items.isEmpty) return;
    final paths = items.map((h) => h.fullPath).toList(growable: false);
    final qLabel = searchNameController.text.trim().isNotEmpty
        ? searchNameController.text.trim()
        : searchContentController.text.trim();
    final title = qLabel.isEmpty
        ? 'Search (${paths.length})'
        : 'Search "$qLabel" (${paths.length})';

    activeDialog = ActiveDialog.none;
    _bridge.loadVirtualPaths(activeTab.rustPaneId, title, paths);
    _refreshTab(activeTab, clampCursor: false);
    activeTab.cursorIndex = activeTab.summary.totalRows > 1 ? 1 : 0;
    _refreshQuickViewPreview();
    statusBanner =
        '📋 Fed ${paths.length} search hit(s) to Listbox — Press Backspace on .. to return';
    notifyListeners();
  }

  void toggleSearchRecursive() {
    searchRecursive = !searchRecursive;
    runFileSearch();
  }

  void moveSearchSelection(int delta) {
    final items = searchResult?.items ?? const [];
    if (items.isEmpty) return;
    searchSelectedIndex = (searchSelectedIndex + delta).clamp(
      0,
      items.length - 1,
    );
    notifyListeners();
  }

  void jumpToSearchHit([int? index, bool inOtherPane = false]) {
    final items = searchResult?.items ?? const [];
    if (items.isEmpty) {
      closeDialog();
      return;
    }
    final idx = (index ?? searchSelectedIndex).clamp(0, items.length - 1);
    final hit = items[idx];
    final targetSide = inOtherPane
        ? (activeSide == PaneSide.left ? PaneSide.right : PaneSide.left)
        : activeSide;
    final queryHighlight = searchNameController.text
        .trim()
        .replaceAll('*', '')
        .toLowerCase();

    activeDialog = ActiveDialog.none;
    activeSide = targetSide;
    navigateToPath(
      hit.parentDir,
      side: targetSide,
      selectChildName: hit.name,
    );
    if (queryHighlight.isNotEmpty) {
      typeAheadQuery = queryHighlight;
      _recomputeTypeAheadMatches(jumpToFirst: false);
      final tab = tabFor(targetSide);
      for (int i = 0; i < tab.summary.totalRows; i++) {
        final row = getRow(tab, i);
        if (row != null && row.name == hit.name) {
          tab.cursorIndex = i;
          final pos = typeAheadMatchIndices.indexOf(i);
          if (pos >= 0) typeAheadCurrentMatchPos = pos;
          _scrollCursorIntoView(tab);
          break;
        }
      }
      _scheduleTypeAheadAutoClear();
    }
    statusBanner = '🔍 Jumped to ${hit.fullPath}';
    notifyListeners();
  }

  void viewSearchHitInLister([int? index]) {
    final items = searchResult?.items ?? const [];
    if (items.isEmpty) return;
    final idx = (index ?? searchSelectedIndex).clamp(0, items.length - 1);
    final hit = items[idx];
    if (hit.isDir) {
      jumpToSearchHit(idx);
      return;
    }
    openLister(explicitPath: hit.fullPath);
  }

  Future<void> openSearchHitDefault([int? index]) async {
    final items = searchResult?.items ?? const [];
    if (items.isEmpty) return;
    final idx = (index ?? searchSelectedIndex).clamp(0, items.length - 1);
    final hit = items[idx];
    if (hit.isDir) {
      jumpToSearchHit(idx);
      return;
    }
    activeDialog = ActiveDialog.none;
    notifyListeners();
    await NativeMacosBridge.openFile(hit.fullPath);
  }

  // --- ★ Directory Hotlist & macOS Favorites (⌘B / Ctrl+D) ---
  bool isPathPinned(String path) {
    return hotlistBookmarks.any(
          (b) => !b.isWorkspacePair && b.primaryPath == path,
        ) ||
        customFavorites.contains(path);
  }

  bool isCurrentWorkspacePairPinned() {
    final l = leftTab.summary.currentPath;
    final r = rightTab.summary.currentPath;
    return hotlistBookmarks.any(
      (b) => b.isWorkspacePair && b.primaryPath == l && b.targetPath == r,
    );
  }

  List<FavoriteFolderItem> get favoriteHotlistItems {
    final items = <FavoriteFolderItem>[];
    final seenSinglePaths = <String>{};

    bool isLocationAvailable(String p) {
      if (p.isEmpty) return false;
      if (isRemoteVfsUri(p)) return true;
      try {
        return Directory(p).existsSync();
      } catch (_) {
        return false;
      }
    }

    // 1. User-Pinned Bookmarks & Dual-Pane Workspace Pairs (with Custom Aliases & Submenu Groups)
    for (final bm in hotlistBookmarks) {
      if (!isLocationAvailable(bm.primaryPath)) continue;
      if (bm.isWorkspacePair && !isLocationAvailable(bm.targetPath)) continue;
      if (!bm.isWorkspacePair) {
        seenSinglePaths.add(bm.primaryPath);
      }
      final category = bm.group.isEmpty
          ? 'Pinned Bookmarks'
          : 'Pinned ▸ ${bm.group}';
      items.add(
        FavoriteFolderItem(
          label: bm.label,
          path: bm.primaryPath,
          category: category,
          isCustomPinned: true,
          bookmarkId: bm.id,
          group: bm.group,
          targetPath: bm.isWorkspacePair ? bm.targetPath : null,
        ),
      );
    }

    // Legacy fallback if customFavorites was mutated directly in tests
    for (final pinnedPath in customFavorites) {
      if (seenSinglePaths.contains(pinnedPath)) continue;
      if (!isLocationAvailable(pinnedPath)) continue;
      seenSinglePaths.add(pinnedPath);
      final segs = pinnedPath.split('/').where((s) => s.isNotEmpty).toList();
      final name = segs.isEmpty
          ? '/'
          : (segs.length >= 2
                ? '${segs[segs.length - 2]}/${segs.last}'
                : segs.last);
      items.add(
        FavoriteFolderItem(
          label: name,
          path: pinnedPath,
          category: 'Pinned Bookmarks',
          isCustomPinned: true,
        ),
      );
    }

    void addSystemIfValid(String label, String path, String category) {
      if (path.isEmpty || seenSinglePaths.contains(path)) return;
      if (isLocationAvailable(path)) {
        seenSinglePaths.add(path);
        items.add(
          FavoriteFolderItem(
            label: label,
            path: path,
            category: category,
            isCustomPinned: false,
          ),
        );
      }
    }

    // 2. Saved Remote VFS Connections for quick 1-keystroke jump in Hotlist too
    for (final profile in vfsProfiles) {
      final uri = profile.rootUri;
      if (seenSinglePaths.contains(uri)) continue;
      seenSinglePaths.add(uri);
      items.add(
        FavoriteFolderItem(
          label: '${profile.name} (${remoteProtocolBadge(profile.protocol)})',
          path: uri,
          category: 'Remote Connections',
          isCustomPinned: false,
        ),
      );
    }

    // 3. Discovered macOS CloudStorage Drives (iCloud, Google Drive, Dropbox, OneDrive, Box)
    for (final drive in NativeMacosBridge.discoverCloudStorageDrives()) {
      addSystemIfValid(drive.label, drive.path, 'Cloud Drives');
    }

    // 4. macOS Standard Favorites
    final home = Platform.environment['HOME'] ?? '/Users';
    addSystemIfValid('Home (~)', home, 'macOS Favorites');
    addSystemIfValid('Desktop', '$home/Desktop', 'macOS Favorites');
    addSystemIfValid('Documents', '$home/Documents', 'macOS Favorites');
    addSystemIfValid('Downloads', '$home/Downloads', 'macOS Favorites');
    addSystemIfValid('Applications', '/Applications', 'macOS Favorites');
    addSystemIfValid('Developer (~/dev)', '$home/dev', 'macOS Favorites');

    // 5. Mounted Volumes
    addSystemIfValid('Macintosh HD (/)', '/', 'Volumes & Drives');
    try {
      final volDir = Directory('/Volumes');
      if (volDir.existsSync()) {
        for (final entity in volDir.listSync(followLinks: false)) {
          final name = entity.path.split('/').last;
          if (name.isEmpty || name.startsWith('.') || name == 'Macintosh HD') {
            continue;
          }
          addSystemIfValid(name, entity.path, 'Volumes & Drives');
        }
      }
    } catch (_) {}

    return items;
  }

  void openFavoritesHotlist({PaneSide? side}) {
    closeContextMenu();
    if (side != null) {
      activeSide = side;
    }
    favoritesTargetSide = side ?? activeSide;
    final items = favoriteHotlistItems;
    final currentPath = tabFor(favoritesTargetSide).summary.currentPath;
    final matchIdx = items.indexWhere((f) => f.path == currentPath);
    favoritesSelectedIndex = matchIdx >= 0 ? matchIdx : 0;
    activeDialog = ActiveDialog.favoritesHotlist;
    notifyListeners();
  }

  void toggleFavoritesTargetSide() {
    favoritesTargetSide = favoritesTargetSide == PaneSide.left
        ? PaneSide.right
        : PaneSide.left;
    notifyListeners();
  }

  void _syncLegacyFavoritesFromBookmarks() {
    customFavorites
      ..clear()
      ..addAll(
        hotlistBookmarks
            .where((b) => !b.isWorkspacePair)
            .map((b) => b.primaryPath),
      );
  }

  void togglePinFolder(String path, {String? customLabel, String group = ''}) {
    if (path.isEmpty) return;
    final existingIdx = hotlistBookmarks.indexWhere(
      (b) => !b.isWorkspacePair && b.primaryPath == path,
    );
    if (existingIdx >= 0 || customFavorites.contains(path)) {
      if (existingIdx >= 0) {
        hotlistBookmarks.removeAt(existingIdx);
      }
      customFavorites.remove(path);
      statusBanner = 'Unpinned $path from Directory Hotlist';
    } else {
      final segs = path.split('/').where((s) => s.isNotEmpty).toList();
      final defaultLabel = isRemoteVfsUri(path)
          ? displayLocationBasename(path)
          : (segs.isEmpty
                ? '/'
                : (segs.length >= 2
                      ? '${segs[segs.length - 2]}/${segs.last}'
                      : segs.last));
      hotlistBookmarks.insert(
        0,
        HotlistBookmarkModel(
          id: 'bm_${DateTime.now().microsecondsSinceEpoch}',
          label: (customLabel != null && customLabel.trim().isNotEmpty)
              ? customLabel.trim()
              : defaultLabel,
          group: group.trim(),
          primaryPath: path,
        ),
      );
      _syncLegacyFavoritesFromBookmarks();
      statusBanner = '★ Pinned $path to Directory Hotlist';
    }
    persistSession();
    _clampFavoritesSelection();
    notifyListeners();
  }

  void togglePinCurrentFolder({PaneSide? side}) {
    final target = side ??
        (activeDialog == ActiveDialog.favoritesHotlist
            ? favoritesTargetSide
            : activeSide);
    final path = tabFor(target).summary.currentPath;
    togglePinFolder(path);
  }

  /// Total Commander "Also save target dir": saves or removes a Dual-Pane Left ⇄ Right Workspace Pair.
  void pinCurrentWorkspacePair({String? customLabel, String group = ''}) {
    final leftPath = leftTab.summary.currentPath;
    final rightPath = rightTab.summary.currentPath;
    final existingIdx = hotlistBookmarks.indexWhere(
      (b) =>
          b.isWorkspacePair &&
          b.primaryPath == leftPath &&
          b.targetPath == rightPath,
    );
    if (existingIdx >= 0) {
      final removed = hotlistBookmarks.removeAt(existingIdx);
      persistSession();
      _clampFavoritesSelection();
      statusBanner = 'Unpinned workspace pair "${removed.label}"';
      notifyListeners();
      return;
    }
    final defaultLabel =
        '${displayLocationBasename(leftPath)} ⇄ ${displayLocationBasename(rightPath)}';
    final bm = HotlistBookmarkModel(
      id: 'pair_${DateTime.now().microsecondsSinceEpoch}',
      label: (customLabel != null && customLabel.trim().isNotEmpty)
          ? customLabel.trim()
          : defaultLabel,
      group: group.trim(),
      primaryPath: leftPath,
      targetPath: rightPath,
    );
    hotlistBookmarks.insert(0, bm);
    favoritesSelectedIndex = 0;
    persistSession();
    statusBanner = '★ Pinned L+R Workspace Pair: ${bm.label}';
    notifyListeners();
  }

  void updateHotlistBookmark(
    String bookmarkId, {
    String? label,
    String? group,
    bool? alsoSaveTargetDir,
  }) {
    final idx = hotlistBookmarks.indexWhere((b) => b.id == bookmarkId);
    if (idx < 0) return;
    final cur = hotlistBookmarks[idx];
    String nextTarget = cur.targetPath;
    if (alsoSaveTargetDir != null) {
      if (alsoSaveTargetDir && nextTarget.isEmpty) {
        nextTarget = (cur.primaryPath == leftTab.summary.currentPath)
            ? rightTab.summary.currentPath
            : leftTab.summary.currentPath;
      } else if (!alsoSaveTargetDir) {
        nextTarget = '';
      }
    }
    hotlistBookmarks[idx] = cur.copyWith(
      label: (label != null && label.trim().isNotEmpty)
          ? label.trim()
          : cur.label,
      group: group != null ? group.trim() : cur.group,
      targetPath: nextTarget,
    );
    _syncLegacyFavoritesFromBookmarks();
    persistSession();
    statusBanner = 'Updated bookmark "${hotlistBookmarks[idx].label}"';
    notifyListeners();
  }

  void removeHotlistBookmarkById(String bookmarkId) {
    final idx = hotlistBookmarks.indexWhere((b) => b.id == bookmarkId);
    if (idx < 0) return;
    final removed = hotlistBookmarks.removeAt(idx);
    _syncLegacyFavoritesFromBookmarks();
    persistSession();
    _clampFavoritesSelection();
    statusBanner = 'Removed "${removed.label}" from Directory Hotlist';
    notifyListeners();
  }

  void moveHotlistBookmark(String bookmarkId, int delta) {
    final idx = hotlistBookmarks.indexWhere((b) => b.id == bookmarkId);
    if (idx < 0) return;
    final nextIdx = (idx + delta).clamp(0, hotlistBookmarks.length - 1);
    if (nextIdx == idx) return;
    final item = hotlistBookmarks.removeAt(idx);
    hotlistBookmarks.insert(nextIdx, item);
    _syncLegacyFavoritesFromBookmarks();
    persistSession();
    final all = favoriteHotlistItems;
    final newVisualIdx = all.indexWhere((f) => f.bookmarkId == bookmarkId);
    if (newVisualIdx >= 0) {
      favoritesSelectedIndex = newVisualIdx;
    }
    notifyListeners();
  }

  void moveSelectedHotlistBookmark(int delta) {
    final items = favoriteHotlistItems;
    if (items.isEmpty) return;
    final cur = items[favoritesSelectedIndex.clamp(0, items.length - 1)];
    if (cur.bookmarkId != null) {
      moveHotlistBookmark(cur.bookmarkId!, delta);
    }
  }

  void toggleHotlistGroupCollapsed(String category) {
    if (collapsedHotlistGroups.contains(category)) {
      collapsedHotlistGroups.remove(category);
    } else {
      collapsedHotlistGroups.add(category);
    }
    notifyListeners();
  }

  void _clampFavoritesSelection() {
    final items = favoriteHotlistItems;
    if (items.isEmpty) {
      favoritesSelectedIndex = 0;
    } else {
      favoritesSelectedIndex = favoritesSelectedIndex.clamp(
        0,
        items.length - 1,
      );
    }
  }

  void moveFavoritesSelection(int delta) {
    final items = favoriteHotlistItems;
    if (items.isEmpty) return;
    favoritesSelectedIndex = (favoritesSelectedIndex + delta).clamp(
      0,
      items.length - 1,
    );
    notifyListeners();
  }

  void launchFavoriteAtIndex(
    int index, {
    bool inNewTab = false,
    bool inOtherPane = false,
  }) {
    final items = favoriteHotlistItems;
    if (index < 0 || index >= items.length) return;
    favoritesSelectedIndex = index;
    launchSelectedFavorite(inNewTab: inNewTab, inOtherPane: inOtherPane);
  }

  void launchSelectedFavorite({
    bool inNewTab = false,
    bool inOtherPane = false,
  }) {
    final items = favoriteHotlistItems;
    if (items.isEmpty) {
      closeDialog();
      return;
    }
    final idx = favoritesSelectedIndex.clamp(0, items.length - 1);
    final chosen = items[idx];
    final targetSide = inOtherPane
        ? (favoritesTargetSide == PaneSide.left
              ? PaneSide.right
              : PaneSide.left)
        : favoritesTargetSide;

    activeDialog = ActiveDialog.none;
    closeContextMenu();

    if (chosen.isWorkspacePair) {
      if (inNewTab) {
        addNewTab(side: PaneSide.left, path: chosen.path);
        addNewTab(side: PaneSide.right, path: chosen.targetPath!);
      } else {
        navigateToPath(chosen.path, side: PaneSide.left);
        navigateToPath(chosen.targetPath!, side: PaneSide.right);
      }
      statusBanner =
          '★ Restored L+R Pair: ${chosen.label} (${chosen.path} ⇄ ${chosen.targetPath})';
      notifyListeners();
      return;
    }

    activeSide = targetSide;

    if (inNewTab) {
      addNewTab(side: targetSide, path: chosen.path);
      statusBanner = 'Opened ★ ${chosen.label} in new tab (${chosen.path})';
    } else {
      navigateToPath(chosen.path, side: targetSide);
      statusBanner = 'Opened ★ ${chosen.label} (${chosen.path})';
    }
    notifyListeners();
  }

  // --- Deep Compare Folders (Synchronize Dirs) ---
  void openDeepCompare({bool? byContent}) {
    closeContextMenu();
    if (byContent != null) {
      deepCompareByContent = byContent;
    }
    compareActionOverrides.clear();
    compareResult = _bridge.compareDirectories(
      leftTab.summary.currentPath,
      rightTab.summary.currentPath,
      compareContent: deepCompareByContent,
      showHidden: showHidden,
      fileMask: compareMaskController.text,
    );
    activeDialog = ActiveDialog.deepCompare;
    final res = compareResult!;
    statusBanner =
        'Deep Compare: ${res.onlyLeftCount} only left, ${res.differentCount} diff, ${res.onlyRightCount} only right, ${res.identicalCount} identical';
    notifyListeners();
  }

  void toggleCompareAsymmetric() {
    compareAsymmetric = !compareAsymmetric;
    compareActionOverrides.clear();
    notifyListeners();
  }

  /// Resolves the scheduled sync action for a `CompareEntryModel`:
  /// `'l2r'`, `'r2l'`, `'delete_right'`, or `'skip'`.
  String effectiveCompareAction(CompareEntryModel item) {
    final override = compareActionOverrides[item.relPath];
    if (override != null) return override;
    switch (item.status) {
      case 'only_left':
        return 'l2r';
      case 'only_right':
        return compareAsymmetric ? 'delete_right' : 'r2l';
      case 'different':
        if (item.newerSide == 'right') {
          return compareAsymmetric ? 'l2r' : 'r2l';
        }
        return 'l2r';
      default:
        return 'skip';
    }
  }

  void cycleCompareItemAction(CompareEntryModel item) {
    if (item.status == 'identical') return;
    final current = effectiveCompareAction(item);
    final List<String> cycle;
    if (item.status == 'only_left') {
      cycle = const ['l2r', 'skip'];
    } else if (item.status == 'only_right') {
      cycle = const ['r2l', 'delete_right', 'skip'];
    } else {
      cycle = const ['l2r', 'r2l', 'skip'];
    }
    final idx = cycle.indexOf(current);
    final next = cycle[(idx + 1) % cycle.length];
    compareActionOverrides[item.relPath] = next;
    notifyListeners();
  }

  void executeSynchronizePlan() {
    final res = compareResult;
    if (res == null) return;
    int copiedL2R = 0;
    int copiedR2L = 0;
    int deletedRight = 0;

    for (final item in filteredCompareItems) {
      if (item.isDir && effectiveCompareAction(item) != 'delete_right') {
        continue;
      }
      final action = effectiveCompareAction(item);
      if (action == 'l2r') {
        final srcFull = '${res.leftRoot}/${item.relPath}';
        final dstFull = '${res.rightRoot}/${item.relPath}';
        final op = _bridge.copyItems([srcFull], File(dstFull).parent.path);
        if (op.ok) copiedL2R++;
      } else if (action == 'r2l') {
        final srcFull = '${res.rightRoot}/${item.relPath}';
        final dstFull = '${res.leftRoot}/${item.relPath}';
        final op = _bridge.copyItems([srcFull], File(dstFull).parent.path);
        if (op.ok) copiedR2L++;
      } else if (action == 'delete_right') {
        final dstFull = '${res.rightRoot}/${item.relPath}';
        final op = _bridge.deleteItems([dstFull], useTrash: true);
        if (op.ok) deletedRight++;
      }
    }

    reloadBothPanes();
    openDeepCompare();
    statusBanner =
        'Synchronized: $copiedL2R Left→Right, $copiedR2L Right←Left${deletedRight > 0 ? ", $deletedRight orphan(s) trashed" : ""}';
    notifyListeners();
  }

  void openDiffForCompareItem(CompareEntryModel item) {
    final res = compareResult;
    if (res == null || item.isDir || item.status != 'different') return;
    openContentDiff(
      leftPath: '${res.leftRoot}/${item.relPath}',
      rightPath: '${res.rightRoot}/${item.relPath}',
      fromDeepCompare: true,
    );
  }

  void toggleCompareFilter({
    bool? onlyLeft,
    bool? different,
    bool? onlyRight,
    bool? identical,
  }) {
    if (onlyLeft != null) compareShowOnlyLeft = onlyLeft;
    if (different != null) compareShowDifferent = different;
    if (onlyRight != null) compareShowOnlyRight = onlyRight;
    if (identical != null) compareShowIdentical = identical;
    notifyListeners();
  }

  List<CompareEntryModel> get filteredCompareItems {
    final res = compareResult;
    if (res == null) return const [];
    return res.items.where((item) {
      switch (item.status) {
        case 'only_left':
          return compareShowOnlyLeft;
        case 'different':
          return compareShowDifferent;
        case 'only_right':
          return compareShowOnlyRight;
        case 'identical':
          return compareShowIdentical;
        default:
          return true;
      }
    }).toList(growable: false);
  }

  void syncCompareSingleItem(
    CompareEntryModel item, {
    required bool leftToRight,
  }) {
    final res = compareResult;
    if (res == null) return;
    final srcRoot = leftToRight ? res.leftRoot : res.rightRoot;
    final dstRoot = leftToRight ? res.rightRoot : res.leftRoot;
    final srcFull = '$srcRoot/${item.relPath}';
    final dstFull = '$dstRoot/${item.relPath}';
    final dstParent = File(dstFull).parent.path;
    _bridge.copyItems([srcFull], dstParent);
    reloadBothPanes();
    openDeepCompare();
  }

  void syncAllCompare({required bool leftToRight}) {
    final res = compareResult;
    if (res == null) return;
    final srcRoot = leftToRight ? res.leftRoot : res.rightRoot;
    final dstRoot = leftToRight ? res.rightRoot : res.leftRoot;
    int synced = 0;

    for (final item in filteredCompareItems) {
      if (item.isDir) continue;
      final shouldCopy = leftToRight
          ? (item.status == 'only_left' ||
                (item.status == 'different' && item.newerSide != 'right'))
          : (item.status == 'only_right' ||
                (item.status == 'different' && item.newerSide != 'left'));
      if (!shouldCopy) continue;
      final srcFull = '$srcRoot/${item.relPath}';
      final dstFull = '$dstRoot/${item.relPath}';
      final dstParent = File(dstFull).parent.path;
      final op = _bridge.copyItems([srcFull], dstParent);
      if (op.ok) synced++;
    }

    reloadBothPanes();
    openDeepCompare();
    statusBanner = leftToRight
        ? 'Synced $synced file(s) from Left → Right'
        : 'Synced $synced file(s) from Right ← Left';
    notifyListeners();
  }

  // --- Default Apps & "Open With..." Palette (Separate Open vs Edit F4) ---
  void openDefaultAppsModal() {
    closeContextMenu();
    activeDialog = ActiveDialog.defaultApps;
    notifyListeners();
  }

  void setDefaultGlobalEditor(String appPath) {
    defaultGlobalEditor = appPath.trim();
    persistSession();
    final label = defaultGlobalEditor.isEmpty
        ? 'Ask in F4 Palette'
        : defaultGlobalEditor.split('/').last.replaceAll('.app', '');
    statusBanner = 'Default F4 Editor set to $label';
    notifyListeners();
  }

  Future<void> browseForDefaultGlobalEditor() async {
    final picked = await NativeMacosBridge.pickApplicationBundle(
      title: 'Choose Global Default Editor (F4)',
    );
    if (picked != null && picked.isNotEmpty) {
      setDefaultGlobalEditor(picked);
    }
  }

  void setDefaultTerminalApp(String appPath) {
    defaultTerminalApp = appPath.trim();
    persistSession();
    final label = defaultTerminalApp.isEmpty
        ? 'macOS Terminal'
        : defaultTerminalApp.split('/').last.replaceAll('.app', '');
    statusBanner = 'Default Terminal set to $label';
    notifyListeners();
  }

  Future<void> browseForDefaultTerminalApp() async {
    final picked = await NativeMacosBridge.pickApplicationBundle(
      title: 'Choose Default Terminal Application',
    );
    if (picked != null && picked.isNotEmpty) {
      setDefaultTerminalApp(picked);
    }
  }

  void setExtensionDefaultApp(
    String rawExt, {
    String? openApp,
    String? editApp,
  }) {
    final ext = rawExt.trim().toLowerCase().replaceAll('.', '');
    if (ext.isEmpty) return;
    if (openApp != null) {
      if (openApp.isEmpty) {
        defaultOpenAppsByExt.remove(ext);
      } else {
        defaultOpenAppsByExt[ext] = openApp;
      }
    }
    if (editApp != null) {
      if (editApp.isEmpty) {
        defaultEditAppsByExt.remove(ext);
      } else {
        defaultEditAppsByExt[ext] = editApp;
      }
    }
    persistSession();
    statusBanner = 'Updated default app rule for .$ext';
    notifyListeners();
  }

  Future<void> pickCustomAppForExtension(
    String rawExt, {
    required bool forEdit,
  }) async {
    final ext = rawExt.trim().toLowerCase().replaceAll('.', '');
    if (ext.isEmpty) return;
    final picked = await NativeMacosBridge.pickApplicationBundle(
      title:
          'Choose Default ${forEdit ? "Edit (F4)" : "Open (Enter)"} App for .$ext',
    );
    if (picked != null && picked.isNotEmpty) {
      setExtensionDefaultApp(
        ext,
        openApp: forEdit ? null : picked,
        editApp: forEdit ? picked : null,
      );
    }
  }

  void removeExtensionRule(String rawExt) {
    final ext = rawExt.trim().toLowerCase().replaceAll('.', '');
    defaultOpenAppsByExt.remove(ext);
    defaultEditAppsByExt.remove(ext);
    persistSession();
    statusBanner = 'Cleared custom app defaults for .$ext';
    notifyListeners();
  }

  Future<void> applyMacosSystemDefaultForSelectedApp() async {
    final entry = openWithTargetEntry ?? focusedEntry;
    if (entry == null || openWithApps.isEmpty) return;
    final idx = openWithSelectedIndex.clamp(0, openWithApps.length - 1);
    final chosen = openWithApps[idx];
    final ok = await NativeMacosBridge.setSystemDefaultApp(
      path: entry.fullPath,
      ext: entry.ext,
      appPath: chosen.path,
    );
    if (entry.ext.isNotEmpty) {
      defaultOpenAppsByExt[entry.ext.toLowerCase()] = chosen.path;
      persistSession();
    }
    statusBanner = ok
        ? 'Set ${chosen.name} as macOS & FerroPane default for .${entry.ext}'
        : 'Saved ${chosen.name} as FerroPane default Open app for .${entry.ext}';
    await _loadOpenWithAppsFor(entry);
    notifyListeners();
  }

  Future<void> _loadOpenWithAppsFor(DirEntryModel entry) async {
    final apps = await NativeMacosBridge.getOpenWithApps(entry.fullPath);
    final extKey = entry.ext.toLowerCase();
    final savedOpen = defaultOpenAppsByExt[extKey];
    final savedEdit = defaultEditAppsByExt[extKey];

    final list = <OpenWithAppInfo>[];
    final seenPaths = <String>{};

    void insertOrAdd(OpenWithAppInfo info, {bool front = false}) {
      if (info.path.isEmpty || seenPaths.contains(info.path)) return;
      seenPaths.add(info.path);
      if (front) {
        list.insert(0, info);
      } else {
        list.add(info);
      }
    }

    // Prioritize remembered app for active role (Edit vs Open)
    final primarySaved = openWithForEditRole ? savedEdit : savedOpen;
    if (primarySaved != null &&
        primarySaved.isNotEmpty &&
        Directory(primarySaved).existsSync()) {
      final existing = apps.where((a) => a.path == primarySaved).firstOrNull;
      final name =
          existing?.name ?? primarySaved.split('/').last.replaceAll('.app', '');
      insertOrAdd(
        OpenWithAppInfo(
          name: name,
          path: primarySaved,
          isDefault: existing?.isDefault ?? false,
          isRememberedOpen: savedOpen == primarySaved,
          isRememberedEdit: savedEdit == primarySaved,
        ),
        front: true,
      );
    }

    for (final a in apps) {
      insertOrAdd(
        a.copyWith(
          isRememberedOpen: savedOpen != null && a.path == savedOpen,
          isRememberedEdit: savedEdit != null && a.path == savedEdit,
        ),
      );
    }

    openWithApps = list;
  }

  Future<void> openOpenWithPalette({
    DirEntryModel? target,
    bool forEdit = false,
  }) async {
    closeContextMenu();
    final entry = target ?? focusedEntry;
    if (entry == null || entry.isParent) return;
    openWithTargetEntry = entry;
    openWithSelectedIndex = 0;
    openWithForEditRole = forEdit;
    openWithRememberForOpen = false;
    openWithRememberForEdit = forEdit && entry.ext.isNotEmpty;
    if (openWithApps.isEmpty) {
      openWithApps = NativeMacosBridge.discoverInstalledEditorsAndViewers();
    }
    activeDialog = ActiveDialog.openWithPalette;
    notifyListeners();
    await _loadOpenWithAppsFor(entry);
    notifyListeners();
  }

  Future<void> triggerSmartF4({bool forcePicker = false}) async {
    final entry = focusedEntry;
    if (entry == null || entry.isParent) return;
    if (!entry.isDir && isRemoteVfsUri(entry.fullPath)) {
      await _openOrEditRemoteFile(
        entry,
        forEdit: true,
        forcePicker: forcePicker,
      );
      return;
    }
    if (entry.isDir) {
      if (!forcePicker &&
          defaultGlobalEditor.isNotEmpty &&
          Directory(defaultGlobalEditor).existsSync()) {
        final appName = defaultGlobalEditor
            .split('/')
            .last
            .replaceAll('.app', '');
        statusBanner = 'Opening folder ${entry.name} in $appName...';
        notifyListeners();
        await NativeMacosBridge.openFileWithApp(
          entry.fullPath,
          defaultGlobalEditor,
        );
        return;
      }
      await openOpenWithPalette(target: entry, forEdit: true);
      return;
    }

    final extKey = entry.ext.toLowerCase();
    final rememberedEditApp = defaultEditAppsByExt[extKey];
    if (!forcePicker &&
        rememberedEditApp != null &&
        rememberedEditApp.isNotEmpty &&
        Directory(rememberedEditApp).existsSync()) {
      final appName = rememberedEditApp.split('/').last.replaceAll('.app', '');
      statusBanner = 'Editing ${entry.name} with $appName (F4 Default)...';
      notifyListeners();
      await NativeMacosBridge.openFileWithApp(
        entry.fullPath,
        rememberedEditApp,
      );
      return;
    }

    if (!forcePicker &&
        defaultGlobalEditor.isNotEmpty &&
        Directory(defaultGlobalEditor).existsSync()) {
      final appName = defaultGlobalEditor
          .split('/')
          .last
          .replaceAll('.app', '');
      statusBanner = 'Editing ${entry.name} with $appName (Global F4 Editor)...';
      notifyListeners();
      await NativeMacosBridge.openFileWithApp(
        entry.fullPath,
        defaultGlobalEditor,
      );
      return;
    }

    await openOpenWithPalette(target: entry, forEdit: true);
  }

  void moveOpenWithSelection(int delta) {
    if (openWithApps.isEmpty) return;
    openWithSelectedIndex = (openWithSelectedIndex + delta).clamp(
      0,
      openWithApps.length - 1,
    );
    notifyListeners();
  }

  void toggleOpenWithRememberOpen() {
    openWithRememberForOpen = !openWithRememberForOpen;
    notifyListeners();
  }

  void toggleOpenWithRememberEdit() {
    openWithRememberForEdit = !openWithRememberForEdit;
    notifyListeners();
  }

  Future<void> launchOpenWithIndex(int index) async {
    if (index < 0 || index >= openWithApps.length) return;
    openWithSelectedIndex = index;
    await launchSelectedOpenWithApp();
  }

  Future<void> launchSelectedOpenWithApp() async {
    final entry = openWithTargetEntry ?? focusedEntry;
    if (entry == null || openWithApps.isEmpty) {
      closeDialog();
      return;
    }
    final idx = openWithSelectedIndex.clamp(0, openWithApps.length - 1);
    final chosen = openWithApps[idx];
    final extKey = entry.ext.toLowerCase();
    if (extKey.isNotEmpty &&
        (openWithRememberForOpen || openWithRememberForEdit)) {
      if (openWithRememberForOpen) {
        defaultOpenAppsByExt[extKey] = chosen.path;
      }
      if (openWithRememberForEdit) {
        defaultEditAppsByExt[extKey] = chosen.path;
      }
      persistSession();
    }
    activeDialog = ActiveDialog.none;
    closeContextMenu();
    if (isRemoteVfsUri(entry.fullPath) && !entry.isDir) {
      await _launchRemoteFileWithSpecificApp(
        entry,
        chosen.path,
        chosen.name,
        trackForAutoUpload: openWithForEditRole,
      );
      return;
    }
    statusBanner = 'Opened ${entry.name} with ${chosen.name}';
    notifyListeners();
    await NativeMacosBridge.openFileWithApp(entry.fullPath, chosen.path);
  }

  Future<void> browseOtherAppForOpenWith() async {
    final entry = openWithTargetEntry ?? contextMenuEntry ?? focusedEntry;
    if (entry == null) return;
    final remOpen = openWithRememberForOpen;
    final remEdit = openWithRememberForEdit;
    activeDialog = ActiveDialog.none;
    closeContextMenu();
    notifyListeners();
    final chosenPath = await NativeMacosBridge.pickOtherAppAndOpen(
      entry.fullPath,
    );
    if (chosenPath != null && chosenPath.isNotEmpty) {
      final appName = chosenPath.split('/').last.replaceAll('.app', '');
      final extKey = entry.ext.toLowerCase();
      if (extKey.isNotEmpty && (remOpen || remEdit)) {
        if (remOpen) defaultOpenAppsByExt[extKey] = chosenPath;
        if (remEdit) defaultEditAppsByExt[extKey] = chosenPath;
        persistSession();
      }
      statusBanner = 'Opened ${entry.name} with $appName';
      notifyListeners();
    }
  }

  Future<void> showRowContextMenu(
    PaneSide side,
    int rowIndex,
    Offset globalPosition,
  ) async {
    activeSide = side;
    final tab = tabFor(side);
    final clicked = getRow(tab, rowIndex);
    if (clicked == null || clicked.isParent) return;

    // Match macOS Finder: right-clicking an unselected row clears any prior selection
    // so context menu actions (Copy, Cut, Trash, etc.) target the clicked row unambiguously;
    // right-clicking an already-selected row preserves the multi-selection.
    if (!clicked.selected &&
        (tab.summary.selectedFiles + tab.summary.selectedDirs) > 0) {
      _bridge.selectAll(tab.rustPaneId, false);
      tab.activeShiftRangeRows.clear();
      _refreshTab(tab);
    }

    setCursor(side, rowIndex, ensureVisible: false, updateAnchor: !clicked.selected);
    final entry = focusedEntry;
    if (entry == null || entry.isParent) return;
    openWithTargetEntry = entry;
    openWithForEditRole = false;
    contextMenuEntry = entry;
    contextMenuPosition = globalPosition;
    notifyListeners();
    await _loadOpenWithAppsFor(entry);
    notifyListeners();
  }

  void closeContextMenu() {
    if (contextMenuPosition != null || contextMenuEntry != null) {
      contextMenuPosition = null;
      contextMenuEntry = null;
      notifyListeners();
    }
  }

  // --- F3 Lister, Quick View (Ctrl+Q), QuickLook, File Ops, Diff, Archives, Attrs, Checksums, Command Bar ---
  void openLister({String? explicitPath}) {
    closeContextMenu();
    String? targetPath = explicitPath;
    if (targetPath == null) {
      final entry = focusedEntry;
      if (entry == null || entry.isParent) return;
      if (entry.isDir) {
        toggleSelectionAtCursor(advanceCursor: false, calculateDirSize: true);
        return;
      }
      targetPath = entry.fullPath;
    }
    if (isRemoteVfsUri(targetPath)) {
      final dl = _bridge.vfsDownloadTemp(targetPath, purpose: 'lister');
      if (!dl.ok) {
        statusBanner = '⚠ Remote Lister failed: ${dl.message}';
        notifyListeners();
        return;
      }
      targetPath = dl.localPath;
    }
    listerOffset = 0;
    listerModeCode = 0; // Auto: Hex for binary, Text for UTF-8/UTF-16
    listerEncoding = 'auto';
    listerSearchBarVisible = false;
    listerSearchStatus = null;
    listerSlice = _bridge.readListerSliceEx(
      targetPath,
      offset: 0,
      maxBytes: 24576,
      modeCode: listerModeCode,
      encoding: listerEncoding,
    );
    listerHexMode = listerSlice?.mode == 'hex';
    activeDialog = ActiveDialog.lister;
    notifyListeners();
  }

  void _reloadCurrentListerSlice() {
    final current = listerSlice;
    if (current == null) return;
    listerSlice = _bridge.readListerSliceEx(
      current.filePath,
      offset: listerOffset,
      maxBytes: 24576,
      modeCode: listerModeCode,
      encoding: listerEncoding,
    );
    listerHexMode = listerSlice?.mode == 'hex';
  }

  void setListerMode({required bool hex}) {
    final current = listerSlice;
    if (current == null) return;
    listerModeCode = hex ? 3 : 1;
    listerHexMode = hex;
    _reloadCurrentListerSlice();
    notifyListeners();
  }

  void setListerEncoding(String encoding) {
    listerEncoding = encoding;
    if (listerModeCode == 3) {
      listerModeCode = 1;
    }
    _reloadCurrentListerSlice();
    notifyListeners();
  }

  void toggleListerWrap() {
    listerWrapLines = !listerWrapLines;
    notifyListeners();
  }

  void pageLister(int byteDelta) {
    final current = listerSlice;
    if (current == null) return;
    final maxStart = (current.fileSize - 1024).clamp(0, current.fileSize);
    listerOffset = (listerOffset + byteDelta).clamp(0, maxStart);
    _reloadCurrentListerSlice();
    notifyListeners();
  }

  void jumpListerToFraction(double fraction) {
    final current = listerSlice;
    if (current == null || current.fileSize <= 0) return;
    final maxStart = (current.fileSize - 1024).clamp(0, current.fileSize);
    final raw = (current.fileSize * fraction.clamp(0.0, 1.0)).round();
    final aligned = listerHexMode ? (raw ~/ 16) * 16 : raw;
    listerOffset = aligned.clamp(0, maxStart);
    _reloadCurrentListerSlice();
    notifyListeners();
  }

  void toggleListerSearchBar() {
    listerSearchBarVisible = !listerSearchBarVisible;
    listerSearchStatus = null;
    notifyListeners();
    if (listerSearchBarVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (activeDialog == ActiveDialog.lister && listerSearchBarVisible) {
          listerSearchFocusNode.requestFocus();
        }
      });
    }
  }

  void toggleListerSearchCase() {
    listerSearchCaseSensitive = !listerSearchCaseSensitive;
    notifyListeners();
  }

  void toggleListerSearchRegex() {
    listerSearchRegex = !listerSearchRegex;
    if (listerSearchRegex) listerSearchHex = false;
    notifyListeners();
  }

  void toggleListerSearchHex() {
    listerSearchHex = !listerSearchHex;
    if (listerSearchHex) listerSearchRegex = false;
    notifyListeners();
  }

  void runListerSearch({required bool forward, bool fromCurrentOffset = false}) {
    final current = listerSlice;
    final q = listerSearchController.text.trim();
    if (current == null || q.isEmpty) {
      if (!listerSearchBarVisible) toggleListerSearchBar();
      return;
    }

    final int startOff;
    if (fromCurrentOffset) {
      startOff = listerOffset;
    } else if (forward) {
      startOff = (listerOffset + 1).clamp(0, current.fileSize);
    } else {
      startOff = listerOffset;
    }

    var res = _bridge.searchLister(
      current.filePath,
      q,
      startOffset: startOff,
      forward: forward,
      caseSensitive: listerSearchCaseSensitive,
      useRegex: listerSearchRegex,
      hexSearch: listerSearchHex,
    );

    // Wrap around once if not found from current offset
    if (res.ok && !res.found) {
      final wrapStart = forward ? 0 : current.fileSize;
      res = _bridge.searchLister(
        current.filePath,
        q,
        startOffset: wrapStart,
        forward: forward,
        caseSensitive: listerSearchCaseSensitive,
        useRegex: listerSearchRegex,
        hexSearch: listerSearchHex,
      );
    }

    if (!res.ok) {
      listerSearchStatus = res.error ?? 'Search error';
    } else if (!res.found) {
      listerSearchStatus = 'No match for "$q"';
    } else {
      listerOffset = listerHexMode
          ? (res.matchOffset ~/ 16) * 16
          : res.matchOffset;
      _reloadCurrentListerSlice();
      listerSearchStatus = 'Match @ byte ${res.matchOffset}';
    }
    notifyListeners();
  }

  // --- Embedded Quick View Panel (Ctrl+Q) ---
  PaneSide get quickViewSide =>
      activeSide == PaneSide.left ? PaneSide.right : PaneSide.left;

  bool isPaneShowingQuickView(PaneSide side) =>
      quickViewEnabled && side != activeSide;

  void toggleQuickView() {
    closeContextMenu();
    quickViewEnabled = !quickViewEnabled;
    if (quickViewEnabled) {
      _refreshQuickViewPreview();
      statusBanner =
          '👁 Quick View Panel ON (Ctrl+Q) — Navigate files with ↑/↓ for instant live preview';
    } else {
      quickViewSlice = null;
      quickViewArchiveInfo = null;
      statusBanner = 'Quick View Panel OFF';
    }
    notifyListeners();
  }

  void toggleQuickViewHex() {
    quickViewForceHex = !quickViewForceHex;
    _refreshQuickViewPreview();
    notifyListeners();
  }

  void toggleQuickViewWrap() {
    quickViewWrap = !quickViewWrap;
    notifyListeners();
  }

  void _refreshQuickViewPreview() {
    final entry = focusedEntry;
    if (entry != null && !entry.isParent && !isRemoteVfsUri(entry.fullPath)) {
      NativeMacosBridge.updateQuickLookIfVisible(entry.fullPath);
    }
    if (!quickViewEnabled) return;
    if (entry == null || entry.isParent || entry.isDir) {
      quickViewSlice = null;
      quickViewArchiveInfo = null;
      return;
    }
    String previewPath = entry.fullPath;
    if (isRemoteVfsUri(previewPath)) {
      if (entry.size > 2 * 1024 * 1024) {
        quickViewArchiveInfo = null;
        quickViewSlice = ListerSliceModel(
          ok: true,
          filePath: previewPath,
          fileSize: entry.size,
          offset: 0,
          length: 0,
          isBinary: false,
          mode: 'text',
          content:
              'Remote file is ${formatBytes(entry.size)}.\nPress F3 to stream/download into Lister, or F5 to download.',
        );
        return;
      }
      final dl = _bridge.vfsDownloadTemp(previewPath, purpose: 'quickview');
      if (!dl.ok) {
        quickViewSlice = null;
        return;
      }
      previewPath = dl.localPath;
    }
    if (entry.isArchive && !quickViewForceHex) {
      quickViewArchiveInfo = _bridge.inspectArchive(
        previewPath,
        maxEntries: 250,
      );
      quickViewSlice = null;
      return;
    }
    quickViewArchiveInfo = null;
    if (entry.isImageFile && !quickViewForceHex && !isRemoteVfsUri(entry.fullPath)) {
      quickViewSlice = null;
      return;
    }
    quickViewSlice = _bridge.readListerSliceEx(
      previewPath,
      offset: 0,
      maxBytes: 16384,
      modeCode: quickViewForceHex ? 3 : 0,
      encoding: 'auto',
    );
  }

  Future<void> triggerQuickLook() async {
    final entry = focusedEntry;
    if (entry == null || entry.isParent) return;
    await NativeMacosBridge.toggleQuickLook(entry.fullPath);
  }

  Future<void> revealFocusedInFinder() async {
    final selected = _bridge.getSelectedPaths(activeTab.rustPaneId);
    if (selected.isNotEmpty) {
      await NativeMacosBridge.revealInFinder(
        selected.first,
        paths: selected,
      );
      return;
    }
    final entry = focusedEntry;
    final path = (entry == null || entry.isParent)
        ? activeTab.summary.currentPath
        : entry.fullPath;
    await NativeMacosBridge.revealInFinder(path);
  }

  Future<void> openTerminalInActivePane() async {
    await NativeMacosBridge.openTerminal(
      activeTab.summary.currentPath,
      preferredAppPath: defaultTerminalApp.isNotEmpty
          ? defaultTerminalApp
          : null,
    );
  }

  // --- Overwrite Conflict Protection & Background Transfer Queue (F2) ---
  void _promptOverwriteConflict({
    required String opKind,
    required List<String> sources,
    required String destDir,
    required ConflictCheckResultModel check,
    required bool useQueue,
    bool clearPasteboardCut = false,
  }) {
    pendingConflictOpKind = opKind;
    pendingConflictSources = List<String>.from(sources);
    pendingConflictDestDir = destDir;
    pendingConflictUseQueue = useQueue;
    pendingConflictClearPasteboardCut = clearPasteboardCut;
    activeConflictCheck = check;
    activeDialog = ActiveDialog.overwriteConflict;
    statusBanner =
        '⚠ ${check.conflictCount} target file(s) already exist — Choose Overwrite, Skip, Older, or Auto-Rename';
    notifyListeners();
  }

  Future<void> resolveOverwriteConflict(String policy) async {
    final sources = pendingConflictSources;
    final destDir = pendingConflictDestDir;
    final opKind = pendingConflictOpKind;
    final useQueue = pendingConflictUseQueue;
    final clearCut = pendingConflictClearPasteboardCut;

    activeConflictCheck = null;
    pendingConflictSources = const [];
    activeDialog = ActiveDialog.none;

    if (sources.isEmpty || policy == 'cancel') {
      statusBanner = 'Cancelled $opKind';
      notifyListeners();
      return;
    }

    if (useQueue) {
      _enqueueBackgroundJob(
        opKind: opKind,
        sources: sources,
        destDir: destDir,
        policy: policy,
      );
      return;
    }

    final res = opKind == 'move'
        ? _bridge.moveItems(sources, destDir, policy: policy)
        : _bridge.copyItems(sources, destDir, policy: policy);

    if (clearCut && res.ok) {
      cutPaths.clear();
      await NativeMacosBridge.clearPasteboardCutFlag();
    } else if (opKind == 'move' && res.ok) {
      for (final s in sources) {
        cutPaths.remove(s);
      }
    }
    reloadBothPanes();
    statusBanner = res.message;
    notifyListeners();
  }

  void openDiffForFirstConflict() {
    final first = activeConflictCheck?.items.firstOrNull;
    if (first == null || first.isDir) return;
    openContentDiff(leftPath: first.srcPath, rightPath: first.dstPath);
  }

  void _enqueueBackgroundJob({
    required String opKind,
    required List<String> sources,
    required String destDir,
    String policy = 'overwrite',
    bool useTrash = true,
  }) {
    final jobId = _bridge.enqueueTransferJob(
      opKind: opKind,
      sources: sources,
      destDir: destDir,
      policy: policy,
      useTrash: useTrash,
    );
    transferQueueStatus = _bridge.getTransferStatus();
    statusBanner =
        '⏳ Queued background $opKind job #$jobId (${sources.length} item(s))';
    _startTransferStatusPolling();
    notifyListeners();
  }

  void _startTransferStatusPolling() {
    if (_transferPollTimer != null) return;
    _transferPollTimer = Timer.periodic(const Duration(milliseconds: 100), (
      timer,
    ) {
      final snap = _bridge.getTransferStatus();
      final prevEpoch = _lastSeenTransferEpoch;
      transferQueueStatus = snap;
      if (snap.completedEpoch != prevEpoch) {
        _lastSeenTransferEpoch = snap.completedEpoch;
        final latest = snap.recentFinished.firstOrNull;
        if (latest != null) {
          statusBanner = latest.message;
        }
        reloadBothPanes();
      } else {
        notifyListeners();
      }
      if (!snap.hasActiveOrQueued) {
        timer.cancel();
        _transferPollTimer = null;
      }
    });
  }

  void cancelBackgroundTransfer({int jobId = 0}) {
    _bridge.cancelTransferJob(jobId: jobId);
    transferQueueStatus = _bridge.getTransferStatus();
    statusBanner = 'Cancelling background transfer...';
    notifyListeners();
  }

  void dismissFinishedTransfers() {
    _bridge.clearFinishedTransfers();
    transferQueueStatus = _bridge.getTransferStatus();
    notifyListeners();
  }

  /// Pressed `F2` (or clicked `F2 Queue`) inside `F5` Copy, `F6` Move, or `F8` Delete dialog.
  void queueActiveDialogInBackground() {
    final input = dialogTextController.text.trim();
    if (activeDialog == ActiveDialog.copyConfirm) {
      executeCopy(input, useBackgroundQueue: true);
    } else if (activeDialog == ActiveDialog.moveConfirm) {
      executeMove(input, useBackgroundQueue: true);
    } else if (activeDialog == ActiveDialog.deleteConfirm) {
      executeDelete(useBackgroundQueue: true);
    }
  }

  void openCopyDialog() {
    if (getActionTargetPaths().isEmpty) return;
    _openDialogWithText(
      ActiveDialog.copyConfirm,
      inactiveTab.summary.currentPath,
    );
  }

  void executeCopy(String destinationDir, {bool useBackgroundQueue = false}) {
    _snapshotSelectionIfNonEmpty(activeTab);
    final targets = getActionTargetPaths();
    activeDialog = ActiveDialog.none;
    if (targets.isEmpty || destinationDir.isEmpty) return;

    final check = _bridge.checkConflicts(targets, destinationDir, isMove: false);
    if (check.hasConflicts) {
      _promptOverwriteConflict(
        opKind: 'copy',
        sources: targets,
        destDir: destinationDir,
        check: check,
        useQueue: useBackgroundQueue,
      );
      return;
    }

    if (useBackgroundQueue) {
      _enqueueBackgroundJob(
        opKind: 'copy',
        sources: targets,
        destDir: destinationDir,
      );
      return;
    }

    final res = _bridge.copyItems(targets, destinationDir);
    statusBanner = res.message;
    reloadBothPanes();
  }

  void openMoveDialog() {
    if (getActionTargetPaths().isEmpty) return;
    _openDialogWithText(
      ActiveDialog.moveConfirm,
      inactiveTab.summary.currentPath,
    );
  }

  void executeMove(String destinationDir, {bool useBackgroundQueue = false}) {
    _snapshotSelectionIfNonEmpty(activeTab);
    final targets = getActionTargetPaths();
    activeDialog = ActiveDialog.none;
    if (targets.isEmpty || destinationDir.isEmpty) return;

    final check = _bridge.checkConflicts(targets, destinationDir, isMove: true);
    if (check.hasConflicts) {
      _promptOverwriteConflict(
        opKind: 'move',
        sources: targets,
        destDir: destinationDir,
        check: check,
        useQueue: useBackgroundQueue,
      );
      return;
    }

    if (useBackgroundQueue) {
      _enqueueBackgroundJob(
        opKind: 'move',
        sources: targets,
        destDir: destinationDir,
      );
      return;
    }

    final res = _bridge.moveItems(targets, destinationDir);
    statusBanner = res.message;
    reloadBothPanes();
  }

  void openMkdirDialog() {
    _openDialogWithText(ActiveDialog.mkdirPrompt, 'NewFolder');
  }

  void executeMkdir(String folderName) {
    activeDialog = ActiveDialog.none;
    final res = _bridge.createDirectory(
      activeTab.summary.currentPath,
      folderName,
    );
    statusBanner = res.message;
    reloadBothPanes();
  }

  // --- Shift+F4: Create New Empty File (& Open in Configured Editor) ---
  void openCreateFileDialog() {
    closeContextMenu();
    _openDialogWithText(ActiveDialog.createFilePrompt, 'new_file.txt');
  }

  Future<void> executeCreateFile(
    String fileName, {
    bool forceAppPicker = false,
  }) async {
    activeDialog = ActiveDialog.none;
    final clean = fileName.trim();
    if (clean.isEmpty) return;

    final res = _bridge.createEmptyFile(activeTab.summary.currentPath, clean);
    if (!res.ok) {
      statusBanner = res.message;
      notifyListeners();
      return;
    }

    reloadBothPanes();
    _restoreCursorToPath(activeTab, res.fullPath);

    final ext = clean.contains('.') ? clean.split('.').last.toLowerCase() : '';
    final rememberedEdit = defaultEditAppsByExt[ext];
    if (isRemoteVfsUri(res.fullPath)) {
      if (forceAppPicker ||
          (rememberedEdit != null &&
              rememberedEdit.isNotEmpty &&
              Directory(rememberedEdit).existsSync()) ||
          (defaultGlobalEditor.isNotEmpty &&
              Directory(defaultGlobalEditor).existsSync())) {
        final focused = focusedEntry;
        if (focused != null && focused.fullPath == res.fullPath) {
          await _openOrEditRemoteFile(
            focused,
            forEdit: true,
            forcePicker: forceAppPicker,
          );
          return;
        }
      }
      statusBanner = '${res.message} (Press F4 to edit remote file)';
      notifyListeners();
      return;
    }
    if (forceAppPicker) {
      await openOpenWithPalette(forEdit: true);
      return;
    }
    if (rememberedEdit != null &&
        rememberedEdit.isNotEmpty &&
        Directory(rememberedEdit).existsSync()) {
      statusBanner = '${res.message} — Opening in F4 editor';
      notifyListeners();
      await NativeMacosBridge.openFileWithApp(res.fullPath, rememberedEdit);
      return;
    }
    if (defaultGlobalEditor.isNotEmpty &&
        Directory(defaultGlobalEditor).existsSync()) {
      statusBanner = '${res.message} — Opening in global F4 editor';
      notifyListeners();
      await NativeMacosBridge.openFileWithApp(
        res.fullPath,
        defaultGlobalEditor,
      );
      return;
    }

    statusBanner = '${res.message} (Press F4 to open in editor)';
    notifyListeners();
  }

  void openDeleteDialog({bool useTrash = true}) {
    final targets = getActionTargetPaths();
    if (targets.isEmpty) return;
    final anyRemote = targets.any(isRemoteVfsUri);
    deleteUseTrash = useTrash && !anyRemote;
    _openDialogWithText(ActiveDialog.deleteConfirm, '');
  }

  void executeDelete({bool useBackgroundQueue = false}) {
    _snapshotSelectionIfNonEmpty(activeTab);
    final targets = getActionTargetPaths();
    final trash = deleteUseTrash;
    activeDialog = ActiveDialog.none;
    if (targets.isEmpty) return;

    if (useBackgroundQueue) {
      _enqueueBackgroundJob(
        opKind: 'delete',
        sources: targets,
        destDir: '',
        useTrash: trash,
      );
      return;
    }

    final res = _bridge.deleteItems(targets, useTrash: trash);
    statusBanner = res.message;
    reloadBothPanes();
  }

  // --- Compare Files by Content (⇧⌘D / Diff) ---
  void openContentDiff({
    String? leftPath,
    String? rightPath,
    bool fromDeepCompare = false,
  }) {
    closeContextMenu();
    String? resolvedLeft = leftPath;
    String? resolvedRight = rightPath;

    if (resolvedLeft == null || resolvedRight == null) {
      final activeSel = getActionTargetEntries()
          .where((e) => !e.isDir && !e.isParent)
          .toList();
      if (activeSel.length >= 2) {
        resolvedLeft = activeSel[0].fullPath;
        resolvedRight = activeSel[1].fullPath;
      } else {
        final leftFocused = getRow(leftTab, leftTab.cursorIndex);
        final rightFocused = getRow(rightTab, rightTab.cursorIndex);
        final activeFile = activeSel.firstOrNull;
        if (activeFile != null) {
          final otherTab = inactiveTab;
          final sameNameCandidate =
              '${otherTab.summary.currentPath}/${activeFile.name.split('/').last}';
          if (File(sameNameCandidate).existsSync() &&
              sameNameCandidate != activeFile.fullPath) {
            if (activeSide == PaneSide.left) {
              resolvedLeft = activeFile.fullPath;
              resolvedRight = sameNameCandidate;
            } else {
              resolvedLeft = sameNameCandidate;
              resolvedRight = activeFile.fullPath;
            }
          } else if (leftFocused != null &&
              !leftFocused.isDir &&
              !leftFocused.isParent &&
              rightFocused != null &&
              !rightFocused.isDir &&
              !rightFocused.isParent) {
            resolvedLeft = leftFocused.fullPath;
            resolvedRight = rightFocused.fullPath;
          }
        }
      }
    }

    if (resolvedLeft == null || resolvedRight == null) {
      statusBanner =
          'Select 2 files in one pane, or focus a file in Left & Right panes to Compare Content (⇧⌘D)';
      notifyListeners();
      return;
    }

    if (isRemoteVfsUri(resolvedLeft)) {
      final dl = _bridge.vfsDownloadTemp(resolvedLeft, purpose: 'diff');
      if (!dl.ok) {
        statusBanner = '⚠ Remote diff download failed: ${dl.message}';
        notifyListeners();
        return;
      }
      resolvedLeft = dl.localPath;
    }
    if (isRemoteVfsUri(resolvedRight)) {
      final dl = _bridge.vfsDownloadTemp(resolvedRight, purpose: 'diff');
      if (!dl.ok) {
        statusBanner = '⚠ Remote diff download failed: ${dl.message}';
        notifyListeners();
        return;
      }
      resolvedRight = dl.localPath;
    }

    returnToDeepCompareAfterDiff = fromDeepCompare;
    currentDiffHunkPos = 0;
    activeDiffResult = _bridge.diffFiles(
      resolvedLeft,
      resolvedRight,
      ignoreWhitespace: diffIgnoreWhitespace,
      ignoreCase: diffIgnoreCase,
    );
    activeDialog = ActiveDialog.contentDiff;
    final d = activeDiffResult!;
    statusBanner = d.identical
        ? '✓ Files are identical: ${resolvedLeft.split('/').last} == ${resolvedRight.split('/').last}'
        : '≠ Content Diff: ${d.diffBlockCount} difference block(s) — Press F7/N next, Shift+F7/P prev';
    notifyListeners();
  }

  void reloadContentDiff() {
    final cur = activeDiffResult;
    if (cur == null) return;
    activeDiffResult = _bridge.diffFiles(
      cur.leftPath,
      cur.rightPath,
      ignoreWhitespace: diffIgnoreWhitespace,
      ignoreCase: diffIgnoreCase,
    );
    currentDiffHunkPos = 0;
    notifyListeners();
  }

  void toggleDiffIgnoreWhitespace() {
    diffIgnoreWhitespace = !diffIgnoreWhitespace;
    reloadContentDiff();
  }

  void toggleDiffIgnoreCase() {
    diffIgnoreCase = !diffIgnoreCase;
    reloadContentDiff();
  }

  void toggleDiffOnlyChanges() {
    diffOnlyChanges = !diffOnlyChanges;
    notifyListeners();
  }

  void stepDiffHunk(int delta) {
    final res = activeDiffResult;
    if (res == null || res.diffRowIndices.isEmpty) return;
    final count = res.diffRowIndices.length;
    currentDiffHunkPos = (currentDiffHunkPos + delta) % count;
    if (currentDiffHunkPos < 0) currentDiffHunkPos += count;
    if (!diffOnlyChanges && diffScrollController.hasClients) {
      final targetRow = res.diffRowIndices[currentDiffHunkPos];
      final targetPx = (targetRow * 24.0 - 60.0).clamp(
        0.0,
        diffScrollController.position.maxScrollExtent,
      );
      diffScrollController.jumpTo(targetPx);
    }
    notifyListeners();
  }

  void copyDiffFileSide({required bool leftToRight}) {
    final res = activeDiffResult;
    if (res == null) return;
    final src = leftToRight ? res.leftPath : res.rightPath;
    final dst = leftToRight ? res.rightPath : res.leftPath;
    try {
      File(src).copySync(dst);
      reloadBothPanes();
      reloadContentDiff();
      statusBanner = leftToRight
          ? 'Copied Left file → Right file'
          : 'Copied Right file → Left file';
    } catch (e) {
      statusBanner = 'Copy failed: $e';
    }
    notifyListeners();
  }

  void closeContentDiff() {
    if (returnToDeepCompareAfterDiff && compareResult != null) {
      returnToDeepCompareAfterDiff = false;
      openDeepCompare();
      return;
    }
    closeDialog();
  }

  // --- Archive Packing (Alt+F5) & Unpacking (Alt+F9) ---
  void openPackArchiveDialog() {
    closeContextMenu();
    final targets = getActionTargetPaths();
    if (targets.isEmpty) return;
    final baseName = targets.length == 1
        ? targets.first.split('/').last
        : activeTab.summary.currentPath
                  .split('/')
                  .where((s) => s.isNotEmpty)
                  .lastOrNull ??
              'archive';
    final destDir = inactiveTab.summary.currentPath;
    _openDialogWithText(
      ActiveDialog.packArchive,
      '$destDir/$baseName.$packArchiveFormat',
    );
  }

  void setPackArchiveFormat(String fmt) {
    packArchiveFormat = fmt;
    final cur = dialogTextController.text.trim();
    if (cur.isNotEmpty) {
      String stripped = cur;
      for (final ext in [
        '.tar.gz',
        '.tar.xz',
        '.tar.bz2',
        '.tgz',
        '.txz',
        '.tbz2',
        '.zip',
        '.7z',
        '.tar',
      ]) {
        if (stripped.toLowerCase().endsWith(ext)) {
          stripped = stripped.substring(0, stripped.length - ext.length);
          break;
        }
      }
      dialogTextController.text = '$stripped.$fmt';
    }
    notifyListeners();
  }

  void executePackArchive(String destArchivePath) {
    final targets = getActionTargetPaths();
    activeDialog = ActiveDialog.none;
    if (targets.isEmpty || destArchivePath.trim().isEmpty) return;
    final res = _bridge.packArchive(
      targets,
      destArchivePath.trim(),
      format: packArchiveFormat,
      overwrite: packOverwriteExisting,
    );
    reloadBothPanes();
    statusBanner = res.ok ? '📦 ${res.message}' : '⚠ ${res.message}';
    notifyListeners();
  }

  void openUnpackArchiveDialog() {
    closeContextMenu();
    final entries = getActionTargetEntries()
        .where((e) => e.isArchive)
        .toList(growable: false);
    if (entries.isEmpty) {
      statusBanner =
          'Focus or select an archive (.zip, .7z, .tar.gz, .tar.xz) to Unpack (⌥F9)';
      notifyListeners();
      return;
    }
    _openDialogWithText(
      ActiveDialog.unpackArchive,
      inactiveTab.summary.currentPath,
    );
  }

  void toggleUnpackEachToSubfolder() {
    unpackEachToSubfolder = !unpackEachToSubfolder;
    notifyListeners();
  }

  void executeUnpackArchive(String destBaseDir) {
    final entries = getActionTargetEntries()
        .where((e) => e.isArchive)
        .toList(growable: false);
    activeDialog = ActiveDialog.none;
    if (entries.isEmpty || destBaseDir.trim().isEmpty) return;

    int okCount = 0;
    String lastMsg = '';
    for (final e in entries) {
      final targetDir = unpackEachToSubfolder
          ? '${destBaseDir.trim()}/${e.archiveBaseName}'
          : destBaseDir.trim();
      final res = _bridge.unpackArchive(e.fullPath, targetDir);
      if (res.ok) {
        okCount++;
      }
      lastMsg = res.message;
    }
    reloadBothPanes();
    statusBanner = entries.length == 1
        ? lastMsg
        : '📦 Extracted $okCount / ${entries.length} archive(s) → $destBaseDir';
    notifyListeners();
  }

  // --- Permissions / Attributes / Timestamps / macOS Quarantine (⌘I / Alt+Enter) ---
  void openAttributesModal({DirEntryModel? target}) {
    closeContextMenu();
    final paths = getActionTargetPaths(explicitTarget: target);
    if (paths.isEmpty) return;
    final info = _bridge.inspectAttributes(paths);
    activeAttributesInfo = info;
    editModeBits = info.modeBits & 0x1FF; // 0777 octal
    attrsOctalController.text = info.modeOctal;
    attrsApplyMode = true;
    attrsApplyMtime = false;
    attrsClearQuarantine = info.hasQuarantine;
    attrsRecursive = false;
    final dt = DateTime.fromMillisecondsSinceEpoch(
      (info.modifiedSec > 0 ? info.modifiedSec : 0) * 1000,
    );
    attrsMtimeController.text = _formatIsoLocalMinute(dt);
    activeDialog = ActiveDialog.attributesModal;
    notifyListeners();
  }

  String _formatIsoLocalMinute(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm:$ss';
  }

  void toggleAttrPermissionBit(int mask) {
    editModeBits ^= mask;
    attrsOctalController.text = editModeBits.toRadixString(8).padLeft(3, '0');
    attrsApplyMode = true;
    notifyListeners();
  }

  void setAttrOctalInput(String raw) {
    final cleaned = raw.trim();
    final parsed = int.tryParse(cleaned, radix: 8);
    if (parsed != null && parsed >= 0 && parsed <= 0xFFF) { // 07777 octal
      editModeBits = parsed;
      attrsApplyMode = true;
      notifyListeners();
    }
  }

  void toggleAttrsRecursive() {
    attrsRecursive = !attrsRecursive;
    notifyListeners();
  }

  void toggleAttrsApplyMtime() {
    attrsApplyMtime = !attrsApplyMtime;
    notifyListeners();
  }

  void toggleAttrsClearQuarantine() {
    attrsClearQuarantine = !attrsClearQuarantine;
    notifyListeners();
  }

  void touchAttributesTimestampNow() {
    attrsMtimeController.text = _formatIsoLocalMinute(DateTime.now());
    attrsApplyMtime = true;
    notifyListeners();
  }

  void applyAttributesChanges() {
    final paths = getActionTargetPaths();
    activeDialog = ActiveDialog.none;
    if (paths.isEmpty) return;

    int mtimeSec = activeAttributesInfo?.modifiedSec ?? 0;
    if (attrsApplyMtime) {
      final raw = attrsMtimeController.text.trim().replaceFirst(' ', 'T');
      final parsed = DateTime.tryParse(raw);
      if (parsed != null) {
        mtimeSec = parsed.millisecondsSinceEpoch ~/ 1000;
      }
    }

    final res = _bridge.applyAttributes(
      paths,
      modeBits: editModeBits,
      applyMode: attrsApplyMode,
      modifiedSec: mtimeSec,
      applyMtime: attrsApplyMtime,
      clearQuarantine: attrsClearQuarantine,
      recursive: attrsRecursive,
    );
    reloadBothPanes();
    statusBanner = res.message;
    notifyListeners();
  }

  // --- Checksums Compute & Manifest Verification (⇧⌘K) ---
  void openChecksumModal({String? manifestToVerify, DirEntryModel? target}) {
    closeContextMenu();
    checksumExpectedController.clear();
    if (manifestToVerify != null && manifestToVerify.isNotEmpty) {
      activeChecksumBatch = null;
      activeChecksumVerify = _bridge.verifyChecksumManifest(manifestToVerify);
      activeDialog = ActiveDialog.checksumModal;
      final v = activeChecksumVerify!;
      statusBanner =
          '🔐 Verified ${manifestToVerify.split('/').last}: ${v.okCount} OK, ${v.mismatchCount} mismatch, ${v.missingCount} missing';
      notifyListeners();
      return;
    }

    final entries = getActionTargetEntries(explicitTarget: target);
    if (entries.length == 1 && entries.first.isChecksumManifest) {
      openChecksumModal(manifestToVerify: entries.first.fullPath);
      return;
    }
    final filePaths = entries
        .where((e) => !e.isDir && !e.isParent)
        .map((e) => e.fullPath)
        .toList(growable: false);
    if (filePaths.isEmpty) {
      statusBanner = 'Select one or more files to compute CRC32/MD5/SHA1/SHA256';
      notifyListeners();
      return;
    }

    activeChecksumVerify = null;
    activeChecksumBatch = _bridge.computeChecksums(filePaths);
    activeDialog = ActiveDialog.checksumModal;
    statusBanner =
        '🔐 Computed CRC32, MD5, SHA-1, SHA-256 for ${filePaths.length} file(s)';
    notifyListeners();
  }

  void saveChecksumManifestFile(String format, {bool toOtherPane = false}) {
    final batch = activeChecksumBatch;
    if (batch == null || batch.items.isEmpty) return;
    final dir = toOtherPane
        ? inactiveTab.summary.currentPath
        : activeTab.summary.currentPath;
    final base = batch.items.length == 1
        ? batch.items.first.name
        : 'CHECKSUMS';
    final String fileName;
    final String content;
    switch (format) {
      case 'md5':
        fileName = '$base.md5';
        content = batch.md5Manifest;
        break;
      case 'sfv':
        fileName = '$base.sfv';
        content = batch.sfvManifest;
        break;
      default:
        fileName = '$base.sha256';
        content = batch.sha256Manifest;
    }
    if (content.trim().isEmpty) return;
    final outPath = '$dir/$fileName';
    try {
      File(outPath).writeAsStringSync(content);
      reloadBothPanes();
      statusBanner = '💾 Saved checksum manifest → $outPath';
    } catch (e) {
      statusBanner = 'Failed to save manifest: $e';
    }
    notifyListeners();
  }

  // --- Interactive Bottom Command-Line Prompt ---
  void focusCommandPrompt() {
    closeContextMenu();
    commandLineFocusNode.requestFocus();
    notifyListeners();
  }

  String _shellQuoteIfNeeded(String token) {
    if (RegExp(r'^[A-Za-z0-9._/@:+-]+$').hasMatch(token)) {
      return token;
    }
    return "'${token.replaceAll("'", "'\\''")}'";
  }

  void insertFocusedIntoCommandPrompt({required bool fullPath}) {
    final entry = focusedEntry;
    if (entry == null || entry.isParent) {
      focusCommandPrompt();
      return;
    }
    final rawToken = fullPath ? entry.fullPath : entry.name;
    final quoted = _shellQuoteIfNeeded(rawToken);
    final cur = commandLineController.text;
    final prefix = (cur.isEmpty || cur.endsWith(' ')) ? cur : '$cur ';
    final next = '$prefix$quoted ';
    commandLineController.text = next;
    commandLineController.selection = TextSelection.collapsed(
      offset: next.length,
    );
    commandLineFocusNode.requestFocus();
    notifyListeners();
  }

  void cycleCommandHistory(int delta) {
    if (commandHistory.isEmpty) return;
    if (commandHistoryCursor < 0) {
      commandHistoryCursor = delta < 0 ? commandHistory.length - 1 : 0;
    } else {
      commandHistoryCursor = (commandHistoryCursor + delta).clamp(
        0,
        commandHistory.length - 1,
      );
    }
    final cmd = commandHistory[commandHistoryCursor];
    commandLineController.text = cmd;
    commandLineController.selection = TextSelection.collapsed(
      offset: cmd.length,
    );
    notifyListeners();
  }

  void dismissCommandOutput() {
    if (commandOutputVisible) {
      commandOutputVisible = false;
      notifyListeners();
    }
  }

  Future<void> executeBottomCommand([String? overrideCommand]) async {
    final cmd = (overrideCommand ?? commandLineController.text).trim();
    if (cmd.isEmpty) return;

    if (commandHistory.isEmpty || commandHistory.last != cmd) {
      commandHistory.add(cmd);
    }
    commandHistoryCursor = -1;
    commandLineController.clear();

    final cwd = activeTab.summary.currentPath;

    // Built-in `cd` handling navigates the active pane directly
    if (cmd == 'cd' || cmd.startsWith('cd ')) {
      final arg = cmd == 'cd' ? '~' : cmd.substring(3).trim();
      final home = Platform.environment['HOME'] ?? '/';
      String target;
      if (arg.isEmpty || arg == '~') {
        target = home;
      } else if (arg.startsWith('~/')) {
        target = '$home/${arg.substring(2)}';
      } else if (arg == '..') {
        navigateUp();
        return;
      } else if (arg.startsWith('/')) {
        target = arg;
      } else {
        target = '$cwd/$arg';
      }
      navigateToPath(target);
      return;
    }

    if (cmd == 'clear' || cmd == 'cls') {
      lastCommandOutput = '';
      commandOutputVisible = false;
      notifyListeners();
      return;
    }

    isCommandRunning = true;
    lastExecutedCommand = cmd;
    statusBanner = '⚡ Running in $cwd: $cmd';
    notifyListeners();

    try {
      final res = await Process.run(
        '/bin/zsh',
        ['-c', cmd],
        workingDirectory: cwd,
      );
      final out = res.stdout.toString();
      final err = res.stderr.toString();
      final combined = [
        if (out.trimRight().isNotEmpty) out.trimRight(),
        if (err.trimRight().isNotEmpty) err.trimRight(),
      ].join('\n');

      isCommandRunning = false;
      lastCommandExitCode = res.exitCode;
      lastCommandOutput = combined.isEmpty
          ? '(Command exited with code ${res.exitCode}, no output)'
          : combined;
      commandOutputVisible = true;
      reloadBothPanes();
      statusBanner = res.exitCode == 0
          ? '✓ [$cwd \$ $cmd] completed (exit 0)'
          : '✗ [$cwd \$ $cmd] failed (exit ${res.exitCode})';
    } catch (e) {
      isCommandRunning = false;
      lastCommandExitCode = -1;
      lastCommandOutput = 'Error executing command: $e';
      commandOutputVisible = true;
      statusBanner = '✗ Command error: $e';
    }
    notifyListeners();
  }

  void openSelectPatternDialog({bool select = true}) {
    patternSelectMode = select;
    _openDialogWithText(ActiveDialog.selectPattern, '*.*');
  }

  void openGotoPathDialog() {
    _openDialogWithText(ActiveDialog.gotoPath, activeTab.summary.currentPath);
  }

  void closeDialog() {
    activeDialog = ActiveDialog.none;
    notifyListeners();
  }

  // --- Drag & Drop (Inter-Pane, Folder Row, Parent '..', Tab, Breadcrumb & External AppKit) ---

  bool isPathBeingDragged(String fullPath) =>
      activeDragSourcePaths.contains(fullPath);

  bool isZoneDropHovered(String zoneId) {
    final h = activeDropHover;
    return h != null && h.zoneId == zoneId && h.mode != DragOpMode.noop;
  }

  ActiveDropHoverState? dropHoverForPane(PaneSide side) {
    final h = activeDropHover;
    if (h == null || h.side != side || h.mode == DragOpMode.noop) {
      return null;
    }
    return h;
  }

  void registerDropZone(RegisteredDropZone zone) {
    _dropZones[zone.id] = zone;
  }

  void unregisterDropZone(String id, RegisteredDropZone zone) {
    if (identical(_dropZones[id], zone)) {
      _dropZones.remove(id);
    }
  }

  List<String> resolveDragPathsForRow(PaneSide side, int rowIndex) {
    final tab = tabFor(side);
    final entry = getRow(tab, rowIndex);
    if (entry == null || entry.isParent) return const [];
    if (entry.selected) {
      final selected = _bridge.getSelectedPaths(tab.rustPaneId);
      if (selected.isNotEmpty) return selected;
    }
    return [entry.fullPath];
  }

  Future<bool> beginRowDrag({
    required PaneSide side,
    required int rowIndex,
    required Offset globalPosition,
  }) async {
    if (activeDialog != ActiveDialog.none) return false;
    if (isInlineRenaming) {
      commitInlineRename();
    }
    closeContextMenu();
    clearTypeAhead();

    final paths = resolveDragPathsForRow(side, rowIndex);
    if (paths.isEmpty) return false;

    setCursor(side, rowIndex, ensureVisible: false, updateAnchor: false);
    activeDragSourceSide = side;
    activeDragSourcePaths
      ..clear()
      ..addAll(paths);
    notifyListeners();

    final startedNative = await NativeMacosBridge.startFileDrag(
      paths,
      origin: globalPosition,
    );
    if (!startedNative) {
      isFallbackFlutterDragActive = true;
      fallbackDragPointerPosition = globalPosition;
      updateFallbackDragHover(globalPosition);
    }
    return startedNative;
  }

  void updateFallbackDragHover(
    Offset globalPosition, {
    bool? isOptionOverride,
    bool? isCommandOverride,
  }) {
    if (activeDragSourcePaths.isEmpty) return;
    fallbackDragPointerPosition = globalPosition;
    final isOpt = isOptionOverride ?? HardwareKeyboard.instance.isAltPressed;
    final isCmd = isCommandOverride ?? HardwareKeyboard.instance.isMetaPressed;
    _updateHoverEvaluation(
      globalPosition: globalPosition,
      paths: activeDragSourcePaths.toList(growable: false),
      isOptionPressed: isOpt,
      isCommandPressed: isCmd,
      allSourcesWritable: _areAllSourceParentsWritable(activeDragSourcePaths),
    );
  }

  bool finishFallbackDragDrop(
    Offset globalPosition, {
    bool? isOptionOverride,
    bool? isCommandOverride,
  }) {
    final paths = activeDragSourcePaths.toList(growable: false);
    final isOpt = isOptionOverride ?? HardwareKeyboard.instance.isAltPressed;
    final isCmd = isCommandOverride ?? HardwareKeyboard.instance.isMetaPressed;
    final writable = _areAllSourceParentsWritable(paths);

    activeDragSourcePaths.clear();
    activeDragSourceSide = null;
    isFallbackFlutterDragActive = false;
    fallbackDragPointerPosition = null;

    if (paths.isEmpty) {
      activeDropHover = null;
      notifyListeners();
      return false;
    }

    return executeDropAt(
      globalPosition: globalPosition,
      paths: paths,
      isOptionPressed: isOpt,
      isCommandPressed: isCmd,
      allSourcesWritable: writable,
    );
  }

  void cancelDrag() {
    if (activeDragSourcePaths.isEmpty &&
        activeDropHover == null &&
        !isFallbackFlutterDragActive) {
      return;
    }
    activeDragSourcePaths.clear();
    activeDragSourceSide = null;
    activeDropHover = null;
    isFallbackFlutterDragActive = false;
    fallbackDragPointerPosition = null;
    notifyListeners();
  }

  @override
  String handleNativeDragUpdated(NativeDragHoverEvent event) {
    final eval = _updateHoverEvaluation(
      globalPosition: event.position,
      paths: event.paths,
      isOptionPressed: event.isOptionPressed,
      isCommandPressed: event.isCommandPressed,
      allSourcesWritable: event.allSourcesWritable,
    );
    if (eval == null || !eval.isValid) {
      return 'none';
    }
    return eval.mode == DragOpMode.copy ? 'copy' : 'move';
  }

  @override
  void handleNativeDragExited() {
    if (activeDropHover != null) {
      activeDropHover = null;
      notifyListeners();
    }
  }

  @override
  void handleNativePerformDrop(NativeDragHoverEvent event) {
    executeDropAt(
      globalPosition: event.position,
      paths: event.paths,
      isOptionPressed: event.isOptionPressed,
      isCommandPressed: event.isCommandPressed,
      allSourcesWritable: event.allSourcesWritable,
    );
  }

  @override
  void handleNativeDragSessionEnded(NativeDragSessionEndEvent event) {
    final hadSource = activeDragSourcePaths.isNotEmpty;
    activeDragSourcePaths.clear();
    activeDragSourceSide = null;
    activeDropHover = null;
    isFallbackFlutterDragActive = false;
    fallbackDragPointerPosition = null;

    if (!event.droppedInsideApp && event.operation != 'none' && event.paths.isNotEmpty) {
      final count = event.paths.length;
      final label = count == 1
          ? '"${event.paths.first.split('/').last}"'
          : '$count items';
      if (event.operation == 'delete') {
        statusBanner = '🗑 Moved $label to macOS Trash';
      } else if (event.operation == 'move') {
        statusBanner = '📤 Moved $label to external application';
      } else {
        statusBanner = '📤 Dragged $label to external application';
      }
      reloadBothPanes();
      return;
    }

    if (hadSource) {
      reloadBothPanes();
    } else {
      notifyListeners();
    }
  }

  bool executeDropAt({
    required Offset globalPosition,
    required List<String> paths,
    required bool isOptionPressed,
    required bool isCommandPressed,
    bool allSourcesWritable = true,
  }) {
    final eval = evaluateDropAt(
      globalPosition: globalPosition,
      paths: paths,
      isOptionPressed: isOptionPressed,
      isCommandPressed: isCommandPressed,
      allSourcesWritable: allSourcesWritable,
    );

    activeDropHover = null;

    if (eval == null || !eval.isValid) {
      if (eval?.mode == DragOpMode.invalid && eval?.invalidReason != null) {
        statusBanner = '⚠ ${eval!.invalidReason}';
      }
      notifyListeners();
      return false;
    }

    final destDir = eval.targetDirPath;
    final isMove = eval.mode == DragOpMode.move;
    final check = _bridge.checkConflicts(paths, destDir, isMove: isMove);
    if (check.hasConflicts) {
      activeSide = eval.side;
      _promptOverwriteConflict(
        opKind: isMove ? 'move' : 'copy',
        sources: paths,
        destDir: destDir,
        check: check,
        useQueue: false,
      );
      return false;
    }

    final res = isMove
        ? _bridge.moveItems(paths, destDir)
        : _bridge.copyItems(paths, destDir);

    if (res.ok && isMove) {
      for (final p in paths) {
        cutPaths.remove(p);
      }
    }

    activeSide = eval.side;
    reloadBothPanes();

    if (res.ok) {
      final itemDesc = paths.length == 1
          ? '"${eval.primaryItemName}"'
          : '${paths.length} items';
      statusBanner =
          '${isMove ? "📦 Moved" : "📥 Copied"} $itemDesc → $destDir';
    } else {
      statusBanner = res.message;
    }
    notifyListeners();
    return res.ok;
  }

  ActiveDropHoverState? _updateHoverEvaluation({
    required Offset globalPosition,
    required List<String> paths,
    required bool isOptionPressed,
    required bool isCommandPressed,
    required bool allSourcesWritable,
  }) {
    _maybeAutoScrollOnDragHover(globalPosition);
    final next = evaluateDropAt(
      globalPosition: globalPosition,
      paths: paths,
      isOptionPressed: isOptionPressed,
      isCommandPressed: isCommandPressed,
      allSourcesWritable: allSourcesWritable,
    );
    final prev = activeDropHover;
    final changed = prev?.zoneId != next?.zoneId ||
        prev?.mode != next?.mode ||
        prev?.itemCount != next?.itemCount ||
        prev?.targetDirPath != next?.targetDirPath ||
        isFallbackFlutterDragActive;
    activeDropHover = next;
    if (changed) {
      notifyListeners();
    }
    return next;
  }

  ActiveDropHoverState? evaluateDropAt({
    required Offset globalPosition,
    required List<String> paths,
    required bool isOptionPressed,
    required bool isCommandPressed,
    bool allSourcesWritable = true,
  }) {
    if (activeDialog != ActiveDialog.none || paths.isEmpty) {
      return null;
    }

    final zone = _findBestDropZoneAt(globalPosition);
    if (zone == null) return null;

    final firstSegs = paths.first.split('/').where((s) => s.isNotEmpty).toList();
    final primaryName = firstSegs.isEmpty ? paths.first : firstSegs.last;

    if (zone.isReadOnlyArchive ||
        zone.targetDirPath.contains('/ferropane_vfs/')) {
      return ActiveDropHoverState(
        zoneId: zone.id,
        side: zone.side,
        kind: zone.kind,
        targetDirPath: zone.targetDirPath,
        targetLabel: zone.label,
        mode: DragOpMode.invalid,
        itemCount: paths.length,
        primaryItemName: primaryName,
        invalidReason: 'Archive is read-only — exit archive to drop files',
        pointerPosition: globalPosition,
      );
    }

    final canonDest = _canonicalizePathSafe(zone.targetDirPath);

    for (final rawSrc in paths) {
      final canonSrc = _canonicalizePathSafe(rawSrc);
      final isRealDir = FileSystemEntity.typeSync(rawSrc, followLinks: false) ==
          FileSystemEntityType.directory;
      if (isRealDir &&
          (canonDest == canonSrc || canonDest.startsWith('$canonSrc/'))) {
        final folderName = rawSrc.split('/').where((s) => s.isNotEmpty).lastOrNull ?? rawSrc;
        return ActiveDropHoverState(
          zoneId: zone.id,
          side: zone.side,
          kind: zone.kind,
          targetDirPath: zone.targetDirPath,
          targetLabel: zone.label,
          mode: DragOpMode.invalid,
          itemCount: paths.length,
          primaryItemName: primaryName,
          invalidReason: 'Cannot drop folder "$folderName" into itself',
          pointerPosition: globalPosition,
        );
      }
    }

    final allSameParent = paths.every((rawSrc) {
      final srcParent = _canonicalizePathSafe(File(rawSrc).parent.path);
      return srcParent == canonDest;
    });

    if (allSameParent) {
      if (isOptionPressed) {
        return ActiveDropHoverState(
          zoneId: zone.id,
          side: zone.side,
          kind: zone.kind,
          targetDirPath: zone.targetDirPath,
          targetLabel: zone.label,
          mode: DragOpMode.copy,
          itemCount: paths.length,
          primaryItemName: primaryName,
          pointerPosition: globalPosition,
        );
      }
      return ActiveDropHoverState(
        zoneId: zone.id,
        side: zone.side,
        kind: zone.kind,
        targetDirPath: zone.targetDirPath,
        targetLabel: zone.label,
        mode: DragOpMode.noop,
        itemCount: paths.length,
        primaryItemName: primaryName,
        pointerPosition: globalPosition,
      );
    }

    final anyFromVfs = paths.any((p) => p.contains('/ferropane_vfs/'));
    final DragOpMode resolvedMode;
    if (anyFromVfs || isOptionPressed || !allSourcesWritable) {
      resolvedMode = DragOpMode.copy;
    } else if (isCommandPressed) {
      resolvedMode = DragOpMode.move;
    } else {
      final destVol = _volumeRootKey(canonDest);
      final sameVol = paths.every(
        (p) => _volumeRootKey(_canonicalizePathSafe(p)) == destVol,
      );
      resolvedMode = sameVol ? DragOpMode.move : DragOpMode.copy;
    }

    return ActiveDropHoverState(
      zoneId: zone.id,
      side: zone.side,
      kind: zone.kind,
      targetDirPath: zone.targetDirPath,
      targetLabel: zone.label,
      mode: resolvedMode,
      itemCount: paths.length,
      primaryItemName: primaryName,
      pointerPosition: globalPosition,
    );
  }

  RegisteredDropZone? _findBestDropZoneAt(Offset globalPoint) {
    RegisteredDropZone? best;
    double bestArea = double.infinity;

    for (final zone in _dropZones.values) {
      Rect? rect = zone.boundsResolver();
      if (rect == null || rect.isEmpty) continue;
      if (zone.scrollViewportResolver != null) {
        final vp = zone.scrollViewportResolver!();
        if (vp != null) {
          rect = rect.intersect(vp);
          if (rect.isEmpty || rect.width <= 2 || rect.height <= 2) {
            continue;
          }
        }
      }
      if (!rect.contains(globalPoint)) continue;

      final area = rect.width * rect.height;
      if (best == null ||
          zone.specificity > best.specificity ||
          (zone.specificity == best.specificity && area < bestArea)) {
        best = zone;
        bestArea = area;
      }
    }
    return best;
  }

  void _maybeAutoScrollOnDragHover(Offset globalPoint) {
    final now = DateTime.now();
    if (_lastDragAutoScrollTime != null &&
        now.difference(_lastDragAutoScrollTime!).inMilliseconds < 40) {
      return;
    }

    for (final side in PaneSide.values) {
      final paneZone = _dropZones['pane:${side.name}'];
      final rect = paneZone?.boundsResolver();
      if (rect == null || !rect.contains(globalPoint)) continue;

      final tab = tabFor(side);
      if (!tab.scrollController.hasClients) return;
      final pos = tab.scrollController.position;
      if (pos.maxScrollExtent <= 0) return;

      final listTop = rect.top + 102.0;
      final listBottom = rect.bottom - 26.0;
      const edgeBand = 28.0;
      const step = 18.0;

      if (globalPoint.dy >= listTop && globalPoint.dy < listTop + edgeBand) {
        final next = (pos.pixels - step).clamp(0.0, pos.maxScrollExtent);
        if (next != pos.pixels) {
          _lastDragAutoScrollTime = now;
          tab.scrollController.jumpTo(next);
        }
      } else if (globalPoint.dy <= listBottom &&
          globalPoint.dy > listBottom - edgeBand) {
        final next = (pos.pixels + step).clamp(0.0, pos.maxScrollExtent);
        if (next != pos.pixels) {
          _lastDragAutoScrollTime = now;
          tab.scrollController.jumpTo(next);
        }
      }
      return;
    }
  }

  bool _areAllSourceParentsWritable(Iterable<String> paths) {
    for (final p in paths) {
      if (p.contains('/ferropane_vfs/')) return false;
    }
    return true;
  }

  String _canonicalizePathSafe(String rawPath) {
    if (rawPath.isEmpty) return '/';
    var clean = rawPath;
    while (clean.length > 1 && clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    try {
      final type = FileSystemEntity.typeSync(clean, followLinks: false);
      if (type == FileSystemEntityType.directory) {
        return Directory(clean).resolveSymbolicLinksSync();
      }
      if (type != FileSystemEntityType.notFound) {
        final f = File(clean);
        final resolvedParent = f.parent.resolveSymbolicLinksSync();
        final name = clean.split('/').last;
        return resolvedParent == '/' ? '/$name' : '$resolvedParent/$name';
      }
    } catch (_) {}
    return clean;
  }

  String _volumeRootKey(String canonicalPath) {
    if (canonicalPath.startsWith('/Volumes/')) {
      final segs = canonicalPath
          .split('/')
          .where((s) => s.isNotEmpty)
          .toList(growable: false);
      if (segs.length >= 2) {
        return '/Volumes/${segs[1]}';
      }
    }
    return '/';
  }

  @override
  void dispose() {
    _typeAheadClearTimer?.cancel();
    _transferPollTimer?.cancel();
    _remotePollTimer?.cancel();
    _appLifecycleListener?.dispose();
    NativeMacosBridge.unbindDragDropDelegate(this);
    dialogTextController.dispose();
    dialogInputFocusNode.dispose();
    listerSearchController.dispose();
    listerSearchFocusNode.dispose();
    compareMaskController.dispose();
    attrsOctalController.dispose();
    attrsMtimeController.dispose();
    checksumExpectedController.dispose();
    diffScrollController.dispose();
    commandLineController.dispose();
    commandLineFocusNode.dispose();
    searchNameController.dispose();
    searchContentController.dispose();
    searchNameFocusNode.dispose();
    inlineRenameController.dispose();
    inlineRenameFocusNode.dispose();
    for (final t in leftTabs) {
      t.dispose(_bridge);
    }
    for (final t in rightTabs) {
      t.dispose(_bridge);
    }
    super.dispose();
  }

  // ===========================================================================
  // Remote VFS Connection Manager, Async Non-Blocking Loader, & F4 Auto-Upload
  // ===========================================================================

  Future<void> _hydrateVfsSecretAsync(String profileId) async {
    final secret = await NativeMacosBridge.loadVfsSecret(profileId);
    if (secret.isNotEmpty) {
      _bridge.vfsSetSecret(profileId, secret);
    }
  }

  void openRemoteConnectionsModal({PaneSide? side}) {
    closeContextMenu();
    remoteModalTargetSide = side ?? activeSide;
    discoveredSshHosts = _bridge.vfsDiscoverSshHosts();
    discoveredCloudDrives = NativeMacosBridge.discoverCloudStorageDrives();
    activeDialog = ActiveDialog.remoteConnections;
    notifyListeners();
  }

  Future<void> saveVfsProfile(
    VfsProfileModel profile, {
    String? secret,
  }) async {
    final idx = vfsProfiles.indexWhere((p) => p.id == profile.id);
    if (idx >= 0) {
      vfsProfiles[idx] = profile;
    } else {
      vfsProfiles.add(profile);
    }
    _bridge.vfsUpsertProfile(profile);
    if (secret != null) {
      await NativeMacosBridge.saveVfsSecret(profile.id, secret);
      _bridge.vfsSetSecret(profile.id, secret);
    }
    persistSession();
    statusBanner =
        '☁ Saved ${remoteProtocolBadge(profile.protocol)} profile "${profile.name}" (credentials in macOS Keychain)';
    notifyListeners();
  }

  Future<void> deleteVfsProfile(String profileId) async {
    final idx = vfsProfiles.indexWhere((p) => p.id == profileId);
    final removedName = idx >= 0 ? vfsProfiles[idx].name : profileId;
    if (idx >= 0) {
      vfsProfiles.removeAt(idx);
    }
    _bridge.vfsRemoveProfile(profileId);
    await NativeMacosBridge.deleteVfsSecret(profileId);
    persistSession();
    statusBanner = 'Removed remote connection "$removedName"';
    notifyListeners();
  }

  Future<void> connectVfsProfile(
    VfsProfileModel profile, {
    PaneSide? side,
    bool inNewTab = false,
  }) async {
    final targetSide = side ?? remoteModalTargetSide;
    var activeProfile = profile;
    _bridge.vfsUpsertProfile(activeProfile);
    final secret = await NativeMacosBridge.loadVfsSecret(activeProfile.id);
    if (secret.isNotEmpty) {
      _bridge.vfsSetSecret(activeProfile.id, secret);
    }

    // For SMB shares on macOS, auto-mount via NetFS.framework if a share name is provided
    if (activeProfile.protocol == 'smb' &&
        (activeProfile.endpoint.isEmpty ||
            !Directory(activeProfile.endpoint).existsSync())) {
      final shareSeg = activeProfile.initialPath
          .split('/')
          .where((s) => s.isNotEmpty)
          .firstOrNull;
      if (shareSeg != null && shareSeg.isNotEmpty) {
        statusBanner =
            '☁ Mounting SMB share //${activeProfile.host}/$shareSeg via macOS NetFS...';
        notifyListeners();
        final mounted = await NativeMacosBridge.mountSmbShare(
          host: activeProfile.host,
          port: activeProfile.port,
          share: shareSeg,
          username: activeProfile.username,
          password: secret,
        );
        if (mounted != null && mounted.isNotEmpty) {
          activeProfile = activeProfile.copyWith(endpoint: mounted);
          final idx = vfsProfiles.indexWhere((p) => p.id == activeProfile.id);
          if (idx >= 0) vfsProfiles[idx] = activeProfile;
          _bridge.vfsUpsertProfile(activeProfile);
        }
      }
    }

    activeDialog = ActiveDialog.none;
    activeSide = targetSide;
    if (inNewTab) {
      addNewTab(side: targetSide, path: activeProfile.rootUri);
    } else {
      navigateToPath(activeProfile.rootUri, side: targetSide);
    }
  }

  Future<void> connectSshConfigHost(
    SshHostModel sshHost, {
    PaneSide? side,
  }) async {
    final cleanId =
        'ssh_${sshHost.alias.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}';
    final existingIdx = vfsProfiles.indexWhere((p) => p.id == cleanId);
    final profile = existingIdx >= 0
        ? vfsProfiles[existingIdx]
        : VfsProfileModel(
            id: cleanId,
            name: sshHost.alias,
            protocol: 'sftp',
            host: sshHost.hostname.isNotEmpty
                ? sshHost.hostname
                : sshHost.alias,
            port: sshHost.port == 22 ? 0 : sshHost.port,
            username: sshHost.user,
            initialPath: '/',
            sshKeyPath: sshHost.identityFile,
          );
    if (existingIdx < 0) {
      vfsProfiles.add(profile);
      _bridge.vfsUpsertProfile(profile);
      persistSession();
    }
    await connectVfsProfile(profile, side: side);
  }

  void _startAsyncRemoteNavigation(
    PaneTabController tab,
    String uri, {
    String? selectChildName,
  }) {
    final pid = remoteVfsProfileId(uri);
    if (pid != null) {
      final profile = vfsProfiles.where((p) => p.id == pid).firstOrNull;
      if (profile != null) {
        _bridge.vfsUpsertProfile(profile);
      }
    }
    final reqId = _bridge.vfsListAsyncStart(tab.rustPaneId, uri);
    tab.activeRemoteLoadReqId = reqId;
    tab.loadingRemoteUri = uri;
    tab.pendingSelectChildName = selectChildName;
    statusBanner = '☁ Loading $uri...';
    _ensureRemoteLoadPolling();
    notifyListeners();
  }

  void _ensureRemoteLoadPolling() {
    if (_remotePollTimer != null) return;
    _remotePollTimer = Timer.periodic(const Duration(milliseconds: 30), (
      timer,
    ) {
      bool anyStillRunning = false;
      for (final tab in [...leftTabs, ...rightTabs]) {
        if (!tab.isLoadingRemote) continue;
        final poll = _bridge.vfsListAsyncPoll(
          tab.rustPaneId,
          tab.activeRemoteLoadReqId,
        );
        if (poll.status == 'running') {
          anyStillRunning = true;
          continue;
        }
        final selectChild = tab.pendingSelectChildName;
        tab.activeRemoteLoadReqId = 0;
        tab.loadingRemoteUri = null;
        tab.pendingSelectChildName = null;

        if (poll.status == 'completed') {
          _refreshTab(tab, clampCursor: false);
          tab.cursorIndex = 0;
          tab.selectionAnchorIndex = 0;
          tab.hasExplicitClickAnchor = false;
          tab.activeShiftRangeRows.clear();
          if (selectChild != null && selectChild.isNotEmpty) {
            for (int i = 0; i < tab.summary.totalRows; i++) {
              final row = getRow(tab, i);
              if (row != null && row.name == selectChild) {
                tab.cursorIndex = i;
                break;
              }
            }
          }
          filterBarVisible = false;
          persistSession();
          statusBanner =
              '☁ Connected: ${tab.summary.currentPath} (${poll.count} item(s))';
          _refreshQuickViewPreview();
        } else if (poll.status == 'failed') {
          statusBanner =
              '⚠ Remote VFS error: ${poll.error ?? "Failed to load ${poll.uri}"}';
        } else if (poll.status == 'cancelled') {
          statusBanner = 'Cancelled loading ${poll.uri}';
        }
        notifyListeners();
      }

      if (!anyStillRunning) {
        timer.cancel();
        _remotePollTimer = null;
      }
    });
  }

  void cancelRemoteLoad({PaneSide? side}) {
    final tab = tabFor(side ?? activeSide);
    if (!tab.isLoadingRemote) return;
    _bridge.vfsListAsyncCancel(tab.rustPaneId);
    tab.activeRemoteLoadReqId = 0;
    tab.loadingRemoteUri = null;
    tab.pendingSelectChildName = null;
    statusBanner = 'Cancelled remote connection';
    notifyListeners();
  }

  void disconnectRemotePane({PaneSide? side}) {
    final targetSide = side ?? activeSide;
    final tab = tabFor(targetSide);
    if (tab.isLoadingRemote) {
      _bridge.vfsListAsyncCancel(tab.rustPaneId);
      tab.activeRemoteLoadReqId = 0;
      tab.loadingRemoteUri = null;
      tab.pendingSelectChildName = null;
    }
    final fallback = Directory(tab.lastLocalPath).existsSync()
        ? tab.lastLocalPath
        : (Platform.environment['HOME'] ?? '/');
    navigateToPath(fallback, side: targetSide);
    statusBanner = '⏏ Disconnected remote VFS → $fallback';
    notifyListeners();
  }

  Future<void> _openOrEditRemoteFile(
    DirEntryModel entry, {
    required bool forEdit,
    bool forcePicker = false,
  }) async {
    if (forcePicker) {
      await openOpenWithPalette(target: entry, forEdit: forEdit);
      return;
    }
    final extKey = entry.ext.toLowerCase();
    if (forEdit) {
      final rememberedEditApp = defaultEditAppsByExt[extKey];
      if (rememberedEditApp != null &&
          rememberedEditApp.isNotEmpty &&
          Directory(rememberedEditApp).existsSync()) {
        final appName = rememberedEditApp
            .split('/')
            .last
            .replaceAll('.app', '');
        await _launchRemoteFileWithSpecificApp(
          entry,
          rememberedEditApp,
          appName,
          trackForAutoUpload: true,
        );
        return;
      }
      if (defaultGlobalEditor.isNotEmpty &&
          Directory(defaultGlobalEditor).existsSync()) {
        final appName = defaultGlobalEditor
            .split('/')
            .last
            .replaceAll('.app', '');
        await _launchRemoteFileWithSpecificApp(
          entry,
          defaultGlobalEditor,
          appName,
          trackForAutoUpload: true,
        );
        return;
      }
      await openOpenWithPalette(target: entry, forEdit: true);
      return;
    }

    // Open (Enter): check defaultOpenAppsByExt, otherwise stage & open with system default or Lister
    final rememberedOpenApp = defaultOpenAppsByExt[extKey];
    if (rememberedOpenApp != null &&
        rememberedOpenApp.isNotEmpty &&
        Directory(rememberedOpenApp).existsSync()) {
      final appName = rememberedOpenApp.split('/').last.replaceAll('.app', '');
      await _launchRemoteFileWithSpecificApp(
        entry,
        rememberedOpenApp,
        appName,
        trackForAutoUpload: false,
      );
      return;
    }
    final dl = _bridge.vfsDownloadTemp(entry.fullPath, purpose: 'open');
    if (!dl.ok) {
      statusBanner = '⚠ Remote download failed: ${dl.message}';
      notifyListeners();
      return;
    }
    final opened = await NativeMacosBridge.openFile(dl.localPath);
    if (!opened) {
      openLister(explicitPath: dl.localPath);
    } else {
      statusBanner = '☁ Opened cached remote file ${entry.name}';
      notifyListeners();
    }
  }

  Future<void> _launchRemoteFileWithSpecificApp(
    DirEntryModel entry,
    String appPath,
    String appName, {
    required bool trackForAutoUpload,
  }) async {
    final dl = _bridge.vfsDownloadTemp(
      entry.fullPath,
      purpose: trackForAutoUpload ? 'edit' : 'open',
    );
    if (!dl.ok) {
      statusBanner = '⚠ Remote download failed: ${dl.message}';
      notifyListeners();
      return;
    }
    if (trackForAutoUpload) {
      registerRemoteEditWatcher(
        remoteUri: entry.fullPath,
        localTempPath: dl.localPath,
        fileName: entry.name,
      );
      statusBanner =
          '☁ Editing remote ${entry.name} in $appName — changes auto-upload when saved';
    } else {
      statusBanner = '☁ Opened remote ${entry.name} in $appName';
    }
    notifyListeners();
    await NativeMacosBridge.openFileWithApp(dl.localPath, appPath);
  }

  void registerRemoteEditWatcher({
    required String remoteUri,
    required String localTempPath,
    required String fileName,
  }) {
    try {
      final stat = File(localTempPath).statSync();
      activeRemoteEdits[remoteUri] = RemoteEditSessionModel(
        remoteUri: remoteUri,
        localTempPath: localTempPath,
        fileName: fileName,
        baselineModifiedMs: stat.modified.millisecondsSinceEpoch,
        baselineSize: stat.size,
      );
    } catch (_) {}
  }

  bool get hasActiveRemoteEditSessions => activeRemoteEdits.isNotEmpty;

  /// Checks all `F4`-staged remote files for local modifications and re-uploads
  /// any saved changes back to the remote server automatically.
  int syncModifiedRemoteEdits({bool forceAll = false}) {
    if (activeRemoteEdits.isEmpty) return 0;
    int uploaded = 0;
    final entries = activeRemoteEdits.entries.toList(growable: false);
    for (final kv in entries) {
      final session = kv.value;
      final f = File(session.localTempPath);
      if (!f.existsSync()) continue;
      final stat = f.statSync();
      final modMs = stat.modified.millisecondsSinceEpoch;
      final changed =
          forceAll ||
          modMs > session.baselineModifiedMs ||
          stat.size != session.baselineSize;
      if (!changed) continue;

      final res = _bridge.vfsUploadFile(
        session.localTempPath,
        session.remoteUri,
      );
      if (res.ok) {
        uploaded++;
        activeRemoteEdits[kv.key] = session.copyWith(
          baselineModifiedMs: modMs,
          baselineSize: stat.size,
        );
        statusBanner =
            '☁ Auto-uploaded saved ${session.fileName} → ${session.remoteUri}';
      } else {
        statusBanner =
            '⚠ Failed to upload ${session.fileName}: ${res.message}';
      }
    }
    if (uploaded > 0) {
      reloadBothPanes();
    } else {
      notifyListeners();
    }
    return uploaded;
  }

  // ===========================================================================
  // User-Customizable Quick Toolbar (Option 1 Clustered Bar)
  // ===========================================================================

  List<QuickCommandDef> get activeQuickCommands {
    final out = <QuickCommandDef>[];
    for (final id in quickToolbarIds) {
      final def = QuickCommandsCatalog.byId[id];
      if (def != null) out.add(def);
    }
    return out;
  }

  bool isQuickToolbarItemEnabled(String id) => quickToolbarIds.contains(id);

  void openCustomizeToolbarModal() {
    closeContextMenu();
    activeDialog = ActiveDialog.customizeToolbar;
    notifyListeners();
  }

  void toggleQuickToolbarItem(String id) {
    if (!QuickCommandsCatalog.byId.containsKey(id)) return;
    if (quickToolbarIds.contains(id)) {
      if (quickToolbarIds.length <= 1) {
        statusBanner = 'Keep at least 1 command in the Quick Toolbar';
        notifyListeners();
        return;
      }
      quickToolbarIds.remove(id);
      statusBanner =
          'Removed "${QuickCommandsCatalog.byId[id]!.label}" from Quick Toolbar';
    } else {
      final newDef = QuickCommandsCatalog.byId[id]!;
      // Insert adjacent to existing items in the same semantic cluster if present
      int insertAt = quickToolbarIds.length;
      for (int i = quickToolbarIds.length - 1; i >= 0; i--) {
        final existing = QuickCommandsCatalog.byId[quickToolbarIds[i]];
        if (existing != null && existing.group == newDef.group) {
          insertAt = i + 1;
          break;
        }
      }
      quickToolbarIds.insert(insertAt, id);
      statusBanner = 'Added "${newDef.label}" to Quick Toolbar';
    }
    persistSession();
    notifyListeners();
  }

  void moveQuickToolbarItem(String id, int delta) {
    final idx = quickToolbarIds.indexOf(id);
    if (idx < 0) return;
    final nextIdx = (idx + delta).clamp(0, quickToolbarIds.length - 1);
    if (nextIdx == idx) return;
    final removed = quickToolbarIds.removeAt(idx);
    quickToolbarIds.insert(nextIdx, removed);
    persistSession();
    notifyListeners();
  }

  void applyQuickToolbarPreset(List<String> presetIds, {String label = ''}) {
    final clean = QuickCommandsCatalog.sanitizeIds(presetIds);
    quickToolbarIds
      ..clear()
      ..addAll(clean);
    persistSession();
    if (label.isNotEmpty) {
      statusBanner = 'Applied Quick Toolbar preset: $label (${clean.length} items)';
    }
    notifyListeners();
  }
}
