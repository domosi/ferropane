import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'models.dart';

typedef _TcStringFreeC = ffi.Void Function(ffi.Pointer<Utf8>);
typedef _TcStringFreeDart = void Function(ffi.Pointer<Utf8>);

typedef _TcPaneCreateC = ffi.Uint32 Function(ffi.Pointer<Utf8>);
typedef _TcPaneCreateDart = int Function(ffi.Pointer<Utf8>);

typedef _TcPaneDestroyC = ffi.Void Function(ffi.Uint32);
typedef _TcPaneDestroyDart = void Function(int);

typedef _TcPaneLoadDirC = ffi.Bool Function(ffi.Uint32, ffi.Pointer<Utf8>);
typedef _TcPaneLoadDirDart = bool Function(int, ffi.Pointer<Utf8>);

typedef _TcPaneReloadC = ffi.Void Function(ffi.Uint32);
typedef _TcPaneReloadDart = void Function(int);

typedef _TcPaneSetSortC = ffi.Void Function(ffi.Uint32, ffi.Uint8, ffi.Bool);
typedef _TcPaneSetSortDart = void Function(int, int, bool);

typedef _TcPaneSetHiddenC = ffi.Void Function(ffi.Uint32, ffi.Bool);
typedef _TcPaneSetHiddenDart = void Function(int, bool);

typedef _TcPaneSetMaxDepthC = ffi.Void Function(ffi.Uint32, ffi.Uint8);
typedef _TcPaneSetMaxDepthDart = void Function(int, int);

typedef _TcPaneSetBranchViewC =
    ffi.Void Function(ffi.Uint32, ffi.Bool, ffi.Bool);
typedef _TcPaneSetBranchViewDart = void Function(int, bool, bool);

typedef _TcPaneLoadVirtualC =
    ffi.Void Function(ffi.Uint32, ffi.Pointer<Utf8>, ffi.Pointer<Utf8>);
typedef _TcPaneLoadVirtualDart =
    void Function(int, ffi.Pointer<Utf8>, ffi.Pointer<Utf8>);

typedef _TcPaneCalcAllDirsC = ffi.Size Function(ffi.Uint32);
typedef _TcPaneCalcAllDirsDart = int Function(int);

typedef _TcPaneSelectSameExtC =
    ffi.Size Function(ffi.Uint32, ffi.Pointer<Utf8>, ffi.Bool);
typedef _TcPaneSelectSameExtDart =
    int Function(int, ffi.Pointer<Utf8>, bool);

typedef _TcPaneRestoreSelC =
    ffi.Size Function(ffi.Uint32, ffi.Pointer<Utf8>);
typedef _TcPaneRestoreSelDart = int Function(int, ffi.Pointer<Utf8>);

typedef _TcPaneToggleDirExpandC =
    ffi.Bool Function(ffi.Uint32, ffi.Pointer<Utf8>);
typedef _TcPaneToggleDirExpandDart = bool Function(int, ffi.Pointer<Utf8>);

typedef _TcPaneSetFilterC = ffi.Void Function(ffi.Uint32, ffi.Pointer<Utf8>);
typedef _TcPaneSetFilterDart = void Function(int, ffi.Pointer<Utf8>);

typedef _TcPaneToggleSelectC =
    ffi.Bool Function(ffi.Uint32, ffi.Size, ffi.Bool);
typedef _TcPaneToggleSelectDart = bool Function(int, int, bool);

typedef _TcPaneSetRowSelectC =
    ffi.Bool Function(ffi.Uint32, ffi.Size, ffi.Bool);
typedef _TcPaneSetRowSelectDart = bool Function(int, int, bool);

typedef _TcPaneSetRangeSelectC =
    ffi.Void Function(ffi.Uint32, ffi.Size, ffi.Size, ffi.Bool, ffi.Bool);
typedef _TcPaneSetRangeSelectDart = void Function(int, int, int, bool, bool);

typedef _TcPaneSelectAllC = ffi.Void Function(ffi.Uint32, ffi.Bool);
typedef _TcPaneSelectAllDart = void Function(int, bool);

typedef _TcPaneInvertSelectC = ffi.Void Function(ffi.Uint32, ffi.Bool);
typedef _TcPaneInvertSelectDart = void Function(int, bool);

typedef _TcPaneSelectPatternC =
    ffi.Void Function(ffi.Uint32, ffi.Pointer<Utf8>, ffi.Bool);
typedef _TcPaneSelectPatternDart = void Function(int, ffi.Pointer<Utf8>, bool);

typedef _TcPaneSummaryJsonC = ffi.Pointer<Utf8> Function(ffi.Uint32);
typedef _TcPaneSummaryJsonDart = ffi.Pointer<Utf8> Function(int);

typedef _TcPaneSliceJsonC =
    ffi.Pointer<Utf8> Function(ffi.Uint32, ffi.Size, ffi.Size);
typedef _TcPaneSliceJsonDart = ffi.Pointer<Utf8> Function(int, int, int);

typedef _TcPaneSelectedPathsJsonC = ffi.Pointer<Utf8> Function(ffi.Uint32);
typedef _TcPaneSelectedPathsJsonDart = ffi.Pointer<Utf8> Function(int);

typedef _TcOpsOneStrC = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>);
typedef _TcOpsOneStrDart = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>);

typedef _TcOpsTwoStrC =
    ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>, ffi.Pointer<Utf8>);
typedef _TcOpsTwoStrDart =
    ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>, ffi.Pointer<Utf8>);

typedef _TcOpsThreeStrC =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
    );
