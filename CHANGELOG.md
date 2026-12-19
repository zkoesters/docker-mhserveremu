# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [2.0.0] - 2026-12-18

### Added

- Image versions independent of MHServerEmu: releases publish `X.Y.Z`, `X.Y`
  and `X` tags (and `-alpine`), starting with `2.0.0` so they never collide
  with the older upstream-version tags. See README,
  "Versioning".
- Images for the 1.48.0.1712 (`-v48`), 1.53.0.203 (`-v53`) and PS4 1.4.0.26
  (`-ps4`) game clients, built on a best-effort basis with each release.
- `io.mhserveremu.client` image label naming the game client.
- MHServerEmu 1.0.3 Docker image (Ubuntu and Alpine).
- `LoadLocaleFiles` config option (`[GameData]`), controllable via
  `GAMEDATA_LOAD_LOCALE_FILES`.
- Every upstream setting can now be set with `MHSE__<Section>__<Key>`
  environment variables (for example `MHSE__Frontend__PublicAddress`). Section
  and key names come from upstream's `Config.ini` and are not case-sensitive.
  Settings upstream adds later work without image changes.
- User override file read from `/data/ConfigOverride.ini`, or from the path in
  `MHSERVEREMU_CONFIG_OVERRIDE_FILE`.
- Startup validation for every setting: unknown `MHSE__` names, values that
  don't match the type of upstream's default, and override file lines that
  aren't a `[Section]` header or `Key=Value` stop the container with an error.
- `Config.ini` is generated without writing to `/tmp`, so the image works with
  a read-only root filesystem as long as `/run/mhserveremu` and `/data` are
  writable.
- Unit tests for `Config.ini` generation (`make unit-test`,
  `make unit-test-containers`), run in CI under mawk and busybox awk.

### Changed

- The `1.0.3` and `1.0.3-alpine` tags are frozen; image `2.0.0` is the same
  build. Use `2` and `2-alpine` instead. Pushes to `main` no longer update any
  stable tag.
- Images now build and run on .NET 10, as required by upstream 1.0.3.
- Default image base changed from Debian `bookworm` to Ubuntu 24.04 (`noble`),
  since Microsoft does not publish Debian-based .NET 10 images. Alpine images
  moved to Alpine 3.24.
- Upstream 1.0.3 pulls System.Data.SQLite from NuGet, whose managed assembly
  requires the NuGet native binaries (hashed entry points, `linux-x64` only).
  Both `System.Data.SQLite.dll` and `SQLite.Interop.dll` are now built from
  System.Data.SQLite 1.0.119.0 source and swapped in as a matched pair, keeping
  `linux/arm64` images working.
- Build output is resolved from the built `MHServerEmu.dll` instead of a
  hard-coded `bin/x64/Release/net8.0` path.
- `nightly` config template synced with upstream `dev` (removed
  `SendTimeoutMS`, added `LoadLocaleFiles`).
- Example Compose, Kubernetes, and Helm manifests now use `1.0.3` and the
  `MHSE__` variable names.
- **Breaking:** `Config.ini` is now generated from upstream's own `Config.ini`
  plus `config/image-defaults.ini`, instead of version-specific templates.
- **Breaking:** `[Frontend] BindIP` now defaults to upstream's `0.0.0.0`
  instead of `127.0.0.1`. Setting `FRONTEND_BIND_IP=0.0.0.0` is no longer needed.
- **Breaking:** environment variables now take precedence over the override
  file, which is merged into `Config.ini`.

### Deprecated

- All previous configuration variable names (`FRONTEND_PORT`,
  `WEBFRONTEND_ADDRESS`, `AUTH_ADDRESS`, `CUSTOMGAMEOPTIONS_*`, …). They still
  work but log a warning naming the `MHSE__` replacement.
- A non-empty `ConfigOverride.ini` in the runtime config directory. It is left
  untouched and logs a warning; the server still applies it last, so it beats
  environment variables until it is moved to `/data/ConfigOverride.ini`.

### Removed

- Support for MHServerEmu 1.0.0 and 1.0.1 (Docker images, CI matrix, config
  templates).
- 1.0.1 fork and `integration-master` images, along with PostgreSQL
  persistence support (entrypoint options, Compose overlay, tests, and docs).
- `MHSERVEREMU_BRANCH` build arg and the `config-test` Dockerfile stage.
- `MHSERVEREMU_VERSION` build arg and the per-version `Config.ini.template`
  files. Supported versions are now listed in the `Makefile`.
- Re-export of legacy variable names (such as `MAX_BACKUP_NUMBER`) into the
  container environment.
- The warning for URL values that don't start with `http://` or `https://`.

### Fixed

- Nightly images were rebuilt from a stale build cache and never picked up new
  upstream `dev` commits. The nightly workflow now resolves `dev` to its current
  commit and builds that commit, so the cache only hits when `dev` is unchanged.

## [1.0.1] - 2026-04-13

### Added

- MHServerEmu 1.0.1 Docker image (Debian and Alpine).
- `EnableLiveTuningEvents` and `AutoRefreshLiveTuning` config options (`[GameData]`),
  controllable via `GAMEDATA_ENABLE_LIVE_TUNING_EVENTS` and `GAMEDATA_AUTO_REFRESH_LIVE_TUNING`.
