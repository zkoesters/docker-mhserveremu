# Image versioning design

## Intent

Deprecated config settings (old `FRONTEND_PORT`-style names, the legacy
`ConfigOverride.ini` location) can't be removed today: the only stable tag,
`1.0.3`, is mutable and rebuilt on every packaging change to `main`, so any
removal breaks running deployments without warning. Upstream releases are too
infrequent and unrelated to packaging to serve as the break points.

Goal: give the image its own semantic version so breaking packaging changes
land in a new major version that users opt into.

## Goals

- Image tags `X.Y.Z`, `X.Y`, `X` (plus `-alpine` for each), published only from
  git tags `vX.Y.Z`.
- Major = breaking change for users (removed settings, changed defaults,
  changed volume/paths). Minor = new features or an upstream bump that needs no
  action from users. Patch = fixes and base-image/dependency bumps.
- Upstream version stays discoverable through image labels.
- Clear deprecation path: deprecate in a minor, remove in the next major.

## Non-goals

- `latest` / `alpine` floating tags (can be added later).
- Automated release tooling (release-please, semantic-release). Releases are
  cut by hand: update `CHANGELOG.md`, push the tag.
- Supporting multiple stable upstream versions side by side.
- Changing `nightly` / `nightly-alpine`; they keep tracking upstream `dev`.

## Anti-goals

- Any mutable stable tag that can pick up a breaking change.

## Approaches

- **A. Independent image semver (chosen).** Decouples packaging changes from
  upstream; `docker/metadata-action` `type=semver` produces the tag set.
  Cost: users can't pull by upstream version alone.
- **B. Upstream version + revision (`1.0.3-r2`).** Rejected: the revision
  doesn't signal breakage and the floating `1.0.3` still breaks.
- **C. Break only on upstream releases.** Rejected: cleanup is blocked by
  upstream's schedule, and `nightly` has no release boundary.

## Design

- **Release workflow.** Triggered by pushing a `v*.*.*` git tag. Builds the
  stable upstream ref (currently `1.0.3`, from the existing matrix) for both
  Dockerfiles. `docker/metadata-action` produces
  `{{version}}`, `{{major}}.{{minor}}`, `{{major}}` with an `-alpine` suffix for
  the alpine variant.
- **Upstream labels.** Release images carry
  `io.mhserveremu.portal.ref=<upstream ref>` (already exists) and the resolved
  upstream commit in `org.opencontainers.image.revision`.
- **Pushes to `main`** no longer publish a stable tag. `docker-image.yml` stops
  pushing; `nightly` behaviour is unchanged.
- **`docker-build-push.yml`** accepts a list of tags (or metadata-action tag
  rules) instead of a single `tag` string, so one build pushes all aliases.
- **Rollout.**
  1. Tag current `main` (deprecated names still work) as `v2.0.0`. Image
     versions start at 2 because Docker Hub already holds `1.0.0`, `1.0.1`
     and `1.0.3` tags naming upstream versions; the Release workflow refuses
     tags below `v2.0.0`. (Changed after review; originally `v1.0.0`.)
  2. Freeze `1.0.3` / `1.0.3-alpine` at that build; they're never pushed
     again. README notes they're frozen and points to `2`.
  3. Removing deprecated settings ships later as `v3.0.0`.
- **Docs.** README tag table and "recommended version" use `2` /
  `2-alpine` and include a short versioning policy (what major/minor/patch
  mean, deprecate-then-remove). Compose, Kubernetes and Helm examples use `2`.
  `CHANGELOG.md` gets versioned sections (`[1.0.0]`) with compare links.
  `AGENTS.md` and `CONTRIBUTING.md` document how to cut a release.

## Client builds

Upstream builds every game client from one source tree, chosen with
`dotnet build -c <configuration>` (no separate branches). Each client also
needs its own `Calligraphy.sip` / `mu_cdata.sip`, which are baked into the
image.

| Client | Upstream configuration | Tag suffix | Support |
|---|---|---|---|
| 1.52.0.1700 | `Release` | *(none)* | primary |
| 1.48.0.1712 | `Release 1.48` | `-v48` | best-effort |
| 1.53.0.203 | `Release 1.53` | `-v53` | best-effort |
| 1.4.0.26 (PS4) | `Release PS4` | `-ps4` | best-effort |

- **Tags:** `<image version>[-<client>][-alpine]`, e.g. `2.0.0-v48-alpine`,
  `2-v48`. 1.52 stays unsuffixed so existing users are unaffected. Renovate
  treats each suffix as its own update stream, so users stay on their client.
- **One Docker Hub repo** (`zkoesters/mhserveremu`). All clients share the
  entrypoint, config contract and image version; only a compile flag and game
  data differ.
- **Primary (1.52):** nightly builds, full tests, a failure blocks the release.
- **Best-effort (others):** built and smoke-tested on release only (no
  nightly). A failure doesn't block the release; that client's tags just don't
  move. May be dropped if upstream stops supporting a configuration.
- **Dockerfiles:** a `MHSERVEREMU_CLIENT` build arg (default `1.52.0.1700`)
  selects the upstream build configuration and the game data directory. The
  Makefile gains a matching `CLIENT` variable.

## Game data storage

The R2 bucket `private-dependencies` is shared with other projects, so this
project's files move under a project prefix, keyed by full client version:

```
private-dependencies/
  mhserveremu/
    game-data/
      1.52.0.1700/{Calligraphy.sip,mu_cdata.sip}
      1.48.0.1712/{Calligraphy.sip,mu_cdata.sip}
      1.53.0.203/{Calligraphy.sip,mu_cdata.sip}
      1.4.0.26/{Calligraphy.sip,mu_cdata.sip}
```

- A `game-data.sha256` manifest in the repo lists every file's hash. CI checks
  it after download and fails on any mismatch (files from the wrong client
  included).
- CI downloads only the client directory it's building.
- The old root-level `Calligraphy.sip` / `mu_cdata.sip` objects stay until the
  CI change lands on `main`, then are deleted.
- Locally, game data lives in `game-data/<client>/` (gitignored) instead of the
  repo root.

## Left to the builder

- Whether `docker-image.yml` is deleted, or kept as build-only CI.
- Exact metadata-action configuration and how the alpine suffix is applied.
- The Makefile's `VERSION` still means the upstream version; no change needed
  unless it makes the docs confusing.

## Calls I made (check these)

- No `latest` tag.
- No combined tag such as `2.0.0-mhse1.0.3`: Renovate would treat the suffix as
  a separate compatibility stream, and labels already carry the upstream ref.
- Releases are manual git tags, not automated tooling.
- `main` stops publishing a stable tag, so unreleased changes ship only when
  you cut a release.
- Client tag suffixes are short (`v48`, `v53`, `ps4`); R2 folders use the full
  client version.
- Best-effort clients don't get nightly builds.
- R2 prefix is `mhserveremu/game-data/`.
- Local game data moves from the repo root to `game-data/<client>/`.
