import 'package:flutter/cupertino.dart';
import '../../core/models.dart';
import '../../core/native_macos.dart';
import '../../core/theme_palette.dart';
import '../../state/commander_controller.dart';

class RemoteVfsModal extends StatefulWidget {
  final CommanderController controller;

  const RemoteVfsModal({super.key, required this.controller});

  @override
  State<RemoteVfsModal> createState() => _RemoteVfsModalState();
}

class _RemoteVfsModalState extends State<RemoteVfsModal> {
  static const List<(String, String)> _protocols = [
    ('sftp', 'SFTP'),
    ('ftp', 'FTP'),
    ('ftps', 'FTPS'),
    ('smb', 'SMB'),
    ('s3', 'S3 Cloud'),
    ('webdav', 'WebDAV'),
    ('webdavs', 'WebDAVS'),
  ];

  String? _editingProfileId;
  String _selectedProtocol = 'sftp';
  bool _insecureTls = false;
  bool _hasExistingKeychainSecret = false;

  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _hostCtrl = TextEditingController();
  final TextEditingController _portCtrl = TextEditingController();
  final TextEditingController _userCtrl = TextEditingController();
  final TextEditingController _secretCtrl = TextEditingController();
  final TextEditingController _pathCtrl = TextEditingController(text: '/');
  final TextEditingController _regionCtrl = TextEditingController();
  final TextEditingController _endpointCtrl = TextEditingController();
  final TextEditingController _sshKeyCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final profiles = widget.controller.vfsProfiles;
    if (profiles.isNotEmpty) {
      _loadProfileIntoForm(profiles.first);
    } else {
      _resetFormForNew();
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _userCtrl.dispose();
    _secretCtrl.dispose();
    _pathCtrl.dispose();
    _regionCtrl.dispose();
    _endpointCtrl.dispose();
    _sshKeyCtrl.dispose();
    super.dispose();
  }

  void _resetFormForNew() {
    setState(() {
      _editingProfileId = null;
      _selectedProtocol = 'sftp';
      _insecureTls = false;
      _hasExistingKeychainSecret = false;
      _nameCtrl.clear();
      _hostCtrl.clear();
      _portCtrl.clear();
      _userCtrl.clear();
      _secretCtrl.clear();
      _pathCtrl.text = '/';
      _regionCtrl.clear();
      _endpointCtrl.clear();
      _sshKeyCtrl.clear();
    });
  }

  Future<void> _loadProfileIntoForm(VfsProfileModel p) async {
    setState(() {
      _editingProfileId = p.id;
      _selectedProtocol = p.protocol;
      _insecureTls = p.insecureTls;
      _nameCtrl.text = p.name;
      _hostCtrl.text = p.host;
      _portCtrl.text = p.port > 0 ? '${p.port}' : '';
      _userCtrl.text = p.username;
      _secretCtrl.clear();
      _pathCtrl.text = p.initialPath;
      _regionCtrl.text = p.region;
      _endpointCtrl.text = p.endpoint;
      _sshKeyCtrl.text = p.sshKeyPath;
    });
    final existing = await NativeMacosBridge.loadVfsSecret(p.id);
    if (!mounted) return;
    if (_editingProfileId == p.id) {
      setState(() {
        _hasExistingKeychainSecret = existing.isNotEmpty;
      });
    }
  }

  VfsProfileModel? _buildProfileFromForm() {
    final host = _hostCtrl.text.trim();
    final endpoint = _endpointCtrl.text.trim();
    if (host.isEmpty && endpoint.isEmpty) {
      widget.controller.statusBanner =
          '⚠ Enter a hostname or endpoint URL for the remote server';
      return null;
    }
    final rawName = _nameCtrl.text.trim();
    final effectiveHost = host.isNotEmpty ? host : endpoint;
    final name = rawName.isNotEmpty
        ? rawName
        : '${remoteProtocolBadge(_selectedProtocol)} $effectiveHost';
    final id = _editingProfileId ??
        'vfs_${_selectedProtocol}_${DateTime.now().microsecondsSinceEpoch}';
    final parsedPort = int.tryParse(_portCtrl.text.trim()) ?? 0;
    var initPath = _pathCtrl.text.trim();
    if (initPath.isEmpty) {
      initPath = '/';
    } else if (!initPath.startsWith('/')) {
      initPath = '/$initPath';
    }

    return VfsProfileModel(
      id: id,
      name: name,
      protocol: _selectedProtocol,
      host: effectiveHost,
      port: parsedPort.clamp(0, 65535),
      username: _userCtrl.text.trim(),
      initialPath: initPath,
      region: _regionCtrl.text.trim(),
      endpoint: endpoint,
      sshKeyPath: _sshKeyCtrl.text.trim(),
      insecureTls: _insecureTls,
    );
  }

