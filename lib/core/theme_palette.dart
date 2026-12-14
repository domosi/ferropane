import 'package:flutter/material.dart';
import 'models.dart';

enum TcThemeId {
  cyberDark('cyber_dark', 'Cyber Dark', Color(0xFF38BDF8), Brightness.dark),
  tokyoNight('tokyo_night', 'Tokyo Night', Color(0xFF7AA2F7), Brightness.dark),
  catppuccin('catppuccin', 'Catppuccin', Color(0xFFCBA6F7), Brightness.dark),
  dracula('dracula', 'Dracula', Color(0xFFFF79C6), Brightness.dark),
  emerald('emerald', 'Emerald', Color(0xFF10B981), Brightness.dark),
  classicTc('classic_tc', 'TC Blue', Color(0xFF00E5FF), Brightness.dark),
  solarDay('solar_day', 'Solar Day', Color(0xFFD97706), Brightness.light);

  final String key;
  final String shortLabel;
  final Color swatch;
  final Brightness brightness;

  const TcThemeId(this.key, this.shortLabel, this.swatch, this.brightness);

  static TcThemeId fromKey(String? key) {
    for (final t in TcThemeId.values) {
      if (t.key == key) return t;
    }
    return TcThemeId.cyberDark;
  }
}

class TcThemePalette {
  final TcThemeId id;
  final Brightness brightness;

  // Surfaces
  final Color windowBg;
  final Color toolbarBg;
  final Color paneBgEven;
  final Color paneBgOdd;
  final Color headerBg;
  final Color footerBg;
  final Color dividerColor;
  final Color activeBorder;
  final Color inactiveBorder;

  // Cursor & Selection (High-importance highlights)
  final Color cursorActiveBg;
  final Color cursorActiveBorder;
  final Color cursorActiveText;
  final Color cursorInactiveBg;
  final Color selectedRowBg;
  final Color selectedText;

  // Semantic Chromatic Palette (Plan A)
  final Color primaryAccent;
  final Color secondaryAccent;
  final Color dirText;
  final Color dirIcon;
  final Color fileImportantText;
  final Color execText;
  final Color archiveText;
  final Color codeText;
  final Color systemsCodeText;
  final Color mediaText;

  // Medium-importance (Sizes, Breadcrumbs, Active Tabs)
  final Color semiHighlightedText;
  final Color largeSizeText;
  final Color extBadgeText;

  // Low-importance / Muted & Danger
  final Color mutedText;
  final Color hiddenFileText;
  final Color dangerColor;

  const TcThemePalette({
    required this.id,
    required this.brightness,
    required this.windowBg,
    required this.toolbarBg,
    required this.paneBgEven,
    required this.paneBgOdd,
    required this.headerBg,
    required this.footerBg,
    required this.dividerColor,
    required this.activeBorder,
    required this.inactiveBorder,
    required this.cursorActiveBg,
    required this.cursorActiveBorder,
    required this.cursorActiveText,
    required this.cursorInactiveBg,
    required this.selectedRowBg,
    required this.selectedText,
    required this.primaryAccent,
    required this.secondaryAccent,
    required this.dirText,
    required this.dirIcon,
    required this.fileImportantText,
    required this.execText,
    required this.archiveText,
    required this.codeText,
    required this.systemsCodeText,
    required this.mediaText,
    required this.semiHighlightedText,
    required this.largeSizeText,
    required this.extBadgeText,
    required this.mutedText,
    required this.hiddenFileText,
    required this.dangerColor,
  });

  bool get isLight => brightness == Brightness.light;

  /// Soft, readable row highlight tint for the active cursor row
  Color get rowCursorBg {
    switch (id) {
      case TcThemeId.solarDay:
        return const Color(0xFFECE9E0);
      case TcThemeId.cyberDark:
        return const Color(0xFF17263C);
      case TcThemeId.tokyoNight:
        return const Color(0xFF283457);
      case TcThemeId.catppuccin:
        return const Color(0xFF332E4D);
      case TcThemeId.classicTc:
        return const Color(0xFF002D6B);
      case TcThemeId.dracula:
        return const Color(0xFF312C48);
      case TcThemeId.emerald:
        return const Color(0xFF14352C);
    }
  }

