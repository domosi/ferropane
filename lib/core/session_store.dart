import 'dart:convert';
import 'dart:io';
import 'models.dart';
import 'theme_palette.dart';

class SessionData {
  final UiFrameworkMode uiFramework;
  final TcThemeId themeId;
  final List<String> leftTabs;
  final int activeLeftTab;
  final List<String> rightTabs;
  final int activeRightTab;
  final bool showHidden;
  final int leftTreeDepth;
  final int rightTreeDepth;
  final Map<String, String> defaultOpenAppsByExt;
  final Map<String, String> defaultEditAppsByExt;
  final String defaultGlobalEditor;
  final String defaultTerminalApp;
  final List<String> favoriteFolders;
  final List<HotlistBookmarkModel> hotlistBookmarks;
  final List<VfsProfileModel> vfsProfiles;
  final List<String> quickToolbarItems;

  const SessionData({
    required this.uiFramework,
    this.themeId = TcThemeId.cyberDark,
    required this.leftTabs,
    required this.activeLeftTab,
    required this.rightTabs,
    required this.activeRightTab,
    required this.showHidden,
    this.leftTreeDepth = 0,
    this.rightTreeDepth = 0,
    this.defaultOpenAppsByExt = const {},
    this.defaultEditAppsByExt = const {},
    this.defaultGlobalEditor = '',
    this.defaultTerminalApp = '',
    this.favoriteFolders = const [],
    this.hotlistBookmarks = const [],
    this.vfsProfiles = const [],
    this.quickToolbarItems = const [],
  });

  factory SessionData.defaults() {
    final home = Platform.environment['HOME'] ?? '/Users';
    final downloads = Directory('$home/Downloads').existsSync()
        ? '$home/Downloads'
        : home;
    return SessionData(
      uiFramework: UiFrameworkMode.macos,
      themeId: TcThemeId.cyberDark,
      leftTabs: [home],
      activeLeftTab: 0,
      rightTabs: [downloads],
      activeRightTab: 0,
      showHidden: false,
      leftTreeDepth: 0,
      rightTreeDepth: 0,
      defaultOpenAppsByExt: const {},
      defaultEditAppsByExt: const {},
      defaultGlobalEditor: '',
      defaultTerminalApp: '',
      favoriteFolders: const [],
    );
  }

  Map<String, dynamic> toJson() => {
    'ui_framework': uiFramework.key,
    'theme_id': themeId.key,
    'left_tabs': leftTabs,
    'active_left_tab': activeLeftTab,
    'right_tabs': rightTabs,
    'active_right_tab': activeRightTab,
    'show_hidden': showHidden,
    'left_tree_depth': leftTreeDepth,
    'right_tree_depth': rightTreeDepth,
    'default_open_apps_by_ext': defaultOpenAppsByExt,
    'default_edit_apps_by_ext': defaultEditAppsByExt,
    'default_global_editor': defaultGlobalEditor,
    'default_terminal_app': defaultTerminalApp,
    'favorite_folders': favoriteFolders,
    'hotlist_bookmarks': hotlistBookmarks.map((b) => b.toJson()).toList(),
    'vfs_profiles': vfsProfiles.map((p) => p.toJson()).toList(),
    'quick_toolbar_items': quickToolbarItems,
  };

  static bool _isValidSavedLocation(String s) {
    if (s.isEmpty) return false;
    if (isRemoteVfsUri(s)) return true;
    return Directory(s).existsSync();
  }

  static List<String> _sanitizePaths(
    List<dynamic>? rawList,
    List<String> fallback,
  ) {
    if (rawList == null) return fallback;
    final valid = rawList
        .map((e) => e.toString())
        .where(_isValidSavedLocation)
        .toList();
    return valid.isEmpty ? fallback : valid;
  }

  static Map<String, String> _parseExtMap(Map<String, dynamic>? raw) {
    final out = <String, String>{};
    if (raw == null) return out;
    for (final entry in raw.entries) {
      final cleanKey = entry.key.trim().toLowerCase().replaceAll('.', '');
      final val = entry.value.toString().trim();
      if (cleanKey.isNotEmpty && val.isNotEmpty) {
        out[cleanKey] = val;
      }
    }
    return out;
  }

