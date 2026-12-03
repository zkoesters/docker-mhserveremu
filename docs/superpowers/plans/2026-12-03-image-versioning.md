# Image Versioning and Client Builds Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Publish images under their own semver (`X.Y.Z`/`X.Y`/`X`) from `vX.Y.Z` git tags, for four game clients (1.52 primary, others best-effort), with per-client game data verified against a committed checksum manifest.

**Architecture:** One bash script (`scripts/clients.sh`) holds the client table (client → upstream build configuration, tag suffix, support level) and is the single source for the Dockerfiles, Makefile, and CI matrices. Both Dockerfiles take `MHSERVEREMU_CLIENT`, verify that client's game data in a dedicated `game-data` stage, and build the matching upstream configuration. CI's reusable build workflow tests each image before pushing and tags it with `docker/metadata-action` (semver for releases, `nightly` for nightlies); best-effort clients use `continue-on-error`.

**Tech Stack:** Bash, GNU Make, Dockerfile (BuildKit), GitHub Actions, `docker/metadata-action` v6, rclone, jq.

**Spec:** `docs/superpowers/specs/2026-12-03-image-versioning-design.md`

## Global Constraints

- Clients (exact ids, configurations, suffixes, support):
  `1.52.0.1700|Release||primary`, `1.48.0.1712|Release 1.48|-v48|best-effort`,
  `1.53.0.203|Release 1.53|-v53|best-effort`, `1.4.0.26|Release PS4|-ps4|best-effort`.
- Default client everywhere is `1.52.0.1700`.
- Tag shape: `<version>[<client suffix>][-alpine]`, e.g. `2.0.0-v48-alpine`, `nightly-alpine`. No `latest`.
- Release images: `X.Y.Z`, `X.Y`, `X` only from git tags matching `v*.*.*`. Pushes to `main` publish no stable tag.
- Nightly: primary client only. Best-effort clients: release only, `continue-on-error`.
- Stable upstream ref stays `1.0.3`.
- R2 path: `r2:private-dependencies/mhserveremu/game-data/<client>/{Calligraphy.sip,mu_cdata.sip}`. Local path: `game-data/<client>/` (gitignored). Manifest: `game-data.sha256` at repo root, `sha256sum` format, paths `<client>/<file>`.
- Image label `io.mhserveremu.client=<client>` added; existing labels kept.
- AGENTS.md rules apply: `set -Eeuo pipefail` in scripts, `die()` to stderr, `printf` not `echo`, ShellCheck clean, both Dockerfiles in sync, pipe-delimited heredoc tables, Conventional Commits.
- Local `docker` may be podman; don't rely on Docker-only CLI flags in Make or test scripts.

## Review Focus

1. **Build configurations with spaces** (`Release 1.48`, `Release PS4`): output paths are `bin/Release 1.48/net10.0`; current `for target in $(find …)` loops and `-path '*/Release/*'` break. Expect a best-effort image to build and contain the source-built SQLite pair → Task 4 builds and tests `1.48.0.1712` locally.
2. **Unknown `CLIENT`** in make or the Dockerfile should fail with the list of known clients, not a cryptic COPY/build error → tests in Task 1 (script) and Task 4 (make).
3. **Game data from the wrong client / tampered / missing manifest entry** must fail the build → Task 3 tests.
4. **`workflow_dispatch` of the release workflow** has no semver ref, so metadata-action yields no tags; it must run as a dry run (no login/push) rather than fail on push → Task 6 sets `push` from the event and Task 5 skips login/push when false.
5. **Annotated upstream tags**: `git ls-remote` returns the tag object for `refs/tags/X`; the commit is on `refs/tags/X^{}`. The resolver must prefer the peeled commit → Task 2 test.

---

### Task 1: Client table script

**Files:**
- Create: `scripts/clients.sh`
- Create: `test/unit/scripts.sh` (tests for all `scripts/` helpers)
- Modify: `Makefile` (`unit-test` target)

