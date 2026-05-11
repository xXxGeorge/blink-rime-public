use std::collections::HashMap;
use std::env;
use std::ffi::{CStr, CString, c_char, c_void};
use std::mem::MaybeUninit;
use std::path::PathBuf;

use anyhow::{Context as _, bail};

use crate::protocol::{
	Candidate, HelperState, PageDirection, QueryResult, ResetResult, SelectResult, StatusResult,
};
use crate::HelperRuntimeConfig;

type Bool = i32;
type RimeSessionId = usize;

const TRUE: Bool = 1;

#[repr(C)]
struct RimeTraits {
	data_size: i32,
	shared_data_dir: *const c_char,
	user_data_dir: *const c_char,
	distribution_name: *const c_char,
	distribution_code_name: *const c_char,
	distribution_version: *const c_char,
	app_name: *const c_char,
	modules: *const *const c_char,
	min_log_level: i32,
	log_dir: *const c_char,
	prebuilt_data_dir: *const c_char,
	staging_dir: *const c_char,
}

#[repr(C)]
struct RimeComposition {
	length: i32,
	cursor_pos: i32,
	sel_start: i32,
	sel_end: i32,
	preedit: *mut c_char,
}

#[repr(C)]
struct RimeCandidate {
	text: *mut c_char,
	comment: *mut c_char,
	reserved: *mut c_void,
}

#[repr(C)]
struct RimeMenu {
	page_size: i32,
	page_no: i32,
	is_last_page: Bool,
	highlighted_candidate_index: i32,
	num_candidates: i32,
	candidates: *mut RimeCandidate,
	select_keys: *mut c_char,
}

#[repr(C)]
struct RimeCommit {
	data_size: i32,
	text: *mut c_char,
}

#[repr(C)]
struct RimeContext {
	data_size: i32,
	composition: RimeComposition,
	menu: RimeMenu,
	commit_text_preview: *mut c_char,
	select_labels: *mut *mut c_char,
}

#[repr(C)]
struct RimeStatus {
	data_size: i32,
	schema_id: *mut c_char,
	schema_name: *mut c_char,
	is_disabled: Bool,
	is_composing: Bool,
	is_ascii_mode: Bool,
	is_full_shape: Bool,
	is_simplified: Bool,
	is_traditional: Bool,
	is_ascii_punct: Bool,
}

