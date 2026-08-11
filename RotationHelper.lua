-- ============================================================
-- RotationHelper v5.0 - Vanilla 1.12 / OctoWoW
-- Menú de perfil, Sunder stacks, solo skills aprendidas,
-- modo solo icono, resaltado en action bar, ST/AoE.
-- Solo sugiere, nunca casteaa por ti.
-- ============================================================

RotationHelperDB = RotationHelperDB or {}

local defaults = {
	scale = 1.0,
	point = "CENTER",
	x = 0,
	y = 180,
	combatOnly = true,
	aoeThreshold = 3,
	spec = {},
	showNotes = true,
	iconOnly = false,
	highlightBar = true,
	-- opciones por clase+spec se guardan en settings[class][spec]
	settings = {},
}

local function ApplyDefaults()
	for k, v in pairs(defaults) do
		if RotationHelperDB[k] == nil then
			RotationHelperDB[k] = v
		end
	end
	if not RotationHelperDB.spec then RotationHelperDB.spec = {} end
	if not RotationHelperDB.settings then RotationHelperDB.settings = {} end
end

local BOOK = BOOKTYPE_SPELL or "spell"
local enemyTracker = {}
local forcedMode = nil
local forcedModeExpire = 0
local inCombat = false
local currentSuggestion = nil
local highlightTextures = {}

-- ------------------------------------------------------------
-- Settings helpers
-- ------------------------------------------------------------
local function GetSpecSettings(class, spec)
	if not class or not spec then return {} end
	if not RotationHelperDB.settings[class] then
		RotationHelperDB.settings[class] = {}
	end
	if not RotationHelperDB.settings[class][spec] then
		RotationHelperDB.settings[class][spec] = {
			interrupts = true,
			sunderCounter = true,
			demoShout = true,
		}
	end
	return RotationHelperDB.settings[class][spec]
end

-- ------------------------------------------------------------
-- Spell cache / cooldown
-- ------------------------------------------------------------
local spellIndexCache = {}

local function RebuildSpellCache()
	spellIndexCache = {}
	local i = 1
	while i <= 600 do
		local name = GetSpellName(i, BOOK)
		if not name then break end
		-- guardar el primer indice de cada nombre
		if not spellIndexCache[name] then
			spellIndexCache[name] = i
		end
		i = i + 1
	end
end

local function GetSpellIndex(spellName)
	if not spellName then return nil end
	local idx = spellIndexCache[spellName]
	if idx then
		local n = GetSpellName(idx, BOOK)
		if n == spellName then return idx end
	end
	local i = 1
	while i <= 600 do
		local n = GetSpellName(i, BOOK)
		if not n then break end
		if n == spellName then
			spellIndexCache[spellName] = i
			return i
		end
		i = i + 1
	end
	return nil
end

local function HasSpell(spellName)
	return GetSpellIndex(spellName) ~= nil
end

local function IsSpellReady(spellName)
	if not spellName then return false end
	local idx = GetSpellIndex(spellName)
	if not idx then return false end -- no aprendido = no sugerir
	local ok, a, b, d = pcall(function()
		return GetSpellCooldown(idx, BOOK)
	end)
	if not ok then return false end
	local start, duration, enabled = a, b, d
	if not start then return true end
	if enabled == 0 then return false end
	if start > 0 and duration and duration > 1.5 then
		return (start + duration - GetTime()) <= 0
	end
	return true
end

local function GetSpellTextureByName(name)
	local idx = GetSpellIndex(name)
	if idx then return GetSpellTexture(idx, BOOK) end
	return nil
end

local ICON_OVERRIDES = {
	["Auto Attack"]           = "Interface\\Icons\\INV_Sword_04",
	["Revisa tus totems"]     = "Interface\\Icons\\Spell_Nature_StormReach",
	["Cambia a forma de oso"] = "Interface\\Icons\\Ability_Racial_BearForm",
	["Cambia a Cat Form"]     = "Interface\\Icons\\Ability_Druid_CatForm",
}

local function GetIconFor(name)
	return ICON_OVERRIDES[name] or GetSpellTextureByName(name) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- ------------------------------------------------------------
-- Buff / Debuff (por textura)
-- ------------------------------------------------------------
local function HasBuff(unit, search)
	if not search or not unit then return false end
	local s = string.lower(search)
	local i = 1
	while i <= 32 do
		local texture = UnitBuff(unit, i)
		if not texture then break end
		if string.find(string.lower(texture), s, 1, true) then return true end
		i = i + 1
	end
	return false
end

local function HasDebuff(unit, search)
	if not search or not unit then return false end
	local s = string.lower(search)
	local i = 1
	while i <= 16 do
		local texture = UnitDebuff(unit, i)
		if not texture then break end
		if string.find(string.lower(texture), s, 1, true) then return true end
		i = i + 1
	end
	return false
end

-- Contador de stacks de Sunder Armor
local function GetSunderStacks()
	local i = 1
	while i <= 16 do
		local a1, a2, a3 = UnitDebuff("target", i)
		if not a1 then break end
		local t = string.lower(tostring(a1))
		-- en Vanilla a1=texture; a2 a veces es stacks
		if string.find(t, "sunder", 1, true) then
			local stacks = 1
			if type(a2) == "number" and a2 > 0 then stacks = a2 end
			return stacks
		end
		i = i + 1
	end
	return 0
end

-- ------------------------------------------------------------
-- Recursos / target
-- ------------------------------------------------------------
local function GetPower()
	return UnitMana("player") or 0
end

local function ComboPoints()
	return GetComboPoints("player", "target") or 0
end

local function TargetHPPercent()
	local hp, max = UnitHealth("target"), UnitHealthMax("target")
	if not hp or not max or max == 0 then return 100 end
	return (hp / max) * 100