**Interfaces:**
- Produces:
  - `bash scripts/clients.sh field <client> <configuration|suffix|support>` → prints the value (suffix may be empty), exit 0. Unknown client → stderr `Error: unknown client '<client>'; known clients: 1.52.0.1700 1.48.0.1712 1.53.0.203 1.4.0.26`, exit 1. Unknown field → `Error: unknown field '<field>'; expected configuration, suffix or support`, exit 1.
  - `bash scripts/clients.sh list [primary|best-effort]` → client ids, one per line, table order; filtered when an argument is given.
  - `bash scripts/clients.sh matrix [primary|best-effort]` → one-line JSON array, for each client (filtered) × dockerfile (`Dockerfile`, `Dockerfile.alpine`): `{"client":"1.48.0.1712","suffix":"-v48-alpine","dockerfile":"Dockerfile.alpine","best-effort":true}`. Suffix for `Dockerfile.alpine` gets `-alpine` appended.
  - No subcommand / unknown subcommand → usage on stderr, exit 2.

- [ ] **Step 1: Write the failing tests** in `test/unit/scripts.sh`, following `test/unit/run.sh` conventions (`test_*` functions in errexit subshells, `fail` helper, non-zero exit if any fail):
  - `test_field_configuration_with_space`: `field 1.48.0.1712 configuration` → `Release 1.48`
  - `test_field_primary_suffix_empty`: `field 1.52.0.1700 suffix` → empty output, exit 0
  - `test_field_ps4`: `field 1.4.0.26 suffix` → `-ps4`; `configuration` → `Release PS4`
  - `test_unknown_client`: `field 9.9.9 suffix` → exit 1, stderr contains `known clients: 1.52.0.1700 1.48.0.1712 1.53.0.203 1.4.0.26`
  - `test_unknown_field`: exit 1
  - `test_list_primary`: `list primary` → exactly `1.52.0.1700`
  - `test_list_all_order`: `list` → the four ids in table order
  - `test_matrix_primary`: `matrix primary | jq -c .` equals `[{"client":"1.52.0.1700","suffix":"","dockerfile":"Dockerfile","best-effort":false},{"client":"1.52.0.1700","suffix":"-alpine","dockerfile":"Dockerfile.alpine","best-effort":false}]`
  - `test_matrix_all_count`: `matrix | jq length` → `8`
  - `test_no_subcommand`: exit 2

- [ ] **Step 2: Run and confirm failure**
  Run: `bash test/unit/scripts.sh` — Expected: tests fail (script missing).

- [ ] **Step 3: Implement `scripts/clients.sh`** with the table as a `CLIENTS` pipe-delimited heredoc (`client|configuration|suffix|support`, values from Global Constraints), parsed with `while IFS='|' read -r` (pure bash, no awk). Header comment explains it's the single source of truth for the Dockerfiles, Makefile and CI.

- [ ] **Step 4: Wire into Makefile** — `unit-test` runs `bash test/unit/run.sh && bash test/unit/scripts.sh`.

- [ ] **Step 5: Verify**
  Run: `make unit-test && shellcheck scripts/clients.sh test/unit/scripts.sh`
  Expected: all tests pass, no ShellCheck output.

- [ ] **Step 6: Commit** — `feat: add client build table script`

---

### Task 2: Upstream commit resolver

**Files:**
- Create: `scripts/resolve-upstream-commit.sh`
- Modify: `test/unit/scripts.sh`

**Interfaces:**
- Produces: `bash scripts/resolve-upstream-commit.sh <repository> <ref>` → prints the 40-hex commit, exit 0. Tries, in order, `refs/tags/<ref>^{}`, `refs/tags/<ref>`, `refs/heads/<ref>` from a single `git ls-remote <repository> refs/tags/<ref>^{} refs/tags/<ref> refs/heads/<ref>` call. Nothing found or non-hex → `Error: could not resolve <ref> in <repository>`, exit 1. Honours `GIT` env var (default `git`) so tests can stub it.

