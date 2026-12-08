# zkoesters/mhserveremu

The `zkoesters/mhserveremu` image provides tags for running [MHServerEmu](https://github.com/Crypto137/MHServerEmu).

# Versions (2026-11-30)

Recommended version for the new users: `zkoesters/mhserveremu:1.0.3`

### Ubuntu based:

| DockerHub image | Dockerfile | OS | dotnet | MHServerEmu |
|-----------------|------------|----|--------|-------------|
| [zkoesters/mhserveremu:1.0.3](https://registry.hub.docker.com/r/zkoesters/mhserveremu/tags?page=1&name=1.0.3) | [Dockerfile](https://github.com/zkoesters/docker-mhserveremu/blob/main/Dockerfile) | ubuntu:noble | 10.0.16 | 1.0.3 |
| [zkoesters/mhserveremu:nightly](https://registry.hub.docker.com/r/zkoesters/mhserveremu/tags?page=1&name=nightly) | [Dockerfile](https://github.com/zkoesters/docker-mhserveremu/blob/main/Dockerfile) | ubuntu:noble | 10.0.16 | dev |

### Alpine based:

| DockerHub image | Dockerfile | OS | dotnet | MHServerEmu |
|-----------------|------------|----|--------|-------------|
| [zkoesters/mhserveremu:1.0.3-alpine](https://registry.hub.docker.com/r/zkoesters/mhserveremu/tags?page=1&name=1.0.3-alpine) | [Dockerfile.alpine](https://github.com/zkoesters/docker-mhserveremu/blob/main/Dockerfile.alpine) | alpine:3.24 | 10.0.16 | 1.0.3 |
| [zkoesters/mhserveremu:nightly-alpine](https://registry.hub.docker.com/r/zkoesters/mhserveremu/tags?page=1&name=nightly-alpine) | [Dockerfile.alpine](https://github.com/zkoesters/docker-mhserveremu/blob/main/Dockerfile.alpine) | alpine:3.24 | 10.0.16 | dev |

Images for MHServerEmu `1.0.0`, `1.0.1`, `1.0.1-fork.2`, and `integration-master`
are no longer built. Existing tags remain on Docker Hub but receive no updates.

## Build internals: SQLInterop

`System.Data.SQLite.dll` and its native `SQLite.Interop.dll` are built as a matched
pair from pinned `System.Data.SQLite` source during image builds (Ubuntu and
Alpine), replacing the copies upstream pulls from the `System.Data.SQLite.Core`
NuGet package. The NuGet managed assembly only works with the NuGet native
binaries (they use hashed entry point names), and those are published for
`linux-x64` only, so they cannot support `linux/arm64`.

### Why this approach

- Better supply-chain control (pinned version + checksum verification).
- Better reproducibility across architectures (`linux/amd64`, `linux/arm64`).
- Better maintainability (single in-repo build script used by both Dockerfiles).

### Where it is implemented

- `scripts/build-sqlinterop.sh`: source download, checksum verification, build,
  and architecture verification.
- `Dockerfile` / `Dockerfile.alpine`: `sqlinterop-build` stage compiles and exports
  `/out/SQLite.Interop.dll` and `/out/System.Data.SQLite.dll`, then `build-stage`
  copies both over every NuGet copy in the build output (the native library also
  goes next to each managed copy, where it is found on `arm64`).

### Pinned inputs

- `SQLITE_INTEROP_VERSION`
- `SQLITE_SOURCE_ARCHIVE_SHA256`

These are exposed as Docker build args and are intentionally explicit for review.

### Troubleshooting quick reference

- `SHA256 mismatch for ...`: verify `SQLITE_SOURCE_ARCHIVE_SHA256` for the selected
  `SQLITE_INTEROP_VERSION`.
- `Failed to download source archive ...`: verify version exists upstream and URL is
  reachable from the builder.
- `Unexpected SQLite.Interop.dll architecture ...`: verify `TARGETARCH` is
  correctly set by the build platform (`amd64` or `arm64`).

## Configuration

MHServerEmu reads its settings from `Config.ini`. At each start the image
builds that file from these layers, each overriding the ones before it:

1. Upstream's own `Config.ini` for the bundled server version, which holds every
   setting with its upstream default.
2. The image defaults (see below).
3. Your override file, if present: `/data/ConfigOverride.ini`, or the path in
   `MHSERVEREMU_CONFIG_OVERRIDE_FILE`.
4. Deprecated environment variable names (see below).
5. `MHSE__<Section>__<Key>` environment variables.

Environment variables always win over files.

### Environment variables

Any setting can be set as `MHSE__<Section>__<Key>`, using the section and key
names from upstream's
[`Config.ini`](https://github.com/Crypto137/MHServerEmu/blob/master/src/MHServerEmu/Config.ini)
(check the branch that matches your image version). Names are not case-sensitive.

```yaml
environment:
  MHSE__Frontend__PublicAddress: "fes.example.com"
  MHSE__WebFrontend__Address: "*"
  MHSE__CustomGameOptions__AutoUnlockAvatars: "false"
  MHSE__GroupingManager__MotdText: "Welcome!"
```

Values are checked at startup, and the container exits with an error if any are
wrong:

- An `MHSE__` name that matches no setting is an error, so typos don't slip by
  unnoticed.
- A value's type is taken from upstream's default. Settings that default to
  `true`/`false` accept only `true` or `false` (in any case). Settings with
  numeric defaults accept only numbers. Everything else is taken as text.
- Values are used exactly as written, with two exceptions. The server trims
  spaces at the start and end of a value. A `;` or `#` after a value is not
  read as a comment: `Port=4306 ; game` is the value `4306 ; game`.

### Override file

To set many values at once, put an INI file at `/data/ConfigOverride.ini` (or
point `MHSERVEREMU_CONFIG_OVERRIDE_FILE` at it). Use the same sections and keys
as upstream's `Config.ini`. You only need the keys you want to change:

```ini
[GroupingManager]
ServerName=My Server
MotdText=Welcome!

[CustomGameOptions]
AutoUnlockAvatars=false
```

Keys the server doesn't recognise only produce a warning, so one file can be
shared across image versions. A wrong value type, a malformed section header, or
a line that is neither a `[Section]` header nor `Key=Value` is an error. If `MHSERVEREMU_CONFIG_OVERRIDE_FILE` is set, the file must exist.
If you bind-mount the file, create it on the host first; otherwise Docker
mounts an empty directory in its place, and the container exits with an error.

The generated file is at `/run/mhserveremu/config/Config.ini` if you need to see
the settings the server actually uses.

### Image defaults

The image changes these settings from upstream's defaults:

| Setting                                       | Image default                    |
|-----------------------------------------------|----------------------------------|
| `[PlayerManager] NewsUrl`                     | `http://localhost/news`          |
| `[SQLiteDBManager] FileName`                  | `/data/Account.db`               |
| `[JsonDBManager] FileName`                    | `/data/DefaultPlayer.json`       |
| `[CustomGameOptions] AutoUnlockAvatars`       | `true`                           |
| `[CustomGameOptions] AutoUnlockTeamUps`       | `true`                           |
| `[CustomGameOptions] DisableCharacterBinding` | `true`                           |
| `[MTXStore] HomePageUrl`                      | `http://localhost/store`         |
| `[Leaderboards] DatabaseFile`                 | `/data/Leaderboards.db`          |
| `[Leaderboards] ScheduleFile`                 | `/data/LeaderboardSchedule.json` |

### Deprecated variable names

The variable names used by earlier images (for example `FRONTEND_PORT`,
`WEBFRONTEND_ADDRESS`, `AUTH_ADDRESS`, `CUSTOMGAMEOPTIONS_AUTO_UNLOCK_AVATARS`)
still work, but each one logs a warning naming its replacement. They will be
removed in a future major release. Some examples:

| Deprecated name                        | Replacement                                                                         |
|----------------------------------------|-------------------------------------------------------------------------------------|
| `FRONTEND_PUBLIC_ADDRESS`              | `MHSE__Frontend__PublicAddress`                                                     |
| `WEBFRONTEND_ADDRESS` / `AUTH_ADDRESS` | `MHSE__WebFrontend__Address`                                                        |
| `DBMANAGER_MAX_BACKUP_NUMBER`          | `MHSE__SQLiteDBManager__MaxBackupNumber` and `MHSE__JsonDBManager__MaxBackupNumber` |

The full list is the `ALIASES` table in
[`mhserveremu-config`](mhserveremu-config).

## Migration: `MHSE__` configuration

1. Move environment variables to the `MHSE__<Section>__<Key>` form. The old
   names still work for now, and the startup warnings tell you each new name.
2. `[Frontend] BindIP` now defaults to upstream's `0.0.0.0`, so you no longer
   need to set `FRONTEND_BIND_IP=0.0.0.0`. If you relied on the old
   `127.0.0.1` default, set `MHSE__Frontend__BindIP=127.0.0.1`.
3. Environment variables now override the override file. Earlier images
   applied `ConfigOverride.ini` last.
4. Put your override file at `/data/ConfigOverride.ini`. A non-empty
   `ConfigOverride.ini` in the old runtime config directory
   (`/run/mhserveremu/config/`) is left untouched and logs a warning. The server
   still applies it last, so its values beat environment variables until you
   move it.
5. Values are now validated for every setting. A typo in an `MHSE__` name, or a
   wrong value type anywhere, stops the container at startup instead of being
   silently ignored.
6. The entrypoint no longer re-exports legacy variable names (such as
   `MAX_BACKUP_NUMBER`) into the container environment.

## Migration: `1.0.1` -> `1.0.3`

1. Update image tags to `zkoesters/mhserveremu:1.0.3` (or `1.0.3-alpine`).
2. The default image is now based on Ubuntu 24.04 (`noble`) instead of Debian
   `bookworm`, and the Alpine image on Alpine 3.24. Both run .NET 10, which
   upstream `1.0.3` requires.
3. Upstream removed the `[Frontend]` `SendTimeoutMS` option and added
   `[GameData]` `LoadLocaleFiles` (set with `GAMEDATA_LOAD_LOCALE_FILES`).
4. Upstream `1.0.3` migrates `Account.db` to a newer schema version on first
   start, and older images refuse to open the migrated file. Back up `/data`
   before upgrading.

## Migration: `0.7.0` -> `1.0.0`

1. Update image tags to `zkoesters/mhserveremu:1.0.0` (or `1.0.0-alpine`).
2. Replace legacy environment variable names with section-prefixed names.
3. Start the container and confirm it starts without configuration errors.
4. Run smoke checks: login, world entry, web frontend access, and persistence to `/data/Account.db`.

### Renamed environment variables

- These names have since been deprecated in favour of `MHSE__<Section>__<Key>`; see [Deprecated variable names](#deprecated-variable-names).
- Legacy names are currently accepted as compatibility aliases, but new deployments should only use preferred names.

### Removed environment variables

- No legacy variables are hard-removed in the current entrypoint; legacy names are still mapped to preferred names for compatibility.
- Treat legacy names as deprecated and migrate now to avoid future breaking changes.

### Changed defaults and behavior

- `MTXSTORE_GAZILLIONITE_BALANCE_FOR_NEW_ACCOUNTS` default is `10000` in `1.0.0` (older `0.7.0` default was `5000`).
- Store URL default uses `MTXSTORE_REAL_MONEY_URL=https://localhost/MTXStore/AddG`.
- Startup now fails fast if unresolved template placeholders remain in generated `Config.ini`.
- `1.0.0` includes additional config options from upstream (for example `EnableTownPlayerLimit` and credit chest conversion settings) in the generated template.
