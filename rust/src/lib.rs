pub mod archive;
pub mod attrs;
pub mod checksum;
pub mod compare;
pub mod diff;
pub mod entry;
pub mod lister;
pub mod ops;
pub mod pane;
pub mod search;
pub mod vfs;

use entry::SortField;
use ops::OverwritePolicy;
use pane::PaneState;
use search::SearchOptions;
use std::collections::HashMap;
use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::sync::{Mutex, OnceLock};

struct EngineRegistry {
    next_id: u32,
    panes: HashMap<u32, PaneState>,
}

static REGISTRY: OnceLock<Mutex<EngineRegistry>> = OnceLock::new();

fn registry() -> &'static Mutex<EngineRegistry> {
    REGISTRY.get_or_init(|| {
        Mutex::new(EngineRegistry {
            next_id: 1,
            panes: HashMap::new(),
        })
    })
}

fn cstr_to_string(ptr: *const c_char) -> String {
    if ptr.is_null() {
        return String::new();
    }
    unsafe { CStr::from_ptr(ptr).to_string_lossy().into_owned() }
}

fn string_to_cchar(s: String) -> *mut c_char {
    CString::new(s)
        .unwrap_or_else(|_| CString::new("{}").unwrap())
        .into_raw()
}

#[no_mangle]
pub extern "C" fn tc_string_free(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            let _ = CString::from_raw(ptr);
        }
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_create(initial_path: *const c_char) -> u32 {
    let path = cstr_to_string(initial_path);
    let pane = PaneState::new(&path);
    let mut reg = registry().lock().unwrap();
    let id = reg.next_id;
    reg.next_id += 1;
    reg.panes.insert(id, pane);
    id
}

#[no_mangle]
pub extern "C" fn tc_pane_destroy(pane_id: u32) {
    let mut reg = registry().lock().unwrap();
    reg.panes.remove(&pane_id);
}