typedef _TcOpsThreeStrDart =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
    );

typedef _TcOpsCheckConflictsC =
    ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>, ffi.Pointer<Utf8>, ffi.Bool);
typedef _TcOpsCheckConflictsDart =
    ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>, ffi.Pointer<Utf8>, bool);

typedef _TcOpsDeleteC =
    ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>, ffi.Bool);
typedef _TcOpsDeleteDart =
    ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>, bool);

typedef _TcTransferEnqueueC =
    ffi.Uint64 Function(
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Bool,
    );
typedef _TcTransferEnqueueDart =
    int Function(
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      bool,
    );

typedef _TcNoArgsJsonC = ffi.Pointer<Utf8> Function();
typedef _TcNoArgsJsonDart = ffi.Pointer<Utf8> Function();

typedef _TcTransferCancelC = ffi.Bool Function(ffi.Uint64);
typedef _TcTransferCancelDart = bool Function(int);

typedef _TcNoArgsVoidC = ffi.Void Function();
typedef _TcNoArgsVoidDart = void Function();

typedef _TcListerReadC =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<Utf8>,
      ffi.Uint64,
      ffi.Size,
      ffi.Bool,
    );
typedef _TcListerReadDart =
    ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>, int, int, bool);

typedef _TcListerReadExC =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<Utf8>,
      ffi.Uint64,
      ffi.Size,
      ffi.Uint8,
      ffi.Pointer<Utf8>,
    );
typedef _TcListerReadExDart =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<Utf8>,
      int,
      int,
      int,
      ffi.Pointer<Utf8>,
    );

typedef _TcListerSearchC =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Uint64,
      ffi.Bool,
      ffi.Bool,
      ffi.Bool,
      ffi.Bool,
    );
typedef _TcListerSearchDart =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      int,
      bool,
      bool,
      bool,
      bool,
    );

typedef _TcCompareDirsC =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Bool,
      ffi.Bool,
    );
typedef _TcCompareDirsDart =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      bool,
      bool,
    );

typedef _TcCompareDirsExC =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Bool,
      ffi.Bool,
      ffi.Pointer<Utf8>,
    );
typedef _TcCompareDirsExDart =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      bool,
      bool,
      ffi.Pointer<Utf8>,
    );

typedef _TcSearchDirC =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Bool,
      ffi.Bool,
      ffi.Size,
    );
typedef _TcSearchDirDart =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      bool,
      bool,
      int,
    );

typedef _TcSearchDirExC =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
    );
typedef _TcSearchDirExDart =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
    );

typedef _TcArchiveInspectC =
    ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>, ffi.Size);
typedef _TcArchiveInspectDart =
    ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>, int);

typedef _TcArchivePackC =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Bool,
    );
typedef _TcArchivePackDart =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      ffi.Pointer<Utf8>,
      bool,
    );

typedef _TcAttrsApplyC =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<Utf8>,
      ffi.Uint32,
      ffi.Bool,
      ffi.Int64,
      ffi.Bool,
      ffi.Bool,
      ffi.Bool,
    );
typedef _TcAttrsApplyDart =
    ffi.Pointer<Utf8> Function(
      ffi.Pointer<Utf8>,
      int,
      bool,
      int,
      bool,
      bool,
      bool,
    );

typedef _TcVfsBoolStrC = ffi.Bool Function(ffi.Pointer<Utf8>);
typedef _TcVfsBoolStrDart = bool Function(ffi.Pointer<Utf8>);

typedef _TcVfsVoidTwoStrC =
    ffi.Void Function(ffi.Pointer<Utf8>, ffi.Pointer<Utf8>);
typedef _TcVfsVoidTwoStrDart =
    void Function(ffi.Pointer<Utf8>, ffi.Pointer<Utf8>);

typedef _TcVfsAsyncStartC = ffi.Uint64 Function(ffi.Uint32, ffi.Pointer<Utf8>);
typedef _TcVfsAsyncStartDart = int Function(int, ffi.Pointer<Utf8>);

typedef _TcVfsAsyncPollC =
    ffi.Pointer<Utf8> Function(ffi.Uint32, ffi.Uint64);
typedef _TcVfsAsyncPollDart = ffi.Pointer<Utf8> Function(int, int);

typedef _TcVfsAsyncCancelC = ffi.Bool Function(ffi.Uint32);
typedef _TcVfsAsyncCancelDart = bool Function(int);

class TcRustBridge {
  static TcRustBridge? _instance;
  static TcRustBridge get instance => _instance ??= TcRustBridge._init();

  late final ffi.DynamicLibrary _lib;
  late final _TcStringFreeDart _stringFree;
  late final _TcPaneCreateDart _paneCreate;
  late final _TcPaneDestroyDart _paneDestroy;
  late final _TcPaneLoadDirDart _paneLoadDir;
  late final _TcPaneReloadDart _paneReload;
  late final _TcPaneSetSortDart _paneSetSort;
  late final _TcPaneSetHiddenDart _paneSetHidden;
  late final _TcPaneSetMaxDepthDart _paneSetMaxDepth;
  late final _TcPaneSetBranchViewDart _paneSetBranchView;
  late final _TcPaneLoadVirtualDart _paneLoadVirtual;
  late final _TcPaneCalcAllDirsDart _paneCalcAllDirs;
  late final _TcPaneSelectSameExtDart _paneSelectSameExt;
  late final _TcPaneRestoreSelDart _paneRestoreSelection;
  late final _TcPaneToggleDirExpandDart _paneToggleDirExpand;
  late final _TcPaneSetFilterDart _paneSetFilter;
  late final _TcPaneToggleSelectDart _paneToggleSelect;
  late final _TcPaneSetRowSelectDart _paneSetRowSelect;
  late final _TcPaneSetRangeSelectDart _paneSetRangeSelect;
  late final _TcPaneSelectAllDart _paneSelectAll;
  late final _TcPaneInvertSelectDart _paneInvertSelect;
  late final _TcPaneSelectPatternDart _paneSelectPattern;
  late final _TcPaneSummaryJsonDart _paneSummaryJson;
  late final _TcPaneSliceJsonDart _paneSliceJson;
  late final _TcPaneSelectedPathsJsonDart _paneSelectedPathsJson;

