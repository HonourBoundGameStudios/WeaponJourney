---@diagnostic disable: duplicate-set-field

-- **************************************************************************
-- * WeaponJourney.lua
-- *
-- * Weapon Journey (formerly TitanWeaponSkills)
-- * @Description: Tracks the player's weapon skills on any LibDataBroker display
-- * @Author: Honour Bound Game Studios Inc.
-- **************************************************************************
--
-- Hosting (WJ-4): no Titan Panel dependency. This file publishes a
-- LibDataBroker data object ("WeaponJourney"); any LDB display hosts it --
-- Titan Panel through its own LDB bridge, Bazooka, ElvUI DataTexts -- with a
-- LibDBIcon minimap button as the fallback for players running no bar at all.
-- Nothing here may branch on which display is hosting us.
--
-- Layering: WeaponJourneyEngine owns the formatting (pure, tested offline),
-- WeaponJourneyDB owns the settings, and this file is the client wiring --
-- scanning skill lines, events, the menu, and the data object.

-- ******************************** Constants *******************************
local Engine = WeaponJourney_Engine
local DB = WeaponJourney_DB
local Colors = Engine.COLORS

-- The Titan plugin id these settings used to live under; kept only so the
-- one-time migration in DB.MigrateFromTitan can find them.
local TITAN_PLUGIN_ID = "WeaponSkills"

-- Single source of truth: read the version straight from the .toc so the About
-- dialog can never drift from the packaged version.
local GetMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
local VERSION = (GetMeta and GetMeta("WeaponJourney", "Version")) or "dev"

local LDB_NAME = "WeaponJourney"
local ADDON_ICON = "Interface\\Icons\\INV_Sword_27"

-- ******************************** Debugging *******************************
-- Titan_Debug is gone with the dependency. Same shape, ours: flip a topic to
-- true and /reload to get output.
local Debug = { Events = false, Flow = false }
local function DebugOut(topic, msg)
    if Debug[topic] then
        print("|cff33ff99WeaponJourney|r [" .. topic .. "] " .. tostring(msg))
    end
end

-- ******************************** Locale-independent detection (LOC-1) *******************************
-- Classic Era only. Cleared when the skill lines change; the next ReadWeaponSkills rebuilds it.
local weaponSkillNameCache = nil