  static TcThemePalette of(TcThemeId id) {
    switch (id) {
      case TcThemeId.cyberDark:
        return const TcThemePalette(
          id: TcThemeId.cyberDark,
          brightness: Brightness.dark,
          windowBg: Color(0xFF0B0E14),
          toolbarBg: Color(0xFF131722),
          paneBgEven: Color(0xFF0F131C),
          paneBgOdd: Color(0xFF141925),
          headerBg: Color(0xFF1A2130),
          footerBg: Color(0xFF151B28),
          dividerColor: Color(0xFF263044),
          activeBorder: Color(0xFF38BDF8),
          inactiveBorder: Color(0xFF232B3E),
          cursorActiveBg: Color(0xFF0284C7),
          cursorActiveBorder: Color(0xFF7DD3FC),
          cursorActiveText: Color(0xFFFFFFFF),
          cursorInactiveBg: Color(0xFF1E293B),
          selectedRowBg: Color(0xFF3B2F0B),
          selectedText: Color(0xFFFACC15),
          primaryAccent: Color(0xFF38BDF8),
          secondaryAccent: Color(0xFFA78BFA),
          dirText: Color(0xFF7DD3FC),
          dirIcon: Color(0xFF38BDF8),
          fileImportantText: Color(0xFFF8FAFC),
          execText: Color(0xFF4ADE80),
          archiveText: Color(0xFFF59E0B),
          codeText: Color(0xFF2DD4BF),
          systemsCodeText: Color(0xFFFB923C),
          mediaText: Color(0xFFF472B6),
          semiHighlightedText: Color(0xFFCBD5E1),
          largeSizeText: Color(0xFFFBBF24),
          extBadgeText: Color(0xFF93C5FD),
          mutedText: Color(0xFF64748B),
          hiddenFileText: Color(0xFF52637A),
          dangerColor: Color(0xFFF87171),
        );

      case TcThemeId.tokyoNight:
        return const TcThemePalette(
          id: TcThemeId.tokyoNight,
          brightness: Brightness.dark,
          windowBg: Color(0xFF11121D),
          toolbarBg: Color(0xFF16161E),
          paneBgEven: Color(0xFF1A1B26),
          paneBgOdd: Color(0xFF1F2335),
          headerBg: Color(0xFF24283B),
          footerBg: Color(0xFF16161E),
          dividerColor: Color(0xFF2F3549),
          activeBorder: Color(0xFF7AA2F7),
          inactiveBorder: Color(0xFF292E42),
          cursorActiveBg: Color(0xFF3D59A1),
          cursorActiveBorder: Color(0xFF7DCFFF),
          cursorActiveText: Color(0xFFFFFFFF),
          cursorInactiveBg: Color(0xFF292E42),
          selectedRowBg: Color(0xFF3B321C),
          selectedText: Color(0xFFE0AF68),
          primaryAccent: Color(0xFF7AA2F7),
          secondaryAccent: Color(0xFFBB9AF7),
          dirText: Color(0xFF7DCFFF),
          dirIcon: Color(0xFF7AA2F7),
          fileImportantText: Color(0xFFC0CAF5),
          execText: Color(0xFF9ECE6A),
          archiveText: Color(0xFFE0AF68),
          codeText: Color(0xFF73DACA),
          systemsCodeText: Color(0xFFFF9E64),
          mediaText: Color(0xFFF7768E),
          semiHighlightedText: Color(0xFFA9B1D6),
          largeSizeText: Color(0xFFE0AF68),
          extBadgeText: Color(0xFF7DCFFF),
          mutedText: Color(0xFF565F89),
          hiddenFileText: Color(0xFF444B6A),
          dangerColor: Color(0xFFF7768E),
        );

      case TcThemeId.catppuccin:
        return const TcThemePalette(
          id: TcThemeId.catppuccin,
          brightness: Brightness.dark,
          windowBg: Color(0xFF11111B),
          toolbarBg: Color(0xFF181825),
          paneBgEven: Color(0xFF1E1E2E),
          paneBgOdd: Color(0xFF252538),
          headerBg: Color(0xFF313244),
          footerBg: Color(0xFF181825),
          dividerColor: Color(0xFF45475A),
          activeBorder: Color(0xFFCBA6F7),
          inactiveBorder: Color(0xFF313244),
          cursorActiveBg: Color(0xFF6C4F9E),
          cursorActiveBorder: Color(0xFFCBA6F7),
          cursorActiveText: Color(0xFFFFFFFF),
          cursorInactiveBg: Color(0xFF313244),
          selectedRowBg: Color(0xFF3B3624),
          selectedText: Color(0xFFF9E2AF),
          primaryAccent: Color(0xFFCBA6F7),
          secondaryAccent: Color(0xFF89B4FA),
          dirText: Color(0xFF89DCEB),
          dirIcon: Color(0xFF89B4FA),
          fileImportantText: Color(0xFFCDD6F4),
          execText: Color(0xFFA6E3A1),
          archiveText: Color(0xFFF9E2AF),
          codeText: Color(0xFF94E2D5),
          systemsCodeText: Color(0xFFFAB387),
          mediaText: Color(0xFFF5C2E7),
          semiHighlightedText: Color(0xFFBAC2DE),
          largeSizeText: Color(0xFFFAB387),
          extBadgeText: Color(0xFFCBA6F7),
          mutedText: Color(0xFF6C7086),
          hiddenFileText: Color(0xFF585B70),
          dangerColor: Color(0xFFF38BA8),
        );

      case TcThemeId.solarDay:
        return const TcThemePalette(
          id: TcThemeId.solarDay,
          brightness: Brightness.light,
          windowBg: Color(0xFFEBE8E1),
          toolbarBg: Color(0xFFF6F4EF),
          paneBgEven: Color(0xFFFFFFFF),
          paneBgOdd: Color(0xFFFAF9F5),
          headerBg: Color(0xFFEEECE5),
          footerBg: Color(0xFFF4F2EC),
          dividerColor: Color(0xFFD6D3CB),
          activeBorder: Color(0xFF9CA3AF),
          inactiveBorder: Color(0xFFD6D3CB),
          cursorActiveBg: Color(0xFF1D6F6A),
          cursorActiveBorder: Color(0xFF155E59),
          cursorActiveText: Color(0xFFFFFFFF),
          cursorInactiveBg: Color(0xFFE7E5DE),
          selectedRowBg: Color(0xFFFEF3C7),
          selectedText: Color(0xFFB45309),
          primaryAccent: Color(0xFF1D6F6A),
          secondaryAccent: Color(0xFF6D597A),
          dirText: Color(0xFF1C1917),
          dirIcon: Color(0xFFC87D16),
          fileImportantText: Color(0xFF1C1917),
          execText: Color(0xFF15803D),
          archiveText: Color(0xFFB45309),
          codeText: Color(0xFF0F766E),
          systemsCodeText: Color(0xFFC2410C),
          mediaText: Color(0xFFBE185D),
          semiHighlightedText: Color(0xFF44403C),
          largeSizeText: Color(0xFFD97706),
          extBadgeText: Color(0xFF57534E),
          mutedText: Color(0xFF78716C),
          hiddenFileText: Color(0xFFA8A29E),
          dangerColor: Color(0xFFDC2626),
        );

      case TcThemeId.classicTc:
        return const TcThemePalette(
          id: TcThemeId.classicTc,
          brightness: Brightness.dark,
          windowBg: Color(0xFF001233),
          toolbarBg: Color(0xFF001845),
          paneBgEven: Color(0xFF001B48),
          paneBgOdd: Color(0xFF00225B),
          headerBg: Color(0xFF00286B),
          footerBg: Color(0xFF001845),
          dividerColor: Color(0xFF00509D),
          activeBorder: Color(0xFF00E5FF),
          inactiveBorder: Color(0xFF003F88),
          cursorActiveBg: Color(0xFF00B4D8),
          cursorActiveBorder: Color(0xFF90E0EF),
          cursorActiveText: Color(0xFF001233),
          cursorInactiveBg: Color(0xFF003566),
          selectedRowBg: Color(0xFF00296B),
          selectedText: Color(0xFFFFFF00),
          primaryAccent: Color(0xFF00E5FF),
          secondaryAccent: Color(0xFFC77DFF),
          dirText: Color(0xFF90E0EF),
          dirIcon: Color(0xFF00E5FF),
          fileImportantText: Color(0xFFCAF0F8),
          execText: Color(0xFF52B788),
          archiveText: Color(0xFFFFD166),
          codeText: Color(0xFF48CAE4),
          systemsCodeText: Color(0xFFFF9F1C),
          mediaText: Color(0xFFFF70A6),
          semiHighlightedText: Color(0xFF90E0EF),
          largeSizeText: Color(0xFFFFD166),
          extBadgeText: Color(0xFF48CAE4),
          mutedText: Color(0xFF5C80BC),
          hiddenFileText: Color(0xFF415A77),
          dangerColor: Color(0xFFFF4D6D),
        );

      case TcThemeId.dracula:
        return const TcThemePalette(
          id: TcThemeId.dracula,
          brightness: Brightness.dark,
          windowBg: Color(0xFF191622),
          toolbarBg: Color(0xFF211E2E),
          paneBgEven: Color(0xFF201C2D),
          paneBgOdd: Color(0xFF262235),
          headerBg: Color(0xFF2D283E),
          footerBg: Color(0xFF211E2E),
          dividerColor: Color(0xFF44475A),
          activeBorder: Color(0xFFFF79C6),
          inactiveBorder: Color(0xFF383A4E),
          cursorActiveBg: Color(0xFF6272A4),
          cursorActiveBorder: Color(0xFFFF79C6),
          cursorActiveText: Color(0xFFFFFFFF),
          cursorInactiveBg: Color(0xFF343746),
          selectedRowBg: Color(0xFF3B3524),
          selectedText: Color(0xFFF1FA8C),
          primaryAccent: Color(0xFFFF79C6),
          secondaryAccent: Color(0xFFBD93F9),
          dirText: Color(0xFF8BE9FD),
          dirIcon: Color(0xFFBD93F9),
          fileImportantText: Color(0xFFF8F8F2),
          execText: Color(0xFF50FA7B),
          archiveText: Color(0xFFFFB86C),
          codeText: Color(0xFF8BE9FD),
          systemsCodeText: Color(0xFFFFB86C),
          mediaText: Color(0xFFFF79C6),
          semiHighlightedText: Color(0xFFD6ACFF),
          largeSizeText: Color(0xFFFFB86C),
          extBadgeText: Color(0xFFBD93F9),
          mutedText: Color(0xFF6272A4),
          hiddenFileText: Color(0xFF51597E),
          dangerColor: Color(0xFFFF5555),
        );

      case TcThemeId.emerald:
        return const TcThemePalette(
          id: TcThemeId.emerald,
          brightness: Brightness.dark,
          windowBg: Color(0xFF07110E),
          toolbarBg: Color(0xFF0C1D18),
          paneBgEven: Color(0xFF0B1915),
          paneBgOdd: Color(0xFF10231D),
          headerBg: Color(0xFF142E26),
          footerBg: Color(0xFF0C1D18),
          dividerColor: Color(0xFF1E463A),
          activeBorder: Color(0xFF10B981),
          inactiveBorder: Color(0xFF16352C),
          cursorActiveBg: Color(0xFF059669),
          cursorActiveBorder: Color(0xFF6EE7B7),
          cursorActiveText: Color(0xFFFFFFFF),
          cursorInactiveBg: Color(0xFF16382E),
          selectedRowBg: Color(0xFF362E0D),
          selectedText: Color(0xFFFBBF24),
          primaryAccent: Color(0xFF10B981),
          secondaryAccent: Color(0xFF38BDF8),
          dirText: Color(0xFF34D399),
          dirIcon: Color(0xFF10B981),
          fileImportantText: Color(0xFFECFDF5),
          execText: Color(0xFFA3E635),
          archiveText: Color(0xFFF59E0B),
          codeText: Color(0xFF2DD4BF),
          systemsCodeText: Color(0xFFFB923C),
          mediaText: Color(0xFFF472B6),
          semiHighlightedText: Color(0xFFA7F3D0),
          largeSizeText: Color(0xFFFBBF24),
          extBadgeText: Color(0xFF5EEAD4),
          mutedText: Color(0xFF4E8271),
          hiddenFileText: Color(0xFF386153),
          dangerColor: Color(0xFFF87171),
        );
    }
  }

