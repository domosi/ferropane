enum UiFrameworkMode {
  macos('macos', 'macOS Desktop UI'),
  material3('material3', 'Material 3 UI');

  final String key;
  final String label;
  const UiFrameworkMode(this.key, this.label);

  static UiFrameworkMode fromKey(String? key) {
    if (key == 'material3') return UiFrameworkMode.material3;
    return UiFrameworkMode.macos;
  }
}

enum SortField {
  name(0, 'Name'),
  extension(1, 'Ext'),
  size(2, 'Size'),
  modified(3, 'Date');

  final int code;
  final String label;
  const SortField(this.code, this.label);

  static SortField fromCode(int code) {
    for (final f in SortField.values) {
      if (f.code == code) return f;
    }
    return SortField.name;
  }
}

class DirEntryModel {
  final String name;
  final String stem;
  final String ext;
  final String fullPath;
  final String relPath;
  final int depth;
  final bool hasChildren;
  final bool isExpanded;
  final bool isLastSibling;
  final List<bool> treeGuides;
  final int size;
  final bool sizeCalculated;
  final int modifiedSec;
  final bool isDir;
  final bool isParent;
  final bool isSymlink;
  final bool isHidden;
  final String permissions;
  final bool selected;

  const DirEntryModel({
    required this.name,
    required this.stem,
    required this.ext,
    required this.fullPath,
    this.relPath = '',
    this.depth = 0,
    this.hasChildren = false,
    this.isExpanded = false,
    this.isLastSibling = false,
    this.treeGuides = const [],
    required this.size,
    required this.sizeCalculated,
    required this.modifiedSec,
    required this.isDir,
    required this.isParent,
    required this.isSymlink,
    required this.isHidden,
    required this.permissions,
    required this.selected,
  });

  factory DirEntryModel.fromJson(Map<String, dynamic> json) {
    final name = json['name'] as String? ?? '';
    final rawGuides = json['tree_guides'] as List<dynamic>?;
    return DirEntryModel(
      name: name,
      stem: json['stem'] as String? ?? '',
      ext: json['ext'] as String? ?? '',
      fullPath: json['full_path'] as String? ?? '',
      relPath: json['rel_path'] as String? ?? name,
      depth: (json['depth'] as num?)?.toInt() ?? 0,
      hasChildren: json['has_children'] as bool? ?? false,
      isExpanded: json['is_expanded'] as bool? ?? false,
      isLastSibling: json['is_last_sibling'] as bool? ?? false,
      treeGuides: rawGuides == null
          ? const []
          : rawGuides.map((e) => e == true).toList(growable: false),
      size: (json['size'] as num?)?.toInt() ?? 0,
      sizeCalculated: json['size_calculated'] as bool? ?? false,
      modifiedSec: (json['modified_sec'] as num?)?.toInt() ?? 0,
      isDir: json['is_dir'] as bool? ?? false,
      isParent: json['is_parent'] as bool? ?? false,
      isSymlink: json['is_symlink'] as bool? ?? false,
      isHidden: json['is_hidden'] as bool? ?? false,
      permissions: json['permissions'] as String? ?? '----------',
      selected: json['selected'] as bool? ?? false,
    );
  }

  String get displaySize {
    if (isParent) return '<UP--DIR>';
    if (isAppBundle) return '<APP>';
    if (isDir && !sizeCalculated) return '<DIR>';
    return formatBytes(size);
  }

  bool get isAppBundle {
    return isDir && !isParent && name.toLowerCase().endsWith('.app');
  }

  bool get isArchive {
    if (isDir || isParent) return false;
    final lower = name.toLowerCase();
    return lower.endsWith('.zip') ||
        lower.endsWith('.7z') ||
        lower.endsWith('.tar.gz') ||
        lower.endsWith('.tgz') ||
        lower.endsWith('.tar') ||
        lower.endsWith('.tar.bz2') ||
        lower.endsWith('.tbz2') ||
        lower.endsWith('.tar.xz') ||
        lower.endsWith('.txz') ||
        lower.endsWith('.xar');
  }

  String get archiveBaseName {
    final lower = name.toLowerCase();
    for (final suffix in [
      '.tar.gz',
      '.tar.bz2',
      '.tar.xz',
      '.tgz',
      '.tbz2',
      '.txz',
      '.zip',
      '.7z',
      '.tar',
      '.xar',
    ]) {
      if (lower.endsWith(suffix) && name.length > suffix.length) {
        final raw = name.substring(0, name.length - suffix.length);
        return raw.contains('/') ? raw.split('/').last : raw;
      }
    }
    return stem.contains('/') ? stem.split('/').last : stem;
  }

  bool get isChecksumManifest {
    if (isDir || isParent) return false;
    final lowerExt = ext.toLowerCase();
    return const {'sha256', 'sha1', 'md5', 'sfv'}.contains(lowerExt);
  }

  bool get isImageFile {
    if (isDir || isParent) return false;
    final lowerExt = ext.toLowerCase();
    return const {
      'png',
      'jpg',
      'jpeg',
      'gif',
      'webp',
      'bmp',
      'ico',
    }.contains(lowerExt);
  }

  bool get isDiskImage {
    return !isDir && !isParent && ext.toLowerCase() == 'dmg';
  }

  bool get isPkgInstaller {
    return !isParent && ext.toLowerCase() == 'pkg';
  }

  bool get isExecutableScript {
    if (isDir || isParent) return false;
    final lowerExt = ext.toLowerCase();
    if (const {'sh', 'zsh', 'command', 'bash'}.contains(lowerExt)) {
      return true;
    }
    if (permissions.contains('x') &&
        !isArchive &&
        !isDiskImage &&
        !isChecksumManifest &&
        !const {
          'txt',
          'md',
          'json',
          'yaml',
          'yml',
          'xml',
          'html',
          'css',
          'js',
          'ts',
          'dart',
          'rs',
          'c',
          'cpp',
          'h',
          'png',
          'jpg',
          'jpeg',
          'gif',
          'webp',
          'svg',
          'pdf',
          'mp3',
          'mp4',
          'mov',
          'wav',
          'dmg',
          'pkg',
        }.contains(lowerExt)) {
      return true;
    }
    return false;
  }

