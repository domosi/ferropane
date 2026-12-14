import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import '../../core/models.dart';
import '../../core/theme_palette.dart';
import '../../state/commander_controller.dart';

/// Registers a rectangular UI region (pane, folder row, '..' parent row, tab, or breadcrumb)
/// with [CommanderController] so both native AppKit drags and Flutter pointer drags hit-test it.
class FerroDropZone extends StatefulWidget {
  final CommanderController controller;
  final String zoneId;
  final PaneSide side;
  final DropTargetKind kind;
  final String targetDirPath;
  final String label;
  final bool isReadOnlyArchive;
  final int? tabIndex;
  final bool clipToScrollableViewport;
  final bool enabled;
  final Widget child;
  final Widget Function(
    BuildContext context,
    ActiveDropHoverState? hover,
    Widget child,
  )? builder;

  const FerroDropZone({
    super.key,
    required this.controller,
    required this.zoneId,
    required this.side,
    required this.kind,
    required this.targetDirPath,
    required this.label,
    this.isReadOnlyArchive = false,
    this.tabIndex,
    this.clipToScrollableViewport = false,
    this.enabled = true,
    this.child = const SizedBox.shrink(),
    this.builder,
  });

  @override
  State<FerroDropZone> createState() => _FerroDropZoneState();
}

class _FerroDropZoneState extends State<FerroDropZone> {
  RegisteredDropZone? _registered;

  @override
  void initState() {
    super.initState();
    _syncRegistration();
  }

  @override
  void didUpdateWidget(covariant FerroDropZone oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.zoneId != widget.zoneId ||
        oldWidget.side != widget.side ||
        oldWidget.kind != widget.kind ||
        oldWidget.targetDirPath != widget.targetDirPath ||
        oldWidget.label != widget.label ||
        oldWidget.isReadOnlyArchive != widget.isReadOnlyArchive ||
        oldWidget.tabIndex != widget.tabIndex ||
        oldWidget.clipToScrollableViewport != widget.clipToScrollableViewport ||
        oldWidget.enabled != widget.enabled) {
      _unregisterFrom(oldWidget.controller, oldWidget.zoneId);
      _syncRegistration();
    }
  }

  @override
  void dispose() {
    _unregisterFrom(widget.controller, widget.zoneId);
    super.dispose();
  }

  void _unregisterFrom(CommanderController ctrl, String id) {
    final prev = _registered;
    if (prev != null) {
      ctrl.unregisterDropZone(id, prev);
      _registered = null;
    }
  }

  void _syncRegistration() {
    if (!widget.enabled || widget.targetDirPath.isEmpty) return;
    final handle = RegisteredDropZone(
      id: widget.zoneId,
      side: widget.side,
      kind: widget.kind,
      targetDirPath: widget.targetDirPath,
      label: widget.label,
      isReadOnlyArchive: widget.isReadOnlyArchive,
      tabIndex: widget.tabIndex,
      boundsResolver: _resolveBounds,
      scrollViewportResolver: widget.clipToScrollableViewport
          ? _resolveScrollableViewport
          : null,
    );
    _registered = handle;
    widget.controller.registerDropZone(handle);
  }

  Rect? _resolveBounds() {
    if (!mounted || !widget.enabled) return null;
    final ro = context.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return null;
    return ro.localToGlobal(Offset.zero) & ro.size;
  }

  Rect? _resolveScrollableViewport() {
    if (!mounted) return null;
    final scrollable = Scrollable.maybeOf(context);
    final ro = scrollable?.context.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return null;
    return ro.localToGlobal(Offset.zero) & ro.size;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.builder == null) {
      return widget.child;
    }
    final hover = widget.controller.isZoneDropHovered(widget.zoneId)
        ? widget.controller.activeDropHover
        : null;
    return widget.builder!(context, hover, widget.child);
  }
}

/// Initiates an outgoing file/folder drag (native AppKit NSDraggingSession when available,
/// or seamless pure-Flutter drag fallback in widget tests) without interfering with taps,
/// double-taps, right-click menus, or trackpad scrolling.
class FerroDraggableRow extends StatefulWidget {
  final CommanderController controller;
  final PaneSide side;
  final int rowIndex;
  final DirEntryModel entry;
  final bool enabled;
  final Widget child;

  const FerroDraggableRow({
    super.key,
    required this.controller,
    required this.side,
    required this.rowIndex,
    required this.entry,
    required this.enabled,
    required this.child,
  });

  @override
  State<FerroDraggableRow> createState() => _FerroDraggableRowState();
}

class _FerroDraggableRowState extends State<FerroDraggableRow> {
  static const double _dragSlop = 6.0;

  int? _pointerId;
  Offset? _downPosition;
  Offset? _latestPosition;
  Offset? _pendingReleasePosition;
  bool _dragTriggered = false;
  bool _awaitingNativeStart = false;
  bool _usingFallbackDrag = false;

  // Secondary (right-mouse-button) tracking: <6px opens Context Menu, >=6px sweeps TC selection
  int? _secondaryPointerId;
  Offset? _secondaryDownPosition;
  bool _secondarySweepActive = false;