end

local function HasTarget()
	if not UnitExists("target") then return false end
	if UnitIsDead("target") then return false end
	if UnitCanAttack("player", "target") then return true end
	local reaction = UnitReaction("player", "target")
	if reaction and reaction <= 4 then return true end
	return false
end

local function GetPlayerForm()
	return GetShapeshiftForm() or 0
end

-- ------------------------------------------------------------
-- AoE tracking (sin pulses falsos)
-- ------------------------------------------------------------
local function TrackEnemy(id)
	if not id then return end
	enemyTracker[id] = GetTime() + 6
end

local function GetEnemyCount()
	local now = GetTime()
	local count = 0
	for id, expire in pairs(enemyTracker) do
		if expire < now then
			enemyTracker[id] = nil
		else
			count = count + 1
		end
	end
	if count < 1 and HasTarget() and inCombat then count = 1 end
	return count
end

local function IsAoEMode()
	if forcedMode then
		if GetTime() > forcedModeExpire then
			forcedMode = nil
		else
			return forcedMode == "AOE"
		end
	end
	return GetEnemyCount() >= (RotationHelperDB.aoeThreshold or 3)
end

-- ------------------------------------------------------------
-- Spec list
-- ------------------------------------------------------------
local SPEC_LIST = {
	WARRIOR = {"Arms", "Fury", "Protection"},
	ROGUE   = {"Assassination", "Combat", "Subtlety"},
	HUNTER  = {"Beast Mastery", "Marksmanship", "Survival"},
	MAGE    = {"Arcane", "Fire", "Frost"},
	WARLOCK = {"Affliction", "Demonology", "Destruction"},
	PRIEST  = {"Discipline", "Holy", "Shadow"},
	SHAMAN  = {"Elemental", "Enhancement", "Restoration"},
	DRUID   = {"Balance", "Feral", "Restoration"},
	PALADIN = {"Holy", "Protection", "Retribution"},
}

local function GetCurrentSpec()
	local _, class = UnitClass("player")
	local list = SPEC_LIST[class]
	if not list then return nil, nil end
	local saved = RotationHelperDB.spec[class]
	if not saved then
		saved = list[1]
		RotationHelperDB.spec[class] = saved
	end
	return class, saved
end

-- ------------------------------------------------------------
-- UI principal
-- ------------------------------------------------------------
local frame = CreateFrame("Frame", "RotationHelperFrame", UIParent)
frame:SetWidth(170)
frame:SetHeight(140)
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetClampedToScreen(true)
frame:SetScript("OnDragStart", function() frame:StartMoving() end)
frame:SetScript("OnDragStop", function()
	frame:StopMovingOrSizing()
	local point, _, _, x, y = frame:GetPoint()
	RotationHelperDB.point = point
	RotationHelperDB.x = x
	RotationHelperDB.y = y
end)

frame:SetBackdrop({
	bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 12,
	insets = { left = 3, right = 3, top = 3, bottom = 3 }
})
frame:SetBackdropColor(0.05, 0.05, 0.05, 0.90)
frame:SetBackdropBorderColor(0.25, 0.25, 0.25, 1)

frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
frame.title:SetPoint("TOP", frame, "TOP", 0, -8)
frame.title:SetText("Rotation Helper")
frame.title:SetTextColor(0.7, 0.7, 0.7, 1)

-- Botón ST/AoE
local modeButton = CreateFrame("Button", "RotationHelperModeButton", frame, "UIPanelButtonTemplate")
modeButton:SetWidth(36)
modeButton:SetHeight(16)
modeButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -6)
modeButton:SetText("Auto")
local modeBtnText = getglobal(modeButton:GetName() .. "Text")
if modeBtnText then modeBtnText:SetFont(STANDARD_TEXT_FONT, 10) end

local function UpdateModeButton()
	if forcedMode == "AOE" then
		modeButton:SetText("AoE")
		if modeBtnText then modeBtnText:SetTextColor(1, 0.55, 0.2, 1) end
	elseif forcedMode == "ST" then
		modeButton:SetText("ST")
		if modeBtnText then modeBtnText:SetTextColor(0.6, 1, 0.6, 1) end
	else
		modeButton:SetText("Auto")
		if modeBtnText then modeBtnText:SetTextColor(0.75, 0.75, 0.75, 1) end
	end
end

modeButton:SetScript("OnClick", function()
	if not forcedMode then
		forcedMode = "AOE"
		forcedModeExpire = GetTime() + 60
	elseif forcedMode == "AOE" then
		forcedMode = "ST"
		forcedModeExpire = GetTime() + 60
	else
		forcedMode = nil
		forcedModeExpire = 0
	end
	UpdateModeButton()
end)
modeButton:SetScript("OnEnter", function()
	GameTooltip:SetOwner(modeButton, "ANCHOR_LEFT")
	GameTooltip:SetText("Modo de rotación")
	GameTooltip:AddLine("Click: Auto → AoE → ST → Auto", 0.8, 0.8, 0.8)
	GameTooltip:AddLine("AoE/ST forzados: 60s", 0.6, 0.6, 0.6)
	GameTooltip:Show()
end)
modeButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

frame.iconBorder = frame:CreateTexture(nil, "OVERLAY")
frame.iconBorder:SetTexture("Interface\\Buttons\\UI-Quickslot2")
frame.iconBorder:SetWidth(64)
frame.iconBorder:SetHeight(64)
frame.iconBorder:SetPoint("TOP", frame.title, "BOTTOM", 0, -2)
frame.iconBorder:SetVertexColor(0.6, 0.6, 0.6, 1)

