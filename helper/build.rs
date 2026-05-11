fn main() {
	println!("cargo:rerun-if-env-changed=BLINK_RIME_FRAMEWORK_DIR");

	let library = pkg_config::Config::new()
		.cargo_metadata(false)
		.probe("rime")
		.expect("failed to find librime via pkg-config");

	for include_path in library.include_paths {
		println!("cargo:include={}", include_path.display());
	}

	let squirrel_framework_dir = std::env::var("BLINK_RIME_FRAMEWORK_DIR")
		.ok()
		.unwrap_or_else(|| "/Library/Input Methods/Squirrel.app/Contents/Frameworks".to_string());
	let squirrel_librime = std::path::Path::new(&squirrel_framework_dir).join("librime.1.dylib");

	if squirrel_librime.exists() {
		println!("cargo:rustc-link-search=native={squirrel_framework_dir}");
		println!("cargo:rustc-link-lib=dylib=rime.1");
		println!("cargo:rustc-link-arg=-Wl,-rpath,{squirrel_framework_dir}");
		return;
	}

	for link_path in library.link_paths {
		println!("cargo:rustc-link-search=native={}", link_path.display());
	}
	for lib in library.libs {
		println!("cargo:rustc-link-lib={lib}");
	}
}
