import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import '../../core/models.dart';
import '../../core/theme_palette.dart';
import '../../state/commander_controller.dart';

/// Live progress bar & cancellation strip for the Rust Background Transfer Manager (`F2` Queue).
class BackgroundTransferBar extends StatelessWidget {
  final CommanderController controller;

  const BackgroundTransferBar({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final snap = controller.transferQueueStatus;
    final active = snap.activeJob;
    if (active == null && snap.queuedJobs.isEmpty) {
      return const SizedBox.shrink();
    }

    final p = controller.palette;
    final job = active ?? snap.queuedJobs.first;
    final pct = (job.progressFraction * 100).toStringAsFixed(0);
    final qExtra = snap.queuedJobs.length;

    return Container(
      height: 27,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: p.toolbarBg,
        border: Border(top: BorderSide(color: p.primaryAccent, width: 1.3)),
      ),
      child: Row(
        children: [
          Icon(
            CupertinoIcons.arrow_2_circlepath,
            size: 13,
            color: p.primaryAccent,
          ),
          const SizedBox(width: 7),
          Text(
            'Queue (${job.opKind.toUpperCase()}): ${job.currentItem}',
            style: TextStyle(
              color: p.fileImportantText,
              fontSize: 11,
              fontFamily: 'Menlo',
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 140,
            height: 7,
            child: Container(
              decoration: BoxDecoration(
                color: p.paneBgOdd,
                borderRadius: BorderRadius.circular(4),
              ),
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: job.progressFraction.clamp(0.03, 1.0),
                child: Container(
                  decoration: BoxDecoration(
                    color: p.primaryAccent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$pct% (${formatBytes(job.processedBytes)} / ${formatBytes(job.totalBytes)})',
            style: TextStyle(
              color: p.primaryAccent,
              fontSize: 10.5,
              fontFamily: 'Menlo',
              fontWeight: FontWeight.w700,
            ),
          ),
          if (qExtra > 0) ...[
            const SizedBox(width: 8),
            Text(
              '+$qExtra queued',
              style: TextStyle(
                color: p.selectedText,
                fontSize: 10.5,
                fontFamily: 'Menlo',
              ),
            ),
          ],
          const Spacer(),
          GestureDetector(
            onTap: () => controller.cancelBackgroundTransfer(jobId: job.jobId),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
              decoration: BoxDecoration(
                color: p.dangerColor,
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                '✕ Cancel Job',
                style: TextStyle(
                  color: Color(0xFFFFFFFF),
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
}

/// Total Commander Overwrite / Conflict Resolution Modal.
class OverwriteConflictModal extends StatelessWidget {
  final CommanderController controller;

  const OverwriteConflictModal({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final check = controller.activeConflictCheck;
    if (check == null) return const SizedBox.shrink();
    final first = check.items.firstOrNull;

    Widget actionBtn({
      required String label,
      required String keyHint,
      required Color accent,
      required VoidCallback onTap,
      bool filled = false,
    }) {
      return GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: filled ? accent : accent.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: accent, width: 1.2),
          ),
          child: Text(
            '$label [$keyHint]',
            style: TextStyle(
              color: filled ? p.cursorActiveText : accent,
              fontSize: 11.5,
              fontFamily: 'Menlo',
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      );
    }

    return Container(
      width: 660,
      constraints: const BoxConstraints(maxHeight: 500),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: p.toolbarBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.selectedText, width: 1.6),
        boxShadow: const [
          BoxShadow(
            color: Color(0xCC000000),
            blurRadius: 28,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                CupertinoIcons.exclamationmark_triangle_fill,
                size: 18,
                color: p.selectedText,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Overwrite Confirmation — ${check.conflictCount} Existing Target(s)',
                  style: TextStyle(
                    color: p.fileImportantText,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Destination: ${controller.pendingConflictDestDir}',
            style: TextStyle(
              color: p.semiHighlightedText,
              fontSize: 11.5,
              fontFamily: 'Menlo',
            ),
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 10),
          Flexible(
            child: Container(
              decoration: BoxDecoration(
                color: p.paneBgEven,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.dividerColor, width: 1),
              ),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: check.items.length,
                itemBuilder: (context, idx) {
                  final item = check.items[idx];
                  final srcNewer = item.srcModified > item.dstModified;
                  final dstNewer = item.dstModified > item.srcModified;
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: idx.isEven ? p.paneBgEven : p.paneBgOdd,
                      border: Border(
                        bottom: BorderSide(color: p.dividerColor, width: 0.7),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          style: TextStyle(
                            color: p.selectedText,
                            fontSize: 12.5,
                            fontFamily: 'Menlo',
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Source: ${item.isDir ? "<DIR>" : formatBytes(item.srcSize)}${srcNewer ? " (NEWER)" : ""}',
                                style: TextStyle(
                                  color: srcNewer
                                      ? p.execText
                                      : p.semiHighlightedText,
                                  fontSize: 11,
                                  fontFamily: 'Menlo',
                                  fontWeight: srcNewer
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                'Target: ${item.isDir ? "<DIR>" : formatBytes(item.dstSize)}${dstNewer ? " (NEWER)" : ""}',
                                style: TextStyle(
                                  color: dstNewer
                                      ? p.dangerColor
                                      : p.semiHighlightedText,
                                  fontSize: 11,
                                  fontFamily: 'Menlo',
                                  fontWeight: dstNewer
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: [
              if (first != null && !first.isDir)
                actionBtn(
                  label: 'Diff Content',
                  keyHint: 'D',
                  accent: p.secondaryAccent,
                  onTap: controller.openDiffForFirstConflict,
                ),
              actionBtn(
                label: 'Skip Existing',
                keyHint: '2/S',
                accent: p.codeText,
                onTap: () => controller.resolveOverwriteConflict('skip'),
              ),
              actionBtn(
                label: 'Overwrite Older',
                keyHint: '3/O',
                accent: p.execText,
                onTap: () =>
                    controller.resolveOverwriteConflict('overwrite_older'),
              ),
              actionBtn(
                label: 'Auto-Rename',
                keyHint: '4/R',
                accent: p.primaryAccent,
                onTap: () => controller.resolveOverwriteConflict('auto_rename'),
              ),
              actionBtn(
                label: 'Overwrite All',
                keyHint: '1/↵',
                accent: p.dangerColor,
                filled: true,
                onTap: () => controller.resolveOverwriteConflict('overwrite'),
              ),
              actionBtn(
                label: 'Cancel',
                keyHint: 'Esc',
                accent: p.mutedText,
                onTap: () => controller.resolveOverwriteConflict('cancel'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Total Commander `Alt+F5` Pack Files Modal (`.zip`, `.7z`, `.tar.gz`, `.tar.xz`, `.tar.bz2`, `.tar`).
class ArchivePackModal extends StatelessWidget {
  final CommanderController controller;

  const ArchivePackModal({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final count = controller.getActionTargetPaths().length;
    const formats = ['zip', '7z', 'tar.gz', 'tar.xz', 'tar.bz2', 'tar'];

    return Container(
      width: 560,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: p.toolbarBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.archiveText, width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0xBB000000),
            blurRadius: 26,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '📦 Pack $count Selected Item(s) (Alt+F5 / ⌥F5)',
            style: TextStyle(
              color: p.fileImportantText,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            children: [
              for (final fmt in formats)
                GestureDetector(
                  onTap: () => controller.setPackArchiveFormat(fmt),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: controller.packArchiveFormat == fmt
                          ? p.archiveText.withValues(alpha: 0.22)
                          : p.paneBgEven,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: controller.packArchiveFormat == fmt
                            ? p.archiveText
                            : p.dividerColor,
                        width: 1.2,
                      ),
                    ),
                    child: Text(
                      fmt.toUpperCase(),
                      style: TextStyle(
                        color: controller.packArchiveFormat == fmt
                            ? p.archiveText
                            : p.fileImportantText,
                        fontSize: 11,
                        fontFamily: 'Menlo',
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Target archive file:',
            style: TextStyle(
              color: p.semiHighlightedText,
              fontSize: 11.5,
              fontFamily: 'Menlo',
            ),
          ),
          const SizedBox(height: 6),
          CupertinoTextField(
            controller: controller.dialogTextController,
            focusNode: controller.dialogInputFocusNode,
            autofocus: true,
            style: TextStyle(
              color: p.fileImportantText,
              fontSize: 12.5,
              fontFamily: 'Menlo',
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: p.paneBgEven,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: p.archiveText, width: 1.3),
            ),
            onSubmitted: (_) => controller.confirmActiveDialog(),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              GestureDetector(
                onTap: controller.closeDialog,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: p.headerBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Cancel (Esc)',
                    style: TextStyle(color: p.fileImportantText, fontSize: 12),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: controller.confirmActiveDialog,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: p.archiveText,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Pack Archive (Enter)',
                    style: TextStyle(
                      color: p.cursorActiveText,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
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
}

/// Total Commander `Alt+F9` Unpack Archive Modal.
class ArchiveUnpackModal extends StatelessWidget {
  final CommanderController controller;

  const ArchiveUnpackModal({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final archives = controller
        .getActionTargetEntries()
        .where((e) => e.isArchive)
        .toList(growable: false);

    return Container(
      width: 540,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: p.toolbarBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.primaryAccent, width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0xBB000000),
            blurRadius: 26,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '📦 Unpack ${archives.length} Archive(s) (Alt+F9 / ⌥F9)',
            style: TextStyle(
              color: p.fileImportantText,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Extract destination folder:',
            style: TextStyle(
              color: p.semiHighlightedText,
              fontSize: 11.5,
              fontFamily: 'Menlo',
            ),
          ),
          const SizedBox(height: 6),
          CupertinoTextField(
            controller: controller.dialogTextController,
            focusNode: controller.dialogInputFocusNode,
            autofocus: true,
            style: TextStyle(
              color: p.fileImportantText,
              fontSize: 12.5,
              fontFamily: 'Menlo',
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: p.paneBgEven,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: p.primaryAccent, width: 1.3),
            ),
            onSubmitted: (_) => controller.confirmActiveDialog(),
          ),
          const SizedBox(height: 12),
          GestureDetector(
            onTap: controller.toggleUnpackEachToSubfolder,
            child: Row(
              children: [
                Icon(
                  controller.unpackEachToSubfolder
                      ? CupertinoIcons.checkmark_square_fill
                      : CupertinoIcons.square,
                  size: 16,
                  color: p.primaryAccent,
                ),
                const SizedBox(width: 7),
                Text(
                  'Unpack each archive into a separate subfolder',
                  style: TextStyle(
                    color: p.fileImportantText,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              GestureDetector(
                onTap: controller.closeDialog,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: p.headerBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Cancel (Esc)',
                    style: TextStyle(color: p.fileImportantText, fontSize: 12),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: controller.confirmActiveDialog,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: p.primaryAccent,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Unpack (Enter)',
                    style: TextStyle(
                      color: p.cursorActiveText,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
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
}

/// Permissions (`chmod`), Timestamps (`utimes`), & macOS `com.apple.quarantine` Editor (`⌘I` / `Alt+Enter`).
class AttributesPermissionsModal extends StatelessWidget {
  final CommanderController controller;

  const AttributesPermissionsModal({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final p = controller.palette;
    final info = controller.activeAttributesInfo;
    if (info == null) return const SizedBox.shrink();

    final bits = controller.editModeBits;

    Widget permToggle(String label, int mask) {
      final on = (bits & mask) != 0;
      return GestureDetector(
        onTap: () => controller.toggleAttrPermissionBit(mask),
        child: Container(
          width: 78,
          padding: const EdgeInsets.symmetric(vertical: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? p.primaryAccent.withValues(alpha: 0.22) : p.paneBgEven,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: on ? p.primaryAccent : p.dividerColor,
              width: on ? 1.3 : 1.0,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: on ? p.primaryAccent : p.mutedText,
              fontSize: 11.5,
              fontFamily: 'Menlo',
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      );
    }

    Widget roleRow(String role, int rMask, int wMask, int xMask) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(
              width: 90,
              child: Text(
                role,
                style: TextStyle(
                  color: p.fileImportantText,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            permToggle('Read (r)', rMask),
            const SizedBox(width: 8),
            permToggle('Write (w)', wMask),
            const SizedBox(width: 8),
            permToggle('Exec (x)', xMask),
          ],
        ),
      );
    }

    return Container(
      width: 560,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: p.toolbarBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.secondaryAccent, width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0xCC000000),
            blurRadius: 28,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            info.itemCount > 1
                ? '⚙ Permissions & Attributes — ${info.itemCount} Selected Items'
                : '⚙ Permissions & Attributes — ${info.primaryName}',
            style: TextStyle(
              color: p.fileImportantText,
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
            ),
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Text(
            'Path: ${info.primaryPath}  •  UID/GID: ${info.uid}:${info.gid}  •  Size: ${formatBytes(info.size)}',
            style: TextStyle(
              color: p.mutedText,
              fontSize: 11,
              fontFamily: 'Menlo',
            ),
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 12),
          roleRow('Owner (u)', 0x100, 0x080, 0x040), // 0400, 0200, 0100
          roleRow('Group (g)', 0x020, 0x010, 0x008), // 0040, 0020, 0010
          roleRow('Other (o)', 0x004, 0x002, 0x001), // 0004, 0002, 0001
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                'Octal Mode:',
                style: TextStyle(
                  color: p.semiHighlightedText,
                  fontSize: 12,
                  fontFamily: 'Menlo',
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 85,
                child: CupertinoTextField(
                  controller: controller.attrsOctalController,
                  style: TextStyle(
                    color: p.primaryAccent,
                    fontSize: 13,
                    fontFamily: 'Menlo',
                    fontWeight: FontWeight.w800,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: p.paneBgEven,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: p.primaryAccent, width: 1.2),
                  ),
                  onChanged: controller.setAttrOctalInput,
                ),
              ),
              const SizedBox(width: 16),
              if (info.isDir || info.itemCount > 1)
                GestureDetector(
                  onTap: controller.toggleAttrsRecursive,
                  child: Row(
                    children: [
                      Icon(
                        controller.attrsRecursive
                            ? CupertinoIcons.checkmark_square_fill
                            : CupertinoIcons.square,
                        size: 16,
                        color: p.secondaryAccent,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Recurse into subdirectories',
                        style: TextStyle(
                          color: p.fileImportantText,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Container(height: 1, color: p.dividerColor),
          const SizedBox(height: 12),
          Row(
            children: [
              GestureDetector(
                onTap: controller.toggleAttrsApplyMtime,
                child: Row(
                  children: [
                    Icon(
                      controller.attrsApplyMtime
                          ? CupertinoIcons.checkmark_square_fill
                          : CupertinoIcons.square,
                      size: 16,
                      color: p.execText,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Modified:',
                      style: TextStyle(
                        color: p.fileImportantText,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: CupertinoTextField(
                  controller: controller.attrsMtimeController,
                  style: TextStyle(
                    color: p.fileImportantText,
                    fontSize: 12,
                    fontFamily: 'Menlo',
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: p.paneBgEven,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: p.dividerColor, width: 1),
                  ),
                  onChanged: (_) {
                    if (!controller.attrsApplyMtime) {
                      controller.toggleAttrsApplyMtime();
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: controller.touchAttributesTimestampNow,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: p.execText.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: p.execText, width: 1),
                  ),
                  child: Text(
                    'Touch Now',
                    style: TextStyle(
                      color: p.execText,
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
          GestureDetector(
            onTap: controller.toggleAttrsClearQuarantine,
            child: Row(
              children: [
                Icon(
                  controller.attrsClearQuarantine
                      ? CupertinoIcons.checkmark_square_fill
                      : CupertinoIcons.square,
                  size: 16,
                  color: p.selectedText,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    info.hasQuarantine
                        ? 'Remove macOS Gatekeeper Quarantine (com.apple.quarantine detected)'
                        : 'Clear com.apple.quarantine extended attribute (${info.xattrs.length} xattr)',
                    style: TextStyle(
                      color: info.hasQuarantine
                          ? p.selectedText
                          : p.semiHighlightedText,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              GestureDetector(
                onTap: controller.closeDialog,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: p.headerBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Cancel (Esc)',
                    style: TextStyle(color: p.fileImportantText, fontSize: 12),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: controller.applyAttributesChanges,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: p.secondaryAccent,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Apply Attributes (Enter)',
                    style: TextStyle(
                      color: p.cursorActiveText,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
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
}

/// Streaming CRC32 / MD5 / SHA-1 / SHA-256 Compute & Manifest Verification Modal (`⇧⌘K`).
class ChecksumModal extends StatefulWidget {
  final CommanderController controller;

  const ChecksumModal({super.key, required this.controller});

  @override
  State<ChecksumModal> createState() => _ChecksumModalState();
}

class _ChecksumModalState extends State<ChecksumModal> {
  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final p = ctrl.palette;
    final verify = ctrl.activeChecksumVerify;
    final batch = ctrl.activeChecksumBatch;

    return Container(
      width: 760,
      constraints: const BoxConstraints(maxHeight: 600),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: p.toolbarBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.primaryAccent, width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0xCC000000),
            blurRadius: 30,
            offset: Offset(0, 14),
          ),
        ],
      ),
      child: verify != null
          ? _buildVerifyView(ctrl, p, verify)
          : _buildComputeView(ctrl, p, batch),
    );
  }

  Widget _buildComputeView(
    CommanderController ctrl,
    TcThemePalette p,
    ChecksumBatchResultModel? batch,
  ) {
    if (batch == null) return const SizedBox.shrink();
    final expected = ctrl.checksumExpectedController.text.trim().toLowerCase();

    bool? matchesExpected;
    if (expected.isNotEmpty) {
      matchesExpected = batch.items.any(
        (it) =>
            it.crc32 == expected ||
            it.md5 == expected ||
            it.sha1 == expected ||
            it.sha256 == expected,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(CupertinoIcons.shield_fill, size: 17, color: p.primaryAccent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Checksums (CRC32 • MD5 • SHA-1 • SHA-256) — ${batch.items.length} File(s)',
                style: TextStyle(
                  color: p.fileImportantText,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            _btn(p, 'Close (Esc)', p.dangerColor, ctrl.closeDialog, fill: true),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: CupertinoTextField(
                controller: ctrl.checksumExpectedController,
                placeholder:
                    'Paste expected SHA-256 / SHA-1 / MD5 / CRC32 hash here to verify…',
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
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: p.paneBgEven,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: matchesExpected == null
                        ? p.dividerColor
                        : (matchesExpected ? p.execText : p.dangerColor),
                    width: 1.3,
                  ),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            if (matchesExpected != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: (matchesExpected ? p.execText : p.dangerColor)
                      .withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: matchesExpected ? p.execText : p.dangerColor,
                    width: 1.2,
                  ),
                ),
                child: Text(
                  matchesExpected ? '✓ HASH MATCH' : '✗ MISMATCH',
                  style: TextStyle(
                    color: matchesExpected ? p.execText : p.dangerColor,
                    fontSize: 11.5,
                    fontFamily: 'Menlo',
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: batch.items.length,
            itemBuilder: (context, idx) {
              final item = batch.items[idx];
              return Container(
                margin: const EdgeInsets.symmetric(vertical: 4),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.paneBgEven,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: p.dividerColor, width: 1),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item.name}  (${formatBytes(item.size)})',
                      style: TextStyle(
                        color: p.primaryAccent,
                        fontSize: 12.5,
                        fontFamily: 'Menlo',
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (item.error != null)
                      Text(
                        item.error!,
                        style: TextStyle(color: p.dangerColor, fontSize: 11.5),
                      )
                    else ...[
                      const SizedBox(height: 5),
                      _hashLine(p, 'SHA256', item.sha256, expected),
                      _hashLine(p, 'SHA1  ', item.sha1, expected),
                      _hashLine(p, 'MD5   ', item.md5, expected),
                      _hashLine(p, 'CRC32 ', item.crc32, expected),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          alignment: WrapAlignment.end,
          children: [
            _btn(
              p,
              '💾 Save .sha256',
              p.primaryAccent,
              () => ctrl.saveChecksumManifestFile('sha256'),
            ),
            _btn(
              p,
              '💾 Save .md5',
              p.codeText,
              () => ctrl.saveChecksumManifestFile('md5'),
            ),
            _btn(
              p,
              '💾 Save .sfv',
              p.archiveText,
              () => ctrl.saveChecksumManifestFile('sfv'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _hashLine(
    TcThemePalette p,
    String algo,
    String hash,
    String expected,
  ) {
    final hit = expected.isNotEmpty && expected == hash.toLowerCase();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Text(
            '$algo: ',
            style: TextStyle(
              color: p.mutedText,
              fontSize: 11,
              fontFamily: 'Menlo',
              fontWeight: FontWeight.w700,
            ),
          ),
          Expanded(
            child: Text(
              hash,
              style: TextStyle(
                color: hit ? p.execText : p.fileImportantText,
                fontSize: 11,
                fontFamily: 'Menlo',
                fontWeight: hit ? FontWeight.w800 : FontWeight.w400,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          GestureDetector(
            onTap: () => Clipboard.setData(ClipboardData(text: hash)),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: p.headerBg,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: p.dividerColor, width: 1),
              ),
              child: Text(
                'Copy',
                style: TextStyle(
                  color: p.primaryAccent,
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

  Widget _buildVerifyView(
    CommanderController ctrl,
    TcThemePalette p,
    ChecksumVerifyResultModel verify,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              CupertinoIcons.checkmark_shield_fill,
              size: 18,
              color: verify.mismatchCount == 0 && verify.missingCount == 0
                  ? p.execText
                  : p.dangerColor,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Verify Checksum File — ${verify.okCount} OK, ${verify.mismatchCount} Mismatch, ${verify.missingCount} Missing',
                style: TextStyle(
                  color: p.fileImportantText,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            _btn(p, 'Close (Esc)', p.dangerColor, ctrl.closeDialog, fill: true),
          ],
        ),
        const SizedBox(height: 10),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: verify.items.length,
            itemBuilder: (context, idx) {
              final it = verify.items[idx];
              final col = it.status == 'ok'
                  ? p.execText
                  : it.status == 'mismatch'
                  ? p.dangerColor
                  : p.selectedText;
              final badge = it.status == 'ok'
                  ? '✓ OK'
                  : it.status == 'mismatch'
                  ? '✗ MISMATCH'
                  : '⚠ MISSING';
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                color: idx.isEven ? p.paneBgEven : p.paneBgOdd,
                child: Row(
                  children: [
                    SizedBox(
                      width: 95,
                      child: Text(
                        badge,
                        style: TextStyle(
                          color: col,
                          fontSize: 11,
                          fontFamily: 'Menlo',
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 66,
                      child: Text(
                        it.algorithm,
                        style: TextStyle(
                          color: p.mutedText,
                          fontSize: 11,
                          fontFamily: 'Menlo',
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        it.fileName,
                        style: TextStyle(
                          color: p.fileImportantText,
                          fontSize: 11.5,
                          fontFamily: 'Menlo',
                          fontWeight: FontWeight.w700,
                        ),
                        overflow: TextOverflow.ellipsis,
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

  Widget _btn(
    TcThemePalette p,
    String label,
    Color accent,
    VoidCallback onTap, {
    bool fill = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: fill ? accent : accent.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: accent, width: 1),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: fill ? const Color(0xFFFFFFFF) : accent,
            fontSize: 11,
            fontFamily: 'Menlo',
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}
