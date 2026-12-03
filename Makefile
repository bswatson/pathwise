# Pathwise development commands. Run from the addon folder; see docs/development.md.
.PHONY: check lint test package hooks

check: lint test

lint:
	luacheck -q .

test:
	./tests/run.sh

# Builds the release ZIP into .release/ with the BigWigs packager, without uploading anything.
# Needs bash, git and curl; fetches the packager script on first use.
PACKAGER = .packager/release.sh
package:
	@mkdir -p .packager
	@test -f $(PACKAGER) || curl -fsSL -o $(PACKAGER) https://raw.githubusercontent.com/BigWigsMods/packager/v2.7.0/release.sh
	bash $(PACKAGER) -d

hooks:
	sh tools/install-hooks.sh
