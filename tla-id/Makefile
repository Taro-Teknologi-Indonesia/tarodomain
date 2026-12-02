# Model-check the TLA-ID models in this folder. Run `make help` for the targets,
# and see README.md for the naming rule and how to read a counterexample.

# Pinned toolchain. To move a pin, change the version and its sha256 together:
# each tool is saved under a name that carries its version, so a new pin downloads afresh.
#   TLA-ID compiler: tlaid/tlaid.py from github.com/Taro-Teknologi-Indonesia/start-tla
#   TLC: tla2tools.jar from github.com/tlaplus/tlaplus. v1.7.4 is the last stable release;
#        v1.8.0 is a pre-release whose jar is replaced in place, so it cannot be pinned.
TLAID_REV    := 8446ce1101a39797f23abc3fdb71e855ea04dcc0
TLAID_SHA256 := 22ff93bbe29672b640060354892a3d30d472fac739a71b21c55377745d4f2469
TLAID_URL    := https://raw.githubusercontent.com/Taro-Teknologi-Indonesia/start-tla/$(TLAID_REV)/tlaid/tlaid.py
TLC_VERSION  := 1.7.4
TLC_SHA256   := 936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88
TLC_URL      := https://github.com/tlaplus/tlaplus/releases/download/v$(TLC_VERSION)/tla2tools.jar

TLAID := $(abspath tools/tlaid-$(TLAID_REV).py)
JAR   := $(abspath tools/tla2tools-$(TLC_VERSION).jar)

# MODEL: one model or a space-separated list (default: every *.tlaid here).
# WORKERS=1 and a fixed fingerprint function (-fp 1) make TLC print the same
# counterexample on every run.
MODEL     ?=
WORKERS   ?= 1
TLC_FLAGS ?= -fp 1

.DEFAULT_GOAL := help
.PHONY: help cek urai tools java clean distclean

help: ## Show this help
	@awk 'BEGIN{FS=":.*## "} /^[a-z]+:.*## /{printf "  \033[36m%-10s\033[0m %s\n",$$1,$$2}' $(MAKEFILE_LIST)
	@echo "\nVariables: MODEL=<Name ...> (default: every model), WORKERS=<n|auto> (default 1), TLC_FLAGS (default -fp 1)"

cek: tools ## Check every model's configs: X.cfgid must pass, X_bug.cfgid must find a counterexample
	@TLAID="$(TLAID)" TLA_JAR="$(JAR)" MODEL="$(MODEL)" WORKERS="$(WORKERS)" TLC_FLAGS="$(TLC_FLAGS)" sh ./cek.sh

urai: tools ## Parse one model with SANY, no model checking: make urai MODEL=Name
	@test -n "$(MODEL)" || { echo "Usage: make urai MODEL=Name"; exit 2; }
	@TLA_JAR="$(JAR)" python3 -I "$(TLAID)" urai $(MODEL).tlaid

tools: java $(TLAID) $(JAR) ## Download the pinned TLA-ID compiler and TLC, and check their sha256

java:
	@command -v java >/dev/null || { echo "Java 11+ is required (macOS: brew install --cask temurin)"; exit 1; }
	@command -v python3 >/dev/null || { echo "Python 3.8+ is required"; exit 1; }

# $(call fetch,URL,SHA256): download URL to $@, and keep it only if its sha256 matches.
define fetch
	@mkdir -p $(dir $@)
	curl -fsSL -o $@.part $(1)
	@echo "$(2)  $@.part" | shasum -a 256 -c - >/dev/null || { echo "$@: sha256 does not match the pin $(2)"; rm -f $@.part; exit 1; }
	@mv $@.part $@
endef

$(TLAID):
	$(call fetch,$(TLAID_URL),$(TLAID_SHA256))

$(JAR):
	$(call fetch,$(TLC_URL),$(TLC_SHA256))

clean: ## Remove the transpiled TLA+, TLC state and logs
	rm -rf .tlaid-out .out

distclean: clean ## Also remove the downloaded tools
	rm -rf tools