  void _resetTracking() {
    _pointerId = null;
    _downPosition = null;
    _latestPosition = null;
    _pendingReleasePosition = null;
    _dragTriggered = false;
    _awaitingNativeStart = false;
    _usingFallbackDrag = false;
  }

  void _resetSecondaryTracking() {
    _secondaryPointerId = null;
    _secondaryDownPosition = null;
    _secondarySweepActive = false;
  }

  void _handlePointerDown(PointerDownEvent event) {
    if ((event.buttons & kSecondaryMouseButton) != 0) {
      _secondaryPointerId = event.pointer;
      _secondaryDownPosition = event.position;
      _secondarySweepActive = false;
      return;
    }
    if ((event.buttons & kPrimaryMouseButton) != 0) {
      widget.controller.didLastPointerPressDrag = false;
    }
    if (!widget.enabled || widget.entry.isParent) return;
    if ((event.buttons & kPrimaryMouseButton) == 0) return;
    _pointerId = event.pointer;
    _downPosition = event.position;
    _latestPosition = event.position;
    _pendingReleasePosition = null;
    _dragTriggered = false;
    _awaitingNativeStart = false;
    _usingFallbackDrag = false;
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (_secondaryPointerId == event.pointer) {
      if ((event.buttons & kSecondaryMouseButton) == 0) {
        if (_secondarySweepActive) {
          widget.controller.endRightDragSelection();
        }
        _resetSecondaryTracking();
        return;
      }
      final down = _secondaryDownPosition;
      if (!_secondarySweepActive &&
          down != null &&
          (event.position - down).distance >= _dragSlop) {
        _secondarySweepActive = true;
        final ro = context.findRenderObject();
        final topY = (ro is RenderBox && ro.attached && ro.hasSize)
            ? ro.localToGlobal(Offset.zero).dy
            : event.position.dy;
        widget.controller.startRightDragSelection(
          side: widget.side,
          startRow: widget.rowIndex,
          rowTopGlobalY: topY,
        );
      }
      if (_secondarySweepActive) {
        widget.controller.updateRightDragSelection(event.position);
      }
      return;
    }

    if (_pointerId != event.pointer) return;
    if ((event.buttons & kPrimaryMouseButton) == 0) {
      if (_usingFallbackDrag) {
        widget.controller.finishFallbackDragDrop(event.position);
      } else if (_awaitingNativeStart) {
        _pendingReleasePosition = event.position;
        return;
      }
      _resetTracking();
      return;
    }

    _latestPosition = event.position;
    if (!_dragTriggered) {
      final down = _downPosition;
      if (down != null && (event.position - down).distance >= _dragSlop) {
        _dragTriggered = true;
        _awaitingNativeStart = true;
        widget.controller.didLastPointerPressDrag = true;
        _initiateDragSession(event.position);
      }
    } else if (_usingFallbackDrag) {
      widget.controller.updateFallbackDragHover(event.position);
    }
  }

  Future<void> _initiateDragSession(Offset startPos) async {
    final startedNative = await widget.controller.beginRowDrag(
      side: widget.side,
      rowIndex: widget.rowIndex,
      globalPosition: startPos,
    );
    if (!mounted) return;
    _awaitingNativeStart = false;

    if (startedNative) {
      _resetTracking();
      return;
    }

    // Pure-Flutter fallback drag mode
    final releasedAt = _pendingReleasePosition;
    if (releasedAt != null) {
      widget.controller.updateFallbackDragHover(releasedAt);
      widget.controller.finishFallbackDragDrop(releasedAt);
      _resetTracking();
      return;
    }

    _usingFallbackDrag = true;
    final latest = _latestPosition;
    if (latest != null) {
      widget.controller.updateFallbackDragHover(latest);
    }
  }

  void _handlePointerUp(PointerUpEvent event) {
    if (_secondaryPointerId == event.pointer) {
      final wasSweep = _secondarySweepActive;
      _resetSecondaryTracking();
      if (wasSweep) {
        widget.controller.endRightDragSelection();
      } else if (!widget.entry.isParent) {
        widget.controller.showRowContextMenu(
          widget.side,
          widget.rowIndex,
          event.position,
        );
      }
      return;
    }

    widget.controller.lastRowPointerUpTimeStamp = event.timeStamp;
    if (_pointerId != event.pointer) return;
    if (_awaitingNativeStart) {
      _pendingReleasePosition = event.position;
      return;
    }
    if (_usingFallbackDrag) {
      widget.controller.finishFallbackDragDrop(event.position);
    }
    _resetTracking();
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (_secondaryPointerId == event.pointer) {
      if (_secondarySweepActive) {
        widget.controller.endRightDragSelection();
      }
      _resetSecondaryTracking();
      return;
    }
    if (_pointerId != event.pointer) return;
    if (_usingFallbackDrag) {
      widget.controller.cancelDrag();
    }
    _resetTracking();
  }