#[repr(C)]
struct RimeApi {
	data_size: i32,
	setup: Option<unsafe extern "C" fn(*mut RimeTraits)>,
	set_notification_handler:
		Option<unsafe extern "C" fn(RimeNotificationHandler, *mut c_void)>,
	initialize: Option<unsafe extern "C" fn(*mut RimeTraits)>,
	finalize: Option<unsafe extern "C" fn()>,
	start_maintenance: Option<unsafe extern "C" fn(Bool) -> Bool>,
	is_maintenance_mode: Option<unsafe extern "C" fn() -> Bool>,
	join_maintenance_thread: Option<unsafe extern "C" fn()>,
	deployer_initialize: Option<unsafe extern "C" fn(*mut RimeTraits)>,
	prebuild: *const c_void,
	deploy: *const c_void,
	deploy_schema: *const c_void,
	deploy_config_file: *const c_void,
	sync_user_data: *const c_void,
	create_session: Option<unsafe extern "C" fn() -> RimeSessionId>,
	find_session: Option<unsafe extern "C" fn(RimeSessionId) -> Bool>,
	destroy_session: Option<unsafe extern "C" fn(RimeSessionId) -> Bool>,
	cleanup_stale_sessions: *const c_void,
	cleanup_all_sessions: *const c_void,
	process_key: Option<unsafe extern "C" fn(RimeSessionId, i32, i32) -> Bool>,
	commit_composition: *const c_void,
	clear_composition: Option<unsafe extern "C" fn(RimeSessionId)>,
	get_commit: Option<unsafe extern "C" fn(RimeSessionId, *mut RimeCommit) -> Bool>,
	free_commit: Option<unsafe extern "C" fn(*mut RimeCommit) -> Bool>,
	get_context: Option<unsafe extern "C" fn(RimeSessionId, *mut RimeContext) -> Bool>,
	free_context: Option<unsafe extern "C" fn(*mut RimeContext) -> Bool>,
	get_status: Option<unsafe extern "C" fn(RimeSessionId, *mut RimeStatus) -> Bool>,
	free_status: Option<unsafe extern "C" fn(*mut RimeStatus) -> Bool>,
	set_option: Option<unsafe extern "C" fn(RimeSessionId, *const c_char, Bool)>,
	get_option: *const c_void,
	set_property: *const c_void,
	get_property: *const c_void,
	get_schema_list: *const c_void,
	free_schema_list: *const c_void,
	get_current_schema: *const c_void,
	select_schema: Option<unsafe extern "C" fn(RimeSessionId, *const c_char) -> Bool>,
	schema_open: *const c_void,
	config_open: *const c_void,
	config_close: *const c_void,
	config_get_bool: *const c_void,
	config_get_int: *const c_void,
	config_get_double: *const c_void,
	config_get_string: *const c_void,
	config_get_cstring: *const c_void,
	config_update_signature: *const c_void,
	config_begin_map: *const c_void,
	config_next: *const c_void,
	config_end: *const c_void,
	simulate_key_sequence: Option<unsafe extern "C" fn(RimeSessionId, *const c_char) -> Bool>,
	register_module: *const c_void,
	find_module: *const c_void,
	run_task: *const c_void,
	get_shared_data_dir: *const c_void,
	get_user_data_dir: *const c_void,
	get_sync_dir: *const c_void,
	get_user_id: *const c_void,
	get_user_data_sync_dir: *const c_void,
	config_init: *const c_void,
	config_load_string: *const c_void,
	config_set_bool: *const c_void,
	config_set_int: *const c_void,
	config_set_double: *const c_void,
	config_set_string: *const c_void,
	config_get_item: *const c_void,
	config_set_item: *const c_void,
	config_clear: *const c_void,
	config_create_list: *const c_void,
	config_create_map: *const c_void,
	config_list_size: *const c_void,
	config_begin_list: *const c_void,
	get_input: Option<unsafe extern "C" fn(RimeSessionId) -> *const c_char>,
	get_caret_pos: *const c_void,
	select_candidate: Option<unsafe extern "C" fn(RimeSessionId, usize) -> Bool>,
	get_version: Option<unsafe extern "C" fn() -> *const c_char>,
	set_caret_pos: *const c_void,
	select_candidate_on_current_page: Option<unsafe extern "C" fn(RimeSessionId, usize) -> Bool>,
	candidate_list_begin: *const c_void,
	candidate_list_next: *const c_void,
	candidate_list_end: *const c_void,
	user_config_open: *const c_void,
	candidate_list_from_index: *const c_void,
	get_prebuilt_data_dir: *const c_void,
	get_staging_dir: *const c_void,
	commit_proto: *const c_void,
	context_proto: *const c_void,
	status_proto: *const c_void,
	get_state_label: *const c_void,
	delete_candidate: *const c_void,
	delete_candidate_on_current_page: *const c_void,
	get_state_label_abbreviated: *const c_void,
	set_input: Option<unsafe extern "C" fn(RimeSessionId, *const c_char) -> Bool>,
	get_shared_data_dir_s: *const c_void,
	get_user_data_dir_s: *const c_void,
	get_prebuilt_data_dir_s: *const c_void,
	get_staging_dir_s: *const c_void,
	get_sync_dir_s: *const c_void,
	highlight_candidate: *const c_void,
	highlight_candidate_on_current_page: *const c_void,
	change_page: Option<unsafe extern "C" fn(RimeSessionId, Bool) -> Bool>,
}