  Future<void> _handleSave({required bool connectAfter}) async {
    final profile = _buildProfileFromForm();
    if (profile == null) {
      setState(() {});
      return;
    }
    final typedSecret = _secretCtrl.text;
    // Only overwrite Keychain secret if user typed one or this is a brand new profile
    final String? secretToStore =
        typedSecret.isNotEmpty ? typedSecret : (_editingProfileId == null ? '' : null);
    await widget.controller.saveVfsProfile(profile, secret: secretToStore);
    if (!mounted) return;
    setState(() {
      _editingProfileId = profile.id;
      if (typedSecret.isNotEmpty) {
        _hasExistingKeychainSecret = true;
        _secretCtrl.clear();
      }
    });
    if (connectAfter) {
      await widget.controller.connectVfsProfile(profile);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final p = ctrl.palette;
    final targetLabel = ctrl.remoteModalTargetSide == PaneSide.left
        ? 'LEFT PANE'
        : 'RIGHT PANE';

    return Container(
      width: 820,
      constraints: const BoxConstraints(maxWidth: 820, maxHeight: 545),
      decoration: BoxDecoration(
        color: p.toolbarBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.primaryAccent, width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0xBB000000),
            blurRadius: 28,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(p, targetLabel),
          Flexible(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 300,
                  child: _buildSidebarList(p),
                ),
                Container(width: 1, color: p.dividerColor),
                Expanded(
                  child: _buildEditorForm(p),
                ),
              ],
            ),
          ),
          _buildFooter(p),
        ],
      ),
    );
  }

  Widget _buildHeader(TcThemePalette p, String targetLabel) {
    final ctrl = widget.controller;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      decoration: BoxDecoration(
        color: p.headerBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(10.5)),
        border: Border(bottom: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        children: [
          Icon(CupertinoIcons.cloud_fill, size: 16, color: p.primaryAccent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Remote VFS Connections (SFTP / FTP / SMB / S3 / WebDAV)',
              style: TextStyle(
                color: p.fileImportantText,
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () {
              setState(() {
                ctrl.remoteModalTargetSide =
                    ctrl.remoteModalTargetSide == PaneSide.left
                        ? PaneSide.right
                        : PaneSide.left;
              });
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: p.primaryAccent.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: p.primaryAccent, width: 1),
              ),
              child: Text(
                'Target: $targetLabel',
                style: TextStyle(
                  color: p.primaryAccent,
                  fontSize: 11,
                  fontFamily: 'Menlo',
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: _resetFormForNew,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: p.paneBgEven,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: p.dividerColor, width: 1),
              ),
              child: Text(
                '+ New',
                style: TextStyle(
                  color: p.fileImportantText,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: ctrl.closeDialog,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: p.paneBgOdd,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'Esc',
                style: TextStyle(
                  color: p.mutedText,
                  fontSize: 11,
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

  Widget _buildSidebarList(TcThemePalette p) {
    final ctrl = widget.controller;
    final profiles = ctrl.vfsProfiles;
    final sshHosts = ctrl.discoveredSshHosts;
    final cloudDrives = ctrl.discoveredCloudDrives;

    return ListView(
      padding: const EdgeInsets.all(10),
      children: [
        _sectionHeader(p, 'SAVED CONNECTIONS (${profiles.length})'),
        if (profiles.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Text(
              'No saved servers yet. Fill the form on the right and click Save & Connect.',
              style: TextStyle(color: p.mutedText, fontSize: 11),
            ),
          ),
        for (final prof in profiles) _buildSavedProfileTile(p, prof),
        if (sshHosts.isNotEmpty) ...[
          const SizedBox(height: 10),
          _sectionHeader(p, '~/.SSH/CONFIG HOSTS (${sshHosts.length})'),
          for (final h in sshHosts) _buildSshHostTile(p, h),
        ],
        if (cloudDrives.isNotEmpty) ...[
          const SizedBox(height: 10),
          _sectionHeader(p, 'MACOS CLOUD STORAGE (${cloudDrives.length})'),
          for (final d in cloudDrives) _buildCloudDriveTile(p, d),
        ],
      ],
    );
  }

  Widget _sectionHeader(TcThemePalette p, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5, left: 2),
      child: Text(
        text,
        style: TextStyle(
          color: p.mutedText,
          fontSize: 10,
          fontFamily: 'Menlo',
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
        ),
      ),
    );
  }

  Widget _buildSavedProfileTile(TcThemePalette p, VfsProfileModel prof) {
    final isEditing = _editingProfileId == prof.id;
    final badge = remoteProtocolBadge(prof.protocol);
    final subtitle = prof.username.isNotEmpty
        ? '${prof.username}@${prof.host}${prof.initialPath}'
        : '${prof.host}${prof.initialPath}';

    return GestureDetector(
      onTap: () => _loadProfileIntoForm(prof),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: isEditing
              ? p.primaryAccent.withValues(alpha: 0.14)
              : p.paneBgEven,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: isEditing ? p.primaryAccent : p.dividerColor,
            width: isEditing ? 1.4 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: p.headerBg,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: p.primaryAccent, width: 0.8),
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(
                      color: p.primaryAccent,
                      fontSize: 9.5,
                      fontFamily: 'Menlo',
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    prof.name,
                    style: TextStyle(
                      color: p.fileImportantText,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: TextStyle(
                color: p.semiHighlightedText,
                fontSize: 10.5,
                fontFamily: 'Menlo',
              ),
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                _smallPillBtn(
                  p: p,
                  label: 'Connect',
                  accent: true,
                  onTap: () => widget.controller.connectVfsProfile(prof),
                ),
                const SizedBox(width: 5),
                _smallPillBtn(
                  p: p,
                  label: '+Tab',
                  onTap: () => widget.controller.connectVfsProfile(
                    prof,
                    inNewTab: true,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: () async {
                    await widget.controller.deleteVfsProfile(prof.id);
                    if (!mounted) return;
                    if (_editingProfileId == prof.id) {
                      _resetFormForNew();
                    } else {
                      setState(() {});
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(
                      CupertinoIcons.trash,
                      size: 13,
                      color: p.dangerColor,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSshHostTile(TcThemePalette p, SshHostModel h) {
    final target = h.user.isNotEmpty ? '${h.user}@${h.hostname}' : h.hostname;
    return Container(
      margin: const EdgeInsets.only(bottom: 5),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: p.paneBgEven,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: p.dividerColor, width: 1),
      ),
      child: Row(
        children: [
          Icon(CupertinoIcons.chevron_right_2, size: 13, color: p.primaryAccent),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  h.alias,
                  style: TextStyle(
                    color: p.fileImportantText,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  target,
                  style: TextStyle(
                    color: p.mutedText,
                    fontSize: 10,
                    fontFamily: 'Menlo',
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          _smallPillBtn(
            p: p,
            label: 'SFTP',
            accent: true,
            onTap: () => widget.controller.connectSshConfigHost(h),
          ),
        ],
      ),
    );
  }

  Widget _buildCloudDriveTile(TcThemePalette p, CloudStorageDriveInfo d) {
    return Container(
      margin: const EdgeInsets.only(bottom: 5),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: p.paneBgEven,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: p.dividerColor, width: 1),
      ),
      child: Row(
        children: [
          Icon(CupertinoIcons.cloud, size: 13, color: p.primaryAccent),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              d.label,
              style: TextStyle(
                color: p.fileImportantText,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          _smallPillBtn(
            p: p,
            label: 'Open',
            onTap: () {
              final ctrl = widget.controller;
              final side = ctrl.remoteModalTargetSide;
              ctrl.closeDialog();
              ctrl.navigateToPath(d.path, side: side);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildEditorForm(TcThemePalette p) {
    final isS3 = _selectedProtocol == 's3';
    final isSftp = _selectedProtocol == 'sftp';
    final isSmb = _selectedProtocol == 'smb';
    final supportsTlsToggle = const {
      'ftps',
      'webdavs',
      's3',
    }.contains(_selectedProtocol);

    String defaultPortHint = '22';
    switch (_selectedProtocol) {
      case 'ftp':
      case 'ftps':
        defaultPortHint = '21';
        break;
      case 'smb':
        defaultPortHint = '445';
        break;
      case 'webdav':
        defaultPortHint = '80';
        break;
      case 'webdavs':
      case 's3':
        defaultPortHint = '443';
        break;
    }

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          _editingProfileId == null
              ? 'NEW REMOTE CONNECTION'
              : 'EDIT CONNECTION PROFILE',
          style: TextStyle(
            color: p.mutedText,
            fontSize: 10.5,
            fontFamily: 'Menlo',
            fontWeight: FontWeight.w800,
            letterSpacing: 0.7,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (code, label) in _protocols)
              GestureDetector(
                onTap: () => setState(() => _selectedProtocol = code),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: _selectedProtocol == code
                        ? p.primaryAccent
                        : p.paneBgEven,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: _selectedProtocol == code
                          ? p.primaryAccent
                          : p.dividerColor,
                      width: 1,
                    ),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: _selectedProtocol == code
                          ? p.cursorActiveText
                          : p.fileImportantText,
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
        _labeledField(
          p: p,
          label: 'Display Name',
          controller: _nameCtrl,
          placeholder: isS3
              ? 'Production S3 / Cloudflare R2'
              : 'Prod Server',
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              flex: 4,
              child: _labeledField(
                p: p,
                label: isS3 ? 'Host (or s3.amazonaws.com)' : 'Host / IP / URL',
                controller: _hostCtrl,
                placeholder: isS3
                    ? 's3.amazonaws.com'
                    : (isSmb ? 'nas.local' : 'server.example.com'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 1,
              child: _labeledField(
                p: p,
                label: 'Port',
                controller: _portCtrl,
                placeholder: defaultPortHint,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _labeledField(
                p: p,
                label: isS3 ? 'Access Key ID' : 'Username',
                controller: _userCtrl,
                placeholder: isS3 ? 'AKIA...' : 'deploy',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _labeledField(
                p: p,
                label: isS3
                    ? 'Secret Access Key (Keychain)'
                    : 'Password / Token (Keychain)',
                controller: _secretCtrl,
                obscureText: true,
                placeholder: _hasExistingKeychainSecret
                    ? '•••••••• (Saved in Keychain)'
                    : (isSftp ? 'Optional (uses SSH Agent)' : 'Secret'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _labeledField(
          p: p,
          label: isS3
              ? 'Initial Bucket / Prefix (e.g. /my-bucket or /)'
              : (isSmb
                    ? 'Share & Folder (e.g. /shared/docs)'
                    : 'Initial Remote Directory'),
          controller: _pathCtrl,
          placeholder: isSmb ? '/shared' : '/',
        ),
        if (isS3) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: _labeledField(
                  p: p,
                  label: 'Region',
                  controller: _regionCtrl,
                  placeholder: 'us-east-1 or auto',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 4,
                child: _labeledField(
                  p: p,
                  label: 'Custom Endpoint (R2 / MinIO / Spaces)',
                  controller: _endpointCtrl,
                  placeholder: 'https://<acct>.r2.cloudflarestorage.com',
                ),
              ),
            ],
          ),
        ],
        if (isSftp) ...[
          const SizedBox(height: 8),
          _labeledField(
            p: p,
            label: 'SSH Private Key Path (Optional — blank uses SSH_AUTH_SOCK / ~/.ssh/config)',
            controller: _sshKeyCtrl,
            placeholder: '~/.ssh/id_ed25519',
          ),
        ],
        if (supportsTlsToggle) ...[
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () => setState(() => _insecureTls = !_insecureTls),
            child: Row(
              children: [
                Icon(
                  _insecureTls
                      ? CupertinoIcons.checkmark_square_fill
                      : CupertinoIcons.square,
                  size: 15,
                  color: _insecureTls ? p.primaryAccent : p.mutedText,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Allow self-signed / internal TLS certificates',
                    style: TextStyle(
                      color: p.semiHighlightedText,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            GestureDetector(
              onTap: () => _handleSave(connectAfter: false),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: p.paneBgEven,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: p.dividerColor, width: 1),
                ),
                child: Text(
                  'Save Profile',
                  style: TextStyle(
                    color: p.fileImportantText,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () => _handleSave(connectAfter: true),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: p.primaryAccent,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      CupertinoIcons.bolt_fill,
                      size: 13,
                      color: p.cursorActiveText,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Save & Connect',
                      style: TextStyle(
                        color: p.cursorActiveText,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _labeledField({
    required TcThemePalette p,
    required String label,
    required TextEditingController controller,
    required String placeholder,
    bool obscureText = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: p.semiHighlightedText,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 3),
        CupertinoTextField(
          controller: controller,
          obscureText: obscureText,
          placeholder: placeholder,
          placeholderStyle: TextStyle(
            color: p.mutedText.withValues(alpha: 0.7),
            fontSize: 12,
            fontFamily: 'Menlo',
          ),
          style: TextStyle(
            color: p.fileImportantText,
            fontSize: 12,
            fontFamily: 'Menlo',
          ),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          decoration: BoxDecoration(
            color: p.paneBgOdd,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: p.dividerColor, width: 1),
          ),
        ),
      ],
    );
  }

  Widget _smallPillBtn({
    required TcThemePalette p,
    required String label,
    required VoidCallback onTap,
    bool accent = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: accent ? p.primaryAccent : p.headerBg,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: accent ? p.primaryAccent : p.dividerColor,
            width: 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: accent ? p.cursorActiveText : p.semiHighlightedText,
            fontSize: 10.5,
            fontFamily: 'Menlo',
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildFooter(TcThemePalette p) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: p.footerBg,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(10.5)),
        border: Border(top: BorderSide(color: p.dividerColor, width: 1)),
      ),
      child: Row(
        children: [
          Icon(CupertinoIcons.lock_shield_fill, size: 13, color: p.primaryAccent),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'macOS Keychain (Security.framework) • OpenSSH ControlMaster • AWS SigV4 • F4 Auto-Upload',
              style: TextStyle(
                color: p.mutedText,
                fontSize: 10.5,
                fontFamily: 'Menlo',
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '⌘K / Ctrl+F',
            style: TextStyle(
              color: p.primaryAccent,
              fontSize: 10.5,
              fontFamily: 'Menlo',
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