frame.icon = frame:CreateTexture(nil, "ARTWORK")
frame.icon:SetWidth(42)
frame.icon:SetHeight(42)
frame.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
frame.icon:SetPoint("CENTER", frame.iconBorder, "CENTER", 0, 0)

frame.nameText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
frame.nameText:SetPoint("TOP", frame.iconBorder, "BOTTOM", 0, -2)
frame.nameText:SetWidth(155)
frame.nameText:SetTextColor(1, 0.92, 0.6, 1)

frame.noteText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
frame.noteText:SetPoint("TOP", frame.nameText, "BOTTOM", 0, -1)
frame.noteText:SetWidth(155)
frame.noteText:SetTextColor(0.6, 0.6, 0.6, 1)

local specButton = CreateFrame("Button", "RotationHelperSpecButton", frame, "UIPanelButtonTemplate")
specButton:SetWidth(140)
specButton:SetHeight(20)
specButton:SetPoint("BOTTOM", frame, "BOTTOM", 0, 8)
specButton:SetText("Spec: ---")
local btnText = getglobal(specButton:GetName() .. "Text")
if btnText then btnText:SetTextColor(0.8, 0.8, 0.8, 1) end

specButton:SetScript("OnEnter", function()
	GameTooltip:SetOwner(specButton, "ANCHOR_TOP")
	GameTooltip:SetText("Click = cambiar spec")
	GameTooltip:AddLine("/rh menu = opciones", 0.7, 0.7, 0.7)
	GameTooltip:Show()
end)
specButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

specButton:SetScript("OnClick", function()
	local class, current = GetCurrentSpec()
	if not class then return end
	local list = SPEC_LIST[class]
	local idx = 1
	for i, s in ipairs(list) do
		if s == current then idx = i break end
	end
	idx = idx + 1
	if idx > table.getn(list) then idx = 1 end
	RotationHelperDB.spec[class] = list[idx]
	specButton:SetText("Spec: " .. list[idx])
end)

-- ------------------------------------------------------------
-- Display
-- ------------------------------------------------------------
local function S(name, note)
	return { name = name, note = note or "" }
end

local function ClearBarHighlight()
	for _, tex in pairs(highlightTextures) do
		if tex and tex.Hide then tex:Hide() end
	end
end

local function HighlightActionBar(spellName)
	ClearBarHighlight()
	if not RotationHelperDB.highlightBar or not spellName then return end
	local want = GetIconFor(spellName)
	if not want or want == "Interface\\Icons\\INV_Misc_QuestionMark" then return end
	-- barras 1-12 (main) y extras comunes
	local prefixes = {
		"ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
		"MultiBarRightButton", "MultiBarLeftButton", "BonusActionButton"
	}
	for _, prefix in ipairs(prefixes) do
		for i = 1, 12 do
			local btn = getglobal(prefix .. i)
			if btn then
				local icon = getglobal(prefix .. i .. "Icon")
				if icon then
					local tex = icon:GetTexture()
					if tex and want and string.lower(tex) == string.lower(want) then
						local hl = highlightTextures[prefix .. i]
						if not hl then
							hl = btn:CreateTexture(nil, "OVERLAY")
							hl:SetTexture("Interface\\Buttons\\CheckButtonHilight")
							hl:SetBlendMode("ADD")
							hl:SetAllPoints(btn)
							highlightTextures[prefix .. i] = hl
						end
						hl:Show()
					end
				end
			end
		end
	end
end

local function SetDisplay(data)
	if not data or not data.name then
		frame.icon:Hide()
		frame.iconBorder:Hide()
		frame.nameText:SetText("")
		frame.noteText:SetText("")
		currentSuggestion = nil
		ClearBarHighlight()
		return
	end
	currentSuggestion = data.name
	frame.icon:SetTexture(GetIconFor(data.name))
	frame.icon:Show()
	frame.iconBorder:Show()

	if RotationHelperDB.iconOnly then
		frame.nameText:SetText("")
		frame.noteText:SetText("")
	else
		frame.nameText:SetText(data.name)
		if RotationHelperDB.showNotes and data.note and data.note ~= "" then
			frame.noteText:SetText(data.note)
		else
			frame.noteText:SetText("")
		end
	end
	pcall(HighlightActionBar, data.name)
end

local function SetMessage(msg)
	frame.icon:Hide()
	frame.iconBorder:Hide()
	frame.nameText:SetText(msg or "")
	frame.noteText:SetText("")
	currentSuggestion = nil
	ClearBarHighlight()
end

-- ------------------------------------------------------------
-- PRIORIDADES
-- ------------------------------------------------------------
local PRIORITIES = {}

