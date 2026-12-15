APP_NAME    := FinderJump
BUNDLE_ID   := com.trakw.finderjump
CONFIG      := release
ARCH_FLAGS  := --arch arm64 --arch x86_64
SWIFT_BUILD := swift build -c $(CONFIG) $(ARCH_FLAGS)

BUILD_DIR   := .build
APP_DIR     := $(BUILD_DIR)/$(APP_NAME).app
CONTENTS    := $(APP_DIR)/Contents
ICON_CATALOG ?=
DIST_DIR    := dist
STAGING_DIR := $(BUILD_DIR)/dmg-staging

# Version comes from the latest git tag (v1.2.3 → 1.2.3) so releases and the
# bundle can never disagree. Info.plist in Resources/ keeps a placeholder; the
# real values are stamped into the copy inside the bundle.
GIT_TAG := $(shell git describe --tags --abbrev=0 2>/dev/null)
VERSION := $(patsubst v%,%,$(if $(GIT_TAG),$(GIT_TAG),0.0.0-dev))
BUILD_NUMBER := $(shell git rev-list --count HEAD 2>/dev/null || echo 0)

# Ad-hoc signing gives the bundle a new code identity on every rebuild, so macOS
# drops it from the Accessibility list each time. If the stable self-signed
# "FinderJump Dev" identity exists in the keychain, use it — its designated
# requirement pins the certificate leaf instead of the cdhash, so the TCC grant
# survives rebuilds. Falls back to ad-hoc, and can be forced with:
#   make CODESIGN_ID=- run
# See README.md → "Ad-hoc signing and TCC" for how to create the certificate.
DEV_IDENTITY := FinderJump Dev
CODESIGN_ID  := $(shell security find-identity -p codesigning 2>/dev/null \
                  | grep -q "$(DEV_IDENTITY)" && echo "$(DEV_IDENTITY)" || echo "-")

DMG := $(DIST_DIR)/$(APP_NAME)-$(VERSION).dmg

.PHONY: all build bundle sign run stop logs version dmg dmg-split preflight release clean reset-tcc

all: sign

version:
	@echo "$(VERSION) (build $(BUILD_NUMBER))"

build:
	$(SWIFT_BUILD)

bundle: build
	@BIN_DIR="$$($(SWIFT_BUILD) --show-bin-path)"; \
	rm -rf "$(APP_DIR)"; \
	mkdir -p "$(CONTENTS)/MacOS" "$(CONTENTS)/Resources"; \
	cp "$$BIN_DIR/$(APP_NAME)" "$(CONTENTS)/MacOS/$(APP_NAME)"; \
	cp Resources/FinderJump.icns LICENSE "$(CONTENTS)/Resources/"; \
	cp Resources/Info.plist "$(CONTENTS)/Info.plist"; \
	if [ -n "$(ICON_CATALOG)" ]; then \
	  cp "$(ICON_CATALOG)" "$(CONTENTS)/Resources/Assets.car" && \
	  /usr/libexec/PlistBuddy -c "Add :CFBundleIconName string FinderJump" "$(CONTENTS)/Info.plist" || exit 1; \
	fi; \
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" "$(CONTENTS)/Info.plist"; \
	/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(BUILD_NUMBER)" "$(CONTENTS)/Info.plist"; \
	printf 'APPL????' > "$(CONTENTS)/PkgInfo"; \
	echo "bundled → $(APP_DIR)  (version $(VERSION), build $(BUILD_NUMBER))"; \
	lipo -archs "$(CONTENTS)/MacOS/$(APP_NAME)"

sign: bundle
	@codesign --force --sign "$(CODESIGN_ID)" --identifier "$(BUNDLE_ID)" "$(APP_DIR)"
	@codesign --verify --verbose=2 "$(APP_DIR)"

# A drag-to-Applications disk image. `ditto` rather than `cp -R`, because it is
# the only copy that reliably preserves the extended attributes a code signature
# lives in — a cp'd bundle can arrive with a broken signature.
dmg: sign
	@rm -rf "$(STAGING_DIR)" "$(DMG)"
	@mkdir -p "$(STAGING_DIR)" "$(DIST_DIR)"
	@ditto "$(APP_DIR)" "$(STAGING_DIR)/$(APP_NAME).app"
	@ln -s /Applications "$(STAGING_DIR)/Applications"
	@hdiutil create -volname "$(APP_NAME) $(VERSION)" -srcfolder "$(STAGING_DIR)" \
		-ov -format UDZO -quiet "$(DMG)"
	@rm -rf "$(STAGING_DIR)"
	@echo "dmg → $(DMG)"
	@codesign --verify --verbose=1 "$(APP_DIR)" 2>&1 | sed 's/^/  /'
	@shasum -a 256 "$(DMG)"

