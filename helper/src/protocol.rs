use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Deserialize)]
#[serde(tag = "method", rename_all = "camelCase")]
pub enum Request {
	Ping {
		id: u64,
	},
	GetStatus {
		id: u64,
	},
	Query {
		id: u64,
		params: QueryParams,
	},
	Page {
		id: u64,
		params: PageParams,
	},
	Select {
		id: u64,
		params: SelectParams,
	},
	Reset {
		id: u64,
		params: ResetParams,
	},
}

impl Request {
	pub fn id(&self) -> u64 {
		match self {
			Request::Ping { id }
			| Request::GetStatus { id }
			| Request::Query { id, .. }
			| Request::Page { id, .. }
			| Request::Select { id, .. }
			| Request::Reset { id, .. } => *id,
		}
	}
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct QueryParams {
	pub session_id: String,
	pub input: String,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PageParams {
	pub session_id: String,
	pub direction: PageDirection,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SelectParams {
	pub session_id: String,
	pub candidate_id: String,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ResetParams {
	pub session_id: String,
	pub reason: Option<String>,
}

#[derive(Debug, Clone, Copy, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum PageDirection {
	Prev,
	Next,
}

#[derive(Debug, Clone, Serialize)]
pub struct Response<T> {
	pub id: u64,
	pub result: T,
}

#[derive(Debug, Clone, Serialize)]
pub struct ErrorResponse {
	pub id: u64,
	pub error: RpcError,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RpcError {
	pub code: &'static str,
	pub message: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PingResult {
	pub protocol_version: u32,
	pub helper_version: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct StatusResult {
	pub protocol_version: u32,
	pub helper_version: String,
	pub rime_version: Option<String>,
	pub pid: Option<u32>,
	pub executable_path: Option<String>,
	pub binary_mtime_ms: Option<u128>,
	pub schema_id: Option<String>,
	pub socket_path: Option<String>,
	pub shared_data_dir: Option<String>,
	pub user_data_dir: Option<String>,
	pub state: HelperState,
	pub message: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum HelperState {
	Starting,
	Ready,
	Error,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct QueryResult {
	pub session_id: String,
	pub input: String,
	pub composition: String,
	pub page: usize,
	pub page_size: usize,
	pub has_prev: bool,
	pub has_next: bool,
	pub candidates: Vec<Candidate>,
	pub request_key: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Candidate {
	pub candidate_id: String,
	pub text: String,
	pub comment: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SelectResult {
	pub session_id: String,
	pub selected_candidate_id: String,
	pub committed_text: String,
	pub consumed_text_length: usize,
	pub remaining_composition: String,
	pub learned: bool,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ResetResult {
	pub session_id: String,
	pub cleared: bool,
	pub reason: Option<String>,
}
