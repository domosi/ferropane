import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../core/models.dart';
import 'commander_controller.dart';

class CommanderKeyboardScope extends StatefulWidget {
  final CommanderController controller;
  final Widget child;

  const CommanderKeyboardScope({
    super.key,
    required this.controller,
    required this.child,
  });

  @override
  State<CommanderKeyboardScope> createState() => _CommanderKeyboardScopeState();
}

class _CommanderKeyboardScopeState extends State<CommanderKeyboardScope> {
  final FocusNode _rootFocusNode = FocusNode(debugLabel: 'CommanderRootFocus');

  @override
  void dispose() {
    _rootFocusNode.dispose();
    super.dispose();
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    final ctrl = widget.controller;
    if (ctrl.isFallbackFlutterDragActive &&
        ctrl.fallbackDragPointerPosition != null) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape) {
        ctrl.cancelDrag();
        return KeyEventResult.handled;
      }
      ctrl.updateFallbackDragHover(ctrl.fallbackDragPointerPosition!);
    }

    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    final isMeta = HardwareKeyboard.instance.isMetaPressed;
    final isControl = HardwareKeyboard.instance.isControlPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    final isAlt = HardwareKeyboard.instance.isAltPressed;

    // If right-click context menu is open, Escape closes it
    if (ctrl.contextMenuPosition != null &&
        key == LogicalKeyboardKey.escape) {
      ctrl.closeContextMenu();
      return KeyEventResult.handled;
    }

    // Modal Dialog Keyboard Handling
    if (ctrl.activeDialog != ActiveDialog.none) {
      // Content Diff has custom close (returns to Deep Compare if launched from there)
      if (ctrl.activeDialog == ActiveDialog.contentDiff) {
        if (key == LogicalKeyboardKey.escape) {
          ctrl.closeContentDiff();
          _rootFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.f7 ||
            (!isMeta && !isControl && key == LogicalKeyboardKey.keyN)) {
          ctrl.stepDiffHunk(isShift ? -1 : 1);
          return KeyEventResult.handled;
        }
        if (!isMeta && !isControl && key == LogicalKeyboardKey.keyP) {
          ctrl.stepDiffHunk(-1);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      }

      // Overwrite Conflict dialog shortcuts
      if (ctrl.activeDialog == ActiveDialog.overwriteConflict) {
        if (key == LogicalKeyboardKey.escape) {
          ctrl.resolveOverwriteConflict('cancel');
          _rootFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter ||
            key == LogicalKeyboardKey.digit1 ||
            key == LogicalKeyboardKey.numpad1) {
          ctrl.resolveOverwriteConflict('overwrite');
          _rootFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.digit2 ||
            key == LogicalKeyboardKey.numpad2 ||
            key == LogicalKeyboardKey.keyS) {
          ctrl.resolveOverwriteConflict('skip');
          _rootFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.digit3 ||
            key == LogicalKeyboardKey.numpad3 ||
            key == LogicalKeyboardKey.keyO) {
          ctrl.resolveOverwriteConflict('overwrite_older');
          _rootFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.digit4 ||
            key == LogicalKeyboardKey.numpad4 ||
            key == LogicalKeyboardKey.keyR) {
          ctrl.resolveOverwriteConflict('auto_rename');
          _rootFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyD) {
          ctrl.openDiffForFirstConflict();
          return KeyEventResult.handled;
        }
        return KeyEventResult.handled;
      }

      // Built-in F3 Lister keyboard handling (including F7 / Cmd+F in-file search)
      if (ctrl.activeDialog == ActiveDialog.lister) {
        final inListerSearch = ctrl.listerSearchFocusNode.hasFocus;
        if (key == LogicalKeyboardKey.escape) {
          if (inListerSearch && ctrl.listerSearchBarVisible) {
            ctrl.toggleListerSearchBar();
            _rootFocusNode.requestFocus();
          } else {
            ctrl.closeDialog();
            _rootFocusNode.requestFocus();
          }
          return KeyEventResult.handled;
        }
        if ((isMeta && key == LogicalKeyboardKey.keyF) ||
            key == LogicalKeyboardKey.f7) {
          ctrl.toggleListerSearchBar();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.f3) {
          if (ctrl.listerSearchController.text.trim().isNotEmpty) {
            ctrl.runListerSearch(forward: !isShift);
          } else {
            ctrl.closeDialog();
            _rootFocusNode.requestFocus();
          }
          return KeyEventResult.handled;
        }
        if (inListerSearch) {
          if (key == LogicalKeyboardKey.enter ||
              key == LogicalKeyboardKey.numpadEnter) {
            ctrl.runListerSearch(forward: !isShift);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        }
        if (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) {
          ctrl.closeDialog();
          _rootFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.digit1) {
          ctrl.setListerMode(hex: false);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.digit3) {
          ctrl.setListerMode(hex: true);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyW && !isMeta && !isControl) {
          ctrl.toggleListerWrap();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.home) {
          ctrl.jumpListerToFraction(0.0);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.end) {
          ctrl.jumpListerToFraction(1.0);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.pageDown ||
            key == LogicalKeyboardKey.space) {
          ctrl.pageLister(16384);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.pageUp) {
          ctrl.pageLister(-16384);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      }

      // F2 inside F5 Copy, F6 Move, or F8 Delete queues transfer in background (TC F2 Queue)
      if ((ctrl.activeDialog == ActiveDialog.copyConfirm ||
              ctrl.activeDialog == ActiveDialog.moveConfirm ||
              ctrl.activeDialog == ActiveDialog.deleteConfirm) &&
          key == LogicalKeyboardKey.f2) {
        ctrl.queueActiveDialogInBackground();
        _rootFocusNode.requestFocus();
        return KeyEventResult.handled;
      }

      if (key == LogicalKeyboardKey.escape ||
          (ctrl.activeDialog == ActiveDialog.defaultApps &&
              isMeta &&
              key == LogicalKeyboardKey.comma) ||
          (ctrl.activeDialog == ActiveDialog.remoteConnections &&
              ((isMeta && !isShift && key == LogicalKeyboardKey.keyK) ||
                  (isControl && key == LogicalKeyboardKey.keyF))) ||
          (ctrl.activeDialog == ActiveDialog.customizeToolbar &&
              isMeta &&
              isAlt &&
              key == LogicalKeyboardKey.keyT) ||
          (ctrl.activeDialog == ActiveDialog.favoritesHotlist &&
              ((isMeta && key == LogicalKeyboardKey.keyB) ||
                  (isControl && key == LogicalKeyboardKey.keyD)))) {
        ctrl.closeDialog();
        _rootFocusNode.requestFocus();
        return KeyEventResult.handled;
      }

      if (ctrl.activeDialog == ActiveDialog.remoteConnections) {
        return KeyEventResult.ignored;
      }

      if (ctrl.activeDialog == ActiveDialog.favoritesHotlist) {
        final primaryFocus = FocusManager.instance.primaryFocus;
        final inHotlistInput =
            primaryFocus != null &&
            primaryFocus != _rootFocusNode &&
            primaryFocus.context
                    ?.findAncestorWidgetOfExactType<EditableText>() !=
                null;
        if (inHotlistInput) {
          return KeyEventResult.ignored;
        }
        if (key == LogicalKeyboardKey.arrowDown) {
          if (isAlt) {
            ctrl.moveSelectedHotlistBookmark(1);
          } else {
            ctrl.moveFavoritesSelection(1);
          }
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowUp) {
          if (isAlt) {
            ctrl.moveSelectedHotlistBookmark(-1);
          } else {
            ctrl.moveFavoritesSelection(-1);
          }
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.tab) {
          ctrl.toggleFavoritesTargetSide();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyW) {
          ctrl.pinCurrentWorkspacePair();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyP ||
            key == LogicalKeyboardKey.numpadAdd ||
            (key == LogicalKeyboardKey.equal && isShift)) {
          ctrl.togglePinCurrentFolder();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) {
          ctrl.launchSelectedFavorite(inNewTab: isShift);
          _rootFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        final favDigitMap = <LogicalKeyboardKey, int>{
          LogicalKeyboardKey.digit1: 0,
          LogicalKeyboardKey.digit2: 1,
          LogicalKeyboardKey.digit3: 2,
          LogicalKeyboardKey.digit4: 3,
          LogicalKeyboardKey.digit5: 4,
          LogicalKeyboardKey.digit6: 5,
          LogicalKeyboardKey.digit7: 6,
          LogicalKeyboardKey.digit8: 7,
          LogicalKeyboardKey.digit9: 8,
          LogicalKeyboardKey.numpad1: 0,
          LogicalKeyboardKey.numpad2: 1,
          LogicalKeyboardKey.numpad3: 2,
          LogicalKeyboardKey.numpad4: 3,
          LogicalKeyboardKey.numpad5: 4,
          LogicalKeyboardKey.numpad6: 5,
          LogicalKeyboardKey.numpad7: 6,
          LogicalKeyboardKey.numpad8: 7,
          LogicalKeyboardKey.numpad9: 8,
        };
        if (favDigitMap.containsKey(key)) {
          ctrl.launchFavoriteAtIndex(favDigitMap[key]!, inNewTab: isShift);
          _rootFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
      }

      if (ctrl.activeDialog == ActiveDialog.fileSearch) {
        if ((isMeta &&
                (key == LogicalKeyboardKey.enter ||
                    key == LogicalKeyboardKey.numpadEnter)) ||
            (isAlt && key == LogicalKeyboardKey.keyL)) {
          ctrl.feedSearchToListbox();
          _rootFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowDown) {
          ctrl.moveSearchSelection(1);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowUp) {
          ctrl.moveSearchSelection(-1);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.f3) {
          ctrl.viewSearchHitInLister();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) {
          ctrl.jumpToSearchHit(null, isShift);
          _rootFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      }

      if (ctrl.activeDialog == ActiveDialog.openWithPalette) {
        if (key == LogicalKeyboardKey.arrowDown) {
          ctrl.moveOpenWithSelection(1);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowUp) {
          ctrl.moveOpenWithSelection(-1);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyO) {
          ctrl.toggleOpenWithRememberOpen();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyE ||
            key == LogicalKeyboardKey.space) {
          ctrl.toggleOpenWithRememberEdit();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyB) {
          ctrl.browseOtherAppForOpenWith();
          return KeyEventResult.handled;
        }
        final digitMap = <LogicalKeyboardKey, int>{
          LogicalKeyboardKey.digit1: 0,
          LogicalKeyboardKey.digit2: 1,
          LogicalKeyboardKey.digit3: 2,
          LogicalKeyboardKey.digit4: 3,
          LogicalKeyboardKey.digit5: 4,
          LogicalKeyboardKey.digit6: 5,
          LogicalKeyboardKey.digit7: 6,
          LogicalKeyboardKey.digit8: 7,
          LogicalKeyboardKey.digit9: 8,
          LogicalKeyboardKey.numpad1: 0,
          LogicalKeyboardKey.numpad2: 1,
          LogicalKeyboardKey.numpad3: 2,
          LogicalKeyboardKey.numpad4: 3,
          LogicalKeyboardKey.numpad5: 4,
          LogicalKeyboardKey.numpad6: 5,
          LogicalKeyboardKey.numpad7: 6,
          LogicalKeyboardKey.numpad8: 7,
          LogicalKeyboardKey.numpad9: 8,
        };
        if (digitMap.containsKey(key)) {
          ctrl.launchOpenWithIndex(digitMap[key]!);
          _rootFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
      }

      if (ctrl.activeDialog == ActiveDialog.defaultApps ||
          ctrl.activeDialog == ActiveDialog.deepCompare ||
          ctrl.activeDialog == ActiveDialog.attributesModal ||
          ctrl.activeDialog == ActiveDialog.checksumModal) {
        final primaryFocus = FocusManager.instance.primaryFocus;
        final inInput =
            primaryFocus != null &&
            primaryFocus.context
                    ?.findAncestorWidgetOfExactType<EditableText>() !=
                null;
        if (inInput) {
          if (ctrl.activeDialog == ActiveDialog.deepCompare &&
              (key == LogicalKeyboardKey.enter ||
                  key == LogicalKeyboardKey.numpadEnter)) {
            ctrl.openDeepCompare();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        }
      }

      if (ctrl.activeDialog == ActiveDialog.createFilePrompt &&
          isShift &&
          (key == LogicalKeyboardKey.enter ||
              key == LogicalKeyboardKey.numpadEnter)) {
        ctrl.executeCreateFile(
          ctrl.dialogTextController.text,
          forceAppPicker: true,
        );
        _rootFocusNode.requestFocus();
        return KeyEventResult.handled;
      }

      if (key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter) {
        ctrl.confirmActiveDialog();
        _rootFocusNode.requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    // Inline filename rename handling
    if (ctrl.isInlineRenaming) {
      if (key == LogicalKeyboardKey.escape) {
        ctrl.cancelInlineRename();
        _rootFocusNode.requestFocus();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter) {
        ctrl.commitInlineRename();
        _rootFocusNode.requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    // Bottom Interactive Command-Line Prompt handling
    if (ctrl.commandLineFocusNode.hasFocus) {
      if (key == LogicalKeyboardKey.escape) {
        if (ctrl.commandOutputVisible) {
          ctrl.dismissCommandOutput();
        } else {
          ctrl.commandLineController.clear();
        }
        _rootFocusNode.requestFocus();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.tab) {
        _rootFocusNode.requestFocus();
        return KeyEventResult.handled;
      }
      if (isControl &&
          (key == LogicalKeyboardKey.enter ||
              key == LogicalKeyboardKey.numpadEnter)) {
        ctrl.insertFocusedIntoCommandPrompt(fullPath: isShift);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowUp) {
        ctrl.cycleCommandHistory(-1);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowDown) {
        ctrl.cycleCommandHistory(1);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter) {
        ctrl.executeBottomCommand();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    // Other editable text field (like quick filter)
    final primaryFocus = FocusManager.instance.primaryFocus;
    final isEditingText =
        primaryFocus != null &&
        primaryFocus != _rootFocusNode &&
        primaryFocus.context?.findAncestorWidgetOfExactType<EditableText>() !=
            null;

    if (isEditingText) {
      if (key == LogicalKeyboardKey.escape) {
        ctrl.setQuickFilter('');
        ctrl.filterBarVisible = false;
        _rootFocusNode.requestFocus();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowDown) {
        _rootFocusNode.requestFocus();
        ctrl.moveCursorBy(1);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowUp) {
        _rootFocusNode.requestFocus();
        ctrl.moveCursorBy(-1);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    // Ctrl+Enter / Ctrl+Shift+Enter -> Insert focused filename / full path into Bottom Command Line
    if (isControl &&
        !isMeta &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter)) {
      ctrl.insertFocusedIntoCommandPrompt(fullPath: isShift);
      return KeyEventResult.handled;
    }

    // Alt+Shift+Enter -> Calculate sizes for all folders in active pane; Alt+Enter -> Attributes/Permissions
    if (isAlt &&
        !isMeta &&
        !isControl &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter)) {
      if (isShift) {
        ctrl.calculateAllFolderSizes();
      } else {
        ctrl.openAttributesModal();
      }
      return KeyEventResult.handled;
    }

    // Option/Alt + 0..5 -> Set X-Level Child Directory Tree Depth
    // Option/Alt + (+/-) -> Select/Unselect Same Extension; Option/Alt + / -> Restore Selection
    if (isAlt && !isMeta && !isControl) {
      final altDepthMap = <LogicalKeyboardKey, int>{
        LogicalKeyboardKey.digit0: 0,
        LogicalKeyboardKey.digit1: 1,
        LogicalKeyboardKey.digit2: 2,
        LogicalKeyboardKey.digit3: 3,
        LogicalKeyboardKey.digit4: 4,
        LogicalKeyboardKey.digit5: 5,
      };
      if (altDepthMap.containsKey(key) && !isShift) {
        ctrl.setTreeDepth(altDepthMap[key]!);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.numpadAdd ||
          key == LogicalKeyboardKey.equal) {
        ctrl.selectSameExtension(select: true);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.numpadSubtract ||
          key == LogicalKeyboardKey.minus) {
        ctrl.selectSameExtension(select: false);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.slash) {
        ctrl.restoreSelectionFromMemory();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.f5) {
        ctrl.openPackArchiveDialog();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.f9) {
        ctrl.openUnpackArchiveDialog();
        return KeyEventResult.handled;
      }
    }

    // Global Meta (Cmd) shortcuts
    if (isMeta) {
      if (key == LogicalKeyboardKey.keyC) {
        if (isShift && isAlt) {
          ctrl.copyFileContentToClipboard();
        } else if (isControl) {
          ctrl.copyFullPathsToClipboard();
        } else if (isAlt) {
          ctrl.copyRelativePathsToClipboard();
        } else if (isShift) {
          ctrl.copyNamesToClipboard();
        } else {
          ctrl.copyItemsToClipboard(isCut: false);
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyX && !isShift && !isAlt && !isControl) {
        ctrl.copyItemsToClipboard(isCut: true);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyV && !isShift && !isAlt && !isControl) {
        ctrl.pasteFromClipboard();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.comma) {
        ctrl.openDefaultAppsModal();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.semicolon) {
        ctrl.focusCommandPrompt();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyI && !isShift) {
        ctrl.openAttributesModal();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyK) {
        if (isShift) {
          ctrl.openChecksumModal();
        } else {
          ctrl.openRemoteConnectionsModal();
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyN && isShift) {
        ctrl.openCreateFileDialog();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyT) {
        if (isAlt) {
          ctrl.openCustomizeToolbarModal();
        } else {
          ctrl.addNewTab();
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyW) {
        ctrl.closeTab(
          ctrl.activeSide,
          ctrl.activeTabIndexFor(ctrl.activeSide),
        );
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyR) {
        ctrl.reloadBothPanes();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyF) {
        if (isShift) {
          ctrl.toggleQuickFilterBar();
        } else {
          ctrl.openFileSearch();
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyG) {
        ctrl.openGotoPathDialog();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyB) {
        if (isAlt) {
          ctrl.toggleBranchView(selectedOnly: isShift);
        } else {
          ctrl.openFavoritesHotlist();
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyD) {
        if (isShift) {
          ctrl.openContentDiff();
        } else {
          ctrl.openDeepCompare();
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowDown) {
        ctrl.enterDirectoryOrPackageContents();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowUp) {
        ctrl.navigateUp();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyO) {
        ctrl.openOpenWithPalette(forEdit: false);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyY) {
        ctrl.triggerQuickLook();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyU) {
        final next = ctrl.uiFramework == UiFrameworkMode.macos
            ? UiFrameworkMode.material3
            : UiFrameworkMode.macos;
        ctrl.setUiFramework(next);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.period && isShift) {
        ctrl.toggleHiddenFiles();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyA) {
        ctrl.selectAll(!isShift && !isAlt);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.backspace) {
        ctrl.openDeleteDialog(useTrash: !isShift);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.digit2 || key == LogicalKeyboardKey.keyE) {
        ctrl.startInlineRename();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.digit3) {
        ctrl.openLister();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.digit4) {
        if (isShift) {
          ctrl.openCreateFileDialog();
        } else {
          ctrl.triggerSmartF4(forcePicker: isAlt);
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.digit5) {
        if (isAlt) {
          ctrl.openPackArchiveDialog();
        } else {
          ctrl.openCopyDialog();
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.digit6) {
        if (isShift) {
          ctrl.startInlineRename();
        } else {
          ctrl.openMoveDialog();
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.digit7) {
        ctrl.openMkdirDialog();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.digit8) {
        ctrl.openDeleteDialog(useTrash: !isShift);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.digit9 && isAlt) {
        ctrl.openUnpackArchiveDialog();
        return KeyEventResult.handled;
      }
    }

    // Total Commander Ctrl+* classic shortcuts:
    // Ctrl+D (Hotlist), Ctrl+Q (Quick View), Ctrl+B (Flat Branch View), Ctrl+L (Calc All Folder Sizes),
    // Ctrl+F3..F6 (Sort Name / Ext / Date / Size), Ctrl+Tab (Cycle Tabs), Ctrl+; (Command Prompt)
    if (isControl && !isMeta) {
      if (key == LogicalKeyboardKey.keyF) {
        ctrl.openRemoteConnectionsModal();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyD) {
        ctrl.openFavoritesHotlist();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyQ) {
        ctrl.toggleQuickView();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyB) {
        ctrl.toggleBranchView(selectedOnly: isShift);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyL) {
        ctrl.calculateAllFolderSizes();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.semicolon) {
        ctrl.focusCommandPrompt();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.tab) {
        final tabs = ctrl.tabsFor(ctrl.activeSide);
        if (tabs.length > 1) {
          final cur = ctrl.activeTabIndexFor(ctrl.activeSide);
          final next = (cur + (isShift ? -1 : 1)) % tabs.length;
          ctrl.selectTab(ctrl.activeSide, next < 0 ? next + tabs.length : next);
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.f3) {
        ctrl.toggleSort(ctrl.activeSide, SortField.name);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.f4) {
        ctrl.toggleSort(ctrl.activeSide, SortField.extension);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.f5) {
        ctrl.toggleSort(ctrl.activeSide, SortField.modified);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.f6) {
        ctrl.toggleSort(ctrl.activeSide, SortField.size);
        return KeyEventResult.handled;
      }
      if (ctrl.typeAheadQuery.isNotEmpty) {
        if (key == LogicalKeyboardKey.keyN || key == LogicalKeyboardKey.keyG) {
          ctrl.cycleTypeAheadMatch(1);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyP) {
          ctrl.cycleTypeAheadMatch(-1);
          return KeyEventResult.handled;
        }
      }
    }

    // Standard Total Commander navigation, Tree Expand/Collapse, & Function Keys
    if (key == LogicalKeyboardKey.tab) {
      ctrl.toggleActiveSide();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight && !isShift) {
      ctrl.expandOrStepRight();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft && !isShift) {
      ctrl.collapseOrStepLeft();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      if (isShift) {
        ctrl.extendSelectionByDelta(1);
      } else {
        ctrl.moveCursorBy(1);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      if (isShift) {
        ctrl.extendSelectionByDelta(-1);
      } else {
        ctrl.moveCursorBy(-1);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageDown) {
      if (isShift) {
        ctrl.extendSelectionByDelta(25);
      } else {
        ctrl.moveCursorBy(25);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageUp) {
      if (isShift) {
        ctrl.extendSelectionByDelta(-25);
      } else {
        ctrl.moveCursorBy(-25);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      if (isShift) {
        ctrl.extendSelectionToStart();
      } else {
        ctrl.moveCursorToStart();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      if (isShift) {
        ctrl.extendSelectionToEnd();
      } else {
        ctrl.moveCursorToEnd();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (isShift) {
        ctrl.openOpenWithPalette(forEdit: false);
      } else {
        ctrl.activateFocusedEntry();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace) {
      if (ctrl.typeAheadQuery.isNotEmpty) {
        ctrl.backspaceTypeAhead();
      } else {
        ctrl.navigateUp();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.space) {
      if (isAlt) {
        ctrl.triggerQuickLook();
      } else {
        ctrl.toggleSelectionAtCursor(
          advanceCursor: isShift,
          calculateDirSize: true,
        );
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.insert) {
      ctrl.toggleSelectionAtCursor(
        advanceCursor: true,
        calculateDirSize: false,
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.numpadDivide) {
      ctrl.restoreSelectionFromMemory();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.numpadMultiply ||
        (key == LogicalKeyboardKey.digit8 && isShift && !isMeta)) {
      ctrl.invertSelection(includeDirs: !isAlt);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.numpadAdd ||
        (key == LogicalKeyboardKey.equal && isShift && !isMeta)) {
      ctrl.openSelectPatternDialog(select: true);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.numpadSubtract ||
        (key == LogicalKeyboardKey.minus &&
            !isShift &&
            !isMeta &&
            !isAlt &&
            ctrl.typeAheadQuery.isEmpty)) {
      ctrl.openSelectPatternDialog(select: false);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.slash) {
      ctrl.convertTypeAheadToFilter();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (ctrl.commandOutputVisible) {
        ctrl.dismissCommandOutput();
        return KeyEventResult.handled;
      }
      if (ctrl.typeAheadQuery.isNotEmpty) {
        ctrl.clearTypeAhead();
        return KeyEventResult.handled;
      }
      if (ctrl.filterBarVisible ||
          ctrl.activeTab.summary.filterQuery.isNotEmpty) {
        ctrl.setQuickFilter('');
        ctrl.filterBarVisible = false;
        return KeyEventResult.handled;
      }
      if (ctrl.cutPaths.isNotEmpty) {
        ctrl.clearCutState();
        return KeyEventResult.handled;
      }
    }

    // Function keys F2 - F9
    if (key == LogicalKeyboardKey.f2) {
      ctrl.startInlineRename();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f3) {
      ctrl.openLister();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f4) {
      if (isShift) {
        ctrl.openCreateFileDialog();
      } else {
        ctrl.triggerSmartF4(forcePicker: isAlt);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f5) {
      ctrl.openCopyDialog();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f6) {
      if (isShift) {
        ctrl.startInlineRename();
      } else {
        ctrl.openMoveDialog();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f7) {
      if (isAlt) {
        ctrl.openFileSearch();
      } else {
        ctrl.openMkdirDialog();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f8 || key == LogicalKeyboardKey.delete) {
      ctrl.openDeleteDialog(useTrash: !isShift);
      return KeyEventResult.handled;
    }

    // Direct Type-Ahead Prefix Jump & Highlighting
    if (!isMeta && !isControl && !isAlt) {
      final ch = event.character;
      if (ch != null &&
          ch.length == 1 &&
          RegExp(r'^[A-Za-z0-9._-]$').hasMatch(ch)) {
        ctrl.handleTypeAheadChar(ch);
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _rootFocusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () {
          if (!_rootFocusNode.hasFocus &&
              !widget.controller.commandLineFocusNode.hasFocus &&
              !widget.controller.isInlineRenaming) {
            _rootFocusNode.requestFocus();
          }
        },
        child: widget.child,
      ),
    );
  }
}