type RimeNotificationHandler =
	Option<unsafe extern "C" fn(*mut c_void, RimeSessionId, *const c_char, *const c_char)>;

unsafe extern "C" {
	fn rime_get_api() -> *mut RimeApi;
}

#[derive(Debug, Clone)]
pub struct EngineOptions {
	pub shared_data_dir: Option<PathBuf>,
	pub user_data_dir: Option<PathBuf>,
	pub schema_id: Option<String>,
	pub log_dir: Option<PathBuf>,
	pub min_log_level: i32,
}

#[derive(Debug, Clone)]
struct SessionState {
	rime_session_id: RimeSessionId,
	last_input: String,
	current_page: usize,
	candidate_ids: Vec<String>,
	candidate_texts: Vec<String>,
	candidate_comments: Vec<String>,
}

impl SessionState {
	fn new(rime_session_id: RimeSessionId) -> Self {
		Self {
			rime_session_id,
			last_input: String::new(),
			current_page: 0,
			candidate_ids: Vec::new(),
			candidate_texts: Vec::new(),
			candidate_comments: Vec::new(),
		}
	}
}

pub struct Engine {
	api: &'static RimeApi,
	initialized: bool,
	sessions: HashMap<String, SessionState>,
	options: EngineOptions,
	runtime: Option<HelperRuntimeConfig>,
}

unsafe impl Send for Engine {}

impl Engine {
	pub fn new(options: EngineOptions) -> anyhow::Result<Self> {
		let api = unsafe { rime_get_api().as_ref() }.context("failed to load librime api")?;
		Ok(Self {
			api,
			initialized: false,
			sessions: HashMap::new(),
			options,
			runtime: None,
		})
	}

	pub fn initialize(&mut self, runtime: &HelperRuntimeConfig) -> anyhow::Result<StatusResult> {
		let shared_data_dir = cstring_from_path(self.options.shared_data_dir.as_ref())?;
		let user_data_dir = cstring_from_path(self.options.user_data_dir.as_ref())?;
		let log_dir = cstring_from_path(self.options.log_dir.as_ref())?;
		let distribution_name = CString::new("Blink Rime Helper")?;
		let distribution_code_name = CString::new("blink-rime-helper")?;
		let distribution_version = CString::new(env!("CARGO_PKG_VERSION"))?;
		let app_name = CString::new("rime.blink-rime-helper")?;

		let mut traits = RimeTraits {
			data_size: std::mem::size_of::<RimeTraits>() as i32 - std::mem::size_of::<i32>() as i32,
			shared_data_dir: shared_data_dir.as_ref().map_or(std::ptr::null(), |value| value.as_ptr()),
			user_data_dir: user_data_dir.as_ref().map_or(std::ptr::null(), |value| value.as_ptr()),
			distribution_name: distribution_name.as_ptr(),
			distribution_code_name: distribution_code_name.as_ptr(),
			distribution_version: distribution_version.as_ptr(),
			app_name: app_name.as_ptr(),
			modules: std::ptr::null(),
			min_log_level: self.options.min_log_level,
			log_dir: log_dir.as_ref().map_or(std::ptr::null(), |value| value.as_ptr()),
			prebuilt_data_dir: std::ptr::null(),
			staging_dir: std::ptr::null(),
		};

		unsafe {
			self.api.setup.context("librime setup missing")?(&mut traits);
			self.api.initialize.context("librime initialize missing")?(&mut traits);
			if let Some(start_maintenance) = self.api.start_maintenance {
				if start_maintenance(TRUE) == TRUE {
					self.api
						.join_maintenance_thread
						.context("librime join_maintenance_thread missing")?();
				}
			}
		}

		self.initialized = true;
		self.runtime = Some(runtime.clone());
		Ok(StatusResult {
			protocol_version: 1,
			helper_version: env!("CARGO_PKG_VERSION").to_string(),
			rime_version: self.rime_version(),
			pid: runtime.pid,
			executable_path: runtime.executable_path.clone(),
			binary_mtime_ms: runtime.binary_mtime_ms,
			schema_id: runtime.schema_id.clone(),
			socket_path: runtime.socket_path.clone(),
			shared_data_dir: runtime.shared_data_dir.clone(),
			user_data_dir: runtime.user_data_dir.clone(),
			state: HelperState::Ready,
			message: "ready".to_string(),
		})
	}