  String get typeBadge {
    if (isParent) return 'Parent';
    if (isAppBundle) return 'APP';
    if (isDir) return 'Folder';
    if (ext.isNotEmpty) {
      final upper = ext.toUpperCase();
      return upper.length > 6 ? upper.substring(0, 6) : upper;
    }
    if (isExecutableScript) return 'EXEC';
    if (isSymlink) return 'LINK';
    return 'File';
  }

  String get displayDate {
    if (isParent || modifiedSec <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(modifiedSec * 1000);
    final now = DateTime.now();
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');

    final today = DateTime(now.year, now.month, now.day);
    final fileDay = DateTime(dt.year, dt.month, dt.day);
    final diffDays = today.difference(fileDay).inDays;

    if (diffDays == 0) {
      return 'Today $hh:$mm';
    }
    if (diffDays == 1) {
      return 'Yesterday $hh:$mm';
    }
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final mName = months[(dt.month - 1).clamp(0, 11)];
    if (dt.year == now.year) {
      return '$mName ${dt.day}, $hh:$mm';
    }
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  bool get isModifiedToday {
    if (isParent || modifiedSec <= 0) return false;
    final dt = DateTime.fromMillisecondsSinceEpoch(modifiedSec * 1000);
    final now = DateTime.now();
    return dt.year == now.year && dt.month == now.month && dt.day == now.day;
  }

  bool get isModifiedYesterday {
    if (isParent || modifiedSec <= 0) return false;
    final dt = DateTime.fromMillisecondsSinceEpoch(modifiedSec * 1000);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final fileDay = DateTime(dt.year, dt.month, dt.day);
    return today.difference(fileDay).inDays == 1;
  }
}

class PaneSummaryModel {
  final String currentPath;
  final int totalRows;
  final int totalFiles;
  final int totalDirs;
  final int selectedFiles;
  final int selectedDirs;
  final int selectedBytes;
  final int totalBytes;
  final int volumeFreeBytes;
  final int volumeTotalBytes;
  final SortField sortField;
  final bool sortAscending;
  final bool showHidden;
  final int maxDepth;
  final bool branchView;
  final String? virtualTitle;
  final bool treeTruncated;
  final String filterQuery;
  final String? errorMessage;

  const PaneSummaryModel({
    required this.currentPath,
    required this.totalRows,
    required this.totalFiles,
    required this.totalDirs,
    required this.selectedFiles,
    required this.selectedDirs,
    required this.selectedBytes,
    required this.totalBytes,
    required this.volumeFreeBytes,
    required this.volumeTotalBytes,
    required this.sortField,
    required this.sortAscending,
    required this.showHidden,
    this.maxDepth = 0,
    this.branchView = false,
    this.virtualTitle,
    this.treeTruncated = false,
    required this.filterQuery,
    this.errorMessage,
  });

  bool get isVirtualFeed => virtualTitle != null && virtualTitle!.isNotEmpty;

  factory PaneSummaryModel.empty(String path) => PaneSummaryModel(
    currentPath: path,
    totalRows: 0,
    totalFiles: 0,
    totalDirs: 0,
    selectedFiles: 0,
    selectedDirs: 0,
    selectedBytes: 0,
    totalBytes: 0,
    volumeFreeBytes: 0,
    volumeTotalBytes: 0,
    sortField: SortField.name,
    sortAscending: true,
    showHidden: false,
    maxDepth: 0,
    branchView: false,
    treeTruncated: false,
    filterQuery: '',
  );

  factory PaneSummaryModel.fromJson(Map<String, dynamic> json) {
    return PaneSummaryModel(
      currentPath: json['current_path'] as String? ?? '/',
      totalRows: (json['total_rows'] as num?)?.toInt() ?? 0,
      totalFiles: (json['total_files'] as num?)?.toInt() ?? 0,
      totalDirs: (json['total_dirs'] as num?)?.toInt() ?? 0,
      selectedFiles: (json['selected_files'] as num?)?.toInt() ?? 0,
      selectedDirs: (json['selected_dirs'] as num?)?.toInt() ?? 0,
      selectedBytes: (json['selected_bytes'] as num?)?.toInt() ?? 0,
      totalBytes: (json['total_bytes'] as num?)?.toInt() ?? 0,
      volumeFreeBytes: (json['volume_free_bytes'] as num?)?.toInt() ?? 0,
      volumeTotalBytes: (json['volume_total_bytes'] as num?)?.toInt() ?? 0,
      sortField: SortField.fromCode((json['sort_field'] as num?)?.toInt() ?? 0),
      sortAscending: json['sort_ascending'] as bool? ?? true,
      showHidden: json['show_hidden'] as bool? ?? false,
      maxDepth: (json['max_depth'] as num?)?.toInt() ?? 0,
      branchView: json['branch_view'] as bool? ?? false,
      virtualTitle: json['virtual_title'] as String?,
      treeTruncated: json['tree_truncated'] as bool? ?? false,
      filterQuery: json['filter_query'] as String? ?? '',
      errorMessage: json['error_message'] as String?,
    );
  }
}

class FileOpResultModel {
  final bool ok;
  final int processedCount;
  final int skippedCount;
  final String message;

  const FileOpResultModel({
    required this.ok,
    required this.processedCount,
    this.skippedCount = 0,
    required this.message,
  });

  factory FileOpResultModel.fromJson(Map<String, dynamic> json) {
    return FileOpResultModel(
      ok: json['ok'] as bool? ?? false,
      processedCount: (json['processed_count'] as num?)?.toInt() ?? 0,
      skippedCount: (json['skipped_count'] as num?)?.toInt() ?? 0,
      message: json['message'] as String? ?? '',
    );
  }
}

class CreateFileResultModel {
  final bool ok;
  final bool createdNew;
  final String fullPath;
  final String message;

  const CreateFileResultModel({
    required this.ok,
    required this.createdNew,
    required this.fullPath,
    required this.message,
  });

  factory CreateFileResultModel.fromJson(Map<String, dynamic> json) {
    return CreateFileResultModel(
      ok: json['ok'] as bool? ?? false,
      createdNew: json['created_new'] as bool? ?? false,
      fullPath: json['full_path'] as String? ?? '',
      message: json['message'] as String? ?? '',
    );
  }
}

class FileConflictItemModel {
  final String srcPath;
  final String dstPath;
  final String name;
  final bool isDir;
  final int srcSize;
  final int dstSize;
  final int srcModified;
  final int dstModified;

  const FileConflictItemModel({
    required this.srcPath,
    required this.dstPath,
    required this.name,
    required this.isDir,
    required this.srcSize,
    required this.dstSize,
    required this.srcModified,
    required this.dstModified,
  });

  bool get isSourceNewer => srcModified > dstModified;

  factory FileConflictItemModel.fromJson(Map<String, dynamic> json) {
    return FileConflictItemModel(
      srcPath: json['src_path'] as String? ?? '',
      dstPath: json['dst_path'] as String? ?? '',
      name: json['name'] as String? ?? '',
      isDir: json['is_dir'] as bool? ?? false,
      srcSize: (json['src_size'] as num?)?.toInt() ?? 0,
      dstSize: (json['dst_size'] as num?)?.toInt() ?? 0,
      srcModified: (json['src_modified'] as num?)?.toInt() ?? 0,
      dstModified: (json['dst_modified'] as num?)?.toInt() ?? 0,
    );
  }
}

class ConflictCheckResultModel {
  final bool hasConflicts;
  final int conflictCount;
  final int totalSources;
  final int totalBytes;
  final List<FileConflictItemModel> items;

  const ConflictCheckResultModel({
    required this.hasConflicts,
    required this.conflictCount,
    required this.totalSources,
    required this.totalBytes,
    required this.items,
  });

  factory ConflictCheckResultModel.fromJson(Map<String, dynamic> json) {
    final raw = json['items'] as List<dynamic>? ?? const [];
    return ConflictCheckResultModel(
      hasConflicts: json['has_conflicts'] as bool? ?? false,
      conflictCount: (json['conflict_count'] as num?)?.toInt() ?? 0,
      totalSources: (json['total_sources'] as num?)?.toInt() ?? 0,
      totalBytes: (json['total_bytes'] as num?)?.toInt() ?? 0,
      items: raw
          .map((e) => FileConflictItemModel.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
    );
  }
}

class TransferJobModel {
  final int jobId;
  final String opKind;
  final String status;
  final String currentItem;
  final String destDir;
  final int processedItems;
  final int totalItems;
  final int processedBytes;
  final int totalBytes;
  final String message;

  const TransferJobModel({
    required this.jobId,
    required this.opKind,
    required this.status,
    required this.currentItem,
    required this.destDir,
    required this.processedItems,
    required this.totalItems,
    required this.processedBytes,
    required this.totalBytes,
    required this.message,
  });

  double get progressFraction {
    if (totalBytes > 0) {
      return (processedBytes / totalBytes).clamp(0.0, 1.0);
    }
    if (totalItems > 0) {
      return (processedItems / totalItems).clamp(0.0, 1.0);
    }
    return 0.0;
  }

  factory TransferJobModel.fromJson(Map<String, dynamic> json) {
    return TransferJobModel(
      jobId: (json['job_id'] as num?)?.toInt() ?? 0,
      opKind: json['op_kind'] as String? ?? 'copy',
      status: json['status'] as String? ?? 'queued',
      currentItem: json['current_item'] as String? ?? '',
      destDir: json['dest_dir'] as String? ?? '',
      processedItems: (json['processed_items'] as num?)?.toInt() ?? 0,
      totalItems: (json['total_items'] as num?)?.toInt() ?? 0,
      processedBytes: (json['processed_bytes'] as num?)?.toInt() ?? 0,
      totalBytes: (json['total_bytes'] as num?)?.toInt() ?? 0,
      message: json['message'] as String? ?? '',
    );
  }
}

class TransferQueueStatusModel {
  final TransferJobModel? activeJob;
  final List<TransferJobModel> queuedJobs;
  final List<TransferJobModel> recentFinished;
  final int completedEpoch;

  const TransferQueueStatusModel({
    this.activeJob,
    this.queuedJobs = const [],
    this.recentFinished = const [],
    this.completedEpoch = 0,
  });

  bool get hasActiveOrQueued => activeJob != null || queuedJobs.isNotEmpty;

  factory TransferQueueStatusModel.fromJson(Map<String, dynamic> json) {
    final activeRaw = json['active_job'] as Map<String, dynamic>?;
    final qRaw = json['queued_jobs'] as List<dynamic>? ?? const [];
    final fRaw = json['recent_finished'] as List<dynamic>? ?? const [];
    return TransferQueueStatusModel(
      activeJob: activeRaw != null ? TransferJobModel.fromJson(activeRaw) : null,
      queuedJobs: qRaw
          .map((e) => TransferJobModel.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      recentFinished: fRaw
          .map((e) => TransferJobModel.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      completedEpoch: (json['completed_epoch'] as num?)?.toInt() ?? 0,
    );
  }
}

class ListerSliceModel {
  final bool ok;
  final String filePath;
  final int fileSize;
  final int offset;
  final int length;
  final bool isBinary;
  final String mode;
  final String encoding;
  final String content;
  final String? error;

  const ListerSliceModel({
    required this.ok,
    required this.filePath,
    required this.fileSize,
    required this.offset,
    required this.length,
    required this.isBinary,
    required this.mode,
    this.encoding = 'utf8',
    required this.content,
    this.error,
  });

  factory ListerSliceModel.fromJson(Map<String, dynamic> json) {
    return ListerSliceModel(
      ok: json['ok'] as bool? ?? false,
      filePath: json['file_path'] as String? ?? '',
      fileSize: (json['file_size'] as num?)?.toInt() ?? 0,
      offset: (json['offset'] as num?)?.toInt() ?? 0,
      length: (json['length'] as num?)?.toInt() ?? 0,
      isBinary: json['is_binary'] as bool? ?? false,
      mode: json['mode'] as String? ?? 'text',
      encoding: json['encoding'] as String? ?? 'utf8',
      content: json['content'] as String? ?? '',
      error: json['error'] as String?,
    );
  }
}

class ListerSearchResultModel {
  final bool ok;
  final bool found;
  final int matchOffset;
  final int matchLength;
  final String? error;

  const ListerSearchResultModel({
    required this.ok,
    required this.found,
    required this.matchOffset,
    required this.matchLength,
    this.error,
  });

  factory ListerSearchResultModel.fromJson(Map<String, dynamic> json) {
    return ListerSearchResultModel(
      ok: json['ok'] as bool? ?? false,
      found: json['found'] as bool? ?? false,
      matchOffset: (json['match_offset'] as num?)?.toInt() ?? 0,
      matchLength: (json['match_length'] as num?)?.toInt() ?? 0,
      error: json['error'] as String?,
    );
  }
}

class CompareEntryModel {
  final String relPath;
  final bool isDir;
  final String status; // "only_left", "only_right", "different", "identical"
  final String newerSide; // "left", "right", "same"
  final int leftSize;
  final int rightSize;
  final int leftModified;
  final int rightModified;

  const CompareEntryModel({
    required this.relPath,
    required this.isDir,
    required this.status,
    required this.newerSide,
    required this.leftSize,
    required this.rightSize,
    required this.leftModified,
    required this.rightModified,
  });

  factory CompareEntryModel.fromJson(Map<String, dynamic> json) {
    return CompareEntryModel(
      relPath: json['rel_path'] as String? ?? '',
      isDir: json['is_dir'] as bool? ?? false,
      status: json['status'] as String? ?? 'identical',
      newerSide: json['newer_side'] as String? ?? 'same',
      leftSize: (json['left_size'] as num?)?.toInt() ?? 0,
      rightSize: (json['right_size'] as num?)?.toInt() ?? 0,
      leftModified: (json['left_modified'] as num?)?.toInt() ?? 0,
      rightModified: (json['right_modified'] as num?)?.toInt() ?? 0,
    );
  }
}

class DirCompareResultModel {
  final bool ok;
  final String leftRoot;
  final String rightRoot;
  final bool compareContent;
  final bool truncated;
  final int onlyLeftCount;
  final int onlyRightCount;
  final int differentCount;
  final int identicalCount;
  final List<CompareEntryModel> items;
  final String? error;

  const DirCompareResultModel({
    required this.ok,
    required this.leftRoot,
    required this.rightRoot,
    required this.compareContent,
    this.truncated = false,
    required this.onlyLeftCount,
    required this.onlyRightCount,
    required this.differentCount,
    required this.identicalCount,
    required this.items,
    this.error,
  });

  factory DirCompareResultModel.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List<dynamic>? ?? const [];
    return DirCompareResultModel(
      ok: json['ok'] as bool? ?? false,
      leftRoot: json['left_root'] as String? ?? '',
      rightRoot: json['right_root'] as String? ?? '',
      compareContent: json['compare_content'] as bool? ?? false,
      truncated: json['truncated'] as bool? ?? false,
      onlyLeftCount: (json['only_left_count'] as num?)?.toInt() ?? 0,
      onlyRightCount: (json['only_right_count'] as num?)?.toInt() ?? 0,
      differentCount: (json['different_count'] as num?)?.toInt() ?? 0,
      identicalCount: (json['identical_count'] as num?)?.toInt() ?? 0,
      items: rawItems
          .map((e) => CompareEntryModel.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      error: json['error'] as String?,
    );
  }
}

class DiffRowModel {
  final String kind; // "equal", "modified", "only_left", "only_right"
  final int leftLineNo;
  final int rightLineNo;
  final String leftText;
  final String rightText;

  const DiffRowModel({
    required this.kind,
    required this.leftLineNo,
    required this.rightLineNo,
    required this.leftText,
    required this.rightText,
  });

  factory DiffRowModel.fromJson(Map<String, dynamic> json) {
    return DiffRowModel(
      kind: json['kind'] as String? ?? 'equal',
      leftLineNo: (json['left_line_no'] as num?)?.toInt() ?? 0,
      rightLineNo: (json['right_line_no'] as num?)?.toInt() ?? 0,
      leftText: json['left_text'] as String? ?? '',
      rightText: json['right_text'] as String? ?? '',
    );
  }
}

class FileContentDiffResultModel {
  final bool ok;
  final String leftPath;
  final String rightPath;
  final int leftSize;
  final int rightSize;
  final bool isBinary;
  final bool identical;
  final int diffBlockCount;
  final List<int> diffRowIndices;
  final bool truncated;
  final List<DiffRowModel> rows;
  final String? error;

  const FileContentDiffResultModel({
    required this.ok,
    required this.leftPath,
    required this.rightPath,
    required this.leftSize,
    required this.rightSize,
    required this.isBinary,
    required this.identical,
    required this.diffBlockCount,
    required this.diffRowIndices,
    required this.truncated,
    required this.rows,
    this.error,
  });

  factory FileContentDiffResultModel.fromJson(Map<String, dynamic> json) {
    final rawRows = json['rows'] as List<dynamic>? ?? const [];
    final rawIndices = json['diff_row_indices'] as List<dynamic>? ?? const [];
    return FileContentDiffResultModel(
      ok: json['ok'] as bool? ?? false,
      leftPath: json['left_path'] as String? ?? '',
      rightPath: json['right_path'] as String? ?? '',
      leftSize: (json['left_size'] as num?)?.toInt() ?? 0,
      rightSize: (json['right_size'] as num?)?.toInt() ?? 0,
      isBinary: json['is_binary'] as bool? ?? false,
      identical: json['identical'] as bool? ?? false,
      diffBlockCount: (json['diff_block_count'] as num?)?.toInt() ?? 0,
      diffRowIndices: rawIndices
          .map((e) => (e as num).toInt())
          .toList(growable: false),
      truncated: json['truncated'] as bool? ?? false,
      rows: rawRows
          .map((e) => DiffRowModel.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      error: json['error'] as String?,
    );
  }
}

class ArchiveMemberModel {
  final String path;
  final bool isDir;
  final int size;
  final String permissions;

  const ArchiveMemberModel({
    required this.path,
    required this.isDir,
    required this.size,
    required this.permissions,
  });

  factory ArchiveMemberModel.fromJson(Map<String, dynamic> json) {
    return ArchiveMemberModel(
      path: json['path'] as String? ?? '',
      isDir: json['is_dir'] as bool? ?? false,
      size: (json['size'] as num?)?.toInt() ?? 0,
      permissions: json['permissions'] as String? ?? '',
    );
  }
}

class ArchiveInspectResultModel {
  final bool ok;
  final String archivePath;
  final int totalEntries;
  final int totalFiles;
  final int totalDirs;
  final int totalUnpackedBytes;
  final bool truncated;
  final List<ArchiveMemberModel> entries;
  final String? error;

  const ArchiveInspectResultModel({
    required this.ok,
    required this.archivePath,
    required this.totalEntries,
    required this.totalFiles,
    required this.totalDirs,
    required this.totalUnpackedBytes,
    required this.truncated,
    required this.entries,
    this.error,
  });

  factory ArchiveInspectResultModel.fromJson(Map<String, dynamic> json) {
    final raw = json['entries'] as List<dynamic>? ?? const [];
    return ArchiveInspectResultModel(
      ok: json['ok'] as bool? ?? false,
      archivePath: json['archive_path'] as String? ?? '',
      totalEntries: (json['total_entries'] as num?)?.toInt() ?? 0,
      totalFiles: (json['total_files'] as num?)?.toInt() ?? 0,
      totalDirs: (json['total_dirs'] as num?)?.toInt() ?? 0,
      totalUnpackedBytes: (json['total_unpacked_bytes'] as num?)?.toInt() ?? 0,
      truncated: json['truncated'] as bool? ?? false,
      entries: raw
          .map((e) => ArchiveMemberModel.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      error: json['error'] as String?,
    );
  }
}

class ArchiveOpResultModel {
  final bool ok;
  final String archivePath;
  final String destPath;
  final String message;

  const ArchiveOpResultModel({
    required this.ok,
    required this.archivePath,
    required this.destPath,
    required this.message,
  });

  factory ArchiveOpResultModel.fromJson(Map<String, dynamic> json) {
    return ArchiveOpResultModel(
      ok: json['ok'] as bool? ?? false,
      archivePath: json['archive_path'] as String? ?? '',
      destPath: json['dest_path'] as String? ?? '',
      message: json['message'] as String? ?? '',
    );
  }
}

class FileAttributesModel {
  final bool ok;
  final int itemCount;
  final String primaryPath;
  final String primaryName;
  final bool isDir;
  final bool isSymlink;
  final int modeBits;
  final String modeOctal;
  final String modeSymbolic;
  final int uid;
  final int gid;
  final int size;
  final int modifiedSec;
  final bool hasQuarantine;
  final List<String> xattrs;
  final String? error;

  const FileAttributesModel({
    required this.ok,
    required this.itemCount,
    required this.primaryPath,
    required this.primaryName,
    required this.isDir,
    required this.isSymlink,
    required this.modeBits,
    required this.modeOctal,
    required this.modeSymbolic,
    required this.uid,
    required this.gid,
    required this.size,
    required this.modifiedSec,
    required this.hasQuarantine,
    required this.xattrs,
    this.error,
  });

  factory FileAttributesModel.fromJson(Map<String, dynamic> json) {
    final rawX = json['xattrs'] as List<dynamic>? ?? const [];
    return FileAttributesModel(
      ok: json['ok'] as bool? ?? false,
      itemCount: (json['item_count'] as num?)?.toInt() ?? 0,
      primaryPath: json['primary_path'] as String? ?? '',
      primaryName: json['primary_name'] as String? ?? '',
      isDir: json['is_dir'] as bool? ?? false,
      isSymlink: json['is_symlink'] as bool? ?? false,
      modeBits: (json['mode_bits'] as num?)?.toInt() ?? 0,
      modeOctal: json['mode_octal'] as String? ?? '644',
      modeSymbolic: json['mode_symbolic'] as String? ?? '----------',
      uid: (json['uid'] as num?)?.toInt() ?? 0,
      gid: (json['gid'] as num?)?.toInt() ?? 0,
      size: (json['size'] as num?)?.toInt() ?? 0,
      modifiedSec: (json['modified_sec'] as num?)?.toInt() ?? 0,
      hasQuarantine: json['has_quarantine'] as bool? ?? false,
      xattrs: rawX.map((e) => e.toString()).toList(growable: false),
      error: json['error'] as String?,
    );
  }
}

class FileChecksumItemModel {
  final String path;
  final String name;
  final int size;
  final String crc32;
  final String md5;
  final String sha1;
  final String sha256;
  final String? error;

  const FileChecksumItemModel({
    required this.path,
    required this.name,
    required this.size,
    required this.crc32,
    required this.md5,
    required this.sha1,
    required this.sha256,
    this.error,
  });

  factory FileChecksumItemModel.fromJson(Map<String, dynamic> json) {
    return FileChecksumItemModel(
      path: json['path'] as String? ?? '',
      name: json['name'] as String? ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
      crc32: json['crc32'] as String? ?? '',
      md5: json['md5'] as String? ?? '',
      sha1: json['sha1'] as String? ?? '',
      sha256: json['sha256'] as String? ?? '',
      error: json['error'] as String?,
    );
  }
}

class ChecksumBatchResultModel {
  final bool ok;
  final List<FileChecksumItemModel> items;
  final String sha256Manifest;
  final String md5Manifest;
  final String sfvManifest;
  final String? error;

  const ChecksumBatchResultModel({
    required this.ok,
    required this.items,
    required this.sha256Manifest,
    required this.md5Manifest,
    required this.sfvManifest,
    this.error,
  });

  factory ChecksumBatchResultModel.fromJson(Map<String, dynamic> json) {
    final raw = json['items'] as List<dynamic>? ?? const [];
    return ChecksumBatchResultModel(
      ok: json['ok'] as bool? ?? false,
      items: raw
          .map((e) => FileChecksumItemModel.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      sha256Manifest: json['sha256_manifest'] as String? ?? '',
      md5Manifest: json['md5_manifest'] as String? ?? '',
      sfvManifest: json['sfv_manifest'] as String? ?? '',
      error: json['error'] as String?,
    );
  }
}

class ChecksumVerifyItemModel {
  final String fileName;
  final String algorithm;
  final String expectedHash;
  final String actualHash;
  final String status; // "ok", "mismatch", "missing"

  const ChecksumVerifyItemModel({
    required this.fileName,
    required this.algorithm,
    required this.expectedHash,
    required this.actualHash,
    required this.status,
  });

  factory ChecksumVerifyItemModel.fromJson(Map<String, dynamic> json) {
    return ChecksumVerifyItemModel(
      fileName: json['file_name'] as String? ?? '',
      algorithm: json['algorithm'] as String? ?? 'SHA256',
      expectedHash: json['expected_hash'] as String? ?? '',
      actualHash: json['actual_hash'] as String? ?? '',
      status: json['status'] as String? ?? 'missing',
    );
  }
}

class ChecksumVerifyResultModel {
  final bool ok;
  final String manifestPath;
  final int okCount;
  final int mismatchCount;
  final int missingCount;
  final List<ChecksumVerifyItemModel> items;
  final String? error;

  const ChecksumVerifyResultModel({
    required this.ok,
    required this.manifestPath,
    required this.okCount,
    required this.mismatchCount,
    required this.missingCount,
    required this.items,
    this.error,
  });

  factory ChecksumVerifyResultModel.fromJson(Map<String, dynamic> json) {
    final raw = json['items'] as List<dynamic>? ?? const [];
    return ChecksumVerifyResultModel(
      ok: json['ok'] as bool? ?? false,
      manifestPath: json['manifest_path'] as String? ?? '',
      okCount: (json['ok_count'] as num?)?.toInt() ?? 0,
      mismatchCount: (json['mismatch_count'] as num?)?.toInt() ?? 0,
      missingCount: (json['missing_count'] as num?)?.toInt() ?? 0,
      items: raw
          .map(
            (e) => ChecksumVerifyItemModel.fromJson(e as Map<String, dynamic>),
          )
          .toList(growable: false),
      error: json['error'] as String?,
    );
  }
}

class FavoriteFolderItem {
  final String label;
  final String path;
  final String category; // 'Pinned', 'macOS Favorites', 'Cloud Drives', 'Volumes', or custom group
  final bool isCustomPinned;
  final String? bookmarkId;
  final String group;
  final String? targetPath;

  const FavoriteFolderItem({
    required this.label,
    required this.path,
    required this.category,
    this.isCustomPinned = false,
    this.bookmarkId,
    this.group = '',
    this.targetPath,
  });

  bool get isWorkspacePair => targetPath != null && targetPath!.isNotEmpty;

  bool get isRemote =>
      isRemoteVfsUri(path) ||
      (targetPath != null && isRemoteVfsUri(targetPath!));
}

class HotlistBookmarkModel {
  final String id;
  final String label;
  final String group;
  final String primaryPath;
  final String targetPath; // Non-empty when saving both Left & Right panes

  const HotlistBookmarkModel({
    required this.id,
    required this.label,
    this.group = '',
    required this.primaryPath,
    this.targetPath = '',
  });

  bool get isWorkspacePair => targetPath.isNotEmpty;

  HotlistBookmarkModel copyWith({
    String? id,
    String? label,
    String? group,
    String? primaryPath,
    String? targetPath,
  }) => HotlistBookmarkModel(
    id: id ?? this.id,
    label: label ?? this.label,
    group: group ?? this.group,
    primaryPath: primaryPath ?? this.primaryPath,
    targetPath: targetPath ?? this.targetPath,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'group': group,
    'primary_path': primaryPath,
    'target_path': targetPath,
  };

  factory HotlistBookmarkModel.fromJson(Map<String, dynamic> json) {
    final primary = (json['primary_path'] as String? ?? '').trim();
    final target = (json['target_path'] as String? ?? '').trim();
    final rawLabel = (json['label'] as String? ?? '').trim();
    final fallbackLabel = displayLocationBasename(primary);
    return HotlistBookmarkModel(
      id: (json['id'] as String? ?? '').trim().isEmpty
          ? 'bm_${primary.hashCode.abs()}_${target.hashCode.abs()}'
          : (json['id'] as String).trim(),
      label: rawLabel.isEmpty ? fallbackLabel : rawLabel,
      group: (json['group'] as String? ?? '').trim(),
      primaryPath: primary,
      targetPath: target,
    );
  }
}

const Set<String> kRemoteVfsSchemes = {
  'sftp',
  'ftp',
  'ftps',
  'smb',
  's3',
  'webdav',
  'webdavs',
};

bool isRemoteVfsUri(String path) {
  final trimmed = path.trim();
  final idx = trimmed.indexOf('://');
  if (idx <= 0) return false;
  final scheme = trimmed.substring(0, idx).toLowerCase();
  return kRemoteVfsSchemes.contains(scheme);
}

String remoteVfsScheme(String uri) {
  final trimmed = uri.trim();
  final idx = trimmed.indexOf('://');
  if (idx <= 0) return '';
  return trimmed.substring(0, idx).toLowerCase();
}

String? remoteVfsProfileId(String uri) {
  if (!isRemoteVfsUri(uri)) return null;
  final idx = uri.indexOf('://');
  final rest = uri.substring(idx + 3);
  if (rest.isEmpty) return null;
  final slash = rest.indexOf('/');
  return slash < 0 ? rest : rest.substring(0, slash);
}

String remoteProtocolBadge(String protocolOrUri) {
  final s = isRemoteVfsUri(protocolOrUri)
      ? remoteVfsScheme(protocolOrUri)
      : protocolOrUri.trim().toLowerCase();
  switch (s) {
    case 'sftp':
      return 'SFTP';
    case 'ftp':
      return 'FTP';
    case 'ftps':
      return 'FTPS';
    case 'smb':
      return 'SMB';
    case 's3':
      return 'S3';
    case 'webdav':
      return 'WebDAV';
    case 'webdavs':
      return 'WebDAVS';
    default:
      return s.toUpperCase();
  }
}

String displayLocationBasename(String pathOrUri) {
  final trimmed = pathOrUri.trim();
  if (trimmed.isEmpty || trimmed == '/') return '/';
  if (isRemoteVfsUri(trimmed)) {
    final idx = trimmed.indexOf('://');
    final rest = trimmed.substring(idx + 3).replaceAll(RegExp(r'/+$'), '');
    final segs = rest.split('/').where((s) => s.isNotEmpty).toList();
    if (segs.isEmpty) return trimmed;
    if (segs.length == 1) {
      return '${remoteProtocolBadge(trimmed)}:${segs.first}';
    }
    return '${segs.first}:${segs.last}';
  }
  final clean = trimmed.replaceAll(RegExp(r'/+$'), '');
  if (clean.isEmpty) return '/';
  return clean.split('/').last;
}

class VfsProfileModel {
  final String id;
  final String name;
  final String protocol; // sftp, ftp, ftps, smb, s3, webdav, webdavs
  final String host;
  final int port;
  final String username;
  final String initialPath;
  final String region;
  final String endpoint;
  final String sshKeyPath;
  final bool insecureTls;

  const VfsProfileModel({
    required this.id,
    required this.name,
    required this.protocol,
    required this.host,
    this.port = 0,
    this.username = '',
    this.initialPath = '/',
    this.region = '',
    this.endpoint = '',
    this.sshKeyPath = '',
    this.insecureTls = false,
  });

  String get rootUri {
    final cleanScheme = protocol.trim().toLowerCase();
    var p = initialPath.trim();
    if (p.isEmpty) {
      p = '/';
    } else if (!p.startsWith('/')) {
      p = '/$p';
    }
    return '$cleanScheme://$id$p';
  }

  int get effectivePort {
    if (port > 0) return port;
    switch (protocol.toLowerCase()) {
      case 'sftp':
        return 22;
      case 'ftp':
      case 'ftps':
        return 21;
      case 'smb':
        return 445;
      case 'webdav':
        return 80;
      case 'webdavs':
      case 's3':
        return 443;
      default:
        return 22;
    }
  }

  VfsProfileModel copyWith({
    String? id,
    String? name,
    String? protocol,
    String? host,
    int? port,
    String? username,
    String? initialPath,
    String? region,
    String? endpoint,
    String? sshKeyPath,
    bool? insecureTls,
  }) => VfsProfileModel(
    id: id ?? this.id,
    name: name ?? this.name,
    protocol: protocol ?? this.protocol,
    host: host ?? this.host,
    port: port ?? this.port,
    username: username ?? this.username,
    initialPath: initialPath ?? this.initialPath,
    region: region ?? this.region,
    endpoint: endpoint ?? this.endpoint,
    sshKeyPath: sshKeyPath ?? this.sshKeyPath,
    insecureTls: insecureTls ?? this.insecureTls,
  );

  /// Intentionally excludes passwords/tokens — secrets live only in macOS Keychain.
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'protocol': protocol,
    'host': host,
    'port': port,
    'username': username,
    'initial_path': initialPath,
    'region': region,
    'endpoint': endpoint,
    'ssh_key_path': sshKeyPath,
    'insecure_tls': insecureTls,
  };

  factory VfsProfileModel.fromJson(Map<String, dynamic> json) {
    final proto = (json['protocol'] as String? ?? 'sftp').trim().toLowerCase();
    final initP = (json['initial_path'] as String? ?? '/').trim();
    return VfsProfileModel(
      id: (json['id'] as String? ?? '').trim(),
      name: (json['name'] as String? ?? 'Remote Server').trim(),
      protocol: kRemoteVfsSchemes.contains(proto) ? proto : 'sftp',
      host: (json['host'] as String? ?? '').trim(),
      port: (json['port'] as num?)?.toInt() ?? 0,
      username: (json['username'] as String? ?? '').trim(),
      initialPath: initP.isEmpty ? '/' : initP,
      region: (json['region'] as String? ?? '').trim(),
      endpoint: (json['endpoint'] as String? ?? '').trim(),
      sshKeyPath: (json['ssh_key_path'] as String? ?? '').trim(),
      insecureTls: json['insecure_tls'] as bool? ?? false,
    );
  }
}

class SshHostModel {
  final String alias;
  final String hostname;
  final String user;
  final int port;
  final String identityFile;

  const SshHostModel({
    required this.alias,
    required this.hostname,
    required this.user,
    required this.port,
    required this.identityFile,
  });

  factory SshHostModel.fromJson(Map<String, dynamic> json) {
    return SshHostModel(
      alias: json['alias'] as String? ?? '',
      hostname: json['hostname'] as String? ?? '',
      user: json['user'] as String? ?? '',
      port: (json['port'] as num?)?.toInt() ?? 22,
      identityFile: json['identity_file'] as String? ?? '',
    );
  }
}

class CloudStorageDriveInfo {
  final String providerName;
  final String label;
  final String path;

  const CloudStorageDriveInfo({
    required this.providerName,
    required this.label,
    required this.path,
  });
}

class VfsAsyncPollModel {
  final int reqId;
  final String status; // "idle", "running", "completed", "cancelled", "failed"
  final String uri;
  final int count;
  final String? error;

  const VfsAsyncPollModel({
    required this.reqId,
    required this.status,
    required this.uri,
    required this.count,
    this.error,
  });

  factory VfsAsyncPollModel.fromJson(Map<String, dynamic> json) {
    return VfsAsyncPollModel(
      reqId: (json['req_id'] as num?)?.toInt() ?? 0,
      status: json['status'] as String? ?? 'idle',
      uri: json['uri'] as String? ?? '',
      count: (json['count'] as num?)?.toInt() ?? 0,
      error: json['error'] as String?,
    );
  }
}

class VfsTempDownloadModel {
  final bool ok;
  final String localPath;
  final String remoteUri;
  final int size;
  final int modifiedSec;
  final String message;

  const VfsTempDownloadModel({
    required this.ok,
    required this.localPath,
    required this.remoteUri,
    required this.size,
    required this.modifiedSec,
    required this.message,
  });

  factory VfsTempDownloadModel.fromJson(Map<String, dynamic> json) {
    return VfsTempDownloadModel(
      ok: json['ok'] as bool? ?? false,
      localPath: json['local_path'] as String? ?? '',
      remoteUri: json['remote_uri'] as String? ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
      modifiedSec: (json['modified_sec'] as num?)?.toInt() ?? 0,
      message: json['message'] as String? ?? '',
    );
  }
}

class RemoteEditSessionModel {
  final String remoteUri;
  final String localTempPath;
  final String fileName;
  final int baselineModifiedMs;
  final int baselineSize;

  const RemoteEditSessionModel({
    required this.remoteUri,
    required this.localTempPath,
    required this.fileName,
    required this.baselineModifiedMs,
    required this.baselineSize,
  });

  RemoteEditSessionModel copyWith({
    int? baselineModifiedMs,
    int? baselineSize,
  }) => RemoteEditSessionModel(
    remoteUri: remoteUri,
    localTempPath: localTempPath,
    fileName: fileName,
    baselineModifiedMs: baselineModifiedMs ?? this.baselineModifiedMs,
    baselineSize: baselineSize ?? this.baselineSize,
  );
}

class SearchHitModel {
  final String name;
  final String relPath;
  final String fullPath;
  final String parentDir;
  final bool isDir;
  final int size;
  final int modifiedSec;
  final bool isPrefixMatch;
  final String? matchedLine;

  const SearchHitModel({
    required this.name,
    required this.relPath,
    required this.fullPath,
    required this.parentDir,
    required this.isDir,
    required this.size,
    required this.modifiedSec,
    required this.isPrefixMatch,
    this.matchedLine,
  });

  factory SearchHitModel.fromJson(Map<String, dynamic> json) {
    return SearchHitModel(
      name: json['name'] as String? ?? '',
      relPath: json['rel_path'] as String? ?? '',
      fullPath: json['full_path'] as String? ?? '',
      parentDir: json['parent_dir'] as String? ?? '',
      isDir: json['is_dir'] as bool? ?? false,
      size: (json['size'] as num?)?.toInt() ?? 0,
      modifiedSec: (json['modified_sec'] as num?)?.toInt() ?? 0,
      isPrefixMatch: json['is_prefix_match'] as bool? ?? false,
      matchedLine: json['matched_line'] as String?,
    );
  }
}

class DirSearchResultModel {
  final bool ok;
  final String rootDir;
  final int scannedCount;
  final bool truncated;
  final List<SearchHitModel> items;
  final String? error;

  const DirSearchResultModel({
    required this.ok,
    required this.rootDir,
    required this.scannedCount,
    this.truncated = false,
    required this.items,
    this.error,
  });

  factory DirSearchResultModel.fromJson(Map<String, dynamic> json) {
    final raw = json['items'] as List<dynamic>? ?? const [];
    return DirSearchResultModel(
      ok: json['ok'] as bool? ?? false,
      rootDir: json['root_dir'] as String? ?? '',
      scannedCount: (json['scanned_count'] as num?)?.toInt() ?? 0,
      truncated: json['truncated'] as bool? ?? false,
      items: raw
          .map((e) => SearchHitModel.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      error: json['error'] as String?,
    );
  }
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024.0;
  if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
  final mb = kb / 1024.0;
  if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
  final gb = mb / 1024.0;
  if (gb < 1024) return '${gb.toStringAsFixed(2)} GB';
  final tb = gb / 1024.0;
  return '${tb.toStringAsFixed(2)} TB';
}
