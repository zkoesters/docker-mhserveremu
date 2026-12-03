# AGENTS.md

Guidance for AI coding agents working in this repository.

## Project overview

Docker image packaging for [MHServerEmu](https://github.com/Crypto137/MHServerEmu), a
Marvel Heroes private server emulator. The repo contains two consolidated, parameterized
Dockerfiles (Ubuntu and Alpine), an entrypoint that generates `Config.ini` via the
`mhserveremu-config` script, and Makefile-based build/test automation.

Primary languages: Bash, POSIX awk, Dockerfile, YAML, INI.

## Build commands

```bash
# Build all versions (default + alpine variants)
make build

# Build a specific version
make build VERSION=1.0.3

# Build only the alpine variant of a version
make build VERSION=1.0.3 VARIANT=alpine

# Build for another game client (default 1.52.0.1700)
make build VERSION=1.0.3 CLIENT=1.48.0.1712

# Build then test (full pipeline)
make all
```

Supported versions are listed in `ALL_VERSIONS` in the `Makefile`
(currently `1.0.3`, `nightly`). The `nightly` version tracks the `dev`
branch upstream; all others track a branch matching the directory name.

Game clients are defined only in `scripts/clients.sh`; never hard-code a client
list elsewhere. Game data lives in `game-data/<client>/` (gitignored) and must
match `game-data.sha256`.

Image tags follow the image's own semver, published from `vX.Y.Z` git tags
(see README "Versioning" and CONTRIBUTING "Releasing"). Breaking changes for
users, including removing deprecated settings, need a major version.

## Test commands

```bash
# Run tests for all versions
make test

# Run tests for a single version (fastest single-target test)
make test VERSION=1.0.3

# Run tests for a single version + variant
make test VERSION=1.0.3 VARIANT=alpine

# Unit tests for mhserveremu-config, scripts/ helpers and Makefile client
# handling (fast, no images or game data needed)
make unit-test

# Game data verification stage tests (builds the game-data stage only)
make game-data-test

# Same unit tests under mawk (Ubuntu) and busybox awk (Alpine)
make unit-test-containers
```

Tests use the [docker-library/official-images](https://github.com/docker-library/official-images)
framework, auto-cloned to `~/official-images` on first run. The test config lives in
`test/mhserveremu-config.sh`. Tests require the client's `Calligraphy.sip` and `mu_cdata.sip`
in `game-data/<client>/` (private game data files, not committed).

## Lint commands

ShellCheck and Hadolint run in CI (`test.yml`). To run locally:

```bash
# Lint shell scripts
shellcheck docker-entrypoint.sh mhserveremu-config start-server scripts/build-sqlinterop.sh test/unit/*.sh

# Lint Dockerfiles
hadolint Dockerfile
hadolint Dockerfile.alpine

# Check EditorConfig compliance
editorconfig-checker
```

Hadolint ignores `DL3008` (apt pin) and `DL3018` (apk pin) — see `.hadolint.yaml` for
rationale. Do not suppress other rules without a documented reason.

## Code style

### Formatting (enforced by `.editorconfig`)

- Indent: 4 spaces everywhere except `Makefile` (tabs), YAML/JSON (2 spaces).
- Line endings: LF.
- Charset: UTF-8.
- Trailing whitespace trimmed; final newline required.
- Markdown: trailing whitespace allowed (for line breaks).

### Shell scripts

- Shebang: `#!/usr/bin/env bash`.
- New scripts should open with `set -Eeo pipefail` (entrypoint) or `set -Eeuo pipefail`
  (build scripts). Prefer this pattern when updating existing scripts. Use `-E` so ERR
  traps fire in subshells and functions.
- All scripts must pass ShellCheck without warnings.
- Use `local` for all function-scoped variables.
- Use `printf` instead of `echo` for portable output.
- Prefer `[ ... ]` for simple POSIX-compatible tests; `[[ ... ]]` is also used in this
  repo for Bash conditionals and is required for regex (`=~`) or advanced pattern matching.
- Error messages go to stderr: `printf '%s\n' "Error: ..." >&2`.
- Fatal errors via a `die()` helper that writes to stderr and exits 1.
- Use `trap cleanup EXIT` for resource cleanup; never rely on the happy path.

### Data-driven patterns

Prefer pipe-delimited heredoc tables over long if/case chains (see the `ALIASES`
table in `mhserveremu-config`).

### Dockerfiles

- Use multi-stage builds. Stage names: `game-data`, `sqlinterop-build`, `build-stage`, final (unnamed).
- `RUN` instructions use `set -eux` and chain commands with `&&`.
- `apt-get install` always includes `--no-install-recommends`; follow with
  `rm -rf /var/lib/apt/lists/*` in the same layer.
- `apk add` always includes `--no-cache`.
- Validate `TARGETARCH` early; fail fast with a descriptive message for unsupported values.
- Pin base image tags (e.g. `10.0.404-noble`) — do not use `latest` or
  unversioned tags. Renovate manages these updates.
- `ARG` before `FROM` when the arg is used in the `FROM` line.

### awk

- awk code must be POSIX: it runs on mawk (Ubuntu image) and busybox awk (Alpine
  image). No `gensub`, `IGNORECASE`, or other gawk extensions.
- Never pass arbitrary values with `awk -v` (it interprets backslash escapes); use a
  file or `ENVIRON`.

### Naming conventions

- Server settings: `MHSE__<Section>__<Key>`, derived from upstream's `Config.ini`, never
  hand-named. Image-level variables: `MHSERVEREMU_UPPER_SNAKE_CASE`.
- Shell functions: `lower_snake_case`.
- Make targets: `lower-kebab-case` (e.g. `build-1.0.3`, `test-prepare`).

### Comments

- Comment the *why*, not the *what*. Reserve inline comments for non-obvious logic,
  I/O choices, and intentional ShellCheck suppressions.
- ShellCheck suppressions require a `# shellcheck disable=SCxxxx  # reason` comment on
  the same or preceding line.
- Section headers in long scripts use `# ── Description ───` style (em-dash rulers).

### Error handling

- Validate inputs early; fail with a specific, actionable message.
- Never silently swallow errors. If a non-fatal failure is acceptable, document why
  (e.g. `strip "$dll_path" >/dev/null 2>&1 || true` — strip is best-effort).
- SHA256 checksums must be verified for any downloaded artifact before use.

## Configuration

`Config.ini` is generated at startup by `mhserveremu-config` from upstream's shipped
`Config.ini` (kept in the image as `Config.upstream.ini`), `config/image-defaults.ini`,
the user override file, and environment variables. See README.md for precedence.

- New upstream settings need no changes here: they're available as
  `MHSE__<Section>__<Key>` automatically.
- To change an image default, edit `config/image-defaults.ini` and the image-defaults
  table in `README.md`.
- The `ALIASES` table in `mhserveremu-config` is frozen for backward compatibility.
  Never add rows to it.
- Behavior changes to `mhserveremu-config` need a test in `test/unit/run.sh`.

## Commit message style

Uses [Conventional Commits](https://www.conventionalcommits.org/):

```
type(scope): short description
```

Common types: `feat`, `fix`, `refactor`, `chore`, `docs`, `test`, `ci`.
Keep the subject line under 72 characters, imperative mood, no trailing period.

## Pull request guidelines

- One logical change per PR.
- Run `make test VERSION=<affected-version>` before submitting.
- Update `README.md` and `CHANGELOG.md` for user-facing behavior changes.
- Both Dockerfiles (`Dockerfile` and `Dockerfile.alpine`) must be kept in sync for any
  change that affects the build pipeline (base image pins, build args, `RUN` layers).
