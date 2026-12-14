import 'dart:io';
import 'package:flutter/services.dart';
import 'models.dart';

class NativeDragHoverEvent {
  final Offset position;
  final List<String> paths;
  final bool isOptionPressed;
  final bool isCommandPressed;
  final bool isInternal;
  final bool allSourcesWritable;

  const NativeDragHoverEvent({
    required this.position,
    required this.paths,
    required this.isOptionPressed,
    required this.isCommandPressed,
    required this.isInternal,
    required this.allSourcesWritable,
  });

  factory NativeDragHoverEvent.fromMap(Map<dynamic, dynamic> map) {
    final rawPaths = map['paths'] as List<dynamic>? ?? const [];
    return NativeDragHoverEvent(
      position: Offset(
        (map['x'] as num?)?.toDouble() ?? 0.0,
        (map['y'] as num?)?.toDouble() ?? 0.0,
      ),
      paths: rawPaths
          .map((e) => e.toString())
          .where((p) => p.isNotEmpty)
          .toList(growable: false),
      isOptionPressed: map['alt'] as bool? ?? false,
      isCommandPressed: map['meta'] as bool? ?? false,
      isInternal: map['isInternal'] as bool? ?? false,
      allSourcesWritable: map['allSourcesWritable'] as bool? ?? true,
    );
  }
}

class NativeDragSessionEndEvent {
  final String operation;
  final List<String> paths;
  final bool droppedInsideApp;

  const NativeDragSessionEndEvent({
    required this.operation,
    required this.paths,
    required this.droppedInsideApp,
  });

  factory NativeDragSessionEndEvent.fromMap(Map<dynamic, dynamic> map) {
    final rawPaths = map['paths'] as List<dynamic>? ?? const [];
    return NativeDragSessionEndEvent(
      operation: map['operation']?.toString() ?? 'none',
      paths: rawPaths
          .map((e) => e.toString())
          .where((p) => p.isNotEmpty)
          .toList(growable: false),
      droppedInsideApp: map['droppedInsideApp'] as bool? ?? false,
    );
  }
}

abstract interface class NativeDragDropDelegate {
  String handleNativeDragUpdated(NativeDragHoverEvent event);
  void handleNativeDragExited();
  void handleNativePerformDrop(NativeDragHoverEvent event);
  void handleNativeDragSessionEnded(NativeDragSessionEndEvent event);
}

class OpenWithAppInfo {
  final String name;
  final String path;
  final bool isDefault;
  final bool isRememberedOpen;
  final bool isRememberedEdit;

  const OpenWithAppInfo({
    required this.name,
    required this.path,
    this.isDefault = false,
    this.isRememberedOpen = false,
    this.isRememberedEdit = false,
  });

  bool get isRemembered => isRememberedOpen || isRememberedEdit;

  OpenWithAppInfo copyWith({
    bool? isRememberedOpen,
    bool? isRememberedEdit,
  }) => OpenWithAppInfo(
    name: name,
    path: path,
    isDefault: isDefault,
    isRememberedOpen: isRememberedOpen ?? this.isRememberedOpen,
    isRememberedEdit: isRememberedEdit ?? this.isRememberedEdit,
  );
}

class FilePasteboardPayload {
  final List<String> paths;
  final bool isCut;

  const FilePasteboardPayload({required this.paths, required this.isCut});
}

class NativeMacosBridge {
  static const MethodChannel _channel = MethodChannel(
    'com.domosi.ferropane/native',
  );

  static NativeDragDropDelegate? _dragDelegate;
  static bool _incomingHandlerBound = false;

  // In-memory fallback used in headless Flutter widget tests when AppKit MethodChannel isn't bound
  static List<String> _fallbackPasteboardPaths = const [];
  static bool _fallbackPasteboardIsCut = false;
  static final Map<String, String> _fallbackKeychainSecrets =
      <String, String>{};

  static void resetTestPasteboard() {
    _fallbackPasteboardPaths = const [];
    _fallbackPasteboardIsCut = false;
  }

  static void resetTestKeychain() {
    _fallbackKeychainSecrets.clear();
  }

  static void bindDragDropDelegate(NativeDragDropDelegate? delegate) {
    _dragDelegate = delegate;
    if (!_incomingHandlerBound) {
      _incomingHandlerBound = true;
      _channel.setMethodCallHandler(handleIncomingNativeCall);
    }
  }

  static void unbindDragDropDelegate(NativeDragDropDelegate delegate) {
    if (identical(_dragDelegate, delegate)) {
      _dragDelegate = null;
    }
  }