  /// Resolves the semantic category color (Plan A) for icons, `.ext`, and badges
  Color resolveCategoryColor(DirEntryModel entry) {
    if (entry.selected) return selectedText;
    if (entry.isParent) return semiHighlightedText;
    if (entry.isAppBundle) return execText;
    if (entry.isDir) return dirIcon;
    if (entry.isHidden) return hiddenFileText;
    final ext = entry.ext.toLowerCase();
    if (_archiveExts.contains(ext)) return archiveText;
    if (_execExts.contains(ext) || entry.isExecutableScript) return execText;
    if (_systemsExts.contains(ext)) return systemsCodeText;
    if (_codeExts.contains(ext)) return codeText;
    if (_docConfigExts.contains(ext)) return semiHighlightedText;
    if (_mediaExts.contains(ext)) return mediaText;
    return mutedText;
  }

  /// Plan A Semantic Foreground: folders & app bundles get semantic color, files stay crisp high-contrast
  Color resolveEntryNameColor(
    DirEntryModel entry, {
    required bool isActiveCursor,
  }) {
    if (entry.selected) return selectedText;
    if (entry.isParent) return semiHighlightedText;
    if (entry.isHidden) return hiddenFileText;
    if (entry.isAppBundle) return execText;
    if (entry.isDir) return dirText;
    return fileImportantText;
  }

