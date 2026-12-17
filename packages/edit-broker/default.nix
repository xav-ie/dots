{
  lib,
  rustPlatform,
  src,
}:
rustPlatform.buildRustPackage {
  pname = "edit-broker";
  version = src.shortRev or src.rev or "unstable";

  inherit src;

  # The workspace root lock covers broker/ and the vendored upstream crates;
  # the latter are path deps and resolve out of src, the registry deps out of
  # this lock.
  buildAndTestSubdir = "broker";
  cargoLock = {
    lockFile = "${src}/Cargo.lock";
  };

  # The vendored crates use the unstable str::trim_prefix/trim_suffix methods
  # (their upstream builds on nightly); bootstrap stable rustc into accepting
  # them. The repo's .cargo/config.toml does the same for local builds.
  env.RUSTC_BOOTSTRAP = "1";

  meta = {
    description = "Private edit-prediction broker for cursortab";
    homepage = "https://github.com/xav-ie/edit-broker";
    maintainers = [ ];
    platforms = lib.platforms.linux ++ lib.platforms.darwin;
    mainProgram = "edit-broker";
  };
}
