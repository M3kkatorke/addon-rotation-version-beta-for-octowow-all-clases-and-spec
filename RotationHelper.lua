-- ============================================================
-- RotationHelper v3 - Sugerencia de rotacion por SPEC
-- Vanilla 1.12 / OctoWoW. Solo sugiere, no presiona nada por ti.
-- ============================================================

RotationHelperDB = RotationHelperDB or { spec = {}, scale = 1.0 }
if not RotationHelperDB.scale then RotationHelperDB.scale = 1.0 end

-- ------------------------------------------------------------
-- Frame visual
-- ------------------------------------------------------------
local frame = CreateFrame("Frame", "RotationHelperFrame", UIParent)
frame:SetWidth(210)
frame:SetHeight(160)
frame:SetPoint("CENTER", UIParent, "CENTER", 0, 200)
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", function() frame:StartMoving() end)
frame:SetScript("OnDragStop", function() frame:StopMovingOrSizing() end)

frame:SetBackdrop({
	bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
	edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
	tile = true, tileSize = 32, edgeSize = 32,
	insets = { left = 11, right = 12, top = 12, bottom = 11 },
})

-- Titulo
frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
frame.title:SetPoint("TOP", frame, "TOP", 0, -14)
frame.title:SetText("Rotation Helper")
frame.title:SetTextColor(1, 0.82, 0, 1)

-- Marco dorado del icono
frame.iconBorder = frame:CreateTexture(nil, "OVERLAY")
frame.iconBorder:SetTexture("Interface\\Common\\WhiteIconFrame")
frame.iconBorder:SetWidth(58)
frame.iconBorder:SetHeight(58)
frame.iconBorder:SetPoint("TOP", frame.title, "BOTTOM", 0, -8)
frame.iconBorder:SetVertexColor(1, 0.82, 0, 1)

-- Icono de la habilidad sugerida
frame.icon = frame:CreateTexture(nil, "ARTWORK")
frame.icon:SetWidth(48)
frame.icon:SetHeight(48)
frame.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
frame.icon:SetPoint("CENTER", frame.iconBorder, "CENTER", 0, 0)

-- Nombre de la habilidad
frame.nameText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
frame.nameText:SetPoint("TOP", frame.iconBorder, "BOTTOM", 0, -6)
frame.nameText:SetWidth(190)
frame.nameText:SetText("RotationHelper")

-- Nota / aclaracion adicional
frame.noteText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
frame.noteText:SetPoint("TOP", frame.nameText, "BOTTOM", 0, -2)
frame.noteText:SetWidth(190)
frame.noteText:SetText("")

-- Boton para cambiar de spec (clic izquierdo = siguiente spec)
local specButton = CreateFrame("Button", "RotationHelperSpecButton", frame, "UIPanelButtonTemplate")
specButton:SetWidth(180)
specButton:SetHeight(22)
specButton:SetPoint("BOTTOM", frame, "BOTTOM", 0, 10)
specButton:SetText("Spec: ---")
getglobal(specButton:GetName() .. "Text"):SetTextColor(1, 0.82, 0, 1)

specButton:SetScript("OnEnter", function()
	GameTooltip:SetOwner(specButton, "ANCHOR_TOP")
	GameTooltip:SetText("Click para cambiar de spec")
	GameTooltip:AddLine("Usa /rh para cambiar el tamano", 0.8, 0.8, 0.8)
	GameTooltip:Show()
end)
specButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- ------------------------------------------------------------
-- Lista de specs por clase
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
	if not saved then saved = list[1] end
	return class, saved
end

specButton:SetScript("OnClick", function()
	local class, current = GetCurrentSpec()
	if not class then return end
	local list = SPEC_LIST[class]
	local idx = 1
	for i, s in ipairs(list) do
		if s == current then idx = i end
	end
	idx = idx + 1
	if idx > table.getn(list) then idx = 1 end
	RotationHelperDB.spec[class] = list[idx]
	specButton:SetText("Spec: " .. list[idx])
end)