  late final _TcOpsCheckConflictsDart _opsCheckConflicts;
  late final _TcOpsTwoStrDart _opsCopy;
  late final _TcOpsThreeStrDart _opsCopyWithPolicy;
  late final _TcOpsTwoStrDart _opsMove;
  late final _TcOpsThreeStrDart _opsMoveWithPolicy;
  late final _TcOpsTwoStrDart _opsMkdir;
  late final _TcOpsTwoStrDart _opsCreateFile;
  late final _TcOpsDeleteDart _opsDelete;

  late final _TcTransferEnqueueDart _transferEnqueue;
  late final _TcNoArgsJsonDart _transferStatus;
  late final _TcTransferCancelDart _transferCancel;
  late final _TcNoArgsVoidDart _transferClearFinished;

  late final _TcListerReadDart _listerRead;
  late final _TcListerReadExDart _listerReadEx;
  late final _TcListerSearchDart _listerSearch;

  late final _TcCompareDirsDart _compareDirs;
  late final _TcCompareDirsExDart _compareDirsEx;
  late final _TcCompareDirsDart _diffFiles;

  late final _TcSearchDirDart _searchDir;
  late final _TcSearchDirExDart _searchDirEx;

  late final _TcArchiveInspectDart _archiveInspect;
  late final _TcArchivePackDart _archivePack;
  late final _TcOpsTwoStrDart _archiveUnpack;

  late final _TcOpsOneStrDart _attrsInspect;
  late final _TcAttrsApplyDart _attrsApply;

  late final _TcOpsOneStrDart _checksumCompute;
  late final _TcOpsOneStrDart _checksumVerify;

  late final _TcVfsBoolStrDart _vfsUpsertProfile;
  late final _TcVfsBoolStrDart _vfsRemoveProfile;
  late final _TcNoArgsJsonDart _vfsListProfiles;
  late final _TcVfsVoidTwoStrDart _vfsSetSecret;
  late final _TcNoArgsJsonDart _vfsDiscoverSshHosts;
  late final _TcVfsAsyncStartDart _vfsListAsyncStart;
  late final _TcVfsAsyncPollDart _vfsListAsyncPoll;
  late final _TcVfsAsyncCancelDart _vfsListAsyncCancel;
  late final _TcOpsTwoStrDart _vfsDownloadTemp;
  late final _TcOpsTwoStrDart _vfsUploadFile;

