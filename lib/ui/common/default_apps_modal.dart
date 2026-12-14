import 'package:flutter/cupertino.dart';
import '../../core/native_macos.dart';
import '../../core/theme_palette.dart';
import '../../state/commander_controller.dart';

class DefaultAppsModal extends StatefulWidget {
  final CommanderController controller;

  const DefaultAppsModal({super.key, required this.controller});

  @override
  State<DefaultAppsModal> createState() => _DefaultAppsModalState();
}

class _DefaultAppsModalState extends State<DefaultAppsModal> {
  final TextEditingController _extInputController = TextEditingController();
  late final List<OpenWithAppInfo> _editors;
  late final List<OpenWithAppInfo> _terminals;

  @override
  void initState() {
    super.initState();
    _editors = NativeMacosBridge.discoverInstalledEditorsAndViewers();
    _terminals = NativeMacosBridge.discoverInstalledTerminals();
    final focusedExt = widget.controller.focusedEntry?.ext ?? '';
    if (focusedExt.isNotEmpty) {
      _extInputController.text = focusedExt.toLowerCase();
    }
  }

  @override
  void dispose() {
    _extInputController.dispose();
    super.dispose();
  }

  String _shortAppName(String? appPath, String emptyLabel) {
    if (appPath == null || appPath.isEmpty) return emptyLabel;
    return appPath.split('/').last.replaceAll('.app', '');
  }

