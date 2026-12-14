use crate::entry::{compare_entries, format_mode, DirEntry, SortField};
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::ffi::CString;
use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::time::UNIX_EPOCH;

const MAX_EXPANDED_ENTRIES: usize = 5_000;
const MAX_BRANCH_FILES: usize = 50_000;
const MAX_ALLOWED_DEPTH: u8 = 5;

const AUTO_SKIP_DIRS: &[&str] = &[
    ".git",
    "node_modules",
    "target",
    "build",
    ".dart_tool",
    "Pods",
    ".venv",
    "__pycache__",
    ".next",
    ".gradle",
];

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PaneSummary {
    pub current_path: String,
    pub total_rows: usize,
    pub total_files: usize,
    pub total_dirs: usize,
    pub selected_files: usize,
    pub selected_dirs: usize,
    pub selected_bytes: u64,
    pub total_bytes: u64,
    pub volume_free_bytes: u64,
    pub volume_total_bytes: u64,
    pub sort_field: u8,
    pub sort_ascending: bool,
    pub show_hidden: bool,
    pub max_depth: u8,
    pub branch_view: bool,
    pub virtual_title: Option<String>,
    pub tree_truncated: bool,
    pub filter_query: String,
    pub error_message: Option<String>,
}

#[derive(Debug, Clone)]
struct DirTreeNode {
    entry: DirEntry,
    children: Vec<DirTreeNode>,
}

pub struct PaneState {
    pub current_path: PathBuf,
    pub remote_uri: Option<String>,
    parent_entry: Option<DirEntry>,
    root_nodes: Vec<DirTreeNode>,
    pub all_entries: Vec<DirEntry>,
    pub visible_indices: Vec<usize>,
    pub sort_field: SortField,
    pub sort_ascending: bool,
    pub show_hidden: bool,
    pub max_depth: u8,
    pub branch_view: bool,
    pub branch_selected_roots: Vec<PathBuf>,
    pub virtual_feed: Option<(String, Vec<String>)>,
    pub tree_truncated: bool,
    pub filter_query: String,
    pub selected_paths: HashSet<String>,
    pub collapsed_dirs: HashSet<String>,
    pub expanded_dirs: HashSet<String>,
    pub calculated_dir_sizes: HashMap<String, u64>,
    pub volume_free_bytes: u64,
    pub volume_total_bytes: u64,
    pub last_error: Option<String>,
}