  factory SessionData.fromJson(Map<String, dynamic> json) {
    final defaults = SessionData.defaults();
    final left = _sanitizePaths(
      json['left_tabs'] as List<dynamic>?,
      defaults.leftTabs,
    );
    final right = _sanitizePaths(
      json['right_tabs'] as List<dynamic>?,
      defaults.rightTabs,
    );

    final openPrefs = _parseExtMap(
      json['default_open_apps_by_ext'] as Map<String, dynamic>?,
    );
    var editPrefs = _parseExtMap(
      json['default_edit_apps_by_ext'] as Map<String, dynamic>?,
    );
    // Migrate legacy single-map preferred_apps_by_ext into F4 Edit defaults
    if (editPrefs.isEmpty && json['preferred_apps_by_ext'] is Map) {
      editPrefs = _parseExtMap(
        json['preferred_apps_by_ext'] as Map<String, dynamic>?,
      );
    }

    final rawFavs = json['favorite_folders'] as List<dynamic>?;
    final favs = rawFavs == null
        ? const <String>[]
        : rawFavs
              .map((e) => e.toString())
              .where(_isValidSavedLocation)
              .toList(growable: false);

    final rawBookmarks = json['hotlist_bookmarks'] as List<dynamic>?;
    final bookmarks = <HotlistBookmarkModel>[];
    if (rawBookmarks != null) {
      for (final item in rawBookmarks) {
        if (item is Map) {
          final bm = HotlistBookmarkModel.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (_isValidSavedLocation(bm.primaryPath) &&
              (bm.targetPath.isEmpty || _isValidSavedLocation(bm.targetPath))) {
            bookmarks.add(bm);
          }
        }
      }
    }
    // Backwards-compatible migration from legacy `favorite_folders` string list
    for (final legacyPath in favs) {
      final alreadyPresent = bookmarks.any(
        (b) => !b.isWorkspacePair && b.primaryPath == legacyPath,
      );
      if (!alreadyPresent) {
        bookmarks.add(
          HotlistBookmarkModel(
            id: 'bm_${legacyPath.hashCode.abs()}',
            label: displayLocationBasename(legacyPath),
            primaryPath: legacyPath,
          ),
        );
      }
    }

    final rawProfiles = json['vfs_profiles'] as List<dynamic>?;
    final profiles = <VfsProfileModel>[];
    if (rawProfiles != null) {
      for (final item in rawProfiles) {
        if (item is Map) {
          final p = VfsProfileModel.fromJson(Map<String, dynamic>.from(item));
          if (p.id.isNotEmpty && (p.host.isNotEmpty || p.endpoint.isNotEmpty)) {
            profiles.add(p);
          }
        }
      }
    }

    final rawQuick = json['quick_toolbar_items'] as List<dynamic>?;
    final quickItems = rawQuick == null
        ? const <String>[]
        : rawQuick
              .map((e) => e.toString().trim())
              .where((s) => s.isNotEmpty)
              .toList(growable: false);

    return SessionData(
      uiFramework: UiFrameworkMode.fromKey(json['ui_framework'] as String?),
      themeId: TcThemeId.fromKey(json['theme_id'] as String?),
      leftTabs: left,
      activeLeftTab: ((json['active_left_tab'] as num?)?.toInt() ?? 0).clamp(
        0,
        left.length - 1,
      ),
      rightTabs: right,
      activeRightTab: ((json['active_right_tab'] as num?)?.toInt() ?? 0).clamp(
        0,
        right.length - 1,
      ),
      showHidden: json['show_hidden'] as bool? ?? false,
      leftTreeDepth: ((json['left_tree_depth'] as num?)?.toInt() ?? 0).clamp(
        0,
        5,
      ),
      rightTreeDepth: ((json['right_tree_depth'] as num?)?.toInt() ?? 0).clamp(
        0,
        5,
      ),
      defaultOpenAppsByExt: openPrefs,
      defaultEditAppsByExt: editPrefs,
      defaultGlobalEditor:
          (json['default_global_editor'] as String?)?.trim() ?? '',
      defaultTerminalApp:
          (json['default_terminal_app'] as String?)?.trim() ?? '',
      favoriteFolders: favs,
      hotlistBookmarks: bookmarks,
      vfsProfiles: profiles,
      quickToolbarItems: quickItems,
    );
  }
}

class SessionStore {
  static bool disablePersistenceForTests = false;

  static String get configFilePath {
    final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
    return '$home/.config/ferropane/session.json';
  }

  static SessionData load() {
    try {
      final file = File(configFilePath);
      if (!file.existsSync()) {
        return SessionData.defaults();
      }
      final raw = file.readAsStringSync();
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return SessionData.fromJson(map);
    } catch (_) {
      return SessionData.defaults();
    }
  }

  static void save(SessionData data) {
    if (disablePersistenceForTests) return;
    try {
      final file = File(configFilePath);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(data.toJson()),
      );
    } catch (_) {}
  }
}
