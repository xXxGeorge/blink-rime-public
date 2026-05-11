mod protocol;
mod rime;

use std::env;
use std::fs;
use std::io;
use std::path::PathBuf;
use std::sync::mpsc;
use std::thread;

use anyhow::Context as _;
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::net::{UnixListener, UnixStream};
use tokio::sync::oneshot;
use tracing::{error, info};

use crate::protocol::{ErrorResponse, PingResult, Request, Response, RpcError};
use crate::rime::{Engine, EngineOptions};

const DEFAULT_SOCKET_PATH: &str = "/tmp/blink-rime-helper.sock";
const PROTOCOL_VERSION: u32 = 1;

#[tokio::main]
async fn main() -> anyhow::Result<()> {
	tracing_subscriber::fmt()
		.with_env_filter(tracing_subscriber::EnvFilter::from_default_env())
		.with_target(false)
		.compact()
		.init();

	let socket_path = bind_socket_path()?;
	let shared_data_dir = default_shared_data_dir();
	let user_data_dir = default_user_data_dir();
	prepare_user_data_dir(user_data_dir.as_ref())?;
	let schema_id = env::var("BLINK_RIME_SCHEMA").ok();
	let engine = EngineHandle::start(
		EngineOptions {
			shared_data_dir: shared_data_dir.clone(),
			user_data_dir: user_data_dir.clone(),
			schema_id: schema_id.clone(),
			log_dir: None,
			min_log_level: 1,
		},
		HelperRuntimeConfig {
			socket_path: Some(socket_path.display().to_string()),
			shared_data_dir: shared_data_dir.map(path_to_string),
			user_data_dir: user_data_dir.map(path_to_string),
			schema_id,
			pid: Some(std::process::id()),
			executable_path: current_executable_path(),
			binary_mtime_ms: current_executable_mtime_ms(),
		},
	)?;
	let listener = UnixListener::bind(&socket_path)
		.with_context(|| format!("failed to bind socket at {}", socket_path.display()))?;
	info!(socket = %socket_path.display(), "helper listening");

	loop {
		let (stream, _) = listener.accept().await?;
		let engine = engine.clone();
		tokio::spawn(async move {
			if let Err(error) = handle_client(stream, engine).await {
				error!(?error, "client handling failed");
			}
		});
	}
}

async fn handle_client(stream: UnixStream, engine: EngineHandle) -> anyhow::Result<()> {
	let (reader, mut writer) = stream.into_split();
	let mut lines = BufReader::new(reader).lines();

	while let Some(line) = lines.next_line().await? {
		if line.trim().is_empty() {
			continue;
		}

		let request = match serde_json::from_str::<Request>(&line) {
			Ok(request) => request,
			Err(error) => {
				let response = ErrorResponse {
					id: 0,
					error: RpcError {
						code: "invalid_request",
						message: error.to_string(),
					},
				};
				write_json_line(&mut writer, &response).await?;
				continue;
			}
		};

		let id = request.id();
		let result = engine.dispatch(request).await;

		match result {
			Ok(response) => {
				write_json_line(&mut writer, &response).await?;
			}
			Err(error) => {
				let response = ErrorResponse {
					id,
					error: RpcError {
						code: map_error_code(&error),
						message: error.to_string(),
					},
				};
				write_json_line(&mut writer, &response).await?;
			}
		}
	}

	Ok(())
}

#[derive(Clone)]
struct EngineHandle {
	sender: mpsc::Sender<EngineCommand>,
}

#[derive(Debug, Clone)]
struct HelperRuntimeConfig {
	socket_path: Option<String>,
	shared_data_dir: Option<String>,
	user_data_dir: Option<String>,
	schema_id: Option<String>,
	pid: Option<u32>,
	executable_path: Option<String>,
	binary_mtime_ms: Option<u128>,
}

struct EngineCommand {
	request: Request,
	reply: oneshot::Sender<anyhow::Result<serde_json::Value>>,
}

