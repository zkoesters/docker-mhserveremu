# Contributing to docker-mhserveremu

Thank you for your interest in contributing! This document covers the essentials
for building, testing, and submitting changes.

## Prerequisites

- Docker (with Buildx)
- GNU Make
- Git
- Game data for each client you build, in `game-data/<client>/`
  (`Calligraphy.sip` and `mu_cdata.sip`, from that client's `Data/Game`
  directory). They're not in the repository; maintainers can fetch them with
  `rclone copy r2:private-dependencies/mhserveremu/game-data game-data`.
  Builds check them against `game-data.sha256`, so files from the wrong client
  fail the build.

## Building

```bash
# Build all versions (default + alpine variants)
make build

# Build a specific version
make build VERSION=1.0.3

# Build only the alpine variant
make build VERSION=1.0.3 VARIANT=alpine

# Build for another game client (default: 1.52.0.1700)
make build VERSION=1.0.3 CLIENT=1.48.0.1712
```

The build uses two consolidated Dockerfiles at the repo root (`Dockerfile` for
Ubuntu, `Dockerfile.alpine` for Alpine). Build args `MHSERVEREMU_REF` and
`MHSERVEREMU_CLIENT` are set automatically by the Makefile.

Game clients are defined only in `scripts/clients.sh` (client, upstream build
configuration, tag suffix, support level). The Dockerfiles, Makefile and CI
matrices all read it. To add a client, add a row there, add its game data
hashes to `game-data.sha256`, and upload its files to
`r2:private-dependencies/mhserveremu/game-data/<client>/`.

### SQLInterop build pipeline

`SQLite.Interop.dll` is built from pinned source during Docker builds via
`scripts/build-sqlinterop.sh` and the `sqlinterop-build` stage in each Dockerfile.

Security and reproducibility controls:

- Source archive version is pinned (`SQLITE_INTEROP_VERSION`).
- Archive integrity is pinned (`SQLITE_SOURCE_ARCHIVE_SHA256`).
- Build fails fast on checksum mismatch, missing archive, or architecture mismatch.

#### Bumping SQLInterop version

When upgrading `SQLite.Interop` source inputs:

1. Update `SQLITE_INTEROP_VERSION` in both `Dockerfile` and `Dockerfile.alpine`.
2. Update `SQLITE_SOURCE_ARCHIVE_SHA256` in both Dockerfiles.
3. Build both variants:

```bash
make build VERSION=1.0.3 VARIANT=default
make build VERSION=1.0.3 VARIANT=alpine
```

4. Run tests for both variants:

```bash
make test VERSION=1.0.3 VARIANT=default
make test VERSION=1.0.3 VARIANT=alpine
```

5. If CI cache is enabled, validate first-run populate and subsequent cache hits.
6. Update `README.md` and `CHANGELOG.md` if behavior/process changed.

#### Common SQLInterop failures

- `SHA256 mismatch for ...`
  - Check that the checksum matches the selected source archive version.
- `Failed to download source archive ...`
  - Check upstream version availability and network reachability.
- `Unexpected SQLite.Interop.dll architecture ...`
  - Ensure build platform/`TARGETARCH` is set correctly (`amd64` or `arm64`).

## Testing

```bash
# Run tests for all versions
make test

# Run tests for a specific version
make test VERSION=1.0.3
```

