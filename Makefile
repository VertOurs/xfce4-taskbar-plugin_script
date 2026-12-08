# SPDX-License-Identifier: GPL-3.0-or-later
#
# Developer entry points. CI runs the same targets (.github/workflows/ci.yml).

SHELL_FILES := install.sh script.sh $(wildcard lib/*.sh lib/backends/*.sh) \
	tests/integration/run.sh tests/unit/test_helper.bash
BATS_FILES := $(wildcard tests/unit/*.bats)

# make test-integration IMAGE=fedora:45 EXPECT=repo [ARGS="--method source"] [AS_USER=1]
IMAGE ?= ubuntu:26.04
EXPECT ?= repo
ARGS ?=
AS_USER ?= 0

.PHONY: all check lint test test-integration

all: check

check: lint test

lint:
	shellcheck -x $(SHELL_FILES) $(BATS_FILES)
	shfmt -d $(SHELL_FILES) $(BATS_FILES)

test:
	bats tests/unit

# Runs the real installer in a throwaway container, as root (or as a user
# with sudo when AS_USER=1): needs Docker
# (or Podman with DOCKER=podman) and network access to the distribution's
# mirrors and to the upstream git repository.
DOCKER ?= docker
test-integration:
	$(DOCKER) run --rm -e AS_USER="$(AS_USER)" -v "$(CURDIR):/src:ro" "$(IMAGE)" \
		bash /src/tests/integration/run.sh "$(EXPECT)" $(ARGS)