  TcRustBridge._init() {
    _lib = _openLibrary();
    _stringFree = _lib
        .lookupFunction<_TcStringFreeC, _TcStringFreeDart>('tc_string_free');
    _paneCreate = _lib
        .lookupFunction<_TcPaneCreateC, _TcPaneCreateDart>('tc_pane_create');
    _paneDestroy = _lib
        .lookupFunction<_TcPaneDestroyC, _TcPaneDestroyDart>('tc_pane_destroy');
    _paneLoadDir = _lib
        .lookupFunction<_TcPaneLoadDirC, _TcPaneLoadDirDart>('tc_pane_load_dir');
    _paneReload = _lib
        .lookupFunction<_TcPaneReloadC, _TcPaneReloadDart>('tc_pane_reload');
    _paneSetSort = _lib
        .lookupFunction<_TcPaneSetSortC, _TcPaneSetSortDart>('tc_pane_set_sort');
    _paneSetHidden = _lib
        .lookupFunction<_TcPaneSetHiddenC, _TcPaneSetHiddenDart>(
          'tc_pane_set_hidden',
        );
    _paneSetMaxDepth = _lib
        .lookupFunction<_TcPaneSetMaxDepthC, _TcPaneSetMaxDepthDart>(
          'tc_pane_set_max_depth',
        );
    _paneSetBranchView = _lib
        .lookupFunction<_TcPaneSetBranchViewC, _TcPaneSetBranchViewDart>(
          'tc_pane_set_branch_view',
        );
    _paneLoadVirtual = _lib
        .lookupFunction<_TcPaneLoadVirtualC, _TcPaneLoadVirtualDart>(
          'tc_pane_load_virtual_paths',
        );
    _paneCalcAllDirs = _lib
        .lookupFunction<_TcPaneCalcAllDirsC, _TcPaneCalcAllDirsDart>(
          'tc_pane_calc_all_dir_sizes',
        );
    _paneSelectSameExt = _lib
        .lookupFunction<_TcPaneSelectSameExtC, _TcPaneSelectSameExtDart>(
          'tc_pane_select_same_ext',
        );
    _paneRestoreSelection = _lib
        .lookupFunction<_TcPaneRestoreSelC, _TcPaneRestoreSelDart>(
          'tc_pane_restore_selection',
        );
    _paneToggleDirExpand = _lib
        .lookupFunction<_TcPaneToggleDirExpandC, _TcPaneToggleDirExpandDart>(
          'tc_pane_toggle_dir_expand',
        );
    _paneSetFilter = _lib
        .lookupFunction<_TcPaneSetFilterC, _TcPaneSetFilterDart>(
          'tc_pane_set_filter',
        );
    _paneToggleSelect = _lib
        .lookupFunction<_TcPaneToggleSelectC, _TcPaneToggleSelectDart>(
          'tc_pane_toggle_select',
        );
    _paneSetRowSelect = _lib
        .lookupFunction<_TcPaneSetRowSelectC, _TcPaneSetRowSelectDart>(
          'tc_pane_set_row_select',
        );
    _paneSetRangeSelect = _lib
        .lookupFunction<_TcPaneSetRangeSelectC, _TcPaneSetRangeSelectDart>(
          'tc_pane_set_range_select',
        );
    _paneSelectAll = _lib
        .lookupFunction<_TcPaneSelectAllC, _TcPaneSelectAllDart>(
          'tc_pane_select_all',
        );
    _paneInvertSelect = _lib
        .lookupFunction<_TcPaneInvertSelectC, _TcPaneInvertSelectDart>(
          'tc_pane_invert_selection',
        );
    _paneSelectPattern = _lib
        .lookupFunction<_TcPaneSelectPatternC, _TcPaneSelectPatternDart>(
          'tc_pane_select_pattern',
        );
    _paneSummaryJson = _lib
        .lookupFunction<_TcPaneSummaryJsonC, _TcPaneSummaryJsonDart>(
          'tc_pane_summary_json',
        );
    _paneSliceJson = _lib
        .lookupFunction<_TcPaneSliceJsonC, _TcPaneSliceJsonDart>(
          'tc_pane_slice_json',
        );
    _paneSelectedPathsJson = _lib
        .lookupFunction<
          _TcPaneSelectedPathsJsonC,
          _TcPaneSelectedPathsJsonDart
        >('tc_pane_selected_paths_json');

    _opsCheckConflicts = _lib
        .lookupFunction<_TcOpsCheckConflictsC, _TcOpsCheckConflictsDart>(
          'tc_ops_check_conflicts',
        );
    _opsCopy = _lib
        .lookupFunction<_TcOpsTwoStrC, _TcOpsTwoStrDart>('tc_ops_copy');
    _opsCopyWithPolicy = _lib
        .lookupFunction<_TcOpsThreeStrC, _TcOpsThreeStrDart>(
          'tc_ops_copy_with_policy',
        );
    _opsMove = _lib
        .lookupFunction<_TcOpsTwoStrC, _TcOpsTwoStrDart>('tc_ops_move');
    _opsMoveWithPolicy = _lib
        .lookupFunction<_TcOpsThreeStrC, _TcOpsThreeStrDart>(
          'tc_ops_move_with_policy',
        );
    _opsMkdir = _lib
        .lookupFunction<_TcOpsTwoStrC, _TcOpsTwoStrDart>('tc_ops_mkdir');
    _opsCreateFile = _lib
        .lookupFunction<_TcOpsTwoStrC, _TcOpsTwoStrDart>('tc_ops_create_file');
    _opsDelete = _lib
        .lookupFunction<_TcOpsDeleteC, _TcOpsDeleteDart>('tc_ops_delete');

    _transferEnqueue = _lib
        .lookupFunction<_TcTransferEnqueueC, _TcTransferEnqueueDart>(
          'tc_transfer_enqueue',
        );
    _transferStatus = _lib
        .lookupFunction<_TcNoArgsJsonC, _TcNoArgsJsonDart>(
          'tc_transfer_status_json',
        );
    _transferCancel = _lib
        .lookupFunction<_TcTransferCancelC, _TcTransferCancelDart>(
          'tc_transfer_cancel',
        );
    _transferClearFinished = _lib
        .lookupFunction<_TcNoArgsVoidC, _TcNoArgsVoidDart>(
          'tc_transfer_clear_finished',
        );

    _listerRead = _lib
        .lookupFunction<_TcListerReadC, _TcListerReadDart>('tc_lister_read');
    _listerReadEx = _lib
        .lookupFunction<_TcListerReadExC, _TcListerReadExDart>(
          'tc_lister_read_ex',
        );
    _listerSearch = _lib
        .lookupFunction<_TcListerSearchC, _TcListerSearchDart>(
          'tc_lister_search',
        );

    _compareDirs = _lib
        .lookupFunction<_TcCompareDirsC, _TcCompareDirsDart>('tc_compare_dirs');
    _compareDirsEx = _lib
        .lookupFunction<_TcCompareDirsExC, _TcCompareDirsExDart>(
          'tc_compare_dirs_ex',
        );
    _diffFiles = _lib
        .lookupFunction<_TcCompareDirsC, _TcCompareDirsDart>('tc_diff_files');

    _searchDir = _lib
        .lookupFunction<_TcSearchDirC, _TcSearchDirDart>('tc_search_dir');
    _searchDirEx = _lib
        .lookupFunction<_TcSearchDirExC, _TcSearchDirExDart>(
          'tc_search_dir_ex',
        );

    _archiveInspect = _lib
        .lookupFunction<_TcArchiveInspectC, _TcArchiveInspectDart>(
          'tc_archive_inspect',
        );
    _archivePack = _lib
        .lookupFunction<_TcArchivePackC, _TcArchivePackDart>('tc_archive_pack');
    _archiveUnpack = _lib
        .lookupFunction<_TcOpsTwoStrC, _TcOpsTwoStrDart>('tc_archive_unpack');

    _attrsInspect = _lib
        .lookupFunction<_TcOpsOneStrC, _TcOpsOneStrDart>('tc_attrs_inspect');
    _attrsApply = _lib
        .lookupFunction<_TcAttrsApplyC, _TcAttrsApplyDart>('tc_attrs_apply');

    _checksumCompute = _lib
        .lookupFunction<_TcOpsOneStrC, _TcOpsOneStrDart>('tc_checksum_compute');
    _checksumVerify = _lib
        .lookupFunction<_TcOpsOneStrC, _TcOpsOneStrDart>('tc_checksum_verify');

    _vfsUpsertProfile = _lib
        .lookupFunction<_TcVfsBoolStrC, _TcVfsBoolStrDart>(
          'tc_vfs_upsert_profile',
        );
    _vfsRemoveProfile = _lib
        .lookupFunction<_TcVfsBoolStrC, _TcVfsBoolStrDart>(
          'tc_vfs_remove_profile',
        );
    _vfsListProfiles = _lib
        .lookupFunction<_TcNoArgsJsonC, _TcNoArgsJsonDart>(
          'tc_vfs_list_profiles_json',
        );
    _vfsSetSecret = _lib
        .lookupFunction<_TcVfsVoidTwoStrC, _TcVfsVoidTwoStrDart>(
          'tc_vfs_set_secret',
        );
    _vfsDiscoverSshHosts = _lib
        .lookupFunction<_TcNoArgsJsonC, _TcNoArgsJsonDart>(
          'tc_vfs_discover_ssh_hosts_json',
        );
    _vfsListAsyncStart = _lib
        .lookupFunction<_TcVfsAsyncStartC, _TcVfsAsyncStartDart>(
          'tc_vfs_list_async_start',
        );
    _vfsListAsyncPoll = _lib
        .lookupFunction<_TcVfsAsyncPollC, _TcVfsAsyncPollDart>(
          'tc_vfs_list_async_poll',
        );
    _vfsListAsyncCancel = _lib
        .lookupFunction<_TcVfsAsyncCancelC, _TcVfsAsyncCancelDart>(
          'tc_vfs_list_async_cancel',
        );
    _vfsDownloadTemp = _lib
        .lookupFunction<_TcOpsTwoStrC, _TcOpsTwoStrDart>(
          'tc_vfs_download_temp',
        );
    _vfsUploadFile = _lib
        .lookupFunction<_TcOpsTwoStrC, _TcOpsTwoStrDart>('tc_vfs_upload_file');
  }

