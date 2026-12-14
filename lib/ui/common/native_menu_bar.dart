import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../../core/models.dart';
import '../../core/native_macos.dart';
import '../../core/quick_commands.dart';
import '../../core/theme_palette.dart';
import '../../state/commander_controller.dart';

/// Wraps the application shell in a full native macOS `NSMenu` hierarchy (`PlatformMenuBar`)
/// organizing all FerroPane commands across `FerroPane`, `File`, `Select`, `Commands`,
/// `Remote`, and `View` menus.
class FerroPaneNativeMenuBar extends StatelessWidget {
  final CommanderController controller;
  final Widget child;

  const FerroPaneNativeMenuBar({
    super.key,
    required this.controller,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final allowGlobalShortcuts =
        controller.activeDialog == ActiveDialog.none &&
        !controller.isInlineRenaming &&
        !controller.commandLineFocusNode.hasFocus;

    MenuSerializableShortcut? sc(
      LogicalKeyboardKey key, {
      bool meta = false,
      bool shift = false,
      bool alt = false,
      bool control = false,
    }) {
      if (!allowGlobalShortcuts) return null;
      return SingleActivator(
        key,
        meta: meta,
        shift: shift,
        alt: alt,
        control: control,
      );
    }

    String check(bool on, String label) => on ? '✓ $label' : '   $label';

    final sum = controller.activeTab.summary;
    final cloudDrives = NativeMacosBridge.discoverCloudStorageDrives();

    return PlatformMenuBar(
      menus: <PlatformMenuItem>[
        // 1. FerroPane Application Menu
        PlatformMenu(
          label: 'FerroPane',
          menus: <PlatformMenuItem>[
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Default Open & Edit Apps…',
                  shortcut: sc(LogicalKeyboardKey.comma, meta: true),
                  onSelected: controller.openDefaultAppsModal,
                ),
                PlatformMenuItem(
                  label: 'Customize Quick Toolbar…',
                  shortcut: sc(LogicalKeyboardKey.keyT, meta: true, alt: true),
                  onSelected: controller.openCustomizeToolbarModal,
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenu(
                  label: 'Color Theme',
                  menus: <PlatformMenuItem>[
                    for (final theme in TcThemeId.values)
                      PlatformMenuItem(
                        label: check(
                          controller.themeId == theme,
                          theme.shortLabel,
                        ),
                        onSelected: () => controller.setTheme(theme),
                      ),
                  ],
                ),
                PlatformMenu(
                  label: 'UI Engine',
                  menus: <PlatformMenuItem>[
                    PlatformMenuItem(
                      label: check(
                        controller.uiFramework == UiFrameworkMode.macos,
                        'macOS Desktop UI (Cupertino)',
                      ),
                      onSelected: () =>
                          controller.setUiFramework(UiFrameworkMode.macos),
                    ),
                    PlatformMenuItem(
                      label: check(
                        controller.uiFramework == UiFrameworkMode.material3,
                        'Material 3 UI',
                      ),
                      onSelected: () =>
                          controller.setUiFramework(UiFrameworkMode.material3),
                    ),
                    PlatformMenuItem(
                      label: 'Toggle UI Engine',
                      shortcut: sc(LogicalKeyboardKey.keyU, meta: true),
                      onSelected: () => controller.setUiFramework(
                        controller.uiFramework == UiFrameworkMode.macos
                            ? UiFrameworkMode.material3
                            : UiFrameworkMode.macos,
                      ),
                    ),
                  ],
                ),
                PlatformMenu(
                  label: 'Quick Toolbar Presets',
                  menus: <PlatformMenuItem>[
                    PlatformMenuItem(
                      label: 'Recommended Clustered Preset (Default)',
                      onSelected: () => controller.applyQuickToolbarPreset(
                        kDefaultQuickToolbarIds,
                        label: 'Recommended Clustered',
                      ),
                    ),
                    PlatformMenuItem(
                      label: 'Minimal Compact Preset (8 items)',
                      onSelected: () => controller.applyQuickToolbarPreset(
                        kCompactQuickToolbarIds,
                        label: 'Minimal Compact',
                      ),
                    ),
                    PlatformMenuItem(
                      label: 'Full Power Total Commander Preset',
                      onSelected: () => controller.applyQuickToolbarPreset(
                        kPowerTcQuickToolbarIds,
                        label: 'Full Power TC',
                      ),
                    ),
                  ],
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Quit FerroPane',
                  shortcut: const SingleActivator(
                    LogicalKeyboardKey.keyQ,
                    meta: true,
                  ),
                  onSelected: NativeMacosBridge.quitApp,
                ),
              ],
            ),
          ],
        ),

        // 2. File & Archive Operations Menu
        PlatformMenu(
          label: 'File',
          menus: <PlatformMenuItem>[
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'New Folder Tab',
                  shortcut: sc(LogicalKeyboardKey.keyT, meta: true),
                  onSelected: controller.addNewTab,
                ),
                PlatformMenuItem(
                  label: 'Close Active Tab',
                  shortcut: sc(LogicalKeyboardKey.keyW, meta: true),
                  onSelected: () => controller.closeTab(
                    controller.activeSide,
                    controller.activeTabIndexFor(controller.activeSide),
                  ),
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Create New Empty File…  [⇧F4]',
                  shortcut: sc(
                    LogicalKeyboardKey.keyN,
                    meta: true,
                    shift: true,
                  ),
                  onSelected: controller.openCreateFileDialog,
                ),
                PlatformMenuItem(
                  label: 'Create New Folder…  [F7]',
                  onSelected: controller.openMkdirDialog,
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Open / Enter Focused  [↵]',
                  onSelected: controller.activateFocusedEntry,
                ),
                PlatformMenuItem(
                  label: 'Open With Application Palette…',
                  shortcut: sc(LogicalKeyboardKey.keyO, meta: true),
                  onSelected: () =>
                      controller.openOpenWithPalette(forEdit: false),
                ),
                PlatformMenuItem(
                  label: 'View in Built-in Lister (mmap)  [F3]',
                  onSelected: controller.openLister,
                ),
                PlatformMenuItem(
                  label: 'Edit in F4 Editor  [F4]',
                  onSelected: () =>
                      controller.triggerSmartF4(forcePicker: false),
                ),
                PlatformMenuItem(
                  label: 'Rename In-Place  [F2]',
                  onSelected: controller.startInlineRename,
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Copy Selected to Opposite Pane…  [F5]',
                  onSelected: controller.openCopyDialog,
                ),
                PlatformMenuItem(
                  label: 'Move Selected to Opposite Pane…  [F6]',
                  onSelected: controller.openMoveDialog,
                ),
                PlatformMenuItem(
                  label: 'Move Selected to Trash…  [F8]',
                  onSelected: () =>
                      controller.openDeleteDialog(useTrash: true),
                ),
                PlatformMenuItem(
                  label: 'Permanently Delete Selected…  [⇧F8]',
                  onSelected: () =>
                      controller.openDeleteDialog(useTrash: false),
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Pack Selected to Archive (.zip / .7z / .tar)…',
                  shortcut: sc(LogicalKeyboardKey.f5, alt: true),
                  onSelected: controller.openPackArchiveDialog,
                ),
                PlatformMenuItem(
                  label: 'Unpack Archive to Target Pane…',
                  shortcut: sc(LogicalKeyboardKey.f9, alt: true),
                  onSelected: controller.openUnpackArchiveDialog,
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Permissions, Attributes & Quarantine…',
                  shortcut: sc(LogicalKeyboardKey.keyI, meta: true),
                  onSelected: controller.openAttributesModal,
                ),
                PlatformMenuItem(
                  label: 'Checksums (CRC32 / MD5 / SHA-256)…',
                  shortcut: sc(
                    LogicalKeyboardKey.keyK,
                    meta: true,
                    shift: true,
                  ),
                  onSelected: controller.openChecksumModal,
                ),
                PlatformMenuItem(
                  label: 'Reveal in macOS Finder',
                  onSelected: controller.revealFocusedInFinder,
                ),
              ],
            ),
          ],
        ),

        // 3. Select & Clipboard Menu
        PlatformMenu(
          label: 'Select',
          menus: <PlatformMenuItem>[
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Copy Files to Clipboard  [⌘C]',
                  onSelected: () =>
                      controller.copyItemsToClipboard(isCut: false),
                ),
                PlatformMenuItem(
                  label: 'Cut Files to Clipboard  [⌘X]',
                  onSelected: () =>
                      controller.copyItemsToClipboard(isCut: true),
                ),
                PlatformMenuItem(
                  label: 'Paste Files Into Active Folder  [⌘V]',
                  onSelected: controller.pasteFromClipboard,
                ),
                PlatformMenuItem(
                  label: 'Copy Filename(s) as Text',
                  shortcut: sc(
                    LogicalKeyboardKey.keyC,
                    meta: true,
                    shift: true,
                  ),
                  onSelected: controller.copyNamesToClipboard,
                ),
                PlatformMenuItem(
                  label: 'Copy Relative Path(s) as Text',
                  shortcut: sc(LogicalKeyboardKey.keyC, meta: true, alt: true),
                  onSelected: controller.copyRelativePathsToClipboard,
                ),
                PlatformMenuItem(
                  label: 'Copy Full Path(s) as Text',
                  shortcut: sc(
                    LogicalKeyboardKey.keyC,
                    meta: true,
                    control: true,
                  ),
                  onSelected: controller.copyFullPathsToClipboard,
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Select All Items  [⌘A]',
                  onSelected: () => controller.selectAll(true),
                ),
                PlatformMenuItem(
                  label: 'Clear All Selection',
                  shortcut: sc(
                    LogicalKeyboardKey.keyA,
                    meta: true,
                    shift: true,
                  ),
                  onSelected: () => controller.selectAll(false),
                ),
                PlatformMenuItem(
                  label: 'Select by Wildcard Pattern…  [+]',
                  onSelected: () =>
                      controller.openSelectPatternDialog(select: true),
                ),
                PlatformMenuItem(
                  label: 'Unselect by Wildcard Pattern…  [−]',
                  onSelected: () =>
                      controller.openSelectPatternDialog(select: false),
                ),
                PlatformMenuItem(
                  label: 'Invert Selection (Files & Folders)  [*]',
                  onSelected: () =>
                      controller.invertSelection(includeDirs: true),
                ),
                PlatformMenuItem(
                  label: 'Invert Selection (Files Only)  [⌥*]',
                  onSelected: () =>
                      controller.invertSelection(includeDirs: false),
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Select All With Same Extension',
                  shortcut: sc(LogicalKeyboardKey.equal, alt: true),
                  onSelected: () =>
                      controller.selectSameExtension(select: true),
                ),
                PlatformMenuItem(
                  label: 'Unselect All With Same Extension',
                  shortcut: sc(LogicalKeyboardKey.minus, alt: true),
                  onSelected: () =>
                      controller.selectSameExtension(select: false),
                ),
                PlatformMenuItem(
                  label: 'Save Current Selection to Memory',
                  onSelected: controller.saveCurrentSelectionToMemory,
                ),
                PlatformMenuItem(
                  label: 'Restore Saved Selection',
                  shortcut: sc(LogicalKeyboardKey.slash, alt: true),
                  onSelected: controller.restoreSelectionFromMemory,
                ),
              ],
            ),
          ],
        ),

        // 4. Commands Menu
        PlatformMenu(
          label: 'Commands',
          menus: <PlatformMenuItem>[
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Directory Hotlist & Workspace Pairs…',
                  shortcut: sc(LogicalKeyboardKey.keyB, meta: true),
                  onSelected: controller.openFavoritesHotlist,
                ),
                PlatformMenuItem(
                  label: 'Pin / Unpin Current Folder',
                  onSelected: controller.togglePinCurrentFolder,
                ),
                PlatformMenuItem(
                  label: 'Pin / Unpin Left ⇄ Right Workspace Pair',
                  onSelected: controller.pinCurrentWorkspacePair,
                ),
                PlatformMenuItem(
                  label: 'Go to Directory or Remote URI…',
                  shortcut: sc(LogicalKeyboardKey.keyG, meta: true),
                  onSelected: controller.openGotoPathDialog,
                ),
                PlatformMenuItem(
                  label: 'Jump to Home Directory (~)',
                  onSelected: () => controller.navigateToPath(
                    Platform.environment['HOME'] ?? '/Users',
                  ),
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Find Files & Regex Content Grep…',
                  shortcut: sc(LogicalKeyboardKey.keyF, meta: true),
                  onSelected: controller.openFileSearch,
                ),
                PlatformMenuItem(
                  label: 'Synchronize Directories (Deep Compare)…',
                  shortcut: sc(LogicalKeyboardKey.keyD, meta: true),
                  onSelected: controller.openDeepCompare,
                ),
                PlatformMenuItem(
                  label: 'Compare Two Files by Content (Diff)…',
                  shortcut: sc(
                    LogicalKeyboardKey.keyD,
                    meta: true,
                    shift: true,
                  ),
                  onSelected: controller.openContentDiff,
                ),
                PlatformMenuItem(
                  label: 'Match Opposite Pane to Active Folder  [=]',
                  onSelected: controller.syncOtherPaneToActive,
                ),
                PlatformMenuItem(
                  label: 'Calculate Sizes for All Folders',
                  shortcut: sc(LogicalKeyboardKey.keyL, control: true),
                  onSelected: controller.calculateAllFolderSizes,
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Open Terminal in Active Folder',
                  onSelected: controller.openTerminalInActivePane,
                ),
                PlatformMenuItem(
                  label: 'Focus Bottom Command-Line Prompt',
                  shortcut: sc(LogicalKeyboardKey.semicolon, meta: true),
                  onSelected: controller.focusCommandPrompt,
                ),
              ],
            ),
          ],
        ),

        // 5. Remote & Cloud VFS Menu
        PlatformMenu(
          label: 'Remote',
          menus: <PlatformMenuItem>[
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Remote VFS Connection Manager…',
                  shortcut: sc(LogicalKeyboardKey.keyK, meta: true),
                  onSelected: controller.openRemoteConnectionsModal,
                ),
              ],
            ),
            if (controller.vfsProfiles.isNotEmpty)
              PlatformMenuItemGroup(
                members: <PlatformMenuItem>[
                  for (final prof in controller.vfsProfiles)
                    PlatformMenuItem(
                      label:
                          'Connect: ${prof.name} (${remoteProtocolBadge(prof.protocol)})',
                      onSelected: () => controller.connectVfsProfile(
                        prof,
                        side: controller.activeSide,
                      ),
                    ),
                ],
              ),
            if (cloudDrives.isNotEmpty)
              PlatformMenuItemGroup(
                members: <PlatformMenuItem>[
                  PlatformMenu(
                    label: 'macOS Cloud Storage Drives',
                    menus: <PlatformMenuItem>[
                      for (final d in cloudDrives)
                        PlatformMenuItem(
                          label: d.label,
                          onSelected: () => controller.navigateToPath(d.path),
                        ),
                    ],
                  ),
                ],
              ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Sync Modified F4 Remote Files',
                  onSelected: controller.hasActiveRemoteEditSessions
                      ? () => controller.syncModifiedRemoteEdits()
                      : null,
                ),
                PlatformMenuItem(
                  label: 'Disconnect Active Remote Pane',
                  onSelected: controller.activeTab.isRemoteVfs
                      ? () => controller.disconnectRemotePane()
                      : null,
                ),
              ],
            ),
          ],
        ),

        // 6. View & Panels Menu
        PlatformMenu(
          label: 'View',
          menus: <PlatformMenuItem>[
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: check(controller.showHidden, 'Show Hidden Dotfiles (.*)'),
                  shortcut: sc(
                    LogicalKeyboardKey.period,
                    meta: true,
                    shift: true,
                  ),
                  onSelected: controller.toggleHiddenFiles,
                ),
                PlatformMenuItem(
                  label: check(
                    controller.quickViewEnabled,
                    'Quick View Side Panel',
                  ),
                  shortcut: sc(LogicalKeyboardKey.keyQ, control: true),
                  onSelected: controller.toggleQuickView,
                ),
                PlatformMenuItem(
                  label: 'macOS Quick Look Preview',
                  shortcut: sc(LogicalKeyboardKey.keyY, meta: true),
                  onSelected: controller.triggerQuickLook,
                ),
                PlatformMenuItem(
                  label: check(
                    controller.filterBarVisible,
                    'Inline Quick Filter Bar',
                  ),
                  shortcut: sc(
                    LogicalKeyboardKey.keyF,
                    meta: true,
                    shift: true,
                  ),
                  onSelected: controller.toggleQuickFilterBar,
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: check(
                    sum.branchView,
                    'Flat Branch View (All Subdirectory Files)',
                  ),
                  shortcut: sc(LogicalKeyboardKey.keyB, control: true),
                  onSelected: () =>
                      controller.toggleBranchView(selectedOnly: false),
                ),
                PlatformMenuItem(
                  label: 'Branch View (Selected Folders Only)',
                  shortcut: sc(
                    LogicalKeyboardKey.keyB,
                    control: true,
                    shift: true,
                  ),
                  onSelected: () =>
                      controller.toggleBranchView(selectedOnly: true),
                ),
                PlatformMenu(
                  label: 'Child Directory Tree Depth',
                  menus: <PlatformMenuItem>[
                    for (int depth = 0; depth <= 5; depth++)
                      PlatformMenuItem(
                        label: check(
                          sum.maxDepth == depth,
                          depth == 0
                              ? 'L0 — Flat Standard Directory'
                              : 'L$depth — Expand $depth Level${depth == 1 ? "" : "s"}',
                        ),
                        shortcut: sc(
                          <LogicalKeyboardKey>[
                            LogicalKeyboardKey.digit0,
                            LogicalKeyboardKey.digit1,
                            LogicalKeyboardKey.digit2,
                            LogicalKeyboardKey.digit3,
                            LogicalKeyboardKey.digit4,
                            LogicalKeyboardKey.digit5,
                          ][depth],
                          alt: true,
                        ),
                        onSelected: () => controller.setTreeDepth(depth),
                      ),
                  ],
                ),
                PlatformMenu(
                  label: 'Sort Active Pane By',
                  menus: <PlatformMenuItem>[
                    for (final field in SortField.values)
                      PlatformMenuItem(
                        label: check(
                          sum.sortField == field,
                          '${field.label}${sum.sortField == field ? (sum.sortAscending ? " ▲" : " ▼") : ""}',
                        ),
                        onSelected: () => controller.toggleSort(
                          controller.activeSide,
                          field,
                        ),
                      ),
                  ],
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Switch Active Pane (Left ⇄ Right)  [Tab]',
                  onSelected: controller.toggleActiveSide,
                ),
                PlatformMenuItem(
                  label: 'Reset 50 / 50 Pane Split',
                  onSelected: () => controller.setSplitRatio(0.5),
                ),
                PlatformMenuItem(
                  label: 'Reload Both Panes',
                  shortcut: sc(LogicalKeyboardKey.keyR, meta: true),
                  onSelected: controller.reloadBothPanes,
                ),
              ],
            ),
          ],
        ),
      ],
      child: child,
    );
  }
}
