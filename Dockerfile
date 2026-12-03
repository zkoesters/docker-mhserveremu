# Parameterized Dockerfile for MHServerEmu (Ubuntu)
#
# Build args:
#   MHSERVEREMU_REPOSITORY - upstream MHServerEmu git repository
#   MHSERVEREMU_REF        - git ref to fetch when MHSERVEREMU_COMMIT is empty
#   MHSERVEREMU_COMMIT     - immutable git commit to fetch and verify
#   MHSERVEREMU_CLIENT     - game client to build for (default: 1.52.0.1700; see scripts/clients.sh)
#   SQLITE_INTEROP_VERSION         - System.Data.SQLite source version (default: 1.0.119.0)
#   SQLITE_SOURCE_ARCHIVE_SHA256   - SHA256 for sqlite source archive
#   APP_UID             - runtime user/group ID (default: 1654)
#   DOTNET_SDK_TAG      - .NET SDK image tag (default: 10.0.404-noble)
#   DOTNET_RUNTIME_TAG  - .NET runtime image tag (default: 10.0.15-noble)
#
# Multi-arch: supports linux/amd64 and linux/arm64 via TARGETARCH.

ARG DOTNET_SDK_TAG=10.0.404-noble
ARG DOTNET_RUNTIME_TAG=10.0.15-noble

# Verify the selected client's game data against game-data.sha256 before
# anything uses it, so data from the wrong client or a bad download fails the
# build instead of the server at startup. All of game-data/ is copied so an
# unknown client or a missing directory gets a clear error here rather than a
# COPY failure; only the two verified files leave this stage.
FROM mcr.microsoft.com/dotnet/sdk:${DOTNET_SDK_TAG} AS game-data

ARG MHSERVEREMU_CLIENT=1.52.0.1700

WORKDIR /game-data

COPY scripts/clients.sh /usr/local/bin/clients.sh
COPY game-data.sha256 ./
COPY game-data/ ./

RUN set -eux \
    && bash /usr/local/bin/clients.sh field "$MHSERVEREMU_CLIENT" configuration > /dev/null \
    && if [ ! -d "$MHSERVEREMU_CLIENT" ]; then \
        echo "Error: no game data for ${MHSERVEREMU_CLIENT} in game-data/${MHSERVEREMU_CLIENT}" >&2; \
        exit 1; \
    fi \
    && { grep -F "  ${MHSERVEREMU_CLIENT}/" game-data.sha256 > expected.sha256 || true; } \
    && count="$(wc -l < expected.sha256)" \
    && if [ "$count" -ne 2 ]; then \
        echo "Error: expected 2 checksums for ${MHSERVEREMU_CLIENT} in game-data.sha256, found ${count}" >&2; \
        exit 1; \
    fi \
    && sha256sum -c expected.sha256 \
    && mkdir /verified-game-data \
    && cp "$MHSERVEREMU_CLIENT/Calligraphy.sip" "$MHSERVEREMU_CLIENT/mu_cdata.sip" /verified-game-data/

FROM mcr.microsoft.com/dotnet/sdk:${DOTNET_SDK_TAG} AS sqlinterop-build

ARG TARGETARCH
ARG SQLITE_INTEROP_VERSION=1.0.119.0
ARG SQLITE_SOURCE_ARCHIVE_SHA256=258bd0a766fc9dc678398ca366868354b2bbe22bda90a4bd2fd505489d1a5d83

COPY scripts/build-sqlinterop.sh /usr/local/bin/build-sqlinterop.sh