  static ffi.DynamicLibrary _openLibrary() {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = <String>[
      '$exeDir/../Frameworks/libtc_core.dylib',
      '${Directory.current.path}/rust/target/release/libtc_core.dylib',
      '${Directory.current.path}/rust/target/debug/libtc_core.dylib',
      '/Users/domosi/dev/ferropane/rust/target/release/libtc_core.dylib',
      '/Users/domosi/dev/ferropane/rust/target/debug/libtc_core.dylib',
      '/Users/domosi/dev/tc-mac/rust/target/release/libtc_core.dylib',
      '/Users/domosi/dev/tc-mac/rust/target/debug/libtc_core.dylib',
    ];
    for (final path in candidates) {
      if (File(path).existsSync()) {
        return ffi.DynamicLibrary.open(path);
      }
    }
    return ffi.DynamicLibrary.open('libtc_core.dylib');
  }

  String _consumeRustString(ffi.Pointer<Utf8> ptr) {
    if (ptr == ffi.nullptr) return '';
    try {
      return ptr.toDartString();
    } finally {
      _stringFree(ptr);
    }
  }

  int createPane(String initialPath) {
    final cPath = initialPath.toNativeUtf8();
    try {
      return _paneCreate(cPath);
    } finally {
      calloc.free(cPath);
    }
  }

  void destroyPane(int paneId) => _paneDestroy(paneId);

  bool loadDirectory(int paneId, String path) {
    final cPath = path.toNativeUtf8();
    try {
      return _paneLoadDir(paneId, cPath);
    } finally {
      calloc.free(cPath);
    }
  }

  void reloadPane(int paneId) => _paneReload(paneId);

  void setSort(int paneId, SortField field, bool ascending) {
    _paneSetSort(paneId, field.code, ascending);
  }

  void setShowHidden(int paneId, bool showHidden) {
    _paneSetHidden(paneId, showHidden);
  }

  void setMaxDepth(int paneId, int maxDepth) {
    _paneSetMaxDepth(paneId, maxDepth.clamp(0, 5));
  }

  void setBranchView(int paneId, bool enabled, {bool selectedOnly = false}) {
    _paneSetBranchView(paneId, enabled, selectedOnly);
  }

  void loadVirtualPaths(int paneId, String title, List<String> paths) {
    final cTitle = title.toNativeUtf8();
    final cPaths = jsonEncode(paths).toNativeUtf8();
    try {
      _paneLoadVirtual(paneId, cTitle, cPaths);
    } finally {
      calloc.free(cTitle);
      calloc.free(cPaths);
    }
  }

  int calculateAllDirSizes(int paneId) => _paneCalcAllDirs(paneId);

  int selectSameExtension(int paneId, String ext, bool select) {
    final cExt = ext.toNativeUtf8();
    try {
      return _paneSelectSameExt(paneId, cExt, select);
    } finally {
      calloc.free(cExt);
    }
  }

  int restoreSelection(int paneId, List<String> paths) {
    final cPaths = jsonEncode(paths).toNativeUtf8();
    try {
      return _paneRestoreSelection(paneId, cPaths);
    } finally {
      calloc.free(cPaths);
    }
  }