# Ship two architecture-specific installers from the same universal build.
dmg-split: sign
	@sh scripts/package-dmgs.sh "$(APP_DIR)" "$(DIST_DIR)" "$(VERSION)" "$(CODESIGN_ID)"

# Repository-state checks. Run before building so a bad release fails in a
# second rather than after a full universal build.
preflight:
	@set -e; \
	echo "── preflight ──────────────────────────────────────────"; \
	if [ "$(CODESIGN_ID)" = "-" ]; then \
	  echo "  FAIL  ad-hoc signature."; \
	  echo "        An ad-hoc identity changes on every build, so everyone who"; \
	  echo "        installs the update would have to grant Accessibility again."; \
	  echo "        Create the '$(DEV_IDENTITY)' certificate — see README.md."; \
	  exit 1; \
	fi; \
	echo "  ok    signing identity: $(CODESIGN_ID)"; \
	if ! git describe --exact-match --tags HEAD >/dev/null 2>&1; then \
	  echo "  FAIL  HEAD is not tagged — the build would ship as version $(VERSION)."; \
	  echo "        git tag -a vX.Y.Z -m 'vX.Y.Z'"; \
	  exit 1; \
	fi; \
	echo "  ok    HEAD is tagged v$(VERSION)"; \
	if ! git diff --quiet HEAD --; then \
	  echo "  FAIL  uncommitted changes — the release would not match any commit."; \
	  exit 1; \
	fi; \
	echo "  ok    working tree clean"

# Everything that has to be true before a disk image goes to other people.
release: preflight dmg
	@set -e; \
	echo "── release checks ─────────────────────────────────────"; \
	if ! codesign -d -r- "$(APP_DIR)" 2>&1 | grep -q 'certificate leaf'; then \
	  echo "  FAIL  designated requirement does not pin a certificate."; \
	  codesign -d -r- "$(APP_DIR)" 2>&1 | grep designated; \
	  exit 1; \
	fi; \
	echo "  ok    designated requirement pins the certificate leaf"; \
	ARCHS="$$(lipo -archs '$(CONTENTS)/MacOS/$(APP_NAME)')"; \
	case "$$ARCHS" in *arm64*) ;; *) echo "  FAIL  no arm64 slice"; exit 1;; esac; \
	case "$$ARCHS" in *x86_64*) ;; *) echo "  FAIL  no x86_64 slice"; exit 1;; esac; \
	echo "  ok    universal ($$ARCHS)"; \
	STAMPED="$$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' '$(CONTENTS)/Info.plist')"; \
	if [ "$$STAMPED" != "$(VERSION)" ]; then \
	  echo "  FAIL  bundle says $$STAMPED but the tag says $(VERSION)"; exit 1; \
	fi; \
	echo "  ok    bundle version matches the tag ($$STAMPED)"; \
	echo "───────────────────────────────────────────────────────"; \
	echo; \
	echo "  $(DMG)"; \
	shasum -a 256 "$(DMG)" | awk '{print "  sha256  " $$1}'; \
	echo; \
	echo "  Next: gh release create v$(VERSION) $(DMG) --notes-file ..."

run: stop sign
	open "$(APP_DIR)"

stop:
	@pkill -x "$(APP_NAME)" 2>/dev/null || true

# A bundled LSUIElement app has no terminal to print to; watch os_log instead.
logs:
	/usr/bin/log stream --style compact --predicate 'subsystem == "$(BUNDLE_ID)"'

clean:
	rm -rf $(BUILD_DIR)

# Ad-hoc signed builds get a fresh code identity every rebuild, so macOS ends up
# with stale entries in the privacy panes. Wipe them and re-grant.
reset-tcc:
	-tccutil reset Accessibility $(BUNDLE_ID)
	-tccutil reset AppleEvents $(BUNDLE_ID)