-- ******************************** About dialog *******************************
-- StaticPopup with a focused, pre-selected editbox so the player can Ctrl-C the
-- studio link (WoW can't open an external browser). preferredIndex = 3 avoids taint.
local HBGS_URL = "https://store.steampowered.com/curator/44062210-Honour-Bound-Game-Studios/"
StaticPopupDialogs["WEAPONJOURNEY_ABOUT"] = {
    text = "Honour Bound Game Studios\nWeapon Journey v" .. VERSION
        .. "\n\nSelect and copy the link below (Ctrl-C):",
    button1 = OKAY,
    hasEditBox = true,
    editBoxWidth = 350,
    OnShow = function(self)
        local editBox = self.editBox or (self.GetEditBox and self:GetEditBox())
        editBox:SetText(HBGS_URL)
        editBox:HighlightText()
        editBox:SetFocus()
    end,
    EditBoxOnEnterPressed = function(self) self:GetParent():Hide() end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- ******************************** Collapsed headers *******************************
-- The client does not list the skills under a collapsed Skills-panel header, so
-- those headers are opened for the scan and closed again after it (BUG-1).
-- Both calls fire SKILL_LINES_CHANGED before they return; while changingHeaders is
-- set the event handler ignores it, or every scan would start another.
local changingHeaders = false

---local Open every collapsed header.
---@return table|nil opened set of header names, nil when none was collapsed
local function ExpandCollapsedHeaders()
    if not (ExpandSkillHeader and CollapseSkillHeader) then return nil end
    local opened = nil
    changingHeaders = true
    for i = GetNumSkillLines(), 1, -1 do -- last to first: opening one moves the rows after it
        local name, isHdr, isExpanded = GetSkillLineInfo(i)
        if isHdr and not isExpanded then
            opened = opened or {}
            opened[name] = true
            ExpandSkillHeader(i)
        end
    end
    changingHeaders = false
    return opened
end

---local Close the headers ExpandCollapsedHeaders opened.
---@param opened table set of header names
local function CollapseHeaders(opened)
    changingHeaders = true
    for i = GetNumSkillLines(), 1, -1 do
        local name, isHdr = GetSkillLineInfo(i)
        if isHdr and opened[name] then CollapseSkillHeader(i) end
    end
    changingHeaders = false
end

-- ******************************** ScanSkillLines *******************************
---local Read every skill line out of the client into a plain array the engine
---can work on: { name, rank, maxRank, isAbandonable } plus the header grouping.
---This is the only place that touches GetNumSkillLines/GetSkillLineInfo.
---Classic Era only: WoW Forever has no such globals (see ReadWeaponSkills).
---@return table headers, table skills
local function ScanSkillLines()
    local headers, skills = {}, {}
    local current = nil
    local opened = ExpandCollapsedHeaders()
    for i = 1, GetNumSkillLines() do
        local name, isHdr, _, rank, _, _, maxRank, isAband = GetSkillLineInfo(i)
        if isHdr then
            current = { name = name, children = {} }
            tinsert(headers, current)
        else
            local skill = { name = name, rank = rank, maxRank = maxRank, isAbandonable = isAband }
            tinsert(skills, skill)
            if current then tinsert(current.children, skill) end
        end
    end
    if opened then CollapseHeaders(opened) end
    return headers, skills
end

-- ******************************** CacheWeaponSkillNames *******************************
-- Stores the names of every skill under the weapon-skills category header into
-- weaponSkillNameCache. Works in any client locale -- the header-scoring logic
-- lives in the engine (Engine.WeaponSkillNames) and is covered by Tests/.
local function CacheWeaponSkillNames()
    local headers = ScanSkillLines()
    weaponSkillNameCache = Engine.WeaponSkillNames(headers)
    DebugOut("Flow", "CacheWeaponSkillNames: cached the weapon-skill names")
end

-- ******************************** isWeaponSkill *******************************
---local Check if the skill is a weapon skill (locale-independent via cache)
---@param skillName string
local function isWeaponSkill(skillName)
    return weaponSkillNameCache[skillName]
end

-- ******************************** ReadWeaponSkills *******************************
---local The skills to display, tagged with isWeapon. WoW Forever answers by skill
---ID through C_SkillInfo; Classic Era has to scan the lines and work out which
---are weapon skills. C_SkillInfo is asked first because other addons re-create
---the old globals on Forever.
local function ReadWeaponSkills()
    local byID = Engine.ReadWeaponSkillsByID(C_SkillInfo)
    if byID then return byID end

    if not weaponSkillNameCache then CacheWeaponSkillNames() end
    local _, skills = ScanSkillLines()
    for i = 1, #skills do
        skills[i].isWeapon = isWeaponSkill(skills[i].name) and true or false
    end
    return skills
end

-- ******************************** ReadEquippedWeapons *******************************
local WEAPON_CLASS = 2
local FIST_WEAPON = 13
local NO_SKILL = { [14] = true, [20] = true } -- miscellaneous (tools), fishing poles
local MAIN_HAND, OFF_HAND, RANGED = 16, 17, 18
local UNARMED_SPELL = 203

---local The equipped weapons as Engine.EquippedSkillNames takes them: one list of
---candidate names per weapon, in the client's language. An empty main hand is
---Unarmed. Fist weapons and Unarmed stand in for each other, because WoW Forever
---has one skill for both.
---@return table|nil equipped nil when the client cannot answer
local function ReadEquippedWeapons()
    local itemInfo = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local typeName = (C_Item and C_Item.GetItemSubClassInfo) or GetItemSubClassInfo
    local spellName = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
    if not (itemInfo and typeName and spellName) then return nil end

    local fist = typeName(WEAPON_CLASS, FIST_WEAPON) or ""
    local unarmed = spellName(UNARMED_SPELL) or ""
    local equipped = {}
    for _, slot in ipairs({ MAIN_HAND, OFF_HAND, RANGED }) do
        local itemID = GetInventoryItemID("player", slot)
        if itemID then
            local _, _, _, _, _, class, subclass = itemInfo(itemID)
            if class == WEAPON_CLASS and not NO_SKILL[subclass] then
                tinsert(equipped, subclass == FIST_WEAPON and { fist, unarmed }
                    or { typeName(WEAPON_CLASS, subclass) or "" })
            end
        elseif slot == MAIN_HAND then
            tinsert(equipped, { unarmed, fist })
        end
    end
    return equipped
end

-- ******************************** GetWeaponSkillsList *******************************
---local Get the list of weapon skills and their current levels.
---Thin: read the weapon skills, read the settings, and let the
---engine assemble the string (both the bar text and the tooltip body).
local function GetWeaponSkillsList(verticalAlignment)
    local skills = ReadWeaponSkills()

    local only = nil
    if not verticalAlignment and DB.Setting("EquippedWeaponsOnly") then
        local equipped = ReadEquippedWeapons()
        only = equipped and Engine.EquippedSkillNames(skills, equipped)
    end

    -- Vertical tooltip only (never the bar): the Honour Bound Game Studios
    -- branding footer under the closing rule.
    local footer = nil
    if verticalAlignment then
        local logo = "|TInterface\\AddOns\\WeaponJourney\\Media\\HBGS-Logo:14:14|t "
        footer = logo .. Colors.LightGray .. "Honour Bound Game Studios" .. Colors.Reset
    end

    return Engine.BuildList(skills, {
        vertical   = verticalAlignment,
        labels     = DB.Setting("ShowSkillLabels"),
        icons      = DB.Setting("ShowSkillIcons"),
        largeIcons = DB.Setting("ShowLargeSkillIcons"),
        hideMaxed  = DB.Setting("HideMaxedSkills"),
        hidden     = DB.HiddenSkills(),
        only       = only,
        footer     = footer,
        empty      = Colors.LightGray .. "No weapon skills" .. Colors.Reset,
    })
end

-- ******************************** WeaponJourney_GetButtonText *******************************
---Get the text to display on the bar. Global by contract: prefixed to avoid
---collisions on the shared namespace -- see the Global Name Registry in CLAUDE.md.
function WeaponJourney_GetButtonText()
    return GetWeaponSkillsList()
end

-- ******************************** WeaponJourney_GetTooltipText *******************************
-- The vertical tooltip body shown on hover.
-- Global by contract: prefixed to avoid collisions on the shared namespace.
function WeaponJourney_GetTooltipText()
    return GetWeaponSkillsList(true)
end

-- ******************************** Right-click menu *******************************
-- Ours regardless of host: Blizzard's MenuUtil, the post-UIDropDownMenu API.
-- Titan used to contribute the icon/right-side/hide entries; those are the
-- host's business now, so the menu carries only our own settings.
local function ToggleSetting(key)
    DB.Toggle(key)
    WeaponJourney_RefreshButton()
end

---local The "Skills on Bar" submenu: one checkbox per learned weapon skill.
local function AddSkillsSubmenu(root)
    local submenu = nil
    for _, skill in ipairs(ReadWeaponSkills()) do
        if skill.isWeapon and skill.rank and skill.rank > 0 then
            local name = skill.name
            submenu = submenu or root:CreateButton("Skills on Bar")
            submenu:CreateCheckbox(name,
                function() return not DB.HiddenSkills()[name] end,
                function()
                    DB.ToggleSkill(name)
                    WeaponJourney_RefreshButton()
                end)
        end
    end
end

---local The "Notification Sound" submenu: pick one; picking plays it.
local function AddSoundSubmenu(root)
    local submenu = root:CreateButton("Notification Sound")
    for _, sound in ipairs(Engine.SOUNDS) do
        submenu:CreateRadio(sound.label,
            function() return Engine.Sound(DB.Setting("NotificationSound")) == sound end,
            function()
                DB.Set("NotificationSound", sound.key)
                PlaySound(sound.id)
                return MenuResponse.Refresh -- a radio closes the menu otherwise
            end)
    end
end

local function OpenContextMenu(frame)
    if not MenuUtil then return end
    MenuUtil.CreateContextMenu(frame, function(_, root)
        root:CreateTitle("Weapon Journey")
        root:CreateCheckbox("Skill Labels",
            function() return DB.Setting("ShowSkillLabels") end,
            function() ToggleSetting("ShowSkillLabels") end)
        root:CreateCheckbox("Skill Icons",
            function() return DB.Setting("ShowSkillIcons") end,
            function() ToggleSetting("ShowSkillIcons") end)
        root:CreateCheckbox("Large Skill Icons",
            function() return DB.Setting("ShowLargeSkillIcons") end,
            function() ToggleSetting("ShowLargeSkillIcons") end)
        root:CreateDivider()
        root:CreateCheckbox("Audio Notification",
            function() return DB.Setting("PlayAudioNotification") end,
            function() ToggleSetting("PlayAudioNotification") end)
        AddSoundSubmenu(root)
        root:CreateCheckbox("Hide Maxed Skills",
            function() return DB.Setting("HideMaxedSkills") end,
            function() ToggleSetting("HideMaxedSkills") end)
        root:CreateCheckbox("Equipped Weapons Only",
            function() return DB.Setting("EquippedWeaponsOnly") end,
            function() ToggleSetting("EquippedWeaponsOnly") end)
        AddSkillsSubmenu(root)
        root:CreateDivider()
        root:CreateCheckbox("Show minimap button",
            function() return not DB.Minimap().hide end,
            function()
                local mm = DB.Minimap()
                mm.hide = not mm.hide
                local dbicon = LibStub and LibStub("LibDBIcon-1.0", true)
                if dbicon then
                    if mm.hide then dbicon:Hide(LDB_NAME) else dbicon:Show(LDB_NAME) end
                end
            end)
        root:CreateDivider()
        root:CreateButton("About Honour Bound Game Studios",
            function() StaticPopup_Show("WEAPONJOURNEY_ABOUT") end)
    end)
end

-- ******************************** The LibDataBroker data objects *******************************
-- What every display addon hosts. Displays call the scripts; we own the
-- content and update it through WeaponJourney_RefreshButton.
local function OnClick(frame, button)
    if button == "RightButton" then
        OpenContextMenu(frame)
    end
end

local function OnTooltipShow(tooltip)
    -- Displays hand us their tooltip frame. AddLine does not split on
    -- embedded newlines, so feed it one line at a time.
    tooltip:AddLine("Weapon Journey")
    for line in (WeaponJourney_GetTooltipText() .. "\n"):gmatch("(.-)\n") do
        tooltip:AddLine(line)
    end
end

local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
local dataObj, gridObj
if ldb then
    dataObj = ldb:NewDataObject(LDB_NAME, {
        type = "data source",
        label = "Weapon Journey",
        text = "\226\128\148",              -- em dash placeholder until the first refresh
        icon = ADDON_ICON,
        OnClick = OnClick,
        OnTooltipShow = OnTooltipShow,
    })

    -- The skills as a grid of cells (GRID-1), for a display that can draw one;
    -- the others show `text`. No icon: a display may draw it instead of the grid.
    gridObj = ldb:NewDataObject(LDB_NAME .. "_Grid", {
        type = "data source",
        label = "Weapon Journey Grid",
        sigilRows = 2,
        sigilCols = 2,
        OnClick = OnClick,
        OnTooltipShow = OnTooltipShow,
    })
end

---local Publish the grid, but only when a cell changed: each write is a repaint.
local lastGrid = ""
local function RefreshGrid()
    local cells = Engine.GridCells(ReadWeaponSkills(), DB.Setting("HideMaxedSkills"))
    local state, ranks = {}, {}
    for i, cell in ipairs(cells) do
        ranks[i] = cell.text
        state[i] = table.concat({ cell.key, cell.text, cell.r, cell.g, cell.b }, ":")
    end
    local current = table.concat(state, "|")
    if current == lastGrid then return end
    lastGrid = current
    gridObj.text = #cells > 0 and table.concat(ranks, " ") or nil
    gridObj.sigilGrid = #cells > 0 and { version = 1, cells = cells } or nil
end

-- ******************************** WeaponJourney_RefreshButton *******************************
-- Repaint = write the data object; every hosting display reacts via the LDB
-- attribute-changed callback (Titan's bridge included). The single seam:
-- everything that needs the bar repainted calls this and knows nothing more.
-- Global by contract.
function WeaponJourney_RefreshButton()
    if dataObj == nil then return end
    dataObj.text = WeaponJourney_GetButtonText()
    RefreshGrid()
end

-- ******************************** Events *******************************
-- Registered permanently on our own frame. Under Titan these were tied to the
-- button's OnShow/OnHide; with no button of our own to hang them on, and the
-- data object always live for whichever display is hosting, permanent is both
-- simpler and correct.
local minimapRegistered = false
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
watcher:RegisterEvent("SKILL_LINES_CHANGED")
watcher:RegisterEvent("CHAT_MSG_SKILL")
watcher:RegisterEvent("PLAYER_LEVEL_UP")
watcher:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")

watcher:SetScript("OnEvent", function(_, event)
    if changingHeaders then return end -- our own expand/collapse, not a skill change
    DebugOut("Events", "OnEvent " .. tostring(event))

    if event == "PLAYER_ENTERING_WORLD" then
        -- SavedVariables are only populated by the client around login, so the
        -- DB (and the settings import off Titan) can only be touched from here.
        DB.Init()
        local imported = DB.MigrateFromTitan(TitanSettings, TITAN_PLUGIN_ID)
        if imported > 0 then
            DebugOut("Flow", "imported " .. imported .. " settings from Titan")
        end

        if not minimapRegistered then
            minimapRegistered = true
            local dbicon = LibStub and LibStub("LibDBIcon-1.0", true)
            if dbicon and dataObj then
                dbicon:Register(LDB_NAME, dataObj, DB.Minimap())
            end
        end

        weaponSkillNameCache = nil
    elseif event == "SKILL_LINES_CHANGED" then
        weaponSkillNameCache = nil
    elseif event == "CHAT_MSG_SKILL" or event == "PLAYER_LEVEL_UP" then
        if DB.Setting("PlayAudioNotification") then
            PlaySound(Engine.Sound(DB.Setting("NotificationSound")).id)
        end
    end

    WeaponJourney_RefreshButton()
end)