#[no_mangle]
pub extern "C" fn tc_pane_load_dir(pane_id: u32, path_ptr: *const c_char) -> bool {
    let path_str = cstr_to_string(path_ptr);
    let mut reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get_mut(&pane_id) {
        pane.load_location(&path_str)
    } else {
        false
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_reload(pane_id: u32) {
    let mut reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get_mut(&pane_id) {
        pane.reload();
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_set_sort(pane_id: u32, sort_field: u8, ascending: bool) {
    let mut reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get_mut(&pane_id) {
        pane.set_sort(SortField::from_u8(sort_field), ascending);
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_set_hidden(pane_id: u32, show_hidden: bool) {
    let mut reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get_mut(&pane_id) {
        pane.set_show_hidden(show_hidden);
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_set_max_depth(pane_id: u32, max_depth: u8) {
    let mut reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get_mut(&pane_id) {
        pane.set_max_depth(max_depth);
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_set_branch_view(pane_id: u32, enabled: bool, selected_only: bool) {
    let mut reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get_mut(&pane_id) {
        pane.set_branch_view(enabled, selected_only);
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_load_virtual_paths(
    pane_id: u32,
    title_ptr: *const c_char,
    paths_json_ptr: *const c_char,
) {
    let title = cstr_to_string(title_ptr);
    let paths_json = cstr_to_string(paths_json_ptr);
    let paths: Vec<String> = serde_json::from_str(&paths_json).unwrap_or_default();
    let mut reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get_mut(&pane_id) {
        pane.load_virtual_paths(&title, &paths);
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_calc_all_dir_sizes(pane_id: u32) -> usize {
    let mut reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get_mut(&pane_id) {
        pane.calculate_all_dir_sizes()
    } else {
        0
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_select_same_ext(
    pane_id: u32,
    ext_ptr: *const c_char,
    select: bool,
) -> usize {
    let ext = cstr_to_string(ext_ptr);
    let mut reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get_mut(&pane_id) {
        pane.select_same_extension(&ext, select)
    } else {
        0
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_restore_selection(
    pane_id: u32,
    paths_json_ptr: *const c_char,
) -> usize {
    let paths_json = cstr_to_string(paths_json_ptr);
    let paths: Vec<String> = serde_json::from_str(&paths_json).unwrap_or_default();
    let mut reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get_mut(&pane_id) {
        pane.restore_selected_paths(&paths)
    } else {
        0
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_toggle_dir_expand(pane_id: u32, path_ptr: *const c_char) -> bool {
    let full_path = cstr_to_string(path_ptr);
    let mut reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get_mut(&pane_id) {
        pane.toggle_dir_expand(&full_path)
    } else {
        false
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_set_filter(pane_id: u32, query_ptr: *const c_char) {
    let query = cstr_to_string(query_ptr);
    let mut reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get_mut(&pane_id) {
        pane.set_filter(&query);
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_toggle_select(
    pane_id: u32,
    visible_row: usize,
    calc_dir_size: bool,
) -> bool {
    let mut reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get_mut(&pane_id) {
        pane.toggle_select(visible_row, calc_dir_size)
    } else {
        false
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_set_row_select(
    pane_id: u32,
    visible_row: usize,
    select: bool,
) -> bool {
    let mut reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get_mut(&pane_id) {
        pane.set_row_select(visible_row, select)
    } else {
        false
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_set_range_select(
    pane_id: u32,
    start_row: usize,
    end_row: usize,
    select: bool,
    clear_others: bool,
) {
    let mut reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get_mut(&pane_id) {
        pane.set_range_select(start_row, end_row, select, clear_others);
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_select_all(pane_id: u32, select: bool) {
    let mut reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get_mut(&pane_id) {
        pane.select_all(select);
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_invert_selection(pane_id: u32, include_dirs: bool) {
    let mut reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get_mut(&pane_id) {
        pane.invert_selection(include_dirs);
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_select_pattern(
    pane_id: u32,
    pattern_ptr: *const c_char,
    select: bool,
) {
    let pattern = cstr_to_string(pattern_ptr);
    let mut reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get_mut(&pane_id) {
        pane.select_by_pattern(&pattern, select);
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_summary_json(pane_id: u32) -> *mut c_char {
    let reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get(&pane_id) {
        let sum = pane.summary();
        let json = serde_json::to_string(&sum).unwrap_or_else(|_| "{}".to_string());
        string_to_cchar(json)
    } else {
        string_to_cchar("{}".to_string())
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_slice_json(
    pane_id: u32,
    start: usize,
    count: usize,
) -> *mut c_char {
    let reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get(&pane_id) {
        let slice = pane.get_visible_slice(start, count);
        let json = serde_json::to_string(&slice).unwrap_or_else(|_| "[]".to_string());
        string_to_cchar(json)
    } else {
        string_to_cchar("[]".to_string())
    }
}

#[no_mangle]
pub extern "C" fn tc_pane_selected_paths_json(pane_id: u32) -> *mut c_char {
    let reg = registry().lock().unwrap();
    if let Some(pane) = reg.panes.get(&pane_id) {
        let selected_dirs: std::collections::HashSet<&str> = pane
            .visible_indices
            .iter()
            .filter_map(|&idx| pane.all_entries.get(idx))
            .filter(|e| e.selected && !e.is_parent && e.is_dir)
            .map(|e| e.full_path.as_str())
            .collect();

        let paths: Vec<String> = pane
            .visible_indices
            .iter()
            .filter_map(|&idx| pane.all_entries.get(idx))
            .filter(|e| e.selected && !e.is_parent)
            .filter(|e| {
                let mut cur = std::path::Path::new(&e.full_path).parent();
                while let Some(parent) = cur {
                    if let Some(p_str) = parent.to_str() {
                        if selected_dirs.contains(p_str) {
                            return false;
                        }
                    }
                    if parent == pane.current_path {
                        break;
                    }
                    cur = parent.parent();
                }
                true
            })
            .map(|e| e.full_path.clone())
            .collect();
        let json = serde_json::to_string(&paths).unwrap_or_else(|_| "[]".to_string());
        string_to_cchar(json)
    } else {
        string_to_cchar("[]".to_string())
    }
}

// ============================================================================
// Core File Ops, Conflict Detection, Create File, & Background Queue FFI
// ============================================================================

#[no_mangle]
pub extern "C" fn tc_ops_check_conflicts(
    sources_json_ptr: *const c_char,
    dest_dir_ptr: *const c_char,
    is_move: bool,
) -> *mut c_char {
    let sources_json = cstr_to_string(sources_json_ptr);
    let dest_dir = cstr_to_string(dest_dir_ptr);
    let sources: Vec<String> = serde_json::from_str(&sources_json).unwrap_or_default();
    let res = ops::check_conflicts(&sources, &dest_dir, is_move);
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_ops_copy(
    sources_json_ptr: *const c_char,
    dest_dir_ptr: *const c_char,
) -> *mut c_char {
    let sources_json = cstr_to_string(sources_json_ptr);
    let dest_dir = cstr_to_string(dest_dir_ptr);
    let sources: Vec<String> = serde_json::from_str(&sources_json).unwrap_or_default();
    let res = ops::copy_items(&sources, &dest_dir);
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_ops_copy_with_policy(
    sources_json_ptr: *const c_char,
    dest_dir_ptr: *const c_char,
    policy_ptr: *const c_char,
) -> *mut c_char {
    let sources_json = cstr_to_string(sources_json_ptr);
    let dest_dir = cstr_to_string(dest_dir_ptr);
    let policy_str = cstr_to_string(policy_ptr);
    let sources: Vec<String> = serde_json::from_str(&sources_json).unwrap_or_default();
    let res = ops::copy_items_with_policy(&sources, &dest_dir, OverwritePolicy::from_str(&policy_str));
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_ops_move(
    sources_json_ptr: *const c_char,
    dest_dir_ptr: *const c_char,
) -> *mut c_char {
    let sources_json = cstr_to_string(sources_json_ptr);
    let dest_dir = cstr_to_string(dest_dir_ptr);
    let sources: Vec<String> = serde_json::from_str(&sources_json).unwrap_or_default();
    let res = ops::move_items(&sources, &dest_dir);
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_ops_move_with_policy(
    sources_json_ptr: *const c_char,
    dest_dir_ptr: *const c_char,
    policy_ptr: *const c_char,
) -> *mut c_char {
    let sources_json = cstr_to_string(sources_json_ptr);
    let dest_dir = cstr_to_string(dest_dir_ptr);
    let policy_str = cstr_to_string(policy_ptr);
    let sources: Vec<String> = serde_json::from_str(&sources_json).unwrap_or_default();
    let res = ops::move_items_with_policy(&sources, &dest_dir, OverwritePolicy::from_str(&policy_str));
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_ops_mkdir(
    base_dir_ptr: *const c_char,
    name_ptr: *const c_char,
) -> *mut c_char {
    let base_dir = cstr_to_string(base_dir_ptr);
    let name = cstr_to_string(name_ptr);
    let res = ops::create_directory(&base_dir, &name);
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_ops_create_file(
    base_dir_ptr: *const c_char,
    name_ptr: *const c_char,
) -> *mut c_char {
    let base_dir = cstr_to_string(base_dir_ptr);
    let name = cstr_to_string(name_ptr);
    let res = ops::create_empty_file(&base_dir, &name);
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_ops_delete(
    sources_json_ptr: *const c_char,
    use_trash: bool,
) -> *mut c_char {
    let sources_json = cstr_to_string(sources_json_ptr);
    let sources: Vec<String> = serde_json::from_str(&sources_json).unwrap_or_default();
    let res = ops::delete_items(&sources, use_trash);
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_transfer_enqueue(
    op_kind_ptr: *const c_char,
    sources_json_ptr: *const c_char,
    dest_dir_ptr: *const c_char,
    policy_ptr: *const c_char,
    use_trash: bool,
) -> u64 {
    let op_kind = cstr_to_string(op_kind_ptr);
    let sources_json = cstr_to_string(sources_json_ptr);
    let dest_dir = cstr_to_string(dest_dir_ptr);
    let policy_str = cstr_to_string(policy_ptr);
    let sources: Vec<String> = serde_json::from_str(&sources_json).unwrap_or_default();
    ops::enqueue_transfer_job(
        &op_kind,
        &sources,
        &dest_dir,
        OverwritePolicy::from_str(&policy_str),
        use_trash,
    )
}

#[no_mangle]
pub extern "C" fn tc_transfer_status_json() -> *mut c_char {
    let snap = ops::get_transfer_queue_snapshot();
    string_to_cchar(serde_json::to_string(&snap).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_transfer_cancel(job_id: u64) -> bool {
    ops::cancel_transfer_job(job_id)
}

#[no_mangle]
pub extern "C" fn tc_transfer_clear_finished() {
    ops::clear_finished_transfer_jobs();
}

// ============================================================================
// Lister, Search, Synchronize, Content Diff, Archives, Attributes & Checksums
// ============================================================================

#[no_mangle]
pub extern "C" fn tc_lister_read(
    file_path_ptr: *const c_char,
    offset: u64,
    max_bytes: usize,
    hex_mode: bool,
) -> *mut c_char {
    let file_path = cstr_to_string(file_path_ptr);
    let res = lister::read_lister_slice(&file_path, offset, max_bytes, hex_mode);
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_lister_read_ex(
    file_path_ptr: *const c_char,
    offset: u64,
    max_bytes: usize,
    mode_code: u8,
    encoding_ptr: *const c_char,
) -> *mut c_char {
    let file_path = cstr_to_string(file_path_ptr);
    let encoding = cstr_to_string(encoding_ptr);
    let res = lister::read_lister_slice_ex(&file_path, offset, max_bytes, mode_code, &encoding);
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_lister_search(
    file_path_ptr: *const c_char,
    query_ptr: *const c_char,
    start_offset: u64,
    forward: bool,
    case_sensitive: bool,
    use_regex: bool,
    hex_search: bool,
) -> *mut c_char {
    let file_path = cstr_to_string(file_path_ptr);
    let query = cstr_to_string(query_ptr);
    let res = lister::search_lister_mmap(
        &file_path,
        &query,
        start_offset,
        forward,
        case_sensitive,
        use_regex,
        hex_search,
    );
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_compare_dirs(
    left_dir_ptr: *const c_char,
    right_dir_ptr: *const c_char,
    compare_content: bool,
    show_hidden: bool,
) -> *mut c_char {
    let left_dir = cstr_to_string(left_dir_ptr);
    let right_dir = cstr_to_string(right_dir_ptr);
    let res = compare::compare_directories(&left_dir, &right_dir, compare_content, show_hidden);
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_compare_dirs_ex(
    left_dir_ptr: *const c_char,
    right_dir_ptr: *const c_char,
    compare_content: bool,
    show_hidden: bool,
    file_mask_ptr: *const c_char,
) -> *mut c_char {
    let left_dir = cstr_to_string(left_dir_ptr);
    let right_dir = cstr_to_string(right_dir_ptr);
    let file_mask = cstr_to_string(file_mask_ptr);
    let res = compare::compare_directories_ex(
        &left_dir,
        &right_dir,
        compare_content,
        show_hidden,
        &file_mask,
    );
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_diff_files(
    left_path_ptr: *const c_char,
    right_path_ptr: *const c_char,
    ignore_whitespace: bool,
    ignore_case: bool,
) -> *mut c_char {
    let left_path = cstr_to_string(left_path_ptr);
    let right_path = cstr_to_string(right_path_ptr);
    let res = diff::compare_files_by_content(
        &left_path,
        &right_path,
        ignore_whitespace,
        ignore_case,
    );
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_search_dir(
    root_dir_ptr: *const c_char,
    name_query_ptr: *const c_char,
    content_query_ptr: *const c_char,
    recursive: bool,
    show_hidden: bool,
    max_results: usize,
) -> *mut c_char {
    let root_dir = cstr_to_string(root_dir_ptr);
    let name_query = cstr_to_string(name_query_ptr);
    let content_query = cstr_to_string(content_query_ptr);
    let res = search::search_directory(
        &root_dir,
        &name_query,
        &content_query,
        recursive,
        show_hidden,
        max_results,
    );
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_search_dir_ex(
    root_dir_ptr: *const c_char,
    name_query_ptr: *const c_char,
    content_query_ptr: *const c_char,
    opts_json_ptr: *const c_char,
) -> *mut c_char {
    let root_dir = cstr_to_string(root_dir_ptr);
    let name_query = cstr_to_string(name_query_ptr);
    let content_query = cstr_to_string(content_query_ptr);
    let opts_json = cstr_to_string(opts_json_ptr);
    let opts: SearchOptions = serde_json::from_str(&opts_json).unwrap_or_default();
    let res = search::search_directory_advanced(&root_dir, &name_query, &content_query, opts);
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_archive_inspect(
    archive_path_ptr: *const c_char,
    max_entries: usize,
) -> *mut c_char {
    let archive_path = cstr_to_string(archive_path_ptr);
    let res = archive::list_archive_entries(&archive_path, max_entries);
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_archive_pack(
    sources_json_ptr: *const c_char,
    dest_archive_ptr: *const c_char,
    format_ptr: *const c_char,
    overwrite: bool,
) -> *mut c_char {
    let sources_json = cstr_to_string(sources_json_ptr);
    let dest_archive = cstr_to_string(dest_archive_ptr);
    let format = cstr_to_string(format_ptr);
    let sources: Vec<String> = serde_json::from_str(&sources_json).unwrap_or_default();
    let res = archive::pack_archive(&sources, &dest_archive, &format, overwrite);
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_archive_unpack(
    archive_path_ptr: *const c_char,
    dest_dir_ptr: *const c_char,
) -> *mut c_char {
    let archive_path = cstr_to_string(archive_path_ptr);
    let dest_dir = cstr_to_string(dest_dir_ptr);
    let res = archive::unpack_archive(&archive_path, &dest_dir);
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_attrs_inspect(paths_json_ptr: *const c_char) -> *mut c_char {
    let paths_json = cstr_to_string(paths_json_ptr);
    let paths: Vec<String> = serde_json::from_str(&paths_json).unwrap_or_default();
    let res = attrs::inspect_attributes(&paths);
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_attrs_apply(
    paths_json_ptr: *const c_char,
    mode_bits: u32,
    apply_mode: bool,
    modified_sec: i64,
    apply_mtime: bool,
    clear_quarantine: bool,
    recursive: bool,
) -> *mut c_char {
    let paths_json = cstr_to_string(paths_json_ptr);
    let paths: Vec<String> = serde_json::from_str(&paths_json).unwrap_or_default();
    let res = attrs::apply_attributes(
        &paths,
        mode_bits,
        apply_mode,
        modified_sec,
        apply_mtime,
        clear_quarantine,
        recursive,
    );
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_checksum_compute(paths_json_ptr: *const c_char) -> *mut c_char {
    let paths_json = cstr_to_string(paths_json_ptr);
    let paths: Vec<String> = serde_json::from_str(&paths_json).unwrap_or_default();
    let res = checksum::compute_checksums(&paths);
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_checksum_verify(manifest_path_ptr: *const c_char) -> *mut c_char {
    let manifest_path = cstr_to_string(manifest_path_ptr);
    let res = checksum::verify_checksum_file(&manifest_path);
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

// ============================================================================
// Remote VFS (SFTP / FTP / FTPS / SMB / S3 / WebDAV) FFI
// ============================================================================

#[no_mangle]
pub extern "C" fn tc_vfs_upsert_profile(profile_json_ptr: *const c_char) -> bool {
    let json = cstr_to_string(profile_json_ptr);
    match serde_json::from_str::<vfs::VfsProfile>(&json) {
        Ok(profile) => {
            vfs::upsert_profile(profile);
            true
        }
        Err(_) => false,
    }
}

#[no_mangle]
pub extern "C" fn tc_vfs_remove_profile(profile_id_ptr: *const c_char) -> bool {
    let profile_id = cstr_to_string(profile_id_ptr);
    vfs::remove_profile(&profile_id)
}

#[no_mangle]
pub extern "C" fn tc_vfs_list_profiles_json() -> *mut c_char {
    let list = vfs::list_profiles();
    string_to_cchar(serde_json::to_string(&list).unwrap_or_else(|_| "[]".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_vfs_set_secret(profile_id_ptr: *const c_char, secret_ptr: *const c_char) {
    let profile_id = cstr_to_string(profile_id_ptr);
    let secret = cstr_to_string(secret_ptr);
    vfs::set_profile_secret(&profile_id, &secret);
}

#[no_mangle]
pub extern "C" fn tc_vfs_discover_ssh_hosts_json() -> *mut c_char {
    let hosts = vfs::discover_ssh_config_hosts();
    string_to_cchar(serde_json::to_string(&hosts).unwrap_or_else(|_| "[]".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_vfs_list_async_start(pane_id: u32, uri_ptr: *const c_char) -> u64 {
    let uri = cstr_to_string(uri_ptr);
    vfs::start_async_list(pane_id, &uri)
}

#[no_mangle]
pub extern "C" fn tc_vfs_list_async_poll(pane_id: u32, req_id: u64) -> *mut c_char {
    let (resp, entries_opt) = vfs::take_async_list_result(pane_id, req_id);
    if resp.status == "completed" {
        if let Some(entries) = entries_opt {
            let mut reg = registry().lock().unwrap();
            if let Some(pane) = reg.panes.get_mut(&pane_id) {
                pane.apply_remote_entries(&resp.uri, entries, None);
            }
        }
    }
    string_to_cchar(serde_json::to_string(&resp).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_vfs_list_async_cancel(pane_id: u32) -> bool {
    vfs::cancel_async_list(pane_id)
}

#[no_mangle]
pub extern "C" fn tc_vfs_download_temp(
    remote_uri_ptr: *const c_char,
    purpose_ptr: *const c_char,
) -> *mut c_char {
    let remote_uri = cstr_to_string(remote_uri_ptr);
    let purpose = cstr_to_string(purpose_ptr);
    let res = vfs::download_to_temp_cache(&remote_uri, &purpose);
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub extern "C" fn tc_vfs_upload_file(
    local_path_ptr: *const c_char,
    remote_uri_ptr: *const c_char,
) -> *mut c_char {
    let local_path = cstr_to_string(local_path_ptr);
    let remote_uri = cstr_to_string(remote_uri_ptr);
    let res = match vfs::upload_from_local(std::path::Path::new(&local_path), &remote_uri, None) {
        Ok(()) => ops::FileOpResult {
            ok: true,
            processed_count: 1,
            skipped_count: 0,
            message: format!("Uploaded changes to {remote_uri}"),
        },
        Err(err) => ops::FileOpResult {
            ok: false,
            processed_count: 0,
            skipped_count: 0,
            message: err,
        },
    };
    string_to_cchar(serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_string()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    #[test]
    fn test_natural_sort_and_dirs_first() {
        let tmp = std::env::temp_dir().join("tc_mac_rust_test_1");
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(tmp.join("b_folder")).unwrap();
        fs::create_dir_all(tmp.join("a_folder")).unwrap();
        fs::write(tmp.join("file10.txt"), b"hello 10").unwrap();
        fs::write(tmp.join("file2.txt"), b"hello 2").unwrap();
        fs::write(tmp.join(".hidden_file"), b"secret").unwrap();

        let mut pane = PaneState::new(tmp.to_str().unwrap());
        let slice = pane.get_visible_slice(0, 20);
        assert_eq!(slice[0].name, "..");
        assert_eq!(slice[1].name, "a_folder");
        assert_eq!(slice[2].name, "b_folder");
        assert_eq!(slice[3].name, "file2.txt");
        assert_eq!(slice[4].name, "file10.txt");
        assert_eq!(slice.len(), 5);

        pane.set_show_hidden(true);
        assert_eq!(pane.get_visible_slice(0, 20).len(), 6);

        pane.set_filter("file10");
        let filtered = pane.get_visible_slice(0, 20);
        assert_eq!(filtered.len(), 2);
        assert_eq!(filtered[1].name, "file10.txt");

        let f_path = tmp.join("file10.txt").to_string_lossy().into_owned();
        let text_slice = lister::read_lister_slice(&f_path, 0, 4096, false);
        assert!(text_slice.ok);
        assert_eq!(text_slice.content, "hello 10");

        let hex_slice = lister::read_lister_slice(&f_path, 0, 4096, true);
        assert!(hex_slice.ok);
        assert!(hex_slice.content.contains("68 65 6C 6C 6F 20 31 30"));

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn test_x_level_child_directory_tree_expansion() {
        let tmp = std::env::temp_dir().join("tc_mac_rust_tree_test");
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(tmp.join("alpha/sub1")).unwrap();
        fs::create_dir_all(tmp.join("node_modules/pkg")).unwrap();
        fs::write(tmp.join("alpha/top_in_alpha.rs"), b"fn a() {}").unwrap();
        fs::write(tmp.join("alpha/sub1/deep.rs"), b"fn deep() {}").unwrap();
        fs::write(tmp.join("node_modules/pkg/index.js"), b"module.exports={}").unwrap();
        fs::write(tmp.join("root.txt"), b"root").unwrap();

        let mut pane = PaneState::new(tmp.to_str().unwrap());
        assert_eq!(pane.summary().max_depth, 0);
        assert_eq!(pane.get_visible_slice(0, 50).len(), 4);

        pane.set_max_depth(1);
        let l1: Vec<String> = pane
            .get_visible_slice(0, 50)
            .iter()
            .map(|e| format!("{}:{}", e.depth, e.rel_path))
            .collect();
        assert_eq!(
            l1,
            vec![
                "0:..",
                "0:alpha",
                "1:alpha/sub1",
                "1:alpha/top_in_alpha.rs",
                "0:node_modules",
                "0:root.txt",
            ]
        );

        pane.set_max_depth(2);
        let slice_l2 = pane.get_visible_slice(0, 50);
        let deep_entry = slice_l2.iter().find(|e| e.name == "deep.rs").unwrap();
        assert_eq!(deep_entry.depth, 2);
        assert_eq!(deep_entry.rel_path, "alpha/sub1/deep.rs");
        assert_eq!(deep_entry.tree_guides, vec![true]);
        assert!(deep_entry.is_last_sibling);

        let alpha_full = slice_l2
            .iter()
            .find(|e| e.name == "alpha")
            .unwrap()
            .full_path
            .clone();
        let now_expanded = pane.toggle_dir_expand(&alpha_full);
        assert!(!now_expanded);
        assert_eq!(pane.get_visible_slice(0, 50).len(), 4);

        let nm_full = pane
            .get_visible_slice(0, 50)
            .iter()
            .find(|e| e.name == "node_modules")
            .unwrap()
            .full_path
            .clone();
        assert!(pane.toggle_dir_expand(&nm_full));
        assert!(pane
            .get_visible_slice(0, 50)
            .iter()
            .any(|e| e.rel_path == "node_modules/pkg"));

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn test_multi_file_and_folder_selection_and_tree_dedup() {
        let tmp = std::env::temp_dir().join("tc_mac_rust_sel_test");
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(tmp.join("dir_a")).unwrap();
        fs::create_dir_all(tmp.join("dir_b")).unwrap();
        fs::write(tmp.join("dir_a/inside.rs"), b"fn x() {}").unwrap();
        fs::write(tmp.join("main.rs"), b"fn main() {}").unwrap();
        fs::write(tmp.join("Cargo.toml"), b"[package]").unwrap();
        fs::write(tmp.join("notes.md"), b"# Notes").unwrap();

        let id = {
            let c_path = CString::new(tmp.to_str().unwrap()).unwrap();
            tc_pane_create(c_path.as_ptr())
        };

        tc_pane_set_range_select(id, 1, 3, true, true);
        {
            let reg = registry().lock().unwrap();
            let sum = reg.panes.get(&id).unwrap().summary();
            assert_eq!(sum.selected_dirs, 2);
            assert_eq!(sum.selected_files, 1);
        }

        tc_pane_invert_selection(id, true);
        {
            let reg = registry().lock().unwrap();
            let sum = reg.panes.get(&id).unwrap().summary();
            assert_eq!(sum.selected_dirs, 0);
            assert_eq!(sum.selected_files, 2);
        }

        tc_pane_select_all(id, false);
        {
            let pat = CString::new("*.rs; *.toml").unwrap();
            tc_pane_select_pattern(id, pat.as_ptr(), true);
            let unpat = CString::new("*.toml").unwrap();
            tc_pane_select_pattern(id, unpat.as_ptr(), false);
            let reg = registry().lock().unwrap();
            let sum = reg.panes.get(&id).unwrap().summary();
            assert_eq!(sum.selected_files, 1);
        }

        tc_pane_set_max_depth(id, 1);
        tc_pane_select_all(id, true);
        let json_ptr = tc_pane_selected_paths_json(id);
        let paths: Vec<String> = serde_json::from_str(&cstr_to_string(json_ptr)).unwrap();
        tc_string_free(json_ptr);
        assert!(paths.iter().any(|p| p.ends_with("/dir_a")));
        assert!(!paths.iter().any(|p| p.ends_with("/dir_a/inside.rs")));

        tc_pane_destroy(id);
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn test_branch_view_lister_search_diff_archives_attrs_and_checksums() {
        let tmp = std::env::temp_dir().join("tc_mac_rust_all_features");
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(tmp.join("sub_a/deep")).unwrap();
        fs::create_dir_all(tmp.join("out_unpack")).unwrap();

        let f_small = tmp.join("top.txt");
        let f_big = tmp.join("sub_a/deep/largest.log");
        let f_right = tmp.join("top_modified.txt");
        let f_bin = tmp.join("payload.bin");

        fs::write(&f_small, "line1\nalpha_needle\nline3\n").unwrap();
        fs::write(&f_right, "line1\nbeta_changed\nline3\nextra4\n").unwrap();
        // Write > 600 KB file with needle past 550 KB to prove 512 KB cutoff is gone!
        let mut big_data = "padding_line_0123456789\n".repeat(25_000);
        big_data.push_str("DEEP_STREAM_MATCH_999\n");
        fs::write(&f_big, big_data.as_bytes()).unwrap();
        fs::write(&f_bin, &[0x00, 0xFF, 0x48, 0x65, 0x6C, 0x6C, 0x6F]).unwrap();

        // 1. Flat Branch View (Ctrl+B) flattens files and sorts globally by Size descending
        let mut pane = PaneState::new(tmp.to_str().unwrap());
        pane.set_branch_view(true, false);
        pane.set_sort(SortField::Size, false);
        let bslice = pane.get_visible_slice(0, 10);
        assert_eq!(bslice[0].name, "..");
        assert_eq!(bslice[1].rel_path, "sub_a/deep/largest.log"); // global largest file first!
        assert!(bslice.iter().skip(1).all(|e| !e.is_dir));

        // 2. Streaming regex search finds match past 512 KB
        let sres = search::search_directory_advanced(
            tmp.to_str().unwrap(),
            r"largest\.log$",
            r"DEEP_STREAM_MATCH_\d+",
            SearchOptions {
                use_regex: true,
                ..SearchOptions::default()
            },
        );
        assert!(sres.ok);
        assert_eq!(sres.items.len(), 1);
        assert!(sres.items[0]
            .matched_line
            .as_deref()
            .unwrap()
            .contains("DEEP_STREAM_MATCH_999"));

        // 3. Lister auto-binary detection (mode 0) + forward/backward/hex search
        let auto_bin = lister::read_lister_slice_ex(
            f_bin.to_str().unwrap(),
            0,
            1024,
            0, // Auto
            "auto",
        );
        assert!(auto_bin.is_binary);
        assert_eq!(auto_bin.mode, "hex");

        let lsearch = lister::search_lister_mmap(
            f_big.to_str().unwrap(),
            "DEEP_STREAM_MATCH_999",
            0,
            true,
            false,
            false,
            false,
        );
        assert!(lsearch.found && lsearch.match_offset > 550_000);

        let hex_hit = lister::search_lister_mmap(
            f_bin.to_str().unwrap(),
            "FF 48 65",
            0,
            true,
            true,
            false,
            true,
        );
        assert!(hex_hit.found && hex_hit.match_offset == 1);

        // 4. Compare Files by Content (line-by-line diff)
        let diff_res = diff::compare_files_by_content(
            f_small.to_str().unwrap(),
            f_right.to_str().unwrap(),
            false,
            false,
        );
        assert!(diff_res.ok && !diff_res.identical);
        assert_eq!(diff_res.diff_block_count, 2);

        // 5. Archive Pack (Alt+F5), Streaming Inspect, & Unpack (Alt+F9)
        let zip_path = tmp.join("bundle.zip");
        let pack_res = archive::pack_archive(
            &[
                f_small.to_string_lossy().into_owned(),
                tmp.join("sub_a").to_string_lossy().into_owned(),
            ],
            zip_path.to_str().unwrap(),
            "zip",
            true,
        );
        assert!(pack_res.ok, "pack failed: {}", pack_res.message);

        let inspect_res = archive::list_archive_entries(zip_path.to_str().unwrap(), 100);
        assert!(inspect_res.ok && inspect_res.total_files >= 2);

        let unpack_res = archive::unpack_archive(
            zip_path.to_str().unwrap(),
            tmp.join("out_unpack").to_str().unwrap(),
        );
        assert!(unpack_res.ok);
        assert!(tmp.join("out_unpack/top.txt").exists());
        assert!(tmp.join("out_unpack/sub_a/deep/largest.log").exists());

        // 6. Attributes & Permissions (chmod 0750 + mtime)
        let attr_apply = attrs::apply_attributes(
            &[f_small.to_string_lossy().into_owned()],
            0o750,
            true,
            1_700_000_000,
            true,
            true,
            false,
        );
        assert!(attr_apply.ok);
        let attr_info = attrs::inspect_attributes(&[f_small.to_string_lossy().into_owned()]);
        assert_eq!(attr_info.mode_octal, "750");
        assert_eq!(attr_info.modified_sec, 1_700_000_000);

        // 7. Checksum Compute & Manifest Verification (.sha256)
        let csum = checksum::compute_checksums(&[f_small.to_string_lossy().into_owned()]);
        assert!(csum.ok && csum.items.len() == 1);
        let manifest_file = tmp.join("CHECKSUMS.sha256");
        fs::write(&manifest_file, &csum.sha256_manifest).unwrap();
        let vsum = checksum::verify_checksum_file(manifest_file.to_str().unwrap());
        assert!(vsum.ok && vsum.ok_count == 1 && vsum.mismatch_count == 0);

        let _ = fs::remove_dir_all(&tmp);
    }
}