	pub fn query(&mut self, session_id: &str, input: &str) -> anyhow::Result<QueryResult> {
		let api = self.api;
		let rime_session_id = self.session_mut(session_id)?.rime_session_id;
		unsafe {
			api
				.clear_composition
				.context("librime clear_composition missing")?(rime_session_id);
			let mut accepted_by_process_key = false;
			let mut process_key_rejected = false;
			if let Some(process_key) = api.process_key {
				accepted_by_process_key = true;
				for character in input.chars() {
					if process_key(rime_session_id, character as i32, 0) != TRUE {
						accepted_by_process_key = false;
						process_key_rejected = true;
						break;
					}
				}
			}

			if !accepted_by_process_key {
				api
					.clear_composition
					.context("librime clear_composition missing")?(rime_session_id);
				let input = CString::new(input)?;
				if let Some(simulate_key_sequence) = api.simulate_key_sequence {
					if simulate_key_sequence(rime_session_id, input.as_ptr()) != TRUE {
						if process_key_rejected {
							bail!("librime rejected key input and simulated input");
						}
						bail!("librime rejected simulated input");
					}
				} else if api
					.set_input
					.context("librime set_input missing")?(rime_session_id, input.as_ptr())
					!= TRUE
				{
					if process_key_rejected {
						bail!("librime rejected key input and direct input");
					}
					bail!("librime rejected input");
				}
			}
		}

		self.session_mut(session_id)?.last_input = input.to_string();
		self.context_to_query_result(session_id, input)
	}

	pub fn page(&mut self, session_id: &str, direction: PageDirection) -> anyhow::Result<QueryResult> {
		let api = self.api;
		let (rime_session_id, last_input) = {
			let session = self.session_mut(session_id)?;
			if session.last_input.is_empty() {
				bail!("no_active_query");
			}
			(session.rime_session_id, session.last_input.clone())
		};

		let backward = matches!(direction, PageDirection::Prev);
		unsafe {
			if api
				.change_page
				.context("librime change_page missing")?(rime_session_id, if backward { TRUE } else { 0 })
				!= TRUE
			{
				bail!("page change failed");
			}
		}

		self.context_to_query_result(session_id, &last_input)
	}

	pub fn select(&mut self, session_id: &str, candidate_id: &str) -> anyhow::Result<SelectResult> {
		self.select_internal(session_id, candidate_id, true)
	}