PRIORITIES.WARRIOR = {
	Arms = function(aoe)
		local rage = GetPower()
		local hp = TargetHPPercent()
		if hp <= 20 and rage >= 15 and IsSpellReady("Execute") then return S("Execute") end
		if aoe then
			if rage >= 25 and IsSpellReady("Whirlwind") then return S("Whirlwind") end
			if rage >= 20 and IsSpellReady("Cleave") then return S("Cleave", "dump") end
			if not HasDebuff("target", "thunder") and rage >= 20 and IsSpellReady("Thunder Clap") then return S("Thunder Clap") end
			if rage >= 10 and IsSpellReady("Demoralizing Shout") and not HasDebuff("target", "demoralizing") then return S("Demoralizing Shout") end
		else
			if not HasDebuff("target", "rend") and rage >= 10 and IsSpellReady("Rend") then return S("Rend") end
			if IsSpellReady("Overpower") and rage >= 5 then return S("Overpower") end
			if rage >= 30 and IsSpellReady("Mortal Strike") then return S("Mortal Strike") end
			if rage >= 60 and IsSpellReady("Heroic Strike") then return S("Heroic Strike", "dump") end
		end
		if not HasBuff("player", "battle") and rage >= 10 and IsSpellReady("Battle Shout") then return S("Battle Shout") end
		if rage < 30 and IsSpellReady("Bloodrage") then return S("Bloodrage") end
		if IsSpellReady("Heroic Strike") and rage >= 15 then return S("Heroic Strike") end
		return S("Auto Attack", "junta rabia")
	end,

	Fury = function(aoe)
		local rage = GetPower()
		local hp = TargetHPPercent()
		if hp <= 20 and rage >= 15 and IsSpellReady("Execute") then return S("Execute") end
		if aoe then
			if rage >= 25 and IsSpellReady("Whirlwind") then return S("Whirlwind") end
			if IsSpellReady("Sweeping Strikes") and rage >= 30 then return S("Sweeping Strikes") end
			if rage >= 20 and IsSpellReady("Cleave") then return S("Cleave") end
			if not HasDebuff("target", "demoralizing") and rage >= 10 and IsSpellReady("Demoralizing Shout") then return S("Demoralizing Shout") end
		else
			if rage >= 30 and IsSpellReady("Bloodthirst") then return S("Bloodthirst") end
			if rage >= 25 and IsSpellReady("Whirlwind") then return S("Whirlwind") end
			if rage >= 60 and IsSpellReady("Heroic Strike") then return S("Heroic Strike", "dump") end
		end
		if not HasBuff("player", "battle") and rage >= 10 and IsSpellReady("Battle Shout") then return S("Battle Shout") end
		if rage < 25 and IsSpellReady("Bloodrage") then return S("Bloodrage") end
		if IsSpellReady("Heroic Strike") and rage >= 15 then return S("Heroic Strike") end
		return S("Auto Attack", "junta rabia")
	end,

	Protection = function(aoe)
		local rage = GetPower()
		local class, spec = GetCurrentSpec()
		local cfg = GetSpecSettings(class, spec)
		local stacks = GetSunderStacks()

		if cfg.sunderCounter ~= false and stacks < 5 and rage >= 15 and IsSpellReady("Sunder Armor") then
			return S("Sunder Armor", "Stacks: " .. stacks .. "/5")
		end
		if IsSpellReady("Revenge") and rage >= 5 then return S("Revenge") end
		if IsSpellReady("Shield Block") then return S("Shield Block") end
		if cfg.interrupts ~= false and IsSpellReady("Shield Bash") then
			-- solo sugerir bash de forma ligera; el jugador decide
		end
		if aoe then
			if rage >= 20 and IsSpellReady("Thunder Clap") then return S("Thunder Clap") end
			if rage >= 20 and IsSpellReady("Cleave") then return S("Cleave") end
			if cfg.demoShout ~= false and not HasDebuff("target", "demoralizing") and rage >= 10 and IsSpellReady("Demoralizing Shout") then
				return S("Demoralizing Shout")
			end
		else
			if rage >= 60 and IsSpellReady("Heroic Strike") then return S("Heroic Strike", "threat") end
			if stacks < 5 and rage >= 15 and IsSpellReady("Sunder Armor") then
				return S("Sunder Armor", "Stacks: " .. stacks .. "/5")
			end
		end
		if not HasBuff("player", "battle") and rage >= 10 and IsSpellReady("Battle Shout") then return S("Battle Shout") end
		return S("Auto Attack")
	end,
}

PRIORITIES.ROGUE = {
	Assassination = function(aoe)
		local cp = ComboPoints()
		local energy = GetPower()
		if aoe then
			if IsSpellReady("Blade Flurry") then return S("Blade Flurry") end
			if cp >= 1 and not HasBuff("player", "slice") and IsSpellReady("Slice and Dice") then return S("Slice and Dice") end
			if energy >= 40 and IsSpellReady("Sinister Strike") then return S("Sinister Strike") end
		else
			if cp >= 5 then
				if not HasBuff("player", "slice") and IsSpellReady("Slice and Dice") then return S("Slice and Dice") end
				if IsSpellReady("Eviscerate") then return S("Eviscerate") end
			end
			if cp >= 1 and not HasBuff("player", "slice") and IsSpellReady("Slice and Dice") then return S("Slice and Dice") end
			if energy >= 60 and IsSpellReady("Backstab") then return S("Backstab", "o Sinister Strike") end
			if energy >= 40 and IsSpellReady("Sinister Strike") then return S("Sinister Strike") end
		end
		return S("Auto Attack")
	end,
	Combat = function(aoe)
		local cp = ComboPoints()
		local energy = GetPower()
		if aoe then
			if IsSpellReady("Blade Flurry") then return S("Blade Flurry") end
			if IsSpellReady("Adrenaline Rush") then return S("Adrenaline Rush") end
			if cp >= 1 and not HasBuff("player", "slice") and IsSpellReady("Slice and Dice") then return S("Slice and Dice") end
			if IsSpellReady("Sinister Strike") then return S("Sinister Strike") end
		else
			if cp >= 5 then
				if not HasBuff("player", "slice") and IsSpellReady("Slice and Dice") then return S("Slice and Dice") end
				if IsSpellReady("Eviscerate") then return S("Eviscerate") end
			end
			if cp >= 1 and not HasBuff("player", "slice") and IsSpellReady("Slice and Dice") then return S("Slice and Dice") end
			if energy >= 40 and IsSpellReady("Sinister Strike") then return S("Sinister Strike") end
		end
		return S("Auto Attack")
	end,
	Subtlety = function(aoe)
		local cp = ComboPoints()
		if cp >= 5 and IsSpellReady("Eviscerate") then return S("Eviscerate") end
		if not HasBuff("player", "slice") and cp >= 1 and IsSpellReady("Slice and Dice") then return S("Slice and Dice") end
		if IsSpellReady("Backstab") then return S("Backstab", "detrás") end
		return S("Auto Attack")
	end,
}