- [ ] **Step 1: Write the failing tests** using a stub `git` script on a temp path passed via `GIT=`, which prints canned `ls-remote` output:
  - `test_resolve_annotated_tag`: stub prints `aaaa…(40) refs/tags/1.0.3` and `bbbb…(40) refs/tags/1.0.3^{}` → output is the `bbbb…` sha
  - `test_resolve_lightweight_tag`: only `refs/tags/1.0.3` line → that sha
  - `test_resolve_branch`: only `refs/heads/dev` line → that sha
  - `test_resolve_missing`: empty output → exit 1, stderr `could not resolve`

- [ ] **Step 2: Run and confirm failure** — `bash test/unit/scripts.sh`

- [ ] **Step 3: Implement** the script per the interface.

- [ ] **Step 4: Verify** — `make unit-test`, ShellCheck clean, and a live check:
  `bash scripts/resolve-upstream-commit.sh https://github.com/Crypto137/MHServerEmu.git 1.0.3` → `7362138cd7f5b4831070aa02000d8a4454768088` (the commit `1.0.3` checks out to, confirmed during design).

- [ ] **Step 5: Commit** — `feat: add upstream commit resolver script`

---

### Task 3: Game data manifest and verification stage

**Files:**
- Create: `game-data.sha256`
- Create: `test/build/game-data.sh`
- Modify: `Dockerfile`, `Dockerfile.alpine` (new `game-data` stage), `.gitignore`, `Makefile` (`game-data-test` target)

**Interfaces:**
- Produces: Dockerfile stage `game-data` containing `/game-data/<client>/Calligraphy.sip` and `/game-data/<client>/mu_cdata.sip`, consumed by Task 4 via `COPY --from=game-data`. Build arg `MHSERVEREMU_CLIENT` (default `1.52.0.1700`) declared in the stage. `make game-data-test` runs `bash test/build/game-data.sh`.

- [ ] **Step 1: Add the manifest** `game-data.sha256` with exactly:

```
e27a0347ae374d81aab9d39875ce85a85b77be956ddc2f69fe0da87d6d323894  1.4.0.26/Calligraphy.sip
a6618018305a7748555139396f122c6cc740de79849160a28bdfe4f3808c7795  1.4.0.26/mu_cdata.sip
eab9561408760606e9a05c110a7fe2ec41bb8309f5aea6cf85c09d03066dfbc3  1.48.0.1712/Calligraphy.sip
6222269beff8eecd5e539a2b83b478352520c2fb77ea89f560a79f638155ec5b  1.48.0.1712/mu_cdata.sip
992a502e3eb977730ed159b44a66fd09622f5afc7e59dcb191439c6686995147  1.52.0.1700/Calligraphy.sip
694f8af3f1950bac8b154e4e1ac354516f70bd3d895d6e9472eabd2df635d425  1.52.0.1700/mu_cdata.sip
912b042e5d311fe408407cfeec87cc89b26c6a5de9e09303fc087ebe42bbffb0  1.53.0.203/Calligraphy.sip
08f0336f14aadf4129675de6f5541735c60b140185e2ea66e1f1370bcb84d0fb  1.53.0.203/mu_cdata.sip
```

  Add `/game-data/` to `.gitignore` (keep the existing root `*.sip` ignores).

- [ ] **Step 2: Write the failing test** `test/build/game-data.sh`. For each of `Dockerfile` and `Dockerfile.alpine`, build `--target game-data --build-arg MHSERVEREMU_CLIENT=1.52.0.1700 -f <repo>/<dockerfile> <tmpctx>` where `<tmpctx>` is a temp dir holding fake `game-data/1.52.0.1700/{Calligraphy,mu_cdata}.sip` (small random content) and its own `game-data.sha256` generated from them. Cases:
  - `test_valid_data_builds`: manifest matches → build succeeds
  - `test_tampered_file_fails`: append a byte to one `.sip` after writing the manifest → build fails
  - `test_missing_manifest_entries_fails`: manifest has only other clients' lines → build fails
  - `test_missing_file_fails`: delete `mu_cdata.sip` → build fails
  Uses `DOCKER` env (default `docker`).