  bool toggleDirExpand(int paneId, String fullPath) {
    final cPath = fullPath.toNativeUtf8();
    try {
      return _paneToggleDirExpand(paneId, cPath);
    } finally {
      calloc.free(cPath);
    }
  }

  void setFilter(int paneId, String query) {
    final cQuery = query.toNativeUtf8();
    try {
      _paneSetFilter(paneId, cQuery);
    } finally {
      calloc.free(cQuery);
    }
  }

  bool toggleSelect(int paneId, int visibleRow, {bool calcDirSize = false}) {
    return _paneToggleSelect(paneId, visibleRow, calcDirSize);
  }

  bool setRowSelect(int paneId, int visibleRow, bool select) {
    return _paneSetRowSelect(paneId, visibleRow, select);
  }

  void setRangeSelect(
    int paneId,
    int startRow,
    int endRow, {
    required bool select,
    required bool clearOthers,
  }) {
    _paneSetRangeSelect(paneId, startRow, endRow, select, clearOthers);
  }

  void selectAll(int paneId, bool select) => _paneSelectAll(paneId, select);

  void invertSelection(int paneId, {bool includeDirs = true}) =>
      _paneInvertSelect(paneId, includeDirs);

  void selectByPattern(int paneId, String pattern, bool select) {
    final cPat = pattern.toNativeUtf8();
    try {
      _paneSelectPattern(paneId, cPat, select);
    } finally {
      calloc.free(cPat);
    }
  }

  PaneSummaryModel getSummary(int paneId) {
    final raw = _consumeRustString(_paneSummaryJson(paneId));
    if (raw.isEmpty) return PaneSummaryModel.empty('/');
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return PaneSummaryModel.fromJson(decoded);
  }

