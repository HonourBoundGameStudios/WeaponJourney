-- The .toc and the files it loads: every listed file exists and compiles, and every module at the
-- project root is listed (an unlisted module silently never loads).
-- Usage: lua Tests/toc_test.lua   (from the project root)
local H = dofile("Tools/HonourBound/harness.lua")
local Toc = dofile("Tools/HonourBound/toc.lua")

H.start("WeaponJourney.toc")
local f = assert(io.open("WeaponJourney.toc", "rb"))
local text = f:read("*a")
local parsed = Toc.parse(text)
f:close()
Toc.check(H, parsed, "WeaponJourney.toc")

-- One build serves both clients.
local interfaces = {}
for value in (text:match("## Interface:([^\r\n]*)") or ""):gmatch("%d+") do interfaces[value] = true end
H.ok(interfaces["11509"], "Classic Era (11509) is listed")
H.ok(interfaces["16001"], "WoW Forever (16001) is listed")

H.done()