PRIORITIES.HUNTER = {
	["Beast Mastery"] = function(aoe)
		if not HasDebuff("target", "hunter") and IsSpellReady("Hunter's Mark") then return S("Hunter's Mark") end
		if not HasDebuff("target", "serpent") and IsSpellReady("Serpent Sting") then return S("Serpent Sting") end
		if aoe then
			if IsSpellReady("Multi-Shot") then return S("Multi-Shot") end
			if IsSpellReady("Volley") then return S("Volley") end
		else
			if IsSpellReady("Aimed Shot") then return S("Aimed Shot") end
			if IsSpellReady("Arcane Shot") then return S("Arcane Shot") end
		end
		return S("Auto Attack", "Auto Shot / pet")
	end,
	Marksmanship = function(aoe)
		if not HasDebuff("target", "hunter") and IsSpellReady("Hunter's Mark") then return S("Hunter's Mark") end
		if not HasDebuff("target", "serpent") and IsSpellReady("Serpent Sting") then return S("Serpent Sting") end
		if aoe then
			if IsSpellReady("Multi-Shot") then return S("Multi-Shot") end
			if IsSpellReady("Volley") then return S("Volley") end
		else
			if IsSpellReady("Aimed Shot") then return S("Aimed Shot") end
			if IsSpellReady("Arcane Shot") then return S("Arcane Shot") end
		end
		return S("Auto Attack")
	end,
	Survival = function(aoe)
		if not HasDebuff("target", "hunter") and IsSpellReady("Hunter's Mark") then return S("Hunter's Mark") end
		if not HasDebuff("target", "serpent") and IsSpellReady("Serpent Sting") then return S("Serpent Sting") end
		if aoe then
			if IsSpellReady("Multi-Shot") then return S("Multi-Shot") end
		else
			if IsSpellReady("Raptor Strike") then return S("Raptor Strike") end
			if IsSpellReady("Aimed Shot") then return S("Aimed Shot") end
		end
		return S("Auto Attack")
	end,
}

PRIORITIES.MAGE = {
	Arcane = function(aoe)
		if aoe then
			if IsSpellReady("Arcane Explosion") then return S("Arcane Explosion") end
			if IsSpellReady("Cone of Cold") then return S("Cone of Cold") end
		end
		if IsSpellReady("Arcane Power") then return S("Arcane Power") end
		if IsSpellReady("Arcane Missiles") then return S("Arcane Missiles") end
		if IsSpellReady("Fireball") then return S("Fireball") end
		return S("Auto Attack")
	end,
	Fire = function(aoe)
		if aoe then
			if IsSpellReady("Flamestrike") then return S("Flamestrike") end
			if IsSpellReady("Blast Wave") then return S("Blast Wave") end
			if IsSpellReady("Arcane Explosion") then return S("Arcane Explosion") end
		else
			if not HasDebuff("target", "scorch") and IsSpellReady("Scorch") then return S("Scorch") end
			if IsSpellReady("Fire Blast") then return S("Fire Blast") end
			if IsSpellReady("Pyroblast") then return S("Pyroblast") end
		end
		if IsSpellReady("Fireball") then return S("Fireball") end
		return S("Auto Attack")
	end,
	Frost = function(aoe)
		if aoe then
			if IsSpellReady("Blizzard") then return S("Blizzard") end
			if IsSpellReady("Cone of Cold") then return S("Cone of Cold") end
			if IsSpellReady("Frost Nova") then return S("Frost Nova") end
		end
		if IsSpellReady("Frostbolt") then return S("Frostbolt") end
		return S("Auto Attack")
	end,
}

PRIORITIES.WARLOCK = {
	Affliction = function(aoe)
		if aoe then
			if IsSpellReady("Rain of Fire") then return S("Rain of Fire") end
		else
			if not HasDebuff("target", "corruption") and IsSpellReady("Corruption") then return S("Corruption") end
			if not HasDebuff("target", "curse") and IsSpellReady("Curse of Agony") then return S("Curse of Agony") end
			if not HasDebuff("target", "siphon") and IsSpellReady("Siphon Life") then return S("Siphon Life") end
		end
		if IsSpellReady("Shadow Bolt") then return S("Shadow Bolt") end
		return S("Auto Attack")
	end,
	Demonology = function(aoe)
		if aoe and IsSpellReady("Rain of Fire") then return S("Rain of Fire") end
		if not HasDebuff("target", "corruption") and IsSpellReady("Corruption") then return S("Corruption") end
		if not HasDebuff("target", "immolate") and IsSpellReady("Immolate") then return S("Immolate") end
		if IsSpellReady("Shadow Bolt") then return S("Shadow Bolt") end
		return S("Auto Attack")
	end,
	Destruction = function(aoe)
		if aoe then
			if IsSpellReady("Rain of Fire") then return S("Rain of Fire") end
		else
			if not HasDebuff("target", "immolate") and IsSpellReady("Immolate") then return S("Immolate") end
			if IsSpellReady("Conflagrate") then return S("Conflagrate") end
			if IsSpellReady("Soul Fire") then return S("Soul Fire") end
		end
		if IsSpellReady("Shadow Bolt") then return S("Shadow Bolt") end
		return S("Auto Attack")
	end,
}