impl EngineHandle {
	fn start(options: EngineOptions, runtime: HelperRuntimeConfig) -> anyhow::Result<Self> {
		let (sender, receiver) = mpsc::channel::<EngineCommand>();
		let (ready_tx, ready_rx) = mpsc::sync_channel(1);

		thread::Builder::new()
			.name("rime-engine".to_string())
			.spawn(move || {
				let init_result = (|| -> anyhow::Result<Engine> {
					let mut engine = Engine::new(options)?;
					let status = engine.initialize(&runtime)?;
					info!(state = ?status.state, "rime helper initialized");
					Ok(engine)
				})();

				match init_result {
					Ok(mut engine) => {
						let _ = ready_tx.send(Ok(()));
						while let Ok(command) = receiver.recv() {
							let result = dispatch_request(&mut engine, command.request);
							let _ = command.reply.send(result);
						}
					}
					Err(error) => {
						let message = error.to_string();
						let _ = ready_tx.send(Err(error));
						while let Ok(command) = receiver.recv() {
							let _ = command.reply.send(Err(anyhow::anyhow!(message.clone())));
						}
					}
				}
			})
			.context("failed to spawn engine thread")?;

		ready_rx
			.recv()
			.context("engine thread ended before initialization completed")??;

		Ok(Self {
			sender,
		})
	}

	async fn dispatch(&self, request: Request) -> anyhow::Result<serde_json::Value> {
		let (reply_tx, reply_rx) = oneshot::channel();
		self.sender
			.send(EngineCommand {
				request,
				reply: reply_tx,
			})
			.context("engine thread is unavailable")?;
		reply_rx.await.context("engine thread dropped response")?
	}
}

fn dispatch_request(engine: &mut Engine, request: Request) -> anyhow::Result<serde_json::Value> {
	match request {
		Request::Ping { id } => Ok(serde_json::to_value(Response {
			id,
			result: PingResult {
				protocol_version: PROTOCOL_VERSION,
				helper_version: env!("CARGO_PKG_VERSION").to_string(),
			},
		})?),
		Request::GetStatus { id } => Ok(serde_json::to_value(Response {
			id,
			result: engine.status()?,
		})?),
		Request::Query { id, params } => Ok(serde_json::to_value(Response {
			id,
			result: engine.query(&params.session_id, &params.input)?,
		})?),
		Request::Page { id, params } => Ok(serde_json::to_value(Response {
			id,
			result: engine.page(&params.session_id, params.direction)?,
		})?),
		Request::Select { id, params } => Ok(serde_json::to_value(Response {
			id,
			result: engine.select(&params.session_id, &params.candidate_id)?,
		})?),
		Request::Reset { id, params } => Ok(serde_json::to_value(Response {
			id,
			result: engine.reset(&params.session_id, params.reason)?,
		})?),
	}
}

async fn write_json_line<T: serde::Serialize>(
	writer: &mut tokio::net::unix::OwnedWriteHalf,
	value: &T,
) -> anyhow::Result<()> {
	let mut data = serde_json::to_vec(value)?;
	data.push(b'\n');
	writer.write_all(&data).await?;
	writer.flush().await?;
	Ok(())
}

fn resolve_socket_path() -> PathBuf {
	if let Some(explicit) = env::var_os("BLINK_RIME_SOCKET_PATH") {
		return PathBuf::from(explicit);
	}
	match env::var_os("TMPDIR") {
		Some(tmpdir) => PathBuf::from(tmpdir).join("blink-rime-helper.sock"),
		None => PathBuf::from(DEFAULT_SOCKET_PATH),
	}
}

fn bind_socket_path() -> anyhow::Result<PathBuf> {
	let preferred = resolve_socket_path();
	if let Ok(path) = prepare_socket_path(&preferred) {
		return Ok(path);
	}

	let fallback = PathBuf::from(DEFAULT_SOCKET_PATH);
	prepare_socket_path(&fallback)
}

fn prepare_socket_path(path: &PathBuf) -> anyhow::Result<PathBuf> {
	if path.exists() {
		let _ = std::fs::remove_file(path);
	}
	let parent = path.parent().context("socket path has no parent")?;
	std::fs::create_dir_all(parent)?;
	Ok(path.clone())
}

fn default_user_data_dir() -> Option<PathBuf> {
	if let Some(explicit) = env::var_os("BLINK_RIME_USER_DATA_DIR") {
		return Some(PathBuf::from(explicit));
	}
	env::var_os("HOME").map(|home| {
		PathBuf::from(home).join("Library/Application Support/blink-rime-helper/rime-user")
	})
}

fn default_shared_data_dir() -> Option<PathBuf> {
	if let Some(explicit) = env::var_os("BLINK_RIME_SHARED_DATA_DIR") {
		return Some(PathBuf::from(explicit));
	}

	let candidates = [
		"/Library/Input Methods/Squirrel.app/Contents/SharedSupport",
		"/Applications/Squirrel.app/Contents/SharedSupport",
		"/opt/homebrew/share/rime-data",
		"/usr/local/share/rime-data",
	];

	candidates
		.iter()
		.map(PathBuf::from)
		.find(|path| path.join("default.yaml").exists())
}

