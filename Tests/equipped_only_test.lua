-- QOL-2 -- "Equipped Weapons Only": matching equipped weapons to skills, then the option from the
-- right-click menu to the bar and the tooltip, against a fake Classic Era client.
-- Run from project root: lua Tests/equipped_only_test.lua

local H = dofile("Tools/HonourBound/harness.lua")
local Engine = dofile("WeaponJourneyEngine.lua")
H.start("Equipped Weapons Only")

-- ── Matching weapon types to skills ──────────────────────────────────────────

local function known(...)
    local skills = {}
    for i, name in ipairs({ ... }) do skills[i] = { name = name, rank = 1, maxRank = 5, isWeapon = true } end
    return skills
end
local function matched(skills, equipped)
    local set = Engine.EquippedSkillNames(skills, equipped)
    if not set then return nil end
    local names = {}
    for name in pairs(set) do names[#names + 1] = name end
    table.sort(names)
    return table.concat(names, ",")
end

local all = known("Swords", "Two-Handed Swords", "Bows", "Crossbows", "Unarmed", "Defense")
H.eq(matched(all, { { "One-Handed Swords" } }), "Swords", "a one-handed type matches the shorter skill name")
H.eq(matched(all, { { "Two-Handed Swords" } }), "Two-Handed Swords", "an exact name beats a partial one")
H.eq(matched(all, { { "Crossbows" }, { "One-Handed Swords" } }), "Crossbows,Swords", "one skill per weapon")
H.eq(matched(all, { { "Fist Weapons", "Unarmed" } }), "Unarmed", "the second name is tried when the first misses")
H.eq(matched(known("Schwerter", "Zweihandschwerter"), { { "Einhandschwerter" } }), "Schwerter",
    "works on a non-English client, whatever the letter case")
H.eq(matched(all, {}), "", "nothing that uses a skill -> an empty set")
H.eq(matched(all, { { "One-Handed Swords" }, { "Wands" } }), nil, "an unmatched weapon -> nil, so nothing is hidden")
H.eq(matched({ { name = "Swords", rank = 1, maxRank = 5, isWeapon = false } }, { { "Swords" } }), nil,
    "only weapon skills are matched")

-- ── The fake client ──────────────────────────────────────────────────────────

local stubbed = {}
local function stub(name, value)
    stubbed[#stubbed + 1] = { name = name, old = rawget(_G, name) }
    rawset(_G, name, value)
end

local lines = {
    { "Weapon Skills", header = true },
    { "Axes", 60, 95 }, { "Bows", 40, 95 }, { "Defense", 90, 95 }, { "Swords", 95, 95 }, { "Unarmed", 5, 95 },
}
-- item ID -> class, subclass
local SWORD, AXE, BOW, SHIELD, ROD, STAFF = 1, 2, 3, 4, 5, 6
local items = {
    [SWORD] = { 2, 7 }, [AXE] = { 2, 0 }, [BOW] = { 2, 2 }, [SHIELD] = { 4, 6 }, [ROD] = { 2, 20 }, [STAFF] = { 2, 10 },
}
local typeNames = {
    [0] = "One-Handed Axes", [2] = "Bows", [7] = "One-Handed Swords", [10] = "Staves",
    [13] = "Fist Weapons", [20] = "Fishing Poles",
}
local worn = {}
local onEvent, feed
local registered, checkboxes = {}, {}

stub("tinsert", table.insert)
stub("StaticPopupDialogs", {})
stub("PlaySound", function() end)
stub("C_SkillInfo", nil)
stub("C_Item", nil)
stub("C_Spell", nil)
stub("WeaponJourneyDB", nil)
stub("CreateFrame", function()
    return {
        RegisterEvent = function(_, event) registered[event] = true end,
        SetScript = function(_, _, handler) onEvent = handler end,
    }
end)
stub("LibStub", function(lib)
    if lib ~= "LibDataBroker-1.1" then return nil end
    return { NewDataObject = function(_, name, obj) if name == "WeaponJourney" then feed = obj end; return obj end }
end)
stub("GetNumSkillLines", function() return #lines end)
stub("GetSkillLineInfo", function(i)
    local line = lines[i]
    if line.header then return line[1], 1, 1, 0, 0, 0, 0 end
    return line[1], nil, nil, line[2], 0, 0, line[3]
end)
stub("ExpandSkillHeader", function() end)
stub("CollapseSkillHeader", function() end)
stub("GetInventoryItemID", function(_, slot) return worn[slot] end)
stub("GetItemInfoInstant", function(id) return id, "", "", "", 0, items[id][1], items[id][2] end)
stub("GetItemSubClassInfo", function(class, sub) return class == 2 and typeNames[sub] or nil end)
stub("GetSpellInfo", function(id) return id == 203 and "Unarmed" or nil end)
stub("MenuUtil", {
    CreateContextMenu = function(frame, build)
        build(frame, {
            CreateTitle = function() end,
            CreateDivider = function() end,
            CreateButton = function() return { CreateCheckbox = function() end, CreateRadio = function() end } end,
            CreateCheckbox = function(_, label, isChecked, onToggle)
                checkboxes[label] = { isChecked = isChecked, toggle = onToggle }
            end,
        })
    end,
})

for _, file in ipairs({ "WeaponJourneyEngine.lua", "WeaponJourneyDB.lua", "WeaponJourney.lua" }) do dofile(file) end

-- The skills in `text`, in client order.
local function listed(text)
    local names = {}
    for i = 2, #lines do
        if text:find(lines[i][1] .. ": ", 1, true) then names[#names + 1] = lines[i][1] end
    end
    return table.concat(names, ",")
end
local function tooltip()
    local shown = {}
    feed.OnTooltipShow({ AddLine = function(_, line) shown[#shown + 1] = line end })
    return table.concat(shown, "\n")
end
local function equip(main, off, ranged)
    worn = { [16] = main, [17] = off, [18] = ranged }
    onEvent(nil, "PLAYER_EQUIPMENT_CHANGED")
end
local EVERYTHING = "Axes,Bows,Defense,Swords,Unarmed"

-- ── Off by default ───────────────────────────────────────────────────────────

worn = { [16] = SWORD, [17] = SHIELD, [18] = BOW }
onEvent(nil, "PLAYER_ENTERING_WORLD")
feed.OnClick({}, "RightButton")
local option = checkboxes["Equipped Weapons Only"]
H.ok(option ~= nil, "the right-click menu offers Equipped Weapons Only")
H.eq(option.isChecked(), false, "it starts unchecked")
H.eq(listed(feed.text), EVERYTHING, "off: the bar lists every skill")

-- ── On ───────────────────────────────────────────────────────────────────────

option.toggle()
H.eq(option.isChecked(), true, "the menu shows it checked")
H.eq(listed(feed.text), "Bows,Swords", "on: main hand and ranged; the shield adds nothing")
H.eq(listed(tooltip()), EVERYTHING, "on: the tooltip keeps everything")

H.ok(registered["PLAYER_EQUIPMENT_CHANGED"], "the addon listens for weapon swaps")
equip(SWORD, AXE)
H.eq(listed(feed.text), "Axes,Swords", "a swap repaints at once: both hands")
equip(nil, nil, BOW)
H.eq(listed(feed.text), "Bows,Unarmed", "an empty main hand counts as Unarmed")
equip(ROD, nil, BOW)
H.eq(listed(feed.text), "Bows", "a fishing pole uses no weapon skill")
equip(STAFF)
H.eq(listed(feed.text), EVERYTHING, "a weapon with no matching skill: show everything rather than hide the wrong one")

equip(SWORD, nil, BOW)
checkboxes["Hide Maxed Skills"].toggle()
H.eq(listed(feed.text), "Bows", "combines with Hide Maxed Skills")
checkboxes["Hide Maxed Skills"].toggle()

onEvent(nil, "PLAYER_ENTERING_WORLD")
H.eq(listed(feed.text), "Bows,Swords", "the choice survives the next login")

-- WoW Forever has these reads only under C_Item and C_Spell.
C_Item = { GetItemInfoInstant = GetItemInfoInstant, GetItemSubClassInfo = GetItemSubClassInfo }
C_Spell = { GetSpellName = GetSpellInfo }
GetItemInfoInstant, GetItemSubClassInfo, GetSpellInfo = nil, nil, nil
equip(nil, AXE)
H.eq(listed(feed.text), "Axes,Unarmed", "reads through C_Item and C_Spell when the old globals are gone")

C_Item, C_Spell = nil, nil
equip(SWORD)
H.eq(listed(feed.text), EVERYTHING, "a client with neither: show everything, no error")

-- ── Off again ────────────────────────────────────────────────────────────────

option.toggle()
H.eq(listed(feed.text), EVERYTHING, "off again: the bar lists every skill")

for i = #stubbed, 1, -1 do rawset(_G, stubbed[i].name, stubbed[i].old) end
H.done()