PRIORITIES.PRIEST = {
	Discipline = function(aoe)
		if IsSpellReady("Power Word: Shield") then return S("Power Word: Shield") end
		return S("Auto Attack")
	end,
	Holy = function(aoe)
		if IsSpellReady("Heal") then return S("Heal") end
		if IsSpellReady("Lesser Heal") then return S("Lesser Heal") end
		return S("Auto Attack")
	end,
	Shadow = function(aoe)
		if aoe then
			if IsSpellReady("Mind Sear") then return S("Mind Sear") end
			if IsSpellReady("Holy Nova") then return S("Holy Nova") end
		else
			if not HasDebuff("target", "pain") and IsSpellReady("Shadow Word: Pain") then return S("Shadow Word: Pain") end
			if not HasDebuff("target", "vampiric") and IsSpellReady("Vampiric Embrace") then return S("Vampiric Embrace") end
			if IsSpellReady("Mind Blast") then return S("Mind Blast") end
		end
		if IsSpellReady("Mind Flay") then return S("Mind Flay") end
		return S("Auto Attack")
	end,
}

PRIORITIES.SHAMAN = {
	Elemental = function(aoe)
		if aoe then
			if IsSpellReady("Chain Lightning") then return S("Chain Lightning") end
			if IsSpellReady("Fire Nova Totem") then return S("Fire Nova Totem") end
		else
			if not HasDebuff("target", "flame") and IsSpellReady("Flame Shock") then return S("Flame Shock") end
			if IsSpellReady("Earth Shock") then return S("Earth Shock") end
		end
		if IsSpellReady("Lightning Bolt") then return S("Lightning Bolt") end
		return S("Auto Attack")
	end,
	Enhancement = function(aoe)
		if not HasBuff("player", "lightning") and IsSpellReady("Lightning Shield") then return S("Lightning Shield") end
		if aoe then
			if IsSpellReady("Fire Nova Totem") then return S("Fire Nova Totem") end
			if IsSpellReady("Magma Totem") then return S("Magma Totem") end
			if IsSpellReady("Chain Lightning") then return S("Chain Lightning") end
		else
			if IsSpellReady("Stormstrike") then return S("Stormstrike") end
			if not HasDebuff("target", "flame") and IsSpellReady("Flame Shock") then return S("Flame Shock") end
			if IsSpellReady("Earth Shock") then return S("Earth Shock") end
		end
		if not HasBuff("player", "windfury") then return S("Revisa tus totems", "Windfury / Strength") end
		return S("Auto Attack")
	end,
	Restoration = function(aoe)
		if IsSpellReady("Healing Wave") then return S("Healing Wave") end
		if IsSpellReady("Lesser Healing Wave") then return S("Lesser Healing Wave") end
		return S("Auto Attack")
	end,
}

PRIORITIES.DRUID = {
	Balance = function(aoe)
		if aoe then
			if IsSpellReady("Hurricane") then return S("Hurricane") end
		else
			if not HasDebuff("target", "moonfire") and IsSpellReady("Moonfire") then return S("Moonfire") end
			if not HasDebuff("target", "insect") and IsSpellReady("Insect Swarm") then return S("Insect Swarm") end
			if IsSpellReady("Starfire") then return S("Starfire") end
		end
		if IsSpellReady("Wrath") then return S("Wrath") end
		return S("Auto Attack")
	end,
	Feral = function(aoe)
		local form = GetPlayerForm()
		if form == 1 then
			if aoe then
				if IsSpellReady("Swipe") then return S("Swipe") end
				if not HasDebuff("target", "demoralizing") and IsSpellReady("Demoralizing Roar") then return S("Demoralizing Roar") end
			else
				if IsSpellReady("Maul") then return S("Maul") end
				if IsSpellReady("Growl") then return S("Growl") end
			end
			if IsSpellReady("Frenzied Regeneration") then return S("Frenzied Regeneration") end
			return S("Auto Attack")
		else
			local cp = ComboPoints()
			if form ~= 3 then return S("Cambia a forma de oso", "o Cat Form") end
			if cp >= 5 and IsSpellReady("Ferocious Bite") then return S("Ferocious Bite") end
			if IsSpellReady("Shred") then return S("Shred") end
			if IsSpellReady("Claw") then return S("Claw") end
			return S("Auto Attack")
		end
	end,
	Restoration = function(aoe)
		if IsSpellReady("Healing Touch") then return S("Healing Touch") end
		if IsSpellReady("Rejuvenation") then return S("Rejuvenation") end
		return S("Auto Attack")
	end,
}

PRIORITIES.PALADIN = {
	Holy = function(aoe)
		if IsSpellReady("Holy Light") then return S("Holy Light") end
		if IsSpellReady("Flash of Light") then return S("Flash of Light") end
		return S("Auto Attack")
	end,
	Protection = function(aoe)
		if not HasBuff("player", "righteous") and IsSpellReady("Righteous Fury") then return S("Righteous Fury") end
		if not HasBuff("player", "seal") and IsSpellReady("Seal of Righteousness") then return S("Seal of Righteousness") end
		if IsSpellReady("Holy Shield") then return S("Holy Shield") end
		if aoe then
			if IsSpellReady("Consecration") then return S("Consecration") end
			if IsSpellReady("Holy Wrath") then return S("Holy Wrath") end
		else
			if IsSpellReady("Judgement") then return S("Judgement") end
		end
		return S("Auto Attack")
	end,
	Retribution = function(aoe)
		if not HasBuff("player", "seal") and IsSpellReady("Seal of Command") then return S("Seal of Command") end
		if aoe and IsSpellReady("Consecration") then return S("Consecration") end
		if IsSpellReady("Judgement") then return S("Judgement") end
		if IsSpellReady("Crusader Strike") then return S("Crusader Strike") end
		return S("Auto Attack")
	end,
}