	fn select_internal(
		&mut self,
		session_id: &str,
		candidate_id: &str,
		allow_fallback: bool,
	) -> anyhow::Result<SelectResult> {
		let api = self.api;
		let (rime_session_id, last_input, candidate_index, candidate_text, candidate_comment) = {
			let session = self.session_mut(session_id)?;
			let candidate_index = session
				.candidate_ids
				.iter()
				.position(|item| item == candidate_id)
				.context("stale_candidate")?;
			let candidate_text = session
				.candidate_texts
				.get(candidate_index)
				.cloned()
				.context("stale_candidate")?;
			let candidate_comment = session
				.candidate_comments
				.get(candidate_index)
				.cloned()
				.context("stale_candidate")?;
			(
				session.rime_session_id,
				session.last_input.clone(),
				candidate_index,
				candidate_text,
				candidate_comment,
			)
		};

		unsafe {
			if api
				.select_candidate_on_current_page
				.context("librime select_candidate_on_current_page missing")?(rime_session_id, candidate_index)
				!= TRUE
			{
				bail!("candidate selection failed");
			}
		}

		let mut committed_text = self.read_commit_text(rime_session_id)?.unwrap_or_default();
		let mut remaining = self.raw_input(rime_session_id)?;
		let mut consumed_text_length = last_input.len().saturating_sub(remaining.len());

		if allow_fallback
			&& consumed_text_length == 0
			&& remaining == last_input
		{
			if let Some(fallback) =
				self.fallback_partial_select(session_id, &last_input, &candidate_text, &candidate_comment)?
			{
				committed_text = fallback.committed_text;
				remaining = fallback.remaining;
				consumed_text_length = fallback.consumed_text_length;
			}
		}

		unsafe {
			api
				.clear_composition
				.context("librime clear_composition missing")?(rime_session_id);
		}
		let session = self.session_mut(session_id)?;
		session.last_input.clear();
		session.candidate_ids.clear();
		session.candidate_texts.clear();
		session.candidate_comments.clear();
		session.current_page = 0;

		Ok(SelectResult {
			session_id: session_id.to_string(),
			selected_candidate_id: candidate_id.to_string(),
			committed_text,
			consumed_text_length,
			remaining_composition: remaining,
			learned: true,
		})
	}

	fn fallback_partial_select(
		&mut self,
		session_id: &str,
		full_input: &str,
		candidate_text: &str,
		candidate_comment: &str,
	) -> anyhow::Result<Option<FallbackSelection>> {
		let fallback_session_id = format!("{session_id}::fallback");
		let boundaries = char_boundaries(full_input);

		for &boundary in boundaries.iter().rev().skip(1) {
			let prefix = &full_input[..boundary];
			let Some(candidate_id) =
				self.find_candidate_across_pages(&fallback_session_id, prefix, candidate_text, candidate_comment)?
			else {
				continue;
			};

			let selected = self.select_internal(&fallback_session_id, &candidate_id, false)?;
			if selected.committed_text == candidate_text && selected.consumed_text_length > 0 {
				let (_, remaining) = split_at_char_count(full_input, selected.consumed_text_length);
				let _ = self.reset(&fallback_session_id, Some("fallback-cleanup".to_string()));
				return Ok(Some(FallbackSelection {
					committed_text: candidate_text.to_string(),
					consumed_text_length: selected.consumed_text_length,
					remaining,
				}));
			}
		}

		let _ = self.reset(&fallback_session_id, Some("fallback-cleanup".to_string()));
		Ok(None)
	}

	fn find_candidate_across_pages(
		&mut self,
		session_id: &str,
		input: &str,
		target_text: &str,
		target_comment: &str,
	) -> anyhow::Result<Option<String>> {
		let mut query = self.query(session_id, input)?;

		loop {
			if let Some(candidate) = query.candidates.iter().find(|candidate| {
				candidate.text == target_text && candidate.comment == target_comment
			}) {
				return Ok(Some(candidate.candidate_id.clone()));
			}
			if !query.has_next {
				return Ok(None);
			}
			query = self.page(session_id, PageDirection::Next)?;
		}
	}

	pub fn reset(&mut self, session_id: &str, reason: Option<String>) -> anyhow::Result<ResetResult> {
		let api = self.api;
		let Some(session) = self.sessions.get_mut(session_id) else {
			return Ok(ResetResult {
				session_id: session_id.to_string(),
				cleared: true,
				reason,
			});
		};

		unsafe {
			api
				.clear_composition
				.context("librime clear_composition missing")?(session.rime_session_id);
		}
		session.last_input.clear();
		session.candidate_ids.clear();
		session.candidate_texts.clear();
		session.candidate_comments.clear();
		session.current_page = 0;

		Ok(ResetResult {
			session_id: session_id.to_string(),
			cleared: true,
			reason,
		})
	}