- [ ] **Step 3: Run and confirm failure** — `make game-data-test` fails (no `game-data` stage).

- [ ] **Step 4: Implement the stage** in both Dockerfiles, after the `ARG` lines, before `sqlinterop-build`:
  `FROM mcr.microsoft.com/dotnet/sdk:${DOTNET_SDK_TAG} AS game-data`, `ARG MHSERVEREMU_CLIENT=1.52.0.1700`, `COPY game-data.sha256 /game-data/`, `COPY game-data/${MHSERVEREMU_CLIENT}/ /game-data/${MHSERVEREMU_CLIENT}/`, then a `RUN set -eux` that extracts lines ending in `  ${MHSERVEREMU_CLIENT}/<file>` with `grep -F`, requires exactly 2 lines, and runs `sha256sum -c` on them (works with GNU and busybox `sha256sum`). Update the header comment's build-arg list and stage-name list (AGENTS.md stage names gain `game-data`).

- [ ] **Step 5: Verify** — `make game-data-test` passes for both Dockerfiles; `hadolint Dockerfile Dockerfile.alpine` clean.

- [ ] **Step 6: Commit** — `feat: verify per-client game data against a checksum manifest`

---

### Task 4: Client-aware builds (Dockerfiles + Makefile)

**Files:**
- Modify: `Dockerfile`, `Dockerfile.alpine` (`build-stage`, final stage), `Makefile`
- Local setup (not committed): move the staged files from `/tmp/claude-1000/s/891643522788/scratchpad/gamedata/stage/mhserveremu/game-data/*` into `game-data/` (or `rclone copy r2:private-dependencies/mhserveremu/game-data game-data`).

**Interfaces:**
- Consumes: `scripts/clients.sh field` (Task 1), `game-data` stage (Task 3).
- Produces:
  - Make variable `CLIENT ?= 1.52.0.1700`; unknown value → `$(error Unknown CLIENT '<x>'; …)` carrying the script's message. Local tags `$(REPO_NAME)/$(IMAGE_NAME):<version><suffix>[-alpine]`.
  - Make target `test-image IMAGE=<ref>`: runs the official-images suite on an existing image (depends on `test-prepare`, no build). `test-<version>` uses the same recipe after building.
  - Image label `io.mhserveremu.client`.

- [ ] **Step 1: Failing check** — `make build VERSION=1.0.3 VARIANT=default CLIENT=bogus` must error with the known-clients list (today `CLIENT` is ignored and the build proceeds). Also `make -n build VERSION=1.0.3 CLIENT=1.48.0.1712` must show tags `zkoesters/mhserveremu:1.0.3-v48` and `:1.0.3-v48-alpine` and `--build-arg MHSERVEREMU_CLIENT=1.48.0.1712`.

- [ ] **Step 2: Makefile** — add `CLIENT`, derive `CLIENT_SUFFIX := $(shell bash scripts/clients.sh field $(CLIENT) suffix)` with error on failure, pass the build arg, apply suffix to build/test tags, add `test-image`, update header usage comments (`CLIENT=1.48.0.1712` example; game data now in `game-data/<client>/`).

- [ ] **Step 3: Dockerfiles `build-stage`** (both, identical logic):
  - `ARG MHSERVEREMU_CLIENT=1.52.0.1700`; `COPY scripts/clients.sh /usr/local/bin/clients.sh`.
  - Alpine only: `apk add --no-cache bash` at the start of the RUN (SDK Alpine image has no bash).
  - `configuration="$(bash /usr/local/bin/clients.sh field "$MHSERVEREMU_CLIENT" configuration)"`; `dotnet build … --configuration "$configuration"`; `dotnet test … --configuration "$configuration"`.
  - App DLL lookup uses `-path "*/bin/$configuration/*"`.
  - Replace both `for target in $(find …)` loops with space-safe forms (`find … -exec sh -c '…' sh {} +` or `while IFS= read -r`), keeping the "at least one managed target" check and the `cmp` check.
  - Replace the root `COPY ["Calligraphy.sip", …]` with `COPY --from=game-data /game-data/${MHSERVEREMU_CLIENT}/ /tmp/mhserveremu-app/Data/Game/`.