  /// Semantic accent color for the inline `.ext` suffix
  Color resolveExtColor(DirEntryModel entry, {required bool isActiveCursor}) {
    if (entry.selected) return selectedText;
    if (entry.isHidden) return hiddenFileText;
    return resolveCategoryColor(entry);
  }

  /// Heat-mapped color for the Size column (`>=100 MB` coral/pink, `>=10 MB` amber)
  Color resolveSizeColor(DirEntryModel entry, {required bool isActiveCursor}) {
    if (entry.selected) return selectedText;
    if (entry.isParent || (entry.isDir && !entry.sizeCalculated)) {
      return mutedText;
    }
    if (entry.size >= 100 * 1024 * 1024) return mediaText;
    if (entry.size >= 10 * 1024 * 1024) return largeSizeText;
    return semiHighlightedText;
  }

  /// Recency-tinted color for the Modified Date column (`Today` teal, `Yesterday` bright)
  Color resolveDateColor(DirEntryModel entry) {
    if (entry.selected) return selectedText.withValues(alpha: 0.85);
    if (entry.isModifiedToday) return codeText;
    if (entry.isModifiedYesterday) return semiHighlightedText;
    return mutedText;
  }

  /// Category-tinted icon color
  Color resolveEntryIconColor(DirEntryModel entry) {
    return resolveCategoryColor(entry);
  }