RUN set -eux \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        bash \
        binutils \
        ca-certificates \
        curl \
        g++ \
        gcc \
        libc6-dev \
        make \
        unzip \
        zlib1g-dev \
    && rm -rf /var/lib/apt/lists/* \
    && case "$TARGETARCH" in amd64|arm64) ;; *) echo "Unsupported architecture: $TARGETARCH" >&2; exit 1 ;; esac \
    && SQLITE_INTEROP_VERSION="$SQLITE_INTEROP_VERSION" \
       SQLITE_SOURCE_ARCHIVE_SHA256="$SQLITE_SOURCE_ARCHIVE_SHA256" \
       TARGETARCH="$TARGETARCH" \
       OUTPUT_DIR=/out \
       WORK_DIR=/tmp/sqlinterop-build \
       /usr/local/bin/build-sqlinterop.sh \
    && test -s /out/SQLite.Interop.dll \
    && test -s /out/System.Data.SQLite.dll

FROM mcr.microsoft.com/dotnet/sdk:${DOTNET_SDK_TAG} AS build-stage

ARG MHSERVEREMU_REPOSITORY=https://github.com/Crypto137/MHServerEmu.git
ARG MHSERVEREMU_REF=1.0.3
ARG MHSERVEREMU_COMMIT=
ARG MHSERVEREMU_CLIENT=1.52.0.1700
ARG TARGETARCH

WORKDIR /tmp/MHServerEmu

COPY --from=sqlinterop-build /out/ /tmp/sqlite/
COPY scripts/clients.sh /usr/local/bin/clients.sh

# Validate TARGETARCH (amd64/arm64), then fetch the requested source, build
# the upstream configuration for MHSERVEREMU_CLIENT, swap in the source-built
# System.Data.SQLite pair, and test. Configurations other than the primary
# one contain spaces ("Release 1.48"), and so do their output paths.
#
# Upstream references the System.Data.SQLite.Core NuGet package, whose managed
# assembly only works with its own native binaries (hashed entry points), and
# those exist for linux-x64 only. Replace the managed assembly and native
# library everywhere they were copied with the matched pair built from source.
# The native library goes next to each managed copy (probed when no
# RID-specific asset matches, e.g. arm64) and over the NuGet linux-x64 asset.
# Upstream test projects are x64-targeted, so arm64 build-stage testing is
# currently skipped until upstream publishes arm64-compatible test targets.
RUN set -eux \
    && case "$TARGETARCH" in \
        amd64|arm64) ;; \
        *)     echo "Unsupported architecture: $TARGETARCH" >&2; exit 1 ;; \
        esac \
    && configuration="$(bash /usr/local/bin/clients.sh field "$MHSERVEREMU_CLIENT" configuration)" \
    && git init /tmp/MHServerEmu \
    && git remote add origin "$MHSERVEREMU_REPOSITORY" \
    && if [ -n "$MHSERVEREMU_COMMIT" ]; then \
        git fetch --depth=1 origin "$MHSERVEREMU_COMMIT"; \
        git checkout --detach FETCH_HEAD; \
        test "$(git rev-parse HEAD)" = "$MHSERVEREMU_COMMIT"; \
    else \
        git fetch --depth=1 origin "$MHSERVEREMU_REF"; \
        git checkout --detach FETCH_HEAD; \
    fi \
    && dotnet restore /tmp/MHServerEmu/MHServerEmu.sln \
    && dotnet build /tmp/MHServerEmu/MHServerEmu.sln --no-restore --configuration "$configuration" \
    && find /tmp/MHServerEmu/src -path '*/bin/*' -name System.Data.SQLite.dll > /tmp/managed-targets \
    && test -s /tmp/managed-targets \
    && while IFS= read -r target; do \
        cp /tmp/sqlite/System.Data.SQLite.dll /tmp/sqlite/SQLite.Interop.dll "$(dirname "$target")/" || exit 1; \
    done < /tmp/managed-targets \
    && find /tmp/MHServerEmu/src -path '*/bin/*/runtimes/linux-x64/native/SQLite.Interop.dll' > /tmp/native-targets \
    && while IFS= read -r target; do cp /tmp/sqlite/SQLite.Interop.dll "$target" || exit 1; done < /tmp/native-targets \
    && app_dll="$(find /tmp/MHServerEmu/src/MHServerEmu/bin -path "*/bin/$configuration/*" -name MHServerEmu.dll)" \
    && test -f "$app_dll" \
    && cmp /tmp/sqlite/System.Data.SQLite.dll "$(dirname "$app_dll")/System.Data.SQLite.dll" \
    && if [ "$TARGETARCH" = "amd64" ]; then \
        dotnet test /tmp/MHServerEmu/MHServerEmu.sln --no-build --no-restore --configuration "$configuration"; \
    else \
        echo "Skipping dotnet test on $TARGETARCH (upstream tests are x64-targeted)."; \
    fi \
    && mv "$(dirname "$app_dll")" /tmp/mhserveremu-app

COPY --from=game-data /verified-game-data/ /tmp/mhserveremu-app/Data/Game/

FROM mcr.microsoft.com/dotnet/runtime:${DOTNET_RUNTIME_TAG}

ARG MHSERVEREMU_REPOSITORY=https://github.com/Crypto137/MHServerEmu.git
ARG MHSERVEREMU_REF=1.0.3
ARG MHSERVEREMU_COMMIT=
ARG MHSERVEREMU_CLIENT=1.52.0.1700
ARG APP_UID=1654

LABEL org.opencontainers.image.source="$MHSERVEREMU_REPOSITORY" \
      org.opencontainers.image.revision="$MHSERVEREMU_COMMIT" \
      io.mhserveremu.portal.ref="$MHSERVEREMU_REF" \
      io.mhserveremu.client="$MHSERVEREMU_CLIENT"

COPY --from=build-stage --chown=$APP_UID:$APP_UID \
    ["/tmp/mhserveremu-app", "/usr/share/mhserveremu"]

RUN set -eux \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        sqlite3 \
        wget \
        zlib1g \
    && rm -rf /var/lib/apt/lists/* \
    && ln -s /usr/share/mhserveremu/MHServerEmu /usr/bin/MHServerEmu \
    && install -d -o "$APP_UID" -g "$APP_UID" /data /run/mhserveremu \
    && mv /usr/share/mhserveremu/Config.ini /usr/share/mhserveremu/Config.upstream.ini \
    && rm -f /usr/share/mhserveremu/ConfigOverride.ini \
    && ln -s /run/mhserveremu/config/Config.ini /usr/share/mhserveremu/Config.ini \
    && ln -s /run/mhserveremu/config/ConfigOverride.ini /usr/share/mhserveremu/ConfigOverride.ini

COPY config/image-defaults.ini /usr/share/mhserveremu/Config.image-defaults.ini
COPY ["docker-entrypoint.sh", "mhserveremu-config", "start-server", "/usr/local/bin/"]

HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 \
    CMD ["wget", "-qO", "/dev/null", "http://localhost:8080/ServerStatus"]

VOLUME ["/data"]

USER $APP_UID

ENTRYPOINT ["docker-entrypoint.sh"]

CMD ["start-server"]
