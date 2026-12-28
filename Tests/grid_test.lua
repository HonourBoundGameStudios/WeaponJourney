-- GRID-1 -- the weapon-skill grid feed: one cell (icon + coloured rank) per learned skill.
-- The cells are pure; the feed is checked by loading the real WeaponJourney.lua against a fake client.
-- Run from project root: lua Tests/grid_test.lua

local H = dofile("Tools/HonourBound/harness.lua")
local Engine = dofile("WeaponJourneyEngine.lua")
H.start("Weapon-skill grid")

local function skill(name, rank, maxRank, isWeapon)
    return { name = name, rank = rank, maxRank = maxRank, isWeapon = isWeapon ~= false }
end

-- ── The cells ────────────────────────────────────────────────────────────────

local cells = Engine.GridCells({
    skill("Swords", 71, 100), skill("Axes", 100, 100), skill("Cooking", 50, 75, false),
    skill("Bows", 0, 100), skill("Maces", 95, 100), skill("Daggers", 85, 100),
})
local order = {}
for i, cell in ipairs(cells) do order[i] = cell.key .. "=" .. cell.text end
H.eq(table.concat(order, " "), "Axes=100 Daggers=85 Maces=95 Swords=71",
    "every learned weapon skill, maxed ones too, sorted by name")
H.eq(cells[1].label, "Axes", "the cell carries the full name")
H.eq(cells[1].icon, Engine.IconPath("Axes"), "and the skill's icon")

local function rgb(cell) return ("%.2f %.2f %.2f"):format(cell.r, cell.g, cell.b) end
-- The same colours as the bar text: whatever escape FormatRank opens with.
local function barRgb(rank)
    local r, g, b = Engine.FormatRank(rank, 100):match("^|c%x%x(%x%x)(%x%x)(%x%x)")
    return ("%.2f %.2f %.2f"):format(tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255)
end
H.eq(rgb(cells[1]), barRgb(100), "maxed: the bar's green")
H.eq(rgb(cells[2]), barRgb(85), "85%: the bar's orange")
H.eq(rgb(cells[3]), barRgb(95), "95%: the bar's yellow")
H.eq(rgb(cells[4]), barRgb(71), "71%: the bar's red")
H.eq(#Engine.GridCells({}), 0, "no skills -> no cells")

local unfinished = Engine.GridCells({ skill("Swords", 71, 100), skill("Axes", 100, 100) }, true)
H.eq(#unfinished, 1, "hideMaxed leaves the maxed skill out")
H.eq(unfinished[1].key, "Swords", "and keeps the unfinished one")

-- ── The feed ─────────────────────────────────────────────────────────────────

local stubbed = {}
local function stub(name, value)
    stubbed[#stubbed + 1] = { name = name, old = rawget(_G, name) }
    rawset(_G, name, value)
end

local rows, onEvent = {}, nil
local feeds, writes = {}, 0
stub("tinsert", table.insert)
stub("StaticPopupDialogs", {})
stub("PlaySound", function() end)
stub("WeaponJourneyDB", nil)
stub("C_SkillInfo", { GetSkillLineInfoByID = function(id) return rows[id] end })
stub("CreateFrame", function()
    return { RegisterEvent = function() end, SetScript = function(_, _, handler) onEvent = handler end }
end)
stub("LibStub", function(lib)
    if lib ~= "LibDataBroker-1.1" then return nil end
    return { NewDataObject = function(_, name, fields)
        -- Like the library: a proxy, so every write is seen.
        feeds[name] = setmetatable({}, { __index = fields, __newindex = function(_, key, value)
            if key == "sigilGrid" then writes = writes + 1 end
            fields[key] = value
        end })
        return feeds[name]
    end }
end)
for _, file in ipairs({ "WeaponJourneyEngine.lua", "WeaponJourneyDB.lua", "WeaponJourney.lua" }) do dofile(file) end

local grid = feeds.WeaponJourney_Grid
H.ok(grid ~= nil, "a second feed is published")
H.eq(grid.label, "Weapon Journey Grid", "with a name of its own in display lists")
H.eq(grid.icon, nil, "without an icon, which a display could draw instead of the grid")

onEvent(nil, "PLAYER_ENTERING_WORLD")
H.eq(grid.sigilGrid, nil, "skills not loaded: no grid")
H.eq(grid.text, nil, "and no text")

rows[43] = { name = "Swords", rank = 71, maxRank = 95 }
rows[44] = { name = "Axes", rank = 95, maxRank = 95 }
WeaponJourney_DB.ToggleSkill("Swords")
onEvent(nil, "SKILL_LINES_CHANGED")
H.eq(grid.sigilGrid.version, 1, "contract version")
H.eq(#grid.sigilGrid.cells, 2, "every skill, one taken off the bar too")
H.eq(grid.text, "95 71", "the ranks alone where a display has no grid")

local before, count = grid.sigilGrid, writes
onEvent(nil, "SKILL_LINES_CHANGED")
H.eq(writes, count, "nothing changed: no write, so no repaint")
rows[43].rank = 72
onEvent(nil, "CHAT_MSG_SKILL")
H.ok(grid.sigilGrid ~= before, "a skill-up assigns a fresh table")
H.eq(before.cells[2].text, "71", "and leaves the old one alone")

-- Hide Maxed Skills is the one filter the grid shares with the bar.
WeaponJourney_DB.Set("HideMaxedSkills", true)
WeaponJourney_RefreshButton()
H.eq(#grid.sigilGrid.cells, 1, "Hide Maxed Skills on: the maxed skill leaves the grid")
H.eq(grid.text, "72", "and the text")
rows[43].rank = 95
onEvent(nil, "CHAT_MSG_SKILL")
H.eq(grid.sigilGrid, nil, "every skill maxed: no grid")
WeaponJourney_DB.Set("HideMaxedSkills", false)
WeaponJourney_RefreshButton()
H.eq(#grid.sigilGrid.cells, 2, "switched off: they all return")

local shown = {}
grid.OnTooltipShow({ AddLine = function(_, line) shown[#shown + 1] = line end })
H.ok(table.concat(shown, "\n"):find("Swords", 1, true) ~= nil, "it shows the same tooltip")
H.eq(grid.OnClick, feeds.WeaponJourney.OnClick, "and opens the same menu")

for i = #stubbed, 1, -1 do rawset(_G, stubbed[i].name, stubbed[i].old) end
H.done()