  /// Distinct guide rail & badge color per child directory depth (`L1..L5`)
  Color resolveDepthColor(int depth) {
    if (depth <= 0) return mutedText;
    final cycle = <Color>[
      primaryAccent,
      secondaryAccent,
      codeText,
      archiveText,
      mediaText,
    ];
    return cycle[(depth - 1) % cycle.length];
  }

  static const Set<String> _archiveExts = {
    'zip',
    'tar',
    'gz',
    'tgz',
    'bz2',
    'xz',
    'zst',
    '7z',
    'rar',
    'dmg',
    'pkg',
    'iso',
  };

  static const Set<String> _execExts = {
    'sh',
    'zsh',
    'bash',
    'command',
    'app',
    'bin',
    'run',
  };

  static const Set<String> _systemsExts = {
    'rs',
    'c',
    'cpp',
    'cc',
    'h',
    'hpp',
    'go',
    'zig',
    'swift',
  };

  static const Set<String> _codeExts = {
    'dart',
    'py',
    'js',
    'ts',
    'tsx',
    'jsx',
    'html',
    'css',
    'scss',
    'sql',
    'vue',
    'svelte',
    'java',
    'kt',
    'rb',
    'php',
  };

  static const Set<String> _docConfigExts = {
    'json',
    'yaml',
    'yml',
    'toml',
    'md',
    'txt',
    'xml',
    'ini',
    'env',
    'lock',
    'plist',
    'csv',
  };

  static const Set<String> _mediaExts = {
    'png',
    'jpg',
    'jpeg',
    'gif',
    'webp',
    'svg',
    'ico',
    'icns',
    'mp4',
    'mov',
    'mkv',
    'mp3',
    'wav',
    'flac',
    'pdf',
  };
}