-- ------------------------------------------------------------
-- Helpers de estado
-- ------------------------------------------------------------
local function GetResource()
	return UnitMana("player"), UnitManaMax("player")
end

local function HasBuff(unit, name)
	local i = 1
	while true do
		local b = UnitBuff(unit, i)
		if not b then return false end
		if string.find(b, name) then return true end
		i = i + 1
	end
end

local function HasDebuff(unit, name)
	local i = 1
	while true do
		local d = UnitDebuff(unit, i)
		if not d then return false end
		if string.find(d, name) then return true end
		i = i + 1
	end
end

local function TargetHPPercent()
	local hp, hpMax = UnitHealth("target"), UnitHealthMax("target")
	if not hp or not hpMax or hpMax == 0 then return 100 end
	return (hp / hpMax) * 100
end

local function ComboPoints()
	return GetComboPoints("player", "target") or 0
end

local function HasTarget()
	return UnitExists("target") and not UnitIsDead("target") and UnitCanAttack("player", "target")
end

-- Busca el icono de un hechizo por su nombre en el libro de hechizos del jugador
local function GetSpellTextureByName(name)
	if not name then return nil end
	local i = 1
	while true do
		local spellName = GetSpellName(i, BOOKTYPE_SPELL)
		if not spellName then break end
		if spellName == name then
			return GetSpellTexture(i, BOOKTYPE_SPELL)
		end
		i = i + 1
	end
	return nil
end

-- Iconos manuales para sugerencias que no son el nombre exacto de un hechizo
local ICON_OVERRIDES = {
	["Auto Attack"] = "Interface\\Icons\\INV_Sword_04",
	["Revisa tus totems"] = "Interface\\Icons\\Spell_Nature_StormReach",
}

local function GetIconFor(name)
	if not name then return nil end
	return ICON_OVERRIDES[name] or GetSpellTextureByName(name)
end

-- Construye una entrada de sugerencia { name = "...", note = "..." }
local function S(name, note)
	return { name = name, note = note }
end

-- ------------------------------------------------------------
-- Prioridades: PRIORITIES[CLASE][SPEC] = function() return {name, note} end
-- ------------------------------------------------------------
local PRIORITIES = {}

-- ===================== WARRIOR =====================
PRIORITIES.WARRIOR = {
	Arms = function()
		local rage = GetResource()
		if TargetHPPercent() <= 20 and rage >= 15 then return S("Execute") end
		if not HasDebuff("target", "Rend") and rage >= 10 then return S("Rend") end
		if rage >= 60 then return S("Heroic Strike", "dump de rabia") end
		return S("Overpower", "si no esta disponible: Hamstring")
	end,
	Fury = function()
		local rage = GetResource()
		if TargetHPPercent() <= 20 and rage >= 15 then return S("Execute") end
		if rage >= 30 then return S("Bloodthirst", "si esta listo") end
		if rage >= 60 then return S("Heroic Strike", "dump de rabia") end
		if rage >= 25 then return S("Whirlwind", "si hay varios objetivos") end
		return S("Auto Attack", "junta rabia")
	end,
	Protection = function()
		local rage = GetResource()
		if not HasDebuff("target", "Sunder Armor") and rage >= 15 then return S("Sunder Armor") end
		if rage >= 60 then return S("Heroic Strike", "dump de amenaza") end
		return S("Revenge", "si no esta disponible: Sunder Armor")
	end,
}