	pub fn status(&mut self) -> anyhow::Result<StatusResult> {
		let runtime = self.runtime.clone();
		Ok(StatusResult {
			protocol_version: 1,
			helper_version: env!("CARGO_PKG_VERSION").to_string(),
			rime_version: self.rime_version(),
			pid: runtime.as_ref().and_then(|item| item.pid),
			executable_path: runtime.as_ref().and_then(|item| item.executable_path.clone()),
			binary_mtime_ms: runtime.as_ref().and_then(|item| item.binary_mtime_ms),
			schema_id: self.options.schema_id.clone(),
			socket_path: runtime
				.as_ref()
				.and_then(|item| item.socket_path.clone())
				.or_else(|| env::var("BLINK_RIME_SOCKET_PATH").ok()),
			shared_data_dir: self.options.shared_data_dir.as_ref().map(|path| path.display().to_string()),
			user_data_dir: self.options.user_data_dir.as_ref().map(|path| path.display().to_string()),
			state: if self.initialized {
				HelperState::Ready
			} else {
				HelperState::Starting
			},
			message: if self.initialized {
				"ready".to_string()
			} else {
				"initializing".to_string()
			},
		})
	}

	fn session_mut(&mut self, session_id: &str) -> anyhow::Result<&mut SessionState> {
		if !self.initialized {
			bail!("not_ready");
		}

		if !self.sessions.contains_key(session_id) {
			let rime_session_id = unsafe {
				self.api
					.create_session
					.context("librime create_session missing")?()
			};
			if rime_session_id == 0 {
				bail!("failed to create librime session");
			}

			let state = SessionState::new(rime_session_id);
			if let Some(schema_id) = &self.options.schema_id {
				let schema_id = CString::new(schema_id.as_str())?;
				unsafe {
					let selected = self
						.api
						.select_schema
						.context("librime select_schema missing")?(rime_session_id, schema_id.as_ptr());
					if selected != TRUE {
						bail!("failed to select schema");
					}
				}
			}
			let ascii_mode = CString::new("ascii_mode")?;
			unsafe {
				self.api
					.set_option
					.context("librime set_option missing")?(rime_session_id, ascii_mode.as_ptr(), 0);
			}
			self.sessions.insert(session_id.to_string(), state);
		}

		self.sessions
			.get_mut(session_id)
			.context("missing session state after creation")
	}

	fn context_to_query_result(&mut self, session_id: &str, input: &str) -> anyhow::Result<QueryResult> {
		let api = self.api;
		let rime_session_id = self.session_mut(session_id)?.rime_session_id;
		let mut context = MaybeUninit::<RimeContext>::zeroed();
		unsafe {
			(*context.as_mut_ptr()).data_size =
				std::mem::size_of::<RimeContext>() as i32 - std::mem::size_of::<i32>() as i32;
		}

		let ok = unsafe {
			api
				.get_context
				.context("librime get_context missing")?(rime_session_id, context.as_mut_ptr())
		};
		if ok != TRUE {
			bail!("failed to retrieve context");
		}
		let context = unsafe { context.assume_init() };

		let menu = &context.menu;
		let page = menu.page_no.max(0) as usize;
		let num_candidates = menu.num_candidates.max(0) as usize;
		let mut candidates = Vec::with_capacity(num_candidates);
		let mut candidate_ids = Vec::with_capacity(num_candidates);
		let mut candidate_texts = Vec::with_capacity(num_candidates);
		let mut candidate_comments = Vec::with_capacity(num_candidates);

		for index in 0..num_candidates {
			let raw = unsafe { menu.candidates.add(index).as_ref() }.context("candidate pointer missing")?;
			let candidate_id = format!("{session_id}:{page}:{index}:{}", input.len());
			let text = c_string(raw.text);
			let comment = c_string(raw.comment);
			candidate_ids.push(candidate_id.clone());
			candidate_texts.push(text.clone());
			candidate_comments.push(comment.clone());
			candidates.push(Candidate {
				candidate_id,
				text,
				comment,
			});
		}

		{
			let session = self.session_mut(session_id)?;
			session.candidate_ids = candidate_ids;
			session.candidate_texts = candidate_texts;
			session.candidate_comments = candidate_comments;
			session.current_page = page;
		}

		let result = QueryResult {
			session_id: session_id.to_string(),
			input: input.to_string(),
			composition: self.raw_input(rime_session_id)?,
			page,
			page_size: menu.page_size.max(0) as usize,
			has_prev: page > 0,
			has_next: menu.is_last_page != TRUE,
			candidates,
			request_key: format!("{session_id}:{input}:{page}"),
		};

		unsafe {
			api
				.free_context
				.context("librime free_context missing")?(&context as *const RimeContext as *mut RimeContext);
		}

		Ok(result)
	}

