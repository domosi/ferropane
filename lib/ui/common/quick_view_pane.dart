import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import '../../core/models.dart';
import '../../core/theme_palette.dart';
import '../../state/commander_controller.dart';

/// Embedded Quick View Panel (`Ctrl+Q`) displayed in the opposite pane,
/// automatically tracking cursor movement in the active pane.
class QuickViewPane extends StatelessWidget {
  final CommanderController controller;

  const QuickViewPane({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final entry = controller.focusedEntry;

    return Container(
      decoration: BoxDecoration(
        color: p.paneBgEven,
        border: Border.all(color: p.secondaryAccent, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(p, entry),
          Expanded(child: _buildBody(p, entry)),
          _buildFooter(p, entry),
        ],
      ),
    );
  }

  Widget _buildHeader(TcThemePalette p, DirEntryModel? entry) {
    Widget btn(String label, bool active, VoidCallback onTap) {
      return Padding(
        padding: const EdgeInsets.only(left: 5),
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: active
                  ? p.secondaryAccent.withValues(alpha: 0.22)
                  : p.paneBgOdd,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: active ? p.secondaryAccent : p.dividerColor,
                width: 1,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: active ? p.secondaryAccent : p.fileImportantText,
                fontSize: 10.5,
                fontFamily: 'Menlo',
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: p.headerBg,
        border: Border(bottom: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        children: [
          Icon(CupertinoIcons.eye_fill, size: 14, color: p.secondaryAccent),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              entry == null
                  ? 'Quick View (Ctrl+Q)'
                  : 'Quick View — ${entry.name}',
              style: TextStyle(
                color: p.fileImportantText,
                fontSize: 12,
                fontFamily: 'Menlo',
                fontWeight: FontWeight.w700,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (entry != null && !entry.isDir && !entry.isParent) ...[
            btn(
              controller.quickViewForceHex ? 'HEX' : 'AUTO',
              controller.quickViewForceHex,
              controller.toggleQuickViewHex,
            ),
            btn(
              'Wrap',
              controller.quickViewWrap,
              controller.toggleQuickViewWrap,
            ),
            btn('F3 Full', false, controller.openLister),
            if (controller.quickViewSlice != null)
              btn('📋', false, () {
                Clipboard.setData(
                  ClipboardData(text: controller.quickViewSlice!.content),
                );
              }),
          ],
          btn('✕ Ctrl+Q', false, controller.toggleQuickView),
        ],
      ),
    );
  }

  Widget _buildBody(TcThemePalette p, DirEntryModel? entry) {
    if (entry == null) {
      return Center(
        child: Text(
          'No item focused',
          style: TextStyle(color: p.mutedText, fontFamily: 'Menlo'),
        ),
      );
    }

    if (entry.isParent || entry.isDir) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(CupertinoIcons.folder_fill, size: 26, color: p.dirIcon),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    entry.isParent ? 'Parent Directory (..)' : entry.name,
                    style: TextStyle(
                      color: p.fileImportantText,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _metaRow(p, 'Full Path', entry.fullPath),
            _metaRow(p, 'Permissions', entry.permissions),
            _metaRow(p, 'Modified', entry.displayDate),
            _metaRow(
              p,
              'Size',
              entry.sizeCalculated
                  ? formatBytes(entry.size)
                  : 'Not calculated (Press Space or Alt+Shift+Enter)',
            ),
            if (!entry.isParent) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                children: [
                  _actionPill(
                    p,
                    '📊 Calculate Folder Size (Space)',
                    () => controller.toggleSelectionAtCursor(
                      advanceCursor: false,
                      calculateDirSize: true,
                    ),
                  ),
                  _actionPill(
                    p,
                    '⚙ Permissions & Quarantine (⌘I)',
                    controller.openAttributesModal,
                  ),
                ],
              ),
            ],
          ],
        ),
      );
    }

    // Archive streaming inspection preview
    final arc = controller.quickViewArchiveInfo;
    if (arc != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: p.footerBg,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    arc.ok
                        ? '📦 ${arc.totalFiles} files, ${arc.totalDirs} folders • Unpacked: ${formatBytes(arc.totalUnpackedBytes)}'
                        : (arc.error ?? 'Cannot read archive'),
                    style: TextStyle(
                      color: arc.ok ? p.primaryAccent : p.dangerColor,
                      fontSize: 11.5,
                      fontFamily: 'Menlo',
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _actionPill(
                  p,
                  'Unpack (⌥F9)',
                  controller.openUnpackArchiveDialog,
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemExtent: 23,
              itemCount: arc.entries.length,
              itemBuilder: (context, idx) {
                final m = arc.entries[idx];
                return Container(
                  color: idx.isEven ? p.paneBgEven : p.paneBgOdd,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          m.path,
                          style: TextStyle(
                            color: m.isDir ? p.dirText : p.fileImportantText,
                            fontSize: 11.5,
                            fontFamily: 'Menlo',
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        m.isDir ? '<DIR>' : formatBytes(m.size),
                        style: TextStyle(
                          color: p.mutedText,
                          fontSize: 11,
                          fontFamily: 'Menlo',
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      );
    }

    // Native Image live preview
    if (entry.isImageFile && !controller.quickViewForceHex) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Image.file(
            File(entry.fullPath),
            fit: BoxFit.contain,
            errorBuilder: (_, e, _) => Text(
              'Unable to decode image: $e',
              style: TextStyle(color: p.dangerColor, fontFamily: 'Menlo'),
            ),
          ),
        ),
      );
    }

    // mmap Text / Hex preview
    final slice = controller.quickViewSlice;
    if (slice == null) {
      return Center(
        child: Text(
          'Loading preview...',
          style: TextStyle(color: p.mutedText, fontFamily: 'Menlo'),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: controller.quickViewWrap && slice.mode != 'hex'
          ? Text(
              slice.error ?? slice.content,
              softWrap: true,
              style: TextStyle(
                color: p.fileImportantText,
                fontSize: 11.5,
                height: 1.4,
                fontFamily: 'Menlo',
              ),
            )
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Text(
                slice.error ?? slice.content,
                softWrap: false,
                style: TextStyle(
                  color: p.fileImportantText,
                  fontSize: 11.5,
                  height: 1.4,
                  fontFamily: 'Menlo',
                ),
              ),
            ),
    );
  }

  Widget _metaRow(TcThemePalette p, String key, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 105,
            child: Text(
              '$key:',
              style: TextStyle(
                color: p.mutedText,
                fontSize: 11.5,
                fontFamily: 'Menlo',
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                color: p.fileImportantText,
                fontSize: 11.5,
                fontFamily: 'Menlo',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionPill(TcThemePalette p, String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: p.primaryAccent.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: p.primaryAccent, width: 1),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: p.primaryAccent,
            fontSize: 11,
            fontFamily: 'Menlo',
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildFooter(TcThemePalette p, DirEntryModel? entry) {
    final info = entry == null || entry.isParent
        ? 'Quick View Mode'
        : '${entry.permissions}  •  ${entry.displaySize}  •  ${entry.displayDate}';
    return Container(
      height: 25,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: p.footerBg,
        border: Border(top: BorderSide(color: p.dividerColor, width: 1)),
      ),
      alignment: Alignment.centerLeft,
      child: Text(
        info,
        style: TextStyle(
          color: p.semiHighlightedText,
          fontSize: 11,
          fontFamily: 'Menlo',
        ),
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