- [ ] **Step 4: Final stage** — add `ARG MHSERVEREMU_CLIENT=1.52.0.1700` and `io.mhserveremu.client="$MHSERVEREMU_CLIENT"` to the `LABEL`.

- [ ] **Step 5: Verify Step 1 checks now pass**, plus `hadolint` both Dockerfiles and ShellCheck.

- [ ] **Step 6: Verify real builds** (slow, ~10–20 min each):
  - `make test VERSION=1.0.3 VARIANT=default` → passes; `docker inspect -f '{{index .Config.Labels "io.mhserveremu.client"}}' zkoesters/mhserveremu:1.0.3` → `1.52.0.1700`
  - `make test VERSION=1.0.3 VARIANT=default CLIENT=1.48.0.1712` → passes (Review Focus 1)
  - `make test VERSION=1.0.3 VARIANT=alpine CLIENT=1.4.0.26` → record result; best-effort, a failure here is reported to the user, not blocking

- [ ] **Step 7: Commit** — `feat: build images for a selectable game client`

---

### Task 5: Reusable build-and-push workflow

**Files:**
- Modify: `.github/workflows/docker-build-push.yml`

**Interfaces:**
- Consumes: matrix entries from `scripts/clients.sh matrix` merged with `repository`, `ref`, `commit` (Task 6); `make test-image` (Task 4).
- Produces: `workflow_call` inputs `matrix` (string, JSON), `tag-mode` (`release`|`nightly`, required), `push` (boolean, default `true`). Same three secrets as today.

- [ ] **Step 1: Rewrite the job**:
  - `continue-on-error: ${{ matrix['best-effort'] }}`, `fail-fast: false`.
  - Download game data: `rclone copy "r2:private-dependencies/mhserveremu/game-data/${{ matrix.client }}" "game-data/${{ matrix.client }}"` (values via `env:`, not inline expansion in the script).
  - Login only `if: inputs.push`.
  - metadata-action: `flavor: latest=false` + `suffix=${{ matrix.suffix }}`; tags `type=semver,pattern={{version}}`, `{{major}}.{{minor}}`, `{{major}}` enabled when `tag-mode == 'release'`; `type=raw,value=nightly` enabled when `tag-mode == 'nightly'`. Labels as today plus `io.mhserveremu.client=${{ matrix.client }}`.
  - Test before push: build `linux/amd64` with `load: true`, tag `zkoesters/mhserveremu:ci-test` (the repo name must match `test/mhserveremu-config.sh`), then `make test-image IMAGE=zkoesters/mhserveremu:ci-test`.
  - Then multi-arch build with `push: ${{ inputs.push }}`, `tags: ${{ steps.meta.outputs.tags }}`, build arg `MHSERVEREMU_CLIENT`.
  - Cache scope: `mhserveremu-${{ inputs.tag-mode }}-${{ matrix.client }}-${{ matrix.dockerfile }}` for both builds.
- [ ] **Step 2: Verify** — `actionlint` (or `docker run --rm -v "$PWD":/repo -w /repo docker.io/rhysd/actionlint:latest`) clean for this file.
- [ ] **Step 3: Commit** — `ci: test each image before push and tag via metadata-action`

---

### Task 6: Release, nightly, and PR workflows

**Files:**
- Create: `.github/workflows/release.yml`
- Delete: `.github/workflows/docker-image.yml`
- Modify: `.github/workflows/docker-image-nightly.yml`, `.github/workflows/test.yml`

**Interfaces:**
- Consumes: `scripts/resolve-upstream-commit.sh` (Task 2), `scripts/clients.sh matrix` (Task 1), reusable workflow inputs (Task 5).