  @override
  Widget build(BuildContext context) {
    final isBeingDragged = widget.controller.isPathBeingDragged(
      widget.entry.fullPath,
    );
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handlePointerDown,
      onPointerMove: _handlePointerMove,
      onPointerUp: _handlePointerUp,
      onPointerCancel: _handlePointerCancel,
      child: isBeingDragged
          ? Opacity(opacity: 0.58, child: widget.child)
          : widget.child,
    );
  }
}

/// Resolves the accent color used to highlight a drop target for [hover].
Color resolveDropHoverColor(TcThemePalette palette, ActiveDropHoverState hover) {
  switch (hover.mode) {
    case DragOpMode.copy:
      return palette.execText;
    case DragOpMode.move:
      return palette.primaryAccent;
    case DragOpMode.invalid:
      return palette.dangerColor;
    case DragOpMode.noop:
      return palette.dividerColor;
  }
}

/// Non-layout-shifting floating banner rendered inside the target pane's file list Stack
/// while files are dragged over that pane or any of its folder/tab/breadcrumb drop targets.
class PaneDropOverlayBanner extends StatelessWidget {
  final ActiveDropHoverState hover;
  final TcThemePalette palette;

  const PaneDropOverlayBanner({
    super.key,
    required this.hover,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    final accent = resolveDropHoverColor(palette, hover);
    final itemText = hover.itemCount == 1
        ? '"${hover.primaryItemName}"'
        : '${hover.itemCount} items';

    String actionTitle;
    String modifierHint = '';
    if (hover.mode == DragOpMode.invalid) {
      actionTitle = '⊘ ${hover.invalidReason ?? "Invalid drop target"}';
    } else if (hover.mode == DragOpMode.copy) {
      actionTitle = '＋ Copy $itemText → ${hover.targetLabel}';
      modifierHint = '⌘ Cmd: Move';
    } else {
      actionTitle = '➜ Move $itemText → ${hover.targetLabel}';
      modifierHint = '⌥ Option: Copy';
    }

    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: palette.toolbarBg.withValues(alpha: 0.95),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: accent, width: 1.5),
          boxShadow: const [
            BoxShadow(
              color: Color(0x55000000),
              blurRadius: 10,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                actionTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: hover.mode == DragOpMode.invalid
                      ? accent
                      : palette.fileImportantText,
                  fontSize: 11.5,
                  fontFamily: 'Menlo',
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (modifierHint.isNotEmpty) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.55),
                    width: 1,
                  ),
                ),
                child: Text(
                  modifierHint,
                  style: TextStyle(
                    color: accent,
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
}

/// Small inline badge displayed on a hovered directory row or '..' parent row during drag.
class RowDropTargetBadge extends StatelessWidget {
  final ActiveDropHoverState hover;
  final TcThemePalette palette;

  const RowDropTargetBadge({
    super.key,
    required this.hover,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    final accent = resolveDropHoverColor(palette, hover);
    final text = hover.mode == DragOpMode.invalid
        ? '⊘ Blocked'
        : hover.mode == DragOpMode.copy
        ? '＋ Copy here'
        : '➜ Move here';

    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: accent, width: 1),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: accent,
          fontSize: 9.5,
          fontFamily: 'Menlo',
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Compact checkmark badge shown on selected file and folder rows.
class SelectionCheckBadge extends StatelessWidget {
  final TcThemePalette palette;

  const SelectionCheckBadge({super.key, required this.palette});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 13.5,
      height: 13.5,
      margin: const EdgeInsets.only(right: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: palette.selectedText.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(3.5),
        border: Border.all(color: palette.selectedText, width: 1.1),
      ),
      child: Text(
        '✓',
        style: TextStyle(
          color: palette.selectedText,
          fontSize: 9,
          fontFamily: 'Menlo',
          fontWeight: FontWeight.w900,
          height: 1.0,
        ),
      ),
    );
  }
}

/// Floating cursor preview pill rendered only during pure-Flutter fallback drags
/// (e.g., headless widget tests or when native AppKit drag session is unavailable).
class FallbackDragGhostOverlay extends StatelessWidget {
  final CommanderController controller;

  const FallbackDragGhostOverlay({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final pos = controller.fallbackDragPointerPosition;
    if (!controller.isFallbackFlutterDragActive ||
        pos == null ||
        controller.activeDragSourcePaths.isEmpty) {
      return const SizedBox.shrink();
    }

    final p = controller.palette;
    final paths = controller.activeDragSourcePaths;
    final firstName = paths.first.split('/').last;
    final label = paths.length == 1
        ? firstName
        : '$firstName (+${paths.length - 1} more)';
    final hover = controller.activeDropHover;
    final accent = (hover != null && hover.mode != DragOpMode.noop)
        ? resolveDropHoverColor(p, hover)
        : p.primaryAccent;

    return Positioned(
      left: pos.dx + 12,
      top: pos.dy - 14,
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: p.toolbarBg.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: accent, width: 1.3),
            boxShadow: const [
              BoxShadow(
                color: Color(0x55000000),
                blurRadius: 8,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Text(
            hover?.mode == DragOpMode.copy ? '＋ $label' : '📄 $label',
            style: TextStyle(
              color: p.fileImportantText,
              fontSize: 11.5,
              fontFamily: 'Menlo',
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
