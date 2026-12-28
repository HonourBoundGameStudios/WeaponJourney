-- QOL-1 -- "Hide Maxed Skills" from the right-click menu to the bar and the tooltip.
-- Loads the real WeaponJourney.lua against a fake Classic Era client.
-- Run from project root: lua Tests/hide_maxed_test.lua

local H = dofile("Tools/HonourBound/harness.lua")
H.start("Hide Maxed Skills (menu to bar)")

-- ── The fake client ──────────────────────────────────────────────────────────

local stubbed = {}
local function stub(name, value)
    stubbed[#stubbed + 1] = { name = name, old = rawget(_G, name) }
    rawset(_G, name, value)
end

local swords, axes = { "Swords", 71, 95 }, { "Axes", 95, 95 }
local lines = { { "Weapon Skills", header = true }, swords, axes }
local onEvent, feed
local checkboxes = {}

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

H.eq(feed.label, "Weapon Journey", "display add-on lists show the addon's name")

local function bar(text) return feed.text:find(text, 1, true) ~= nil end
local function tooltip(text)
    local shown = {}
    feed.OnTooltipShow({ AddLine = function(_, line) shown[#shown + 1] = line end })
    return table.concat(shown, "\n"):find(text, 1, true) ~= nil
end

-- ── Off by default ───────────────────────────────────────────────────────────

onEvent(nil, "PLAYER_ENTERING_WORLD")
feed.OnClick({}, "RightButton")
local option = checkboxes["Hide Maxed Skills"]
H.ok(option ~= nil, "the right-click menu offers Hide Maxed Skills")
H.eq(option.isChecked(), false, "it starts unchecked")
H.ok(bar("Swords") and bar("Axes"), "off: the bar lists every skill")

-- ── On ───────────────────────────────────────────────────────────────────────

option.toggle()
H.eq(option.isChecked(), true, "the menu shows it checked")
H.ok(bar("Swords") and not bar("Axes"), "on: the maxed skill leaves the bar at once")
H.ok(tooltip("Swords") and tooltip("Axes"), "on: the tooltip keeps everything")

-- The cap is level x 5, so a level-up makes a maxed skill trainable again.
swords[3], axes[3] = 100, 100
onEvent(nil, "PLAYER_LEVEL_UP")
H.ok(bar("Axes"), "a level-up raises the cap: the skill returns to the bar")

axes[2] = 100
onEvent(nil, "CHAT_MSG_SKILL")
H.ok(not bar("Axes"), "maxed again: it leaves the bar")

onEvent(nil, "PLAYER_ENTERING_WORLD")
H.ok(not bar("Axes"), "the choice survives the next login")

-- ── Off again ────────────────────────────────────────────────────────────────

option.toggle()
H.ok(bar("Swords") and bar("Axes"), "off again: the bar lists every skill")

for i = #stubbed, 1, -1 do rawset(_G, stubbed[i].name, stubbed[i].old) end
H.done()
