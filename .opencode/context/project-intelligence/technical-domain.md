<!-- Context: project-intelligence/technical-domain | Priority: critical | Version: 1.0 | Updated: 2026-03-31 -->

# Technical Domain

**Purpose**: Tech stack, architecture, and development patterns for docker-mhserveremu.
**Last Updated**: 2026-03-31

## Quick Reference
**Update Triggers**: Base image pin changes | New env vars | New build args | Pattern changes
**Audience**: Developers, AI agents

## Primary Stack
| Layer | Technology | Notes |
|-------|-----------|-------|
| Packaging | Docker (multi-stage) | Ubuntu + Alpine variants kept in sync |
| Runtime | .NET 10 (`net10.0`) | Clones and builds upstream MHServerEmu during Docker image build; this repo defines the images/packaging |
| Config | Bash + POSIX awk | `mhserveremu-config` layers upstream `Config.ini`, image defaults, override file, `MHSE__` env |
| Automation | GNU Make | Version/variant matrix via `define`/`foreach` |
| Base images | Pinned tags | Renovate manages updates — never use `latest` |

Supported versions are listed in `ALL_VERSIONS` in the `Makefile` (`1.0.3`, `nightly`).
`nightly` tracks upstream `dev`; all others track a branch matching the directory name.

## Code Patterns

### Configuration (no per-setting code)
```bash
# Every upstream setting is available as MHSE__<Section>__<Key>; nothing to add.
MHSE__Frontend__Port=4306

# Change an image default: edit config/image-defaults.ini (+ README table).
# The ALIASES table in mhserveremu-config is frozen; never add rows.
# Behavior changes to mhserveremu-config need a test in test/unit/run.sh.
```

### Shell function style
```bash
#!/usr/bin/env bash
set -Eeuo pipefail   # build scripts; entrypoint uses -Eeo

die() { log "[error] $*" >&2; exit 1; }

resolve_env_var() {
    local primary_var="$1"
    local legacy_var="$2"
    local default_value="$3"
    local resolved_value="${!primary_var:-}"
    # ... logic ...
    printf -v "$primary_var" "%s" "$resolved_value"
    # shellcheck disable=SC2163  # Intentional: exports variable named by $primary_var
    export "$primary_var"
}

trap cleanup EXIT
```

### Dockerfile pattern (multi-stage)
```dockerfile
ARG DOTNET_SDK_TAG=10.0.404-noble   # ARG before FROM when used in FROM
FROM mcr.microsoft.com/dotnet/sdk:${DOTNET_SDK_TAG} AS sqlinterop-build
# Stage names: sqlinterop-build, build-stage, final (unnamed)

RUN set -eux \
    && apt-get update \
    && apt-get install -y --no-install-recommends <pkgs> \
    && rm -rf /var/lib/apt/lists/*
# apk: always --no-cache (no separate rm needed)
```

### SHA256 verification (required for all downloaded artifacts)
```bash
curl --fail --location --proto '=https' --tlsv1.2 \
    --silent --show-error --output "$archive_path" "$url" \
    || die "Failed to download: $url"
verify_sha256 "$SQLITE_SOURCE_ARCHIVE_SHA256" "$archive_path"
```

## Naming Conventions
| Type | Convention | Example |
|------|-----------|---------|
| Server settings | `MHSE__<Section>__<Key>` from upstream `Config.ini` | `MHSE__Frontend__Port` |
| Image-level env vars | `MHSERVEREMU_UPPER_SNAKE_CASE` | `MHSERVEREMU_CONFIG_OVERRIDE_FILE` |
| Shell functions | `lower_snake_case` | `set_value`, `validate_work_dir` |
| Files | `kebab-case` | `docker-entrypoint.sh`, `build-sqlinterop.sh` |
| Make targets | `lower-kebab-case` | `build-1.0.3`, `test-prepare` |

## Code Standards
- All scripts pass ShellCheck without warnings; suppressions require `# shellcheck disable=SCxxxx  # reason`
- For new scripts (and when updating existing ones), prefer: entrypoints use `set -Eeo pipefail`; build scripts use `set -Eeuo pipefail`
- Use `printf` not `echo`; `local` for all function-scoped variables
- Prefer `[ ... ]` for simple POSIX-compatible tests; `[[ ... ]]` also used for Bash conditionals; required for regex (`=~`) or advanced pattern matching
- Errors to stderr: `printf '%s\n' "Error: ..." >&2`; fatal errors via `die()` helper
- Both `Dockerfile` and `Dockerfile.alpine` must be kept in sync
- `RUN` instructions use `set -eux` and chain with `&&`
- Hadolint ignores `DL3008`/`DL3018` (apt/apk pin) — see `.hadolint.yaml`; no other suppression without rationale
- Conventional Commits for commit messages (`feat`, `fix`, `refactor`, `chore`, `docs`, `test`, `ci`)

## Security Requirements
- SHA256 checksum every downloaded artifact before use
- Downloads use `--proto '=https' --tlsv1.2` (HTTPS only, TLS 1.2+)
- Validate `TARGETARCH` early with fast-fail (`amd64|arm64` only)
- Validate all config overrides before writing `Config.ini` (type inferred from upstream defaults: bool/number/string)
- awk must be POSIX (mawk on Ubuntu, busybox awk on Alpine); never pass arbitrary values via `awk -v`
- Fail fast with specific, actionable error messages — never silently swallow errors
- `strip` calls use `|| true` (best-effort, documented why)

## 📂 Codebase References
| File | Purpose |
|------|---------|
| `docker-entrypoint.sh` | Resolves override file; runs `mhserveremu-config` |
| `mhserveremu-config` | Config.ini generation, validation, frozen `ALIASES` table |
| `config/image-defaults.ini` | The image's changes to upstream defaults |
| `test/unit/run.sh` | Unit tests for `mhserveremu-config` |
| `Dockerfile` | Ubuntu multi-stage build (sqlinterop-build → build-stage → final) |
| `Dockerfile.alpine` | Alpine variant — kept in sync with `Dockerfile` |
| `scripts/build-sqlinterop.sh` | SHA256 verification, arch validation, cleanup trap patterns |
| `Makefile` | Version/variant matrix, `define`/`foreach` build targets |
| `.hadolint.yaml` | Hadolint ignore rationale |
| `test/mhserveremu-config.sh` | docker-library test framework integration |

## Related Files
- `AGENTS.md` — authoritative coding standards for this repo
- `CONTRIBUTING.md` — PR and contribution guidelines
- `CHANGELOG.md` — version history