impl PaneState {
    pub fn new(initial_path: &str) -> Self {
        let home_dir = std::env::var("HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|_| PathBuf::from("/"));

        let is_initial_remote = crate::vfs::is_remote_uri(initial_path);
        let mut path = if initial_path.is_empty() || is_initial_remote {
            home_dir.clone()
        } else {
            PathBuf::from(initial_path)
        };

        if !path.exists() || !path.is_dir() {
            path = home_dir;
        }

        let mut state = Self {
            current_path: path.clone(),
            remote_uri: None,
            parent_entry: None,
            root_nodes: Vec::new(),
            all_entries: Vec::new(),
            visible_indices: Vec::new(),
            sort_field: SortField::Name,
            sort_ascending: true,
            show_hidden: false,
            max_depth: 0,
            branch_view: false,
            branch_selected_roots: Vec::new(),
            virtual_feed: None,
            tree_truncated: false,
            filter_query: String::new(),
            selected_paths: HashSet::new(),
            collapsed_dirs: HashSet::new(),
            expanded_dirs: HashSet::new(),
            calculated_dir_sizes: HashMap::new(),
            volume_free_bytes: 0,
            volume_total_bytes: 0,
            last_error: None,
        };
        if is_initial_remote {
            if !state.load_location(initial_path) {
                state.load_directory(&path);
            }
        } else {
            state.load_directory(&path);
        }
        state
    }

    pub fn current_location(&self) -> String {
        if let Some(ref uri) = self.remote_uri {
            uri.clone()
        } else {
            self.current_path.to_string_lossy().into_owned()
        }
    }

    pub fn load_location(&mut self, target_str: &str) -> bool {
        if crate::vfs::is_remote_uri(target_str) {
            match crate::vfs::list_dir(target_str, None) {
                Ok(entries) => {
                    self.apply_remote_entries(target_str, entries, None);
                    true
                }
                Err(err) => {
                    self.last_error = Some(err);
                    false
                }
            }
        } else {
            self.load_directory(Path::new(target_str))
        }
    }

    pub fn apply_remote_entries(
        &mut self,
        uri: &str,
        entries: Vec<DirEntry>,
        error: Option<String>,
    ) {
        let normalized = crate::vfs::parse_remote_uri(uri)
            .map(|p| p.to_uri_string())
            .unwrap_or_else(|| uri.trim().to_string());
        let was_special = self.branch_view || self.virtual_feed.is_some();
        let changing_dir = self.remote_uri.as_deref() != Some(normalized.as_str()) || was_special;
        if changing_dir {
            self.selected_paths.clear();
            self.collapsed_dirs.clear();
            self.expanded_dirs.clear();
            self.filter_query.clear();
            self.branch_view = false;
            self.branch_selected_roots.clear();
            self.virtual_feed = None;
        }
        self.remote_uri = Some(normalized.clone());
        self.parent_entry = crate::vfs::parent_remote_uri(&normalized).map(DirEntry::parent_entry);
        self.root_nodes = entries
            .into_iter()
            .map(|entry| DirTreeNode {
                entry,
                children: Vec::new(),
            })
            .collect();
        self.tree_truncated = false;
        self.volume_free_bytes = 0;
        self.volume_total_bytes = 0;
        self.last_error = error;
        self.rebuild_view();
    }

    pub fn load_directory(&mut self, target: &Path) -> bool {
        let canonical = fs::canonicalize(target).unwrap_or_else(|_| target.to_path_buf());
        let was_special = self.branch_view || self.virtual_feed.is_some() || self.remote_uri.is_some();
        let changing_dir = canonical != self.current_path || was_special;
        self.remote_uri = None;
        if changing_dir {
            self.selected_paths.clear();
            self.collapsed_dirs.clear();
            self.expanded_dirs.clear();
            self.filter_query.clear();
            self.branch_view = false;
            self.branch_selected_roots.clear();
            self.virtual_feed = None;
        }
        self.load_tree_from(&canonical)
    }

    /// Total Commander `Ctrl+B` (all subdirectories) / `Ctrl+Shift+B` (selected subdirectories only):
    /// Flattens all descendant files into a single sortable list with relative paths.
    pub fn set_branch_view(&mut self, enabled: bool, selected_only: bool) {
        if self.remote_uri.is_some() {
            return;
        }
        self.virtual_feed = None;
        if !enabled {
            self.branch_view = false;
            self.branch_selected_roots.clear();
            let current = self.current_path.clone();
            let saved_filter = self.filter_query.clone();
            if self.load_tree_from(&current) {
                self.filter_query = saved_filter;
                self.rebuild_view();
            }
            return;
        }

        let mut chosen_roots = Vec::new();
        if selected_only {
            for e in &self.all_entries {
                if e.selected && e.is_dir && !e.is_parent {
                    chosen_roots.push(PathBuf::from(&e.full_path));
                }
            }
        }
        self.branch_view = true;
        self.branch_selected_roots = chosen_roots;
        self.selected_paths.clear();
        let current = self.current_path.clone();
        let saved_filter = self.filter_query.clone();
        if self.load_tree_from(&current) {
            self.filter_query = saved_filter;
            self.rebuild_view();
        }
    }

    /// Total Commander "Feed to Listbox": materializes search results (or arbitrary paths)
    /// directly inside the file pane as a virtual flat list. Navigating to `..` returns to `current_path`.
    pub fn load_virtual_paths(&mut self, title: &str, paths: &[String]) {
        self.branch_view = false;
        self.branch_selected_roots.clear();
        self.selected_paths.clear();
        self.filter_query.clear();
        self.virtual_feed = Some((title.to_string(), paths.to_vec()));
        let current = self.current_path.clone();
        let _ = self.load_tree_from(&current);
    }

    fn load_tree_from(&mut self, canonical: &Path) -> bool {
        if let Some((ref _title, ref vpaths)) = self.virtual_feed.clone() {
            // In virtual Feed-to-Listbox mode, ".." exits back to current_path
            let parent_entry = Some(DirEntry::parent_entry(
                canonical.to_string_lossy().into_owned(),
            ));
            let mut nodes = Vec::with_capacity(vpaths.len());
            for p_str in vpaths {
                let p = PathBuf::from(p_str);
                if let Some(entry) = self.build_single_entry(&p, canonical, 0, true) {
                    nodes.push(DirTreeNode {
                        entry,
                        children: Vec::new(),
                    });
                }
            }
            self.current_path = canonical.to_path_buf();
            self.parent_entry = parent_entry;
            self.root_nodes = nodes;
            self.tree_truncated = false;
            self.last_error = None;
            self.update_volume_stats();
            self.rebuild_view();
            return true;
        }

        if self.branch_view {
            // In Flat Branch View mode, ".." exits branch view or goes up if desired; keep parent pointing to current_path so Backspace/.. exits branch view cleanly
            let parent_entry = Some(DirEntry::parent_entry(
                canonical.to_string_lossy().into_owned(),
            ));
            let mut nodes = Vec::new();
            let mut truncated = false;
            let roots = if self.branch_selected_roots.is_empty() {
                vec![canonical.to_path_buf()]
            } else {
                self.branch_selected_roots.clone()
            };
            self.collect_branch_files(canonical, &roots, &mut nodes, &mut truncated);
            self.current_path = canonical.to_path_buf();
            self.parent_entry = parent_entry;
            self.root_nodes = nodes;
            self.tree_truncated = truncated;
            self.last_error = None;
            self.update_volume_stats();
            self.rebuild_view();
            return true;
        }

        match fs::read_dir(canonical) {
            Ok(rd) => {
                let parent_entry = canonical
                    .parent()
                    .map(|p| DirEntry::parent_entry(p.to_string_lossy().into_owned()));

                let mut entry_count = 0usize;
                let mut truncated = false;
                let root_nodes =
                    self.read_dir_nodes(rd, canonical, 0, &mut entry_count, &mut truncated);

                self.current_path = canonical.to_path_buf();
                self.parent_entry = parent_entry;
                self.root_nodes = root_nodes;
                self.tree_truncated = truncated;
                self.last_error = None;
                self.update_volume_stats();
                self.rebuild_view();
                true
            }
            Err(err) => {
                self.last_error = Some(format!("Cannot open {}: {}", canonical.display(), err));
                false
            }
        }
    }

    fn collect_branch_files(
        &self,
        root_base: &Path,
        start_dirs: &[PathBuf],
        out: &mut Vec<DirTreeNode>,
        truncated: &mut bool,
    ) {
        let mut stack: Vec<PathBuf> = start_dirs.iter().rev().cloned().collect();
        while let Some(dir) = stack.pop() {
            if out.len() >= MAX_BRANCH_FILES {
                *truncated = true;
                break;
            }
            let Ok(rd) = fs::read_dir(&dir) else {
                continue;
            };
            let mut items: Vec<fs::DirEntry> = rd.flatten().collect();
            items.sort_by(|a, b| b.file_name().cmp(&a.file_name()));

            for item in items {
                if out.len() >= MAX_BRANCH_FILES {
                    *truncated = true;
                    break;
                }
                let file_name = item.file_name().to_string_lossy().into_owned();
                if file_name.is_empty() || file_name == ".DS_Store" {
                    continue;
                }
                let is_hidden = file_name.starts_with('.');
                if is_hidden && !self.show_hidden {
                    continue;
                }
                let path = item.path();
                let symlink_meta = fs::symlink_metadata(&path);
                let is_symlink = symlink_meta
                    .as_ref()
                    .map(|m| m.file_type().is_symlink())
                    .unwrap_or(false);
                if is_symlink {
                    continue;
                }
                let is_dir = symlink_meta.as_ref().map(|m| m.is_dir()).unwrap_or(false);
                let is_app_bundle = is_dir && file_name.to_ascii_lowercase().ends_with(".app");

                if is_dir && !is_app_bundle {
                    if !self.show_hidden && AUTO_SKIP_DIRS.contains(&file_name.as_str()) {
                        continue;
                    }
                    stack.push(path);
                } else if let Some(entry) = self.build_single_entry(&path, root_base, 0, true) {
                    out.push(DirTreeNode {
                        entry,
                        children: Vec::new(),
                    });
                }
            }
        }
    }

    fn build_single_entry(
        &self,
        full_path_buf: &Path,
        root_base: &Path,
        depth: u8,
        use_rel_as_display: bool,
    ) -> Option<DirEntry> {
        let symlink_meta = fs::symlink_metadata(full_path_buf).ok()?;
        let file_name = full_path_buf.file_name()?.to_string_lossy().into_owned();
        if file_name.is_empty() {
            return None;
        }
        let full_path = full_path_buf.to_string_lossy().into_owned();
        let rel_path = full_path_buf
            .strip_prefix(root_base)
            .map(|p| p.to_string_lossy().into_owned())
            .unwrap_or_else(|_| full_path.clone());
        let is_hidden = file_name.starts_with('.')
            || rel_path
                .split('/')
                .any(|seg| seg.starts_with('.') && seg.len() > 1);

        let is_symlink = symlink_meta.file_type().is_symlink();
        let meta = fs::metadata(full_path_buf).unwrap_or(symlink_meta);
        let is_dir = meta.is_dir();
        let mut size = if is_dir { 0 } else { meta.len() };
        let modified_sec = meta
            .modified()
            .ok()
            .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
            .map(|d| d.as_secs() as i64)
            .unwrap_or(0);
        let mode = meta.mode();

        let mut size_calculated = !is_dir;
        if is_dir {
            if let Some(&cached_sz) = self.calculated_dir_sizes.get(&full_path) {
                size = cached_sz;
                size_calculated = true;
            }
        }

        let display_base = if use_rel_as_display && rel_path.contains('/') {
            rel_path.clone()
        } else {
            file_name.clone()
        };

        let (stem, ext) = if is_dir {
            (display_base.clone(), String::new())
        } else {
            let (_, e) = split_stem_ext(&file_name);
            if e.is_empty() {
                (display_base.clone(), String::new())
            } else {
                let trim_len = display_base.len().saturating_sub(e.len() + 1);
                (display_base[..trim_len].to_string(), e)
            }
        };

        let selected = self.selected_paths.contains(&full_path);
        Some(DirEntry {
            name: if use_rel_as_display {
                display_base
            } else {
                file_name
            },
            stem,
            ext,
            full_path,
            rel_path,
            depth,
            has_children: false,
            is_expanded: false,
            is_last_sibling: false,
            tree_guides: Vec::new(),
            size,
            size_calculated,
            modified_sec,
            is_dir,
            is_parent: false,
            is_symlink,
            is_hidden,
            permissions: format_mode(mode, is_dir, is_symlink),
            selected,
        })
    }

    fn should_expand_dir(
        &self,
        full_path: &str,
        file_name: &str,
        depth: u8,
        is_symlink: bool,
        is_hidden: bool,
    ) -> bool {
        if is_symlink {
            return false;
        }
        if is_hidden && !self.show_hidden {
            return false;
        }
        if self.expanded_dirs.contains(full_path) {
            return (depth as usize) < (MAX_ALLOWED_DEPTH as usize + 3);
        }
        if self.collapsed_dirs.contains(full_path) {
            return false;
        }
        if depth >= self.max_depth {
            return false;
        }
        // Do not auto-expand macOS .app bundles or heavy build/VCS dirs unless manually expanded
        if file_name.to_ascii_lowercase().ends_with(".app") {
            return false;
        }
        if AUTO_SKIP_DIRS.contains(&file_name) {
            return false;
        }
        true
    }

    fn read_dir_nodes(
        &self,
        read_dir: fs::ReadDir,
        root_base: &Path,
        depth: u8,
        entry_count: &mut usize,
        truncated: &mut bool,
    ) -> Vec<DirTreeNode> {
        let mut raw_items: Vec<fs::DirEntry> = read_dir.flatten().collect();
        raw_items.sort_by(|a, b| a.file_name().cmp(&b.file_name()));

        let mut nodes = Vec::with_capacity(raw_items.len());
        for item in raw_items {
            if *entry_count >= MAX_EXPANDED_ENTRIES {
                *truncated = true;
                break;
            }
            let file_name = item.file_name().to_string_lossy().into_owned();
            if file_name.is_empty() {
                continue;
            }
            *entry_count += 1;

            let full_path_buf = item.path();
            let full_path = full_path_buf.to_string_lossy().into_owned();
            let rel_path = full_path_buf
                .strip_prefix(root_base)
                .map(|p| p.to_string_lossy().into_owned())
                .unwrap_or_else(|_| file_name.clone());
            let is_hidden = file_name.starts_with('.');

            let symlink_meta = fs::symlink_metadata(&full_path_buf);
            let is_symlink = symlink_meta
                .as_ref()
                .map(|m| m.file_type().is_symlink())
                .unwrap_or(false);

            let meta = fs::metadata(&full_path_buf).or(symlink_meta);
            let (is_dir, mut size, modified_sec, mode) = match meta {
                Ok(m) => {
                    let is_d = m.is_dir();
                    let sz = if is_d { 0 } else { m.len() };
                    let mtime = m
                        .modified()
                        .ok()
                        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                        .map(|d| d.as_secs() as i64)
                        .unwrap_or(0);
                    (is_d, sz, mtime, m.mode())
                }
                Err(_) => (false, 0, 0, 0o644),
            };

            let mut size_calculated = !is_dir;
            if is_dir {
                if let Some(&cached_sz) = self.calculated_dir_sizes.get(&full_path) {
                    size = cached_sz;
                    size_calculated = true;
                }
            }

            let (stem, ext) = if is_dir {
                (file_name.clone(), String::new())
            } else {
                split_stem_ext(&file_name)
            };

            let is_app_bundle = is_dir && file_name.to_ascii_lowercase().ends_with(".app");
            let mut has_children = false;
            let mut is_expanded = false;
            let mut children = Vec::new();

            if is_dir && !is_app_bundle {
                if self.should_expand_dir(&full_path, &file_name, depth, is_symlink, is_hidden) {
                    if *entry_count < MAX_EXPANDED_ENTRIES {
                        if let Ok(child_rd) = fs::read_dir(&full_path_buf) {
                            children = self.read_dir_nodes(
                                child_rd,
                                root_base,
                                depth.saturating_add(1),
                                entry_count,
                                truncated,
                            );
                            has_children = children
                                .iter()
                                .any(|c| self.show_hidden || !c.entry.is_hidden);
                            is_expanded = has_children;
                        }
                    } else {
                        *truncated = true;
                        has_children = dir_has_any_entry(&full_path_buf, self.show_hidden);
                    }
                } else if !is_hidden || self.show_hidden {
                    has_children = dir_has_any_entry(&full_path_buf, self.show_hidden);
                }
            }

            let selected = self.selected_paths.contains(&full_path);
            let entry = DirEntry {
                name: file_name,
                stem,
                ext,
                full_path,
                rel_path,
                depth,
                has_children,
                is_expanded,
                is_last_sibling: false,
                tree_guides: Vec::new(),
                size,
                size_calculated,
                modified_sec,
                is_dir,
                is_parent: false,
                is_symlink,
                is_hidden,
                permissions: format_mode(mode, is_dir, is_symlink),
                selected,
            };

            nodes.push(DirTreeNode { entry, children });
        }

        nodes
    }

    pub fn reload(&mut self) {
        let saved_filter = self.filter_query.clone();
        if let Some(uri) = self.remote_uri.clone() {
            if let Ok(entries) = crate::vfs::list_dir(&uri, None) {
                self.apply_remote_entries(&uri, entries, None);
                self.filter_query = saved_filter;
                self.rebuild_view();
            }
            return;
        }
        let current = self.current_path.clone();
        if self.load_tree_from(&current) {
            self.filter_query = saved_filter;
            self.rebuild_view();
        }
    }

    pub fn set_max_depth(&mut self, depth: u8) {
        if self.remote_uri.is_some() {
            return;
        }
        let clamped = depth.min(MAX_ALLOWED_DEPTH);
        self.max_depth = clamped;
        if clamped > 0 {
            self.branch_view = false;
            self.branch_selected_roots.clear();
            self.virtual_feed = None;
        }
        self.collapsed_dirs.clear();
        self.expanded_dirs.clear();
        let current = self.current_path.clone();
        let saved_filter = self.filter_query.clone();
        if self.load_tree_from(&current) {
            self.filter_query = saved_filter;
            self.rebuild_view();
        }
    }

    pub fn toggle_dir_expand(&mut self, full_path: &str) -> bool {
        if self.remote_uri.is_some() {
            return false;
        }
        let currently_expanded = self
            .all_entries
            .iter()
            .find(|e| e.full_path == full_path)
            .map(|e| e.is_expanded)
            .unwrap_or(false);

        if currently_expanded {
            self.expanded_dirs.remove(full_path);
            self.collapsed_dirs.insert(full_path.to_string());
        } else {
            self.collapsed_dirs.remove(full_path);
            self.expanded_dirs.insert(full_path.to_string());
        }

        let current = self.current_path.clone();
        let saved_filter = self.filter_query.clone();
        if self.load_tree_from(&current) {
            self.filter_query = saved_filter;
            self.rebuild_view();
        }
        !currently_expanded
    }

    pub fn rebuild_view(&mut self) {
        let field = self.sort_field;
        let asc = self.sort_ascending;
        sort_tree_nodes(&mut self.root_nodes, field, asc);

        let query_lower = self.filter_query.to_lowercase();
        let show_hidden = self.show_hidden;

        let mut flat = Vec::with_capacity(self.root_nodes.len() + 1);
        if let Some(ref parent) = self.parent_entry {
            flat.push(parent.clone());
        }

        let ancestor_guides = Vec::new();
        flatten_visible_nodes(
            &self.root_nodes,
            show_hidden || self.virtual_feed.is_some(),
            &query_lower,
            &self.selected_paths,
            &self.calculated_dir_sizes,
            &ancestor_guides,
            &mut flat,
        );

        self.visible_indices = (0..flat.len()).collect();
        self.all_entries = flat;
    }

    pub fn set_sort(&mut self, field: SortField, ascending: bool) {
        self.sort_field = field;
        self.sort_ascending = ascending;
        self.rebuild_view();
    }

    pub fn set_show_hidden(&mut self, show: bool) {
        if self.show_hidden == show {
            return;
        }
        self.show_hidden = show;
        self.reload();
    }

    pub fn set_filter(&mut self, query: &str) {
        self.filter_query = query.to_string();
        self.rebuild_view();
    }

    pub fn toggle_select(&mut self, visible_row: usize, calculate_dir_on_space: bool) -> bool {
        let Some(&entry_idx) = self.visible_indices.get(visible_row) else {
            return false;
        };
        if self.all_entries[entry_idx].is_parent {
            return false;
        }
        let full_path = self.all_entries[entry_idx].full_path.clone();
        let new_selected = !self.all_entries[entry_idx].selected;
        self.all_entries[entry_idx].selected = new_selected;
        if new_selected {
            self.selected_paths.insert(full_path.clone());
        } else {
            self.selected_paths.remove(&full_path);
        }

        if calculate_dir_on_space
            && self.all_entries[entry_idx].is_dir
            && self.remote_uri.is_none()
        {
            let dir_size = compute_directory_size(Path::new(&full_path));
            self.calculated_dir_sizes.insert(full_path, dir_size);
            self.all_entries[entry_idx].size = dir_size;
            self.all_entries[entry_idx].size_calculated = true;
        }
        new_selected
    }

    /// Total Commander `Alt+Shift+Enter` / `Ctrl+L`: calculates folder sizes for all visible
    /// directories in the pane so folders can be inspected and sorted by actual disk usage.
    pub fn calculate_all_dir_sizes(&mut self) -> usize {
        if self.remote_uri.is_some() {
            return 0;
        }
        let dir_paths: Vec<String> = self
            .visible_indices
            .iter()
            .filter_map(|&idx| self.all_entries.get(idx))
            .filter(|e| e.is_dir && !e.is_parent)
            .map(|e| e.full_path.clone())
            .collect();

        let mut count = 0usize;
        for p in dir_paths {
            let sz = compute_directory_size(Path::new(&p));
            self.calculated_dir_sizes.insert(p, sz);
            count += 1;
        }
        for node in &mut self.root_nodes {
            update_node_cached_sizes(node, &self.calculated_dir_sizes);
        }
        self.rebuild_view();
        count
    }

    /// Total Commander `Alt + Num+` / `Alt + Num-`: selects or unselects all visible files
    /// sharing the same extension as the focused entry.
    pub fn select_same_extension(&mut self, ext: &str, select: bool) -> usize {
        let target_ext = ext.trim().trim_start_matches('.').to_lowercase();
        let mut changed = 0usize;
        for &idx in &self.visible_indices {
            let entry = &mut self.all_entries[idx];
            if entry.is_parent || entry.is_dir {
                continue;
            }
            if entry.ext.to_lowercase() == target_ext {
                if entry.selected != select {
                    changed += 1;
                }
                entry.selected = select;
                if select {
                    self.selected_paths.insert(entry.full_path.clone());
                } else {
                    self.selected_paths.remove(&entry.full_path);
                }
            }
        }
        changed
    }

    /// Restores a previously saved set of selected paths (`Num /` in Total Commander).
    pub fn restore_selected_paths(&mut self, paths: &[String]) -> usize {
        let wanted: HashSet<&str> = paths.iter().map(|s| s.as_str()).collect();
        self.selected_paths.clear();
        let mut restored = 0usize;
        for &idx in &self.visible_indices {
            let entry = &mut self.all_entries[idx];
            if entry.is_parent {
                continue;
            }
            if wanted.contains(entry.full_path.as_str()) {
                entry.selected = true;
                self.selected_paths.insert(entry.full_path.clone());
                restored += 1;
            } else {
                entry.selected = false;
            }
        }
        restored
    }

    pub fn set_row_select(&mut self, visible_row: usize, select: bool) -> bool {
        let Some(&entry_idx) = self.visible_indices.get(visible_row) else {
            return false;
        };
        if self.all_entries[entry_idx].is_parent {
            return false;
        }
        let full_path = self.all_entries[entry_idx].full_path.clone();
        self.all_entries[entry_idx].selected = select;
        if select {
            self.selected_paths.insert(full_path);
        } else {
            self.selected_paths.remove(&full_path);
        }
        select
    }

    pub fn set_range_select(
        &mut self,
        start_row: usize,
        end_row: usize,
        select: bool,
        clear_others: bool,
    ) {
        if self.visible_indices.is_empty() {
            return;
        }
        if clear_others {
            for &idx in &self.visible_indices {
                if !self.all_entries[idx].is_parent {
                    self.all_entries[idx].selected = false;
                    self.selected_paths.remove(&self.all_entries[idx].full_path);
                }
            }
        }
        let max_idx = self.visible_indices.len() - 1;
        let lo = start_row.min(end_row).min(max_idx);
        let hi = start_row.max(end_row).min(max_idx);
        for row in lo..=hi {
            let entry_idx = self.visible_indices[row];
            if self.all_entries[entry_idx].is_parent {
                continue;
            }
            self.all_entries[entry_idx].selected = select;
            let p = self.all_entries[entry_idx].full_path.clone();
            if select {
                self.selected_paths.insert(p);
            } else {
                self.selected_paths.remove(&p);
            }
        }
    }

    pub fn select_all(&mut self, select: bool) {
        for &idx in &self.visible_indices {
            if !self.all_entries[idx].is_parent {
                self.all_entries[idx].selected = select;
                let p = self.all_entries[idx].full_path.clone();
                if select {
                    self.selected_paths.insert(p);
                } else {
                    self.selected_paths.remove(&p);
                }
            }
        }
    }

    pub fn invert_selection(&mut self, include_dirs: bool) {
        for &idx in &self.visible_indices {
            if self.all_entries[idx].is_parent {
                continue;
            }
            if !include_dirs && self.all_entries[idx].is_dir {
                continue;
            }
            let next = !self.all_entries[idx].selected;
            self.all_entries[idx].selected = next;
            let p = self.all_entries[idx].full_path.clone();
            if next {
                self.selected_paths.insert(p);
            } else {
                self.selected_paths.remove(&p);
            }
        }
    }

    pub fn select_by_pattern(&mut self, pattern: &str, select: bool) {
        let raw = pattern.trim().to_lowercase();
        if raw.is_empty() {
            return;
        }
        let masks: Vec<&str> = if raw.contains(';') || raw.contains(',') {
            raw.split(|c| c == ';' || c == ',')
                .map(|s| s.trim())
                .filter(|s| !s.is_empty())
                .collect()
        } else if raw.contains('*') && raw.contains(' ') {
            raw.split_whitespace().collect()
        } else {
            vec![raw.as_str()]
        };
        if masks.is_empty() {
            return;
        }

        for &idx in &self.visible_indices {
            let entry = &mut self.all_entries[idx];
            if entry.is_parent {
                continue;
            }
            let lower_name = entry.name.to_lowercase();
            let base_name = Path::new(&lower_name)
                .file_name()
                .map(|n| n.to_string_lossy().into_owned())
                .unwrap_or_else(|| lower_name.clone());
            if masks
                .iter()
                .any(|m| wildcard_match(m, &lower_name) || wildcard_match(m, &base_name))
            {
                entry.selected = select;
                if select {
                    self.selected_paths.insert(entry.full_path.clone());
                } else {
                    self.selected_paths.remove(&entry.full_path);
                }
            }
        }
    }

    pub fn get_visible_slice(&self, start: usize, count: usize) -> Vec<&DirEntry> {
        let total = self.visible_indices.len();
        if start >= total || count == 0 {
            return Vec::new();
        }
        let end = (start + count).min(total);
        self.visible_indices[start..end]
            .iter()
            .filter_map(|&idx| self.all_entries.get(idx))
            .collect()
    }

    pub fn summary(&self) -> PaneSummary {
        let mut total_files = 0usize;
        let mut total_dirs = 0usize;
        let mut selected_files = 0usize;
        let mut selected_dirs = 0usize;
        let mut selected_bytes = 0u64;
        let mut total_bytes = 0u64;

        for &idx in &self.visible_indices {
            let entry = &self.all_entries[idx];
            if entry.is_parent {
                continue;
            }
            if entry.is_dir {
                total_dirs += 1;
                if entry.selected {
                    selected_dirs += 1;
                    selected_bytes = selected_bytes.saturating_add(entry.size);
                }
            } else {
                total_files += 1;
                total_bytes = total_bytes.saturating_add(entry.size);
                if entry.selected {
                    selected_files += 1;
                    selected_bytes = selected_bytes.saturating_add(entry.size);
                }
            }
        }

        PaneSummary {
            current_path: self.current_location(),
            total_rows: self.visible_indices.len(),
            total_files,
            total_dirs,
            selected_files,
            selected_dirs,
            selected_bytes,
            total_bytes,
            volume_free_bytes: self.volume_free_bytes,
            volume_total_bytes: self.volume_total_bytes,
            sort_field: self.sort_field as u8,
            sort_ascending: self.sort_ascending,
            show_hidden: self.show_hidden,
            max_depth: self.max_depth,
            branch_view: self.branch_view,
            virtual_title: self.virtual_feed.as_ref().map(|(t, _)| t.clone()),
            tree_truncated: self.tree_truncated,
            filter_query: self.filter_query.clone(),
            error_message: self.last_error.clone(),
        }
    }

    fn update_volume_stats(&mut self) {
        let path_str = self.current_path.to_string_lossy();
        if let Ok(c_path) = CString::new(path_str.as_bytes()) {
            unsafe {
                let mut stat: libc::statfs = std::mem::zeroed();
                if libc::statfs(c_path.as_ptr(), &mut stat) == 0 {
                    let bsize = stat.f_bsize as u64;
                    self.volume_free_bytes = (stat.f_bavail as u64).saturating_mul(bsize);
                    self.volume_total_bytes = (stat.f_blocks as u64).saturating_mul(bsize);
                }
            }
        }
    }
}

fn update_node_cached_sizes(node: &mut DirTreeNode, sizes: &HashMap<String, u64>) {
    if node.entry.is_dir {
        if let Some(&sz) = sizes.get(&node.entry.full_path) {
            node.entry.size = sz;
            node.entry.size_calculated = true;
        }
    }
    for child in &mut node.children {
        update_node_cached_sizes(child, sizes);
    }
}

fn dir_has_any_entry(path: &Path, show_hidden: bool) -> bool {
    let Ok(rd) = fs::read_dir(path) else {
        return false;
    };
    for item in rd.flatten() {
        let name = item.file_name();
        let s = name.to_string_lossy();
        if s.is_empty() {
            continue;
        }
        if !show_hidden && s.starts_with('.') {
            continue;
        }
        return true;
    }
    false
}

fn sort_tree_nodes(nodes: &mut [DirTreeNode], field: SortField, asc: bool) {
    nodes.sort_by(|a, b| compare_entries(&a.entry, &b.entry, field, asc));
    for node in nodes.iter_mut() {
        if !node.children.is_empty() {
            sort_tree_nodes(&mut node.children, field, asc);
        }
    }
}

fn node_matches_filter(node: &DirTreeNode, show_hidden: bool, query_lower: &str) -> bool {
    if !show_hidden && node.entry.is_hidden {
        return false;
    }
    if query_lower.is_empty() {
        return true;
    }
    if node.entry.name.to_lowercase().contains(query_lower)
        || node.entry.rel_path.to_lowercase().contains(query_lower)
    {
        return true;
    }
    node.children
        .iter()
        .any(|c| node_matches_filter(c, show_hidden, query_lower))
}

fn flatten_visible_nodes(
    nodes: &[DirTreeNode],
    show_hidden: bool,
    query_lower: &str,
    selected_paths: &HashSet<String>,
    calculated_sizes: &HashMap<String, u64>,
    ancestor_guides: &[bool],
    out: &mut Vec<DirEntry>,
) {
    let visible: Vec<&DirTreeNode> = nodes
        .iter()
        .filter(|n| node_matches_filter(n, show_hidden, query_lower))
        .collect();
    let count = visible.len();

    for (i, node) in visible.into_iter().enumerate() {
        let is_last = i + 1 == count;
        let mut entry = node.entry.clone();
        entry.selected = selected_paths.contains(&entry.full_path);
        if entry.is_dir {
            if let Some(&sz) = calculated_sizes.get(&entry.full_path) {
                entry.size = sz;
                entry.size_calculated = true;
            }
        }
        entry.is_last_sibling = is_last;
        entry.tree_guides = if entry.depth == 0 {
            Vec::new()
        } else {
            ancestor_guides.to_vec()
        };

        let has_visible_children = !node.children.is_empty()
            && node
                .children
                .iter()
                .any(|c| node_matches_filter(c, show_hidden, query_lower));
        entry.is_expanded = node.entry.is_expanded && has_visible_children;

        let depth = entry.depth;
        out.push(entry);

        if has_visible_children {
            let mut next_guides = ancestor_guides.to_vec();
            if depth >= 1 {
                next_guides.push(!is_last);
            }
            flatten_visible_nodes(
                &node.children,
                show_hidden,
                query_lower,
                selected_paths,
                calculated_sizes,
                &next_guides,
                out,
            );
        }
    }
}

fn split_stem_ext(name: &str) -> (String, String) {
    // Hidden dotfiles like ".gitignore" have stem ".gitignore" and empty ext
    if let Some(dot_pos) = name.rfind('.') {
        if dot_pos > 0 && dot_pos < name.len() - 1 {
            return (
                name[..dot_pos].to_string(),
                name[dot_pos + 1..].to_string(),
            );
        }
    }
    (name.to_string(), String::new())
}

pub fn compute_directory_size(path: &Path) -> u64 {
    let mut total: u64 = 0;
    let mut stack = vec![path.to_path_buf()];
    let mut visited_files = 0usize;
    while let Some(curr) = stack.pop() {
        if visited_files > 1_000_000 {
            break;
        }
        if let Ok(rd) = fs::read_dir(&curr) {
            for entry in rd.flatten() {
                visited_files += 1;
                if let Ok(ft) = entry.file_type() {
                    if ft.is_symlink() {
                        continue;
                    }
                    if ft.is_dir() {
                        stack.push(entry.path());
                    } else if ft.is_file() {
                        if let Ok(m) = entry.metadata() {
                            total = total.saturating_add(m.len());
                        }
                    }
                }
            }
        }
    }
    total
}

pub fn wildcard_match(pattern: &str, text: &str) -> bool {
    if pattern == "*" || pattern == "*.*" {
        return true;
    }
    let parts: Vec<&str> = pattern.split('*').collect();
    if parts.len() == 1 {
        return text.contains(pattern);
    }
    let mut pos = 0usize;
    for (i, part) in parts.iter().enumerate() {
        if part.is_empty() {
            continue;
        }
        if i == 0 && !pattern.starts_with('*') {
            if !text.starts_with(part) {
                return false;
            }
            pos = part.len();
        } else if i == parts.len() - 1 && !pattern.ends_with('*') {
            return text[pos..].ends_with(part);
        } else if let Some(found) = text[pos..].find(part) {
            pos += found + part.len();
        } else {
            return false;
        }
    }
    true
}
