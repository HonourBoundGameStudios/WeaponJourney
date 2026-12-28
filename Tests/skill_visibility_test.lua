-- QOL-3 -- "Skills on Bar": hiding individual skills, from the right-click submenu to the bar and
-- the tooltip, against a fake Classic Era client.
-- Run from project root: lua Tests/skill_visibility_test.lua

local H = dofile("Tools/HonourBound/harness.lua")
H.start("Skills on Bar (per-skill visibility)")

-- ── The fake client ──────────────────────────────────────────────────────────

local stubbed = {}
local function stub(name, value)
    stubbed[#stubbed + 1] = { name = name, old = rawget(_G, name) }
    rawset(_G, name, value)
end

local header = { "Weapon Skills", header = true }
local axes, bows, swords, wands = { "Axes", 60, 95 }, { "Bows", 95, 95 }, { "Swords", 71, 95 }, { "Wands", 0, 95 }
local lines = { header, axes, bows, swords, wands }
local onEvent, feed
local topLevel, submenus

stub("tinsert", table.insert)
stub("StaticPopupDialogs", {})
stub("PlaySound", function() end)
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
stub("GetNumSkillLines", function() return #lines end)
stub("GetSkillLineInfo", function(i)
    local line = lines[i]
    if line.header then return line[1], 1, 1, 0, 0, 0, 0 end
    return line[1], nil, nil, line[2], 0, 0, line[3]
end)
stub("ExpandSkillHeader", function() end)
stub("CollapseSkillHeader", function() end)

-- A menu level: records its checkboxes in order; CreateButton returns the level under it.
local function menuLevel()
    local level = { order = {}, boxes = {} }
    function level.CreateTitle() end
    function level.CreateDivider() end
    function level.CreateRadio() end
    function level.CreateCheckbox(_, label, isChecked, onToggle)
        level.order[#level.order + 1] = label
        level.boxes[label] = { isChecked = isChecked, toggle = onToggle }
    end
    function level.CreateButton(_, label)
        submenus[label] = menuLevel()
        return submenus[label]
    end
    return level
end
stub("MenuUtil", {
    CreateContextMenu = function(frame, build)
        submenus = {}
        topLevel = menuLevel()
        build(frame, topLevel)
    end,
})

for _, file in ipairs({ "WeaponJourneyEngine.lua", "WeaponJourneyDB.lua", "WeaponJourney.lua" }) do dofile(file) end

-- The skills in `text`, in client order.
local function listed(text)
    local names = {}
    for _, line in ipairs(lines) do
        if text:find(line[1] .. ": ", 1, true) then names[#names + 1] = line[1] end
    end
    return table.concat(names, ",")
end
local function tooltip()
    local shown = {}
    feed.OnTooltipShow({ AddLine = function(_, line) shown[#shown + 1] = line end })
    return table.concat(shown, "\n")
end
local function openSubmenu()
    feed.OnClick({}, "RightButton")
    return submenus["Skills on Bar"]
end

-- ── Everything is shown by default ───────────────────────────────────────────

onEvent(nil, "PLAYER_ENTERING_WORLD")
local menu = openSubmenu()
H.ok(menu ~= nil, "the right-click menu offers a Skills on Bar submenu")
menu = menu or menuLevel()
H.eq(table.concat(menu.order, ","), "Axes,Bows,Swords", "one checkbox per learned weapon skill, in the bar's order")
H.eq(menu.boxes.Axes and menu.boxes.Axes.isChecked(), true, "each starts checked")
H.eq(listed(feed.text), "Axes,Bows,Swords", "the bar lists every skill")

-- ── Hiding ───────────────────────────────────────────────────────────────────

if menu.boxes.Axes then menu.boxes.Axes.toggle() end
H.eq(menu.boxes.Axes and menu.boxes.Axes.isChecked(), false, "the submenu shows it unchecked")
H.eq(menu.boxes.Swords and menu.boxes.Swords.isChecked(), true, "the others stay checked")
H.eq(listed(feed.text), "Bows,Swords", "the skill leaves the bar at once")
H.eq(listed(tooltip()), "Axes,Bows,Swords", "the tooltip keeps everything")
H.eq(table.concat((openSubmenu() or menu).order, ","), "Axes,Bows,Swords",
    "a hidden skill stays in the submenu, so it can be brought back")

topLevel.boxes["Hide Maxed Skills"].toggle()
H.eq(listed(feed.text), "Swords", "combines with Hide Maxed Skills")
topLevel.boxes["Hide Maxed Skills"].toggle()

onEvent(nil, "PLAYER_ENTERING_WORLD")
H.eq(listed(feed.text), "Bows,Swords", "the choice survives the next login")

-- ── Showing again ────────────────────────────────────────────────────────────

menu = openSubmenu() or menu
if menu.boxes.Axes then menu.boxes.Axes.toggle() end
H.eq(listed(feed.text), "Axes,Bows,Swords", "checked again: it returns to the bar")

-- ── No skills loaded ─────────────────────────────────────────────────────────

lines = { header }
onEvent(nil, "SKILL_LINES_CHANGED")
H.eq(openSubmenu(), nil, "no weapon skills: no empty submenu")

for i = #stubbed, 1, -1 do rawset(_G, stubbed[i].name, stubbed[i].old) end
H.done()
