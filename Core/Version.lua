-- Quest Log Router: the version you're running, for debug snapshots, logs and error reports, so a report can
-- be matched to the code it came from (and to whether it's fixed since).
-- A release has its version and commit stamped in by the packager; a development copy says which
-- commit it's at (Core/DevBuild.lua).
local _, ns = ...

local function stamped(s)
    if type(s) ~= "string" or s == "" or s:sub(1, 1) == "@" then return nil end
    return s
end

local version = stamped("@project-version@")
local hash = stamped("@project-abbreviated-hash@")
local dev = ns.DEV_BUILD

if version then
    ns.VERSION = version .. (hash and (" (" .. hash .. ")") or "")
elseif dev then
    ns.VERSION = "dev " .. dev.hash .. (dev.date and (" " .. dev.date) or "") .. (dev.dirty and " +local changes" or "")
else
    ns.VERSION = "dev (unknown commit)"
end