-- ===================== ROGUE =====================
PRIORITIES.ROGUE = {
	Assassination = function()
		local cp = ComboPoints()
		if cp >= 5 then return S("Rupture") end
		if not HasBuff("player", "Slice and Dice") and cp >= 1 then return S("Slice and Dice") end
		return S("Backstab", "o Sinister Strike - junta CP")
	end,
	Combat = function()
		local cp = ComboPoints()
		if cp >= 5 then return S("Eviscerate") end
		if not HasBuff("player", "Slice and Dice") and cp >= 1 then return S("Slice and Dice") end
		return S("Sinister Strike", "junta CP")
	end,
	Subtlety = function()
		local cp = ComboPoints()
		if cp >= 5 then return S("Eviscerate") end
		return S("Backstab", "ponte detras del objetivo")
	end,
}

-- ===================== HUNTER =====================
PRIORITIES.HUNTER = {
	["Beast Mastery"] = function()
		if not HasDebuff("target", "Serpent Sting") then return S("Serpent Sting") end
		return S("Arcane Shot", "si esta listo, si no: Auto Shot (manten a tu pet atacando)")
	end,
	Marksmanship = function()
		if not HasDebuff("target", "Serpent Sting") then return S("Serpent Sting") end
		return S("Aimed Shot", "si esta listo, si no: Auto Shot")
	end,
	Survival = function()
		if not HasDebuff("target", "Serpent Sting") then return S("Serpent Sting") end
		return S("Raptor Strike", "cuerpo a cuerpo, si no: Auto Shot")
	end,
}

-- ===================== MAGE =====================
PRIORITIES.MAGE = {
	Arcane = function()
		return S("Arcane Missiles", "filler: Fireball")
	end,
	Fire = function()
		if not HasDebuff("target", "Improved Scorch") then return S("Scorch", "aplica debuff") end
		return S("Fireball", "filler, o Fire Blast si esta listo")
	end,
	Frost = function()
		return S("Frostbolt", "filler principal")
	end,
}

-- ===================== WARLOCK =====================
PRIORITIES.WARLOCK = {
	Affliction = function()
		if not HasDebuff("target", "Corruption") then return S("Corruption") end
		if not HasDebuff("target", "Curse") then return S("Curse of Agony") end
		if not HasBuff("player", "Siphon Life") and not HasDebuff("target", "Siphon Life") then return S("Siphon Life") end
		return S("Shadow Bolt", "filler")
	end,
	Demonology = function()
		if not HasDebuff("target", "Corruption") then return S("Corruption") end
		return S("Shadow Bolt", "filler - manten a tu pet atacando")
	end,
	Destruction = function()
		if not HasDebuff("target", "Immolate") then return S("Immolate") end
		return S("Shadow Bolt", "o Incinerate de filler")
	end,
}

-- ===================== PRIEST =====================
PRIORITIES.PRIEST = {
	Discipline = function()
		return S("Power Word: Shield", "y Renew en el grupo")
	end,
	Holy = function()
		return S("Heal", "o Greater Heal segun urgencia")
	end,
	Shadow = function()
		if not HasDebuff("target", "Shadow Word: Pain") then return S("Shadow Word: Pain") end
		if not HasDebuff("target", "Vampiric Embrace") then return S("Vampiric Embrace") end
		return S("Mind Blast", "si esta listo, si no: Mind Flay")
	end,
}

-- ===================== SHAMAN =====================
PRIORITIES.SHAMAN = {
	Elemental = function()
		if not HasDebuff("target", "Flame Shock") then return S("Flame Shock") end
		return S("Lightning Bolt", "filler")
	end,
	Enhancement = function()
		if not HasBuff("player", "Windfury") then return S("Revisa tus totems", "Windfury / Strength") end
		return S("Stormstrike", "si esta listo, si no: Auto Attack")
	end,
	Restoration = function()
		return S("Healing Wave", "o Lesser Healing Wave segun urgencia")
	end,
}

-- ===================== DRUID =====================
PRIORITIES.DRUID = {
	Balance = function()
		if not HasDebuff("target", "Moonfire") then return S("Moonfire") end
		return S("Wrath", "filler")
	end,
	Feral = function()
		local form = GetShapeshiftForm()
		if form == 1 then return S("Maul", "tank, o Swipe si hay varios") end
		local cp = ComboPoints()
		if cp >= 5 then return S("Ferocious Bite") end
		return S("Shred", "por la espalda, o Claw")
	end,
	Restoration = function()
		return S("Healing Touch", "o Rejuvenation segun urgencia")
	end,
}