Tests use the [docker-library/official-images](https://github.com/docker-library/official-images)
test framework, which is automatically cloned to `~/official-images` on first run.

The test script (`test/tests/mhserveremu-basics/run.sh`) validates:

1. The container starts and the web frontend responds with HTTP 200 on `/ServerStatus`.
2. The generated `Config.ini` contains the expected upstream, image and env values.
3. The SQLite database (`/data/Account.db`) is created and queryable.

`mhserveremu-config`, which generates `Config.ini`, has its own unit tests that
need no images or game data:

```bash
make unit-test             # local awk
make unit-test-containers  # mawk (Ubuntu) and busybox awk (Alpine)
```

## Configuration changes

Every upstream setting is configurable as `MHSE__<Section>__<Key>` with no
changes to this repo, including settings that upstream adds later.

- To change a default the image applies, edit `config/image-defaults.ini` and
  the image-defaults table in `README.md`.
- The deprecated-name `ALIASES` table in `mhserveremu-config` is frozen. Don't
  add rows to it.
- Changes to `mhserveremu-config` need a test in `test/unit/run.sh`.

## Releasing

Images are published only from git tags. To release:

1. Pick the version (see README, "Versioning"): major for changes users may
   have to act on, minor for features or a new upstream release, patch for
   fixes. The Release workflow refuses versions below `v2.0.0`, which would
   overwrite the old upstream-version tags.
2. Optional: run the **Release** workflow from the Actions tab ("Run
   workflow"). It builds and tests every client without pushing.
3. In `CHANGELOG.md`, rename `[Unreleased]` to `[X.Y.Z] - YYYY-MM-DD`, add a
   new empty `[Unreleased]` section, and update the links at the bottom of
   the file: add
   `[X.Y.Z]: https://github.com/zkoesters/docker-mhserveremu/compare/vA.B.C...vX.Y.Z`
   (vA.B.C is the previous release) and point `[Unreleased]` at
   `compare/vX.Y.Z...HEAD`. Merge that change to `main`.
4. Tag and push:

   ```bash
   git tag vX.Y.Z
   git push origin vX.Y.Z
   ```

The Release workflow then tests every image and publishes `X.Y.Z`, `X.Y` and
`X` for every client. If a primary (1.52.0.1700) image fails its tests, nothing
is published. Best-effort clients that fail don't fail the run and keep their
previous tags; check their jobs.

A backport (for example `v2.0.5` after `v2.1.0` exists) publishes `2.0.5` and
moves `2.0`, but leaves `2` on `2.1.x`: `X` and `X.Y` only move to the newest
release in their line.

## Upstream releases

Renovate watches [MHServerEmu releases](https://github.com/Crypto137/MHServerEmu/releases)
and opens a `feat: update MHServerEmu to vX.Y.Z` PR (labelled `upstream-release`)
that moves every pinned version to the new release: Dockerfiles, the Release
workflow's `REF`, the PR test matrix, `Makefile`, `README.md` and contributor
docs. Deploy examples use the image version (`2`), not the upstream one. The
patterns live in the "Track upstream MHServerEmu releases" custom manager in
`renovate.json`. If you pin the version somewhere new, add a pattern there.

Renovate only changes version strings. Before merging the PR:

1. Add a `CHANGELOG.md` entry.
2. Read the upstream release notes and update the Dockerfiles or
   `config/image-defaults.ini` if the release needs it.
3. Add a README migration section if users have to do anything to upgrade.
4. The next release is a minor version if users don't have to do anything,
   otherwise a major version.

## Project structure

```
.
├── Dockerfile              # Consolidated Ubuntu Dockerfile (parameterized)
├── Dockerfile.alpine       # Consolidated Alpine Dockerfile (parameterized)
├── docker-entrypoint.sh    # Entrypoint: resolves the override file, runs mhserveremu-config
├── mhserveremu-config      # Generates Config.ini from upstream defaults, INI layers and env
├── start-server            # Simple exec wrapper for MHServerEmu
├── Makefile                # Build and test automation (ALL_VERSIONS lists supported versions)
├── game-data.sha256        # Checksums of each client's game data
├── scripts/                # Build helpers; clients.sh defines the game clients
├── config/                 # image-defaults.ini: the image's changes to upstream defaults
├── deploy/                 # Docker Compose and Kubernetes deployment examples
├── test/                   # Test configuration and scripts
└── .github/workflows/      # CI/CD pipelines
```

## Pull request guidelines

- One logical change per PR.
- Run `make test` locally before submitting (at minimum for the versions your
  change affects).
- Update documentation (`README.md`, `CHANGELOG.md`) if user-facing behavior
  changes.
- Follow the existing code style; see `.editorconfig` for formatting rules.
- Shell scripts must pass [ShellCheck](https://www.shellcheck.net/) without
  warnings.

## Commit message style

This project uses the [Conventional Commits](https://www.conventionalcommits.org/)
format:

```
type(scope): short description

Optional body with more detail.
```

Common types: `feat`, `fix`, `refactor`, `chore`, `docs`, `test`, `ci`.
