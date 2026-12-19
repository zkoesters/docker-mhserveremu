# Makefile — Build and test automation for docker-mhserveremu images.
#
# Targets:
#   make build                              Build all image versions and variants.
#   make test                               Run the test suite against all images.
#   make all                                Build then test.
#   make unit-test                          Run config generator unit tests.
#   make unit-test-containers               Unit tests under mawk and busybox awk.
#   make build VERSION=1.0.3                Build a specific version (default + alpine).
#   make build VERSION=1.0.3 VARIANT=alpine Build only the alpine variant.
#   make build CLIENT=1.48.0.1712           Build for another game client
#                                           (clients: scripts/clients.sh).
#   make test-image IMAGE=<ref>             Test an existing image, no build.
#
# Dependencies:
#   - Docker (with Buildx)
#   - Git
#   - Game data for the client in game-data/<client>/ (Calligraphy.sip,
#     mu_cdata.sip), matching game-data.sha256
#   - docker-library/official-images test framework (auto-cloned on first test)

REPO_NAME  ?= zkoesters
IMAGE_NAME ?= mhserveremu
MHSERVEREMU_REPOSITORY ?= https://github.com/Crypto137/MHServerEmu.git
MHSERVEREMU_REF ?= $(call branch,$(VERSION))
MHSERVEREMU_COMMIT ?=

# Game client to build for; its tag suffix comes from scripts/clients.sh.
CLIENT ?= 1.52.0.1700
CLIENT_SUFFIX := $(shell bash scripts/clients.sh field '$(CLIENT)' suffix 2>&1 || printf 'CLIENT_ERROR')
ifneq (,$(findstring CLIENT_ERROR,$(CLIENT_SUFFIX)))
$(error Unknown CLIENT '$(CLIENT)': $(subst CLIENT_ERROR,,$(CLIENT_SUFFIX)))
endif

LATEST_VERSION=1.0.3
do_default=true
do_alpine=true

DOCKER=docker
GIT=git

OFFIMG_LOCAL_CLONE=$(HOME)/official-images
OFFIMG_REPO_URL=https://github.com/docker-library/official-images.git
DOCKER_BUILDKIT ?= 1

export DOCKER_BUILDKIT

# Supported versions. Each one tracks the upstream branch given by `branch`.
ALL_VERSIONS := 1.0.3 nightly

# Map version directories to the upstream git branch they track.
# Versions whose directory name matches the branch are handled by the
# default value; only add entries here for exceptions (e.g. nightly→dev).
branch_nightly=dev

# Resolve the git branch for a given version. Falls back to the version
# name itself when no explicit mapping exists (e.g. "1.2.3" → "1.2.3").
branch = $(or $(branch_$(1)),$(1))
repository = $(or $(repository_$(1)),$(MHSERVEREMU_REPOSITORY))

ifdef VERSION
ifeq (,$(filter $(VERSION),$(ALL_VERSIONS)))
$(error Unknown VERSION '$(VERSION)'; available versions: $(ALL_VERSIONS))
endif
VERSIONS=$(VERSION)
ifdef VARIANT
ifneq ($(VARIANT),default)
ifneq ($(VARIANT),alpine)
$(error Unknown VARIANT '$(VARIANT)'; expected 'default' or 'alpine')
endif
endif
do_default=false
do_alpine=false
ifeq ($(VARIANT),default)
do_default=true
endif
ifeq ($(VARIANT),alpine)
do_alpine=true
endif
endif
else
VERSIONS = $(ALL_VERSIONS)
endif

build: $(foreach version,$(VERSIONS),build-$(version))

all: build test

define build-version
build-$1:
ifeq ($(do_default),true)
	$(DOCKER) build --pull --no-cache \
		--build-arg MHSERVEREMU_REPOSITORY=$(call repository,$1) \
		--build-arg MHSERVEREMU_REF=$(or $(MHSERVEREMU_REF),$(call branch,$1)) \
		--build-arg MHSERVEREMU_COMMIT=$(MHSERVEREMU_COMMIT) \
		--build-arg MHSERVEREMU_CLIENT=$(CLIENT) \
		-t $(REPO_NAME)/$(IMAGE_NAME):$1$(CLIENT_SUFFIX) \
		-f Dockerfile .
	$(DOCKER) images $(REPO_NAME)/$(IMAGE_NAME):$1$(CLIENT_SUFFIX)
endif
ifeq ($(do_alpine),true)
	$(DOCKER) build --pull --no-cache \
		--build-arg MHSERVEREMU_REPOSITORY=$(call repository,$1) \
		--build-arg MHSERVEREMU_REF=$(or $(MHSERVEREMU_REF),$(call branch,$1)) \
		--build-arg MHSERVEREMU_COMMIT=$(MHSERVEREMU_COMMIT) \
		--build-arg MHSERVEREMU_CLIENT=$(CLIENT) \
		-t $(REPO_NAME)/$(IMAGE_NAME):$1$(CLIENT_SUFFIX)-alpine \
		-f Dockerfile.alpine .
	$(DOCKER) images $(REPO_NAME)/$(IMAGE_NAME):$1$(CLIENT_SUFFIX)-alpine
endif
endef
$(foreach version,$(VERSIONS),$(eval $(call build-version,$(version))))

unit-test:
	bash test/unit/run.sh && bash test/unit/scripts.sh

game-data-test:
	DOCKER=$(DOCKER) bash test/build/game-data.sh

unit-test-containers:
	DOCKER=$(DOCKER) bash test/unit/run-in-containers.sh

test-prepare:
ifeq ("$(wildcard $(OFFIMG_LOCAL_CLONE))","")
	$(GIT) clone $(OFFIMG_REPO_URL) $(OFFIMG_LOCAL_CLONE)
endif

# Run the official-images test suite against an image.
run-image-tests = $(OFFIMG_LOCAL_CLONE)/test/run.sh -c $(OFFIMG_LOCAL_CLONE)/test/config.sh -c test/mhserveremu-config.sh $(1)

# Checked while parsing, so a missing IMAGE fails before test-prepare clones.
ifneq ($(filter test-image,$(MAKECMDGOALS)),)
ifndef IMAGE
$(error test-image needs IMAGE=<image reference>)
endif
endif

test-image: test-prepare
	$(call run-image-tests,$(IMAGE))

test: $(foreach version,$(VERSIONS),test-$(version))

define test-version
test-$1: test-prepare build-$1
ifeq ($(do_default),true)
	$(call run-image-tests,$(REPO_NAME)/$(IMAGE_NAME):$1$(CLIENT_SUFFIX))
endif
ifeq ($(do_alpine),true)
	$(call run-image-tests,$(REPO_NAME)/$(IMAGE_NAME):$1$(CLIENT_SUFFIX)-alpine)
endif
endef
$(foreach version,$(VERSIONS),$(eval $(call test-version,$(version))))

.PHONY: build all test-prepare test test-image unit-test unit-test-containers game-data-test \
		$(foreach version,$(VERSIONS),build-$(version)) \
		$(foreach version,$(VERSIONS),test-$(version)) \
