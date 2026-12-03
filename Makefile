# Quest Log Router development commands. Run from the addon folder; see docs/development.md.
.PHONY: check lint test package hooks

check: lint test

lint:
	luacheck -q .

test:
	./tests/run.sh

# Builds the release ZIP into .release/ with the BigWigs packager, without uploading anything.
# Needs bash, git and curl; fetches the packager script on first use.
# Keep PACKAGER_VERSION in step with BigWigsMods/packager in .github/workflows (Dependabot bumps those).
PACKAGER_VERSION = v2.7.0
PACKAGER = .packager/release-$(PACKAGER_VERSION).sh
package:
	@mkdir -p .packager
	@test -f $(PACKAGER) || { curl -fsSL -o $(PACKAGER).part \
		https://raw.githubusercontent.com/BigWigsMods/packager/$(PACKAGER_VERSION)/release.sh \
		&& mv $(PACKAGER).part $(PACKAGER); } || { rm -f $(PACKAGER).part; exit 1; }
	bash $(PACKAGER) -d

hooks:
	sh tools/install-hooks.sh
