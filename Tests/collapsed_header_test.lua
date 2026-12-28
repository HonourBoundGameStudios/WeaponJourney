-- BUG-1 -- Classic Era hides the rows under a collapsed Skills-panel header. With the weapon section
-- collapsed the scan saw no weapon skills and took another category (Defense, languages) for them.
-- Loads the real WeaponJourney.lua against a fake Classic Era client.
-- Run from project root: lua Tests/collapsed_header_test.lua

local H = dofile("Tools/HonourBound/harness.lua")
H.start("Collapsed skill headers (Classic Era)")

-- ── The fake client ──────────────────────────────────────────────────────────

local stubbed = {}
local function stub(name, value)
    stubbed[#stubbed + 1] = { name = name, old = rawget(_G, name) }
    rawset(_G, name, value)
end

local panel = {
    { name = "Professions", rows = { { "Cooking", 50, 75, 1 } } },
    { name = "Weapon Skills", rows = { { "Swords", 71, 95 }, { "Axes", 95, 95 } } },
    { name = "Languages", rows = { { "Language: Common", 300, 300 } } },
}
local onEvent, events = nil, 0

-- What the client lists right now: every header, and the rows of the expanded ones.
local function visible()
    local list = {}
    for _, section in ipairs(panel) do
        list[#list + 1] = { section = section }
        if not section.collapsed then
            for _, row in ipairs(section.rows) do list[#list + 1] = { row = row } end
        end
    end
    return list
end

local function setCollapsed(index, collapsed)
    local entry = visible()[index]
    assert(entry and entry.section, "only a header can be expanded or collapsed")
    if (entry.section.collapsed or false) == collapsed then return end
    entry.section.collapsed = collapsed
    events = events + 1
    assert(events < 100, "SKILL_LINES_CHANGED loops")
    onEvent(nil, "SKILL_LINES_CHANGED") -- the client fires it during the call
end

local feed
stub("tinsert", table.insert)
stub("StaticPopupDialogs", {})
stub("C_SkillInfo", nil)
stub("WeaponJourneyDB", nil)
stub("CreateFrame", function()
    return {
        RegisterEvent = function() end,
        SetScript = function(_, _, handler) onEvent = handler end,
    }
end)
stub("LibStub", function(lib)
    if lib ~= "LibDataBroker-1.1" then return nil end
    return { NewDataObject = function(_, name, obj) if name == "WeaponJourney" then feed = obj end; return obj end }
end)
stub("GetNumSkillLines", function() return #visible() end)
stub("GetSkillLineInfo", function(i)
    local entry = visible()[i]
    if entry.section then return entry.section.name, 1, not entry.section.collapsed and 1 or nil, 0, 0, 0, 0 end
    local row = entry.row
    return row[1], nil, nil, row[2], 0, 0, row[3], row[4]
end)
stub("ExpandSkillHeader", function(i) setCollapsed(i, false) end)
stub("CollapseSkillHeader", function(i) setCollapsed(i, true) end)

for _, file in ipairs({ "WeaponJourneyEngine.lua", "WeaponJourneyDB.lua", "WeaponJourney.lua" }) do dofile(file) end

local function shows(text) return feed.text:find(text, 1, true) ~= nil end

-- ── Everything expanded ──────────────────────────────────────────────────────

onEvent(nil, "PLAYER_ENTERING_WORLD")
H.ok(shows("Swords") and shows("Axes"), "expanded: the weapon skills are listed")
H.eq(events, 0, "expanded: the Skills panel is not touched")

-- ── The player collapses the weapon section ──────────────────────────────────

setCollapsed(3, true)
H.ok(shows("Swords") and shows("Axes"), "collapsed: the weapon skills are still listed")
H.ok(not shows("Language") and not shows("Cooking"), "collapsed: no other category stands in for them")
H.eq(panel[2].collapsed, true, "the section is left collapsed, as the player had it")
H.ok(not panel[1].collapsed and not panel[3].collapsed, "the other sections stay expanded")

-- ── Logging in with every section collapsed ──────────────────────────────────

for _, section in ipairs(panel) do section.collapsed = true end
onEvent(nil, "PLAYER_ENTERING_WORLD")
H.ok(shows("Swords") and shows("Axes"), "all collapsed at login: the weapon skills are listed")
H.ok(panel[1].collapsed and panel[2].collapsed and panel[3].collapsed, "and every section is left collapsed")

-- A real change must still get through once the scan is over.
panel[2].rows[1][2] = 72
onEvent(nil, "SKILL_LINES_CHANGED")
H.ok(shows("72"), "a later skill change still repaints")

for i = #stubbed, 1, -1 do rawset(_G, stubbed[i].name, stubbed[i].old) end
H.done()