-- ===================== PALADIN =====================
PRIORITIES.PALADIN = {
	Holy = function()
		return S("Holy Light", "o Flash of Light segun urgencia")
	end,
	Protection = function()
		if not HasBuff("player", "Seal of Righteousness") then return S("Seal of Righteousness") end
		return S("Judgement", "si esta listo - manten el Seal activo")
	end,
	Retribution = function()
		if not HasBuff("player", "Seal of Command") then return S("Seal of Command") end
		return S("Judgement", "si esta listo - manten el Seal activo")
	end,
}

-- ------------------------------------------------------------
-- Actualiza el contenido visual del frame
-- ------------------------------------------------------------
local function SetDisplay(data)
	local texture = GetIconFor(data.name) or "Interface\\Icons\\INV_Misc_QuestionMark"
	frame.icon:SetTexture(texture)
	frame.icon:Show()
	frame.iconBorder:Show()
	frame.nameText:SetText(data.name or "")
	frame.noteText:SetText(data.note or "")
end

local function SetMessage(msg)
	frame.icon:Hide()
	frame.iconBorder:Hide()
	frame.nameText:SetText(msg)
	frame.noteText:SetText("")
end

-- ------------------------------------------------------------
-- Loop principal
-- ------------------------------------------------------------
local elapsedSince = 0
frame:SetScript("OnUpdate", function()
	elapsedSince = elapsedSince + arg1
	if elapsedSince < 0.2 then return end
	elapsedSince = 0

	local class, spec = GetCurrentSpec()
	if not class then
		SetMessage("Clase no soportada")
		return
	end
	specButton:SetText("Spec: " .. spec)

	if not HasTarget() then
		SetMessage("Selecciona un objetivo")
		return
	end

	local fn = PRIORITIES[class] and PRIORITIES[class][spec]
	if fn then
		SetDisplay(fn())
	else
		SetMessage("Sin datos para esta spec")
	end
end)

-- ------------------------------------------------------------
-- Menu de escala: /rh
-- ------------------------------------------------------------
local SCALE_OPTIONS = { 0.6, 0.75, 0.85, 1.0, 1.15, 1.3, 1.5, 1.75, 2.0 }

local scaleMenu = CreateFrame("Frame", "RotationHelperScaleMenu", UIParent, "UIDropDownMenuTemplate")

local function ScaleMenu_OnClick()
	RotationHelperDB.scale = this.value
	frame:SetScale(this.value)
	UIDropDownMenu_SetSelectedValue(scaleMenu, this.value)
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
UIDropDownMenu_SetWidth(90, scaleMenu)

SLASH_ROTATIONHELPER1 = "/rh"
SlashCmdList["ROTATIONHELPER"] = function(msg)
	ToggleDropDownMenu(1, nil, scaleMenu, "cursor", 0, 0)
end

-- ------------------------------------------------------------
-- Carga del addon
-- ------------------------------------------------------------
local evFrame = CreateFrame("Frame")
evFrame:RegisterEvent("ADDON_LOADED")
evFrame:SetScript("OnEvent", function()
	if arg1 == "RotationHelper" then
		RotationHelperDB = RotationHelperDB or { spec = {}, scale = 1.0 }
		if not RotationHelperDB.scale then RotationHelperDB.scale = 1.0 end
		frame:SetScale(RotationHelperDB.scale)
		local class, spec = GetCurrentSpec()
		if class then specButton:SetText("Spec: " .. spec) end
		DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99RotationHelper|r cargado. Escribe |cffffd200/rh|r para elegir el tamano del recuadro. Click en el boton de abajo para cambiar de spec.")
	end
end)