fn path_to_string(path: PathBuf) -> String {
	path.display().to_string()
}

fn current_executable_path() -> Option<String> {
	env::current_exe().ok().map(|path| path.display().to_string())
}

fn current_executable_mtime_ms() -> Option<u128> {
	let executable = env::current_exe().ok()?;
	let metadata = fs::metadata(executable).ok()?;
	let modified = metadata.modified().ok()?;
	let duration = modified.duration_since(std::time::UNIX_EPOCH).ok()?;
	Some(duration.as_millis())
}

fn prepare_user_data_dir(user_data_dir: Option<&PathBuf>) -> anyhow::Result<()> {
	let Some(target_dir) = user_data_dir else {
		return Ok(());
	};
	fs::create_dir_all(target_dir)?;

	let Some(home) = env::var_os("HOME") else {
		return Ok(());
	};
	let system_dir = PathBuf::from(home).join("Library/Rime");
	if !system_dir.exists() || system_dir == *target_dir {
		return Ok(());
	}

	sync_rime_config_tree(&system_dir, target_dir)?;
	Ok(())
}

fn sync_rime_config_tree(source_dir: &PathBuf, target_dir: &PathBuf) -> anyhow::Result<()> {
	copy_selected_rime_entries(source_dir, target_dir, source_dir)?;
	let build_dir = source_dir.join("build");
	if build_dir.exists() {
		copy_selected_rime_entries(&build_dir, &target_dir.join("build"), source_dir)?;
	}
	Ok(())
}

fn copy_selected_rime_entries(
	source_dir: &PathBuf,
	target_dir: &PathBuf,
	root_source_dir: &PathBuf,
) -> anyhow::Result<()> {
	fs::create_dir_all(target_dir)?;
	for entry in fs::read_dir(source_dir)? {
		let entry = entry?;
		let file_type = entry.file_type()?;
		let path = entry.path();
		let relative = path.strip_prefix(root_source_dir).unwrap_or(path.as_path());
		if should_skip_rime_path(relative, file_type.is_dir()) {
			continue;
		}

		let target_path = target_dir.join(entry.file_name());
		if file_type.is_dir() {
			copy_selected_rime_entries(&path, &target_path, root_source_dir)?;
			continue;
		}
		if !file_type.is_file() || !should_copy_rime_file(relative) {
			continue;
		}
		copy_if_newer(&path, &target_path)?;
	}
	Ok(())
}

fn should_skip_rime_path(relative: &std::path::Path, is_dir: bool) -> bool {
	let Some(name) = relative.file_name().and_then(|value| value.to_str()) else {
		return false;
	};
	if is_dir {
		return name == ".git" || name.ends_with(".userdb") || name == "log";
	}
	matches!(name, ".DS_Store" | "LOCK" | "LOG" | "LOG.old")
		|| name.starts_with("MANIFEST-")
		|| name.ends_with(".ldb")
		|| name.ends_with(".log")
}

fn should_copy_rime_file(relative: &std::path::Path) -> bool {
	let Some(name) = relative.file_name().and_then(|value| value.to_str()) else {
		return false;
	};
	!(name == ".DS_Store"
		|| name == "LOCK"
		|| name == "LOG"
		|| name == "LOG.old"
		|| name.starts_with("MANIFEST-")
		|| name.ends_with(".ldb")
		|| name.ends_with(".log"))
}

fn copy_if_newer(source: &PathBuf, target: &PathBuf) -> anyhow::Result<()> {
	let source_metadata = fs::metadata(source)?;
	let should_copy = match fs::metadata(target) {
		Ok(target_metadata) => {
			let source_modified = source_metadata.modified().unwrap_or(std::time::UNIX_EPOCH);
			let target_modified = target_metadata.modified().unwrap_or(std::time::UNIX_EPOCH);
			source_modified > target_modified || source_metadata.len() != target_metadata.len()
		}
		Err(error) if error.kind() == io::ErrorKind::NotFound => true,
		Err(error) => return Err(error.into()),
	};
	if should_copy {
		if let Some(parent) = target.parent() {
			fs::create_dir_all(parent)?;
		}
		fs::copy(source, target)?;
	}
	Ok(())
}

fn map_error_code(error: &anyhow::Error) -> &'static str {
	let message = error.to_string();
	if message.contains("not_ready") {
		"not_ready"
	} else if message.contains("stale_candidate") {
		"stale_candidate"
	} else if message.contains("no_active_query") {
		"no_active_query"
	} else {
		"internal_error"
	}
}