- [ ] **Step 1: `release.yml`** — triggers: `push: tags: ['v*.*.*']` and `workflow_dispatch` (dry run). `resolve` job: env `REPOSITORY=https://github.com/Crypto137/MHServerEmu.git`, `REF=1.0.3`; commit from the resolver; matrix = `bash scripts/clients.sh matrix | jq -c --arg … 'map(. + {repository: $repository, ref: $ref, commit: $commit})'`. `build` job calls the reusable workflow with `tag-mode: release`, `push: ${{ github.event_name == 'push' }}`. Same permissions block as today.
- [ ] **Step 2: Nightly** — replace the inline resolve with the resolver script and `bash scripts/clients.sh matrix primary`, `ref: dev`; `tag-mode: nightly`. Keep the schedule, `main` push trigger and the cache-busting comment.
- [ ] **Step 3: `test.yml`** — download game data for `1.52.0.1700` from the new R2 path into `game-data/1.52.0.1700`; run `make game-data-test` then `make test-${{ matrix.version }}`; in `IMAGE_PATHS` add `game-data\.sha256` and `release` to the workflow list, remove `docker-image` (keep `docker-image-nightly`).
- [ ] **Step 4: Delete `docker-image.yml`.**
- [ ] **Step 5: Verify** — actionlint clean on all workflows; `grep -rn 'private-dependencies/Calligraphy\|private-dependencies/mu_cdata' .github` returns nothing.
- [ ] **Step 6: Commit** — `ci: publish semver images from release tags`

---

### Task 7: Documentation and examples

**Files:**
- Modify: `README.md`, `CHANGELOG.md`, `CONTRIBUTING.md`, `AGENTS.md`, `deploy/docker/compose/docker-compose.yaml`, `deploy/kubernetes/examples/common/mhserveremu/deployment.yaml`, `deploy/kubernetes/helm/values.yaml`

- [ ] **Step 1: README** — "Versions" section: recommended tag `zkoesters/mhserveremu:1`; tag table rows `1`, `1-alpine`, `nightly`, `nightly-alpine` (MHServerEmu column `1.0.3`/`dev`); new "Client builds" table (client, suffix, support) from Global Constraints; "Versioning" subsection: major = breaking for users, minor = features / upstream bump with no user action, patch = fixes and dependency bumps; deprecated settings are removed only in a major; `1.0.3`/`1.0.3-alpine` are frozen, move to `1`. Upstream version is in label `io.mhserveremu.portal.ref`, client in `io.mhserveremu.client`.
- [ ] **Step 2: Examples** — the three deploy files use tag `1`.
- [ ] **Step 3: CHANGELOG** — under `[Unreleased]` → Added: image semver tags, client builds (`-v48`, `-v53`, `-ps4`), `io.mhserveremu.client` label. Changed: `1.0.3` tags frozen; `main` no longer publishes stable tags.
- [ ] **Step 4: CONTRIBUTING** — game data now in `game-data/<client>/` (with the `rclone copy` command and `game-data.sha256` note); `CLIENT=` examples; new "Releasing" section: move `[Unreleased]` to `[X.Y.Z] - date` with compare link, commit, `git tag vX.Y.Z && git push origin vX.Y.Z`; optional dry run via the release workflow's "Run workflow" button. "Upstream releases" section lists `release.yml` `REF`, Makefile `LATEST_VERSION`/`ALL_VERSIONS`.
- [ ] **Step 5: AGENTS.md** — build commands gain `CLIENT=`; note `scripts/clients.sh` is the only place clients are defined; stage names include `game-data`; game data location; one line on the versioning policy pointing to README.
- [ ] **Step 6: Verify** — `editorconfig-checker`; `grep -rn ':1\.0\.3' README.md deploy` only matches the frozen-tag note and migration history.
- [ ] **Step 7: Commit** — `docs: document image versioning and client builds`

---

## After merge (manual, by the maintainer)

1. Run the release workflow via "Run workflow" (dry run) and check all 8 jobs; best-effort failures are acceptable but worth noting.
2. Cut `v1.0.0` per CONTRIBUTING "Releasing".
3. Delete the root-level `r2:private-dependencies/Calligraphy.sip` and `mu_cdata.sip`.