  List<DirEntryModel> getVisibleSlice(int paneId, int start, int count) {
    final raw = _consumeRustString(_paneSliceJson(paneId, start, count));
    if (raw.isEmpty) return const [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => DirEntryModel.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  List<String> getSelectedPaths(int paneId) {
    final raw = _consumeRustString(_paneSelectedPathsJson(paneId));
    if (raw.isEmpty) return const [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list.map((e) => e.toString()).toList(growable: false);
  }

  ConflictCheckResultModel checkConflicts(
    List<String> sources,
    String destDir, {
    bool isMove = false,
  }) {
    final cSrc = jsonEncode(sources).toNativeUtf8();
    final cDst = destDir.toNativeUtf8();
    try {
      final raw = _consumeRustString(_opsCheckConflicts(cSrc, cDst, isMove));
      return ConflictCheckResultModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } finally {
      calloc.free(cSrc);
      calloc.free(cDst);
    }
  }

  FileOpResultModel copyItems(
    List<String> sources,
    String destDir, {
    String policy = 'overwrite',
  }) {
    final cSrc = jsonEncode(sources).toNativeUtf8();
    final cDst = destDir.toNativeUtf8();
    final cPol = policy.toNativeUtf8();
    try {
      final raw = _consumeRustString(
        policy == 'overwrite'
            ? _opsCopy(cSrc, cDst)
            : _opsCopyWithPolicy(cSrc, cDst, cPol),
      );
      return FileOpResultModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } finally {
      calloc.free(cSrc);
      calloc.free(cDst);
      calloc.free(cPol);
    }
  }

  FileOpResultModel moveItems(
    List<String> sources,
    String destDir, {
    String policy = 'overwrite',
  }) {
    final cSrc = jsonEncode(sources).toNativeUtf8();
    final cDst = destDir.toNativeUtf8();
    final cPol = policy.toNativeUtf8();
    try {
      final raw = _consumeRustString(
        policy == 'overwrite'
            ? _opsMove(cSrc, cDst)
            : _opsMoveWithPolicy(cSrc, cDst, cPol),
      );
      return FileOpResultModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } finally {
      calloc.free(cSrc);
      calloc.free(cDst);
      calloc.free(cPol);
    }
  }

  FileOpResultModel createDirectory(String baseDir, String name) {
    final cBase = baseDir.toNativeUtf8();
    final cName = name.toNativeUtf8();
    try {
      final raw = _consumeRustString(_opsMkdir(cBase, cName));
      return FileOpResultModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } finally {
      calloc.free(cBase);
      calloc.free(cName);
    }
  }

  CreateFileResultModel createEmptyFile(String baseDir, String name) {
    final cBase = baseDir.toNativeUtf8();
    final cName = name.toNativeUtf8();
    try {
      final raw = _consumeRustString(_opsCreateFile(cBase, cName));
      return CreateFileResultModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } finally {
      calloc.free(cBase);
      calloc.free(cName);
    }
  }

  FileOpResultModel deleteItems(List<String> sources, {bool useTrash = true}) {
    final cSrc = jsonEncode(sources).toNativeUtf8();
    try {
      final raw = _consumeRustString(_opsDelete(cSrc, useTrash));
      return FileOpResultModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } finally {
      calloc.free(cSrc);
    }
  }

  int enqueueTransferJob({
    required String opKind,
    required List<String> sources,
    required String destDir,
    String policy = 'overwrite',
    bool useTrash = true,
  }) {
    final cOp = opKind.toNativeUtf8();
    final cSrc = jsonEncode(sources).toNativeUtf8();
    final cDst = destDir.toNativeUtf8();
    final cPol = policy.toNativeUtf8();
    try {
      return _transferEnqueue(cOp, cSrc, cDst, cPol, useTrash);
    } finally {
      calloc.free(cOp);
      calloc.free(cSrc);
      calloc.free(cDst);
      calloc.free(cPol);
    }
  }

  TransferQueueStatusModel getTransferStatus() {
    final raw = _consumeRustString(_transferStatus());
    if (raw.isEmpty) return const TransferQueueStatusModel();
    return TransferQueueStatusModel.fromJson(
      jsonDecode(raw) as Map<String, dynamic>,
    );
  }

  bool cancelTransferJob({int jobId = 0}) => _transferCancel(jobId);

  void clearFinishedTransfers() => _transferClearFinished();

  ListerSliceModel readListerSlice(
    String filePath, {
    int offset = 0,
    int maxBytes = 16384,
    bool hexMode = false,
  }) {
    final cPath = filePath.toNativeUtf8();
    try {
      final raw = _consumeRustString(
        _listerRead(cPath, offset, maxBytes, hexMode),
      );
      return ListerSliceModel.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } finally {
      calloc.free(cPath);
    }
  }

  /// `modeCode`: 0 = Auto (Hex on binary, Text on UTF-8/UTF-16), 1 = Text, 3 = Hex
  ListerSliceModel readListerSliceEx(
    String filePath, {
    int offset = 0,
    int maxBytes = 24576,
    int modeCode = 0,
    String encoding = 'auto',
  }) {
    final cPath = filePath.toNativeUtf8();
    final cEnc = encoding.toNativeUtf8();
    try {
      final raw = _consumeRustString(
        _listerReadEx(cPath, offset, maxBytes, modeCode, cEnc),
      );
      return ListerSliceModel.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } finally {
      calloc.free(cPath);
      calloc.free(cEnc);
    }
  }

  ListerSearchResultModel searchLister(
    String filePath,
    String query, {
    int startOffset = 0,
    bool forward = true,
    bool caseSensitive = false,
    bool useRegex = false,
    bool hexSearch = false,
  }) {
    final cPath = filePath.toNativeUtf8();
    final cQuery = query.toNativeUtf8();
    try {
      final raw = _consumeRustString(
        _listerSearch(
          cPath,
          cQuery,
          startOffset,
          forward,
          caseSensitive,
          useRegex,
          hexSearch,
        ),
      );
      return ListerSearchResultModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } finally {
      calloc.free(cPath);
      calloc.free(cQuery);
    }
  }

  DirCompareResultModel compareDirectories(
    String leftDir,
    String rightDir, {
    required bool compareContent,
    required bool showHidden,
    String fileMask = '',
  }) {
    final cLeft = leftDir.toNativeUtf8();
    final cRight = rightDir.toNativeUtf8();
    final cMask = fileMask.toNativeUtf8();
    try {
      final raw = _consumeRustString(
        fileMask.trim().isEmpty
            ? _compareDirs(cLeft, cRight, compareContent, showHidden)
            : _compareDirsEx(cLeft, cRight, compareContent, showHidden, cMask),
      );
      return DirCompareResultModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } finally {
      calloc.free(cLeft);
      calloc.free(cRight);
      calloc.free(cMask);
    }
  }

  FileContentDiffResultModel diffFiles(
    String leftPath,
    String rightPath, {
    bool ignoreWhitespace = false,
    bool ignoreCase = false,
  }) {
    final cLeft = leftPath.toNativeUtf8();
    final cRight = rightPath.toNativeUtf8();
    try {
      final raw = _consumeRustString(
        _diffFiles(cLeft, cRight, ignoreWhitespace, ignoreCase),
      );
      return FileContentDiffResultModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } finally {
      calloc.free(cLeft);
      calloc.free(cRight);
    }
  }

  DirSearchResultModel searchDirectory(
    String rootDir, {
    required String nameQuery,
    String contentQuery = '',
    bool recursive = true,
    bool showHidden = false,
    bool caseSensitive = false,
    bool useRegex = false,
    int minSize = 0,
    int maxSize = 0,
    int maxAgeDays = 0,
    int maxResults = 2000,
  }) {
    final cRoot = rootDir.toNativeUtf8();
    final cName = nameQuery.toNativeUtf8();
    final cContent = contentQuery.toNativeUtf8();
    final optsMap = <String, dynamic>{
      'recursive': recursive,
      'show_hidden': showHidden,
      'case_sensitive': caseSensitive,
      'use_regex': useRegex,
      'min_size': minSize,
      'max_size': maxSize,
      'max_age_days': maxAgeDays,
      'max_results': maxResults,
    };
    final cOpts = jsonEncode(optsMap).toNativeUtf8();
    try {
      final raw = _consumeRustString(
        (!caseSensitive &&
                !useRegex &&
                minSize == 0 &&
                maxSize == 0 &&
                maxAgeDays == 0)
            ? _searchDir(
                cRoot,
                cName,
                cContent,
                recursive,
                showHidden,
                maxResults,
              )
            : _searchDirEx(cRoot, cName, cContent, cOpts),
      );
      return DirSearchResultModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } finally {
      calloc.free(cRoot);
      calloc.free(cName);
      calloc.free(cContent);
      calloc.free(cOpts);
    }
  }

  ArchiveInspectResultModel inspectArchive(
    String archivePath, {
    int maxEntries = 400,
  }) {
    final cPath = archivePath.toNativeUtf8();
    try {
      final raw = _consumeRustString(_archiveInspect(cPath, maxEntries));
      return ArchiveInspectResultModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } finally {
      calloc.free(cPath);
    }
  }

  ArchiveOpResultModel packArchive(
    List<String> sources,
    String destArchivePath, {
    String format = 'zip',
    bool overwrite = true,
  }) {
    final cSrc = jsonEncode(sources).toNativeUtf8();
    final cDst = destArchivePath.toNativeUtf8();
    final cFmt = format.toNativeUtf8();
    try {
      final raw = _consumeRustString(
        _archivePack(cSrc, cDst, cFmt, overwrite),
      );
      return ArchiveOpResultModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } finally {
      calloc.free(cSrc);
      calloc.free(cDst);
      calloc.free(cFmt);
    }
  }

  ArchiveOpResultModel unpackArchive(String archivePath, String destDir) {
    final cArc = archivePath.toNativeUtf8();
    final cDst = destDir.toNativeUtf8();
    try {
      final raw = _consumeRustString(_archiveUnpack(cArc, cDst));
      return ArchiveOpResultModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } finally {
      calloc.free(cArc);
      calloc.free(cDst);
    }
  }

  FileAttributesModel inspectAttributes(List<String> paths) {
    final cPaths = jsonEncode(paths).toNativeUtf8();
    try {
      final raw = _consumeRustString(_attrsInspect(cPaths));
      return FileAttributesModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } finally {
      calloc.free(cPaths);
    }
  }

  FileOpResultModel applyAttributes(
    List<String> paths, {
    required int modeBits,
    bool applyMode = true,
    int modifiedSec = 0,
    bool applyMtime = false,
    bool clearQuarantine = false,
    bool recursive = false,
  }) {
    final cPaths = jsonEncode(paths).toNativeUtf8();
    try {
      final raw = _consumeRustString(
        _attrsApply(
          cPaths,
          modeBits,
          applyMode,
          modifiedSec,
          applyMtime,
          clearQuarantine,
          recursive,
        ),
      );
      return FileOpResultModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } finally {
      calloc.free(cPaths);
    }
  }

  ChecksumBatchResultModel computeChecksums(List<String> paths) {
    final cPaths = jsonEncode(paths).toNativeUtf8();
    try {
      final raw = _consumeRustString(_checksumCompute(cPaths));
      return ChecksumBatchResultModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } finally {
      calloc.free(cPaths);
    }
  }

  ChecksumVerifyResultModel verifyChecksumManifest(String manifestPath) {
    final cPath = manifestPath.toNativeUtf8();
    try {
      final raw = _consumeRustString(_checksumVerify(cPath));
      return ChecksumVerifyResultModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } finally {
      calloc.free(cPath);
    }
  }

  // ===========================================================================
  // Remote VFS (SFTP / FTP / FTPS / SMB / S3 / WebDAV) FFI Bindings
  // ===========================================================================

  bool vfsUpsertProfile(VfsProfileModel profile) {
    final cJson = jsonEncode(profile.toJson()).toNativeUtf8();
    try {
      return _vfsUpsertProfile(cJson);
    } finally {
      calloc.free(cJson);
    }
  }

  bool vfsRemoveProfile(String profileId) {
    final cId = profileId.toNativeUtf8();
    try {
      return _vfsRemoveProfile(cId);
    } finally {
      calloc.free(cId);
    }
  }

  List<VfsProfileModel> vfsListProfiles() {
    final raw = _consumeRustString(_vfsListProfiles());
    if (raw.isEmpty) return const [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => VfsProfileModel.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  void vfsSetSecret(String profileId, String secret) {
    final cId = profileId.toNativeUtf8();
    final cSec = secret.toNativeUtf8();
    try {
      _vfsSetSecret(cId, cSec);
    } finally {
      calloc.free(cId);
      calloc.free(cSec);
    }
  }

  List<SshHostModel> vfsDiscoverSshHosts() {
    final raw = _consumeRustString(_vfsDiscoverSshHosts());
    if (raw.isEmpty) return const [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => SshHostModel.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  int vfsListAsyncStart(int paneId, String uri) {
    final cUri = uri.toNativeUtf8();
    try {
      return _vfsListAsyncStart(paneId, cUri);
    } finally {
      calloc.free(cUri);
    }
  }

  VfsAsyncPollModel vfsListAsyncPoll(int paneId, int reqId) {
    final raw = _consumeRustString(_vfsListAsyncPoll(paneId, reqId));
    if (raw.isEmpty) {
      return VfsAsyncPollModel(
        reqId: reqId,
        status: 'idle',
        uri: '',
        count: 0,
      );
    }
    return VfsAsyncPollModel.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  bool vfsListAsyncCancel(int paneId) => _vfsListAsyncCancel(paneId);

  VfsTempDownloadModel vfsDownloadTemp(
    String remoteUri, {
    String purpose = 'cache',
  }) {
    final cUri = remoteUri.toNativeUtf8();
    final cPurpose = purpose.toNativeUtf8();
    try {
      final raw = _consumeRustString(_vfsDownloadTemp(cUri, cPurpose));
      return VfsTempDownloadModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } finally {
      calloc.free(cUri);
      calloc.free(cPurpose);
    }
  }

  FileOpResultModel vfsUploadFile(String localPath, String remoteUri) {
    final cLocal = localPath.toNativeUtf8();
    final cUri = remoteUri.toNativeUtf8();
    try {
      final raw = _consumeRustString(_vfsUploadFile(cLocal, cUri));
      return FileOpResultModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } finally {
      calloc.free(cLocal);
      calloc.free(cUri);
    }
  }
}
