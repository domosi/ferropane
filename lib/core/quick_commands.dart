import 'dart:io';
import 'package:flutter/cupertino.dart';
import '../state/commander_controller.dart';

enum QuickClusterGroup {
  navigate('Navigate'),
  findSelect('Find & Select'),
  compare('Compare & Sync'),
  tools('Files, Archive & Tools'),
  view('View & Panels');

  final String title;
  const QuickClusterGroup(this.title);
}

enum SplitMenuKind {
  none,
  remote,
  select,
  archive,
  tools,
}

class QuickCommandDef {
  final String id;
  final QuickClusterGroup group;
  final String label;
  final String description;
  final String shortcut;
  final IconData icon;
  final SplitMenuKind splitMenu;
  final bool Function(CommanderController ctrl)? isActive;
  final void Function(CommanderController ctrl) onTrigger;

  const QuickCommandDef({
    required this.id,
    required this.group,
    required this.label,
    required this.description,
    this.shortcut = '',
    required this.icon,
    this.splitMenu = SplitMenuKind.none,
    this.isActive,
    required this.onTrigger,
  });
}

/// Default Option 1 grouped quick toolbar items.
const List<String> kDefaultQuickToolbarIds = <String>[
  // Cluster 1: Navigate
  'home',
  'favorites',
  'remote',
  // Cluster 2: Find & Select
  'search',
  'filter',
  'select_menu',
  // Cluster 3: Compare & Sync
  'sync_pane',
  'compare',
  'diff',
  // Cluster 4: Files, Archive & Tools
  'pack',
  'tools_menu',
  'apps',
  // Cluster 5: View & Panels
  'dotfiles',
  'quickview',
];

const List<String> kCompactQuickToolbarIds = <String>[
  'home',
  'favorites',
  'remote',
  'search',
  'compare',
  'tools_menu',
  'dotfiles',
  'quickview',
];

const List<String> kPowerTcQuickToolbarIds = <String>[
  'home',
  'favorites',
  'remote',
  'search',
  'filter',
  'select_menu',
  'sync_pane',
  'compare',
  'diff',
  'new_file',
  'pack',
  'unpack',
  'attributes',
  'checksums',
  'terminal',
  'apps',
  'dotfiles',
  'quickview',
  'branch_view',
];