  void _addTypedExtension() {
    final clean = _extInputController.text
        .trim()
        .toLowerCase()
        .replaceAll('.', '');
    if (clean.isEmpty) return;
    final defaultEditor = widget.controller.defaultGlobalEditor.isNotEmpty
        ? widget.controller.defaultGlobalEditor
        : _editors.first.path;
    widget.controller.setExtensionDefaultApp(clean, editApp: defaultEditor);
    _extInputController.clear();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final p = ctrl.palette;

    final allExts = <String>{
      ...ctrl.defaultOpenAppsByExt.keys,
      ...ctrl.defaultEditAppsByExt.keys,
    }.toList()..sort();

    return CupertinoTheme(
      data: CupertinoThemeData(
        brightness: p.brightness,
        primaryColor: p.primaryAccent,
      ),
      child: Container(
        width: 720,
      constraints: const BoxConstraints(maxHeight: 580),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: p.toolbarBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.activeBorder, width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0xCC000000),
            blurRadius: 30,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Default Apps — Open (Enter) vs. Edit (F4)',
                      style: TextStyle(
                        color: p.fileImportantText,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Configure global F4 editor, terminal app, and per-extension Open / Edit associations',
                      style: TextStyle(color: p.mutedText, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              GestureDetector(
                onTap: ctrl.closeDialog,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: p.headerBg,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: p.dividerColor, width: 1),
                  ),
                  child: Text(
                    'Esc / Done',
                    style: TextStyle(
                      color: p.semiHighlightedText,
                      fontSize: 11,
                      fontFamily: 'Menlo',
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(height: 1, color: p.dividerColor),
          const SizedBox(height: 12),

          // Global Default Editor (F4)
          _buildGlobalSection(
            p: p,
            title: 'Global Default F4 Editor',
            subtitle:
                'Used when pressing F4 on any file without a custom .ext Edit rule',
            accent: p.execText,
            selectedPath: ctrl.defaultGlobalEditor,
            emptyOptionLabel: 'Ask in Palette',
            apps: _editors,
            onSelect: ctrl.setDefaultGlobalEditor,
            onBrowse: ctrl.browseForDefaultGlobalEditor,
          ),
          const SizedBox(height: 10),

          // Global Default Terminal
          _buildGlobalSection(
            p: p,
            title: 'Default Terminal Application',
            subtitle: 'Used by the Toolbar Terminal button',
            accent: p.codeText,
            selectedPath: ctrl.defaultTerminalApp,
            emptyOptionLabel: 'macOS Terminal',
            apps: _terminals,
            onSelect: ctrl.setDefaultTerminalApp,
            onBrowse: ctrl.browseForDefaultTerminalApp,
          ),
          const SizedBox(height: 12),
          Container(height: 1, color: p.dividerColor),
          const SizedBox(height: 10),

          // Add Extension Rule Bar
          Row(
            children: [
              Text(
                'Per-Extension Rules (.ext)',
                style: TextStyle(
                  color: p.fileImportantText,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              SizedBox(
                width: 120,
                height: 26,
                child: CupertinoTextField(
                  controller: _extInputController,
                  placeholder: 'e.g. md, svg, rs',
                  placeholderStyle: TextStyle(
                    color: p.mutedText,
                    fontSize: 11,
                    fontFamily: 'Menlo',
                  ),
                  style: TextStyle(
                    color: p.fileImportantText,
                    fontSize: 11.5,
                    fontFamily: 'Menlo',
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: p.paneBgEven,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: p.dividerColor, width: 1),
                  ),
                  onSubmitted: (_) => _addTypedExtension(),
                ),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: _addTypedExtension,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: p.primaryAccent.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: p.primaryAccent, width: 1),
                  ),
                  child: Text(
                    '+ Add .ext Rule',
                    style: TextStyle(
                      color: p.primaryAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Extension Rules Table
          Flexible(
            child: allExts.isEmpty
                ? Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: p.paneBgEven,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: p.dividerColor, width: 1),
                    ),
                    child: Text(
                      'No per-extension overrides saved yet. Type an extension above (like "md" or "sh") or check [Save Default Open / Edit] inside the Open With palette (⇧Enter / ⌘O / ⇧F4).',
                      style: TextStyle(color: p.mutedText, fontSize: 11.5),
                    ),
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: allExts.length,
                    itemBuilder: (context, idx) {
                      final ext = allExts[idx];
                      final openPath = ctrl.defaultOpenAppsByExt[ext];
                      final editPath = ctrl.defaultEditAppsByExt[ext];
                      return _buildExtRow(ctrl, p, ext, openPath, editPath);
                    },
                  ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildGlobalSection({
    required TcThemePalette p,
    required String title,
    required String subtitle,
    required Color accent,
    required String selectedPath,
    required String emptyOptionLabel,
    required List<OpenWithAppInfo> apps,
    required ValueChanged<String> onSelect,
    required VoidCallback onBrowse,
  }) {
    final isCustomUnlisted =
        selectedPath.isNotEmpty && apps.every((a) => a.path != selectedPath);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: p.paneBgEven,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.dividerColor, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: accent,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(color: p.mutedText, fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              GestureDetector(
                onTap: onBrowse,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: p.headerBg,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: p.dividerColor, width: 1),
                  ),
                  child: Text(
                    'Browse .app…',
                    style: TextStyle(
                      color: p.primaryAccent,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _appChip(
                p: p,
                label: emptyOptionLabel,
                selected: selectedPath.isEmpty,
                accent: accent,
                onTap: () => onSelect(''),
              ),
              for (final app in apps)
                _appChip(
                  p: p,
                  label: app.name,
                  selected: selectedPath == app.path,
                  accent: accent,
                  onTap: () => onSelect(app.path),
                ),
              if (isCustomUnlisted)
                _appChip(
                  p: p,
                  label: _shortAppName(selectedPath, ''),
                  selected: true,
                  accent: accent,
                  onTap: () {},
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _appChip({
    required TcThemePalette p,
    required String label,
    required bool selected,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.22) : p.headerBg,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: selected ? accent : p.dividerColor,
            width: selected ? 1.3 : 1.0,
          ),
        ),
        child: Text(
          selected ? '✓ $label' : label,
          style: TextStyle(
            color: selected ? accent : p.semiHighlightedText,
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _buildExtRow(
    CommanderController ctrl,
    TcThemePalette p,
    String ext,
    String? openPath,
    String? editPath,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 5),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: p.paneBgEven,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: p.dividerColor, width: 1),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              '.$ext',
              style: TextStyle(
                color: p.primaryAccent,
                fontSize: 12,
                fontFamily: 'Menlo',
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Expanded(
            child: _roleSelectorCell(
              p: p,
              roleLabel: 'Open (↵):',
              appName: _shortAppName(openPath, 'macOS Default'),
              isCustom: openPath != null && openPath.isNotEmpty,
              accent: p.primaryAccent,
              onCycleNext: () {
                final nextPath = _cycleApp(openPath, _editors);
                ctrl.setExtensionDefaultApp(ext, openApp: nextPath);
              },
              onBrowse: () =>
                  ctrl.pickCustomAppForExtension(ext, forEdit: false),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _roleSelectorCell(
              p: p,
              roleLabel: 'Edit (F4):',
              appName: _shortAppName(editPath, 'Global F4'),
              isCustom: editPath != null && editPath.isNotEmpty,
              accent: p.execText,
              onCycleNext: () {
                final nextPath = _cycleApp(editPath, _editors);
                ctrl.setExtensionDefaultApp(ext, editApp: nextPath);
              },
              onBrowse: () =>
                  ctrl.pickCustomAppForExtension(ext, forEdit: true),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => ctrl.removeExtensionRule(ext),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              decoration: BoxDecoration(
                color: p.dangerColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                '✕',
                style: TextStyle(
                  color: p.dangerColor,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _cycleApp(String? current, List<OpenWithAppInfo> pool) {
    if (pool.isEmpty) return '';
    if (current == null || current.isEmpty) return pool.first.path;
    final idx = pool.indexWhere((a) => a.path == current);
    if (idx < 0 || idx + 1 >= pool.length) return '';
    return pool[idx + 1].path;
  }

  Widget _roleSelectorCell({
    required TcThemePalette p,
    required String roleLabel,
    required String appName,
    required bool isCustom,
    required Color accent,
    required VoidCallback onCycleNext,
    required VoidCallback onBrowse,
  }) {
    return Row(
      children: [
        Text(
          roleLabel,
          style: TextStyle(
            color: p.mutedText,
            fontSize: 10.5,
            fontFamily: 'Menlo',
          ),
        ),
        const SizedBox(width: 5),
        Expanded(
          child: GestureDetector(
            onTap: onCycleNext,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: isCustom ? accent.withValues(alpha: 0.18) : p.headerBg,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: isCustom
                      ? accent.withValues(alpha: 0.65)
                      : p.dividerColor,
                  width: 1,
                ),
              ),
              child: Text(
                '$appName ⟳',
                style: TextStyle(
                  color: isCustom ? accent : p.semiHighlightedText,
                  fontSize: 11,
                  fontWeight: isCustom ? FontWeight.w700 : FontWeight.w500,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        GestureDetector(
          onTap: onBrowse,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
            decoration: BoxDecoration(
              color: p.headerBg,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: p.dividerColor, width: 1),
            ),
            child: Text(
              '…',
              style: TextStyle(
                color: p.primaryAccent,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