- `HEALTHCHECK` instruction in all Dockerfiles (Debian and Alpine).
- Kubernetes `readinessProbe` and `livenessProbe` for the mhserveremu container.
- Kubernetes `securityContext` (pod-level and container-level) for both mhserveremu and
  nginx containers.
- Consolidated parameterized `Dockerfile` and `Dockerfile.alpine` at repo root,
  and switched CI/Makefile to use them as the primary build path.
- Reusable GitHub Actions workflow (`.github/workflows/docker-build-push.yml`).
- Input validation for environment variables (port ranges, booleans, numbers).
- `.editorconfig` for consistent formatting across editors.
- `CONTRIBUTING.md` with build, test, and contribution instructions.
- SQLite database connectivity smoke test (previously commented out).
- In-pipeline SQLInterop source build (`scripts/build-sqlinterop.sh`) with pinned
  source version and SHA256 verification.
- Build-stage architecture verification for SQLInterop artifacts (`amd64`/`arm64`).
- Buildx GitHub Actions cache integration (`cache-from`/`cache-to`) for Docker builds.

### Changed

- `MaxLoginQueueClients` default updated to `8192` (upstream changed from `10000`).
- `docker-entrypoint.sh` rewritten as table-driven: a single `ENV_VARS` table defines
  all environment variables (primary name, legacy alias, default). Adding a new variable
  is now a one-line change.
- Template substitution uses `awk gsub()` instead of `sed` for safer escaping.
- CI workflow trigger paths expanded to include `docker-entrypoint.sh`, `start-server`,
  `Config.ini.template`, and `Makefile`.
- CI callers (`docker-image.yml`, `docker-image-nightly.yml`) simplified to thin
  wrappers around the reusable workflow.
- Disabled directory listing in nginx (`autoindex off`) and Apache (removed `Indexes`
  from `Options`).
- Standardized shebang to `#!/usr/bin/env bash` in all scripts.
- Replaced third-party prebuilt SQLInterop binary downloads with source-built
  artifacts in both `Dockerfile` and `Dockerfile.alpine`.

### Fixed

- Makefile `test-version` define used `$(version)` instead of `$1`, causing all test
  targets to test the last version in the list.
- `CertificateRequestPolicy` referenced `my-cluster-issuer` instead of
  `mhserveremu-selfsigned-cluster-issuer`.
- Stale `0.8.0` image tags in `docker-compose.yaml` and `values.yaml` updated to
  `1.0.1`.
- Legacy `AUTH_ADDRESS` env var in deployment examples replaced with
  `WEBFRONTEND_ADDRESS`.
- SQLInterop build now fails fast with explicit errors for invalid source version,
  checksum mismatch, and architecture mismatch.

### Removed

- Support for MHServerEmu 0.8.1 (Docker image, CI matrix, config template).
- `vim` from all production images (reduces attack surface and image size).
- `apt-cache showpkg` debugging line from Debian Dockerfiles.

## [1.0.0] - 2025-03-22

### Added

- MHServerEmu 1.0.0 Docker image (Debian and Alpine).
- `[Leaderboards]` configuration section in `Config.ini.template`.
- `EnableTownPlayerLimit`, `EnableCreditChestConversion`,
  `CreditChestConversionMultiplier`, `DisableMissionXPBonuses`,
  `EnableUltimatePrestige` config options.
- SBOM and provenance attestation in CI builds.
- Section-prefixed environment variable names (e.g. `MTXSTORE_HOME_PAGE_URL`).
- Legacy-to-preferred variable name mapping with backward compatibility.

### Changed

- Default `MTXSTORE_GAZILLIONITE_BALANCE_FOR_NEW_ACCOUNTS` from `5000` to `10000`.
- Startup now fails fast on unresolved template placeholders in `Config.ini`.

## [0.8.1] - 2025-01-15

### Added

- MHServerEmu 0.8.1 Docker image (Debian and Alpine).
- Chat tips configuration (`EnableChatTips`, `ChatTipFileName`,
  `ChatTipIntervalMinutes`, `ChatTipShuffle`).
- Autosave interval configuration (`AutosaveIntervalMinutes`).

### Changed

- Updated .NET SDK and runtime to 8.0 series.

## [0.8.0] - 2024-11-01

### Added

- MHServerEmu 0.8.0 Docker image (Debian and Alpine).
- In-game store (MTXStore) configuration via environment variables.

### Removed

- MHServerEmu 0.6.0 images.

## [0.7.0] - 2024-09-01

### Added

- Docker Compose examples (Caddy, Nginx, Apache, Traefik reverse proxies).
- Kubernetes deployment examples (Traefik, Nginx, Contour ingress controllers).
- Helm chart values.
- Automated CI/CD with GitHub Actions.
- Self-signed TLS certificate generation script.

## [0.6.0] - 2024-07-01

### Added

- Initial Docker image for MHServerEmu (Debian).
- Alpine variant.
- Basic `docker-entrypoint.sh` with environment variable substitution.
- Nightly build tracking upstream `master` branch.

[Unreleased]: https://github.com/zkoesters/docker-mhserveremu/compare/v2.0.0...HEAD
[2.0.0]: https://github.com/zkoesters/docker-mhserveremu/releases/tag/v2.0.0