class QuickCommandsCatalog {
  static final List<QuickCommandDef> all = <QuickCommandDef>[
    // --- Navigate ---
    QuickCommandDef(
      id: 'home',
      group: QuickClusterGroup.navigate,
      label: 'Home',
      description: 'Jump active pane to your macOS Home directory (~)',
      icon: CupertinoIcons.house_fill,
      onTrigger: (ctrl) =>
          ctrl.navigateToPath(Platform.environment['HOME'] ?? '/Users'),
    ),
    QuickCommandDef(
      id: 'favorites',
      group: QuickClusterGroup.navigate,
      label: 'Favorites',
      description: 'Directory Hotlist, Workspace L+R Pairs & Cloud Drives',
      shortcut: '⌘B',
      icon: CupertinoIcons.star_fill,
      isActive: (ctrl) => ctrl.activeDialog == ActiveDialog.favoritesHotlist,
      onTrigger: (ctrl) => ctrl.openFavoritesHotlist(),
    ),
    QuickCommandDef(
      id: 'remote',
      group: QuickClusterGroup.navigate,
      label: 'Remote',
      description: 'Remote VFS Connections (SFTP / FTP / SMB / S3 / WebDAV)',
      shortcut: '⌘K',
      icon: CupertinoIcons.cloud_fill,
      splitMenu: SplitMenuKind.remote,
      isActive: (ctrl) =>
          ctrl.activeDialog == ActiveDialog.remoteConnections ||
          ctrl.activeTab.isRemoteVfs,
      onTrigger: (ctrl) => ctrl.openRemoteConnectionsModal(),
    ),
    QuickCommandDef(
      id: 'goto_path',
      group: QuickClusterGroup.navigate,
      label: 'Go To',
      description: 'Prompt to jump directly to a path or VFS URI',
      shortcut: '⌘G',
      icon: CupertinoIcons.arrow_right_circle_fill,
      isActive: (ctrl) => ctrl.activeDialog == ActiveDialog.gotoPath,
      onTrigger: (ctrl) => ctrl.openGotoPathDialog(),
    ),
    QuickCommandDef(
      id: 'new_tab',
      group: QuickClusterGroup.navigate,
      label: 'New Tab',
      description: 'Open a new folder tab in the active pane',
      shortcut: '⌘T',
      icon: CupertinoIcons.plus_square_on_square,
      onTrigger: (ctrl) => ctrl.addNewTab(),
    ),

    // --- Find & Select ---
    QuickCommandDef(
      id: 'search',
      group: QuickClusterGroup.findSelect,
      label: 'Search',
      description: 'Find Files & Streaming Regex Text Grep',
      shortcut: '⌘F',
      icon: CupertinoIcons.search,
      isActive: (ctrl) => ctrl.activeDialog == ActiveDialog.fileSearch,
      onTrigger: (ctrl) => ctrl.openFileSearch(),
    ),
    QuickCommandDef(
      id: 'filter',
      group: QuickClusterGroup.findSelect,
      label: 'Filter',
      description: 'Toggle inline Quick Filter bar in active pane',
      shortcut: '⇧⌘F',
      icon: CupertinoIcons.line_horizontal_3_decrease,
      isActive: (ctrl) => ctrl.filterBarVisible,
      onTrigger: (ctrl) => ctrl.toggleQuickFilterBar(),
    ),
    QuickCommandDef(
      id: 'select_menu',
      group: QuickClusterGroup.findSelect,
      label: 'Select',
      description: 'Pattern (+/−), Invert (*), Same Extension & Restore',
      shortcut: '+',
      icon: CupertinoIcons.checkmark_rectangle_fill,
      splitMenu: SplitMenuKind.select,
      isActive: (ctrl) =>
          (ctrl.activeTab.summary.selectedFiles +
              ctrl.activeTab.summary.selectedDirs) >
          0,
      onTrigger: (ctrl) => ctrl.openSelectPatternDialog(select: true),
    ),
    QuickCommandDef(
      id: 'same_ext',
      group: QuickClusterGroup.findSelect,
      label: 'Same Ext',
      description: 'Select all files matching focused extension',
      shortcut: '⌥=',
      icon: CupertinoIcons.tag_fill,
      onTrigger: (ctrl) => ctrl.selectSameExtension(select: true),
    ),
    QuickCommandDef(
      id: 'invert_sel',
      group: QuickClusterGroup.findSelect,
      label: 'Invert (*)',
      description: 'Invert current selection in active pane',
      shortcut: '*',
      icon: CupertinoIcons.arrow_2_squarepath,
      onTrigger: (ctrl) => ctrl.invertSelection(includeDirs: true),
    ),

    // --- Compare & Sync ---
    QuickCommandDef(
      id: 'sync_pane',
      group: QuickClusterGroup.compare,
      label: 'Sync',
      description: 'Navigate opposite pane to match active pane location',
      shortcut: '=',
      icon: CupertinoIcons.arrow_right_arrow_left,
      onTrigger: (ctrl) => ctrl.syncOtherPaneToActive(),
    ),
    QuickCommandDef(
      id: 'compare',
      group: QuickClusterGroup.compare,
      label: 'Compare',
      description: 'Folder Deep Compare & Asymmetric Synchronize Directories',
      shortcut: '⌘D',
      icon: CupertinoIcons.doc_on_doc_fill,
      isActive: (ctrl) => ctrl.activeDialog == ActiveDialog.deepCompare,
      onTrigger: (ctrl) => ctrl.openDeepCompare(),
    ),
    QuickCommandDef(
      id: 'diff',
      group: QuickClusterGroup.compare,
      label: 'Diff',
      description: 'Compare Two Files by Content (Line LCS / Binary Hex)',
      shortcut: '⇧⌘D',
      icon: CupertinoIcons.arrow_right_arrow_left_square_fill,
      isActive: (ctrl) => ctrl.activeDialog == ActiveDialog.contentDiff,
      onTrigger: (ctrl) => ctrl.openContentDiff(),
    ),

    // --- Files, Archive & Tools ---
    QuickCommandDef(
      id: 'new_file',
      group: QuickClusterGroup.tools,
      label: 'New File',
      description: 'Create new empty file and open in F4 editor',
      shortcut: '⇧F4',
      icon: CupertinoIcons.doc_text_fill,
      isActive: (ctrl) => ctrl.activeDialog == ActiveDialog.createFilePrompt,
      onTrigger: (ctrl) => ctrl.openCreateFileDialog(),
    ),
    QuickCommandDef(
      id: 'pack',
      group: QuickClusterGroup.tools,
      label: 'Pack',
      description: 'Pack / Unpack Archives (.zip, .7z, .tar.gz, .tar.xz)',
      shortcut: '⌥F5',
      icon: CupertinoIcons.archivebox_fill,
      splitMenu: SplitMenuKind.archive,
      isActive: (ctrl) =>
          ctrl.activeDialog == ActiveDialog.packArchive ||
          ctrl.activeDialog == ActiveDialog.unpackArchive,
      onTrigger: (ctrl) => ctrl.openPackArchiveDialog(),
    ),
    QuickCommandDef(
      id: 'unpack',
      group: QuickClusterGroup.tools,
      label: 'Unpack',
      description: 'Extract selected archive to target directory',
      shortcut: '⌥F9',
      icon: CupertinoIcons.tray_arrow_up_fill,
      isActive: (ctrl) => ctrl.activeDialog == ActiveDialog.unpackArchive,
      onTrigger: (ctrl) => ctrl.openUnpackArchiveDialog(),
    ),
    QuickCommandDef(
      id: 'tools_menu',
      group: QuickClusterGroup.tools,
      label: 'Tools',
      description: 'Permissions (chmod), Checksums, Folder Sizes, Finder & Terminal',
      icon: CupertinoIcons.wrench_fill,
      splitMenu: SplitMenuKind.tools,
      isActive: (ctrl) =>
          ctrl.activeDialog == ActiveDialog.attributesModal ||
          ctrl.activeDialog == ActiveDialog.checksumModal,
      onTrigger: (ctrl) => ctrl.openAttributesModal(),
    ),
    QuickCommandDef(
      id: 'attributes',
      group: QuickClusterGroup.tools,
      label: 'Permissions',
      description: 'Inspect & modify POSIX chmod, mtime, and macOS Quarantine',
      shortcut: '⌘I',
      icon: CupertinoIcons.lock_shield_fill,
      isActive: (ctrl) => ctrl.activeDialog == ActiveDialog.attributesModal,
      onTrigger: (ctrl) => ctrl.openAttributesModal(),
    ),
    QuickCommandDef(
      id: 'checksums',
      group: QuickClusterGroup.tools,
      label: 'Checksums',
      description: 'Compute or verify CRC32, MD5, SHA-1, and SHA-256 manifests',
      shortcut: '⇧⌘K',
      icon: CupertinoIcons.number_square_fill,
      isActive: (ctrl) => ctrl.activeDialog == ActiveDialog.checksumModal,
      onTrigger: (ctrl) => ctrl.openChecksumModal(),
    ),
    QuickCommandDef(
      id: 'calc_sizes',
      group: QuickClusterGroup.tools,
      label: 'Dir Sizes',
      description: 'Calculate disk usage sizes for all visible folders',
      shortcut: '⌃L',
      icon: CupertinoIcons.chart_pie_fill,
      onTrigger: (ctrl) => ctrl.calculateAllFolderSizes(),
    ),
    QuickCommandDef(
      id: 'apps',
      group: QuickClusterGroup.tools,
      label: 'Apps',
      description: 'Configure Default Open (Enter) & Edit (F4) Applications',
      shortcut: '⌘,',
      icon: CupertinoIcons.slider_horizontal_3,
      isActive: (ctrl) => ctrl.activeDialog == ActiveDialog.defaultApps,
      onTrigger: (ctrl) => ctrl.openDefaultAppsModal(),
    ),
    QuickCommandDef(
      id: 'finder',
      group: QuickClusterGroup.tools,
      label: 'Finder',
      description: 'Reveal focused or selected items in macOS Finder',
      icon: CupertinoIcons.folder_open,
      onTrigger: (ctrl) => ctrl.revealFocusedInFinder(),
    ),
    QuickCommandDef(
      id: 'terminal',
      group: QuickClusterGroup.tools,
      label: 'Terminal',
      description: 'Open Terminal in the active pane directory',
      icon: CupertinoIcons.chevron_right_2,
      onTrigger: (ctrl) => ctrl.openTerminalInActivePane(),
    ),
    QuickCommandDef(
      id: 'cmd_prompt',
      group: QuickClusterGroup.tools,
      label: 'Prompt',
      description: 'Focus bottom interactive shell command bar',
      shortcut: '⌃;',
      icon: CupertinoIcons.greaterthan_square_fill,
      isActive: (ctrl) => ctrl.commandLineFocusNode.hasFocus,
      onTrigger: (ctrl) => ctrl.focusCommandPrompt(),
    ),

    // --- View & Panels ---
    QuickCommandDef(
      id: 'dotfiles',
      group: QuickClusterGroup.view,
      label: 'Dotfiles',
      description: 'Show or hide hidden dotfiles (.*)',
      shortcut: '⇧⌘.',
      icon: CupertinoIcons.eye_fill,
      isActive: (ctrl) => ctrl.showHidden,
      onTrigger: (ctrl) => ctrl.toggleHiddenFiles(),
    ),
    QuickCommandDef(
      id: 'quickview',
      group: QuickClusterGroup.view,
      label: 'QuickView',
      description: 'Toggle embedded Quick View preview panel in opposite pane',
      shortcut: '⌃Q',
      icon: CupertinoIcons.sidebar_right,
      isActive: (ctrl) => ctrl.quickViewEnabled,
      onTrigger: (ctrl) => ctrl.toggleQuickView(),
    ),
    QuickCommandDef(
      id: 'branch_view',
      group: QuickClusterGroup.view,
      label: 'Branch View',
      description: 'Flatten all subdirectory files into one sortable list',
      shortcut: '⌃B',
      icon: CupertinoIcons.arrow_branch,
      isActive: (ctrl) => ctrl.activeTab.summary.branchView,
      onTrigger: (ctrl) => ctrl.toggleBranchView(),
    ),
    QuickCommandDef(
      id: 'quicklook',
      group: QuickClusterGroup.view,
      label: 'QuickLook',
      description: 'Preview focused item in native macOS Quick Look',
      shortcut: '⌘Y',
      icon: CupertinoIcons.eye,
      onTrigger: (ctrl) => ctrl.triggerQuickLook(),
    ),
    QuickCommandDef(
      id: 'reload',
      group: QuickClusterGroup.view,
      label: 'Reload',
      description: 'Refresh directory listings in both panes',
      shortcut: '⌘R',
      icon: CupertinoIcons.refresh_bold,
      onTrigger: (ctrl) => ctrl.reloadBothPanes(),
    ),
  ];

  static final Map<String, QuickCommandDef> byId = <String, QuickCommandDef>{
    for (final c in all) c.id: c,
  };

  static List<String> sanitizeIds(List<String>? raw) {
    if (raw == null || raw.isEmpty) {
      return List<String>.from(kDefaultQuickToolbarIds);
    }
    final seen = <String>{};
    final out = <String>[];
    for (final id in raw) {
      final clean = id.trim();
      if (byId.containsKey(clean) && seen.add(clean)) {
        out.add(clean);
      }
    }
    return out.isEmpty ? List<String>.from(kDefaultQuickToolbarIds) : out;
  }
}