-- ------------------------------------------------------------
-- Config menu
-- ------------------------------------------------------------
local configFrame = CreateFrame("Frame", "RotationHelperConfig", UIParent)
configFrame:SetWidth(220)
configFrame:SetHeight(260)
configFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
configFrame:SetBackdrop({
	bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 12,
	insets = { left = 3, right = 3, top = 3, bottom = 3 }
})
configFrame:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
configFrame:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
configFrame:SetMovable(true)
configFrame:EnableMouse(true)
configFrame:RegisterForDrag("LeftButton")
configFrame:SetScript("OnDragStart", function() configFrame:StartMoving() end)
configFrame:SetScript("OnDragStop", function() configFrame:StopMovingOrSizing() end)
configFrame:Hide()

configFrame.title = configFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
configFrame.title:SetPoint("TOP", configFrame, "TOP", 0, -10)
configFrame.title:SetText("RH Opciones")
configFrame.title:SetTextColor(1, 0.82, 0, 1)

local function MakeCheck(parent, text, y, getter, setter)
	local btn = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	btn:SetWidth(24)
	btn:SetHeight(24)
	btn:SetPoint("TOPLEFT", parent, "TOPLEFT", 14, y)
	local label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	label:SetPoint("LEFT", btn, "RIGHT", 4, 0)
	label:SetText(text)
	btn:SetScript("OnShow", function()
		if getter() then btn:SetChecked(1) else btn:SetChecked(0) end
	end)
	btn:SetScript("OnClick", function()
		local checked = btn:GetChecked()
		setter(checked == 1 or checked == true)
	end)
	return btn
end

MakeCheck(configFrame, "Solo en combate", -32,
	function() return RotationHelperDB.combatOnly end,
	function(v) RotationHelperDB.combatOnly = v end)

MakeCheck(configFrame, "Mostrar notas", -54,
	function() return RotationHelperDB.showNotes end,
	function(v) RotationHelperDB.showNotes = v end)

MakeCheck(configFrame, "Solo icono", -76,
	function() return RotationHelperDB.iconOnly end,
	function(v) RotationHelperDB.iconOnly = v end)

MakeCheck(configFrame, "Resaltar en action bar", -98,
	function() return RotationHelperDB.highlightBar end,
	function(v) RotationHelperDB.highlightBar = v end)

configFrame.specLabel = configFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
configFrame.specLabel:SetPoint("TOPLEFT", configFrame, "TOPLEFT", 16, -128)
configFrame.specLabel:SetTextColor(0.7, 0.7, 0.7, 1)

-- opciones de spec
local sunderCheck = MakeCheck(configFrame, "Contador Sunder", -148,
	function()
		local c, s = GetCurrentSpec()
		return GetSpecSettings(c, s).sunderCounter ~= false
	end,
	function(v)
		local c, s = GetCurrentSpec()
		GetSpecSettings(c, s).sunderCounter = v
	end)

local interruptCheck = MakeCheck(configFrame, "Interrupts (prioridad)", -170,
	function()
		local c, s = GetCurrentSpec()
		return GetSpecSettings(c, s).interrupts ~= false
	end,
	function(v)
		local c, s = GetCurrentSpec()
		GetSpecSettings(c, s).interrupts = v
	end)

local demoCheck = MakeCheck(configFrame, "Demoralizing Shout", -192,
	function()
		local c, s = GetCurrentSpec()
		return GetSpecSettings(c, s).demoShout ~= false
	end,
	function(v)
		local c, s = GetCurrentSpec()
		GetSpecSettings(c, s).demoShout = v
	end)

local closeBtn = CreateFrame("Button", nil, configFrame, "UIPanelButtonTemplate")
closeBtn:SetWidth(80)
closeBtn:SetHeight(20)
closeBtn:SetPoint("BOTTOM", configFrame, "BOTTOM", 0, 12)
closeBtn:SetText("Cerrar")
closeBtn:SetScript("OnClick", function() configFrame:Hide() end)

local function RefreshConfigLabels()
	local class, spec = GetCurrentSpec()
	if class and spec then
		configFrame.specLabel:SetText("Spec actual: " .. spec)
		local isProt = (class == "WARRIOR" and spec == "Protection")
		if isProt then
			sunderCheck:Show()
			demoCheck:Show()
		else
			sunderCheck:Hide()
			demoCheck:Hide()
		end
		interruptCheck:Show()
	else
		configFrame.specLabel:SetText("Spec: ---")
	end
end

configFrame:SetScript("OnShow", function()
	RefreshConfigLabels()
end)

local function ToggleConfig()
	if configFrame:IsShown() then
		configFrame:Hide()
	else
		RefreshConfigLabels()
		configFrame:Show()
	end
end

-- ------------------------------------------------------------
-- Loop
-- ------------------------------------------------------------
local elapsedSince = 0
frame:SetScript("OnUpdate", function()
	elapsedSince = elapsedSince + arg1
	if elapsedSince < 0.20 then return end
	elapsedSince = 0

	local ok = pcall(function()
		if RotationHelperDB.combatOnly and not inCombat then
			frame:Hide()
			ClearBarHighlight()
			return
		else
			frame:Show()
		end

		local class, spec = GetCurrentSpec()
		if not class then
			SetMessage("Clase no soportada")
			return
		end
		specButton:SetText("Spec: " .. spec)

		if not HasTarget() then
			SetMessage("Selecciona objetivo")
			return
		end

		local aoe = IsAoEMode()
		local fn = PRIORITIES[class] and PRIORITIES[class][spec]
		if fn then
			SetDisplay(fn(aoe))
		else
			SetMessage("Sin datos")
		end
		UpdateModeButton()
	end)
end)