	fn raw_input(&self, session_id: RimeSessionId) -> anyhow::Result<String> {
		let input_ptr = unsafe {
			self.api
				.get_input
				.context("librime get_input missing")?(session_id)
		};
		Ok(c_const_string(input_ptr))
	}

	fn read_commit_text(&self, session_id: RimeSessionId) -> anyhow::Result<Option<String>> {
		let mut commit = MaybeUninit::<RimeCommit>::zeroed();
		unsafe {
			(*commit.as_mut_ptr()).data_size =
				std::mem::size_of::<RimeCommit>() as i32 - std::mem::size_of::<i32>() as i32;
		}
		let got_commit = unsafe {
			self.api
				.get_commit
				.context("librime get_commit missing")?(session_id, commit.as_mut_ptr())
		};
		if got_commit != TRUE {
			return Ok(None);
		}
		let mut commit = unsafe { commit.assume_init() };
		let text = c_string(commit.text);
		unsafe {
			self.api
				.free_commit
				.context("librime free_commit missing")?(&mut commit);
		}
		Ok(Some(text))
	}

	fn rime_version(&self) -> Option<String> {
		unsafe {
			self.api
				.get_version
				.and_then(|func| {
					let value = func();
					if value.is_null() {
						None
					} else {
						Some(CStr::from_ptr(value).to_string_lossy().into_owned())
					}
				})
		}
	}

}

impl Drop for Engine {
	fn drop(&mut self) {
		for session in self.sessions.values() {
			if let Some(destroy_session) = self.api.destroy_session {
				unsafe {
					let _ = destroy_session(session.rime_session_id);
				}
			}
		}
		if self.initialized {
			if let Some(finalize) = self.api.finalize {
				unsafe {
					finalize();
				}
			}
		}
	}
}

struct FallbackSelection {
	committed_text: String,
	consumed_text_length: usize,
	remaining: String,
}

fn cstring_from_path(path: Option<&PathBuf>) -> anyhow::Result<Option<CString>> {
	match path {
		Some(path) => Ok(Some(CString::new(path.to_string_lossy().into_owned())?)),
		None => Ok(None),
	}
}

fn c_string(value: *mut c_char) -> String {
	c_const_string(value.cast_const())
}

fn c_const_string(value: *const c_char) -> String {
	if value.is_null() {
		String::new()
	} else {
		unsafe { CStr::from_ptr(value) }.to_string_lossy().into_owned()
	}
}

fn char_boundaries(value: &str) -> Vec<usize> {
	let mut boundaries = value.char_indices().map(|(index, _)| index).collect::<Vec<_>>();
	boundaries.push(value.len());
	boundaries
}

fn split_at_char_count(value: &str, char_count: usize) -> (String, String) {
	let split_index = if char_count == 0 {
		0
	} else {
		value
			.char_indices()
			.nth(char_count)
			.map(|(index, _)| index)
			.unwrap_or(value.len())
	};

	(
		value[..split_index].to_string(),
		value[split_index..].to_string(),
	)
}
