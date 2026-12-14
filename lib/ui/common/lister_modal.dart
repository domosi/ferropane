import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import '../../core/models.dart';
import '../../core/theme_palette.dart';
import '../../state/commander_controller.dart';

class ListerModal extends StatelessWidget {
  final CommanderController controller;

  const ListerModal({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final slice = controller.listerSlice;
    if (slice == null) return const SizedBox.shrink();
    final p = controller.palette;

    final progress = slice.fileSize > 0
        ? (slice.offset / slice.fileSize).clamp(0.0, 1.0)
        : 0.0;
    final pctLabel = '${(progress * 100).toStringAsFixed(1)}%';

    return Container(
      width: 980,
      height: 660,
      decoration: BoxDecoration(
        color: p.paneBgEven,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.activeBorder, width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0xCC000000),
            blurRadius: 32,
            offset: Offset(0, 14),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildTopHeader(p, slice),
          if (controller.listerSearchBarVisible) _buildSearchBar(p),
          _buildScrubBar(p, slice, progress, pctLabel),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: controller.listerWrapLines && !controller.listerHexMode
                  ? Text(
                      slice.error ?? slice.content,
                      softWrap: true,
                      style: TextStyle(
                        color: p.fileImportantText,
                        fontSize: 12,
                        height: 1.42,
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
                          fontSize: 12,
                          height: 1.42,
                          fontFamily: 'Menlo',
                        ),
                      ),
                    ),
            ),
          ),
          _buildFooter(p, slice, pctLabel),
        ],
      ),
    );
  }

  Widget _buildTopHeader(TcThemePalette p, ListerSliceModel slice) {
    const encodings = ['auto', 'utf8', 'latin1', 'utf16le', 'utf16be'];
    final curEnc = controller.listerEncoding;

    Widget pill({
      required String label,
      required bool active,
      required Color accent,
      required VoidCallback onTap,
    }) {
      return Padding(
        padding: const EdgeInsets.only(left: 5),
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: active ? accent.withValues(alpha: 0.22) : p.headerBg,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: active ? accent : p.dividerColor,
                width: active ? 1.3 : 1.0,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: active ? accent : p.fileImportantText,
                fontSize: 11,
                fontFamily: 'Menlo',
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: p.toolbarBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
        border: Border(bottom: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        children: [
          Icon(
            CupertinoIcons.doc_text_search,
            size: 16,
            color: p.primaryAccent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Lister (F3 mmap) — ${slice.filePath} (${formatBytes(slice.fileSize)})',
              style: TextStyle(
                color: p.fileImportantText,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                fontFamily: 'Menlo',
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          pill(
            label: '1: Text',
            active: !controller.listerHexMode,
            accent: p.primaryAccent,
            onTap: () => controller.setListerMode(hex: false),
          ),
          pill(
            label: '3: Hex',
            active: controller.listerHexMode,
            accent: p.archiveText,
            onTap: () => controller.setListerMode(hex: true),
          ),
          if (!controller.listerHexMode) ...[
            pill(
              label: controller.listerWrapLines ? 'Wrap: ON' : 'Wrap: OFF',
              active: controller.listerWrapLines,
              accent: p.codeText,
              onTap: controller.toggleListerWrap,
            ),
            pill(
              label: slice.encoding.toUpperCase(),
              active: curEnc != 'auto',
              accent: p.secondaryAccent,
              onTap: () {
                final idx = encodings.indexOf(curEnc);
                final next = encodings[(idx + 1) % encodings.length];
                controller.setListerEncoding(next);
              },
            ),
          ],
          pill(
            label: '🔍 Find (F7)',
            active: controller.listerSearchBarVisible,
            accent: p.selectedText,
            onTap: controller.toggleListerSearchBar,
          ),
          pill(
            label: '📋 Copy',
            active: false,
            accent: p.execText,
            onTap: () {
              Clipboard.setData(ClipboardData(text: slice.content));
            },
          ),
          pill(
            label: '◀ Prev',
            active: false,
            accent: p.primaryAccent,
            onTap: () => controller.pageLister(-16384),
          ),
          pill(
            label: 'Next ▶',
            active: false,
            accent: p.primaryAccent,
            onTap: () => controller.pageLister(16384),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: controller.closeDialog,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: p.dangerColor,
                borderRadius: BorderRadius.circular(5),
              ),
              child: const Text(
                'Close (Esc)',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFFFFFFF),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar(TcThemePalette p) {
    Widget optChip(String label, bool on, VoidCallback onTap) {
      return Padding(
        padding: const EdgeInsets.only(left: 5),
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            decoration: BoxDecoration(
              color: on ? p.selectedRowBg : p.paneBgOdd,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: on ? p.selectedText : p.dividerColor,
                width: 1,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: on ? p.selectedText : p.mutedText,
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
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: p.headerBg,
        border: Border(bottom: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        children: [
          Text(
            'Search mmap:',
            style: TextStyle(
              color: p.selectedText,
              fontSize: 11.5,
              fontFamily: 'Menlo',
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: CupertinoTextField(
              controller: controller.listerSearchController,
              focusNode: controller.listerSearchFocusNode,
              placeholder: controller.listerSearchHex
                  ? 'Hex bytes (e.g. 48 65 6C 6C 6F)...'
                  : 'Find text or regex in file (Enter / F3 next, Shift+F3 prev)...',
              placeholderStyle: TextStyle(
                color: p.mutedText,
                fontSize: 11.5,
                fontFamily: 'Menlo',
              ),
              style: TextStyle(
                color: p.fileImportantText,
                fontSize: 12,
                fontFamily: 'Menlo',
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: p.paneBgEven,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: p.selectedText, width: 1.2),
              ),
              onSubmitted: (_) => controller.runListerSearch(forward: true),
            ),
          ),
          optChip(
            'Aa Case',
            controller.listerSearchCaseSensitive,
            controller.toggleListerSearchCase,
          ),
          optChip(
            '.* Regex',
            controller.listerSearchRegex,
            controller.toggleListerSearchRegex,
          ),
          optChip(
            'HEX',
            controller.listerSearchHex,
            controller.toggleListerSearchHex,
          ),
          optChip(
            '◀ Prev',
            false,
            () => controller.runListerSearch(forward: false),
          ),
          optChip(
            'Next ▶',
            true,
            () => controller.runListerSearch(forward: true),
          ),
          if (controller.listerSearchStatus != null) ...[
            const SizedBox(width: 8),
            Text(
              controller.listerSearchStatus!,
              style: TextStyle(
                color: p.primaryAccent,
                fontSize: 11,
                fontFamily: 'Menlo',
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildScrubBar(
    TcThemePalette p,
    ListerSliceModel slice,
    double progress,
    String pctLabel,
  ) {
    if (slice.fileSize <= 24576) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final barWidth = (constraints.maxWidth - 150).clamp(100.0, 2000.0);
        return Container(
          height: 22,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: p.footerBg,
            border: Border(bottom: BorderSide(color: p.dividerColor, width: 1)),
          ),
          child: Row(
            children: [
              Text(
                'Offset Jump:',
                style: TextStyle(
                  color: p.mutedText,
                  fontSize: 10,
                  fontFamily: 'Menlo',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => controller.jumpListerToFraction(
                    d.localPosition.dx / barWidth,
                  ),
                  onHorizontalDragUpdate: (d) => controller
                      .jumpListerToFraction(d.localPosition.dx / barWidth),
                  child: Container(
                    height: 8,
                    decoration: BoxDecoration(
                      color: p.paneBgOdd,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: p.dividerColor, width: 1),
                    ),
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: progress.clamp(0.02, 1.0),
                      child: Container(
                        decoration: BoxDecoration(
                          color: p.primaryAccent,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                pctLabel,
                style: TextStyle(
                  color: p.primaryAccent,
                  fontSize: 10,
                  fontFamily: 'Menlo',
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFooter(
    TcThemePalette p,
    ListerSliceModel slice,
    String pctLabel,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: p.footerBg,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(11)),
        border: Border(top: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Text(
        'Offset: ${slice.offset} / ${slice.fileSize} bytes ($pctLabel)  |  [1] Text  [3] Hex  [W] Wrap  [F7/⌘F] Search  [F3] Next  [Home/End/PgUp/PgDn] Scroll',
        style: TextStyle(
          color: p.mutedText,
          fontSize: 11,
          fontFamily: 'Menlo',
        ),
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