-- ------------------------------------------------------------
-- Events
-- ------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("UNIT_COMBAT")
ev:RegisterEvent("PLAYER_TARGET_CHANGED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("SPELLS_CHANGED")
ev:RegisterEvent("LEARNED_SPELL_IN_TAB")

ev:SetScript("OnEvent", function()
	if event == "ADDON_LOADED" and arg1 == "RotationHelper" then
		ApplyDefaults()
		RebuildSpellCache()
		frame:SetScale(RotationHelperDB.scale or 1.0)
		frame:ClearAllPoints()
		frame:SetPoint(RotationHelperDB.point or "CENTER", UIParent, RotationHelperDB.point or "CENTER",
			RotationHelperDB.x or 0, RotationHelperDB.y or 180)
		local class, spec = GetCurrentSpec()
		if class then specButton:SetText("Spec: " .. spec) end
		UpdateModeButton()
		DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99RotationHelper v5.1|r cargado. |cffffd200/rh menu|r opciones")
	elseif event == "PLAYER_REGEN_DISABLED" then
		inCombat = true
	elseif event == "PLAYER_REGEN_ENABLED" then
		inCombat = false
		enemyTracker = {}
		ClearBarHighlight()
		if RotationHelperDB.combatOnly then frame:Hide() end
	elseif event == "UNIT_COMBAT" then
		if arg1 == "player" or arg1 == "target" then
			if UnitExists("target") and not UnitIsDead("target") then
				local name = UnitName("target")
				if name then TrackEnemy(name) end
			end
			if UnitExists("pettarget") then
				local n = UnitName("pettarget")
				if n then TrackEnemy(n) end
			end
		end
	elseif event == "PLAYER_TARGET_CHANGED" then
		if HasTarget() then TrackEnemy(UnitName("target")) end
	elseif event == "PLAYER_ENTERING_WORLD" then
		inCombat = UnitAffectingCombat("player")
		RebuildSpellCache()
		if RotationHelperDB.combatOnly and not inCombat then frame:Hide() end
	elseif event == "SPELLS_CHANGED" or event == "LEARNED_SPELL_IN_TAB" then
		RebuildSpellCache()
	end
end)

-- ------------------------------------------------------------
-- Slash
-- ------------------------------------------------------------
local SCALE_OPTIONS = { 0.6, 0.75, 0.85, 1.0, 1.15, 1.3, 1.5, 1.75, 2.0 }
local scaleMenu = CreateFrame("Frame", "RotationHelperScaleMenu", UIParent, "UIDropDownMenuTemplate")
local function ScaleMenu_OnClick()
	RotationHelperDB.scale = this.value
	frame:SetScale(this.value)
end
local function ScaleMenu_Initialize()
	for _, s in ipairs(SCALE_OPTIONS) do
		local info = {}
		info.text = string.format("%d%%", s * 100)
		info.value = s
		info.func = ScaleMenu_OnClick
		info.checked = (RotationHelperDB.scale == s)
		UIDropDownMenu_AddButton(info)
	end
end
UIDropDownMenu_Initialize(scaleMenu, ScaleMenu_Initialize)

SLASH_ROTATIONHELPER1 = "/rh"
SLASH_ROTATIONHELPER2 = "/rotationhelper"
SlashCmdList["ROTATIONHELPER"] = function(msg)
	msg = string.lower(string.gsub(msg or "", "%s+", ""))
	if msg == "aoe" then
		forcedMode = "AOE"
		forcedModeExpire = GetTime() + 60
		UpdateModeButton()
		DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99RH|r AoE forzado 60s")
	elseif msg == "st" or msg == "single" then
		forcedMode = "ST"
		forcedModeExpire = GetTime() + 60
		UpdateModeButton()
		DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99RH|r ST forzado 60s")
	elseif msg == "show" or msg == "combat" then
		RotationHelperDB.combatOnly = not RotationHelperDB.combatOnly
		inCombat = UnitAffectingCombat("player")
		DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99RH|r Solo combate: " .. (RotationHelperDB.combatOnly and "ON" or "OFF"))
		if not RotationHelperDB.combatOnly then frame:Show()
		elseif not inCombat then frame:Hide() end
	elseif msg == "menu" or msg == "options" or msg == "config" then
		ToggleConfig()
	elseif msg == "notes" then
		RotationHelperDB.showNotes = not RotationHelperDB.showNotes
		DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99RH|r Notas: " .. (RotationHelperDB.showNotes and "ON" or "OFF"))
	elseif msg == "icon" then
		RotationHelperDB.iconOnly = not RotationHelperDB.iconOnly
		DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99RH|r Solo icono: " .. (RotationHelperDB.iconOnly and "ON" or "OFF"))
	elseif msg == "reset" then
		RotationHelperDB.point = "CENTER"
		RotationHelperDB.x = 0
		RotationHelperDB.y = 180
		frame:ClearAllPoints()
		frame:SetPoint("CENTER", UIParent, "CENTER", 0, 180)
		DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99RH|r Posición reseteada")
	elseif msg == "help" or msg == "?" then
		DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99RH|r comandos:")
		DEFAULT_CHAT_FRAME:AddMessage(" /rh menu  - opciones")
		DEFAULT_CHAT_FRAME:AddMessage(" /rh aoe   - forzar AoE 60s")
		DEFAULT_CHAT_FRAME:AddMessage(" /rh st    - forzar ST 60s")
		DEFAULT_CHAT_FRAME:AddMessage(" /rh show  - siempre visible")
		DEFAULT_CHAT_FRAME:AddMessage(" /rh icon  - solo icono")
		DEFAULT_CHAT_FRAME:AddMessage(" /rh notes - notas")
		DEFAULT_CHAT_FRAME:AddMessage(" /rh reset - posición")
		DEFAULT_CHAT_FRAME:AddMessage(" /rh       - tamaño")
	else
		ToggleDropDownMenu(1, nil, scaleMenu, "cursor", 0, 0)
	end
end

ApplyDefaults()
frame:Hide()
