-- Quest Log Router: which commit a development copy was built from. Rewritten by the git hooks in tools/
-- (install them with tools/install-hooks.sh); git is told to ignore the local changes. Releases
-- don't use it: the packager stamps the version into Core/Version.lua instead.
local _, ns = ...
ns.DEV_BUILD = nil