  static Future<dynamic> handleIncomingNativeCall(MethodCall call) async {
    final delegate = _dragDelegate;
    if (delegate == null) return 'none';
    final args = call.arguments is Map
        ? call.arguments as Map<dynamic, dynamic>
        : const <dynamic, dynamic>{};

    switch (call.method) {
      case 'dragUpdated':
        return delegate.handleNativeDragUpdated(
          NativeDragHoverEvent.fromMap(args),
        );
      case 'dragExited':
        delegate.handleNativeDragExited();
        return true;
      case 'performDrop':
        delegate.handleNativePerformDrop(NativeDragHoverEvent.fromMap(args));
        return true;
      case 'dragSessionEnded':
        delegate.handleNativeDragSessionEnded(
          NativeDragSessionEndEvent.fromMap(args),
        );
        return true;
      default:
        return null;
    }
  }

  static Future<bool> startFileDrag(
    List<String> paths, {
    required Offset origin,
  }) async {
    if (paths.isEmpty) return false;
    try {
      final res = await _channel.invokeMethod<dynamic>('startFileDrag', {
        'paths': paths,
        'x': origin.dx,
        'y': origin.dy,
      });
      return res == 'native_drag_started';
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openFile(String path) async {
    try {
      final res = await _channel.invokeMethod<bool>('openFile', {'path': path});
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<List<OpenWithAppInfo>> getOpenWithApps(String path) async {
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>(
        'getOpenWithApps',
        {'path': path},
      );
      if (raw != null && raw.isNotEmpty) {
        return raw.map((item) {
          final m = Map<String, dynamic>.from(item as Map);
          return OpenWithAppInfo(
            name: m['name']?.toString() ?? 'App',
            path: m['path']?.toString() ?? '',
            isDefault: m['isDefault'] as bool? ?? false,
          );
        }).toList();
      }
    } catch (_) {}

    // Fallback (e.g. during headless widget tests)
    return discoverInstalledEditorsAndViewers();
  }

  static List<OpenWithAppInfo> discoverInstalledEditorsAndViewers() {
    const candidates = <String>[
      '/Applications/Cursor.app',
      '/Applications/Visual Studio Code.app',
      '/Applications/Zed.app',
      '/Applications/Sublime Text.app',
      '/Applications/Xcode.app',
      '/System/Applications/TextEdit.app',
      '/System/Applications/Preview.app',
    ];
    final out = <OpenWithAppInfo>[];
    for (final p in candidates) {
      if (Directory(p).existsSync()) {
        final name = p.split('/').last.replaceAll('.app', '');
        out.add(OpenWithAppInfo(name: name, path: p, isDefault: out.isEmpty));
      }
    }
    if (out.isEmpty) {
      out.add(
        const OpenWithAppInfo(
          name: 'TextEdit',
          path: '/System/Applications/TextEdit.app',
          isDefault: true,
        ),
      );
    }
    return out;
  }

  static List<OpenWithAppInfo> discoverInstalledTerminals() {
    const candidates = <String>[
      '/System/Applications/Utilities/Terminal.app',
      '/Applications/iTerm.app',
      '/Applications/Ghostty.app',
      '/Applications/Warp.app',
      '/Applications/Alacritty.app',
      '/Applications/WezTerm.app',
    ];
    final out = <OpenWithAppInfo>[];
    for (final p in candidates) {
      if (Directory(p).existsSync()) {
        final name = p.split('/').last.replaceAll('.app', '');
        out.add(OpenWithAppInfo(name: name, path: p, isDefault: out.isEmpty));
      }
    }
    if (out.isEmpty) {
      out.add(
        const OpenWithAppInfo(
          name: 'Terminal',
          path: '/System/Applications/Utilities/Terminal.app',
          isDefault: true,
        ),
      );
    }
    return out;
  }

  static Future<bool> openFileWithApp(String path, String appPath) async {
    try {
      final res = await _channel.invokeMethod<bool>('openFileWithApp', {
        'path': path,
        'appPath': appPath,
      });
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<String?> pickOtherAppAndOpen(String path) async {
    try {
      return await _channel.invokeMethod<String>('pickOtherAppAndOpen', {
        'path': path,
      });
    } catch (_) {
      return null;
    }
  }

  static Future<String?> pickApplicationBundle({String? title}) async {
    try {
      return await _channel.invokeMethod<String>('pickApplicationBundle', {
        'title': ?title,
      });
    } catch (_) {
      return null;
    }
  }

  static Future<bool> setSystemDefaultApp({
    String path = '',
    String ext = '',
    required String appPath,
  }) async {
    try {
      final res = await _channel.invokeMethod<bool>('setSystemDefaultApp', {
        'path': path,
        'ext': ext,
        'appPath': appPath,
      });
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> copyFilesToPasteboard(
    List<String> paths, {
    bool isCut = false,
  }) async {
    _fallbackPasteboardPaths = List<String>.from(paths);
    _fallbackPasteboardIsCut = isCut;
    try {
      final res = await _channel.invokeMethod<bool>('copyFilesToPasteboard', {
        'paths': paths,
        'isCut': isCut,
      });
      return res ?? true;
    } catch (_) {
      return paths.isNotEmpty;
    }
  }

  static Future<FilePasteboardPayload> readFilesFromPasteboard() async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'readFilesFromPasteboard',
      );
      if (raw != null) {
        final rawPaths = raw['paths'] as List<dynamic>? ?? const [];
        final paths = rawPaths.map((e) => e.toString()).toList(growable: false);
        final isCut = raw['isCut'] as bool? ?? false;
        return FilePasteboardPayload(paths: paths, isCut: isCut);
      }
    } catch (_) {}
    return FilePasteboardPayload(
      paths: _fallbackPasteboardPaths,
      isCut: _fallbackPasteboardIsCut,
    );
  }

  static Future<void> clearPasteboardCutFlag() async {
    if (_fallbackPasteboardIsCut) {
      _fallbackPasteboardPaths = const [];
      _fallbackPasteboardIsCut = false;
    }
    try {
      await _channel.invokeMethod<bool>('clearPasteboardCutFlag');
    } catch (_) {}
  }

  static Future<void> revealInFinder(
    String path, {
    List<String>? paths,
  }) async {
    try {
      await _channel.invokeMethod<bool>('revealInFinder', {
        'path': path,
        if (paths != null && paths.isNotEmpty) 'paths': paths,
      });
    } catch (_) {}
  }

  static Future<void> openTerminal(
    String dirPath, {
    String? preferredAppPath,
  }) async {
    try {
      await _channel.invokeMethod<bool>('openTerminal', {
        'path': dirPath,
        if (preferredAppPath != null && preferredAppPath.isNotEmpty)
          'appPath': preferredAppPath,
      });
    } catch (_) {}
  }

  static Future<void> toggleQuickLook(String path) async {
    try {
      await _channel.invokeMethod<bool>('quickLook', {'path': path});
    } catch (_) {}
  }

  static Future<void> updateQuickLookIfVisible(String path) async {
    try {
      await _channel.invokeMethod<bool>('updateQuickLookIfVisible', {
        'path': path,
      });
    } catch (_) {}
  }

  static Future<void> quitApp() async {
    try {
      await _channel.invokeMethod<bool>('quitApp');
    } catch (_) {}
  }

  /// Extracts a .zip or .tar* archive into [destDir] using macOS native ditto/tar.
  static Future<bool> extractArchiveToDirectory(
    String archivePath,
    String destDir,
  ) async {
    try {
      Directory(destDir).createSync(recursive: true);
      final lower = archivePath.toLowerCase();
      ProcessResult res;
      if (lower.endsWith('.zip')) {
        res = await Process.run('/usr/bin/ditto', [
          '-x',
          '-k',
          archivePath,
          destDir,
        ]);
      } else {
        res = await Process.run('/usr/bin/tar', [
          '-xf',
          archivePath,
          '-C',
          destDir,
        ]);
      }
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// Mounts a .dmg file via hdiutil and returns the mounted `/Volumes/<Name>` path.
  static Future<String?> mountDiskImage(String dmgPath) async {
    try {
      final res = await Process.run('/usr/bin/hdiutil', [
        'attach',
        dmgPath,
        '-noidme',
      ]);
      if (res.exitCode != 0) return null;
      final out = res.stdout.toString();
      for (final line in out.split('\n').reversed) {
        final idx = line.indexOf('/Volumes/');
        if (idx >= 0) {
          final mountPoint = line.substring(idx).trim();
          if (Directory(mountPoint).existsSync()) {
            return mountPoint;
          }
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Unmounts / ejects a mounted `/Volumes/<Name>` disk image.
  static Future<bool> ejectVolume(String volumePath) async {
    try {
      final res = await Process.run('/usr/bin/hdiutil', [
        'detach',
        volumePath,
      ]);
      if (res.exitCode == 0) return true;
      final forceRes = await Process.run('/usr/bin/hdiutil', [
        'detach',
        '-force',
        volumePath,
      ]);
      return forceRes.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// Executes a script (.sh, .zsh, .command) or Unix binary inside macOS Terminal.app.
  static Future<bool> runExecutableInTerminal(String filePath) async {
    try {
      final file = File(filePath);
      if (!file.existsSync()) return false;
      final parentDir = file.parent.path;
      final ext = filePath.split('.').last.toLowerCase();
      if (const {'sh', 'zsh', 'command', 'bash'}.contains(ext)) {
        await Process.run('/bin/chmod', ['+x', filePath]);
      }
      if (ext == 'command') {
        return await openFile(filePath);
      }
      final escDir = parentDir.replaceAll("'", "'\\''");
      final escFile = filePath.replaceAll("'", "'\\''");
      final cmd = "cd '$escDir' && '$escFile'";
      final appleScript =
          'tell application "Terminal"\n'
          '  activate\n'
          '  do script "${cmd.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"\n'
          'end tell';
      final res = await Process.run('/usr/bin/osascript', ['-e', appleScript]);
      if (res.exitCode == 0) return true;
      await openTerminal(parentDir);
      return true;
    } catch (_) {
      return false;
    }
  }

  // ===========================================================================
  // macOS Keychain Services (Security.framework), NetFS SMB, & CloudStorage
  // ===========================================================================

  static Future<bool> saveVfsSecret(String profileId, String secret) async {
    if (profileId.isEmpty) return false;
    if (secret.isEmpty) {
      _fallbackKeychainSecrets.remove(profileId);
    } else {
      _fallbackKeychainSecrets[profileId] = secret;
    }
    try {
      final ok = await _channel.invokeMethod<bool>('keychainSetSecret', {
        'account': profileId,
        'secret': secret,
      });
      return ok ?? true;
    } catch (_) {
      // Headless widget tests fall back to in-memory vault without disk leakage
      return true;
    }
  }

  static Future<String> loadVfsSecret(String profileId) async {
    if (profileId.isEmpty) return '';
    try {
      final val = await _channel.invokeMethod<String>('keychainGetSecret', {
        'account': profileId,
      });
      if (val != null) {
        _fallbackKeychainSecrets[profileId] = val;
        return val;
      }
    } catch (_) {}
    return _fallbackKeychainSecrets[profileId] ?? '';
  }

  static Future<bool> deleteVfsSecret(String profileId) async {
    if (profileId.isEmpty) return false;
    _fallbackKeychainSecrets.remove(profileId);
    try {
      final ok = await _channel.invokeMethod<bool>('keychainDeleteSecret', {
        'account': profileId,
      });
      return ok ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<String?> mountSmbShare({
    required String host,
    int port = 0,
    required String share,
    String username = '',
    String password = '',
  }) async {
    try {
      final mounted = await _channel.invokeMethod<String>('mountSmbShare', {
        'host': host,
        'port': port,
        'share': share,
        'username': username,
        'password': password,
      });
      if (mounted != null && mounted.isNotEmpty) {
        return mounted;
      }
    } catch (_) {}
    final existing = '/Volumes/${share.replaceAll('/', '').trim()}';
    if (Directory(existing).existsSync()) {
      return existing;
    }
    return null;
  }

  /// Discovers macOS FileProvider CloudStorage mounts (`~/Library/CloudStorage/*`)
  /// and Apple iCloud Drive (`~/Library/Mobile Documents/com~apple~CloudDocs`).
  static List<CloudStorageDriveInfo> discoverCloudStorageDrives() {
    final home = Platform.environment['HOME'] ?? '';
    if (home.isEmpty) return const [];
    final out = <CloudStorageDriveInfo>[];
    final seenPaths = <String>{};

    final icloudPath = '$home/Library/Mobile Documents/com~apple~CloudDocs';
    if (Directory(icloudPath).existsSync() && seenPaths.add(icloudPath)) {
      out.add(
        CloudStorageDriveInfo(
          providerName: 'iCloud Drive',
          label: 'iCloud Drive',
          path: icloudPath,
        ),
      );
    }

    final csDir = Directory('$home/Library/CloudStorage');
    if (csDir.existsSync()) {
      try {
        final entries = csDir.listSync().whereType<Directory>().toList()
          ..sort((a, b) => a.path.compareTo(b.path));
        for (final dir in entries) {
          if (!seenPaths.add(dir.path)) continue;
          final folderName = dir.path.split('/').last;
          String provider = 'Cloud Drive';
          if (folderName.startsWith('GoogleDrive')) {
            provider = 'Google Drive';
          } else if (folderName.startsWith('OneDrive')) {
            provider = 'OneDrive';
          } else if (folderName.startsWith('Dropbox')) {
            provider = 'Dropbox';
          } else if (folderName.startsWith('Box')) {
            provider = 'Box';
          } else if (folderName.startsWith('ProtonDrive')) {
            provider = 'Proton Drive';
          }
          out.add(
            CloudStorageDriveInfo(
              providerName: provider,
              label: folderName.replaceAll('-', ' — '),
              path: dir.path,
            ),
          );
        }
      } catch (_) {}
    }
    return out;
  }
}
