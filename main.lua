
#version 2

shared = shared or {}
server = server or {}
client = client or {}

-- local module state to satisfy linter and keep temporary state tidy
local debugmode = false
local function DebugLog(msg)
	if debugmode then DebugPrint(msg) end
end
-- Gate global debug helpers to respect this module's debug flag
local _orig_DebugPrint = DebugPrint
local _orig_DebugWatch = DebugWatch
DebugPrint = function(...)
	if debugmode and _orig_DebugPrint then _orig_DebugPrint(...) end
end
DebugWatch = function(...)
	if debugmode and _orig_DebugWatch then _orig_DebugWatch(...) end
end
-- Localize hot engine lookups for Lua 5.1 hot paths.
local ApplyBodyImpulse = ApplyBodyImpulse
local ClearKey = ClearKey
local ClientCall = ClientCall
local GetBodyTransform = GetBodyTransform
local GetCameraTransform = GetCameraTransform
local GetFloat = GetFloat
local GetInt = GetInt
local GetPlayerTransform = GetPlayerTransform
local GetRandomFloat = GetRandomFloat
local GetShapeWorldTransform = GetShapeWorldTransform
local GetString = GetString
local GetTime = GetTime
local GetToolBody = GetToolBody
local GetToolLocationWorldTransform = GetToolLocationWorldTransform
local PlayLoop = PlayLoop
local QueryRaycast = QueryRaycast
local ServerCall = ServerCall
local SetBodyVelocity = SetBodyVelocity
local SetFloat = SetFloat
local SetInt = SetInt
local SetString = SetString
local Spawn = Spawn
local TransformToParentPoint = TransformToParentPoint
local TransformToParentVec = TransformToParentVec
local VecAdd = VecAdd
local VecDot = VecDot
local VecLength = VecLength
local VecNormalize = VecNormalize
local VecScale = VecScale
local VecSub = VecSub
local pcall = pcall
local hit, dist, normal, shape, hitpoint
local MP_SYNC = {
	blastLightRegistryPrefix = "level.bunkerbuster.cinematiclight",
	strikeEventRegistryPrefix = "level.bunkerbuster.strikeevent",
	spawnHandleMatchDistSq = 64.0,
	strikeTagOwner = "bunkerbuster_owner",
	strikeTagMode = "bunkerbuster_mode",
	strikeTagQueueId = "bunkerbuster_queueid",
	strikeTagTargetX = "bunkerbuster_target_x",
	strikeTagTargetY = "bunkerbuster_target_y",
	strikeTagTargetZ = "bunkerbuster_target_z",
	strikeTagBunkerDelay = "bunkerbuster_bunkerdelay",
	strikeTagYieldMul = "bunkerbuster_yieldmul",
	strikeTagScreenShakeMul = "bunkerbuster_screenshakemul",
	strikeTagClusterDispersionMul = "bunkerbuster_clusterdispersionmul",
	strikeTagClusterFuseMul = "bunkerbuster_clusterfusemul",
}
MP_SYNC.blastLightRegistrySeqKey = MP_SYNC.blastLightRegistryPrefix .. ".seq"
MP_SYNC.strikeEventRegistrySeqKey = MP_SYNC.strikeEventRegistryPrefix .. ".seq"
local BLAST_FX = {
	lightDuration = 2.15,
	lightPeak = 460.0,
	bounceProbeRange = 16.0,
	bounceProbeInterval = 0.09,
	bounceProbeCount = 5,
	bouncePeakScale = 0.09,
	occlusionInterval = 0.11,
	bloomPulseDuration = 0.34,
	bloomPulseStrength = 1.55,
}
local DEFAULT_BUNKER_DELAY = 0.07
local MIN_BUNKER_DELAY = 0.03
local MAX_BUNKER_DELAY = 5.00
local DEFAULT_PENALTY_COOLDOWN = 10
local MIN_PENALTY_COOLDOWN = 0
local MAX_PENALTY_COOLDOWN = 300
local POST_STRIKE_CUE_DELAY = 2.0
local DEFAULT_SIREN_DISTANCE = 50.0
local MIN_SIREN_DISTANCE = 0
local MAX_SIREN_DISTANCE = 100
local DEFAULT_EXPLOSION_SHAKE_ENABLED = 1
local DEFAULT_PROP_ENABLED = 1
local PROP_SETTINGS = {
	{
		key = "warhead",
		registryKey = "bunkerbuster.prop.warhead.enabled",
		persistedKey = "bunkerbuster.prop.warhead.enabled.persisted",
		savePersistedKey = "savegame.mod.bunkerbuster.prop.warhead.enabled.persisted",
		labelKey = "label_warhead_prop",
		label = "Standard missile",
		tooltipKey = "tooltip_warhead_prop",
		tooltip = "Choose whether the standard missile spawns armed or safe for all players. Safe missiles can still be spawned, but they cannot detonate.",
	},
	{
		key = "cluster",
		registryKey = "bunkerbuster.prop.cluster.enabled",
		persistedKey = "bunkerbuster.prop.cluster.enabled.persisted",
		savePersistedKey = "savegame.mod.bunkerbuster.prop.cluster.enabled.persisted",
		labelKey = "label_cluster_prop",
		label = "Cluster missile",
		tooltipKey = "tooltip_cluster_prop",
		tooltip = "Choose whether the cluster missile spawns armed or safe for all players. Safe missiles can still release panels and bomblets, but the bomblets will not detonate.",
	},
}
local MARKER_SIREN_ENGINE_DISTANCE_SCALE = 2.6
local MARKER_SIREN_ENGINE_DISTANCE_BIAS = 18.0
local MARKER_SIREN_ENGINE_DISTANCE_MIN = 26.0
local MARKER_SIREN_ENGINE_DISTANCE_MAX = 320.0
local BUNKER_TOOL_HAND_POSE = Transform(Vec(0.00, -0.02, -0.035), QuatEuler(0, 90, 0))
local BUNKER_REMOTE_TOOL_TRANSFORM = Transform(Vec(0.4, -0.4, -0.3), QuatEuler(0, 0, 0))
local HUD_RULE_BRIEF_DURATION = 6.0
local HUD_RULE_BRIEF_MAX_LINES = 4
local HUD_RULE_BRIEF_REASON = "BunkerBuster Settings updated"
local HUD_RULE_BRIEF_HOLD_GRACE = 0.20
local HUD_OUTCOME_TOAST_DURATION = 3.6
local HUD_OUTCOME_TOAST_MAX = 6
local HUD_SCATTER_RING_SEGMENTS = 28
local FUN_PRESET_SLOT_COUNT = 8
local FUN_PRESET_NAME_MAX_LEN = 28
local FUN_STORAGE_KEYS = {
	settings = {
		modV2 = "savegame.mod.bunkerbuster.funsettings.v2",
		legacyV2 = "bunkerbuster.funsettings.v2",
		modV1 = "savegame.mod.bunkerbuster.funsettings.v1",
		legacyV1 = "bunkerbuster.funsettings.v1",
	},
	presets = {
		modV2 = "savegame.mod.bunkerbuster.funpresets.v2",
		legacyV2 = "bunkerbuster.funpresets.v2",
		modV1 = "savegame.mod.bunkerbuster.funpresets.v1",
		legacyV1 = "bunkerbuster.funpresets.v1",
	},
}
local FUN_SETTINGS_SCHEMA = {
	{ key="randomLaunchDelayEnabled", label="Random launch delay chance", type="float", default=0, min=0, max=100, precision=0, unit="%", steps={1, 5, 10}, phase1=true, tooltip="Chance to replace the fixed 4-second launch delay with a random delay between Launch delay min and max." },
	{ key="sharedMarkers", label="Shared markers", type="bool", default=1, phase1=true, tooltip="If Off, only strike owner sees marker visuals." },
	{ key="sharedMarkerAudio", label="Shared marker audio", type="bool", default=1, phase1=true, tooltip="If Off, only strike owner hears marker siren audio." },
	{ key="randomModePerStrike", label="Random mode per strike chance", type="float", default=0, min=0, max=100, precision=0, unit="%", steps={1, 5, 10}, phase1=true, tooltip="Chance that a strike ignores the selected mode and picks a random enabled mode, with lower repeat chance." },
	{ key="noRoomForError", label="No room for error chance", type="float", default=0, min=0, max=100, precision=0, unit="%", steps={1, 5, 10}, phase1=true, tooltip="Chance that a confirmed strike cannot be cancelled after the second LMB." },
	{ key="markerColorRandomizer", label="Marker color randomizer", type="bool", default=0, tooltip="Randomize marker smoke color each time a marker is placed." },
	{ key="randomLaunchDelayMin", label="Launch delay min", type="float", default=0.00, min=0.00, max=10.00, precision=2, unit=" s", steps={0.01, 0.10, 1.00}, phase1=true, tooltip="Minimum launch delay used when Random launch delay chance triggers." },
	{ key="randomLaunchDelayMax", label="Launch delay max", type="float", default=10.00, min=0.00, max=10.00, precision=2, unit=" s", steps={0.01, 0.10, 1.00}, phase1=true, tooltip="Maximum launch delay used when Random launch delay chance triggers." },
	{ key="strikeScatterChance", label="Strike scatter chance", type="float", default=0, min=0, max=100, precision=0, unit="%", steps={1, 5, 10}, phase1=true, tooltip="Chance to offset strike target before launch. Higher values reduce precision." },
	{ key="strikeScatterRadius", label="Strike scatter radius", type="float", default=12.0, min=0, max=120, precision=1, unit=" m", steps={0.5, 2.0, 10.0}, phase1=true, tooltip="Maximum offset radius in meters when Strike scatter chance triggers." },
	{ key="cooldownVariance", label="Cooldown variance", type="float", default=0, min=0, max=100, precision=0, unit="%", steps={1, 5, 10}, phase1=true, tooltip="Chance to reroll cooldown between 0% and 200% total cooldown (0s..2x, max +100% bonus)." },
	{ key="bunkerDelayShiftChance", label="Bunker delay shift chance", type="float", default=0, min=0, max=100, precision=0, unit="%", steps={1, 5, 10}, phase1=true, tooltip="Chance that Bunker Buster delay shifts early or late." },
	{ key="bunkerEarlyShiftMax", label="Early shift max", type="float", default=0.00, min=0.00, max=2.00, precision=2, unit=" s", steps={0.01, 0.05, 0.25}, phase1=true, tooltip="Maximum early detonation shift applied when Bunker delay shift chance triggers." },
	{ key="bunkerLateShiftMax", label="Late shift max", type="float", default=0.00, min=0.00, max=2.00, precision=2, unit=" s", steps={0.01, 0.05, 0.25}, phase1=true, tooltip="Maximum late detonation shift applied when Bunker delay shift chance triggers." },
	{ key="clusterDispersionMultiplier", label="Cluster dispersion", type="float", default=1.00, min=0.50, max=2.50, precision=2, unit="x", steps={0.01, 0.05, 0.25}, tooltip="Each strike randomly rolls cluster spread between this value and x1.00. Lower = tighter pattern, higher = wider footprint." },
	{ key="clusterFuseVariance", label="Cluster fuse variance", type="float", default=0, min=0, max=100, precision=0, unit="%", steps={1, 5, 10}, tooltip="Randomizes bomblet fuse time by ±this percent each strike." },
	{ key="multiLaunchChance", label="Multi-launch chance", type="float", default=0, min=0, max=100, precision=0, unit="%", steps={1, 5, 10}, tooltip="Chance for extra strikes: #1=this %, #2=/3, #3=/9, #4=/27." },
}
local FUN_SETTINGS_META = {
	index = {},
	visible = {},
	keys = {},
	uiOrder = {
		"sharedMarkers",
		"sharedMarkerAudio",
		"markerColorRandomizer",
		"randomLaunchDelayEnabled",
		"randomLaunchDelayMin",
		"randomLaunchDelayMax",
		"randomModePerStrike",
		"strikeScatterChance",
		"strikeScatterRadius",
		"cooldownVariance",
		"multiLaunchChance",
		"bunkerDelayShiftChance",
		"bunkerEarlyShiftMax",
		"bunkerLateShiftMax",
		"clusterDispersionMultiplier",
		"clusterFuseVariance",
		"noRoomForError",
	},
}
for i = 1, #FUN_SETTINGS_SCHEMA do
	local def = FUN_SETTINGS_SCHEMA[i]
	FUN_SETTINGS_META.index[def.key] = def
	FUN_SETTINGS_META.keys[#FUN_SETTINGS_META.keys + 1] = def.key
end
for i = 1, #FUN_SETTINGS_META.uiOrder do
	local def = FUN_SETTINGS_META.index[FUN_SETTINGS_META.uiOrder[i]]
	if def then
		FUN_SETTINGS_META.visible[#FUN_SETTINGS_META.visible + 1] = def
	end
end

local L10N = {
	CLIENT_LANGUAGE_KEY = "savegame.mod.bunkerbuster.language",
	LANGUAGE_SEQUENCE = {"uk", "ru", "en", "fr", "it", "de", "es", "ja", "pl", "zh_cn"},
	LANGUAGE_DISPLAY_NAMES = {
		uk = "Українська",
		ru = "Русский",
		en = "English",
		fr = "Français",
		it = "Italiano",
		de = "Deutsch",
		es = "Español (España)",
		ja = "日本語",
		pl = "Polski",
		zh_cn = "简体中文",
	},
	LOCALIZATION_OVERRIDES = {},
}

function normalizeLanguageCode(raw)
	local code = string.lower(tostring(raw or ""))
	if code == "ua" then code = "uk" end
	if code == "zh" or code == "zh-cn" or code == "zh_cn" then code = "zh_cn" end
	if L10N.LANGUAGE_DISPLAY_NAMES[code] then
		return code
	end
	return "en"
end

function trForLanguage(languageCode, key, fallback, vars)
	local lang = L10N.LOCALIZATION_OVERRIDES[normalizeLanguageCode(languageCode)]
	local text = fallback or key
	if lang and lang[key] ~= nil then
		text = lang[key]
	end
	if vars then
		for token, value in pairs(vars) do
			text = string.gsub(text, "{" .. tostring(token) .. "}", tostring(value))
		end
	end
	return text
end

function tr(key, fallback, vars)
	return trForLanguage((client and client.languageCode) or "en", key, fallback, vars)
end

function formatLocalizedShortSeconds(valueText)
	return tostring(valueText or "") .. tr("unit_seconds_short", "s")
end

function formatLocalizedShortMeters(valueText)
	return tostring(valueText or "") .. tr("unit_meters_short", "m")
end

function formatLocalizedSettingsValue(valueText, unitText)
	local numberText = tostring(valueText or "")
	local rawUnit = tostring(unitText or "")
	local hasLeadingSpace = string.sub(rawUnit, 1, 1) == " "
	local trimmedUnit = string.gsub(rawUnit, "^%s+", "")
	local localizedUnit = trimmedUnit
	if trimmedUnit == "s" then
		localizedUnit = tr("unit_seconds_short", "s")
	elseif trimmedUnit == "m" then
		localizedUnit = tr("unit_meters_short", "m")
	end
	if localizedUnit == "" then
		return numberText
	end
	if hasLeadingSpace then
		return numberText .. " " .. localizedUnit
	end
	return numberText .. localizedUnit
end

local function normalizeEnabledFlag(value, defaultValue)
	if type(value) == "boolean" then
		return value and 1 or 0
	end
	if value == nil then
		value = defaultValue
	end
	return ((tonumber(value) or defaultValue or 0) ~= 0) and 1 or 0
end

local function getPropEnabledStateFromRegistry(index)
	local def = PROP_SETTINGS[index]
	if not def then
		return DEFAULT_PROP_ENABLED
	end
	local persisted = (GetFloat(def.persistedKey) == 1) or (GetFloat(def.savePersistedKey) == 1)
	local rawValue = GetFloat(def.registryKey)
	if not persisted and rawValue == nil then
		return DEFAULT_PROP_ENABLED
	end
	return normalizeEnabledFlag(rawValue, DEFAULT_PROP_ENABLED)
end

local function persistPropEnabledState(index, value)
	local def = PROP_SETTINGS[index]
	if not def then
		return DEFAULT_PROP_ENABLED
	end
	local normalized = normalizeEnabledFlag(value, DEFAULT_PROP_ENABLED)
	SetFloat(def.registryKey, normalized, true)
	SetFloat(def.persistedKey, 1, true)
	SetFloat(def.savePersistedKey, 1, true)
	return normalized
end

function getTeardownLanguageCode()
	local languageMap = {
		[0] = "en",
		[1] = "fr",
		[2] = "es",
		[3] = "it",
		[4] = "de",
		[5] = "zh_cn",
		[6] = "ja",
		[7] = "ru",
		[8] = "pl",
	}
	if type(UiGetLanguage) ~= "function" then
		return "en", false
	end
	local ok, languageIndex = pcall(UiGetLanguage)
	if not ok then
		return "en", false
	end
	return normalizeLanguageCode(languageMap[tonumber(languageIndex) or -1] or "en"), true
end

function getLanguageDisplayName(languageCode)
	return L10N.LANGUAGE_DISPLAY_NAMES[normalizeLanguageCode(languageCode)] or L10N.LANGUAGE_DISPLAY_NAMES.en
end

function getLanguageIndex(languageCode)
	local normalized = normalizeLanguageCode(languageCode)
	for i = 1, #L10N.LANGUAGE_SEQUENCE do
		if L10N.LANGUAGE_SEQUENCE[i] == normalized then
			return i
		end
	end
	return 3
end

function getLocalizedModeName(modeIndex, languageCode)
	if modeIndex == 1 then
		return trForLanguage(languageCode, "mode_bunker_buster", "Bunker Buster Mode")
	elseif modeIndex == 2 then
		return trForLanguage(languageCode, "mode_direct_attack", "Direct Attack Mode")
	end
	return trForLanguage(languageCode, "mode_cluster", "Cluster Mode")
end

function applyClientLanguage(languageCode, skipPersist)
	local normalized = normalizeLanguageCode(languageCode)
	client.languageCode = normalized
	client.modes = {
		getLocalizedModeName(1, normalized),
		getLocalizedModeName(2, normalized),
		getLocalizedModeName(3, normalized),
	}
	modes = client.modes
	if not skipPersist then
		SetString(L10N.CLIENT_LANGUAGE_KEY, normalized, true)
	end
end

function getFunSettingLabel(def)
	return tr("fun_label_" .. tostring(def.key or ""), def.label or tostring(def.key or ""))
end

function getFunSettingTooltip(def)
	return tr("fun_tooltip_" .. tostring(def.key or ""), def.tooltip or "")
end

function getPremadePresetLabel(preset, index)
	return tr("preset_" .. tostring(preset and preset.key or index or "") .. "_label", (preset and preset.label) or ("Preset " .. tostring(index or 0)))
end

function getPremadePresetSummary(preset)
	return tr("preset_" .. tostring(preset and preset.key or "") .. "_summary", (preset and preset.summary) or "Ready preset")
end

function getPremadePresetTooltip(preset)
	local tooltip = tr("preset_" .. tostring(preset and preset.key or "") .. "_tooltip", (preset and preset.tooltip) or "Apply ready preset Core + Extra Fun values.")
	local localizedCore = tr("tab_core", "Core")
	tooltip = string.gsub(tooltip, "Core", localizedCore)
	return tooltip
end

L10N.LOCALIZATION_OVERRIDES.uk = {
	pause_menu_settings = "Налаштування BunkerBuster",
	settings_title = "Налаштування BunkerBuster",
	settings_subtitle_host = "Конфігурація матчу лише для хоста",
	settings_subtitle_client = "Перегляд конфігурації матчу хоста",
	settings_language_note = "Мова застосовується лише локально для вас",
	tab_core = "Основне",
	tab_fun = "Extra Fun",
	tab_presets = "Пресети",
	button_save = "Зберегти",
	button_saved = "Збережено",
	button_reset = "Скинути",
	button_close = "Закрити",
	button_delete = "Видалити",
	button_back = "Назад",
	button_on = "Увімк.",
	button_off = "Вимк.",
	button_load = "Завантаж.",
	button_rename = "Перейм.",
	button_apply = "Застос.",
	button_applied = "Готово",
	button_cancel = "Скас.",
	state_enabled = "Увімкнено",
	state_disabled = "Вимкнено",
	state_saved = "Збережено",
	state_empty = "Порожньо",
	value_apply_all = "Для всіх",
	value_ready_preset = "Готовий пресет",
	section_reload_per_mode = "Перезарядка для режимів",
	section_extra_fun_modifiers = "Модифікатори Extra Fun",
	section_ready_presets = "Готові пресети",
	section_mode_availability = "Доступність режимів",
	section_other_settings = "Інші налаштування",
	section_language = "Інтерфейс",
	section_host_presets = "Пресети хоста",
	label_global = "Глобально",
	tooltip_global = "Змінити час перезарядки для всіх режимів ракети одразу.",
	label_marker_siren_distance = "Дистанція сирени маркера",
	tooltip_marker_siren_distance = "Ефективний радіус чутності сирени маркера з урахуванням затухання. 0 м вимикає сирену.",
	label_bunker_delay = "Затримка ракети Bunker Buster",
	tooltip_bunker_delay = "Затримка перед основною детонацією Bunker Buster після спрацювання при ударі.",
	label_penalty_cooldown = "Штрафна перезарядка",
	tooltip_penalty_cooldown = "Штрафний кулдаун після скасування запуску вже після підтвердження цілі.",
	label_explosion_camera_shake = "Тряска камери від вибуху",
	tooltip_explosion_camera_shake = "Увімкнути або вимкнути тряску камери від вибухів ракети та суббоєприпасів для всіх гравців.",
	label_language = "Мова",
	tooltip_language = "Локальна мова інтерфейсу цього мода. Не впливає на інших гравців і не скидається кнопкою Reset.",
	tooltip_mode_cooldown = "Тривалість кулдауну після пострілу в режимі {mode}. Під час цього перезарядження всі режими заблоковані.",
	tooltip_mode_enable = "Увімкнути або вимкнути режим {mode} для всіх гравців.",
	tooltip_ready_preset = "Застосувати готовий пресет Core + Extra Fun.",
	tooltip_host_preset = "Зберегти або завантажити повну конфігурацію хоста (Core + Extra Fun). Rename дозволяє дати слоту власну назву.",
	preset_slot = "Пресет {slot}",
	rename_preset_title = "Перейменувати пресет {slot}",
	rename_preset_tooltip = "Вводьте літери/цифри (макс. {max}). Enter застосовує, Esc скасовує. Порожнє значення повертає стандартну назву слота.",
	rename_preset_placeholder = "Введіть назву (порожньо = стандартно)",
	hud_mode_bunker_buster = "РЕЖИМ: Bunker Buster (R)",
	hud_mode_direct_attack = "РЕЖИМ: Пряма атака (R)",
	hud_mode_cluster = "РЕЖИМ: Касетний (R)",
	hud_active_fun_rules = "Активні fun-правила: {count}",
	hud_mode_disabled = "РЕЖИМ ВИМКНЕНО",
	hud_reload_time = "Час перезарядки: {seconds}",
	unit_seconds_short = "с",
	unit_meters_short = "м",
	hud_penalty = "ШТРАФ: {seconds}",
	hud_reloading = "ПЕРЕЗАРЯДКА: {seconds}",
	mode_bunker_buster = "Режим Bunker Buster",
	mode_direct_attack = "Режим прямої атаки",
	mode_cluster = "Касетний режим",
}

L10N.LOCALIZATION_OVERRIDES.ru = {
	pause_menu_settings = "Настройки BunkerBuster",
	settings_title = "Настройки BunkerBuster",
	settings_subtitle_host = "Конфигурация матча только для хоста",
	settings_subtitle_client = "Просмотр конфигурации матча хоста",
	settings_language_note = "Язык применяется только локально у вас",
	tab_core = "Основное",
	tab_fun = "Extra Fun",
	tab_presets = "Пресеты",
	button_save = "Сохранить",
	button_saved = "Сохранено",
	button_reset = "Сброс",
	button_close = "Закрыть",
	button_delete = "Удалить",
	button_back = "Назад",
	button_on = "Вкл.",
	button_off = "Выкл.",
	button_load = "Загруз.",
	button_rename = "Переим.",
	button_apply = "Примен.",
	button_applied = "Готово",
	button_cancel = "Отмена",
	state_enabled = "Включено",
	state_disabled = "Выключено",
	state_saved = "Сохранено",
	state_empty = "Пусто",
	value_apply_all = "Для всех",
	value_ready_preset = "Готовый пресет",
	section_reload_per_mode = "Перезарядка по режимам",
	section_extra_fun_modifiers = "Модификаторы Extra Fun",
	section_ready_presets = "Готовые пресеты",
	section_mode_availability = "Доступность режимов",
	section_other_settings = "Другие настройки",
	section_language = "Интерфейс",
	section_host_presets = "Пресеты хоста",
	label_global = "Глобально",
	tooltip_global = "Изменить время перезарядки сразу для всех режимов ракеты.",
	label_marker_siren_distance = "Дистанция сирены маркера",
	tooltip_marker_siren_distance = "Эффективный радиус слышимости сирены маркера с учетом затухания. 0 м отключает сирену.",
	label_bunker_delay = "Задержка ракеты Bunker Buster",
	tooltip_bunker_delay = "Задержка перед основной детонацией Bunker Buster после срабатывания при ударе.",
	label_penalty_cooldown = "Штрафная перезарядка",
	tooltip_penalty_cooldown = "Штрафной кулдаун после отмены запуска уже после подтверждения цели.",
	label_explosion_camera_shake = "Тряска камеры от взрыва",
	tooltip_explosion_camera_shake = "Включить или отключить тряску камеры от взрывов ракеты и суббоеприпасов для всех игроков.",
	label_language = "Язык",
	tooltip_language = "Локальный язык интерфейса этого мода. Не влияет на других игроков и не сбрасывается кнопкой Reset.",
	tooltip_mode_cooldown = "Длительность кулдауна после выстрела в режиме {mode}. Во время этой перезарядки все режимы заблокированы.",
	tooltip_mode_enable = "Включить или отключить режим {mode} для всех игроков.",
	tooltip_ready_preset = "Применить готовый пресет Core + Extra Fun.",
	tooltip_host_preset = "Сохранение и загрузка полной конфигурации хоста (Core + Extra Fun). Rename позволяет задать слоту свое имя.",
	preset_slot = "Пресет {slot}",
	rename_preset_title = "Переименовать пресет {slot}",
	rename_preset_tooltip = "Вводите буквы/цифры (макс. {max}). Enter применяет, Esc отменяет. Пустое значение возвращает стандартное имя слота.",
	rename_preset_placeholder = "Введите имя (пусто = стандартно)",
	hud_mode_bunker_buster = "РЕЖИМ: Bunker Buster (R)",
	hud_mode_direct_attack = "РЕЖИМ: Прямая атака (R)",
	hud_mode_cluster = "РЕЖИМ: Кассетный (R)",
	hud_active_fun_rules = "Активные fun-правила: {count}",
	hud_mode_disabled = "РЕЖИМ ВЫКЛЮЧЕН",
	hud_reload_time = "Время перезарядки: {seconds}",
	unit_seconds_short = "с",
	unit_meters_short = "м",
	hud_penalty = "ШТРАФ: {seconds}",
	hud_reloading = "ПЕРЕЗАРЯДКА: {seconds}",
	mode_bunker_buster = "Режим Bunker Buster",
	mode_direct_attack = "Режим прямой атаки",
	mode_cluster = "Кассетный режим",
}

L10N.LOCALIZATION_OVERRIDES.fr = {
	pause_menu_settings = "Parametres BunkerBuster",
	settings_title = "Parametres BunkerBuster",
	settings_subtitle_host = "Configuration de partie reservee a l'hote",
	settings_subtitle_client = "Consultation de la configuration de l'hote",
	settings_language_note = "La langue s'applique uniquement localement",
	tab_core = "Base",
	tab_fun = "Extra Fun",
	tab_presets = "Presets",
	button_save = "Sauver",
	button_saved = "Sauve",
	button_reset = "Reset",
	button_close = "Fermer",
	button_delete = "Suppr.",
	button_back = "Retour",
	button_on = "On",
	button_off = "Off",
	button_load = "Charger",
	button_rename = "Renom.",
	button_apply = "Appliquer",
	button_applied = "Actif",
	button_cancel = "Annuler",
	state_enabled = "Active",
	state_disabled = "Desactive",
	state_saved = "Sauve",
	state_empty = "Vide",
	value_apply_all = "Tout appliquer",
	value_ready_preset = "Preset pret",
	section_reload_per_mode = "Rechargement par mode",
	section_extra_fun_modifiers = "Modificateurs Extra Fun",
	section_ready_presets = "Presets prets",
	section_mode_availability = "Disponibilite des modes",
	section_other_settings = "Autres reglages",
	section_language = "Interface",
	section_host_presets = "Presets de l'hote",
	label_global = "Global",
	tooltip_global = "Ajuste le temps de rechargement de tous les modes de missile en une seule fois.",
	label_marker_siren_distance = "Portee de la sirene du marqueur",
	tooltip_marker_siren_distance = "Rayon audible effectif de la sirene du marqueur (attenuation incluse). 0 m la desactive.",
	label_bunker_delay = "Delai du missile Bunker Buster",
	tooltip_bunker_delay = "Delai avant la detonation principale du Bunker Buster apres l'impact.",
	label_penalty_cooldown = "Cooldown de penalite",
	tooltip_penalty_cooldown = "Cooldown de penalite applique quand le tir est annule apres confirmation de la cible.",
	label_explosion_camera_shake = "Secousse de camera des explosions",
	tooltip_explosion_camera_shake = "Active ou desactive la secousse de camera causee par les explosions de missile et de sous-munitions pour tous les joueurs.",
	label_language = "Langue",
	tooltip_language = "Langue locale de l'interface du mod. N'affecte pas les autres joueurs et n'est pas remise a zero par Reset.",
	tooltip_mode_cooldown = "Duree du cooldown apres un tir en mode {mode}. Pendant ce rechargement, tous les modes sont verrouilles.",
	tooltip_mode_enable = "Active ou desactive le mode {mode} pour tous les joueurs.",
	tooltip_ready_preset = "Appliquer un preset Core + Extra Fun.",
	tooltip_host_preset = "Sauvegarde/chargement de la configuration complete de l'hote (Core + Extra Fun). Rename permet de donner un nom personnalise au slot.",
	preset_slot = "Preset {slot}",
	rename_preset_title = "Renommer le preset {slot}",
	rename_preset_tooltip = "Lettres/chiffres uniquement (max {max}). Entree pour appliquer, Echap pour annuler. Une valeur vide restaure le nom par defaut.",
	rename_preset_placeholder = "Entrer un nom (vide = defaut)",
	hud_mode_bunker_buster = "MODE : Bunker Buster (R)",
	hud_mode_direct_attack = "MODE : Attaque directe (R)",
	hud_mode_cluster = "MODE : Cluster (R)",
	hud_active_fun_rules = "Regles fun actives : {count}",
	hud_mode_disabled = "MODE DESACTIVE",
	hud_reload_time = "Rechargement : {seconds}",
	unit_seconds_short = "s",
	unit_meters_short = "m",
	hud_penalty = "PENALITE : {seconds}",
	hud_reloading = "RECHARGEMENT : {seconds}",
	mode_bunker_buster = "Mode Bunker Buster",
	mode_direct_attack = "Mode attaque directe",
	mode_cluster = "Mode cluster",
}

L10N.LOCALIZATION_OVERRIDES.it = {
	pause_menu_settings = "Impostazioni BunkerBuster",
	settings_title = "Impostazioni BunkerBuster",
	settings_subtitle_host = "Configurazione partita solo host",
	settings_subtitle_client = "Visualizzazione configurazione host",
	settings_language_note = "La lingua si applica solo localmente",
	tab_core = "Core",
	tab_fun = "Extra Fun",
	tab_presets = "Preset",
	button_save = "Salva",
	button_saved = "Salvato",
	button_reset = "Reset",
	button_close = "Chiudi",
	button_delete = "Elimina",
	button_back = "Indietro",
	button_on = "On",
	button_off = "Off",
	button_load = "Carica",
	button_rename = "Rinom.",
	button_apply = "Applica",
	button_applied = "Attivo",
	button_cancel = "Annulla",
	state_enabled = "Attivo",
	state_disabled = "Disattivo",
	state_saved = "Salvato",
	state_empty = "Vuoto",
	value_apply_all = "Tutti",
	value_ready_preset = "Preset pronto",
	section_reload_per_mode = "Ricarica per modalita",
	section_extra_fun_modifiers = "Modificatori Extra Fun",
	section_ready_presets = "Preset pronti",
	section_mode_availability = "Disponibilita modalita",
	section_other_settings = "Altre impostazioni",
	section_language = "Interfaccia",
	section_host_presets = "Preset host",
	label_global = "Globale",
	tooltip_global = "Regola il tempo di ricarica di tutte le modalita missile insieme.",
	label_marker_siren_distance = "Distanza sirena marcatore",
	tooltip_marker_siren_distance = "Raggio udibile effettivo della sirena del marcatore (con attenuazione). 0 m la disattiva.",
	label_bunker_delay = "Ritardo missile Bunker Buster",
	tooltip_bunker_delay = "Ritardo prima della detonazione principale del Bunker Buster dopo l'impatto.",
	label_penalty_cooldown = "Cooldown penalita",
	tooltip_penalty_cooldown = "Cooldown di penalita applicato quando il lancio viene annullato dopo la conferma del bersaglio.",
	label_explosion_camera_shake = "Scossa camera da esplosione",
	tooltip_explosion_camera_shake = "Attiva o disattiva la scossa della camera causata dalle esplosioni del missile e delle submunizioni per tutti i giocatori.",
	label_language = "Lingua",
	tooltip_language = "Lingua locale dell'interfaccia della mod. Non influisce sugli altri giocatori e non viene resettata da Reset.",
	tooltip_mode_cooldown = "Durata del cooldown dopo aver sparato in modalita {mode}. Durante questa ricarica tutte le modalita sono bloccate.",
	tooltip_mode_enable = "Attiva o disattiva la modalita {mode} per tutti i giocatori.",
	tooltip_ready_preset = "Applica un preset Core + Extra Fun.",
	tooltip_host_preset = "Salva/carica la configurazione completa host (Core + Extra Fun). Rename permette di assegnare un nome personalizzato allo slot.",
	preset_slot = "Preset {slot}",
	rename_preset_title = "Rinomina preset {slot}",
	rename_preset_tooltip = "Inserisci lettere/numeri (max {max}). Invio applica, Esc annulla. Un valore vuoto ripristina il nome predefinito.",
	rename_preset_placeholder = "Inserisci nome (vuoto = predefinito)",
	hud_mode_bunker_buster = "MODALITA: Bunker Buster (R)",
	hud_mode_direct_attack = "MODALITA: Attacco diretto (R)",
	hud_mode_cluster = "MODALITA: Cluster (R)",
	hud_active_fun_rules = "Regole fun attive: {count}",
	hud_mode_disabled = "MODALITA DISATTIVATA",
	hud_reload_time = "Ricarica: {seconds}",
	unit_seconds_short = "s",
	unit_meters_short = "m",
	hud_penalty = "PENALITA: {seconds}",
	hud_reloading = "RICARICA: {seconds}",
	mode_bunker_buster = "Modalita Bunker Buster",
	mode_direct_attack = "Modalita attacco diretto",
	mode_cluster = "Modalita cluster",
}

L10N.LOCALIZATION_OVERRIDES.de = {
	pause_menu_settings = "BunkerBuster-Einstellungen",
	settings_title = "BunkerBuster-Einstellungen",
	settings_subtitle_host = "Match-Konfiguration nur fur den Host",
	settings_subtitle_client = "Ansicht der Host-Konfiguration",
	settings_language_note = "Die Sprache gilt nur lokal fur dich",
	tab_core = "Core",
	tab_fun = "Extra Fun",
	tab_presets = "Presets",
	button_save = "Speichern",
	button_saved = "Gespeichert",
	button_reset = "Reset",
	button_close = "Schliessen",
	button_delete = "Loschen",
	button_back = "Zuruck",
	button_on = "An",
	button_off = "Aus",
	button_load = "Laden",
	button_rename = "Umben.",
	button_apply = "Anwenden",
	button_applied = "Aktiv",
	button_cancel = "Abbruch",
	state_enabled = "Aktiviert",
	state_disabled = "Deaktiviert",
	state_saved = "Gespeichert",
	state_empty = "Leer",
	value_apply_all = "Alle",
	value_ready_preset = "Fertiges Preset",
	section_reload_per_mode = "Nachladezeit pro Modus",
	section_extra_fun_modifiers = "Extra-Fun-Modifikatoren",
	section_ready_presets = "Fertige Presets",
	section_mode_availability = "Modus-Verfugbarkeit",
	section_other_settings = "Weitere Einstellungen",
	section_language = "Benutzeroberfläche",
	section_host_presets = "Host-Presets",
	label_global = "Global",
	tooltip_global = "Passt die Nachladezeit fur alle Raketenmodi gleichzeitig an.",
	label_marker_siren_distance = "Marker-Sirenenreichweite",
	tooltip_marker_siren_distance = "Effektiver Horbereich der Marker-Sirene inklusive Abfall. 0 m deaktiviert die Sirene.",
	label_bunker_delay = "Bunker-Buster-Raketenverzogerung",
	tooltip_bunker_delay = "Verzogerung bis zur Hauptdetonation des Bunker Buster nach dem Aufschlag.",
	label_penalty_cooldown = "Straf-Cooldown",
	tooltip_penalty_cooldown = "Straf-Cooldown beim Abbruch nach Zielbestatigung.",
	label_explosion_camera_shake = "Kameraerschutterung bei Explosionen",
	tooltip_explosion_camera_shake = "Aktiviert oder deaktiviert die Kameraerschutterung durch Raketen- und Bomblet-Explosionen fur alle Spieler.",
	label_language = "Sprache",
	tooltip_language = "Lokale Sprache fur die Mod-Oberflache. Betrifft keine anderen Spieler und wird durch Reset nicht verandert.",
	tooltip_mode_cooldown = "Cooldown-Dauer nach einem Schuss im Modus {mode}. Wahrenddessen sind alle Modi gesperrt.",
	tooltip_mode_enable = "Aktiviert oder deaktiviert den Modus {mode} fur alle Spieler.",
	tooltip_ready_preset = "Ein fertiges Core + Extra Fun-Preset anwenden.",
	tooltip_host_preset = "Vollstandige Host-Konfiguration speichern/laden (Core + Extra Fun). Rename vergibt einen eigenen Slot-Namen.",
	preset_slot = "Preset {slot}",
	rename_preset_title = "Preset {slot} umbenennen",
	rename_preset_tooltip = "Buchstaben/Zahlen eingeben (max. {max}). Enter ubernimmt, Esc bricht ab. Leer = Standardname.",
	rename_preset_placeholder = "Name eingeben (leer = Standard)",
	hud_mode_bunker_buster = "MODUS: Bunker Buster (R)",
	hud_mode_direct_attack = "MODUS: Direktangriff (R)",
	hud_mode_cluster = "MODUS: Cluster (R)",
	hud_active_fun_rules = "Aktive Fun-Regeln: {count}",
	hud_mode_disabled = "MODUS DEAKTIVIERT",
	hud_reload_time = "Nachladezeit: {seconds}",
	unit_seconds_short = "s",
	unit_meters_short = "m",
	hud_penalty = "STRAFE: {seconds}",
	hud_reloading = "NACHLADEN: {seconds}",
	mode_bunker_buster = "Bunker-Buster-Modus",
	mode_direct_attack = "Direktangriff-Modus",
	mode_cluster = "Cluster-Modus",
}

L10N.LOCALIZATION_OVERRIDES.es = {
	pause_menu_settings = "Ajustes de BunkerBuster",
	settings_title = "Ajustes de BunkerBuster",
	settings_subtitle_host = "Configuracion de partida solo para el host",
	settings_subtitle_client = "Vista de la configuracion del host",
	settings_language_note = "El idioma solo se aplica localmente",
	tab_core = "Core",
	tab_fun = "Extra Fun",
	tab_presets = "Presets",
	button_save = "Guardar",
	button_saved = "Guardado",
	button_reset = "Reset",
	button_close = "Cerrar",
	button_delete = "Borrar",
	button_back = "Atras",
	button_on = "On",
	button_off = "Off",
	button_load = "Cargar",
	button_rename = "Renom.",
	button_apply = "Aplicar",
	button_applied = "Activo",
	button_cancel = "Cancelar",
	state_enabled = "Activado",
	state_disabled = "Desactivado",
	state_saved = "Guardado",
	state_empty = "Vacio",
	value_apply_all = "Todos",
	value_ready_preset = "Preset listo",
	section_reload_per_mode = "Recarga por modo",
	section_extra_fun_modifiers = "Modificadores Extra Fun",
	section_ready_presets = "Presets listos",
	section_mode_availability = "Disponibilidad de modos",
	section_other_settings = "Otros ajustes",
	section_language = "Interfaz",
	section_host_presets = "Presets del host",
	label_global = "Global",
	tooltip_global = "Ajusta el tiempo de recarga de todos los modos de misiles a la vez.",
	label_marker_siren_distance = "Distancia de la sirena del marcador",
	tooltip_marker_siren_distance = "Radio audible efectivo de la sirena del marcador (con atenuacion). 0 m la desactiva.",
	label_bunker_delay = "Retardo del misil Bunker Buster",
	tooltip_bunker_delay = "Retardo antes de la detonacion principal del Bunker Buster tras el impacto.",
	label_penalty_cooldown = "Cooldown de penalizacion",
	tooltip_penalty_cooldown = "Cooldown de penalizacion aplicado cuando el lanzamiento se cancela tras confirmar el objetivo.",
	label_explosion_camera_shake = "Sacudida de camara por explosion",
	tooltip_explosion_camera_shake = "Activa o desactiva la sacudida de camara causada por explosiones del misil y submuniciones para todos los jugadores.",
	label_language = "Idioma",
	tooltip_language = "Idioma local de la interfaz del mod. No afecta a otros jugadores y Reset no lo cambia.",
	tooltip_mode_cooldown = "Duracion del cooldown tras disparar en el modo {mode}. Durante esta recarga todos los modos quedan bloqueados.",
	tooltip_mode_enable = "Activa o desactiva el modo {mode} para todos los jugadores.",
	tooltip_ready_preset = "Aplicar un preset listo de Core + Extra Fun.",
	tooltip_host_preset = "Guardar/cargar la configuracion completa del host (Core + Extra Fun). Rename permite poner un nombre personalizado al slot.",
	preset_slot = "Preset {slot}",
	rename_preset_title = "Renombrar preset {slot}",
	rename_preset_tooltip = "Escribe letras/numeros (max. {max}). Enter aplica, Esc cancela. Vacio restaura el nombre predeterminado.",
	rename_preset_placeholder = "Escribe un nombre (vacio = predeterminado)",
	hud_mode_bunker_buster = "MODO: Bunker Buster (R)",
	hud_mode_direct_attack = "MODO: Ataque directo (R)",
	hud_mode_cluster = "MODO: Racimo (R)",
	hud_active_fun_rules = "Reglas fun activas: {count}",
	hud_mode_disabled = "MODO DESACTIVADO",
	hud_reload_time = "Recarga: {seconds}",
	unit_seconds_short = "s",
	unit_meters_short = "m",
	hud_penalty = "PENALIZACION: {seconds}",
	hud_reloading = "RECARGANDO: {seconds}",
	mode_bunker_buster = "Modo Bunker Buster",
	mode_direct_attack = "Modo de ataque directo",
	mode_cluster = "Modo de racimo",
}

L10N.LOCALIZATION_OVERRIDES.ja = {
	pause_menu_settings = "BunkerBuster設定",
	settings_title = "BunkerBuster設定",
	settings_subtitle_host = "ホスト専用のマッチ設定",
	settings_subtitle_client = "ホスト設定の閲覧",
	settings_language_note = "言語は自分の環境にのみ適用されます",
	tab_core = "コア",
	tab_fun = "Extra Fun",
	tab_presets = "プリセット",
	button_save = "保存",
	button_saved = "保存済み",
	button_reset = "リセット",
	button_close = "閉じる",
	button_delete = "削除",
	button_back = "戻る",
	button_on = "オン",
	button_off = "オフ",
	button_load = "読込",
	button_rename = "名前変更",
	button_apply = "適用",
	button_applied = "適用中",
	button_cancel = "取消",
	state_enabled = "有効",
	state_disabled = "無効",
	state_saved = "保存済み",
	state_empty = "空",
	value_apply_all = "全体適用",
	value_ready_preset = "完成プリセット",
	section_reload_per_mode = "モード別リロード時間",
	section_extra_fun_modifiers = "Extra Fun修飾子",
	section_ready_presets = "完成プリセット",
	section_mode_availability = "モード有効状態",
	section_other_settings = "その他の設定",
	section_language = "ユーザーインターフェース",
	section_host_presets = "ホストプリセット",
	label_global = "全体",
	tooltip_global = "全ミサイルモードのリロード時間をまとめて調整します。",
	label_marker_siren_distance = "マーカーサイレン距離",
	tooltip_marker_siren_distance = "マーカーサイレンの実効可聴半径です。0 mで無効化します。",
	label_bunker_delay = "Bunker Busterミサイル遅延",
	tooltip_bunker_delay = "着弾トリガー後にBunker Buster本体が爆発するまでの遅延です。",
	label_penalty_cooldown = "ペナルティクールダウン",
	tooltip_penalty_cooldown = "目標確定後に発射をキャンセルした時に適用されるペナルティです。",
	label_explosion_camera_shake = "爆発カメラシェイク",
	tooltip_explosion_camera_shake = "ミサイルや子爆弾の爆発によるカメラシェイクを全プレイヤー向けに切り替えます。",
	label_language = "言語",
	tooltip_language = "このMODのローカルUI言語です。他のプレイヤーには影響せず、Resetでも変更されません。",
	tooltip_mode_cooldown = "{mode}で発射した後のクールダウン時間です。この間は全モードがロックされます。",
	tooltip_mode_enable = "全プレイヤーに対して{mode}を有効または無効にします。",
	tooltip_ready_preset = "Core + Extra Funの完成プリセットを適用します。",
	tooltip_host_preset = "ホストの完全設定(Core + Extra Fun)を保存/読込します。Renameで任意のスロット名を付けられます。",
	preset_slot = "プリセット {slot}",
	rename_preset_title = "プリセット {slot} の名前変更",
	rename_preset_tooltip = "文字/数字を入力してください(最大{max})。Enterで適用、Escでキャンセル。空欄で既定名に戻ります。",
	rename_preset_placeholder = "名前を入力 (空欄 = 既定)",
	hud_mode_bunker_buster = "モード: Bunker Buster (R)",
	hud_mode_direct_attack = "モード: 直接攻撃 (R)",
	hud_mode_cluster = "モード: クラスター (R)",
	hud_active_fun_rules = "有効なfunルール: {count}",
	hud_mode_disabled = "モード無効",
	hud_reload_time = "リロード時間: {seconds}",
	unit_seconds_short = "秒",
	unit_meters_short = "m",
	hud_penalty = "ペナルティ: {seconds}",
	hud_reloading = "リロード中: {seconds}",
	mode_bunker_buster = "Bunker Busterモード",
	mode_direct_attack = "直接攻撃モード",
	mode_cluster = "クラスターモード",
}

L10N.LOCALIZATION_OVERRIDES.pl = {
	pause_menu_settings = "Ustawienia BunkerBuster",
	settings_title = "Ustawienia BunkerBuster",
	settings_subtitle_host = "Konfiguracja meczu tylko dla hosta",
	settings_subtitle_client = "Podglad konfiguracji hosta",
	settings_language_note = "Jezyk dotyczy tylko lokalnie ciebie",
	tab_core = "Core",
	tab_fun = "Extra Fun",
	tab_presets = "Presety",
	button_save = "Zapisz",
	button_saved = "Zapisano",
	button_reset = "Reset",
	button_close = "Zamknij",
	button_delete = "Usun",
	button_back = "Wstecz",
	button_on = "On",
	button_off = "Off",
	button_load = "Wczytaj",
	button_rename = "Zmien nazwe",
	button_apply = "Zastosuj",
	button_applied = "Aktywne",
	button_cancel = "Anuluj",
	state_enabled = "Wlaczone",
	state_disabled = "Wylaczone",
	state_saved = "Zapisano",
	state_empty = "Puste",
	value_apply_all = "Wszystko",
	value_ready_preset = "Gotowy preset",
	section_reload_per_mode = "Przeladowanie dla trybow",
	section_extra_fun_modifiers = "Modyfikatory Extra Fun",
	section_ready_presets = "Gotowe presety",
	section_mode_availability = "Dostepnosc trybow",
	section_other_settings = "Inne ustawienia",
	section_language = "Interfejs użytkownika",
	section_host_presets = "Presety hosta",
	label_global = "Globalnie",
	tooltip_global = "Dostosuj czas przeladowania wszystkich trybow rakiet naraz.",
	label_marker_siren_distance = "Zasieg syreny markera",
	tooltip_marker_siren_distance = "Efektywny slyszalny zasieg syreny markera z uwzglednieniem tlumienia. 0 m ja wylacza.",
	label_bunker_delay = "Opoznienie pocisku Bunker Buster",
	tooltip_bunker_delay = "Opoznienie przed glowna detonacja Bunker Buster po trafieniu.",
	label_penalty_cooldown = "Kara czasu odnowienia",
	tooltip_penalty_cooldown = "Kara cooldown nakladana po anulowaniu odpalenia po potwierdzeniu celu.",
	label_explosion_camera_shake = "Drganie kamery po wybuchu",
	tooltip_explosion_camera_shake = "Wlacza lub wylacza drganie kamery spowodowane wybuchami rakiet i subamunicji dla wszystkich graczy.",
	label_language = "Jezyk",
	tooltip_language = "Lokalny jezyk interfejsu tego moda. Nie wplywa na innych graczy i nie jest resetowany przez Reset.",
	tooltip_mode_cooldown = "Czas odnowienia po strzale w trybie {mode}. W trakcie przeladowania wszystkie tryby sa zablokowane.",
	tooltip_mode_enable = "Wlacza lub wylacza tryb {mode} dla wszystkich graczy.",
	tooltip_ready_preset = "Zastosuj gotowy preset Core + Extra Fun.",
	tooltip_host_preset = "Zapis/Wczytanie pelnej konfiguracji hosta (Core + Extra Fun). Rename pozwala nadac wlasna nazwe slotowi.",
	preset_slot = "Preset {slot}",
	rename_preset_title = "Zmien nazwe presetu {slot}",
	rename_preset_tooltip = "Wpisz litery/cyfry (max {max}). Enter zatwierdza, Esc anuluje. Puste pole przywraca nazwe domyslna.",
	rename_preset_placeholder = "Wpisz nazwe (puste = domyslna)",
	hud_mode_bunker_buster = "TRYB: Bunker Buster (R)",
	hud_mode_direct_attack = "TRYB: Atak bezposredni (R)",
	hud_mode_cluster = "TRYB: Kasetowy (R)",
	hud_active_fun_rules = "Aktywne zasady fun: {count}",
	hud_mode_disabled = "TRYB WYLACZONY",
	hud_reload_time = "Przeladowanie: {seconds}",
	unit_seconds_short = "s",
	unit_meters_short = "m",
	hud_penalty = "KARA: {seconds}",
	hud_reloading = "PRZELADOWANIE: {seconds}",
	mode_bunker_buster = "Tryb Bunker Buster",
	mode_direct_attack = "Tryb ataku bezposredniego",
	mode_cluster = "Tryb kasetowy",
}

L10N.LOCALIZATION_OVERRIDES.zh_cn = {
	pause_menu_settings = "BunkerBuster设置",
	settings_title = "BunkerBuster设置",
	settings_subtitle_host = "仅主机可修改的对局配置",
	settings_subtitle_client = "查看主机对局配置",
	settings_language_note = "语言只在你的本地生效",
	tab_core = "核心",
	tab_fun = "Extra Fun",
	tab_presets = "预设",
	button_save = "保存",
	button_saved = "已保存",
	button_reset = "重置",
	button_close = "关闭",
	button_delete = "删除",
	button_back = "返回",
	button_on = "开",
	button_off = "关",
	button_load = "加载",
	button_rename = "重命名",
	button_apply = "应用",
	button_applied = "已应用",
	button_cancel = "取消",
	state_enabled = "已启用",
	state_disabled = "已禁用",
	state_saved = "已保存",
	state_empty = "空",
	value_apply_all = "全部应用",
	value_ready_preset = "现成预设",
	section_reload_per_mode = "各模式装填时间",
	section_extra_fun_modifiers = "Extra Fun修饰项",
	section_ready_presets = "现成预设",
	section_mode_availability = "模式可用性",
	section_other_settings = "其他设置",
	section_language = "用户界面",
	section_host_presets = "主机预设",
	label_global = "全局",
	tooltip_global = "一次性调整所有导弹模式的装填时间。",
	label_marker_siren_distance = "标记警报距离",
	tooltip_marker_siren_distance = "标记警报的有效听见半径(含衰减)。0 米会关闭警报。",
	label_bunker_delay = "Bunker Buster导弹延迟",
	tooltip_bunker_delay = "Bunker Buster在撞击触发后到主爆炸前的延迟。",
	label_penalty_cooldown = "惩罚冷却",
	tooltip_penalty_cooldown = "目标确认后取消发射时施加的惩罚冷却时间。",
	label_explosion_camera_shake = "爆炸镜头震动",
	tooltip_explosion_camera_shake = "为所有玩家启用或禁用导弹及子炸弹爆炸造成的镜头震动。",
	label_language = "语言",
	tooltip_language = "此模组界面的本地语言。不影响其他玩家，也不会被 Reset 按钮重置。",
	tooltip_mode_cooldown = "在{mode}下发射后的冷却时长。冷却期间所有模式都会被锁定。",
	tooltip_mode_enable = "为所有玩家启用或禁用{mode}。",
	tooltip_ready_preset = "应用现成的 Core + Extra Fun 预设。",
	tooltip_host_preset = "保存/加载完整主机配置(Core + Extra Fun)。Rename 可为槽位指定自定义名称。",
	preset_slot = "预设 {slot}",
	rename_preset_title = "重命名预设 {slot}",
	rename_preset_tooltip = "输入字母/数字(最多 {max})。Enter 应用，Esc 取消。留空可恢复默认名称。",
	rename_preset_placeholder = "输入名称(留空 = 默认)",
	hud_mode_bunker_buster = "模式: Bunker Buster (R)",
	hud_mode_direct_attack = "模式: 直击 (R)",
	hud_mode_cluster = "模式: 集束 (R)",
	hud_active_fun_rules = "已启用fun规则: {count}",
	hud_mode_disabled = "模式已禁用",
	hud_reload_time = "装填时间: {seconds}",
	unit_seconds_short = "秒",
	unit_meters_short = "m",
	hud_penalty = "惩罚: {seconds}",
	hud_reloading = "装填中: {seconds}",
	mode_bunker_buster = "Bunker Buster模式",
	mode_direct_attack = "直击模式",
	mode_cluster = "集束模式",
}

function mergeLocalizationEntries(languageCode, entries)
	local target = L10N.LOCALIZATION_OVERRIDES[languageCode]
	if not target or type(entries) ~= "table" then
		return
	end
	for key, value in pairs(entries) do
		target[key] = value
	end
end

mergeLocalizationEntries("uk", {
	fun_label_randomLaunchDelayEnabled = "Шанс випадкової затримки запуску",
	fun_tooltip_randomLaunchDelayEnabled = "Шанс замінити фіксовану 4-секундну затримку запуску на випадкову затримку між мін. і макс. затримкою запуску.",
	fun_label_sharedMarkers = "Спільні маркери",
	fun_tooltip_sharedMarkers = "Якщо вимкнено, візуальні маркери бачить лише власник удару.",
	fun_label_sharedMarkerAudio = "Звук спільних маркерів",
	fun_tooltip_sharedMarkerAudio = "Якщо вимкнено, сирену маркера чує лише власник удару.",
	fun_label_randomModePerStrike = "Шанс випадкового режиму на удар",
	fun_tooltip_randomModePerStrike = "Шанс, що удар проігнорує вибраний режим і отримає випадковий увімкнений режим із меншим шансом повтору.",
	fun_label_noRoomForError = "Шанс без права на помилку",
	fun_tooltip_noRoomForError = "Шанс, що підтверджений удар не можна буде скасувати після другого натискання ЛКМ.",
	fun_label_markerColorRandomizer = "Випадковий колір маркера",
	fun_tooltip_markerColorRandomizer = "Випадково змінювати колір диму маркера щоразу, коли ставиться маркер.",
	fun_label_randomLaunchDelayMin = "Мін. затримка запуску",
	fun_tooltip_randomLaunchDelayMin = "Мінімальна затримка запуску, коли спрацьовує шанс випадкової затримки запуску.",
	fun_label_randomLaunchDelayMax = "Макс. затримка запуску",
	fun_tooltip_randomLaunchDelayMax = "Максимальна затримка запуску, коли спрацьовує шанс випадкової затримки запуску.",
	fun_label_strikeScatterChance = "Шанс відхилення удару",
	fun_tooltip_strikeScatterChance = "Шанс змістити точку удару перед запуском. Вищі значення зменшують точність.",
	fun_label_strikeScatterRadius = "Радіус відхилення удару",
	fun_tooltip_strikeScatterRadius = "Максимальна дистанція зміщення, якщо спрацьовує відхилення удару.",
	fun_label_cooldownVariance = "Варіативність перезарядки",
	fun_tooltip_cooldownVariance = "Шанс випадково скоротити або подовжити перезарядку після кожного удару.",
	fun_label_bunkerDelayShiftChance = "Шанс зсуву затримки Bunker",
	fun_tooltip_bunkerDelayShiftChance = "Шанс випадково змістити затримку детонації Bunker Buster раніше або пізніше.",
	fun_label_bunkerEarlyShiftMax = "Макс. ранній зсув",
	fun_tooltip_bunkerEarlyShiftMax = "Максимальне зменшення затримки Bunker, якщо випадає ранній зсув.",
	fun_label_bunkerLateShiftMax = "Макс. пізній зсув",
	fun_tooltip_bunkerLateShiftMax = "Максимальне збільшення затримки Bunker, якщо випадає пізній зсув.",
	fun_label_clusterDispersionMultiplier = "Розкид касетного удару",
	fun_tooltip_clusterDispersionMultiplier = "Кожен удар випадково обирає розкид касет між цим значенням і x1.00. Менше = щільніше, більше = ширше.",
	fun_label_clusterFuseVariance = "Варіативність підриву касет",
	fun_tooltip_clusterFuseVariance = "Випадкова варіація часу підриву касетних суббоєприпасів.",
	fun_label_multiLaunchChance = "Шанс мультизапуску",
	fun_tooltip_multiLaunchChance = "Шанс додаткових ударів: №1 = це %, №2 = /3, №3 = /9, №4 = /27.",
	preset_spicy_label = "Остренько",
	preset_spicy_summary = "Збалансований хаос",
	preset_spicy_tooltip = "Помірна непередбачуваність зі стабільним темпом. Готовий пресет застосовує і Core, і Extra Fun.",
	preset_full_chaos_label = "Повний хаос",
	preset_full_chaos_summary = "Максимальний безлад",
	preset_full_chaos_tooltip = "Дуже висока випадковість, великий розкид і часті ланцюгові удари. Готовий пресет застосовує і Core, і Extra Fun.",
	preset_tactical_label = "Тактичний",
	preset_tactical_summary = "Дисциплінований контроль",
	preset_tactical_tooltip = "Низька випадковість для злагодженої гри та довших вікон рішення. Готовий пресет застосовує і Core, і Extra Fun.",
	preset_ghost_party_label = "Вечірка привидів",
	preset_ghost_party_summary = "Приховані маркери",
	preset_ghost_party_tooltip = "Лише власники бачать маркери, а поведінка удару лишається непередбачуваною. Готовий пресет застосовує і Core, і Extra Fun.",
	preset_quick_draw_label = "Швидкий постріл",
	preset_quick_draw_summary = "Швидко, але чесно",
	preset_quick_draw_tooltip = "Найшвидший темп без повного спаму. Готовий пресет застосовує і Core, і Extra Fun.",
	preset_precision_strike_label = "Точний удар",
	preset_precision_strike_summary = "Безпечно для змагань",
	preset_precision_strike_tooltip = "Чиста й передбачувана поведінка зі строгим темпом і мінімумом випадковості. Готовий пресет застосовує і Core, і Extra Fun.",
	preset_storm_rain_label = "Штормовий дощ",
	preset_storm_rain_summary = "Перевага касетного хаосу",
	preset_storm_rain_tooltip = "Тиск із фокусом на касетний режим, високим розкидом підриву та ланцюговими продовженнями. Готовий пресет застосовує і Core, і Extra Fun.",
	preset_hardline_comp_label = "Жорстка лінія",
	preset_hardline_comp_summary = "Змагальний без спаму",
	preset_hardline_comp_tooltip = "Строгий змагальний темп із високою ціною помилки та антиспам-кулдаунами. Готовий пресет застосовує і Core, і Extra Fun.",
	hud_target_acquired = "ЦІЛЬ ЗАХОПЛЕНО",
	hud_confirm_target = "ЛКМ: ПІДТВЕРДИТИ",
	hud_target_queued = "ЦІЛЬ У ЧЕРЗІ",
	hud_abort = "R: СКАСУВАТИ",
	hud_assign_target = "ЛКМ: ПРИЗНАЧИТИ ЦІЛЬ",
	hud_out_of_range = "ПОЗА ДАЛЬНІСТЮ",
	hud_nope = "Ні.",
	hud_no_room_for_error = "БЕЗ ПРАВА НА ПОМИЛКУ",
	hud_strike_forecast = "Прогноз удару",
	hud_evacuate_strike_zone = "ЗАЛИШТЕ ЗОНУ УДАРУ",
	hud_distance = "ДИСТАНЦІЯ: {distance}м",
	brief_reason_settings_updated = "Налаштування BunkerBuster оновлено",
	brief_core_cds = "Core КД B/D/C: {a}с / {b}с / {c}с",
	brief_penalty_delay = "Штраф: {penalty}с | Затримка bunker: {delay}с",
	brief_siren_shake = "Сирена: {distance}м | Тряска: {state}",
	brief_modes_off = "Режими ВИМК: {modes}",
	brief_extra_fun_none = "Extra Fun: нічого активного",
	brief_more_rules = "+ще {count} — утримуйте P для всіх правил",
	brief_chip_shared_markers_off = "Спіл. маркери ВИМК",
	brief_chip_shared_marker_audio_off = "Звук марк. ВИМК",
	brief_chip_random_delay = "Вип. затр. {min}-{max}с",
	brief_chip_random_mode = "Вип. режим",
	brief_chip_no_abort = "Без скас.",
	brief_chip_random_marker = "Вип. маркер",
	brief_chip_scatter = "Розкид {chance}%/{radius}м",
	brief_chip_cd_swing = "КД зсув {chance}% (0%-200%)",
	brief_chip_multi = "Мульти {chance}%",
	brief_chip_bunker_shift = "Bunker зсув {chance}%",
	brief_chip_cluster_disp = "Касета x{value}",
	brief_chip_fuse_var = "Підрив {chance}%",
	forecast_mode_random_enabled = "Режим: {mode}, рандомізація {chance}%",
	forecast_mode_selected = "Режим: {mode}",
	forecast_launch_delay_range = "Затримка запуску: {chance}% шанс, {minSeconds}-{maxSeconds}",
	forecast_launch_delay_fixed = "Затримка запуску: фікс. 4.00с",
	forecast_shared_markers_owner_only = "Спільні маркери: лише власник",
	forecast_shared_marker_audio_owner_only = "Звук спільних маркерів: лише власник",
	forecast_scatter = "Розкид: {chance}% до {radius}м",
	forecast_cooldown_swing = "Зсув перезарядки: {chance}% шанс (0%-200% загалом)",
	forecast_extra_strikes = "Додаткові удари: {a}% / {b}% / {c}% / {d}%",
	forecast_bunker_shift = "Зсув bunker: {chance}% шанс (-{early}с / +{late}с)",
	forecast_cluster = "Касета: розкид x{disp}, підрив +/- {fuse}%",
	forecast_abort_locked = "Скасування після підтвердження: {chance}% шанс блокування",
	toast_launch_delay_roll = "Кидок затримки запуску: {seconds}с",
	toast_random_mode = "Вип. режим -> {mode}",
	toast_scatter_offset = "Зсув розкиду: +{distance}м",
	toast_multi_launch = "Мультизапуск: +{count} дод. удар(ів)",
	toast_bunker_shift = "Зсув затримки bunker: {shift}с",
	toast_cluster_dispersion_roll = "Розкид касети: x{value}",
	toast_cluster_fuse_roll = "Підрив касети: x{value}",
	toast_cooldown_roll = "Кидок перезарядки: {base}с -> {final}с (x{mult})",
})

mergeLocalizationEntries("ru", {
	fun_label_randomLaunchDelayEnabled = "Шанс случайной задержки запуска",
	fun_tooltip_randomLaunchDelayEnabled = "Шанс заменить фиксированную 4-секундную задержку запуска на случайную задержку между мин. и макс. задержкой запуска.",
	fun_label_sharedMarkers = "Общие маркеры",
	fun_tooltip_sharedMarkers = "Если выключено, визуальные маркеры видит только владелец удара.",
	fun_label_sharedMarkerAudio = "Звук общих маркеров",
	fun_tooltip_sharedMarkerAudio = "Если выключено, сирену маркера слышит только владелец удара.",
	fun_label_randomModePerStrike = "Шанс случайного режима на удар",
	fun_tooltip_randomModePerStrike = "Шанс, что удар проигнорирует выбранный режим и получит случайный включенный режим с меньшим шансом повтора.",
	fun_label_noRoomForError = "Шанс без права на ошибку",
	fun_tooltip_noRoomForError = "Шанс, что подтвержденный удар нельзя будет отменить после второго нажатия ЛКМ.",
	fun_label_markerColorRandomizer = "Случайный цвет маркера",
	fun_tooltip_markerColorRandomizer = "Случайно менять цвет дыма маркера каждый раз при установке маркера.",
	fun_label_randomLaunchDelayMin = "Мин. задержка запуска",
	fun_tooltip_randomLaunchDelayMin = "Минимальная задержка запуска, когда срабатывает шанс случайной задержки запуска.",
	fun_label_randomLaunchDelayMax = "Макс. задержка запуска",
	fun_tooltip_randomLaunchDelayMax = "Максимальная задержка запуска, когда срабатывает шанс случайной задержки запуска.",
	fun_label_strikeScatterChance = "Шанс разброса удара",
	fun_tooltip_strikeScatterChance = "Шанс сместить точку удара перед запуском. Более высокие значения снижают точность.",
	fun_label_strikeScatterRadius = "Радиус разброса удара",
	fun_tooltip_strikeScatterRadius = "Максимальная дистанция смещения, если срабатывает разброс удара.",
	fun_label_cooldownVariance = "Вариативность перезарядки",
	fun_tooltip_cooldownVariance = "Шанс случайно сократить или увеличить перезарядку после каждого удара.",
	fun_label_bunkerDelayShiftChance = "Шанс сдвига задержки Bunker",
	fun_tooltip_bunkerDelayShiftChance = "Шанс случайно сдвинуть задержку детонации Bunker Buster раньше или позже.",
	fun_label_bunkerEarlyShiftMax = "Макс. ранний сдвиг",
	fun_tooltip_bunkerEarlyShiftMax = "Максимальное уменьшение задержки Bunker, если выпадает ранний сдвиг.",
	fun_label_bunkerLateShiftMax = "Макс. поздний сдвиг",
	fun_tooltip_bunkerLateShiftMax = "Максимальное увеличение задержки Bunker, если выпадает поздний сдвиг.",
	fun_label_clusterDispersionMultiplier = "Разброс кассетного удара",
	fun_tooltip_clusterDispersionMultiplier = "Каждый удар случайно выбирает разброс кассет между этим значением и x1.00. Меньше = плотнее, больше = шире.",
	fun_label_clusterFuseVariance = "Вариативность подрыва кассет",
	fun_tooltip_clusterFuseVariance = "Случайная вариация времени подрыва кассетных суббоеприпасов.",
	fun_label_multiLaunchChance = "Шанс мультизапуска",
	fun_tooltip_multiLaunchChance = "Шанс дополнительных ударов: №1 = этот %, №2 = /3, №3 = /9, №4 = /27.",
	preset_spicy_label = "Остренько",
	preset_spicy_summary = "Сбалансированный хаос",
	preset_spicy_tooltip = "Умеренная непредсказуемость со стабильным темпом. Готовый пресет применяет и Core, и Extra Fun.",
	preset_full_chaos_label = "Полный хаос",
	preset_full_chaos_summary = "Максимальный беспорядок",
	preset_full_chaos_tooltip = "Очень высокая случайность, большой разброс и частые цепные удары. Готовый пресет применяет и Core, и Extra Fun.",
	preset_tactical_label = "Тактический",
	preset_tactical_summary = "Дисциплинированный контроль",
	preset_tactical_tooltip = "Низкая случайность для скоординированной игры и более длинных окон решения. Готовый пресет применяет и Core, и Extra Fun.",
	preset_ghost_party_label = "Призрачная вечеринка",
	preset_ghost_party_summary = "Скрытые маркеры",
	preset_ghost_party_tooltip = "Только владельцы видят маркеры, а поведение удара остается непредсказуемым. Готовый пресет применяет и Core, и Extra Fun.",
	preset_quick_draw_label = "Быстрый выстрел",
	preset_quick_draw_summary = "Быстро, но честно",
	preset_quick_draw_tooltip = "Самый быстрый темп без полного спама. Готовый пресет применяет и Core, и Extra Fun.",
	preset_precision_strike_label = "Точный удар",
	preset_precision_strike_summary = "Безопасно для соревнований",
	preset_precision_strike_tooltip = "Чистое и предсказуемое поведение со строгим темпом и минимумом случайности. Готовый пресет применяет и Core, и Extra Fun.",
	preset_storm_rain_label = "Штормовой дождь",
	preset_storm_rain_summary = "Уклон в кассетный хаос",
	preset_storm_rain_tooltip = "Давление с упором на кассетный режим, высоким разбросом подрыва и цепными продолжениями. Готовый пресет применяет и Core, и Extra Fun.",
	preset_hardline_comp_label = "Хардлайн",
	preset_hardline_comp_summary = "Соревновательный без спама",
	preset_hardline_comp_tooltip = "Строгий соревновательный темп с высокой ценой ошибки и антиспам-кулдаунами. Готовый пресет применяет и Core, и Extra Fun.",
	hud_target_acquired = "ЦЕЛЬ ЗАХВАЧЕНА",
	hud_confirm_target = "ЛКМ: ПОДТВЕРДИТЬ",
	hud_target_queued = "ЦЕЛЬ В ОЧЕРЕДИ",
	hud_abort = "R: ОТМЕНИТЬ",
	hud_assign_target = "ЛКМ: НАЗНАЧИТЬ ЦЕЛЬ",
	hud_out_of_range = "ВНЕ ДАЛЬНОСТИ",
	hud_nope = "Нет.",
	hud_no_room_for_error = "БЕЗ ПРАВА НА ОШИБКУ",
	hud_strike_forecast = "Прогноз удара",
	hud_evacuate_strike_zone = "ПОКИНЬТЕ ЗОНУ УДАРА",
	hud_distance = "ДИСТАНЦИЯ: {distance}м",
	brief_reason_settings_updated = "Настройки BunkerBuster обновлены",
	brief_core_cds = "Core КД B/D/C: {a}с / {b}с / {c}с",
	brief_penalty_delay = "Штраф: {penalty}с | Задержка bunker: {delay}с",
	brief_siren_shake = "Сирена: {distance}м | Тряска: {state}",
	brief_modes_off = "Режимы ВЫКЛ: {modes}",
	brief_extra_fun_none = "Extra Fun: ничего не активно",
	brief_more_rules = "+еще {count} — удерживайте P для всех правил",
	brief_chip_shared_markers_off = "Общ. маркеры ВЫКЛ",
	brief_chip_shared_marker_audio_off = "Звук марк. ВЫКЛ",
	brief_chip_random_delay = "Случ. задерж. {min}-{max}с",
	brief_chip_random_mode = "Случ. режим",
	brief_chip_no_abort = "Без отмены",
	brief_chip_random_marker = "Случ. маркер",
	brief_chip_scatter = "Разброс {chance}%/{radius}м",
	brief_chip_cd_swing = "КД сдвиг {chance}% (0%-200%)",
	brief_chip_multi = "Мульти {chance}%",
	brief_chip_bunker_shift = "Bunker сдвиг {chance}%",
	brief_chip_cluster_disp = "Кассета x{value}",
	brief_chip_fuse_var = "Подрыв {chance}%",
	forecast_mode_random_enabled = "Режим: {mode}, рандомизация {chance}%",
	forecast_mode_selected = "Режим: {mode}",
	forecast_launch_delay_range = "Задержка запуска: {chance}% шанс, {minSeconds}-{maxSeconds}",
	forecast_launch_delay_fixed = "Задержка запуска: фикс. 4.00с",
	forecast_shared_markers_owner_only = "Общие маркеры: только владелец",
	forecast_shared_marker_audio_owner_only = "Звук общих маркеров: только владелец",
	forecast_scatter = "Разброс: {chance}% до {radius}м",
	forecast_cooldown_swing = "Сдвиг перезарядки: {chance}% шанс (0%-200% всего)",
	forecast_extra_strikes = "Доп. удары: {a}% / {b}% / {c}% / {d}%",
	forecast_bunker_shift = "Сдвиг bunker: {chance}% шанс (-{early}с / +{late}с)",
	forecast_cluster = "Кассета: разброс x{disp}, подрыв +/- {fuse}%",
	forecast_abort_locked = "Отмена после подтверждения: {chance}% шанс блокировки",
	toast_launch_delay_roll = "Бросок задержки запуска: {seconds}с",
	toast_random_mode = "Случ. режим -> {mode}",
	toast_scatter_offset = "Смещение разброса: +{distance}м",
	toast_multi_launch = "Мультизапуск: +{count} доп. удар(ов)",
	toast_bunker_shift = "Сдвиг задержки bunker: {shift}с",
	toast_cluster_dispersion_roll = "Разброс кассеты: x{value}",
	toast_cluster_fuse_roll = "Подрыв кассеты: x{value}",
	toast_cooldown_roll = "Бросок перезарядки: {base}с -> {final}с (x{mult})",
})

mergeLocalizationEntries("fr", {
	fun_label_randomLaunchDelayEnabled = "Chance de delai de lancement aleatoire",
	fun_tooltip_randomLaunchDelayEnabled = "Chance de remplacer le delai fixe de 4 secondes par un delai aleatoire entre le min et le max.",
	fun_label_sharedMarkers = "Marqueurs partages",
	fun_tooltip_sharedMarkers = "Si desactive, seul le proprietaire de la frappe voit les marqueurs.",
	fun_label_sharedMarkerAudio = "Audio des marqueurs partages",
	fun_tooltip_sharedMarkerAudio = "Si desactive, seul le proprietaire de la frappe entend la sirene du marqueur.",
	fun_label_randomModePerStrike = "Chance de mode aleatoire par frappe",
	fun_tooltip_randomModePerStrike = "Chance qu'une frappe ignore le mode choisi et prenne un mode actif aleatoire, avec moins de repetitions.",
	fun_label_noRoomForError = "Chance sans marge d'erreur",
	fun_tooltip_noRoomForError = "Chance qu'une frappe confirmee ne puisse plus etre annulee apres le deuxieme clic gauche.",
	fun_label_markerColorRandomizer = "Couleur de marqueur aleatoire",
	fun_tooltip_markerColorRandomizer = "Change aleatoirement la couleur de fumee du marqueur a chaque pose.",
	fun_label_randomLaunchDelayMin = "Delai de lancement min.",
	fun_tooltip_randomLaunchDelayMin = "Delai de lancement minimum quand la chance de delai aleatoire se declenche.",
	fun_label_randomLaunchDelayMax = "Delai de lancement max.",
	fun_tooltip_randomLaunchDelayMax = "Delai de lancement maximum quand la chance de delai aleatoire se declenche.",
	fun_label_strikeScatterChance = "Chance de dispersion",
	fun_tooltip_strikeScatterChance = "Chance de decaler la cible avant le lancement. Une valeur plus haute reduit la precision.",
	fun_label_strikeScatterRadius = "Rayon de dispersion",
	fun_tooltip_strikeScatterRadius = "Distance maximale du decalage quand la dispersion se declenche.",
	fun_label_cooldownVariance = "Variation du cooldown",
	fun_tooltip_cooldownVariance = "Chance de reduire ou d'augmenter aleatoirement le cooldown apres chaque frappe.",
	fun_label_bunkerDelayShiftChance = "Chance de decalage Bunker",
	fun_tooltip_bunkerDelayShiftChance = "Chance de decaler aleatoirement le delai de detonation du Bunker Buster plus tot ou plus tard.",
	fun_label_bunkerEarlyShiftMax = "Max decalage avance",
	fun_tooltip_bunkerEarlyShiftMax = "Reduction maximale du delai Bunker si le decalage en avance est choisi.",
	fun_label_bunkerLateShiftMax = "Max decalage retarde",
	fun_tooltip_bunkerLateShiftMax = "Augmentation maximale du delai Bunker si le decalage retarde est choisi.",
	fun_label_clusterDispersionMultiplier = "Dispersion cluster",
	fun_tooltip_clusterDispersionMultiplier = "Chaque frappe tire une dispersion cluster aleatoire entre cette valeur et x1.00. Plus bas = plus serre, plus haut = plus large.",
	fun_label_clusterFuseVariance = "Variation du fusible cluster",
	fun_tooltip_clusterFuseVariance = "Variation aleatoire du temps de detonation des sous-munitions cluster.",
	fun_label_multiLaunchChance = "Chance de multi-lancement",
	fun_tooltip_multiLaunchChance = "Chance de frappes supplementaires : #1 = ce %, #2 = /3, #3 = /9, #4 = /27.",
	preset_spicy_label = "Pimente",
	preset_spicy_summary = "Chaos equilibre",
	preset_spicy_tooltip = "Imprevisibilite moderee avec un rythme stable. Ce preset applique Core et Extra Fun.",
	preset_full_chaos_label = "Chaos total",
	preset_full_chaos_summary = "Mayhem maximal",
	preset_full_chaos_tooltip = "Tres forte alea, enorme dispersion et frappes en chaine frequentes. Ce preset applique Core et Extra Fun.",
	preset_tactical_label = "Tactique",
	preset_tactical_summary = "Controle discipline",
	preset_tactical_tooltip = "Configuration a faible alea pour le jeu coordonne et des fenetres de decision plus longues. Ce preset applique Core et Extra Fun.",
	preset_ghost_party_label = "Fete fantome",
	preset_ghost_party_summary = "Marqueurs caches",
	preset_ghost_party_tooltip = "Seuls les proprietaires voient les marqueurs, tandis que le comportement des frappes reste imprevisible. Ce preset applique Core et Extra Fun.",
	preset_quick_draw_label = "Degainage rapide",
	preset_quick_draw_summary = "Rapide mais juste",
	preset_quick_draw_tooltip = "Le rythme le plus court sans tomber dans le spam total. Ce preset applique Core et Extra Fun.",
	preset_precision_strike_label = "Frappe precise",
	preset_precision_strike_summary = "Securise competition",
	preset_precision_strike_tooltip = "Comportement propre et previsible avec un rythme strict et tres peu d'alea. Ce preset applique Core et Extra Fun.",
	preset_storm_rain_label = "Pluie d'orage",
	preset_storm_rain_summary = "Chaos cluster",
	preset_storm_rain_tooltip = "Pression orientee cluster avec forte dispersion, variation de fusee et enchainements. Ce preset applique Core et Extra Fun.",
	preset_hardline_comp_label = "Ligne dure",
	preset_hardline_comp_summary = "Competition anti-spam",
	preset_hardline_comp_tooltip = "Rythme competitif strict avec fort engagement et cooldowns anti-spam. Ce preset applique Core et Extra Fun.",
	hud_target_acquired = "CIBLE ACQUISE",
	hud_confirm_target = "LMB : CONFIRMER",
	hud_target_queued = "CIBLE EN FILE",
	hud_abort = "R : ANNULER",
	hud_assign_target = "LMB : DESIGNER CIBLE",
	hud_out_of_range = "HORS PORTEE",
	hud_nope = "Non.",
	hud_no_room_for_error = "AUCUNE MARGE D'ERREUR",
	hud_strike_forecast = "Prevision de frappe",
	hud_evacuate_strike_zone = "EVACUEZ LA ZONE DE FRAPPE",
	hud_distance = "DISTANCE : {distance}m",
	brief_reason_settings_updated = "Parametres BunkerBuster mis a jour",
	brief_core_cds = "CD Core B/D/C : {a}s / {b}s / {c}s",
	brief_penalty_delay = "Penalite : {penalty}s | Delai Bunker : {delay}s",
	brief_siren_shake = "Sirene : {distance}m | Secousse : {state}",
	brief_modes_off = "Modes OFF : {modes}",
	brief_extra_fun_none = "Extra Fun : rien d'actif",
	brief_more_rules = "+{count} de plus - Maintenez P pour tout voir",
	brief_chip_shared_markers_off = "Marqueurs OFF",
	brief_chip_shared_marker_audio_off = "Audio marqueur OFF",
	brief_chip_random_delay = "Delai alea {min}-{max}s",
	brief_chip_random_mode = "Mode alea",
	brief_chip_no_abort = "Sans annulation",
	brief_chip_random_marker = "Marqueur alea",
	brief_chip_scatter = "Dispersion {chance}%/{radius}m",
	brief_chip_cd_swing = "CD swing {chance}% (0%-200%)",
	brief_chip_multi = "Multi {chance}%",
	brief_chip_bunker_shift = "Shift Bunker {chance}%",
	brief_chip_cluster_disp = "Cluster x{value}",
	brief_chip_fuse_var = "Fusee {chance}%",
	forecast_mode_random_enabled = "Mode : {mode}, aleatoire {chance}%",
	forecast_mode_selected = "Mode : {mode}",
	forecast_launch_delay_range = "Delai de lancement : {chance}% de chance, {minSeconds}-{maxSeconds}",
	forecast_launch_delay_fixed = "Delai de lancement : fixe 4.00s",
	forecast_shared_markers_owner_only = "Marqueurs partages : proprietaire seul",
	forecast_shared_marker_audio_owner_only = "Audio marqueur partage : proprietaire seul",
	forecast_scatter = "Dispersion : {chance}% jusqu'a {radius}m",
	forecast_cooldown_swing = "Variation cooldown : {chance}% (0%-200% total)",
	forecast_extra_strikes = "Frappes bonus : {a}% / {b}% / {c}% / {d}%",
	forecast_bunker_shift = "Shift Bunker : {chance}% (-{early}s / +{late}s)",
	forecast_cluster = "Cluster : dispersion x{disp}, fusee +/- {fuse}%",
	forecast_abort_locked = "Annulation apres confirmation : {chance}% de verrouillage",
	toast_launch_delay_roll = "Jet delai de lancement : {seconds}s",
	toast_random_mode = "Mode aleatoire -> {mode}",
	toast_scatter_offset = "Decalage dispersion : +{distance}m",
	toast_multi_launch = "Multi-lancement : +{count} frappe(s)",
	toast_bunker_shift = "Decalage Bunker : {shift}s",
	toast_cluster_dispersion_roll = "Dispersion cluster : x{value}",
	toast_cluster_fuse_roll = "Fusee cluster : x{value}",
	toast_cooldown_roll = "Jet cooldown : {base}s -> {final}s (x{mult})",
})

mergeLocalizationEntries("it", {
	fun_label_randomLaunchDelayEnabled = "Prob. ritardo di lancio casuale",
	fun_tooltip_randomLaunchDelayEnabled = "Probabilita di sostituire il ritardo fisso di 4 secondi con un ritardo casuale tra min e max.",
	fun_label_sharedMarkers = "Marcatori condivisi",
	fun_tooltip_sharedMarkers = "Se disattivato, solo il proprietario dell'attacco vede i marcatori.",
	fun_label_sharedMarkerAudio = "Audio marcatori condivisi",
	fun_tooltip_sharedMarkerAudio = "Se disattivato, solo il proprietario dell'attacco sente la sirena del marcatore.",
	fun_label_randomModePerStrike = "Prob. modalita casuale per attacco",
	fun_tooltip_randomModePerStrike = "Probabilita che un attacco ignori la modalita scelta e selezioni una modalita attiva casuale, con meno ripetizioni.",
	fun_label_noRoomForError = "Prob. nessun margine di errore",
	fun_tooltip_noRoomForError = "Probabilita che un attacco confermato non possa piu essere annullato dopo il secondo clic sinistro.",
	fun_label_markerColorRandomizer = "Colore casuale del marcatore",
	fun_tooltip_markerColorRandomizer = "Cambia casualmente il colore del fumo del marcatore a ogni piazzamento.",
	fun_label_randomLaunchDelayMin = "Ritardo lancio min.",
	fun_tooltip_randomLaunchDelayMin = "Ritardo minimo di lancio quando la probabilita di ritardo casuale si attiva.",
	fun_label_randomLaunchDelayMax = "Ritardo lancio max.",
	fun_tooltip_randomLaunchDelayMax = "Ritardo massimo di lancio quando la probabilita di ritardo casuale si attiva.",
	fun_label_strikeScatterChance = "Prob. dispersione attacco",
	fun_tooltip_strikeScatterChance = "Probabilita di spostare il bersaglio prima del lancio. Valori piu alti riducono la precisione.",
	fun_label_strikeScatterRadius = "Raggio dispersione attacco",
	fun_tooltip_strikeScatterRadius = "Distanza massima dello spostamento quando la dispersione si attiva.",
	fun_label_cooldownVariance = "Variazione cooldown",
	fun_tooltip_cooldownVariance = "Probabilita di ridurre o aumentare casualmente il cooldown dopo ogni attacco.",
	fun_label_bunkerDelayShiftChance = "Prob. variazione delay Bunker",
	fun_tooltip_bunkerDelayShiftChance = "Probabilita di anticipare o ritardare casualmente il delay di detonazione del Bunker Buster.",
	fun_label_bunkerEarlyShiftMax = "Max anticipo",
	fun_tooltip_bunkerEarlyShiftMax = "Riduzione massima del delay Bunker se esce una variazione anticipata.",
	fun_label_bunkerLateShiftMax = "Max ritardo",
	fun_tooltip_bunkerLateShiftMax = "Aumento massimo del delay Bunker se esce una variazione ritardata.",
	fun_label_clusterDispersionMultiplier = "Dispersione cluster",
	fun_tooltip_clusterDispersionMultiplier = "Ogni attacco estrae una dispersione cluster casuale tra questo valore e x1.00. Piu basso = piu stretto, piu alto = piu largo.",
	fun_label_clusterFuseVariance = "Variazione spoletta cluster",
	fun_tooltip_clusterFuseVariance = "Variazione casuale del tempo di detonazione delle submunizioni cluster.",
	fun_label_multiLaunchChance = "Prob. multi-lancio",
	fun_tooltip_multiLaunchChance = "Probabilita di attacchi extra: #1 = questa %, #2 = /3, #3 = /9, #4 = /27.",
	preset_spicy_label = "Piccante",
	preset_spicy_summary = "Caos bilanciato",
	preset_spicy_tooltip = "Imprevedibilita moderata con ritmo stabile. Questo preset applica Core ed Extra Fun.",
	preset_full_chaos_label = "Caos totale",
	preset_full_chaos_summary = "Massimo caos",
	preset_full_chaos_tooltip = "Altissima casualita, grande dispersione e frequenti attacchi concatenati. Questo preset applica Core ed Extra Fun.",
	preset_tactical_label = "Tattico",
	preset_tactical_summary = "Controllo disciplinato",
	preset_tactical_tooltip = "Setup a bassa casualita pensato per il gioco coordinato e finestre decisionali piu lunghe. Questo preset applica Core ed Extra Fun.",
	preset_ghost_party_label = "Festa fantasma",
	preset_ghost_party_summary = "Marcatori nascosti",
	preset_ghost_party_tooltip = "Solo i proprietari vedono i marcatori, mentre il comportamento degli attacchi resta imprevedibile. Questo preset applica Core ed Extra Fun.",
	preset_quick_draw_label = "Estrazione rapida",
	preset_quick_draw_summary = "Veloce ma corretto",
	preset_quick_draw_tooltip = "Il ritmo piu rapido senza arrivare al puro spam. Questo preset applica Core ed Extra Fun.",
	preset_precision_strike_label = "Colpo preciso",
	preset_precision_strike_summary = "Sicuro per competizione",
	preset_precision_strike_tooltip = "Comportamento pulito e prevedibile con ritmo severo e casualita minima. Questo preset applica Core ed Extra Fun.",
	preset_storm_rain_label = "Pioggia di tempesta",
	preset_storm_rain_summary = "Caos cluster",
	preset_storm_rain_tooltip = "Pressione orientata al cluster con alta dispersione, variabilita di spoletta e seguiti concatenati. Questo preset applica Core ed Extra Fun.",
	preset_hardline_comp_label = "Linea dura",
	preset_hardline_comp_summary = "Competitivo anti-spam",
	preset_hardline_comp_tooltip = "Ritmo competitivo severo con alto impegno e cooldown anti-spam. Questo preset applica Core ed Extra Fun.",
	hud_target_acquired = "BERSAGLIO ACQUISITO",
	hud_confirm_target = "LMB: CONFERMA",
	hud_target_queued = "BERSAGLIO IN CODA",
	hud_abort = "R: ANNULLA",
	hud_assign_target = "LMB: ASSEGNA BERSAGLIO",
	hud_out_of_range = "FUORI PORTATA",
	hud_nope = "No.",
	hud_no_room_for_error = "NESSUN MARGINE DI ERRORE",
	hud_strike_forecast = "Previsione attacco",
	hud_evacuate_strike_zone = "EVACUA LA ZONA DI ATTACCO",
	hud_distance = "DISTANZA: {distance}m",
	brief_reason_settings_updated = "Impostazioni BunkerBuster aggiornate",
	brief_core_cds = "CD Core B/D/C: {a}s / {b}s / {c}s",
	brief_penalty_delay = "Penalita: {penalty}s | Delay Bunker: {delay}s",
	brief_siren_shake = "Sirena: {distance}m | Scossa: {state}",
	brief_modes_off = "Modalita OFF: {modes}",
	brief_extra_fun_none = "Extra Fun: niente di attivo",
	brief_more_rules = "+{count} in piu - Tieni premuto P per tutto",
	brief_chip_shared_markers_off = "Marcatori OFF",
	brief_chip_shared_marker_audio_off = "Audio marker OFF",
	brief_chip_random_delay = "Delay casuale {min}-{max}s",
	brief_chip_random_mode = "Modo casuale",
	brief_chip_no_abort = "No annulla",
	brief_chip_random_marker = "Marker casuale",
	brief_chip_scatter = "Dispersione {chance}%/{radius}m",
	brief_chip_cd_swing = "Swing CD {chance}% (0%-200%)",
	brief_chip_multi = "Multi {chance}%",
	brief_chip_bunker_shift = "Shift Bunker {chance}%",
	brief_chip_cluster_disp = "Cluster x{value}",
	brief_chip_fuse_var = "Spoletta {chance}%",
	forecast_mode_random_enabled = "Modalita: {mode}, casuale {chance}%",
	forecast_mode_selected = "Modalita: {mode}",
	forecast_launch_delay_range = "Ritardo lancio: {chance}% di probabilita, {minSeconds}-{maxSeconds}",
	forecast_launch_delay_fixed = "Ritardo lancio: fisso 4.00s",
	forecast_shared_markers_owner_only = "Marcatori condivisi: solo proprietario",
	forecast_shared_marker_audio_owner_only = "Audio marker condivisi: solo proprietario",
	forecast_scatter = "Dispersione: {chance}% fino a {radius}m",
	forecast_cooldown_swing = "Variazione cooldown: {chance}% (0%-200% totale)",
	forecast_extra_strikes = "Attacchi extra: {a}% / {b}% / {c}% / {d}%",
	forecast_bunker_shift = "Shift Bunker: {chance}% (-{early}s / +{late}s)",
	forecast_cluster = "Cluster: dispersione x{disp}, spoletta +/- {fuse}%",
	forecast_abort_locked = "Annulla dopo conferma: {chance}% di blocco",
	toast_launch_delay_roll = "Roll ritardo lancio: {seconds}s",
	toast_random_mode = "Modalita casuale -> {mode}",
	toast_scatter_offset = "Offset dispersione: +{distance}m",
	toast_multi_launch = "Multi-lancio: +{count} attacco/i extra",
	toast_bunker_shift = "Shift Bunker: {shift}s",
	toast_cluster_dispersion_roll = "Dispersione cluster: x{value}",
	toast_cluster_fuse_roll = "Spoletta cluster: x{value}",
	toast_cooldown_roll = "Roll cooldown: {base}s -> {final}s (x{mult})",
})

mergeLocalizationEntries("de", {
	fun_label_randomLaunchDelayEnabled = "Chance auf zufallige Startverzogerung",
	fun_tooltip_randomLaunchDelayEnabled = "Chance, die feste 4-Sekunden-Startverzogerung durch eine Zufallsverzogerung zwischen Min. und Max. zu ersetzen.",
	fun_label_sharedMarkers = "Gemeinsame Marker",
	fun_tooltip_sharedMarkers = "Wenn aus, sieht nur der Besitzer des Schlags die Marker.",
	fun_label_sharedMarkerAudio = "Audio gemeinsamer Marker",
	fun_tooltip_sharedMarkerAudio = "Wenn aus, hort nur der Besitzer des Schlags die Marker-Sirene.",
	fun_label_randomModePerStrike = "Chance auf Zufallsmodus pro Schlag",
	fun_tooltip_randomModePerStrike = "Chance, dass ein Schlag den gewahlten Modus ignoriert und einen zufalligen aktiven Modus mit weniger Wiederholungen nimmt.",
	fun_label_noRoomForError = "Chance auf Kein-Spielraum-fur-Fehler",
	fun_tooltip_noRoomForError = "Chance, dass ein bestatigter Schlag nach dem zweiten Linksklick nicht mehr abgebrochen werden kann.",
	fun_label_markerColorRandomizer = "Zufallige Markerfarbe",
	fun_tooltip_markerColorRandomizer = "Andert die Markerrauchfarbe bei jedem Setzen zufallig.",
	fun_label_randomLaunchDelayMin = "Min. Startverzogerung",
	fun_tooltip_randomLaunchDelayMin = "Minimale Startverzogerung, wenn die Chance auf Zufallsverzogerung auslost.",
	fun_label_randomLaunchDelayMax = "Max. Startverzogerung",
	fun_tooltip_randomLaunchDelayMax = "Maximale Startverzogerung, wenn die Chance auf Zufallsverzogerung auslost.",
	fun_label_strikeScatterChance = "Streuungs-Chance",
	fun_tooltip_strikeScatterChance = "Chance, das Ziel vor dem Start zu versetzen. Hoher = weniger prazise.",
	fun_label_strikeScatterRadius = "Streuungsradius",
	fun_tooltip_strikeScatterRadius = "Maximale Versatzdistanz, wenn die Streuung auslost.",
	fun_label_cooldownVariance = "Cooldown-Varianz",
	fun_tooltip_cooldownVariance = "Chance, den Cooldown nach jedem Schlag zufallig zu verkurzen oder zu verlangern.",
	fun_label_bunkerDelayShiftChance = "Chance auf Bunker-Shift",
	fun_tooltip_bunkerDelayShiftChance = "Chance, die Bunker-Buster-Detonationsverzogerung zufallig fruher oder spater zu verschieben.",
	fun_label_bunkerEarlyShiftMax = "Max. fruher Shift",
	fun_tooltip_bunkerEarlyShiftMax = "Maximale Verringerung der Bunker-Verzogerung bei fruhem Shift.",
	fun_label_bunkerLateShiftMax = "Max. spater Shift",
	fun_tooltip_bunkerLateShiftMax = "Maximale Erhohung der Bunker-Verzogerung bei spatem Shift.",
	fun_label_clusterDispersionMultiplier = "Cluster-Streuung",
	fun_tooltip_clusterDispersionMultiplier = "Jeder Schlag zieht eine zufallige Cluster-Streuung zwischen diesem Wert und x1.00. Kleiner = enger, grosser = breiter.",
	fun_label_clusterFuseVariance = "Cluster-Zunder-Varianz",
	fun_tooltip_clusterFuseVariance = "Zufallige Variation der Zundzeit von Cluster-Submunition.",
	fun_label_multiLaunchChance = "Multi-Launch-Chance",
	fun_tooltip_multiLaunchChance = "Chance auf Extra-Schlage: #1 = dieser %, #2 = /3, #3 = /9, #4 = /27.",
	preset_spicy_label = "Pikant",
	preset_spicy_summary = "Ausgewogenes Chaos",
	preset_spicy_tooltip = "Moderate Unberechenbarkeit mit stabilem Tempo. Dieses Preset setzt Core und Extra Fun.",
	preset_full_chaos_label = "Totales Chaos",
	preset_full_chaos_summary = "Maximales Chaos",
	preset_full_chaos_tooltip = "Sehr hohe Zufalligkeit, grosse Streuung und haufige Kettenangriffe. Dieses Preset setzt Core und Extra Fun.",
	preset_tactical_label = "Taktisch",
	preset_tactical_summary = "Disziplinierte Kontrolle",
	preset_tactical_tooltip = "Wenig Zufall fur koordiniertes Spiel und langere Entscheidungsfenster. Dieses Preset setzt Core und Extra Fun.",
	preset_ghost_party_label = "Geisterparty",
	preset_ghost_party_summary = "Versteckte Marker",
	preset_ghost_party_tooltip = "Nur Besitzer sehen Marker, wahrend das Schlagverhalten unberechenbar bleibt. Dieses Preset setzt Core und Extra Fun.",
	preset_quick_draw_label = "Schnellziehen",
	preset_quick_draw_summary = "Schnell aber fair",
	preset_quick_draw_tooltip = "Das schnellste Tempo ohne vollen Spam. Dieses Preset setzt Core und Extra Fun.",
	preset_precision_strike_label = "Prazisionsschlag",
	preset_precision_strike_summary = "Wettkampfsicher",
	preset_precision_strike_tooltip = "Sauberes und berechenbares Verhalten mit strengem Tempo und minimalem Zufall. Dieses Preset setzt Core und Extra Fun.",
	preset_storm_rain_label = "Sturmregen",
	preset_storm_rain_summary = "Cluster-Chaos-Fokus",
	preset_storm_rain_tooltip = "Cluster-fokussierter Druck mit hoher Streuung, Zunder-Varianz und Kettenfolgen. Dieses Preset setzt Core und Extra Fun.",
	preset_hardline_comp_label = "Harte Linie",
	preset_hardline_comp_summary = "Wettkampf ohne Spam",
	preset_hardline_comp_tooltip = "Strenges Wettkampftempo mit hoher Bindung und Anti-Spam-Cooldowns. Dieses Preset setzt Core und Extra Fun.",
	hud_target_acquired = "ZIEL ERFASST",
	hud_confirm_target = "LMB: BESTATIGEN",
	hud_target_queued = "ZIEL IN WARTESCHLANGE",
	hud_abort = "R: ABBRECHEN",
	hud_assign_target = "LMB: ZIEL SETZEN",
	hud_out_of_range = "AUSSER REICHWEITE",
	hud_nope = "Nein.",
	hud_no_room_for_error = "KEIN SPIELRAUM FUR FEHLER",
	hud_strike_forecast = "Schlagvorschau",
	hud_evacuate_strike_zone = "VERLASSE DIE SCHLAGZONE",
	hud_distance = "DISTANZ: {distance}m",
	brief_reason_settings_updated = "BunkerBuster-Einstellungen aktualisiert",
	brief_core_cds = "Core-CD B/D/C: {a}s / {b}s / {c}s",
	brief_penalty_delay = "Strafe: {penalty}s | Bunker-Delay: {delay}s",
	brief_siren_shake = "Sirene: {distance}m | Wackeln: {state}",
	brief_modes_off = "Modi AUS: {modes}",
	brief_extra_fun_none = "Extra Fun: nichts aktiv",
	brief_more_rules = "+{count} mehr - Halte P fur alles",
	brief_chip_shared_markers_off = "Marker AUS",
	brief_chip_shared_marker_audio_off = "Marker-Audio AUS",
	brief_chip_random_delay = "Zufall Delay {min}-{max}s",
	brief_chip_random_mode = "Zufall Modus",
	brief_chip_no_abort = "Kein Abbruch",
	brief_chip_random_marker = "Zufall Marker",
	brief_chip_scatter = "Streuung {chance}%/{radius}m",
	brief_chip_cd_swing = "CD-Swing {chance}% (0%-200%)",
	brief_chip_multi = "Multi {chance}%",
	brief_chip_bunker_shift = "Bunker-Shift {chance}%",
	brief_chip_cluster_disp = "Cluster x{value}",
	brief_chip_fuse_var = "Zunder {chance}%",
	forecast_mode_random_enabled = "Modus: {mode}, Zufall {chance}%",
	forecast_mode_selected = "Modus: {mode}",
	forecast_launch_delay_range = "Startverzogerung: {chance}% Chance, {minSeconds}-{maxSeconds}",
	forecast_launch_delay_fixed = "Startverzogerung: fest 4.00s",
	forecast_shared_markers_owner_only = "Gemeinsame Marker: nur Besitzer",
	forecast_shared_marker_audio_owner_only = "Gemeinsames Marker-Audio: nur Besitzer",
	forecast_scatter = "Streuung: {chance}% bis {radius}m",
	forecast_cooldown_swing = "Cooldown-Swing: {chance}% (0%-200% gesamt)",
	forecast_extra_strikes = "Extra-Schlage: {a}% / {b}% / {c}% / {d}%",
	forecast_bunker_shift = "Bunker-Shift: {chance}% (-{early}s / +{late}s)",
	forecast_cluster = "Cluster: Streuung x{disp}, Zunder +/- {fuse}%",
	forecast_abort_locked = "Abbruch nach Bestatigung: {chance}% Sperr-Chance",
	toast_launch_delay_roll = "Startverzogerung-Roll: {seconds}s",
	toast_random_mode = "Zufallsmodus -> {mode}",
	toast_scatter_offset = "Streuungs-Offset: +{distance}m",
	toast_multi_launch = "Multi-Launch: +{count} Extra-Schlag(e)",
	toast_bunker_shift = "Bunker-Shift: {shift}s",
	toast_cluster_dispersion_roll = "Cluster-Streuung: x{value}",
	toast_cluster_fuse_roll = "Cluster-Zunder: x{value}",
	toast_cooldown_roll = "Cooldown-Roll: {base}s -> {final}s (x{mult})",
})

mergeLocalizationEntries("es", {
	fun_label_randomLaunchDelayEnabled = "Prob. retraso de lanzamiento aleatorio",
	fun_tooltip_randomLaunchDelayEnabled = "Probabilidad de sustituir el retraso fijo de 4 segundos por un retraso aleatorio entre el min. y el max.",
	fun_label_sharedMarkers = "Marcadores compartidos",
	fun_tooltip_sharedMarkers = "Si esta desactivado, solo el propietario del ataque ve los marcadores.",
	fun_label_sharedMarkerAudio = "Audio de marcadores compartidos",
	fun_tooltip_sharedMarkerAudio = "Si esta desactivado, solo el propietario del ataque oye la sirena del marcador.",
	fun_label_randomModePerStrike = "Prob. modo aleatorio por ataque",
	fun_tooltip_randomModePerStrike = "Probabilidad de que un ataque ignore el modo elegido y seleccione un modo activo aleatorio, con menos repeticiones.",
	fun_label_noRoomForError = "Prob. sin margen de error",
	fun_tooltip_noRoomForError = "Probabilidad de que un ataque confirmado ya no pueda cancelarse tras el segundo clic izquierdo.",
	fun_label_markerColorRandomizer = "Color aleatorio del marcador",
	fun_tooltip_markerColorRandomizer = "Cambia aleatoriamente el color del humo del marcador cada vez que se coloca.",
	fun_label_randomLaunchDelayMin = "Retraso de lanzamiento min.",
	fun_tooltip_randomLaunchDelayMin = "Retraso minimo de lanzamiento cuando se activa la probabilidad de retraso aleatorio.",
	fun_label_randomLaunchDelayMax = "Retraso de lanzamiento max.",
	fun_tooltip_randomLaunchDelayMax = "Retraso maximo de lanzamiento cuando se activa la probabilidad de retraso aleatorio.",
	fun_label_strikeScatterChance = "Prob. dispersion del ataque",
	fun_tooltip_strikeScatterChance = "Probabilidad de desviar el objetivo antes del lanzamiento. Cuanto mayor sea, menor sera la precision.",
	fun_label_strikeScatterRadius = "Radio de dispersion del ataque",
	fun_tooltip_strikeScatterRadius = "Distancia maxima del desplazamiento cuando se activa la dispersion.",
	fun_label_cooldownVariance = "Variacion del cooldown",
	fun_tooltip_cooldownVariance = "Probabilidad de reducir o aumentar aleatoriamente el cooldown tras cada ataque.",
	fun_label_bunkerDelayShiftChance = "Prob. cambio delay Bunker",
	fun_tooltip_bunkerDelayShiftChance = "Probabilidad de adelantar o retrasar aleatoriamente el delay de detonacion del Bunker Buster.",
	fun_label_bunkerEarlyShiftMax = "Max. adelanto",
	fun_tooltip_bunkerEarlyShiftMax = "Reduccion maxima del delay Bunker si sale un cambio temprano.",
	fun_label_bunkerLateShiftMax = "Max. retraso",
	fun_tooltip_bunkerLateShiftMax = "Aumento maximo del delay Bunker si sale un cambio tardio.",
	fun_label_clusterDispersionMultiplier = "Dispersion de cluster",
	fun_tooltip_clusterDispersionMultiplier = "Cada ataque obtiene una dispersion cluster aleatoria entre este valor y x1.00. Menor = mas cerrado, mayor = mas ancho.",
	fun_label_clusterFuseVariance = "Variacion de espoleta cluster",
	fun_tooltip_clusterFuseVariance = "Variacion aleatoria del tiempo de detonacion de las submuniciones cluster.",
	fun_label_multiLaunchChance = "Prob. multi-lanzamiento",
	fun_tooltip_multiLaunchChance = "Probabilidad de ataques extra: #1 = este %, #2 = /3, #3 = /9, #4 = /27.",
	preset_spicy_label = "Picante",
	preset_spicy_summary = "Caos equilibrado",
	preset_spicy_tooltip = "Imprevisibilidad moderada con ritmo estable. Este preset aplica Core y Extra Fun.",
	preset_full_chaos_label = "Caos total",
	preset_full_chaos_summary = "Caos maximo",
	preset_full_chaos_tooltip = "Aleatoriedad muy alta, gran dispersion y frecuentes ataques en cadena. Este preset aplica Core y Extra Fun.",
	preset_tactical_label = "Tactico",
	preset_tactical_summary = "Control disciplinado",
	preset_tactical_tooltip = "Configuracion de baja aleatoriedad para juego coordinado y ventanas de decision mas largas. Este preset aplica Core y Extra Fun.",
	preset_ghost_party_label = "Fiesta fantasma",
	preset_ghost_party_summary = "Marcadores ocultos",
	preset_ghost_party_tooltip = "Solo los propietarios ven los marcadores, mientras el comportamiento del ataque sigue siendo imprevisible. Este preset aplica Core y Extra Fun.",
	preset_quick_draw_label = "Desenfunde rapido",
	preset_quick_draw_summary = "Rapido pero justo",
	preset_quick_draw_tooltip = "El ritmo mas rapido sin caer en spam total. Este preset aplica Core y Extra Fun.",
	preset_precision_strike_label = "Golpe preciso",
	preset_precision_strike_summary = "Seguro para competicion",
	preset_precision_strike_tooltip = "Comportamiento limpio y predecible con ritmo estricto y aleatoriedad minima. Este preset aplica Core y Extra Fun.",
	preset_storm_rain_label = "Lluvia de tormenta",
	preset_storm_rain_summary = "Caos cluster",
	preset_storm_rain_tooltip = "Presion orientada al cluster con alta dispersion, variacion de espoleta y seguimientos encadenados. Este preset aplica Core y Extra Fun.",
	preset_hardline_comp_label = "Linea dura",
	preset_hardline_comp_summary = "Competitivo anti-spam",
	preset_hardline_comp_tooltip = "Ritmo competitivo estricto con mucho compromiso y cooldowns anti-spam. Este preset aplica Core y Extra Fun.",
	hud_target_acquired = "OBJETIVO ADQUIRIDO",
	hud_confirm_target = "LMB: CONFIRMAR",
	hud_target_queued = "OBJETIVO EN COLA",
	hud_abort = "R: CANCELAR",
	hud_assign_target = "LMB: ASIGNAR OBJETIVO",
	hud_out_of_range = "FUERA DE ALCANCE",
	hud_nope = "No.",
	hud_no_room_for_error = "SIN MARGEN DE ERROR",
	hud_strike_forecast = "Pronostico de ataque",
	hud_evacuate_strike_zone = "EVACUA LA ZONA DE ATAQUE",
	hud_distance = "DISTANCIA: {distance}m",
	brief_reason_settings_updated = "Ajustes de BunkerBuster actualizados",
	brief_core_cds = "CD Core B/D/C: {a}s / {b}s / {c}s",
	brief_penalty_delay = "Penalizacion: {penalty}s | Delay Bunker: {delay}s",
	brief_siren_shake = "Sirena: {distance}m | Sacudida: {state}",
	brief_modes_off = "Modos OFF: {modes}",
	brief_extra_fun_none = "Extra Fun: nada activo",
	brief_more_rules = "+{count} mas - Manten P para ver todo",
	brief_chip_shared_markers_off = "Marcadores OFF",
	brief_chip_shared_marker_audio_off = "Audio marcador OFF",
	brief_chip_random_delay = "Delay alea {min}-{max}s",
	brief_chip_random_mode = "Modo alea",
	brief_chip_no_abort = "Sin cancelar",
	brief_chip_random_marker = "Marcador alea",
	brief_chip_scatter = "Dispersion {chance}%/{radius}m",
	brief_chip_cd_swing = "Swing CD {chance}% (0%-200%)",
	brief_chip_multi = "Multi {chance}%",
	brief_chip_bunker_shift = "Shift Bunker {chance}%",
	brief_chip_cluster_disp = "Cluster x{value}",
	brief_chip_fuse_var = "Espoleta {chance}%",
	forecast_mode_random_enabled = "Modo: {mode}, aleatorio {chance}%",
	forecast_mode_selected = "Modo: {mode}",
	forecast_launch_delay_range = "Retraso de lanzamiento: {chance}% de probabilidad, {minSeconds}-{maxSeconds}",
	forecast_launch_delay_fixed = "Retraso de lanzamiento: fijo 4.00s",
	forecast_shared_markers_owner_only = "Marcadores compartidos: solo propietario",
	forecast_shared_marker_audio_owner_only = "Audio marcador compartido: solo propietario",
	forecast_scatter = "Dispersion: {chance}% hasta {radius}m",
	forecast_cooldown_swing = "Variacion cooldown: {chance}% (0%-200% total)",
	forecast_extra_strikes = "Ataques extra: {a}% / {b}% / {c}% / {d}%",
	forecast_bunker_shift = "Shift Bunker: {chance}% (-{early}s / +{late}s)",
	forecast_cluster = "Cluster: dispersion x{disp}, espoleta +/- {fuse}%",
	forecast_abort_locked = "Cancelar tras confirmar: {chance}% de bloqueo",
	toast_launch_delay_roll = "Tirada delay de lanzamiento: {seconds}s",
	toast_random_mode = "Modo aleatorio -> {mode}",
	toast_scatter_offset = "Offset de dispersion: +{distance}m",
	toast_multi_launch = "Multi-lanzamiento: +{count} ataque(s) extra",
	toast_bunker_shift = "Shift Bunker: {shift}s",
	toast_cluster_dispersion_roll = "Dispersion cluster: x{value}",
	toast_cluster_fuse_roll = "Espoleta cluster: x{value}",
	toast_cooldown_roll = "Tirada de cooldown: {base}s -> {final}s (x{mult})",
})

mergeLocalizationEntries("pl", {
	fun_label_randomLaunchDelayEnabled = "Szansa losowego opoznienia startu",
	fun_tooltip_randomLaunchDelayEnabled = "Szansa zastapienia stalego opoznienia 4 s losowym opoznieniem pomiedzy min. i maks.",
	fun_label_sharedMarkers = "Wspolne znaczniki",
	fun_tooltip_sharedMarkers = "Jesli wylaczone, znaczniki widzi tylko wlasciciel uderzenia.",
	fun_label_sharedMarkerAudio = "Dzwiek wspolnych znacznikow",
	fun_tooltip_sharedMarkerAudio = "Jesli wylaczone, syrene znacznika slyszy tylko wlasciciel uderzenia.",
	fun_label_randomModePerStrike = "Szansa losowego trybu na uderzenie",
	fun_tooltip_randomModePerStrike = "Szansa, ze uderzenie zignoruje wybrany tryb i wybierze losowy aktywny tryb z mniejsza szansa powtorzenia.",
	fun_label_noRoomForError = "Szansa braku miejsca na blad",
	fun_tooltip_noRoomForError = "Szansa, ze potwierdzonego uderzenia nie da sie anulowac po drugim kliknieciu LPM.",
	fun_label_markerColorRandomizer = "Losowy kolor znacznika",
	fun_tooltip_markerColorRandomizer = "Losowo zmienia kolor dymu znacznika przy kazdym postawieniu.",
	fun_label_randomLaunchDelayMin = "Min. opoznienie startu",
	fun_tooltip_randomLaunchDelayMin = "Minimalne opoznienie startu, gdy uruchomi sie szansa losowego opoznienia.",
	fun_label_randomLaunchDelayMax = "Maks. opoznienie startu",
	fun_tooltip_randomLaunchDelayMax = "Maksymalne opoznienie startu, gdy uruchomi sie szansa losowego opoznienia.",
	fun_label_strikeScatterChance = "Szansa rozrzutu uderzenia",
	fun_tooltip_strikeScatterChance = "Szansa przesuniecia celu przed startem. Wyzsze wartosci zmniejszaja precyzje.",
	fun_label_strikeScatterRadius = "Promien rozrzutu uderzenia",
	fun_tooltip_strikeScatterRadius = "Maksymalna odleglosc przesuniecia, gdy rozrzut sie aktywuje.",
	fun_label_cooldownVariance = "Wariancja cooldownu",
	fun_tooltip_cooldownVariance = "Szansa na losowe skrocenie lub wydluzenie cooldownu po kazdym uderzeniu.",
	fun_label_bunkerDelayShiftChance = "Szansa przesuniecia opoznienia Bunker",
	fun_tooltip_bunkerDelayShiftChance = "Szansa na losowe przyspieszenie lub opoznienie detonacji Bunker Buster.",
	fun_label_bunkerEarlyShiftMax = "Maks. wczesniejsze przesuniecie",
	fun_tooltip_bunkerEarlyShiftMax = "Maksymalne zmniejszenie opoznienia Bunker przy wczesnym przesunieciu.",
	fun_label_bunkerLateShiftMax = "Maks. pozniejsze przesuniecie",
	fun_tooltip_bunkerLateShiftMax = "Maksymalne zwiekszenie opoznienia Bunker przy pozniejszym przesunieciu.",
	fun_label_clusterDispersionMultiplier = "Rozrzut kasetowy",
	fun_tooltip_clusterDispersionMultiplier = "Kazde uderzenie losuje rozrzut kaset pomiedzy ta wartoscia a x1.00. Nizej = ciasniej, wyzej = szerzej.",
	fun_label_clusterFuseVariance = "Wariancja zapalnika kaset",
	fun_tooltip_clusterFuseVariance = "Losowa wariacja czasu detonacji subamunicji kasetowej.",
	fun_label_multiLaunchChance = "Szansa multi-startu",
	fun_tooltip_multiLaunchChance = "Szansa dodatkowych uderzen: #1 = ten %, #2 = /3, #3 = /9, #4 = /27.",
	preset_spicy_label = "Pikantnie",
	preset_spicy_summary = "Zbalansowany chaos",
	preset_spicy_tooltip = "Umiarkowana nieprzewidywalnosc przy stabilnym tempie. Ten preset ustawia Core i Extra Fun.",
	preset_full_chaos_label = "Pelny chaos",
	preset_full_chaos_summary = "Maksymalny chaos",
	preset_full_chaos_tooltip = "Bardzo wysoka losowosc, duzy rozrzut i czeste lancuchowe uderzenia. Ten preset ustawia Core i Extra Fun.",
	preset_tactical_label = "Taktyczny",
	preset_tactical_summary = "Zdyscyplinowana kontrola",
	preset_tactical_tooltip = "Niska losowosc pod zgrana gre i dluzsze okna decyzyjne. Ten preset ustawia Core i Extra Fun.",
	preset_ghost_party_label = "Impreza duchow",
	preset_ghost_party_summary = "Ukryte znaczniki",
	preset_ghost_party_tooltip = "Tylko wlasciciele widza znaczniki, a zachowanie uderzen pozostaje nieprzewidywalne. Ten preset ustawia Core i Extra Fun.",
	preset_quick_draw_label = "Szybkie dobycie",
	preset_quick_draw_summary = "Szybko ale uczciwie",
	preset_quick_draw_tooltip = "Najszybsze tempo bez pelnego spamu. Ten preset ustawia Core i Extra Fun.",
	preset_precision_strike_label = "Precyzyjne uderzenie",
	preset_precision_strike_summary = "Bezpieczne turniejowo",
	preset_precision_strike_tooltip = "Czyste i przewidywalne zachowanie z surowym tempem i minimalna losowoscia. Ten preset ustawia Core i Extra Fun.",
	preset_storm_rain_label = "Burzowy deszcz",
	preset_storm_rain_summary = "Kasetowy chaos",
	preset_storm_rain_tooltip = "Presja skupiona na klastrach z duzym rozrzutem, wariancja zapalnika i lancuchowymi kontynuacjami. Ten preset ustawia Core i Extra Fun.",
	preset_hardline_comp_label = "Twarda linia",
	preset_hardline_comp_summary = "Turniejowo bez spamu",
	preset_hardline_comp_tooltip = "Surowe tempo turniejowe z duzym zobowiazaniem i cooldownami anty-spam. Ten preset ustawia Core i Extra Fun.",
	hud_target_acquired = "CEL NAMIERZONY",
	hud_confirm_target = "LPM: POTWIERDZ",
	hud_target_queued = "CEL W KOLEJCE",
	hud_abort = "R: ANULUJ",
	hud_assign_target = "LPM: WYZNACZ CEL",
	hud_out_of_range = "POZA ZASIEGIEM",
	hud_nope = "Nie.",
	hud_no_room_for_error = "BRAK MIEJSCA NA BLAD",
	hud_strike_forecast = "Prognoza uderzenia",
	hud_evacuate_strike_zone = "OPUSC STREFE UDERZENIA",
	hud_distance = "DYSTANS: {distance}m",
	brief_reason_settings_updated = "Ustawienia BunkerBuster zaktualizowane",
	brief_core_cds = "CD Core B/D/C: {a}s / {b}s / {c}s",
	brief_penalty_delay = "Kara: {penalty}s | Opoznienie Bunker: {delay}s",
	brief_siren_shake = "Syrena: {distance}m | Drganie: {state}",
	brief_modes_off = "Tryby OFF: {modes}",
	brief_extra_fun_none = "Extra Fun: nic aktywnego",
	brief_more_rules = "+{count} wiecej - Przytrzymaj P dla calosci",
	brief_chip_shared_markers_off = "Znaczniki OFF",
	brief_chip_shared_marker_audio_off = "Audio mark. OFF",
	brief_chip_random_delay = "Los. opozn. {min}-{max}s",
	brief_chip_random_mode = "Los. tryb",
	brief_chip_no_abort = "Bez anul.",
	brief_chip_random_marker = "Los. marker",
	brief_chip_scatter = "Rozrzut {chance}%/{radius}m",
	brief_chip_cd_swing = "Swing CD {chance}% (0%-200%)",
	brief_chip_multi = "Multi {chance}%",
	brief_chip_bunker_shift = "Shift Bunker {chance}%",
	brief_chip_cluster_disp = "Kaseta x{value}",
	brief_chip_fuse_var = "Zapalnik {chance}%",
	forecast_mode_random_enabled = "Tryb: {mode}, losowy {chance}%",
	forecast_mode_selected = "Tryb: {mode}",
	forecast_launch_delay_range = "Opoznienie startu: {chance}% szansy, {minSeconds}-{maxSeconds}",
	forecast_launch_delay_fixed = "Opoznienie startu: stale 4.00s",
	forecast_shared_markers_owner_only = "Wspolne znaczniki: tylko wlasciciel",
	forecast_shared_marker_audio_owner_only = "Audio wspolnych znacznikow: tylko wlasciciel",
	forecast_scatter = "Rozrzut: {chance}% do {radius}m",
	forecast_cooldown_swing = "Swing cooldownu: {chance}% (0%-200% lacznie)",
	forecast_extra_strikes = "Dodatkowe uderzenia: {a}% / {b}% / {c}% / {d}%",
	forecast_bunker_shift = "Shift Bunker: {chance}% (-{early}s / +{late}s)",
	forecast_cluster = "Kaseta: rozrzut x{disp}, zapalnik +/- {fuse}%",
	forecast_abort_locked = "Anulowanie po potwierdzeniu: {chance}% szansy blokady",
	toast_launch_delay_roll = "Los opoznienia startu: {seconds}s",
	toast_random_mode = "Losowy tryb -> {mode}",
	toast_scatter_offset = "Przesuniecie rozrzutu: +{distance}m",
	toast_multi_launch = "Multi-start: +{count} dodatkowych uderzen",
	toast_bunker_shift = "Shift Bunker: {shift}s",
	toast_cluster_dispersion_roll = "Rozrzut kasety: x{value}",
	toast_cluster_fuse_roll = "Zapalnik kasety: x{value}",
	toast_cooldown_roll = "Los cooldownu: {base}s -> {final}s (x{mult})",
})

mergeLocalizationEntries("ja", {
	fun_label_randomLaunchDelayEnabled = "ランダム発射遅延率",
	fun_tooltip_randomLaunchDelayEnabled = "固定4秒の代わりに、最小/最大発射遅延の範囲でランダム遅延に置き換わる確率です。",
	fun_label_sharedMarkers = "共有マーカー",
	fun_tooltip_sharedMarkers = "オフの場合、攻撃の所有者だけがマーカー表示を見られます。",
	fun_label_sharedMarkerAudio = "共有マーカー音",
	fun_tooltip_sharedMarkerAudio = "オフの場合、攻撃の所有者だけがマーカーのサイレンを聞けます。",
	fun_label_randomModePerStrike = "攻撃ごとのランダムモード率",
	fun_tooltip_randomModePerStrike = "攻撃が選択中のモードを無視し、連続重複しにくい有効モードからランダムに選ぶ確率です。",
	fun_label_noRoomForError = "ミス厳禁率",
	fun_tooltip_noRoomForError = "確定後の攻撃が2回目の左クリック後にキャンセル不可になる確率です。",
	fun_label_markerColorRandomizer = "ランダムマーカー色",
	fun_tooltip_markerColorRandomizer = "マーカーを置くたびに煙の色をランダム化します。",
	fun_label_randomLaunchDelayMin = "発射遅延最小",
	fun_tooltip_randomLaunchDelayMin = "ランダム発射遅延率が発動したときの最小発射遅延です。",
	fun_label_randomLaunchDelayMax = "発射遅延最大",
	fun_tooltip_randomLaunchDelayMax = "ランダム発射遅延率が発動したときの最大発射遅延です。",
	fun_label_strikeScatterChance = "着弾散布率",
	fun_tooltip_strikeScatterChance = "発射前に目標位置をずらす確率です。高いほど精度が下がります。",
	fun_label_strikeScatterRadius = "着弾散布半径",
	fun_tooltip_strikeScatterRadius = "散布が発生したときの最大ずれ距離です。",
	fun_label_cooldownVariance = "クールダウン変動",
	fun_tooltip_cooldownVariance = "各攻撃後のクールダウンをランダムに短縮または延長する確率です。",
	fun_label_bunkerDelayShiftChance = "Bunker遅延シフト率",
	fun_tooltip_bunkerDelayShiftChance = "Bunker Busterの爆発遅延をランダムに前倒しまたは後ろ倒しする確率です。",
	fun_label_bunkerEarlyShiftMax = "前倒し最大",
	fun_tooltip_bunkerEarlyShiftMax = "前倒しが選ばれたときのBunker遅延の最大短縮量です。",
	fun_label_bunkerLateShiftMax = "後ろ倒し最大",
	fun_tooltip_bunkerLateShiftMax = "後ろ倒しが選ばれたときのBunker遅延の最大延長量です。",
	fun_label_clusterDispersionMultiplier = "クラスター拡散",
	fun_tooltip_clusterDispersionMultiplier = "各攻撃でこの値からx1.00までの間でランダムにクラスター拡散を決めます。低いほど密集、高いほど広がります。",
	fun_label_clusterFuseVariance = "クラスター信管変動",
	fun_tooltip_clusterFuseVariance = "クラスター子弾の起爆時間をランダムに変化させます。",
	fun_label_multiLaunchChance = "マルチ発射率",
	fun_tooltip_multiLaunchChance = "追加攻撃の確率です: #1 = この%、#2 = /3、#3 = /9、#4 = /27。",
	preset_spicy_label = "スパイシー",
	preset_spicy_summary = "バランス型カオス",
	preset_spicy_tooltip = "程よい予測不能さと安定したテンポ。Core と Extra Fun の両方を適用します。",
	preset_full_chaos_label = "フルカオス",
	preset_full_chaos_summary = "最大の混乱",
	preset_full_chaos_tooltip = "非常に高いランダム性、大きな散布、頻繁な連鎖攻撃。Core と Extra Fun の両方を適用します。",
	preset_tactical_label = "タクティカル",
	preset_tactical_summary = "規律ある制御",
	preset_tactical_tooltip = "低ランダム性で連携しやすく、判断猶予も長い構成。Core と Extra Fun の両方を適用します。",
	preset_ghost_party_label = "ゴーストパーティー",
	preset_ghost_party_summary = "隠しマーカー",
	preset_ghost_party_tooltip = "所有者だけがマーカーを見られ、攻撃挙動は予測しにくいままです。Core と Extra Fun の両方を適用します。",
	preset_quick_draw_label = "クイックドロー",
	preset_quick_draw_summary = "速いが公平",
	preset_quick_draw_tooltip = "完全なスパムにはならない範囲で最速のテンポです。Core と Extra Fun の両方を適用します。",
	preset_precision_strike_label = "精密攻撃",
	preset_precision_strike_summary = "競技向け安全",
	preset_precision_strike_tooltip = "厳格なテンポと最小限のランダム性で、クリーンかつ予測可能な挙動です。Core と Extra Fun の両方を適用します。",
	preset_storm_rain_label = "ストームレイン",
	preset_storm_rain_summary = "クラスター寄りの混乱",
	preset_storm_rain_tooltip = "クラスター中心の圧力、高い拡散、信管変動、連鎖追撃を持つ構成です。Core と Extra Fun の両方を適用します。",
	preset_hardline_comp_label = "ハードライン",
	preset_hardline_comp_summary = "スパムなし競技",
	preset_hardline_comp_tooltip = "厳しい競技テンポと高い責任、アンチスパムCDを持つ構成です。Core と Extra Fun の両方を適用します。",
	hud_target_acquired = "目標捕捉",
	hud_confirm_target = "LMB: 確定",
	hud_target_queued = "目標キュー済み",
	hud_abort = "R: 中止",
	hud_assign_target = "LMB: 目標指定",
	hud_out_of_range = "射程外",
	hud_nope = "無理。",
	hud_no_room_for_error = "ミス厳禁",
	hud_strike_forecast = "攻撃予測",
	hud_evacuate_strike_zone = "攻撃範囲から退避",
	hud_distance = "距離: {distance}m",
	brief_reason_settings_updated = "BunkerBuster設定を更新",
	brief_core_cds = "Core CD B/D/C: {a}s / {b}s / {c}s",
	brief_penalty_delay = "ペナルティ: {penalty}s | Bunker遅延: {delay}s",
	brief_siren_shake = "サイレン: {distance}m | 揺れ: {state}",
	brief_modes_off = "OFFモード: {modes}",
	brief_extra_fun_none = "Extra Fun: 有効なものなし",
	brief_more_rules = "+{count}件 - 全表示はP長押し",
	brief_chip_shared_markers_off = "共有マーカーOFF",
	brief_chip_shared_marker_audio_off = "共有音OFF",
	brief_chip_random_delay = "乱数遅延 {min}-{max}s",
	brief_chip_random_mode = "乱数モード",
	brief_chip_no_abort = "中止不可",
	brief_chip_random_marker = "乱数マーカー",
	brief_chip_scatter = "散布 {chance}%/{radius}m",
	brief_chip_cd_swing = "CD変動 {chance}% (0%-200%)",
	brief_chip_multi = "マルチ {chance}%",
	brief_chip_bunker_shift = "Bunkerシフト {chance}%",
	brief_chip_cluster_disp = "クラスター x{value}",
	brief_chip_fuse_var = "信管 {chance}%",
	forecast_mode_random_enabled = "モード: {mode}, ランダム化 {chance}%",
	forecast_mode_selected = "モード: {mode}",
	forecast_launch_delay_range = "発射遅延: {chance}%で {minSeconds}-{maxSeconds}",
	forecast_launch_delay_fixed = "発射遅延: 固定 4.00s",
	forecast_shared_markers_owner_only = "共有マーカー: 所有者のみ",
	forecast_shared_marker_audio_owner_only = "共有音: 所有者のみ",
	forecast_scatter = "散布: {chance}% 最大{radius}m",
	forecast_cooldown_swing = "クールダウン変動: {chance}% (合計0%-200%)",
	forecast_extra_strikes = "追加攻撃: {a}% / {b}% / {c}% / {d}%",
	forecast_bunker_shift = "Bunkerシフト: {chance}% (-{early}s / +{late}s)",
	forecast_cluster = "クラスター: 拡散 x{disp}, 信管 +/- {fuse}%",
	forecast_abort_locked = "確定後の中止: {chance}%でロック",
	toast_launch_delay_roll = "発射遅延ロール: {seconds}s",
	toast_random_mode = "ランダムモード -> {mode}",
	toast_scatter_offset = "散布オフセット: +{distance}m",
	toast_multi_launch = "マルチ発射: +{count} 追加攻撃",
	toast_bunker_shift = "Bunkerシフト: {shift}s",
	toast_cluster_dispersion_roll = "クラスター拡散: x{value}",
	toast_cluster_fuse_roll = "クラスター信管: x{value}",
	toast_cooldown_roll = "クールダウンロール: {base}s -> {final}s (x{mult})",
})

mergeLocalizationEntries("zh_cn", {
	fun_label_randomLaunchDelayEnabled = "随机发射延迟概率",
	fun_tooltip_randomLaunchDelayEnabled = "将固定 4 秒发射延迟替换为介于最小/最大发射延迟之间随机延迟的概率。",
	fun_label_sharedMarkers = "共享标记",
	fun_tooltip_sharedMarkers = "关闭后，只有攻击拥有者能看到标记视觉效果。",
	fun_label_sharedMarkerAudio = "共享标记音效",
	fun_tooltip_sharedMarkerAudio = "关闭后，只有攻击拥有者能听到标记警报声。",
	fun_label_randomModePerStrike = "每次攻击随机模式概率",
	fun_tooltip_randomModePerStrike = "攻击忽略当前选择模式、改为随机启用模式且降低重复概率的概率。",
	fun_label_noRoomForError = "不容出错概率",
	fun_tooltip_noRoomForError = "已确认的攻击在第二次左键后变为不可取消的概率。",
	fun_label_markerColorRandomizer = "随机标记颜色",
	fun_tooltip_markerColorRandomizer = "每次放置标记时随机改变烟雾颜色。",
	fun_label_randomLaunchDelayMin = "最小发射延迟",
	fun_tooltip_randomLaunchDelayMin = "随机发射延迟概率触发时的最小发射延迟。",
	fun_label_randomLaunchDelayMax = "最大发射延迟",
	fun_tooltip_randomLaunchDelayMax = "随机发射延迟概率触发时的最大发射延迟。",
	fun_label_strikeScatterChance = "攻击散布概率",
	fun_tooltip_strikeScatterChance = "发射前偏移目标点的概率。数值越高，精度越低。",
	fun_label_strikeScatterRadius = "攻击散布半径",
	fun_tooltip_strikeScatterRadius = "散布触发时允许的最大偏移距离。",
	fun_label_cooldownVariance = "冷却波动",
	fun_tooltip_cooldownVariance = "每次攻击后随机缩短或延长冷却时间的概率。",
	fun_label_bunkerDelayShiftChance = "Bunker 延迟偏移概率",
	fun_tooltip_bunkerDelayShiftChance = "随机提前或延后 Bunker Buster 主爆延迟的概率。",
	fun_label_bunkerEarlyShiftMax = "最早提前量",
	fun_tooltip_bunkerEarlyShiftMax = "触发提前偏移时，Bunker 延迟最多减少多少。",
	fun_label_bunkerLateShiftMax = "最晚延后量",
	fun_tooltip_bunkerLateShiftMax = "触发延后偏移时，Bunker 延迟最多增加多少。",
	fun_label_clusterDispersionMultiplier = "集束扩散",
	fun_tooltip_clusterDispersionMultiplier = "每次攻击会在该值与 x1.00 之间随机决定集束扩散。越低越集中，越高越分散。",
	fun_label_clusterFuseVariance = "集束引信波动",
	fun_tooltip_clusterFuseVariance = "随机改变集束子弹药的起爆时间。",
	fun_label_multiLaunchChance = "多重发射概率",
	fun_tooltip_multiLaunchChance = "额外攻击概率：#1 = 该%，#2 = /3，#3 = /9，#4 = /27。",
	preset_spicy_label = "微辣",
	preset_spicy_summary = "平衡混乱",
	preset_spicy_tooltip = "适度不可预测，但节奏稳定。该预设会同时应用 Core 和 Extra Fun。",
	preset_full_chaos_label = "完全混乱",
	preset_full_chaos_summary = "最大混战",
	preset_full_chaos_tooltip = "极高随机性、大范围散布和频繁连锁攻击。该预设会同时应用 Core 和 Extra Fun。",
	preset_tactical_label = "战术",
	preset_tactical_summary = "纪律控制",
	preset_tactical_tooltip = "低随机性，更适合协同玩法和更长决策窗口。该预设会同时应用 Core 和 Extra Fun。",
	preset_ghost_party_label = "幽灵派对",
	preset_ghost_party_summary = "隐藏标记",
	preset_ghost_party_tooltip = "只有拥有者能看到标记，而攻击行为仍保持不可预测。该预设会同时应用 Core 和 Extra Fun。",
	preset_quick_draw_label = "快速拔枪",
	preset_quick_draw_summary = "快但公平",
	preset_quick_draw_tooltip = "最快的节奏，但不会变成纯粹刷屏。该预设会同时应用 Core 和 Extra Fun。",
	preset_precision_strike_label = "精确打击",
	preset_precision_strike_summary = "竞赛安全",
	preset_precision_strike_tooltip = "行为干净可预测，节奏严格，随机性最低。该预设会同时应用 Core 和 Extra Fun。",
	preset_storm_rain_label = "风暴雨",
	preset_storm_rain_summary = "偏向集束混乱",
	preset_storm_rain_tooltip = "偏重集束压制，拥有高扩散、高引信波动和连锁追击。该预设会同时应用 Core 和 Extra Fun。",
	preset_hardline_comp_label = "强硬线",
	preset_hardline_comp_summary = "无刷屏竞技",
	preset_hardline_comp_tooltip = "严格的竞技节奏，高承诺度，并带有反刷屏冷却。该预设会同时应用 Core 和 Extra Fun。",
	hud_target_acquired = "目标已锁定",
	hud_confirm_target = "LMB: 确认",
	hud_target_queued = "目标已排队",
	hud_abort = "R: 取消",
	hud_assign_target = "LMB: 指定目标",
	hud_out_of_range = "超出范围",
	hud_nope = "不行。",
	hud_no_room_for_error = "不容出错",
	hud_strike_forecast = "攻击预报",
	hud_evacuate_strike_zone = "立即撤离打击区",
	hud_distance = "距离: {distance}m",
	brief_reason_settings_updated = "BunkerBuster 设置已更新",
	brief_core_cds = "Core 冷却 B/D/C: {a}s / {b}s / {c}s",
	brief_penalty_delay = "惩罚: {penalty}s | Bunker 延迟: {delay}s",
	brief_siren_shake = "警报: {distance}m | 震动: {state}",
	brief_modes_off = "已关闭模式: {modes}",
	brief_extra_fun_none = "Extra Fun: 无激活规则",
	brief_more_rules = "+{count} 条更多 - 按住 P 查看全部",
	brief_chip_shared_markers_off = "共享标记关",
	brief_chip_shared_marker_audio_off = "共享音效关",
	brief_chip_random_delay = "随机延迟 {min}-{max}s",
	brief_chip_random_mode = "随机模式",
	brief_chip_no_abort = "不可取消",
	brief_chip_random_marker = "随机标记",
	brief_chip_scatter = "散布 {chance}%/{radius}m",
	brief_chip_cd_swing = "冷却波动 {chance}% (0%-200%)",
	brief_chip_multi = "多重 {chance}%",
	brief_chip_bunker_shift = "Bunker 偏移 {chance}%",
	brief_chip_cluster_disp = "集束 x{value}",
	brief_chip_fuse_var = "引信 {chance}%",
	forecast_mode_random_enabled = "模式: {mode}，随机化 {chance}%",
	forecast_mode_selected = "模式: {mode}",
	forecast_launch_delay_range = "发射延迟: {chance}% 概率，{minSeconds}-{maxSeconds}",
	forecast_launch_delay_fixed = "发射延迟: 固定 4.00s",
	forecast_shared_markers_owner_only = "共享标记: 仅拥有者",
	forecast_shared_marker_audio_owner_only = "共享标记音效: 仅拥有者",
	forecast_scatter = "散布: {chance}% 最远 {radius}m",
	forecast_cooldown_swing = "冷却波动: {chance}% (总计 0%-200%)",
	forecast_extra_strikes = "额外攻击: {a}% / {b}% / {c}% / {d}%",
	forecast_bunker_shift = "Bunker 偏移: {chance}% (-{early}s / +{late}s)",
	forecast_cluster = "集束: 扩散 x{disp}, 引信 +/- {fuse}%",
	forecast_abort_locked = "确认后取消: {chance}% 锁定概率",
	toast_launch_delay_roll = "发射延迟结果: {seconds}s",
	toast_random_mode = "随机模式 -> {mode}",
	toast_scatter_offset = "散布偏移: +{distance}m",
	toast_multi_launch = "多重发射: +{count} 次额外攻击",
	toast_bunker_shift = "Bunker 偏移: {shift}s",
	toast_cluster_dispersion_roll = "集束扩散结果: x{value}",
	toast_cluster_fuse_roll = "集束引信结果: x{value}",
	toast_cooldown_roll = "冷却结果: {base}s -> {final}s (x{mult})",
})

mergeLocalizationEntries("ja", {
	hud_distance = "距離: {distance}{unit}",
	brief_siren_shake = "サイレン: {distance} | 揺れ: {state}",
	forecast_launch_delay_range = "発射遅延: {chance}%で {minSeconds}-{maxSeconds}",
	forecast_launch_delay_fixed = "発射遅延: 固定 {delaySeconds}",
	forecast_scatter = "散布: {chance}% 最大{radiusMeters}",
	forecast_bunker_shift = "Bunkerシフト: {chance}% (-{earlySeconds} / +{lateSeconds})",
	toast_launch_delay_roll = "発射遅延ロール: {secondsText}",
	toast_scatter_offset = "散布オフセット: +{distanceText}",
	toast_bunker_shift = "Bunkerシフト: {shiftSeconds}",
	toast_cooldown_roll = "クールダウンロール: {baseSeconds} -> {finalSeconds} (x{mult})",
})

mergeLocalizationEntries("zh_cn", {
	unit_meters_short = "米",
	hud_distance = "距离: {distance}{unit}",
	brief_siren_shake = "警报: {distance} | 震动: {state}",
	forecast_launch_delay_range = "发射延迟: {chance}% 概率，{minSeconds}-{maxSeconds}",
	forecast_launch_delay_fixed = "发射延迟: 固定 {delaySeconds}",
	forecast_scatter = "散布: {chance}% 最远 {radiusMeters}",
	forecast_bunker_shift = "Bunker 偏移: {chance}% (-{earlySeconds} / +{lateSeconds})",
	toast_launch_delay_roll = "发射延迟结果: {secondsText}",
	toast_scatter_offset = "散布偏移: +{distanceText}",
	toast_bunker_shift = "Bunker 偏移: {shiftSeconds}",
	toast_cooldown_roll = "冷却结果: {baseSeconds} -> {finalSeconds} (x{mult})",
})

mergeLocalizationEntries("uk", {
	section_prop_availability = "Доступність пропів",
	label_warhead_prop = "Проп бойової частини",
	tooltip_warhead_prop = "Увімкнути або вимкнути спавн пропа бойової частини для всіх гравців.",
	label_cluster_prop = "Проп касетної ракети",
	tooltip_cluster_prop = "Увімкнути або вимкнути спавн пропа касетної ракети для всіх гравців.",
})

mergeLocalizationEntries("ru", {
	section_prop_availability = "Доступность пропов",
	label_warhead_prop = "Проп боеголовки",
	tooltip_warhead_prop = "Включить или отключить спавн пропа боеголовки для всех игроков.",
	label_cluster_prop = "Проп кассетной ракеты",
	tooltip_cluster_prop = "Включить или отключить спавн пропа кассетной ракеты для всех игроков.",
})

mergeLocalizationEntries("fr", {
	section_prop_availability = "Disponibilite des props",
	label_warhead_prop = "Prop ogive",
	tooltip_warhead_prop = "Active ou desactive l'apparition du prop ogive pour tous les joueurs.",
	label_cluster_prop = "Prop cluster",
	tooltip_cluster_prop = "Active ou desactive l'apparition du prop cluster pour tous les joueurs.",
})

mergeLocalizationEntries("it", {
	section_prop_availability = "Disponibilita prop",
	label_warhead_prop = "Prop testata",
	tooltip_warhead_prop = "Abilita o disabilita lo spawn del prop testata per tutti i giocatori.",
	label_cluster_prop = "Prop cluster",
	tooltip_cluster_prop = "Abilita o disabilita lo spawn del prop cluster per tutti i giocatori.",
})

mergeLocalizationEntries("de", {
	section_prop_availability = "Prop-Verfugbarkeit",
	label_warhead_prop = "Sprengkopf-Prop",
	tooltip_warhead_prop = "Aktiviert oder deaktiviert das Spawnen des Sprengkopf-Props fur alle Spieler.",
	label_cluster_prop = "Cluster-Prop",
	tooltip_cluster_prop = "Aktiviert oder deaktiviert das Spawnen des Cluster-Props fur alle Spieler.",
})

mergeLocalizationEntries("es", {
	section_prop_availability = "Disponibilidad de props",
	label_warhead_prop = "Prop de ojiva",
	tooltip_warhead_prop = "Activa o desactiva el spawn del prop de ojiva para todos los jugadores.",
	label_cluster_prop = "Prop de racimo",
	tooltip_cluster_prop = "Activa o desactiva el spawn del prop de racimo para todos los jugadores.",
})

mergeLocalizationEntries("pl", {
	section_prop_availability = "Dostepnosc propow",
	label_warhead_prop = "Prop glowicy",
	tooltip_warhead_prop = "Wlacza lub wylacza spawn propa glowicy dla wszystkich graczy.",
	label_cluster_prop = "Prop kasetowy",
	tooltip_cluster_prop = "Wlacza lub wylacza spawn propa kasetowego dla wszystkich graczy.",
})

mergeLocalizationEntries("ja", {
	section_prop_availability = "プロップの利用可否",
	label_warhead_prop = "弾頭プロップ",
	tooltip_warhead_prop = "全プレイヤー向けに弾頭プロップのスポーンを有効または無効にします。",
	label_cluster_prop = "クラスタープロップ",
	tooltip_cluster_prop = "全プレイヤー向けにクラスタープロップのスポーンを有効または無効にします。",
})

mergeLocalizationEntries("zh_cn", {
	section_prop_availability = "物件可用性",
	label_warhead_prop = "战斗部物件",
	tooltip_warhead_prop = "为所有玩家启用或禁用战斗部物件的生成。",
	label_cluster_prop = "集束导弹物件",
	tooltip_cluster_prop = "为所有玩家启用或禁用集束导弹物件的生成。",
})

mergeLocalizationEntries("uk", {
	section_prop_availability = "Озброєння пропів",
	label_warhead_prop = "Проп бойової частини",
	tooltip_warhead_prop = "Визначає, чи проп бойової частини з'являється озброєним або безпечним для всіх гравців. Безпечний проп можна спавнити, але він не вибухне.",
	label_cluster_prop = "Проп касетної ракети",
	tooltip_cluster_prop = "Визначає, чи проп касетної ракети з'являється озброєним або безпечним для всіх гравців. Безпечний проп можна спавнити, але він не випускає суббоєприпаси і не вибухає.",
	button_prop_safe = "Безп.",
	button_prop_armed = "Озбр.",
	state_prop_safe = "Безпечний",
	state_prop_armed = "Озброєний",
})

mergeLocalizationEntries("ru", {
	section_prop_availability = "Вооружение пропов",
	label_warhead_prop = "Проп боеголовки",
	tooltip_warhead_prop = "Определяет, появляется ли проп боеголовки вооруженным или безопасным для всех игроков. Безопасный проп можно спавнить, но он не взорвется.",
	label_cluster_prop = "Проп кассетной ракеты",
	tooltip_cluster_prop = "Определяет, появляется ли проп кассетной ракеты вооруженным или безопасным для всех игроков. Безопасный проп можно спавнить, но он не выпускает суббоеприпасы и не взрывается.",
	button_prop_safe = "Безоп.",
	button_prop_armed = "Воор.",
	state_prop_safe = "Безопасный",
	state_prop_armed = "Вооружен",
})

mergeLocalizationEntries("fr", {
	section_prop_availability = "Armement des props",
	label_warhead_prop = "Prop ogive",
	tooltip_warhead_prop = "Definit si le prop ogive apparait arme ou securise pour tous les joueurs. Un prop securise peut toujours etre pose, mais il ne peut pas exploser.",
	label_cluster_prop = "Prop cluster",
	tooltip_cluster_prop = "Definit si le prop cluster apparait arme ou securise pour tous les joueurs. Un prop securise peut toujours etre pose, mais il ne libere pas les sous-munitions et n'explose pas.",
	button_prop_safe = "Sur",
	button_prop_armed = "Arme",
	state_prop_safe = "Securise",
	state_prop_armed = "Arme",
})

mergeLocalizationEntries("it", {
	section_prop_availability = "Armamento prop",
	label_warhead_prop = "Prop testata",
	tooltip_warhead_prop = "Sceglie se il prop testata appare armato o sicuro per tutti i giocatori. Un prop sicuro puo ancora essere spawnato, ma non puo esplodere.",
	label_cluster_prop = "Prop cluster",
	tooltip_cluster_prop = "Sceglie se il prop cluster appare armato o sicuro per tutti i giocatori. Un prop sicuro puo ancora essere spawnato, ma non puo rilasciare submunizioni ne esplodere.",
	button_prop_safe = "Sic.",
	button_prop_armed = "Arma",
	state_prop_safe = "Sicuro",
	state_prop_armed = "Armato",
})

mergeLocalizationEntries("de", {
	section_prop_availability = "Prop-Bewaffnung",
	label_warhead_prop = "Sprengkopf-Prop",
	tooltip_warhead_prop = "Bestimmt, ob der Sprengkopf-Prop fur alle Spieler scharf oder sicher spawnt. Ein sicherer Prop kann weiter gespawnt werden, aber nicht detonieren.",
	label_cluster_prop = "Cluster-Prop",
	tooltip_cluster_prop = "Bestimmt, ob der Cluster-Prop fur alle Spieler scharf oder sicher spawnt. Ein sicherer Prop kann weiter gespawnt werden, setzt aber keine Bomblets frei und detoniert nicht.",
	button_prop_safe = "Sich.",
	button_prop_armed = "Scharf",
	state_prop_safe = "Sicher",
	state_prop_armed = "Scharf",
})

mergeLocalizationEntries("es", {
	section_prop_availability = "Armado de props",
	label_warhead_prop = "Prop de ojiva",
	tooltip_warhead_prop = "Define si el prop de ojiva aparece armado o seguro para todos los jugadores. Un prop seguro aun puede generarse, pero no puede detonar.",
	label_cluster_prop = "Prop de racimo",
	tooltip_cluster_prop = "Define si el prop de racimo aparece armado o seguro para todos los jugadores. Un prop seguro aun puede generarse, pero no puede liberar submuniciones ni detonar.",
	button_prop_safe = "Seg.",
	button_prop_armed = "Armar",
	state_prop_safe = "Seguro",
	state_prop_armed = "Armado",
})

mergeLocalizationEntries("ja", {
	section_prop_availability = "プロップ武装",
	label_warhead_prop = "弾頭プロップ",
	tooltip_warhead_prop = "弾頭プロップを全プレイヤー向けに武装状態で出すか、安全状態で出すかを決めます。安全状態でもスポーンできますが、爆発しません。",
	label_cluster_prop = "クラスタープロップ",
	tooltip_cluster_prop = "クラスタープロップを全プレイヤー向けに武装状態で出すか、安全状態で出すかを決めます。安全状態でもスポーンできますが、子弾を放出せず爆発もしません。",
	button_prop_safe = "安全",
	button_prop_armed = "武装",
	state_prop_safe = "安全",
	state_prop_armed = "武装済み",
})

mergeLocalizationEntries("pl", {
	section_prop_availability = "Uzbrojenie propow",
	label_warhead_prop = "Prop glowicy",
	tooltip_warhead_prop = "Okresla, czy prop glowicy pojawia sie uzbrojony czy bezpieczny dla wszystkich graczy. Bezpieczny prop nadal mozna zrespawnowac, ale nie wybuchnie.",
	label_cluster_prop = "Prop kasetowy",
	tooltip_cluster_prop = "Okresla, czy prop kasetowy pojawia sie uzbrojony czy bezpieczny dla wszystkich graczy. Bezpieczny prop nadal mozna zrespawnowac, ale nie uwolni podpociskow i nie wybuchnie.",
	button_prop_safe = "Bezp.",
	button_prop_armed = "Uzbr.",
	state_prop_safe = "Bezpieczny",
	state_prop_armed = "Uzbrojony",
})

mergeLocalizationEntries("zh_cn", {
	section_prop_availability = "物件武装",
	label_warhead_prop = "战斗部物件",
	tooltip_warhead_prop = "决定战斗部物件为所有玩家生成时是武装状态还是安全状态。安全状态下仍可生成，但不会爆炸。",
	label_cluster_prop = "集束导弹物件",
	tooltip_cluster_prop = "决定集束导弹物件为所有玩家生成时是武装状态还是安全状态。安全状态下仍可生成，但不会释放子炸弹，也不会爆炸。",
	button_prop_safe = "安全",
	button_prop_armed = "武装",
	state_prop_safe = "安全",
	state_prop_armed = "已武装",
})

mergeLocalizationEntries("en", {
	tooltip_cluster_prop = "Choose whether the cluster missile spawns armed or safe for all players. Safe missiles can still release panels and bomblets, but the bomblets will not detonate.",
})

mergeLocalizationEntries("uk", {
	tooltip_cluster_prop = "Визначає, чи касетна ракета з'являється озброєною чи безпечною для всіх гравців. Безпечна ракета все ще скидає панелі й суббоєприпаси, але суббоєприпаси не вибухають.",
})

mergeLocalizationEntries("ru", {
	tooltip_cluster_prop = "Определяет, появляется ли кассетная ракета вооруженной или безопасной для всех игроков. Безопасная ракета все еще сбрасывает панели и суббоеприпасы, но суббоеприпасы не взрываются.",
})

mergeLocalizationEntries("fr", {
	tooltip_cluster_prop = "Definit si le missile a sous-munitions apparait arme ou securise pour tous les joueurs. Un missile securise peut toujours liberer ses panneaux et sous-munitions, mais les sous-munitions n'explosent pas.",
})

mergeLocalizationEntries("it", {
	tooltip_cluster_prop = "Sceglie se il missile cluster appare armato o sicuro per tutti i giocatori. Un missile sicuro puo comunque rilasciare pannelli e submunizioni, ma le submunizioni non esploderanno.",
})

mergeLocalizationEntries("de", {
	tooltip_cluster_prop = "Bestimmt, ob die Clusterrakete fur alle Spieler scharf oder sicher spawnt. Eine sichere Rakete kann weiterhin Paneele und Bomblets freisetzen, aber die Bomblets detonieren nicht.",
})

mergeLocalizationEntries("es", {
	tooltip_cluster_prop = "Define si el misil de racimo aparece armado o seguro para todos los jugadores. Un misil seguro aun puede soltar paneles y submuniciones, pero las submuniciones no detonaran.",
})

mergeLocalizationEntries("ja", {
	tooltip_cluster_prop = "クラスター ミサイルを全プレイヤー向けに武装状態で出すか、安全状態で出すかを決めます。安全状態でもパネルと子弾は放出されますが、子弾は爆発しません。",
})

mergeLocalizationEntries("pl", {
	tooltip_cluster_prop = "Okresla, czy pocisk kasetowy pojawia sie uzbrojony czy bezpieczny dla wszystkich graczy. Bezpieczny pocisk nadal zrzuci panele i podpociski, ale podpociski nie wybuchna.",
})

mergeLocalizationEntries("zh_cn", {
	tooltip_cluster_prop = "决定集束导弹为所有玩家生成时是武装状态还是安全状态。安全状态下仍会释放面板和子炸弹，但子炸弹不会爆炸。",
})

mergeLocalizationEntries("en", {
	label_warhead_prop = "Standard missile",
	tooltip_warhead_prop = "Choose whether the standard missile spawns armed or safe for all players. Safe missiles can still be spawned, but they cannot detonate.",
	label_cluster_prop = "Cluster missile",
})

mergeLocalizationEntries("uk", {
	label_warhead_prop = "Стандартна ракета",
	tooltip_warhead_prop = "Визначає, чи стандартна ракета з'являється озброєною чи безпечною для всіх гравців. Безпечну ракету все ще можна спавнити, але вона не вибухне.",
	label_cluster_prop = "Касетна ракета",
})

mergeLocalizationEntries("ru", {
	label_warhead_prop = "Стандартная ракета",
	tooltip_warhead_prop = "Определяет, появляется ли стандартная ракета вооруженной или безопасной для всех игроков. Безопасную ракету все еще можно спавнить, но она не взорвется.",
	label_cluster_prop = "Кассетная ракета",
})

mergeLocalizationEntries("fr", {
	label_warhead_prop = "Missile standard",
	tooltip_warhead_prop = "Definit si le missile standard apparait arme ou securise pour tous les joueurs. Un missile securise peut toujours etre pose, mais il ne peut pas exploser.",
	label_cluster_prop = "Missile a sous-munitions",
})

mergeLocalizationEntries("it", {
	label_warhead_prop = "Missile standard",
	tooltip_warhead_prop = "Sceglie se il missile standard appare armato o sicuro per tutti i giocatori. Un missile sicuro puo ancora essere spawnato, ma non puo esplodere.",
	label_cluster_prop = "Missile cluster",
})

mergeLocalizationEntries("de", {
	label_warhead_prop = "Standardrakete",
	tooltip_warhead_prop = "Bestimmt, ob die Standardrakete fur alle Spieler scharf oder sicher spawnt. Eine sichere Rakete kann weiter gespawnt werden, aber nicht detonieren.",
	label_cluster_prop = "Clusterrakete",
})

mergeLocalizationEntries("es", {
	label_warhead_prop = "Misil estandar",
	tooltip_warhead_prop = "Define si el misil estandar aparece armado o seguro para todos los jugadores. Un misil seguro aun puede generarse, pero no puede detonar.",
	label_cluster_prop = "Misil de racimo",
})

mergeLocalizationEntries("ja", {
	label_warhead_prop = "標準ミサイル",
	tooltip_warhead_prop = "標準ミサイルを全プレイヤー向けに武装状態で出すか、安全状態で出すかを決めます。安全状態でもスポーンできますが、爆発しません。",
	label_cluster_prop = "クラスター ミサイル",
})

mergeLocalizationEntries("pl", {
	label_warhead_prop = "Standardowy pocisk",
	tooltip_warhead_prop = "Okresla, czy standardowy pocisk pojawia sie uzbrojony czy bezpieczny dla wszystkich graczy. Bezpieczny pocisk nadal mozna zrespawnowac, ale nie wybuchnie.",
	label_cluster_prop = "Pocisk kasetowy",
})

mergeLocalizationEntries("zh_cn", {
	label_warhead_prop = "标准导弹",
	tooltip_warhead_prop = "决定标准导弹为所有玩家生成时是武装状态还是安全状态。安全状态下仍可生成，但不会爆炸。",
	label_cluster_prop = "集束导弹",
})

local LEGACY_FUN_SETTINGS_V1_COUNT = 24
local LEGACY_FUN_SETTINGS_V1_MAP = {
	[1] = "randomLaunchDelayEnabled",
	[2] = "randomLaunchDelayMin",
	[3] = "randomLaunchDelayMax",
	[4] = "sharedMarkers",
	[5] = "sharedMarkerAudio",
	[6] = "randomModePerStrike",
	[7] = "strikeScatterChance",
	[8] = "strikeScatterRadius",
	[9] = "cooldownVariance",
	[10] = "bunkerDelayShiftChance",
	[11] = "bunkerEarlyShiftMax",
	[12] = "bunkerLateShiftMax",
	[16] = "clusterDispersionMultiplier",
	[18] = "clusterFuseVariance",
	[20] = "multiLaunchChance",
	[22] = "markerColorRandomizer",
}

local LEGACY_FUN_SETTINGS_V2_COUNT = 25
local LEGACY_FUN_SETTINGS_V2_MAP = {
	[1] = "randomLaunchDelayEnabled",
	[2] = "randomLaunchDelayMin",
	[3] = "randomLaunchDelayMax",
	[4] = "sharedMarkers",
	[5] = "sharedMarkerAudio",
	[6] = "randomModePerStrike",
	[7] = "noRoomForError",
	[8] = "strikeScatterChance",
	[9] = "strikeScatterRadius",
	[10] = "cooldownVariance",
	[11] = "bunkerDelayShiftChance",
	[12] = "bunkerEarlyShiftMax",
	[13] = "bunkerLateShiftMax",
	[17] = "clusterDispersionMultiplier",
	[19] = "clusterFuseVariance",
	[21] = "multiLaunchChance",
	[23] = "markerColorRandomizer",
}

local LEGACY_FUN_SETTINGS_V3_COUNT = 20
local LEGACY_FUN_SETTINGS_V3_MAP = {
	[1] = "randomLaunchDelayEnabled",
	[2] = "randomLaunchDelayMin",
	[3] = "randomLaunchDelayMax",
	[4] = "sharedMarkers",
	[5] = "sharedMarkerAudio",
	[6] = "randomModePerStrike",
	[7] = "noRoomForError",
	[8] = "strikeScatterChance",
	[9] = "strikeScatterRadius",
	[10] = "cooldownVariance",
	[11] = "bunkerDelayShiftChance",
	[12] = "bunkerEarlyShiftMax",
	[13] = "bunkerLateShiftMax",
	[15] = "clusterDispersionMultiplier",
	[17] = "clusterFuseVariance",
	[18] = "multiLaunchChance",
	[20] = "markerColorRandomizer",
}

local LEGACY_FUN_SETTINGS_V4_COUNT = 19
local LEGACY_FUN_SETTINGS_V4_MAP = {
	[1] = "randomLaunchDelayEnabled",
	[2] = "randomLaunchDelayMin",
	[3] = "randomLaunchDelayMax",
	[4] = "sharedMarkers",
	[5] = "sharedMarkerAudio",
	[6] = "randomModePerStrike",
	[7] = "noRoomForError",
	[8] = "strikeScatterChance",
	[9] = "strikeScatterRadius",
	[10] = "cooldownVariance",
	[11] = "bunkerDelayShiftChance",
	[12] = "bunkerEarlyShiftMax",
	[13] = "bunkerLateShiftMax",
	[15] = "clusterDispersionMultiplier",
	[16] = "clusterFuseVariance",
	[17] = "multiLaunchChance",
	[19] = "markerColorRandomizer",
}

local LEGACY_FUN_SETTINGS_V5_COUNT = 18
local LEGACY_FUN_SETTINGS_V5_MAP = {
	[1] = "randomLaunchDelayEnabled",
	[2] = "randomLaunchDelayMin",
	[3] = "randomLaunchDelayMax",
	[4] = "sharedMarkers",
	[5] = "sharedMarkerAudio",
	[6] = "randomModePerStrike",
	[7] = "noRoomForError",
	[8] = "strikeScatterChance",
	[9] = "strikeScatterRadius",
	[10] = "cooldownVariance",
	[11] = "bunkerDelayShiftChance",
	[12] = "bunkerEarlyShiftMax",
	[13] = "bunkerLateShiftMax",
	[14] = "clusterDispersionMultiplier",
	[15] = "clusterFuseVariance",
	[16] = "multiLaunchChance",
	[18] = "markerColorRandomizer",
}

local LEGACY_FUN_SETTINGS_V6_COUNT = 17
local LEGACY_FUN_SETTINGS_V6_MAP = {
	[1] = "randomLaunchDelayEnabled",
	[2] = "sharedMarkers",
	[3] = "sharedMarkerAudio",
	[4] = "randomModePerStrike",
	[5] = "noRoomForError",
	[6] = "markerColorRandomizer",
	[7] = "randomLaunchDelayMin",
	[8] = "randomLaunchDelayMax",
	[9] = "strikeScatterChance",
	[10] = "strikeScatterRadius",
	[11] = "cooldownVariance",
	[12] = "bunkerDelayShiftChance",
	[13] = "bunkerEarlyShiftMax",
	[14] = "bunkerLateShiftMax",
	[15] = "clusterDispersionMultiplier",
	[16] = "clusterFuseVariance",
	[17] = "multiLaunchChance",
}

local PREMADE_FUN_PRESETS = {
	{
		key = "spicy",
		label = "Spicy",
		summary = "Balanced chaos",
		tooltip = "Moderate unpredictability with stable pacing. Ready preset applies both Core and Extra Fun values.",
		fun = {
			randomLaunchDelayEnabled = 45, randomLaunchDelayMin = 1.50, randomLaunchDelayMax = 5.00,
			sharedMarkers = 1, sharedMarkerAudio = 1, randomModePerStrike = 30, noRoomForError = 15,
			markerColorRandomizer = 1,
			strikeScatterChance = 18, strikeScatterRadius = 12.0, cooldownVariance = 14,
			bunkerDelayShiftChance = 24, bunkerEarlyShiftMax = 0.12, bunkerLateShiftMax = 0.20,
			clusterDispersionMultiplier = 1.18, clusterFuseVariance = 18,
			multiLaunchChance = 12,
		},
		core = {
			cooldowns = {90, 45, 180},
			sirenDistance = 35.0,
			bunkerDelay = 0.07,
			penaltyCooldown = 22,
			explosionShakeEnabled = 1,
			modeEnabled = {1, 1, 1}
		}
	},
	{
		key = "full_chaos",
		label = "Full Chaos",
		summary = "Maximum mayhem",
		tooltip = "Very high randomness, huge spread, and frequent chained strikes. Ready preset applies both Core and Extra Fun values.",
		fun = {
			randomLaunchDelayEnabled = 100, randomLaunchDelayMin = 0.00, randomLaunchDelayMax = 10.00,
			sharedMarkers = 1, sharedMarkerAudio = 1, randomModePerStrike = 90, noRoomForError = 80,
			markerColorRandomizer = 1,
			strikeScatterChance = 70, strikeScatterRadius = 46.0, cooldownVariance = 68,
			bunkerDelayShiftChance = 85, bunkerEarlyShiftMax = 0.80, bunkerLateShiftMax = 1.25,
			clusterDispersionMultiplier = 2.10, clusterFuseVariance = 68,
			multiLaunchChance = 45,
		},
		core = {
			cooldowns = {84, 42, 168},
			sirenDistance = 40.0,
			bunkerDelay = 0.08,
			penaltyCooldown = 20,
			explosionShakeEnabled = 1,
			modeEnabled = {1, 1, 1}
		}
	},
	{
		key = "tactical",
		label = "Tactical",
		summary = "Disciplined control",
		tooltip = "Low-randomness setup aimed at coordinated play and longer decision windows. Ready preset applies both Core and Extra Fun values.",
		fun = {
			randomLaunchDelayEnabled = 0, randomLaunchDelayMin = 4.00, randomLaunchDelayMax = 4.00,
			sharedMarkers = 1, sharedMarkerAudio = 1, randomModePerStrike = 0, noRoomForError = 0,
			markerColorRandomizer = 0,
			strikeScatterChance = 0, strikeScatterRadius = 8.0, cooldownVariance = 6,
			bunkerDelayShiftChance = 12, bunkerEarlyShiftMax = 0.05, bunkerLateShiftMax = 0.08,
			clusterDispersionMultiplier = 0.95, clusterFuseVariance = 10,
			multiLaunchChance = 2,
		},
		core = {
			cooldowns = {108, 54, 216},
			sirenDistance = 30.0,
			bunkerDelay = 0.07,
			penaltyCooldown = 28,
			explosionShakeEnabled = 1,
			modeEnabled = {1, 1, 1}
		}
	},
	{
		key = "ghost_party",
		label = "Ghost Party",
		summary = "Hidden markers",
		tooltip = "Only owners get marker intel, while strike behavior stays unpredictable. Ready preset applies both Core and Extra Fun values.",
		fun = {
			randomLaunchDelayEnabled = 60, randomLaunchDelayMin = 2.00, randomLaunchDelayMax = 6.00,
			sharedMarkers = 0, sharedMarkerAudio = 0, randomModePerStrike = 45, noRoomForError = 35,
			markerColorRandomizer = 1,
			strikeScatterChance = 20, strikeScatterRadius = 16.0, cooldownVariance = 16,
			bunkerDelayShiftChance = 28, bunkerEarlyShiftMax = 0.14, bunkerLateShiftMax = 0.24,
			clusterDispersionMultiplier = 1.30, clusterFuseVariance = 24,
			multiLaunchChance = 10,
		},
		core = {
			cooldowns = {96, 48, 192},
			sirenDistance = 30.0,
			bunkerDelay = 0.07,
			penaltyCooldown = 24,
			explosionShakeEnabled = 1,
			modeEnabled = {1, 1, 1}
		}
	},
	{
		key = "quick_draw",
		label = "Quick Draw",
		summary = "Fast but fair",
		tooltip = "Shortest pacing preset without full spam behavior. Ready preset applies both Core and Extra Fun values.",
		fun = {
			randomLaunchDelayEnabled = 70, randomLaunchDelayMin = 0.00, randomLaunchDelayMax = 2.00,
			sharedMarkers = 1, sharedMarkerAudio = 1, randomModePerStrike = 35, noRoomForError = 0,
			markerColorRandomizer = 1,
			strikeScatterChance = 0, strikeScatterRadius = 10.0, cooldownVariance = 22,
			bunkerDelayShiftChance = 20, bunkerEarlyShiftMax = 0.20, bunkerLateShiftMax = 0.20,
			clusterDispersionMultiplier = 1.20, clusterFuseVariance = 18,
			multiLaunchChance = 16,
		},
		core = {
			cooldowns = {72, 36, 144},
			sirenDistance = 40.0,
			bunkerDelay = 0.06,
			penaltyCooldown = 18,
			explosionShakeEnabled = 1,
			modeEnabled = {1, 1, 1}
		}
	},
	{
		key = "precision_strike",
		label = "Precision Strike",
		summary = "Competition-safe",
		tooltip = "Clean and predictable behavior with strict pacing and minimal randomness. Ready preset applies both Core and Extra Fun values.",
		fun = {
			randomLaunchDelayEnabled = 0, randomLaunchDelayMin = 4.00, randomLaunchDelayMax = 4.00,
			sharedMarkers = 1, sharedMarkerAudio = 1, randomModePerStrike = 0, noRoomForError = 0,
			markerColorRandomizer = 0,
			strikeScatterChance = 0, strikeScatterRadius = 5.0, cooldownVariance = 4,
			bunkerDelayShiftChance = 8, bunkerEarlyShiftMax = 0.04, bunkerLateShiftMax = 0.06,
			clusterDispersionMultiplier = 0.90, clusterFuseVariance = 8,
			multiLaunchChance = 0,
		},
		core = {
			cooldowns = {114, 57, 228},
			sirenDistance = 30.0,
			bunkerDelay = 0.07,
			penaltyCooldown = 30,
			explosionShakeEnabled = 1,
			modeEnabled = {1, 1, 1}
		}
	},
	{
		key = "storm_rain",
		label = "Storm Rain",
		summary = "Cluster chaos bias",
		tooltip = "Cluster-focused pressure with high spread/fuse randomness and chained follow-ups. Ready preset applies both Core and Extra Fun values.",
		fun = {
			randomLaunchDelayEnabled = 55, randomLaunchDelayMin = 1.50, randomLaunchDelayMax = 4.50,
			sharedMarkers = 1, sharedMarkerAudio = 1, randomModePerStrike = 10, noRoomForError = 50,
			markerColorRandomizer = 1,
			strikeScatterChance = 24, strikeScatterRadius = 22.0, cooldownVariance = 20,
			bunkerDelayShiftChance = 20, bunkerEarlyShiftMax = 0.10, bunkerLateShiftMax = 0.20,
			clusterDispersionMultiplier = 1.85, clusterFuseVariance = 45,
			multiLaunchChance = 18,
		},
		core = {
			cooldowns = {96, 48, 180},
			sirenDistance = 35.0,
			bunkerDelay = 0.08,
			penaltyCooldown = 24,
			explosionShakeEnabled = 1,
			modeEnabled = {1, 1, 1}
		}
	},
	{
		key = "hardline_comp",
		label = "Hardline",
		summary = "No-spam competitive",
		tooltip = "Strict competitive pacing with high commitment and anti-spam cooldowns. Ready preset applies both Core and Extra Fun values.",
		fun = {
			randomLaunchDelayEnabled = 35, randomLaunchDelayMin = 1.00, randomLaunchDelayMax = 6.00,
			sharedMarkers = 1, sharedMarkerAudio = 1, randomModePerStrike = 0, noRoomForError = 75,
			markerColorRandomizer = 0,
			strikeScatterChance = 10, strikeScatterRadius = 9.0, cooldownVariance = 10,
			bunkerDelayShiftChance = 10, bunkerEarlyShiftMax = 0.05, bunkerLateShiftMax = 0.10,
			clusterDispersionMultiplier = 1.00, clusterFuseVariance = 10,
			multiLaunchChance = 6,
		},
		core = {
			cooldowns = {120, 60, 240},
			sirenDistance = 30.0,
			bunkerDelay = 0.07,
			penaltyCooldown = 30,
			explosionShakeEnabled = 1,
			modeEnabled = {1, 1, 1}
		}
	},
}

local PREMADE_FUN_PRESET_INDEX = {}
for i = 1, #PREMADE_FUN_PRESETS do
	local preset = PREMADE_FUN_PRESETS[i]
	if preset and preset.key then
		PREMADE_FUN_PRESET_INDEX[preset.key] = preset
	end
end

-- Prefer a named muzzle location if the tool prefab defines it; otherwise derive a muzzle point from the tool body.
function getToolMuzzle()
	local loc = GetToolLocationWorldTransform("muzzle")
	if loc then
		local pos = loc.pos
		local dir = TransformToParentVec(loc, Vec(0,0,-1))
		return pos, VecNormalize(dir)
	end
	local tb = GetToolBody()
	if tb and tb ~= 0 then
		local bT = GetBodyTransform(tb)
		-- forward along local -Z; offset slightly forward from body origin
		local muzzlePos = TransformToParentPoint(bT, Vec(0, 0, -0.45))
		return muzzlePos, nil
	end
	return nil
end

function getFirstPersonAim()
	-- If the tool is active, prefer the tool muzzle position together with camera forward
	if GetString("game.player.tool") == "bunkerbustermissile" then
		local mp, md = getToolMuzzle()
		if mp then
			local camT = GetPlayerCameraTransform()
			local camDir = TransformToParentVec(camT, Vec(0,0,-1))
			return mp, VecNormalize(camDir)
		end
	end

	local camT = GetPlayerCameraTransform()
	local playerT = GetPlayerTransform()
	local camToPlayerDist = VecLength(VecSub(camT.pos, playerT.pos))
	-- approximate head offset for first-person view
	local headPos = TransformToParentPoint(playerT, Vec(0,1.6,0))
	local fpDir = TransformToParentVec(playerT, Vec(0,0,-1))
	local fpDirNorm = VecNormalize(fpDir)
	if camToPlayerDist > 1.5 then
		return headPos, fpDirNorm
	else
		local camDir = TransformToParentVec(camT, Vec(0,0,-1))
		return camT.pos, VecNormalize(camDir)
	end
end

local function blastClamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

local function round2(v)
	return math.floor(v * 100 + 0.5) / 100
end

local function shallowCopyTable(src)
	local out = {}
	if type(src) ~= "table" then
		return out
	end
	for k, v in pairs(src) do
		out[k] = v
	end
	return out
end

local function getDefaultFunSettings()
	local values = {}
	for i = 1, #FUN_SETTINGS_SCHEMA do
		local def = FUN_SETTINGS_SCHEMA[i]
		values[def.key] = def.default
	end
	return values
end

local function normalizeFunValue(def, raw)
	if not def then
		return raw
	end
	if def.type == "bool" then
		if raw == true or raw == 1 or raw == "1" then
			return 1
		end
		return 0
	end

	local n = tonumber(raw)
	if n == nil then
		n = def.default
	end
	n = blastClamp(n, def.min or -999999, def.max or 999999)
	if def.type == "int" then
		return math.floor(n + 0.5)
	end

	local precision = def.precision
	if precision == nil then
		return n
	end
	local mul = 10 ^ precision
	return math.floor(n * mul + 0.5) / mul
end

local function normalizeFunSettings(rawValues)
	local values = getDefaultFunSettings()
	for i = 1, #FUN_SETTINGS_SCHEMA do
		local def = FUN_SETTINGS_SCHEMA[i]
		local raw = rawValues and rawValues[def.key]
		if raw ~= nil then
			values[def.key] = normalizeFunValue(def, raw)
		end
	end

	-- keep delay bounds coherent
	if values.randomLaunchDelayMin > values.randomLaunchDelayMax then
		local tmp = values.randomLaunchDelayMin
		values.randomLaunchDelayMin = values.randomLaunchDelayMax
		values.randomLaunchDelayMax = tmp
	end
	return values
end

local function migrateLegacyFunSettings(values)
	values = shallowCopyTable(values)
	local legacyChanceKeys = {
		"randomLaunchDelayEnabled",
		"randomModePerStrike",
		"noRoomForError",
	}
	for i = 1, #legacyChanceKeys do
		local key = legacyChanceKeys[i]
		local value = tonumber(values[key])
		if value ~= nil then
			if value <= 0 then
				values[key] = 0
			else
				values[key] = 100
			end
		end
	end
	return normalizeFunSettings(values)
end

local function encodeFunSettings(values)
	local normalized = normalizeFunSettings(values)
	local parts = {}
	for i = 1, #FUN_SETTINGS_SCHEMA do
		local def = FUN_SETTINGS_SCHEMA[i]
		local v = normalized[def.key]
		if def.type == "bool" or def.type == "int" then
			parts[#parts + 1] = tostring(math.floor(tonumber(v) or 0))
		else
			local precision = def.precision or 3
			parts[#parts + 1] = string.format("%." .. tostring(precision) .. "f", tonumber(v) or tonumber(def.default) or 0)
		end
	end
	return table.concat(parts, ",")
end

local function decodeFunSettings(serialized)
	if type(serialized) ~= "string" or serialized == "" then
		return getDefaultFunSettings()
	end
	local tokens = {}
	for token in string.gmatch(serialized, "[^,]+") do
		tokens[#tokens + 1] = token
	end

	local function decodeByKeyOrder(keyOrder)
		local values = getDefaultFunSettings()
		for idx = 1, #tokens do
			local key = keyOrder[idx]
			if not key then
				break
			end
			local def = FUN_SETTINGS_META.index[key]
			if def then
				values[key] = normalizeFunValue(def, tokens[idx])
			end
		end
		return normalizeFunSettings(values)
	end

	local tokenCount = #tokens
	if tokenCount == #FUN_SETTINGS_META.keys then
		return decodeByKeyOrder(FUN_SETTINGS_META.keys)
	end
	return decodeByKeyOrder(FUN_SETTINGS_META.keys)
end

local function decodeLegacyFunSettings(serialized)
	if type(serialized) ~= "string" or serialized == "" then
		return getDefaultFunSettings()
	end
	local tokens = {}
	for token in string.gmatch(serialized, "[^,]+") do
		tokens[#tokens + 1] = token
	end

	local function decodeByLegacyMap(map)
		local values = getDefaultFunSettings()
		for idx = 1, #tokens do
			local key = map[idx]
			if key then
				local def = FUN_SETTINGS_META.index[key]
				if def then
					values[key] = normalizeFunValue(def, tokens[idx])
				end
			end
		end
		return migrateLegacyFunSettings(values)
	end

	local tokenCount = #tokens
	if tokenCount == LEGACY_FUN_SETTINGS_V6_COUNT then
		return decodeByLegacyMap(LEGACY_FUN_SETTINGS_V6_MAP)
	end
	if tokenCount == LEGACY_FUN_SETTINGS_V5_COUNT then
		return decodeByLegacyMap(LEGACY_FUN_SETTINGS_V5_MAP)
	end
	if tokenCount == LEGACY_FUN_SETTINGS_V4_COUNT then
		return decodeByLegacyMap(LEGACY_FUN_SETTINGS_V4_MAP)
	end
	if tokenCount == LEGACY_FUN_SETTINGS_V3_COUNT then
		return decodeByLegacyMap(LEGACY_FUN_SETTINGS_V3_MAP)
	end
	if tokenCount == LEGACY_FUN_SETTINGS_V2_COUNT then
		return decodeByLegacyMap(LEGACY_FUN_SETTINGS_V2_MAP)
	end
	if tokenCount == LEGACY_FUN_SETTINGS_V1_COUNT then
		return decodeByLegacyMap(LEGACY_FUN_SETTINGS_V1_MAP)
	end

	return migrateLegacyFunSettings(getDefaultFunSettings())
end

local function normalizeCorePreset(raw)
	local core = {
		cooldowns = {},
		sirenDistance = DEFAULT_SIREN_DISTANCE,
		bunkerDelay = DEFAULT_BUNKER_DELAY,
		penaltyCooldown = DEFAULT_PENALTY_COOLDOWN,
		explosionShakeEnabled = DEFAULT_EXPLOSION_SHAKE_ENABLED,
		modeEnabled = {},
		propEnabled = {}
	}

	for i = 1, 3 do
		local cd = tonumber(raw and raw.cooldowns and raw.cooldowns[i]) or 10
		core.cooldowns[i] = round2(blastClamp(cd, 0, 3600))
	end
	core.sirenDistance = round2(blastClamp(tonumber(raw and raw.sirenDistance) or DEFAULT_SIREN_DISTANCE, MIN_SIREN_DISTANCE, MAX_SIREN_DISTANCE))
	core.bunkerDelay = round2(blastClamp(tonumber(raw and raw.bunkerDelay) or DEFAULT_BUNKER_DELAY, MIN_BUNKER_DELAY, MAX_BUNKER_DELAY))
	core.penaltyCooldown = blastClamp(math.floor((tonumber(raw and raw.penaltyCooldown) or DEFAULT_PENALTY_COOLDOWN) + 0.5), MIN_PENALTY_COOLDOWN, MAX_PENALTY_COOLDOWN)
	core.explosionShakeEnabled = ((tonumber(raw and raw.explosionShakeEnabled) or DEFAULT_EXPLOSION_SHAKE_ENABLED) ~= 0) and 1 or 0
	for i = 1, 3 do
		local enabled = raw and raw.modeEnabled and raw.modeEnabled[i]
		core.modeEnabled[i] = normalizeEnabledFlag(enabled, 1)
	end
	for i = 1, #PROP_SETTINGS do
		local enabled = raw and raw.propEnabled and (raw.propEnabled[i] or raw.propEnabled[PROP_SETTINGS[i].key])
		core.propEnabled[i] = normalizeEnabledFlag(enabled, DEFAULT_PROP_ENABLED)
	end
	return core
end

local function encodeCorePreset(core)
	local normalized = normalizeCorePreset(core)
	local bits = 0
	for i = 1, 3 do
		if normalized.modeEnabled[i] ~= 0 then
			bits = bits + (2 ^ (i - 1))
		end
	end
	local propBits = 0
	for i = 1, #PROP_SETTINGS do
		if normalized.propEnabled[i] ~= 0 then
			propBits = propBits + (2 ^ (i - 1))
		end
	end
	return string.format(
		"%.2f,%.2f,%.2f;%.2f;%.2f;%d;%d;%d;%d",
		normalized.cooldowns[1], normalized.cooldowns[2], normalized.cooldowns[3],
		normalized.sirenDistance, normalized.bunkerDelay,
		normalized.penaltyCooldown, bits, normalized.explosionShakeEnabled, propBits
	)
end

local function decodeCorePreset(serialized)
	if type(serialized) ~= "string" or serialized == "" then
		return nil
	end
	local parts = {}
	for token in string.gmatch(serialized, "[^;]+") do
		parts[#parts + 1] = token
	end
	local cds = {}
	local idx = 1
	for token in string.gmatch(parts[1] or "", "[^,]+") do
		if idx > 3 then break end
		cds[idx] = tonumber(token)
		idx = idx + 1
	end
	local bits = tonumber(parts[5]) or 0
	local explosionShakeEnabled = tonumber(parts[6])
	if explosionShakeEnabled == nil then
		explosionShakeEnabled = DEFAULT_EXPLOSION_SHAKE_ENABLED
	end
	local propBits = tonumber(parts[7])
	if propBits == nil then
		propBits = (2 ^ #PROP_SETTINGS) - 1
	end
	return normalizeCorePreset({
		cooldowns = {cds[1], cds[2], cds[3]},
		sirenDistance = tonumber(parts[2]),
		bunkerDelay = tonumber(parts[3]),
		penaltyCooldown = tonumber(parts[4]),
		explosionShakeEnabled = explosionShakeEnabled,
		modeEnabled = {
			((math.floor(bits / (2 ^ 0)) % 2) ~= 0) and 1 or 0,
			((math.floor(bits / (2 ^ 1)) % 2) ~= 0) and 1 or 0,
			((math.floor(bits / (2 ^ 2)) % 2) ~= 0) and 1 or 0
		},
		propEnabled = {
			((math.floor(propBits / (2 ^ 0)) % 2) ~= 0) and 1 or 0,
			((math.floor(propBits / (2 ^ 1)) % 2) ~= 0) and 1 or 0
		}
	})
end

local function normalizeFunPresetSlot(raw)
	if type(raw) ~= "table" then
		return nil
	end
	local hasStructured = (type(raw.fun) == "table") or (type(raw.core) == "table")
	if hasStructured then
		local out = {
			fun = normalizeFunSettings(raw.fun or getDefaultFunSettings())
		}
		if type(raw.core) == "table" then
			out.core = normalizeCorePreset(raw.core)
		end
		return out
	end
	-- Backward compatibility: old slot format was just a raw fun-settings table.
	return {
		fun = normalizeFunSettings(raw)
	}
end

local function encodeFunPresets(slots)
	local encoded = {}
	for slot = 1, FUN_PRESET_SLOT_COUNT do
		local preset = normalizeFunPresetSlot(slots and slots[slot] or nil)
		if preset then
			local token = encodeFunSettings(preset.fun)
			if type(preset.core) == "table" then
				token = token .. "~" .. encodeCorePreset(preset.core)
			end
			encoded[#encoded + 1] = token
		else
			encoded[#encoded + 1] = "-"
		end
	end
	return table.concat(encoded, "|")
end

local function decodeFunPresets(serialized, funDecoder)
	local slots = {}
	if type(serialized) ~= "string" or serialized == "" then
		return slots
	end
	funDecoder = funDecoder or decodeFunSettings
	local slot = 1
	for token in string.gmatch(serialized, "[^|]+") do
		if slot > FUN_PRESET_SLOT_COUNT then
			break
		end
		if token ~= "-" then
			local split = string.find(token, "~", 1, true)
			if split then
				local funBlob = string.sub(token, 1, split - 1)
				local coreBlob = string.sub(token, split + 1)
				slots[slot] = {
					fun = funDecoder(funBlob),
					core = decodeCorePreset(coreBlob)
				}
			else
				slots[slot] = {
					fun = funDecoder(token)
				}
			end
		end
		slot = slot + 1
	end
	return slots
end

local function decodeLegacyFunPresets(serialized)
	return decodeFunPresets(serialized, decodeLegacyFunSettings)
end

local function sanitizeFunPresetName(raw)
	if type(raw) ~= "string" then
		return nil
	end
	local cleaned = string.gsub(raw, "[\r\n\t]", " ")
	cleaned = string.gsub(cleaned, "[^%w%s%-%_%.]", "")
	cleaned = string.gsub(cleaned, "%s+", " ")
	cleaned = string.gsub(cleaned, "^%s*(.-)%s*$", "%1")
	if cleaned == "" then
		return nil
	end
	if string.len(cleaned) > FUN_PRESET_NAME_MAX_LEN then
		cleaned = string.sub(cleaned, 1, FUN_PRESET_NAME_MAX_LEN)
		cleaned = string.gsub(cleaned, "^%s*(.-)%s*$", "%1")
	end
	if cleaned == "" then
		return nil
	end
	return cleaned
end

local function escapeFunPresetNameToken(name)
	local token = tostring(name or "")
	token = string.gsub(token, "%%", "%%25")
	token = string.gsub(token, "|", "%%7C")
	return token
end

local function unescapeFunPresetNameToken(token)
	local value = tostring(token or "")
	value = string.gsub(value, "%%7[Cc]", "|")
	value = string.gsub(value, "%%25", "%%")
	return value
end

local function encodeFunPresetNames(names)
	local encoded = {}
	for slot = 1, FUN_PRESET_SLOT_COUNT do
		local name = sanitizeFunPresetName(names and names[slot] or nil)
		if name then
			encoded[#encoded + 1] = escapeFunPresetNameToken(name)
		else
			encoded[#encoded + 1] = "-"
		end
	end
	return table.concat(encoded, "|")
end

local function decodeFunPresetNames(serialized)
	local names = {}
	if type(serialized) ~= "string" or serialized == "" then
		return names
	end
	local slot = 1
	for token in string.gmatch(serialized, "[^|]+") do
		if slot > FUN_PRESET_SLOT_COUNT then
			break
		end
		if token ~= "-" then
			local decoded = sanitizeFunPresetName(unescapeFunPresetNameToken(token))
			if decoded then
				names[slot] = decoded
			end
		end
		slot = slot + 1
	end
	return names
end

local function getFunFlag(settings, key, defaultValue)
	local fallback = defaultValue and 1 or 0
	local value = settings and settings[key]
	if value == nil then
		value = fallback
	end
	return tonumber(value) ~= 0
end

local function getFunNumber(settings, key, fallback)
	local value = settings and settings[key]
	if value == nil then
		value = fallback
	end
	return tonumber(value) or tonumber(fallback) or 0
end

local function getFunPercentClamped(settings, key, fallback)
	return blastClamp(getFunNumber(settings, key, fallback or 0), 0, 100)
end

local function normalizePlayerId(playerId)
	local normalized = tonumber(playerId)
	if normalized ~= nil then
		return normalized
	end
	return playerId
end

local function getLocalPlayerId()
	return normalizePlayerId(GetLocalPlayer())
end

local function getModeHudName(modeIndex)
	if client and client.modes and client.modes[modeIndex] then
		return client.modes[modeIndex]
	end
	local defaults = {"Bunker Buster Mode", "Direct Attack Mode", "Cluster Mode"}
	return defaults[modeIndex] or ("Mode " .. tostring(modeIndex or 1))
end

local function isFunSettingNonDefault(settings, key)
	local def = FUN_SETTINGS_META.index[key]
	if not def then
		return false
	end
	local normalized = normalizeFunSettings(settings)
	local current = normalizeFunValue(def, normalized[key])
	local defaultValue = normalizeFunValue(def, def.default)
	if def.type == "float" then
		return math.abs((tonumber(current) or 0) - (tonumber(defaultValue) or 0)) > 0.0001
	end
	return (tonumber(current) or 0) ~= (tonumber(defaultValue) or 0)
end

local function countActiveFunRules(settings)
	local count = 0
	if not getFunFlag(settings, "sharedMarkers", true) then
		count = count + 1
	end
	if not getFunFlag(settings, "sharedMarkerAudio", true) then
		count = count + 1
	end
	local launchDelayChance = getFunPercentClamped(settings, "randomLaunchDelayEnabled", 0)
	local launchDelayMin = blastClamp(getFunNumber(settings, "randomLaunchDelayMin", 0.0), 0.0, 10.0)
	local launchDelayMax = blastClamp(getFunNumber(settings, "randomLaunchDelayMax", 10.0), 0.0, 10.0)
	if launchDelayMax < launchDelayMin then
		local tmp = launchDelayMin
		launchDelayMin = launchDelayMax
		launchDelayMax = tmp
	end
	if launchDelayChance > 0 and (math.abs(launchDelayMin - 4.0) > 0.0001 or math.abs(launchDelayMax - 4.0) > 0.0001) then
		count = count + 1
	end
	if getFunPercentClamped(settings, "randomModePerStrike", 0) > 0 then
		count = count + 1
	end
	if getFunPercentClamped(settings, "noRoomForError", 0) > 0 then
		count = count + 1
	end
	if getFunFlag(settings, "markerColorRandomizer", false) then
		count = count + 1
	end
	local scatterChance = getFunPercentClamped(settings, "strikeScatterChance", 0)
	local scatterRadius = blastClamp(getFunNumber(settings, "strikeScatterRadius", 0), 0, 120)
	if scatterChance > 0 and scatterRadius > 0 then
		count = count + 1
	end
	if getFunPercentClamped(settings, "cooldownVariance", 0) > 0 then
		count = count + 1
	end
	if getFunPercentClamped(settings, "multiLaunchChance", 0) > 0 then
		count = count + 1
	end
	local bunkerShiftChance = getFunPercentClamped(settings, "bunkerDelayShiftChance", 0)
	local earlyMax = blastClamp(getFunNumber(settings, "bunkerEarlyShiftMax", 0), 0, MAX_BUNKER_DELAY)
	local lateMax = blastClamp(getFunNumber(settings, "bunkerLateShiftMax", 0), 0, MAX_BUNKER_DELAY)
	if bunkerShiftChance > 0 and (earlyMax > 0 or lateMax > 0) then
		count = count + 1
	end
	local clusterDispersion = blastClamp(getFunNumber(settings, "clusterDispersionMultiplier", 1.0), 0.5, 2.5)
	if math.abs(clusterDispersion - 1.0) > 0.01 then
		count = count + 1
	end
	if getFunPercentClamped(settings, "clusterFuseVariance", 0) > 0 then
		count = count + 1
	end
	return count
end

local function hasForecastRelevantRules(settings)
	if not getFunFlag(settings, "sharedMarkers", true) then
		return true
	end
	if not getFunFlag(settings, "sharedMarkerAudio", true) then
		return true
	end
	local launchDelayChance = getFunPercentClamped(settings, "randomLaunchDelayEnabled", 0)
	local launchDelayMin = blastClamp(getFunNumber(settings, "randomLaunchDelayMin", 0.0), 0.0, 10.0)
	local launchDelayMax = blastClamp(getFunNumber(settings, "randomLaunchDelayMax", 10.0), 0.0, 10.0)
	if launchDelayMax < launchDelayMin then
		local tmp = launchDelayMin
		launchDelayMin = launchDelayMax
		launchDelayMax = tmp
	end
	if launchDelayChance > 0 and (math.abs(launchDelayMin - 4.0) > 0.0001 or math.abs(launchDelayMax - 4.0) > 0.0001) then
		return true
	end
	if getFunPercentClamped(settings, "randomModePerStrike", 0) > 0 then
		return true
	end
	if getFunPercentClamped(settings, "noRoomForError", 0) > 0 then
		return true
	end
	if getFunPercentClamped(settings, "strikeScatterChance", 0) > 0 and blastClamp(getFunNumber(settings, "strikeScatterRadius", 0), 0, 120) > 0 then
		return true
	end
	if getFunPercentClamped(settings, "cooldownVariance", 0) > 0 then
		return true
	end
	if getFunPercentClamped(settings, "multiLaunchChance", 0) > 0 then
		return true
	end
	local bunkerShiftChance = getFunPercentClamped(settings, "bunkerDelayShiftChance", 0)
	local earlyMax = blastClamp(getFunNumber(settings, "bunkerEarlyShiftMax", 0), 0, MAX_BUNKER_DELAY)
	local lateMax = blastClamp(getFunNumber(settings, "bunkerLateShiftMax", 0), 0, MAX_BUNKER_DELAY)
	if bunkerShiftChance > 0 and (earlyMax > 0 or lateMax > 0) then
		return true
	end
	local clusterDispersion = blastClamp(getFunNumber(settings, "clusterDispersionMultiplier", 1.0), 0.5, 2.5)
	if math.abs(clusterDispersion - 1.0) > 0.01 then
		return true
	end
	if getFunPercentClamped(settings, "clusterFuseVariance", 0) > 0 then
		return true
	end
	return false
end

local function getFunSettingsDigest(settings)
	local normalized = normalizeFunSettings(settings)
	local tokens = {}
	for i = 1, #FUN_SETTINGS_META.keys do
		local key = FUN_SETTINGS_META.keys[i]
		local def = FUN_SETTINGS_META.index[key]
		if def then
			local value = normalizeFunValue(def, normalized[key])
			tokens[#tokens + 1] = key .. "=" .. tostring(value)
		end
	end
	return table.concat(tokens, ";")
end

local function buildActiveRuleChips(settings)
	local chips = {}
	local function funLabel(key)
		local def = FUN_SETTINGS_META.index[key]
		return def and getFunSettingLabel(def) or tostring(key or "")
	end
	local disabledText = tr("state_disabled", "Disabled")
	if not getFunFlag(settings, "sharedMarkers", true) then
		chips[#chips + 1] = string.format("%s: %s", funLabel("sharedMarkers"), disabledText)
	end
	if not getFunFlag(settings, "sharedMarkerAudio", true) then
		chips[#chips + 1] = string.format("%s: %s", funLabel("sharedMarkerAudio"), disabledText)
	end
	local launchDelayChance = getFunPercentClamped(settings, "randomLaunchDelayEnabled", 0)
	if launchDelayChance > 0 then
		local minDelay = blastClamp(getFunNumber(settings, "randomLaunchDelayMin", 0.0), 0.0, 10.0)
		local maxDelay = blastClamp(getFunNumber(settings, "randomLaunchDelayMax", 10.0), 0.0, 10.0)
		if maxDelay < minDelay then
			local tmp = minDelay
			minDelay = maxDelay
			maxDelay = tmp
		end
		if math.abs(minDelay - 4.0) > 0.0001 or math.abs(maxDelay - 4.0) > 0.0001 then
			chips[#chips + 1] = string.format(
				"%s: %d%% / %s-%s",
				funLabel("randomLaunchDelayEnabled"),
				math.floor(launchDelayChance + 0.5),
				formatLocalizedShortSeconds(string.format("%.1f", minDelay)),
				formatLocalizedShortSeconds(string.format("%.1f", maxDelay))
			)
		end
	end
	local randomModeChance = getFunPercentClamped(settings, "randomModePerStrike", 0)
	if randomModeChance > 0 then
		chips[#chips + 1] = string.format("%s: %d%%", funLabel("randomModePerStrike"), math.floor(randomModeChance + 0.5))
	end
	local noRoomChance = getFunPercentClamped(settings, "noRoomForError", 0)
	if noRoomChance > 0 then
		chips[#chips + 1] = string.format("%s: %d%%", funLabel("noRoomForError"), math.floor(noRoomChance + 0.5))
	end
	if getFunFlag(settings, "markerColorRandomizer", false) then
		chips[#chips + 1] = funLabel("markerColorRandomizer")
	end

	local scatterChance = getFunPercentClamped(settings, "strikeScatterChance", 0)
	local scatterRadius = blastClamp(getFunNumber(settings, "strikeScatterRadius", 0), 0, 120)
	if scatterChance > 0 and scatterRadius > 0 then
		chips[#chips + 1] = string.format(
			"%s: %d%% / %s",
			funLabel("strikeScatterChance"),
			math.floor(scatterChance + 0.5),
			formatLocalizedShortMeters(string.format("%.0f", scatterRadius))
		)
	end

	local cooldownVariance = blastClamp(getFunNumber(settings, "cooldownVariance", 0), 0, 100)
	if cooldownVariance > 0 then
		chips[#chips + 1] = string.format("%s: %d%% (0%%-200%%)", funLabel("cooldownVariance"), math.floor(cooldownVariance + 0.5))
	end

	local multiLaunchChance = blastClamp(getFunNumber(settings, "multiLaunchChance", 0), 0, 100)
	if multiLaunchChance > 0 then
		chips[#chips + 1] = string.format("%s: %d%%", funLabel("multiLaunchChance"), math.floor(multiLaunchChance + 0.5))
	end

	local bunkerShiftChance = getFunPercentClamped(settings, "bunkerDelayShiftChance", 0)
	local earlyMax = blastClamp(getFunNumber(settings, "bunkerEarlyShiftMax", 0), 0, MAX_BUNKER_DELAY)
	local lateMax = blastClamp(getFunNumber(settings, "bunkerLateShiftMax", 0), 0, MAX_BUNKER_DELAY)
	if bunkerShiftChance > 0 and (earlyMax > 0 or lateMax > 0) then
		chips[#chips + 1] = string.format("%s: %d%%", funLabel("bunkerDelayShiftChance"), math.floor(bunkerShiftChance + 0.5))
	end

	local clusterDispersion = blastClamp(getFunNumber(settings, "clusterDispersionMultiplier", 1.0), 0.5, 2.5)
	if math.abs(clusterDispersion - 1.0) > 0.01 then
		chips[#chips + 1] = string.format("%s: x%s", funLabel("clusterDispersionMultiplier"), string.format("%.2f", clusterDispersion))
	end

	local clusterFuseVariance = blastClamp(getFunNumber(settings, "clusterFuseVariance", 0), 0, 100)
	if clusterFuseVariance > 0 then
		chips[#chips + 1] = string.format("%s: %d%%", funLabel("clusterFuseVariance"), math.floor(clusterFuseVariance + 0.5))
	end
	return chips
end

local function buildStrikeForecastLines(settings, selectedMode)
	local lines = {}
	local modeName = getModeHudName(selectedMode)
	local randomModeChance = getFunPercentClamped(settings, "randomModePerStrike", 0)
	if randomModeChance > 0 then
		lines[#lines + 1] = tr("forecast_mode_random_enabled", "Mode: {mode} with {chance}% randomizer", {
			mode = modeName,
			chance = math.floor(randomModeChance + 0.5)
		})
	else
		lines[#lines + 1] = tr("forecast_mode_selected", "Mode: {mode}", {mode = modeName})
	end

	local launchDelayChance = getFunPercentClamped(settings, "randomLaunchDelayEnabled", 0)
	local minDelay = blastClamp(getFunNumber(settings, "randomLaunchDelayMin", 0.0), 0.0, 10.0)
	local maxDelay = blastClamp(getFunNumber(settings, "randomLaunchDelayMax", 10.0), 0.0, 10.0)
	if maxDelay < minDelay then
		local tmp = minDelay
		minDelay = maxDelay
		maxDelay = tmp
	end
	if launchDelayChance > 0 and (math.abs(minDelay - 4.0) > 0.0001 or math.abs(maxDelay - 4.0) > 0.0001) then
		lines[#lines + 1] = tr("forecast_launch_delay_range", "Launch delay: {chance}% chance, {minSeconds}-{maxSeconds}", {
			chance = math.floor(launchDelayChance + 0.5),
			min = string.format("%.2f", minDelay),
			max = string.format("%.2f", maxDelay),
			minSeconds = formatLocalizedShortSeconds(string.format("%.2f", minDelay)),
			maxSeconds = formatLocalizedShortSeconds(string.format("%.2f", maxDelay))
		})
	else
		lines[#lines + 1] = tr("forecast_launch_delay_fixed", "Launch delay: fixed 4.00s", {
			delaySeconds = formatLocalizedShortSeconds("4.00")
		})
	end

	if not getFunFlag(settings, "sharedMarkers", true) then
		lines[#lines + 1] = tr("forecast_shared_markers_owner_only", "Shared markers: owner only")
	end

	if not getFunFlag(settings, "sharedMarkerAudio", true) then
		lines[#lines + 1] = tr("forecast_shared_marker_audio_owner_only", "Shared marker audio: owner only")
	end

	local scatterChance = getFunPercentClamped(settings, "strikeScatterChance", 0)
	local scatterRadius = blastClamp(getFunNumber(settings, "strikeScatterRadius", 0), 0, 120)
	if scatterChance > 0 and scatterRadius > 0 then
		lines[#lines + 1] = tr("forecast_scatter", "Scatter: {chance}% up to {radius}m", {
			chance = math.floor(scatterChance + 0.5),
			radius = string.format("%.1f", scatterRadius),
			radiusMeters = formatLocalizedShortMeters(string.format("%.1f", scatterRadius))
		})
	end

	local variance = blastClamp(getFunNumber(settings, "cooldownVariance", 0), 0, 100)
	if variance > 0 then
		lines[#lines + 1] = tr("forecast_cooldown_swing", "Cooldown swing: {chance}% chance (0%-200% total)", {chance = math.floor(variance + 0.5)})
	end

	local multiChance = blastClamp(getFunNumber(settings, "multiLaunchChance", 0), 0, 100)
	if multiChance > 0 then
		local c1 = blastClamp(multiChance, 0, 100)
		local c2 = blastClamp(c1 / 3.0, 0, 100)
		local c3 = blastClamp(c2 / 3.0, 0, 100)
		local c4 = blastClamp(c3 / 3.0, 0, 100)
		lines[#lines + 1] = tr("forecast_extra_strikes", "Extra strikes: {a}% / {b}% / {c}% / {d}%", {
			a = string.format("%.0f", c1),
			b = string.format("%.0f", c2),
			c = string.format("%.0f", c3),
			d = string.format("%.0f", c4)
		})
	end

	if tonumber(selectedMode) == 1 then
		local bunkerShiftChance = getFunPercentClamped(settings, "bunkerDelayShiftChance", 0)
		local earlyMax = blastClamp(getFunNumber(settings, "bunkerEarlyShiftMax", 0), 0, MAX_BUNKER_DELAY)
		local lateMax = blastClamp(getFunNumber(settings, "bunkerLateShiftMax", 0), 0, MAX_BUNKER_DELAY)
		if bunkerShiftChance > 0 and (earlyMax > 0 or lateMax > 0) then
			lines[#lines + 1] = tr("forecast_bunker_shift", "Bunker shift: {chance}% chance (-{early}s / +{late}s)", {
				chance = math.floor(bunkerShiftChance + 0.5),
				early = string.format("%.2f", earlyMax),
				late = string.format("%.2f", lateMax),
				earlySeconds = formatLocalizedShortSeconds(string.format("%.2f", earlyMax)),
				lateSeconds = formatLocalizedShortSeconds(string.format("%.2f", lateMax))
			})
		end
	elseif tonumber(selectedMode) == 3 then
		local clusterDispersion = blastClamp(getFunNumber(settings, "clusterDispersionMultiplier", 1.0), 0.5, 2.5)
		local fuseVar = blastClamp(getFunNumber(settings, "clusterFuseVariance", 0), 0, 100)
		if math.abs(clusterDispersion - 1.0) > 0.01 or fuseVar > 0 then
			lines[#lines + 1] = tr("forecast_cluster", "Cluster: dispersion x{disp}, fuse +/- {fuse}%", {
				disp = string.format("%.2f", clusterDispersion),
				fuse = math.floor(fuseVar + 0.5)
			})
		end
	end

	local noRoomChance = getFunPercentClamped(settings, "noRoomForError", 0)
	if noRoomChance > 0 then
		lines[#lines + 1] = tr("forecast_abort_locked", "Abort after confirm: {chance}% lock chance", {
			chance = math.floor(noRoomChance + 0.5)
		})
	end

	return lines
end

local function formatFunValue(def, value)
	local v = normalizeFunValue(def, value)
	if def.type == "bool" then
		return (tonumber(v) ~= 0) and "On" or "Off"
	end
	if def.type == "int" then
		return formatLocalizedSettingsValue(string.format("%d", tonumber(v) or 0), def.unit or "")
	end
	local precision = def.precision or 2
	if def.unit == "%" then
		return string.format("%." .. tostring(precision) .. "f%%", tonumber(v) or 0)
	end
	if def.unit == "x" then
		return string.format("x%." .. tostring(precision) .. "f", tonumber(v) or 0)
	end
	return formatLocalizedSettingsValue(string.format("%." .. tostring(precision) .. "f", tonumber(v) or 0), def.unit or "")
end

local function ensureFunStateContainer(target)
	target.funSettings = normalizeFunSettings(target.funSettings)
	target.funPresets = target.funPresets or {}
	target.funPresetNames = target.funPresetNames or {}
	for slot = 1, FUN_PRESET_SLOT_COUNT do
		target.funPresets[slot] = normalizeFunPresetSlot(target.funPresets[slot])
		target.funPresetNames[slot] = sanitizeFunPresetName(target.funPresetNames[slot])
	end
end

local function blastNoise(seed, x)
	local n = math.sin((x + seed * 13.17) * 12.9898 + seed * 78.233) * 43758.5453
	return n - math.floor(n)
end

local function getBlastViewerPos()
	local now = GetTime()
	local cache = client and client._blastViewerPosCache or nil
	if cache and cache.at == now then
		return cache.pos
	end

	local pos = nil
	local okCam, camT = pcall(function() return GetCameraTransform() end)
	if okCam and camT and camT.pos then
		pos = camT.pos
	else
		local playerT = GetPlayerTransform()
		if playerT and playerT.pos then
			pos = playerT.pos
		end
	end

	if client then
		client._blastViewerPosCache = {at = now, pos = pos}
	end
	return pos
end

local function getBlastViewerAttenuation(blastPos, viewerPos)
	if not blastPos or not viewerPos then
		return 1.0
	end
	local distToViewer = VecLength(VecSub(viewerPos, blastPos))
	if distToViewer <= 110 then
		return 1.0
	end
	if distToViewer >= 760 then
		return 0.70
	end
	local t = (distToViewer - 110) / 650
	local inv = 1 - t
	return 0.70 + 0.30 * (inv * inv)
end

local function getBlastViewerOcclusion(blastPos, viewerPos)
	if not blastPos or not viewerPos then
		return 1.0
	end
	local toBlast = VecSub(blastPos, viewerPos)
	local distToBlast = VecLength(toBlast)
	if distToBlast <= 1.0 then
		return 1.0
	end
	local dir = VecScale(toBlast, 1 / distToBlast)
	local hit = QueryRaycast(viewerPos, dir, math.max(0.1, distToBlast - 0.6), 0, true)
	return hit and 0.82 or 1.0
end

local function smoothstep01(t)
	t = blastClamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

local function getMarkerSirenEngineDistance(radius)
	radius = blastClamp(tonumber(radius) or 0, MIN_SIREN_DISTANCE, MAX_SIREN_DISTANCE)
	if radius <= 0 then
		return 0
	end
	return blastClamp(radius * MARKER_SIREN_ENGINE_DISTANCE_SCALE + MARKER_SIREN_ENGINE_DISTANCE_BIAS, MARKER_SIREN_ENGINE_DISTANCE_MIN, MARKER_SIREN_ENGINE_DISTANCE_MAX)
end

local function getMarkerSirenPeakVolume(radius)
	radius = blastClamp(tonumber(radius) or 0, MIN_SIREN_DISTANCE, MAX_SIREN_DISTANCE)
	if radius <= 0 then
		return 0
	end
	local t = 0
	if MAX_SIREN_DISTANCE > DEFAULT_SIREN_DISTANCE then
		t = (radius - DEFAULT_SIREN_DISTANCE) / (MAX_SIREN_DISTANCE - DEFAULT_SIREN_DISTANCE)
	end
	-- Larger configured radius implies a louder source (more realistic projection for long-range sirens).
	return 0.58 + 0.42 * smoothstep01(t)
end

local function getMarkerSirenDistanceFactor(distance, radius)
	if radius <= 0 or distance >= radius then
		return 0
	end
	-- Keep near-field strong, then fade naturally to zero at the configured radius.
	local inner = math.min(radius - 0.05, math.max(2.5, radius * 0.38))
	if distance <= inner then
		return 1.0
	end
	local t = (distance - inner) / math.max(0.001, radius - inner)
	local falloff = 1.0 - smoothstep01(t)
	return math.sqrt(math.max(0, falloff))
end

local function getMarkerSirenFrameState()
	local now = GetTime()
	local cache = client and client._markerSirenFrameState or nil
	if cache and cache.at == now then
		return cache
	end

	local radius = blastClamp(tonumber(client and client.sirenDistance) or DEFAULT_SIREN_DISTANCE, MIN_SIREN_DISTANCE, MAX_SIREN_DISTANCE)
	local state = {
		at = now,
		radius = radius,
		listenerPos = nil,
		peakVolume = 0,
	}
	if radius > 0 then
		state.listenerPos = getBlastViewerPos()
		if state.listenerPos then
			state.peakVolume = getMarkerSirenPeakVolume(radius)
		end
	end
	if client then
		client._markerSirenFrameState = state
	end
	return state
end

local function getMarkerSirenSpatialVolume(pos, fadeMul, frameState)
	if not pos then
		return 0
	end
	frameState = frameState or getMarkerSirenFrameState()
	local radius = frameState.radius or 0
	local listenerPos = frameState.listenerPos
	if radius <= 0 or not listenerPos then
		return 0
	end
	local distance = VecLength(VecSub(listenerPos, pos))
	local volume = (frameState.peakVolume or 0) * getMarkerSirenDistanceFactor(distance, radius) * (fadeMul or 1.0)
	return blastClamp(volume, 0, 1.0)
end

local function getRandomFloat01()
	return GetRandomFloat(0, 1)
end

local function serverGetFunSetting(key, fallback)
	local settings = server and server.funSettings or nil
	local value = settings and settings[key]
	if value == nil then
		return fallback
	end
	return value
end

local function serverRollPercentChance(percent)
	percent = blastClamp(tonumber(percent) or 0, 0, 100)
	if percent <= 0 then
		return false, percent
	end
	return GetRandomFloat(0, 100) <= percent, percent
end

local function serverComputeLaunchDelaySeconds()
	local chancePct = blastClamp(tonumber(serverGetFunSetting("randomLaunchDelayEnabled", 0)) or 0, 0, 100)
	local applied = false
	local minDelay = tonumber(serverGetFunSetting("randomLaunchDelayMin", 0.0)) or 0.0
	local maxDelay = tonumber(serverGetFunSetting("randomLaunchDelayMax", 10.0)) or 10.0
	minDelay = blastClamp(minDelay, 0.0, 10.0)
	maxDelay = blastClamp(maxDelay, 0.0, 10.0)
	if maxDelay < minDelay then
		local tmp = maxDelay
		maxDelay = minDelay
		minDelay = tmp
	end
	if chancePct <= 0 or (math.abs(minDelay - 4.0) < 0.0001 and math.abs(maxDelay - 4.0) < 0.0001) then
		return 4.0, false, chancePct
	end
	applied = (GetRandomFloat(0, 100) <= chancePct)
	if not applied then
		return 4.0, false, chancePct
	end
	if math.abs(maxDelay - minDelay) < 0.0001 then
		return minDelay, true, chancePct
	end
	return minDelay + (maxDelay - minDelay) * getRandomFloat01(), true, chancePct
end

local function serverPickRandomEnabledMode()
	local enabled = {}
	for i = 1, 3 do
		if not shared.modeEnabled or shared.modeEnabled[i] ~= false then
			enabled[#enabled + 1] = i
		end
	end
	if #enabled == 0 then
		return 1
	end
	if #enabled == 1 then
		return enabled[1]
	end

	local avoidRepeatChance = 0.70
	local last = tonumber(server.lastRandomMode) or 0
	if last >= 1 and last <= 3 and getRandomFloat01() < avoidRepeatChance then
		local filtered = {}
		for i = 1, #enabled do
			if enabled[i] ~= last then
				filtered[#filtered + 1] = enabled[i]
			end
		end
		if #filtered > 0 then
			enabled = filtered
		end
	end

	local idx = math.floor(getRandomFloat01() * #enabled) + 1
	if idx < 1 then idx = 1 end
	if idx > #enabled then idx = #enabled end
	local pick = enabled[idx] or enabled[1]
	server.lastRandomMode = pick
	return pick
end

local function serverApplyScatterToTarget(targetPos)
	local chancePct = blastClamp(tonumber(serverGetFunSetting("strikeScatterChance", 0)) or 0, 0, 100)
	local radius = blastClamp(tonumber(serverGetFunSetting("strikeScatterRadius", 0)) or 0, 0, 120)
	if chancePct <= 0 or radius <= 0 then
		return targetPos, false, 0
	end
	if GetRandomFloat(0, 100) > chancePct then
		return targetPos, false, 0
	end
	local angle = GetRandomFloat(0, math.pi * 2)
	local dist = math.sqrt(getRandomFloat01()) * radius
	local offset = Vec(math.cos(angle) * dist, 0, math.sin(angle) * dist)
	return VecAdd(targetPos, offset), true, dist
end

local function serverApplyCooldownVariance(baseCooldown)
	local varianceTriggerChance = blastClamp(tonumber(serverGetFunSetting("cooldownVariance", 0)) or 0, 0, 100)
	baseCooldown = math.max(0, tonumber(baseCooldown) or 0)
	if varianceTriggerChance <= 0 then
		return baseCooldown, false, 1.0
	end
	if GetRandomFloat(0, 100) > varianceTriggerChance then
		return baseCooldown, false, 1.0
	end
	-- Wild swing: -100% .. +100% of base cooldown (0s .. 2x base cooldown).
	local swing = GetRandomFloat(-1.0, 1.0)
	local mult = 1.0 + swing
	local variedCooldown = baseCooldown * mult
	return round2(math.max(0, variedCooldown)), true, mult
end

local function serverGetFunPercent(key)
	return blastClamp(tonumber(serverGetFunSetting(key, 0)) or 0, 0, 100)
end

local function serverRandomVarianceMultiplier(percent)
	percent = blastClamp(tonumber(percent) or 0, 0, 100)
	if percent <= 0 then
		return 1.0
	end
	local span = percent / 100.0
	return 1.0 + GetRandomFloat(-span, span)
end

local function serverRandomBetweenOneAnd(target)
	target = tonumber(target) or 1.0
	if target > 1.0 then
		return 1.0 + (target - 1.0) * getRandomFloat01()
	end
	if target < 1.0 then
		return target + (1.0 - target) * getRandomFloat01()
	end
	return 1.0
end

local function serverComputeExtraLaunches()
	local chance = serverGetFunPercent("multiLaunchChance")
	if chance <= 0 then
		return 0
	end
	local extras = 0
	local c1 = blastClamp(chance, 0, 100)
	local c2 = blastClamp(c1 / 3.0, 0, 100)
	local c3 = blastClamp(c2 / 3.0, 0, 100)
	local c4 = blastClamp(c3 / 3.0, 0, 100)
	if GetRandomFloat(0, 100) <= c1 then extras = extras + 1 end
	if GetRandomFloat(0, 100) <= c2 then extras = extras + 1 end
	if GetRandomFloat(0, 100) <= c3 then extras = extras + 1 end
	if GetRandomFloat(0, 100) <= c4 then extras = extras + 1 end
	return extras
end

local function serverBuildStrikeConfig(strikeMode)
	local shakeEnabled = server.explosionShakeEnabled
	if shakeEnabled == nil then
		local rawShake = GetFloat("bunkerbuster.explosionShakeEnabled")
		local rawShakePersisted = (GetFloat("bunkerbuster.explosionShakeEnabled.persisted") == 1) or (GetFloat("savegame.mod.bunkerbuster.explosionShakeEnabled.persisted") == 1)
		if not rawShakePersisted or rawShake == nil then rawShake = DEFAULT_EXPLOSION_SHAKE_ENABLED end
		shakeEnabled = (tonumber(rawShake) or DEFAULT_EXPLOSION_SHAKE_ENABLED) ~= 0
		server.explosionShakeEnabled = shakeEnabled
	end
	local cfg = {
		yieldMul = 1.0,
		clusterDispersionMul = serverRandomBetweenOneAnd(blastClamp(tonumber(serverGetFunSetting("clusterDispersionMultiplier", 1.0)) or 1.0, 0.5, 2.5)),
		clusterFuseMul = serverRandomVarianceMultiplier(serverGetFunPercent("clusterFuseVariance")),
		screenShakeMul = shakeEnabled and 1.0 or 0.0,
		bunkerDelayBase = nil,
		bunkerDelayEffective = nil,
		bunkerDelayShift = 0
	}

	cfg.yieldMul = 1.0
	cfg.clusterFuseMul = blastClamp(cfg.clusterFuseMul, 0.35, 2.0)
	if tonumber(strikeMode) == 1 then
		local activeBunkerDelay = server.bunkerDelay
		if activeBunkerDelay == nil or activeBunkerDelay == 0 then activeBunkerDelay = GetFloat("bunkerbuster.bunkerDelay") end
		if activeBunkerDelay == nil or activeBunkerDelay == 0 then activeBunkerDelay = DEFAULT_BUNKER_DELAY end
		activeBunkerDelay = round2(blastClamp(tonumber(activeBunkerDelay) or DEFAULT_BUNKER_DELAY, MIN_BUNKER_DELAY, MAX_BUNKER_DELAY))
		local baseDelay = activeBunkerDelay
		local delayShiftChance = blastClamp(tonumber(serverGetFunSetting("bunkerDelayShiftChance", 0)) or 0, 0, 100)
		if delayShiftChance > 0 and GetRandomFloat(0, 100) <= delayShiftChance then
			local earlyMax = blastClamp(tonumber(serverGetFunSetting("bunkerEarlyShiftMax", 0)) or 0, 0, MAX_BUNKER_DELAY)
			local lateMax = blastClamp(tonumber(serverGetFunSetting("bunkerLateShiftMax", 0)) or 0, 0, MAX_BUNKER_DELAY)
			local useEarly = (earlyMax > 0) and ((lateMax <= 0) or GetRandomFloat(0, 1) < 0.5)
			if useEarly then
				activeBunkerDelay = activeBunkerDelay - GetRandomFloat(0, earlyMax)
			elseif lateMax > 0 then
				activeBunkerDelay = activeBunkerDelay + GetRandomFloat(0, lateMax)
			end
			activeBunkerDelay = round2(blastClamp(activeBunkerDelay, MIN_BUNKER_DELAY, MAX_BUNKER_DELAY))
		end
		cfg.bunkerDelayBase = baseDelay
		cfg.bunkerDelayEffective = activeBunkerDelay
		cfg.bunkerDelayShift = round2(activeBunkerDelay - baseDelay)
	end
	return cfg
end

local function serverParamF(v)
	return string.format("%.3f", tonumber(v) or 0)
end

local function serverChooseMarkerColor()
	if tonumber(serverGetFunSetting("markerColorRandomizer", 0)) == 0 then
		return nil
	end
	local palette = {
		{0.20, 1.00, 0.20}, -- green
		{1.00, 0.20, 0.20}, -- red
		{1.00, 0.50, 0.00}, -- orange
		{0.35, 0.82, 1.00}, -- cyan
		{1.00, 0.88, 0.32}, -- yellow
		{0.92, 0.42, 1.00}, -- magenta
	}
	local idx = math.floor(GetRandomFloat(0, #palette)) + 1
	if idx < 1 then idx = 1 end
	if idx > #palette then idx = #palette end
	local c = palette[idx]
	return c[1], c[2], c[3]
end

local function serverBuildQueuedMarkerPayload(owner, viewerId, req)
	if not req or not req.pos then
		return nil
	end
	local shareMarkerVisual = getFunFlag(server.funSettings, "sharedMarkers", true)
	local shareMarkerAudio = getFunFlag(server.funSettings, "sharedMarkerAudio", true)
	local isOwner = tonumber(owner) == tonumber(viewerId)
	return {
		owner = owner,
		pos = req.pos,
		showMarker = (isOwner or shareMarkerVisual) and 1 or 0,
		playAudio = (isOwner or shareMarkerAudio) and 1 or 0,
		markerR = req.markerR,
		markerG = req.markerG,
		markerB = req.markerB
	}
end

local function serverMakeQueuedMarkerPayload(owner, req, showMarker, playAudio)
	if not req or not req.pos then
		return nil
	end
	return {
		owner = owner,
		pos = req.pos,
		showMarker = showMarker and 1 or 0,
		playAudio = playAudio and 1 or 0,
		markerR = req.markerR,
		markerG = req.markerG,
		markerB = req.markerB
	}
end

local function serverForEachConnectedPlayer(visitor)
	if type(visitor) ~= "function" then
		return
	end
	if type(GetAllPlayers) == "function" then
		local players = GetAllPlayers() or {}
		for i = 1, #players do
			visitor(players[i])
		end
		return
	end
	if type(Players) == "function" then
		for pid in Players() do
			visitor(pid)
		end
	end
end

local function serverDispatchQueuedMarker(owner, req)
	if not req or not req.pos then
		return
	end
	local shareMarkerVisual = getFunFlag(server.funSettings, "sharedMarkers", true)
	local shareMarkerAudio = getFunFlag(server.funSettings, "sharedMarkerAudio", true)
	if shareMarkerVisual or shareMarkerAudio then
		local sharedPayload = serverMakeQueuedMarkerPayload(owner, req, shareMarkerVisual, shareMarkerAudio)
		if sharedPayload then
			ClientCall(0, "client.showQueuedMarker", sharedPayload)
		end
	end
	if (not shareMarkerVisual) or (not shareMarkerAudio) then
		local ownerPayload = serverMakeQueuedMarkerPayload(owner, req, true, true)
		if ownerPayload then
			serverForEachConnectedPlayer(function(pid)
				if tonumber(pid) == tonumber(owner) then
					ClientCall(pid, "client.showQueuedMarker", ownerPayload)
				end
			end)
		end
	end
end

local function serverSyncPendingMarkersToPlayer(playerId)
	if playerId == nil then
		return
	end
	local pending = server.pending
	if not pending then
		return
	end
	for owner, req in pairs(pending) do
		if tonumber(owner) == tonumber(playerId) then
			ClientCall(playerId, "client.onQueued", req.pos, req.mode)
		end
		local payload = serverBuildQueuedMarkerPayload(owner, playerId, req)
		if payload then
			ClientCall(playerId, "client.showQueuedMarker", payload)
		end
	end
end

local function serverBroadcastPendingMarkers()
	serverForEachConnectedPlayer(serverSyncPendingMarkersToPlayer)
end

local function serverTagStrikeBodyMetadata(handle, playerId, strikeMode, strikePos, cfg)
	if not handle or handle == 0 then
		return
	end
	SetTag(handle, MP_SYNC.strikeTagOwner, tostring(tonumber(playerId) or 0))
	SetTag(handle, MP_SYNC.strikeTagMode, tostring(tonumber(strikeMode) or 0))
	if cfg and cfg.queueId ~= nil then
		SetTag(handle, MP_SYNC.strikeTagQueueId, tostring(tonumber(cfg.queueId) or 0))
	end
	if strikePos then
		SetTag(handle, MP_SYNC.strikeTagTargetX, serverParamF(strikePos[1]))
		SetTag(handle, MP_SYNC.strikeTagTargetY, serverParamF(strikePos[2]))
		SetTag(handle, MP_SYNC.strikeTagTargetZ, serverParamF(strikePos[3]))
	end
	if cfg then
		if cfg.bunkerDelayEffective ~= nil then
			SetTag(handle, MP_SYNC.strikeTagBunkerDelay, serverParamF(cfg.bunkerDelayEffective))
		end
		if cfg.yieldMul ~= nil then
			SetTag(handle, MP_SYNC.strikeTagYieldMul, serverParamF(cfg.yieldMul))
		end
		if cfg.screenShakeMul ~= nil then
			SetTag(handle, MP_SYNC.strikeTagScreenShakeMul, serverParamF(cfg.screenShakeMul))
		end
		if cfg.clusterDispersionMul ~= nil then
			SetTag(handle, MP_SYNC.strikeTagClusterDispersionMul, serverParamF(cfg.clusterDispersionMul))
		end
		if cfg.clusterFuseMul ~= nil then
			SetTag(handle, MP_SYNC.strikeTagClusterFuseMul, serverParamF(cfg.clusterFuseMul))
		end
	end
end

local function serverBuildCorePresetSnapshot()
	local shakeEnabled = server.explosionShakeEnabled
	if shakeEnabled == nil then
		local rawShake = GetFloat("bunkerbuster.explosionShakeEnabled")
		local rawShakePersisted = (GetFloat("bunkerbuster.explosionShakeEnabled.persisted") == 1) or (GetFloat("savegame.mod.bunkerbuster.explosionShakeEnabled.persisted") == 1)
		if not rawShakePersisted or rawShake == nil then rawShake = DEFAULT_EXPLOSION_SHAKE_ENABLED end
		shakeEnabled = (tonumber(rawShake) or DEFAULT_EXPLOSION_SHAKE_ENABLED) ~= 0
	end
	local snapshot = {
		cooldowns = {},
		sirenDistance = GetFloat("bunkerbuster.sirenDistance") or shared.sirenDistance or DEFAULT_SIREN_DISTANCE,
		bunkerDelay = server.bunkerDelay or GetFloat("bunkerbuster.bunkerDelay") or DEFAULT_BUNKER_DELAY,
		penaltyCooldown = server.abortPenaltyCooldown or GetFloat("bunkerbuster.penaltyCooldown") or DEFAULT_PENALTY_COOLDOWN,
		explosionShakeEnabled = shakeEnabled and 1 or 0,
		modeEnabled = {},
		propEnabled = {}
	}
	for i = 1, 3 do
		snapshot.cooldowns[i] = server.cooldownSecondsByMode and server.cooldownSecondsByMode[i]
			or GetFloat("bunkerbuster.cooldown.mode" .. tostring(i))
			or GetFloat("bunkerbuster.cooldown")
			or 10
		local enabled = (shared.modeEnabled and shared.modeEnabled[i])
		if enabled == nil then
			local raw = GetFloat("bunkerbuster.mode" .. tostring(i) .. ".enabled")
			enabled = (raw == nil) or (raw ~= 0)
		end
		snapshot.modeEnabled[i] = enabled and 1 or 0
	end
	for i = 1, #PROP_SETTINGS do
		local enabled = server.propEnabled and server.propEnabled[i]
		if enabled == nil then
			enabled = getPropEnabledStateFromRegistry(i) ~= 0
		end
		snapshot.propEnabled[i] = enabled and 1 or 0
	end
	return normalizeCorePreset(snapshot)
end

local function serverApplyCorePreset(core)
	local normalized = normalizeCorePreset(core)
	server.cooldownSecondsByMode = server.cooldownSecondsByMode or {}
	shared.cooldownsByMode = shared.cooldownsByMode or {}
	shared.modeEnabled = shared.modeEnabled or {}
	server.propEnabled = server.propEnabled or {}

	for i = 1, 3 do
		local cd = normalized.cooldowns[i]
		server.cooldownSecondsByMode[i] = cd
		shared.cooldownsByMode[i] = cd
		SetFloat("bunkerbuster.cooldown.mode" .. tostring(i), cd, true)
		SetFloat("bunkerbuster.cooldown.mode" .. tostring(i) .. ".persisted", 1, true)
		ClientCall(0, "client.onCooldownUpdated", i, cd)
	end
	server.cooldownSeconds = normalized.cooldowns[1]
	SetFloat("bunkerbuster.cooldown", normalized.cooldowns[1], true)

	shared.sirenDistance = normalized.sirenDistance
	SetFloat("bunkerbuster.sirenDistance", normalized.sirenDistance, true)
	SetFloat("bunkerbuster.sirenDistance.persisted", 1, true)
	ClientCall(0, "client.onSirenDistanceUpdated", normalized.sirenDistance)

	server.bunkerDelay = normalized.bunkerDelay
	SetFloat("bunkerbuster.bunkerDelay", normalized.bunkerDelay, true)
	SetFloat("bunkerbuster.bunkerDelay.persisted", 1, true)
	SetFloat("savegame.mod.bunkerbuster.bunkerDelay.persisted", 1, true)
	ClientCall(0, "client.onBunkerDelayUpdated", normalized.bunkerDelay)

	server.abortPenaltyCooldown = normalized.penaltyCooldown
	SetFloat("bunkerbuster.penaltyCooldown", normalized.penaltyCooldown, true)
	SetFloat("bunkerbuster.penaltyCooldown.persisted", 1, true)
	SetFloat("savegame.mod.bunkerbuster.penaltyCooldown.persisted", 1, true)
	ClientCall(0, "client.onPenaltyCooldownUpdated", normalized.penaltyCooldown)

	server.explosionShakeEnabled = (normalized.explosionShakeEnabled ~= 0)
	SetFloat("bunkerbuster.explosionShakeEnabled", normalized.explosionShakeEnabled, true)
	SetFloat("bunkerbuster.explosionShakeEnabled.persisted", 1, true)
	SetFloat("savegame.mod.bunkerbuster.explosionShakeEnabled.persisted", 1, true)
	ClientCall(0, "client.onExplosionShakeEnabledUpdated", normalized.explosionShakeEnabled)

	for i = 1, 3 do
		local enabled = normalized.modeEnabled[i]
		shared.modeEnabled[i] = (enabled ~= 0)
		SetFloat("bunkerbuster.mode" .. tostring(i) .. ".enabled", enabled, true)
		SetFloat("bunkerbuster.mode" .. tostring(i) .. ".enabled.persisted", 1, true)
		SetFloat("savegame.mod.bunkerbuster.mode" .. tostring(i) .. ".enabled.persisted", 1, true)
		ClientCall(0, "client.onModeEnabledUpdated", i, enabled)
	end
	for i = 1, #PROP_SETTINGS do
		local enabled = normalized.propEnabled[i]
		server.propEnabled[i] = (enabled ~= 0)
		persistPropEnabledState(i, enabled)
		ClientCall(0, "client.onPropEnabledUpdated", i, enabled)
	end

	SetFloat("bunkerbuster.initialized", 1, true)
	SetFloat("savegame.mod.bunkerbuster.initialized", 1, true)
end

local function serverBroadcastFunState(targetPlayer)
	ensureFunStateContainer(server)
	if targetPlayer and targetPlayer ~= 0 then
		ClientCall(targetPlayer, "client.onFunSettingsUpdated", shallowCopyTable(server.funSettings))
		ClientCall(targetPlayer, "client.onFunPresetsUpdated", shallowCopyTable(server.funPresets))
		ClientCall(targetPlayer, "client.onFunPresetNamesUpdated", shallowCopyTable(server.funPresetNames))
		return
	end
	ClientCall(0, "client.onFunSettingsUpdated", shallowCopyTable(server.funSettings))
	ClientCall(0, "client.onFunPresetsUpdated", shallowCopyTable(server.funPresets))
	ClientCall(0, "client.onFunPresetNamesUpdated", shallowCopyTable(server.funPresetNames))
end

function server.init()
	RegisterTool("bunkerbustermissile", "Bunker Buster", "MOD/device.xml", 6)
	SetBool("game.tool.bunkerbustermissile.enabled", true)
	server.ready = true
	-- use a fixed, high spawn position to avoid world origin anomalies
	-- previous behavior used a 'launch' location or above the host player; set to a predictable point
	server.launchpos = Vec(500, 500, 500)
	DebugPrint("[BunkerBuster] launchpos = " .. VecStr(server.launchpos))
	-- ensure cooldown table exists before attempting to read atomic settings (readSettingsAtomic indexes it)
	server.cooldownSecondsByMode = server.cooldownSecondsByMode or {}
	server.activeStrikeQueues = {}
	server.nextStrikeQueueId = 0
	-- Try to load atomic settings registry at startup (apply persisted atomic blob if present)
	local startupAtomic_mod = GetString("savegame.mod.bunkerbuster.settings.v1")
	local startupAtomic_legacy = GetString("bunkerbuster.settings.v1")
	DebugPrint("[BunkerBuster] server.init atomic registry read at startup savegame.mod = " .. tostring(startupAtomic_mod) .. ", legacy = " .. tostring(startupAtomic_legacy))
	if (startupAtomic_mod and startupAtomic_mod ~= "") or (startupAtomic_legacy and startupAtomic_legacy ~= "") then
		local ok = server.readSettingsAtomic() or false
		DebugPrint("[BunkerBuster] server.init readSettingsAtomic returned " .. tostring(ok))
	end
	server.queued = false
	server.queueStart = 0
	server.pending = nil
	shared.pending = nil
	shared.queued = false
	-- Try several local mod paths so inline prefab param injection works across installs.
	local function loadTemplate(paths)
		local ok, contents = pcall(function()
			for i = 1, #paths do
				local fh = io.open(paths[i], "r")
				if fh then
					local c = fh:read("*a")
					fh:close()
					if c and c ~= "" then
						return c
					end
				end
			end
			return nil
		end)
		return ok and contents or nil
	end
	local function makeTemplatePaths(fileName)
		return {
			fileName,
			"MOD/" .. fileName,
			"mods/Bunker Buster Missile Strike [MULTIPLAYER]/" .. fileName,
		}
	end
	server.warheadTemplate = loadTemplate(makeTemplatePaths("warhead.xml"))
	server.nodelayTemplate = loadTemplate(makeTemplatePaths("nodelaywarhead.xml"))
	server.clusterTemplate = loadTemplate(makeTemplatePaths("cluster.xml"))
	-- host-configurable cooldowns (seconds) and per-player cooldown tracker
	-- support per-mode cooldowns with fallbacks to legacy single value
	server.cooldownSecondsByMode = {}
	local legacyCd = GetFloat("bunkerbuster.cooldown")
	if legacyCd == nil or legacyCd == 0 then legacyCd = 10 end
	server.cooldownSecondsByMode[1] = GetFloat("bunkerbuster.cooldown.mode1") or legacyCd
	server.cooldownSecondsByMode[2] = GetFloat("bunkerbuster.cooldown.mode2") or server.cooldownSecondsByMode[1]
	server.cooldownSecondsByMode[3] = GetFloat("bunkerbuster.cooldown.mode3") or server.cooldownSecondsByMode[1]
	-- legacy fallback value (for compatibility)
	server.cooldownSeconds = server.cooldownSecondsByMode[1]
	server.cooldowns = {} -- maps playerId -> cooldown end-time (GetTime())
	shared.cooldownsByMode = { server.cooldownSecondsByMode[1], server.cooldownSecondsByMode[2], server.cooldownSecondsByMode[3] }
	ensureFunStateContainer(server)
	local funBlob = GetString(FUN_STORAGE_KEYS.settings.modV2)
	local usedLegacyFunBlob = false
	if not funBlob or funBlob == "" then
		funBlob = GetString(FUN_STORAGE_KEYS.settings.legacyV2)
	end
	if not funBlob or funBlob == "" then
		funBlob = GetString(FUN_STORAGE_KEYS.settings.modV1)
		if not funBlob or funBlob == "" then
		funBlob = GetString(FUN_STORAGE_KEYS.settings.legacyV1)
		end
		usedLegacyFunBlob = (funBlob ~= nil and funBlob ~= "")
	end
	if funBlob and funBlob ~= "" then
		server.funSettings = usedLegacyFunBlob and decodeLegacyFunSettings(funBlob) or decodeFunSettings(funBlob)
	end
	local presetBlob = GetString(FUN_STORAGE_KEYS.presets.modV2)
	local usedLegacyPresetBlob = false
	if not presetBlob or presetBlob == "" then
		presetBlob = GetString(FUN_STORAGE_KEYS.presets.legacyV2)
	end
	if not presetBlob or presetBlob == "" then
		presetBlob = GetString(FUN_STORAGE_KEYS.presets.modV1)
		if not presetBlob or presetBlob == "" then
		presetBlob = GetString(FUN_STORAGE_KEYS.presets.legacyV1)
		end
		usedLegacyPresetBlob = (presetBlob ~= nil and presetBlob ~= "")
	end
	if presetBlob and presetBlob ~= "" then
		server.funPresets = usedLegacyPresetBlob and decodeLegacyFunPresets(presetBlob) or decodeFunPresets(presetBlob)
	end
	local presetNameBlob = GetString("savegame.mod.bunkerbuster.funpresetnames.v1")
	if not presetNameBlob or presetNameBlob == "" then
		presetNameBlob = GetString("bunkerbuster.funpresetnames.v1")
	end
	if presetNameBlob and presetNameBlob ~= "" then
		server.funPresetNames = decodeFunPresetNames(presetNameBlob)
	end
	ensureFunStateContainer(server)
	-- load host mode enable flags (persisted as floats 0/1, default = 1 enabled)
	-- ensure persisted keys exist on fresh installs: server is authoritative about defaults
	local initialized = GetFloat("bunkerbuster.initialized")
	DebugPrint("[BunkerBuster] server.init initialized flag = " .. tostring(initialized))
	-- Only perform fresh-default persistence on *first-run* (initialized == nil).
	-- If initialized == 0 we skip auto-defaults to avoid clobbering values when the marker is unreliable.
	if initialized == nil then
		DebugPrint("[BunkerBuster] server.init performing fresh-default persistence for missing mode flags (first-run)")
		local wroteAny = false
		for i=1,3 do
			local k = "bunkerbuster.mode" .. tostring(i) .. ".enabled"
			local pmk = k .. ".persisted"
			local marker = GetFloat(pmk)
			if marker == nil or marker == 0 then
				SetFloat(k, 1, true)
				SetFloat(pmk, 1, true)
				DebugPrint("[BunkerBuster] persisted default " .. k .. " = 1 and marker " .. pmk)
				wroteAny = true
			else
				DebugPrint("[BunkerBuster] found persisted marker for " .. k .. " -> value=" .. tostring(GetFloat(k)))
			end
		end
		if wroteAny then
			SetFloat("bunkerbuster.initialized", 1, true)
			DebugPrint("[BunkerBuster] wrote bunkerbuster.initialized = 1 (first-run defaults)")
		end
	elseif initialized == 0 then
		DebugPrint("[BunkerBuster] server.init found initialized==0; skipping automatic default writes to avoid clobbering persisted values")
	end

	-- Additional safeguard: if there are NO atomic settings (savegame.mod/legacy) and NO per-mode persisted markers,
	-- treat this as a fresh install with no host-applied changes and default all modes to ENABLED.
	local hasAtomic = (startupAtomic_mod and startupAtomic_mod ~= "") or (startupAtomic_legacy and startupAtomic_legacy ~= "")
	if not hasAtomic then
		local anyMarker = false
		for i=1,3 do
			local pmk = "bunkerbuster.mode" .. tostring(i) .. ".enabled.persisted"
			if GetFloat(pmk) == 1 then anyMarker = true; break end
		end
		if not anyMarker then
			DebugPrint("[BunkerBuster] No persisted mode markers or atomic settings found; defaulting all modes to enabled")
			for i=1,3 do
				local k = "bunkerbuster.mode" .. tostring(i) .. ".enabled"
				local pmk = k .. ".persisted"
				SetFloat(k, 1, true)
				SetFloat(pmk, 1, true)
				SetFloat("savegame.mod.bunkerbuster.mode" .. tostring(i) .. ".enabled.persisted", 1, true)
			end
			SetFloat("bunkerbuster.initialized", 1, true)
			SetFloat("savegame.mod.bunkerbuster.initialized", 1, true)
		end
	end
	shared.modeEnabled = {}
	for i=1,3 do
		local v = GetFloat("bunkerbuster.mode" .. tostring(i) .. ".enabled")
		if v == nil then v = 1 end
		shared.modeEnabled[i] = (v ~= 0)
		-- broadcast initial state to connected clients
		ClientCall(0, "client.onModeEnabledUpdated", i, v)
	end
	DebugPrint("[BunkerBuster] server.init mode flags loaded: " .. tostring(shared.modeEnabled[1]) .. ", " .. tostring(shared.modeEnabled[2]) .. ", " .. tostring(shared.modeEnabled[3]))
	server.propEnabled = server.propEnabled or {}
	for i = 1, #PROP_SETTINGS do
		local def = PROP_SETTINGS[i]
		local persisted = (GetFloat(def.persistedKey) == 1) or (GetFloat(def.savePersistedKey) == 1)
		local rawValue = GetFloat(def.registryKey)
		if not persisted then
			rawValue = DEFAULT_PROP_ENABLED
			persistPropEnabledState(i, rawValue)
		elseif rawValue == nil then
			rawValue = DEFAULT_PROP_ENABLED
		end
		local enabled = normalizeEnabledFlag(rawValue, DEFAULT_PROP_ENABLED)
		server.propEnabled[i] = (enabled ~= 0)
		SetFloat(def.registryKey, enabled, true)
		ClientCall(0, "client.onPropEnabledUpdated", i, enabled)
	end
		-- broadcast persisted cooldowns so clients pick up saved values when joining/starting a level
		for i=1,3 do
			ClientCall(0, "client.onCooldownUpdated", i, server.cooldownSecondsByMode[i])
		end
		-- broadcast persisted siren distance to clients so the client audio state matches saved value
		local persistedSiren = GetFloat("bunkerbuster.sirenDistance")
		if persistedSiren == nil or persistedSiren == 0 then persistedSiren = DEFAULT_SIREN_DISTANCE end
		ClientCall(0, "client.onSirenDistanceUpdated", persistedSiren)
		-- load host-configurable bunker delay for Bunker Buster mode
		local bunkerDelayPersisted = (GetFloat("bunkerbuster.bunkerDelay.persisted") == 1) or (GetFloat("savegame.mod.bunkerbuster.bunkerDelay.persisted") == 1)
		local persistedBunkerDelay = GetFloat("bunkerbuster.bunkerDelay")
		if not bunkerDelayPersisted then
			persistedBunkerDelay = DEFAULT_BUNKER_DELAY
			SetFloat("bunkerbuster.bunkerDelay.persisted", 1, true)
			SetFloat("savegame.mod.bunkerbuster.bunkerDelay.persisted", 1, true)
		elseif persistedBunkerDelay == nil or persistedBunkerDelay == 0 then
			persistedBunkerDelay = DEFAULT_BUNKER_DELAY
		end
		server.bunkerDelay = round2(blastClamp(tonumber(persistedBunkerDelay) or DEFAULT_BUNKER_DELAY, MIN_BUNKER_DELAY, MAX_BUNKER_DELAY))
		SetFloat("bunkerbuster.bunkerDelay", server.bunkerDelay, true)
		ClientCall(0, "client.onBunkerDelayUpdated", server.bunkerDelay)
		-- load host-configurable cancel penalty cooldown (seconds)
		local penaltyCooldownPersisted = (GetFloat("bunkerbuster.penaltyCooldown.persisted") == 1) or (GetFloat("savegame.mod.bunkerbuster.penaltyCooldown.persisted") == 1)
		local persistedPenaltyCooldown = GetFloat("bunkerbuster.penaltyCooldown")
		if not penaltyCooldownPersisted then
			persistedPenaltyCooldown = DEFAULT_PENALTY_COOLDOWN
			SetFloat("bunkerbuster.penaltyCooldown.persisted", 1, true)
			SetFloat("savegame.mod.bunkerbuster.penaltyCooldown.persisted", 1, true)
		elseif persistedPenaltyCooldown == nil then
			persistedPenaltyCooldown = DEFAULT_PENALTY_COOLDOWN
		end
		server.abortPenaltyCooldown = blastClamp(math.floor((tonumber(persistedPenaltyCooldown) or DEFAULT_PENALTY_COOLDOWN) + 0.5), MIN_PENALTY_COOLDOWN, MAX_PENALTY_COOLDOWN)
		SetFloat("bunkerbuster.penaltyCooldown", server.abortPenaltyCooldown, true)
		ClientCall(0, "client.onPenaltyCooldownUpdated", server.abortPenaltyCooldown)
		-- load host-configurable explosion camera shake toggle
		local shakePersisted = (GetFloat("bunkerbuster.explosionShakeEnabled.persisted") == 1) or (GetFloat("savegame.mod.bunkerbuster.explosionShakeEnabled.persisted") == 1)
		local persistedShakeEnabled = GetFloat("bunkerbuster.explosionShakeEnabled")
		if not shakePersisted then
			persistedShakeEnabled = DEFAULT_EXPLOSION_SHAKE_ENABLED
			SetFloat("bunkerbuster.explosionShakeEnabled.persisted", 1, true)
			SetFloat("savegame.mod.bunkerbuster.explosionShakeEnabled.persisted", 1, true)
		elseif persistedShakeEnabled == nil then
			persistedShakeEnabled = DEFAULT_EXPLOSION_SHAKE_ENABLED
		end
		server.explosionShakeEnabled = (tonumber(persistedShakeEnabled) or DEFAULT_EXPLOSION_SHAKE_ENABLED) ~= 0
		SetFloat("bunkerbuster.explosionShakeEnabled", server.explosionShakeEnabled and 1 or 0, true)
		ClientCall(0, "client.onExplosionShakeEnabledUpdated", server.explosionShakeEnabled and 1 or 0)
		-- re-broadcast mode-enabled states once more after startup to cover late clients / race conditions
		for i=1,3 do
			ClientCall(0, "client.onModeEnabledUpdated", i, (shared.modeEnabled and shared.modeEnabled[i]) and 1 or 0)
		end
		serverBroadcastFunState(0)
		-- confirm persisted values read-back
		DebugPrint("[BunkerBuster] post-init persisted readback: initialized=" .. tostring(GetFloat("bunkerbuster.initialized")) .. ", siren=" .. tostring(GetFloat("bunkerbuster.sirenDistance")))
		for i=1,3 do
			DebugPrint("[BunkerBuster] post-init mode" .. tostring(i) .. " readback = " .. tostring(GetFloat("bunkerbuster.mode" .. tostring(i) .. ".enabled")) .. ", marker=" .. tostring(GetFloat("bunkerbuster.mode" .. tostring(i) .. ".enabled.persisted")))
			DebugPrint("[BunkerBuster] post-init cooldown.mode" .. tostring(i) .. " = " .. tostring(GetFloat("bunkerbuster.cooldown.mode" .. tostring(i))) .. ", marker=" .. tostring(GetFloat("bunkerbuster.cooldown.mode" .. tostring(i) .. ".persisted")))
		end
	server.lastCinematicBlastSeq = GetInt(MP_SYNC.blastLightRegistrySeqKey) or 0
	server.lastStrikeEventSeq = GetInt(MP_SYNC.strikeEventRegistrySeqKey) or 0
	end

function server.queueStrike(payload)
	local owner = payload and payload.owner or nil
	local pos = payload and payload.pos or nil
	local mode = payload and tonumber(payload.mode) or 1
	local requestedMode = mode
	ensureFunStateContainer(server)
	if not owner then
		return
	end
	local randomModeChance = serverGetFunPercent("randomModePerStrike")
	if debugmode then
		local dist = pos and VecLength(VecSub(pos, server.launchpos)) or "nil"
		DebugPrint("[BunkerBuster] queueStrike from " .. tostring(owner or payload) .. " dist=" .. tostring(dist) .. " mode=" .. tostring(requestedMode))
		if shared.modeEnabled then
			DebugPrint("[BunkerBuster] shared.modeEnabled current: " .. tostring(shared.modeEnabled[1]) .. "," .. tostring(shared.modeEnabled[2]) .. "," .. tostring(shared.modeEnabled[3]))
		end
	end
	-- deny if mode is disabled by host
	if shared.modeEnabled and shared.modeEnabled[requestedMode] == false and randomModeChance <= 0 then
		if owner then ClientCall(owner, "client.onError", "This mode is disabled by host") end
		return
	end
	-- deny if player is still on server-side cooldown
	if owner and server.cooldowns and server.cooldowns[owner] and GetTime() < server.cooldowns[owner] then
		local remaining = math.ceil(server.cooldowns[owner] - GetTime())
		DebugPrint("[BunkerBuster] queueStrike denied for "..tostring(owner).." (cooldown)")
		if owner then ClientCall(owner, "client.onError", "On cooldown (" .. tostring(remaining) .. "s)") end
		return
	end
	if not pos then
		DebugPrint("[BunkerBuster] queueStrike: missing pos in payload")
		return
	end
	local dist = VecLength(VecSub(pos, server.launchpos))
	if dist > 2000 then
		if owner then ClientCall(owner, "client.onError", "Target too far") end
		return
	end
	local requestedPos = pos
	local launchDelay, launchDelayRandomized, launchDelayChance = serverComputeLaunchDelaySeconds()
	local extraLaunches = serverComputeExtraLaunches()
	local strikeCount = 1 + extraLaunches
	local noRoomChance = serverGetFunPercent("noRoomForError")
	local abortLocked = false
	if noRoomChance > 0 then
		abortLocked = select(1, serverRollPercentChance(noRoomChance))
	end
	server.nextStrikeQueueId = (tonumber(server.nextStrikeQueueId) or 0) + 1
	local queueId = server.nextStrikeQueueId
	local strikes = {}
	local extraDelayAccum = 0
	for i = 1, strikeCount do
		local isExtraStrike = i > 1
		local strikeMode = requestedMode
		local randomModeApplied = false
		if randomModeChance > 0 and select(1, serverRollPercentChance(randomModeChance)) then
			strikeMode = serverPickRandomEnabledMode()
			randomModeApplied = true
		end
		if shared.modeEnabled and shared.modeEnabled[strikeMode] == false then
			strikeMode = serverPickRandomEnabledMode()
			randomModeApplied = true
		end
		local strikePos, scatterApplied, scatterDistance = serverApplyScatterToTarget(requestedPos)
		local cfg = serverBuildStrikeConfig(strikeMode)
		local delayOffset = 0
		if isExtraStrike then
			extraDelayAccum = extraDelayAccum + GetRandomFloat(0.95, 3.00)
			delayOffset = extraDelayAccum
		end
		strikes[#strikes + 1] = {
			mode = strikeMode,
			pos = strikePos,
			config = cfg,
			scatterApplied = scatterApplied and true or false,
			scatterDistance = tonumber(scatterDistance) or 0,
			modeRandomized = randomModeApplied and true or false,
			delayOffset = delayOffset,
			fired = false
		}
	end
	local queuedPrimary = strikes[1] or {}
	local markerPos = queuedPrimary.pos or requestedPos
	local markerR, markerG, markerB = serverChooseMarkerColor()
	server.pending = server.pending or {}
	server.activeStrikeQueues = server.activeStrikeQueues or {}
	server.activeStrikeQueues[queueId] = {
		owner = owner,
		pendingCompletions = 0,
		spawningDone = false,
	}
	server.pending[owner] = {
		time = GetTime(),
		pos = markerPos,
		mode = queuedPrimary.mode or requestedMode,
		requestedMode = requestedMode,
		queueId = queueId,
		launchDelay = launchDelay,
		abortLocked = abortLocked and true or false,
		strikeCount = strikeCount,
		extraLaunches = extraLaunches,
		strikes = strikes,
		markerR = markerR,
		markerG = markerG,
		markerB = markerB
	}
	if owner then ClientCall(owner, "client.onQueued", markerPos, queuedPrimary.mode or requestedMode, abortLocked and 1 or 0) end

	if owner then
		local primaryCfg = queuedPrimary.config or {}
		ClientCall(owner, "client.onStrikeRollPlan", {
			requestedMode = requestedMode,
			primaryMode = tonumber(queuedPrimary.mode) or tonumber(requestedMode) or 1,
			randomModeApplied = (queuedPrimary.modeRandomized and true or false) and 1 or 0,
			randomModeChance = math.floor(randomModeChance + 0.5),
			randomLaunchDelayApplied = launchDelayRandomized and 1 or 0,
			randomLaunchDelayChance = math.floor(launchDelayChance + 0.5),
			noRoomForErrorLocked = abortLocked and 1 or 0,
			noRoomForErrorChance = math.floor(noRoomChance + 0.5),
			launchDelay = round2(tonumber(launchDelay) or 4.0),
			extraLaunches = tonumber(extraLaunches) or 0,
			strikeCount = tonumber(strikeCount) or 1,
			scatterApplied = (queuedPrimary.scatterApplied and true or false) and 1 or 0,
			scatterDistance = round2(tonumber(queuedPrimary.scatterDistance) or 0),
			bunkerDelayBase = tonumber(primaryCfg.bunkerDelayBase) or 0,
			bunkerDelayEffective = tonumber(primaryCfg.bunkerDelayEffective) or 0,
			bunkerDelayShift = round2(tonumber(primaryCfg.bunkerDelayShift) or 0),
			clusterDispersionMul = tonumber(primaryCfg.clusterDispersionMul) or 1.0,
			clusterFuseMul = tonumber(primaryCfg.clusterFuseMul) or 1.0
		})
	end

	serverDispatchQueuedMarker(owner, server.pending[owner])
end

function server.abort(payload)
	local owner = payload and payload.owner or payload
	local req = server.pending and server.pending[owner] or nil
	if owner and req and req.abortLocked then
		ClientCall(owner, "client.onError", "No room for error triggered for this strike")
		return
	end
	if req and req.queueId and server.activeStrikeQueues then
		server.activeStrikeQueues[req.queueId] = nil
	end
	if server.pending then server.pending[owner] = nil end
	-- apply host-configurable abort penalty cooldown (seconds)
	local abortPenaltyCooldown = server.abortPenaltyCooldown or GetFloat("bunkerbuster.penaltyCooldown") or DEFAULT_PENALTY_COOLDOWN
	abortPenaltyCooldown = blastClamp(math.floor((tonumber(abortPenaltyCooldown) or DEFAULT_PENALTY_COOLDOWN) + 0.5), MIN_PENALTY_COOLDOWN, MAX_PENALTY_COOLDOWN)
	server.abortPenaltyCooldown = abortPenaltyCooldown
	server.cooldowns = server.cooldowns or {}
	if owner then
		server.cooldowns[owner] = GetTime() + abortPenaltyCooldown
	end
	-- notify requesting client and clear markers for everyone
	if owner then ClientCall(owner, "client.onAbort") end
	ClientCall(0, "client.clearQueuedMarker", {owner=owner, cooldown=abortPenaltyCooldown, penalty=true})
end

-- Calculate spawn position with target distance ~950-1000m (accounting for height) at height 500m
-- Uses raycasting to detect obstacles and recalculates if path is blocked
function server.calculateSpawnPosition(targetPos)
	local SPAWN_DISTANCE = 880   -- horizontal distance that gives ~950-1000m 3D distance with height 500m
	local SPAWN_HEIGHT = 500     -- strict height
	
	-- Generate random direction on XZ plane (horizontal)
	local randomAngle = GetRandomFloat(0, 2 * math.pi)
	local randomDirX = math.cos(randomAngle)
	local randomDirZ = math.sin(randomAngle)
	
	-- Calculate spawn position: 1000m away from target horizontally
	local spawnX = targetPos[1] + (randomDirX * SPAWN_DISTANCE)
	local spawnY = SPAWN_HEIGHT
	local spawnZ = targetPos[3] + (randomDirZ * SPAWN_DISTANCE)
	local spawnPos = Vec(spawnX, spawnY, spawnZ)
	
	-- Raycast from spawn position to target to check for obstacles
	local dirToTarget = VecNormalize(VecSub(targetPos, spawnPos))
	local distToTarget = VecLength(VecSub(targetPos, spawnPos))
	
	local attempts = 0
	local maxAttempts = 5
	
	-- Try up to 5 times to find a clear path
	while attempts < maxAttempts do
		local hit, dist = QueryRaycast(spawnPos, dirToTarget, distToTarget)
		
		if not hit then
			-- Clear path found
			if debugmode then
				DebugPrint("[BunkerBuster] Clear spawn path found at attempt " .. tostring(attempts + 1) .. " spawn=" .. VecStr(spawnPos) .. " dist=" .. tostring(distToTarget))
			end
			return spawnPos
		end
		
		-- Obstacle detected, try different position on the 1000m circle
		attempts = attempts + 1
		local newAngle = GetRandomFloat(0, 2 * math.pi)
		local newDirX = math.cos(newAngle)
		local newDirZ = math.sin(newAngle)
		
		spawnX = targetPos[1] + (newDirX * SPAWN_DISTANCE)
		spawnZ = targetPos[3] + (newDirZ * SPAWN_DISTANCE)
		spawnPos = Vec(spawnX, spawnY, spawnZ)
		local toTarget = VecSub(targetPos, spawnPos)
		dirToTarget = VecNormalize(toTarget)
		distToTarget = VecLength(toTarget)
		
		DebugPrint("[BunkerBuster] Obstacle at spawn attempt " .. tostring(attempts) .. ", trying new angle spawn=" .. VecStr(spawnPos) .. " dist=" .. tostring(distToTarget))
	end
	
	-- Return best attempt even if path is not completely clear
	if debugmode then
		DebugPrint("[BunkerBuster] Max spawn attempts reached, returning final spawn position=" .. VecStr(spawnPos))
	end
	return spawnPos
end

local function serverConsumeStrikeCompleteEvents()
	local currentSeq = GetInt(MP_SYNC.strikeEventRegistrySeqKey) or 0
	local lastSeq = server.lastStrikeEventSeq or 0
	if currentSeq <= lastSeq then
		return
	end

	for i = lastSeq + 1, currentSeq do
		local key = MP_SYNC.strikeEventRegistryPrefix .. "." .. tostring(i)
		local owner = GetInt(key .. ".owner")
		local eventMode = GetInt(key .. ".mode")
		local queueId = GetInt(key .. ".queueId")
		local queueState = queueId and server.activeStrikeQueues and server.activeStrikeQueues[queueId] or nil
		if queueState then
			queueState.owner = tonumber(queueState.owner) or owner
			queueState.pendingCompletions = math.max(0, (tonumber(queueState.pendingCompletions) or 0) - 1)
			if queueState.spawningDone and queueState.pendingCompletions <= 0 then
				local queueOwner = tonumber(queueState.owner) or owner
				if queueOwner and queueOwner > 0 then
					ClientCall(queueOwner, "client.onStrikeCompleted", eventMode)
				end
				server.activeStrikeQueues[queueId] = nil
			end
		elseif owner and owner > 0 then
			ClientCall(owner, "client.onStrikeCompleted", eventMode)
		end
		ClearKey(key)
	end

	server.lastStrikeEventSeq = currentSeq
end

local function serverConsumeCinematicBlastEvents()
	local currentSeq = GetInt(MP_SYNC.blastLightRegistrySeqKey) or 0
	local lastSeq = server.lastCinematicBlastSeq or 0
	if currentSeq <= lastSeq then
		return
	end

	for i = lastSeq + 1, currentSeq do
		local key = MP_SYNC.blastLightRegistryPrefix .. "." .. tostring(i)
		local x = GetFloat(key .. ".x")
		local y = GetFloat(key .. ".y")
		local z = GetFloat(key .. ".z")
		local scale = GetFloat(key .. ".scale")
		if scale == nil or scale <= 0 then
			scale = 1.0
		end
		if x ~= 0 or y ~= 0 or z ~= 0 then
			ClientCall(0, "client.enqueueCinematicBlast", Vec(x, y, z), scale)
		end
		ClearKey(key)
	end

	server.lastCinematicBlastSeq = currentSeq
end

local function serverSpawnStrike(playerId, strike, now, queueId)
	local strikeMode = tonumber(strike and strike.mode) or 1
	local strikePos = strike and strike.pos or nil
	if not strikePos then
		return false, strikeMode
	end
	local cfg = strike and strike.config or serverBuildStrikeConfig()

	local calculatedSpawnPos = server.calculateSpawnPosition(strikePos)
	local lookdir = QuatLookAt(strikePos, calculatedSpawnPos)
	local rocketT = Transform(calculatedSpawnPos, lookdir)
	local spawned = nil

	if strikeMode == 1 then
		if server.warheadTemplate then
			local activeBunkerDelay = tonumber(cfg and cfg.bunkerDelayEffective)
			if activeBunkerDelay == nil or activeBunkerDelay == 0 then activeBunkerDelay = GetFloat("bunkerbuster.bunkerDelay") end
			if activeBunkerDelay == nil or activeBunkerDelay == 0 then activeBunkerDelay = DEFAULT_BUNKER_DELAY end
			activeBunkerDelay = round2(blastClamp(tonumber(activeBunkerDelay) or DEFAULT_BUNKER_DELAY, MIN_BUNKER_DELAY, MAX_BUNKER_DELAY))

			local xml = server.warheadTemplate
			xml = string.gsub(xml, 'param1="bunkerdelay=[^"]+"', 'param1="bunkerdelay=' .. string.format("%.2f", activeBunkerDelay) .. '"', 1)
			xml = string.gsub(
				xml,
				'param0="delay=true"',
				'param0="delay=true" param2="target=' .. VecStr(strikePos) .. '"' ..
				' param3="yieldmul=' .. serverParamF(cfg.yieldMul) .. '"' ..
				' param4="screenshakemul=' .. serverParamF(cfg.screenShakeMul) .. '"',
				1
			)
			spawned = Spawn(xml, rocketT)
		else
			spawned = Spawn("MOD/warhead.xml", rocketT)
		end
		if not spawned or #spawned == 0 then
			spawned = Spawn("MOD/warhead.xml", rocketT)
		end
	elseif strikeMode == 2 then
		if server.nodelayTemplate then
			local xml = string.gsub(
				server.nodelayTemplate,
				'param0="delay=false"',
				'param0="delay=false" param1="target=' .. VecStr(strikePos) .. '"' ..
				' param2="yieldmul=' .. serverParamF(cfg.yieldMul) .. '"' ..
				' param3="screenshakemul=' .. serverParamF(cfg.screenShakeMul) .. '"',
				1
			)
			spawned = Spawn(xml, rocketT)
		else
			spawned = Spawn("MOD/nodelaywarhead.xml", rocketT)
		end
		if not spawned or #spawned == 0 then
			spawned = Spawn("MOD/nodelaywarhead.xml", rocketT)
		end
	else
		if server.clusterTemplate then
			local xml = string.gsub(
				server.clusterTemplate,
				'param0="speed=[^"]+"',
				'param0="speed=140" param1="target=' .. VecStr(strikePos) .. '"' ..
				' param2="dispersionmul=' .. serverParamF(cfg.clusterDispersionMul) .. '"' ..
				' param3="fusemul=' .. serverParamF(cfg.clusterFuseMul) .. '"' ..
				' param4="yieldmul=' .. serverParamF(cfg.yieldMul) .. '"' ..
				' param5="screenshakemul=' .. serverParamF(cfg.screenShakeMul) .. '"',
				1
			)
			spawned = Spawn(xml, rocketT)
		else
			spawned = Spawn("MOD/cluster.xml", rocketT)
		end
		if not spawned or #spawned == 0 then
			spawned = Spawn("MOD/cluster.xml", rocketT)
		end
	end

	if not spawned or #spawned == 0 then
		if debugmode then
			DebugPrint("[BunkerBuster] Spawn failed for player " .. tostring(playerId) .. ", mode " .. tostring(strikeMode))
		end
		return false, strikeMode
	end

	local dirToTarget = VecNormalize(VecSub(strikePos, calculatedSpawnPos))
	local impulse = VecScale(dirToTarget, 800)
	local vel = VecScale(dirToTarget, 200)
	for i = 1, #spawned do
		local handle = spawned[i]
		local okBody, bodyT = pcall(function()
			return GetBodyTransform(handle)
		end)
		if okBody and bodyT then
			serverTagStrikeBodyMetadata(handle, playerId, strikeMode, strikePos, {
				bunkerDelayEffective = cfg.bunkerDelayEffective,
				yieldMul = cfg.yieldMul,
				screenShakeMul = cfg.screenShakeMul,
				clusterDispersionMul = cfg.clusterDispersionMul,
				clusterFuseMul = cfg.clusterFuseMul,
				queueId = queueId,
			})
			local offset = VecSub(bodyT.pos, calculatedSpawnPos)
			if VecDot(offset, offset) < MP_SYNC.spawnHandleMatchDistSq then
				ApplyBodyImpulse(handle, calculatedSpawnPos, impulse)
				SetBodyVelocity(handle, vel)
			end
		end
	end

	return true, strikeMode
end

function server.tick(dt)
	local now = GetTime()
	serverConsumeStrikeCompleteEvents()
	serverConsumeCinematicBlastEvents()

	local pending = server.pending
	if pending then
		for playerId, req in pairs(pending) do
			local launchDelay = req.launchDelay or 4
			local requestTime = req.time or now
			local launchBaseTime = now - requestTime - launchDelay
			local strikes = req.strikes
			if type(strikes) ~= "table" or #strikes == 0 then
				strikes = {{
					mode = req.mode or 1,
					pos = req.pos,
					config = serverBuildStrikeConfig(req.mode or 1),
					delayOffset = 0,
					fired = false
				}}
				req.strikes = strikes
			end

			local launchedThisTick = false
			local allFired = true
			for i = 1, #strikes do
				local strike = strikes[i]
				if not strike.fired then
					if launchBaseTime > (strike.delayOffset or 0) then
						local launched, launchedMode = serverSpawnStrike(playerId, strike, now, req.queueId)
						strike.fired = true
						if launched then
							launchedThisTick = true
							req.anySpawned = true
							if req.queueId and server.activeStrikeQueues and server.activeStrikeQueues[req.queueId] then
								local queueState = server.activeStrikeQueues[req.queueId]
								queueState.owner = playerId
								queueState.pendingCompletions = (tonumber(queueState.pendingCompletions) or 0) + 1
							end
							if not req.launchMode then
								req.launchMode = launchedMode
							end
						end
					end
					if not strike.fired then
						allFired = false
					end
				end
			end

			if (launchedThisTick or (allFired and req.anySpawned)) and not req.cooldownApplied then
				local modeVal = tonumber(req.launchMode) or tonumber(req.mode) or 1
				-- Keep queued reload tied to the player's selected mode even if a fun modifier swaps the launched strike mode.
				local cooldownModeVal = tonumber(req.requestedMode) or tonumber(req.mode) or modeVal or 1
				local effectiveModeCd = server.cooldownSecondsByMode and server.cooldownSecondsByMode[cooldownModeVal]
				local cdBase = effectiveModeCd or server.cooldownSeconds or 10
				local cd, varianceTriggered, varianceMul = serverApplyCooldownVariance(cdBase)
				if cd < 0 then cd = 0 end
				ClientCall(0, "client.clearQueuedMarker", {owner = playerId, cooldown = cd})
				server.cooldowns = server.cooldowns or {}
				server.cooldowns[playerId] = now + cd
				ClientCall(playerId, "client.onCooldownStart", cd)
				ClientCall(playerId, "client.onLaunched", modeVal)
				if varianceTriggered then
					ClientCall(playerId, "client.onStrikeCooldownVarianceRolled", {
						base = round2(cdBase),
						final = round2(cd),
						mult = tonumber(varianceMul) or 1.0
					})
				end
				req.cooldownApplied = true
			end

			if allFired then
				if req.queueId and server.activeStrikeQueues and server.activeStrikeQueues[req.queueId] then
					local queueState = server.activeStrikeQueues[req.queueId]
					if req.anySpawned then
						queueState.owner = playerId
						queueState.spawningDone = true
						if (tonumber(queueState.pendingCompletions) or 0) <= 0 then
							local modeVal = tonumber(req.launchMode) or tonumber(req.mode) or 1
							ClientCall(playerId, "client.onStrikeCompleted", modeVal)
							server.activeStrikeQueues[req.queueId] = nil
						end
					else
						server.activeStrikeQueues[req.queueId] = nil
					end
				end
				if not req.anySpawned then
					ClientCall(0, "client.clearQueuedMarker", {owner = playerId, cooldown = 0})
					ClientCall(playerId, "client.onError", "Launch failed")
				end
				pending[playerId] = nil
			end
		end
	end

	-- scheduled verification after writes
	if server._settingsVerificationTime and now >= server._settingsVerificationTime then
		server._settingsVerificationTime = nil
		server.verifySettingsPersisted()
	end

	-- shutdown write retry logic: attempt non-blocking writes while server.destroy requested
	if server._shutdownWriteRequested then
		if GetFloat("bunkerbuster.settings.v1.persisted") == 1 then
			DebugPrint("[BunkerBuster] server.tick: shutdown persisted marker present; clearing shutdown request")
			server._shutdownWriteRequested = nil
		elseif now <= (server._shutdownWriteDeadline or 0) then
			DebugPrint("[BunkerBuster] server.tick: shutdown retrying writeSettingsAtomic")
			server.writeSettingsAtomic()
		else
			DebugPrint("[BunkerBuster] server.tick: shutdown write timed out")
			server._shutdownWriteRequested = nil
		end
	end
end

-- Host-only server API to set cooldown (seconds)
function server.setCooldown(payload)
	local owner = payload and payload.owner or nil
	if not owner or not IsPlayerHost(owner) then
		if owner then ClientCall(owner, "client.onError", "Only host can set cooldown") end
		return
	end

	local function tableToStr(t)
		if type(t) ~= "table" then return tostring(t) end
		local parts = {}
		for k,v in pairs(t) do parts[#parts+1] = tostring(k) .. '=' .. tostring(v) end
		return "{"..table.concat(parts, ', ').."}"
	end

	DebugPrint("[BunkerBuster] server.setCooldown called by " .. tostring(owner) .. " payload=" .. tableToStr(payload))

	-- support bulk values: payload.values = { [1]=val1, [2]=val2, ... }
	if payload and payload.values and type(payload.values) == "table" then
		local savedAny = false
		for k,v in pairs(payload.values) do
			local mode = tonumber(k)
			local value = tonumber(v) or 0
			DebugPrint("[BunkerBuster] attempting to set mode " .. tostring(mode) .. " -> " .. tostring(value))
			if not mode or mode < 1 or mode > 3 or value < 0 or value > 3600 then
				ClientCall(owner, "client.onError", "Invalid mode or cooldown out of range")
			else
				server.cooldownSecondsByMode[mode] = value
				SetFloat("bunkerbuster.cooldown.mode" .. tostring(mode), value, true)
			-- persist marker for this cooldown key and confirm
			SetFloat("bunkerbuster.cooldown.mode" .. tostring(mode) .. ".persisted", 1, true)
			DebugPrint("[BunkerBuster] server.setCooldown readback cooldown.mode" .. tostring(mode) .. " = " .. tostring(GetFloat("bunkerbuster.cooldown.mode" .. tostring(mode))) .. ", marker=" .. tostring(GetFloat("bunkerbuster.cooldown.mode" .. tostring(mode) .. ".persisted")))
				shared.cooldownsByMode = shared.cooldownsByMode or {}
				shared.cooldownsByMode[mode] = value
				ClientCall(0, "client.onCooldownUpdated", mode, value)
			DebugPrint("[BunkerBuster] server.setCooldown readback cooldown.mode" .. tostring(mode) .. " = " .. tostring(GetFloat("bunkerbuster.cooldown.mode" .. tostring(mode))))
			SetFloat("bunkerbuster.initialized", 1, true)
			DebugPrint("[BunkerBuster] server.setCooldown wrote initialized = " .. tostring(GetFloat("bunkerbuster.initialized")))
				savedAny = true
				DebugPrint("[BunkerBuster] saved mode "..tostring(mode).." = "..tostring(value))
				-- mark persisted settings as initialized so startup won't accidentally default everything to enabled
				SetFloat("bunkerbuster.initialized", 1, true)
			end
		end
		-- maintain legacy key for compatibility
		if server.cooldownSecondsByMode[1] then
			SetFloat("bunkerbuster.cooldown", server.cooldownSecondsByMode[1], true)
			server.cooldownSeconds = server.cooldownSecondsByMode[1]
		end
		-- write atomic settings blob so they persist together (bulk save)
		if server and server.writeSettingsAtomic then server.writeSettingsAtomic() end
		if savedAny then ClientCall(owner, "client.notify", "Reload times updated: " .. tableToStr(payload.values)) end
		return
	end

	-- support single mode update: payload.mode and payload.value
	local mode = payload and payload.mode
	local value = payload and payload.value
	if mode ~= nil then
		mode = tonumber(mode)
		value = tonumber(value) or 0
		DebugPrint("[BunkerBuster] single-mode set request mode="..tostring(mode).." value="..tostring(value))
		if not mode or mode < 1 or mode > 3 or value < 0 or value > 3600 then
			ClientCall(owner, "client.onError", "Invalid mode or cooldown out of range")
			return
		end
		server.cooldownSecondsByMode[mode] = value
		SetFloat("bunkerbuster.cooldown.mode" .. tostring(mode), value, true)
		DebugPrint("[BunkerBuster] server.setCooldown readback cooldown.mode" .. tostring(mode) .. " = " .. tostring(GetFloat("bunkerbuster.cooldown.mode" .. tostring(mode))))
		shared.cooldownsByMode = shared.cooldownsByMode or {}
		shared.cooldownsByMode[mode] = value
		-- maintain legacy key
		if mode == 1 then
			SetFloat("bunkerbuster.cooldown", value, true)
			DebugPrint("[BunkerBuster] server.setCooldown readback legacy cooldown = " .. tostring(GetFloat("bunkerbuster.cooldown")))
			server.cooldownSeconds = value
		end
		-- write atomic settings blob so this single-mode change is persisted together
		if server and server.writeSettingsAtomic then server.writeSettingsAtomic() end
		ClientCall(owner, "client.notify", "Reload time for mode " .. tostring(mode) .. " set to " .. tostring(value) .. "s")
		ClientCall(0, "client.onCooldownUpdated", mode, value)
		return
	end

	-- fallback: treat payload.value as global and set all modes
	value = tonumber(value) or 0
	DebugPrint("[BunkerBuster] global set request value="..tostring(value))
	if value < 0 or value > 3600 then
		ClientCall(owner, "client.onError", "Cooldown out of range")
		return
	end
	for m=1,3 do
		server.cooldownSecondsByMode[m] = value
		SetFloat("bunkerbuster.cooldown.mode" .. tostring(m), value, true)
		SetFloat("bunkerbuster.cooldown.mode" .. tostring(m) .. ".persisted", 1, true)
		DebugPrint("[BunkerBuster] server.setCooldown readback cooldown.mode" .. tostring(m) .. " = " .. tostring(GetFloat("bunkerbuster.cooldown.mode" .. tostring(m))) .. ", marker=" .. tostring(GetFloat("bunkerbuster.cooldown.mode" .. tostring(m) .. ".persisted")))
		shared.cooldownsByMode = shared.cooldownsByMode or {}
		shared.cooldownsByMode[m] = value
		ClientCall(0, "client.onCooldownUpdated", m, value)
		DebugPrint("[BunkerBuster] saved mode "..tostring(m).." = "..tostring(value))
	end
	SetFloat("bunkerbuster.cooldown", value, true)
	DebugPrint("[BunkerBuster] server.setCooldown readback legacy cooldown = " .. tostring(GetFloat("bunkerbuster.cooldown")))
	server.cooldownSeconds = value
	ClientCall(owner, "client.notify", "Reload times set to " .. tostring(value) .. "s for all modes")
	-- write atomic settings blob so they persist together
	if server and server.writeSettingsAtomic then
		server.writeSettingsAtomic()
	end
end

-- Host-only server API to set siren distance (meters). Value 0 disables the siren on clients.
function server.setSirenDistance(payload)
	local owner = payload and payload.owner or nil
	local val = payload and (payload.value or payload) or 0
	if not owner or not IsPlayerHost(owner) then
		if owner then ClientCall(owner, "client.onError", "Only host can set siren distance") end
		return
	end
	local value = tonumber(val) or 0
	if value < MIN_SIREN_DISTANCE or value > MAX_SIREN_DISTANCE then
		ClientCall(owner, "client.onError", "Siren distance out of range (" .. tostring(MIN_SIREN_DISTANCE) .. "-" .. tostring(MAX_SIREN_DISTANCE) .. ")")
		return
	end
	SetFloat("bunkerbuster.sirenDistance", value, true)
	-- persist marker for siren distance and confirm
	SetFloat("bunkerbuster.sirenDistance.persisted", 1, true)
	DebugPrint("[BunkerBuster] server.setSirenDistance readback sirenDistance = " .. tostring(GetFloat("bunkerbuster.sirenDistance")) .. ", marker=" .. tostring(GetFloat("bunkerbuster.sirenDistance.persisted")))
	-- mark persisted settings as initialized so startup won't accidentally default everything to enabled
	SetFloat("bunkerbuster.initialized", 1, true)
	DebugPrint("[BunkerBuster] server.setSirenDistance wrote initialized = " .. tostring(GetFloat("bunkerbuster.initialized")))
	shared.sirenDistance = value
	ClientCall(0, "client.onSirenDistanceUpdated", value)
	ClientCall(owner, "client.notify", "Siren distance set to " .. tostring(value) .. " m")
	-- write atomic settings blob so they persist together
	if server and server.writeSettingsAtomic then
		server.writeSettingsAtomic()
	end
end

-- Host-only server API to set Bunker Buster missile delay (seconds).
function server.setBunkerDelay(payload)
	local owner = payload and payload.owner or nil
	local val = payload and (payload.value or payload) or DEFAULT_BUNKER_DELAY
	if not owner or not IsPlayerHost(owner) then
		if owner then ClientCall(owner, "client.onError", "Only host can set bunker delay") end
		return
	end
	local value = round2(blastClamp(tonumber(val) or DEFAULT_BUNKER_DELAY, MIN_BUNKER_DELAY, MAX_BUNKER_DELAY))
	server.bunkerDelay = value
	SetFloat("bunkerbuster.bunkerDelay", value, true)
	SetFloat("bunkerbuster.bunkerDelay.persisted", 1, true)
	SetFloat("savegame.mod.bunkerbuster.bunkerDelay.persisted", 1, true)
	SetFloat("bunkerbuster.initialized", 1, true)
	ClientCall(0, "client.onBunkerDelayUpdated", value)
	ClientCall(owner, "client.notify", "Bunker Buster delay set to " .. string.format("%.2f", value) .. "s")
	if server and server.writeSettingsAtomic then
		server.writeSettingsAtomic()
	end
end

-- Host-only server API to set abort penalty cooldown (seconds).
function server.setPenaltyCooldown(payload)
	local owner = payload and payload.owner or nil
	local val = payload and (payload.value or payload) or DEFAULT_PENALTY_COOLDOWN
	if not owner or not IsPlayerHost(owner) then
		if owner then ClientCall(owner, "client.onError", "Only host can set penalty cooldown") end
		return
	end
	local value = blastClamp(math.floor((tonumber(val) or DEFAULT_PENALTY_COOLDOWN) + 0.5), MIN_PENALTY_COOLDOWN, MAX_PENALTY_COOLDOWN)
	server.abortPenaltyCooldown = value
	SetFloat("bunkerbuster.penaltyCooldown", value, true)
	SetFloat("bunkerbuster.penaltyCooldown.persisted", 1, true)
	SetFloat("savegame.mod.bunkerbuster.penaltyCooldown.persisted", 1, true)
	SetFloat("bunkerbuster.initialized", 1, true)
	ClientCall(0, "client.onPenaltyCooldownUpdated", value)
	ClientCall(owner, "client.notify", "Penalty cooldown set to " .. tostring(value) .. "s")
	if server and server.writeSettingsAtomic then
		server.writeSettingsAtomic()
	end
end

-- Host-only server API to enable/disable explosion camera shake (0 = off, 1 = on).
function server.setExplosionShakeEnabled(payload)
	local owner = payload and payload.owner or nil
	local val = payload and (payload.value or payload) or DEFAULT_EXPLOSION_SHAKE_ENABLED
	if not owner or not IsPlayerHost(owner) then
		if owner then ClientCall(owner, "client.onError", "Only host can set explosion camera shake") end
		return
	end
	local value = (tonumber(val) ~= 0) and 1 or 0
	server.explosionShakeEnabled = (value ~= 0)
	SetFloat("bunkerbuster.explosionShakeEnabled", value, true)
	SetFloat("bunkerbuster.explosionShakeEnabled.persisted", 1, true)
	SetFloat("savegame.mod.bunkerbuster.explosionShakeEnabled.persisted", 1, true)
	SetFloat("bunkerbuster.initialized", 1, true)
	ClientCall(0, "client.onExplosionShakeEnabledUpdated", value)
	ClientCall(owner, "client.notify", "Explosion camera shake " .. ((value ~= 0) and "enabled" or "disabled"))
	if server and server.writeSettingsAtomic then
		server.writeSettingsAtomic()
	end
end

function server.setPropEnabled(payload)
	local owner = payload and payload.owner or nil
	local propIndex = payload and tonumber(payload.prop) or nil
	local val = payload and (payload.value or payload) or DEFAULT_PROP_ENABLED
	if not owner or not IsPlayerHost(owner) then
		if owner then ClientCall(owner, "client.onError", "Only host can set mode flags") end
		return
	end
	if not propIndex or propIndex < 1 or propIndex > #PROP_SETTINGS then
		ClientCall(owner, "client.onError", "Invalid mode index")
		return
	end
	local value = normalizeEnabledFlag(val, DEFAULT_PROP_ENABLED)
	server.propEnabled = server.propEnabled or {}
	server.propEnabled[propIndex] = (value ~= 0)
	persistPropEnabledState(propIndex, value)
	SetFloat("bunkerbuster.initialized", 1, true)
	ClientCall(0, "client.onPropEnabledUpdated", propIndex, value)
	if server and server.writeSettingsAtomic then
		server.writeSettingsAtomic()
	end
end

-- Host-only server API to enable/disable specific modes (value: 0 = disabled, 1 = enabled)
function server.setModeEnabled(payload)
	local owner = payload and payload.owner or nil
	local mode = payload and tonumber(payload.mode) or nil
	local val = payload and (payload.value or payload) or 0
	if not owner or not IsPlayerHost(owner) then
		if owner then ClientCall(owner, "client.onError", "Only host can set mode flags") end
		return
	end
	if not mode or mode < 1 or mode > 3 then
		ClientCall(owner, "client.onError", "Invalid mode index")
		return
	end
	local value = tonumber(val) or 0
	value = (value ~= 0) and 1 or 0
	local prev = GetFloat("bunkerbuster.mode" .. tostring(mode) .. ".enabled")
	DebugPrint("[BunkerBuster] server.setModeEnabled called by " .. tostring(owner) .. " mode=" .. tostring(mode) .. " value=" .. tostring(value) .. " prev=" .. tostring(prev))
	SetFloat("bunkerbuster.mode" .. tostring(mode) .. ".enabled", value, true)
	local after = GetFloat("bunkerbuster.mode" .. tostring(mode) .. ".enabled")
	DebugPrint("[BunkerBuster] server.setModeEnabled after save readback for mode " .. tostring(mode) .. " = " .. tostring(after))
	-- set per-key persisted marker and confirm
	SetFloat("bunkerbuster.mode" .. tostring(mode) .. ".enabled.persisted", 1, true)
	DebugPrint("[BunkerBuster] server.setModeEnabled marker readback for mode " .. tostring(mode) .. " = " .. tostring(GetFloat("bunkerbuster.mode" .. tostring(mode) .. ".enabled.persisted")))
	-- mark persisted settings as initialized so startup won't accidentally default everything to enabled
	SetFloat("bunkerbuster.initialized", 1, true)
	DebugPrint("[BunkerBuster] server.setModeEnabled wrote initialized = " .. tostring(GetFloat("bunkerbuster.initialized")))
	shared.modeEnabled = shared.modeEnabled or {}
	shared.modeEnabled[mode] = (value == 1)
	ClientCall(0, "client.onModeEnabledUpdated", mode, value)
	ClientCall(owner, "client.notify", "Mode " .. tostring(mode) .. " enabled state set to " .. tostring(value))
	-- write atomic settings blob so they persist together
	if server and server.writeSettingsAtomic then
		server.writeSettingsAtomic()
	end
end

function server.getFunSettings(payload)
	local owner = payload and payload.owner or nil
	if not owner then
		return
	end
	ensureFunStateContainer(server)
	serverBroadcastFunState(owner)
end

function server.getPendingMarkers(payload)
	local owner = payload and payload.owner or nil
	if not owner then
		return
	end
	serverSyncPendingMarkersToPlayer(owner)
end

function server.setFunSettings(payload)
	local owner = payload and payload.owner or nil
	if not owner or not IsPlayerHost(owner) then
		if owner then ClientCall(owner, "client.onError", "Only host can set fun settings") end
		return
	end
	ensureFunStateContainer(server)
	local prevSharedMarkers = getFunFlag(server.funSettings, "sharedMarkers", true)
	local prevSharedMarkerAudio = getFunFlag(server.funSettings, "sharedMarkerAudio", true)
	local incoming = payload and payload.values or nil
	server.funSettings = normalizeFunSettings(incoming or server.funSettings)
	serverBroadcastFunState(0)
	if prevSharedMarkers ~= getFunFlag(server.funSettings, "sharedMarkers", true)
		or prevSharedMarkerAudio ~= getFunFlag(server.funSettings, "sharedMarkerAudio", true) then
		serverBroadcastPendingMarkers()
	end
	ClientCall(owner, "client.notify", "Extra Fun settings updated")
	if server and server.writeSettingsAtomic then
		server.writeSettingsAtomic()
	end
end

function server.applyPremadePreset(payload)
	local owner = payload and payload.owner or nil
	if not owner or not IsPlayerHost(owner) then
		if owner then ClientCall(owner, "client.onError", "Only host can apply ready presets") end
		return
	end
	ensureFunStateContainer(server)
	local key = tostring((payload and payload.key) or "")
	local preset = PREMADE_FUN_PRESET_INDEX[key]
	local presetFun = preset and (preset.fun or preset.values) or nil
	if not preset or type(presetFun) ~= "table" then
		ClientCall(owner, "client.onError", "Unknown ready preset")
		return
	end

	-- Ready presets are authoritative bundles and overwrite both Extra Fun + Core fields they define.
	local prevSharedMarkers = getFunFlag(server.funSettings, "sharedMarkers", true)
	local prevSharedMarkerAudio = getFunFlag(server.funSettings, "sharedMarkerAudio", true)
	server.funSettings = normalizeFunSettings(presetFun)
	if type(preset.core) == "table" then
		serverApplyCorePreset(preset.core)
	end
	serverBroadcastFunState(0)
	if prevSharedMarkers ~= getFunFlag(server.funSettings, "sharedMarkers", true)
		or prevSharedMarkerAudio ~= getFunFlag(server.funSettings, "sharedMarkerAudio", true) then
		serverBroadcastPendingMarkers()
	end
	ClientCall(owner, "client.notify", "Applied ready preset: " .. tostring(preset.label or key) .. " (Core + Extra Fun)")
	if server and server.writeSettingsAtomic then
		server.writeSettingsAtomic()
	end
end

function server.saveFunPreset(payload)
	local owner = payload and payload.owner or nil
	if not owner or not IsPlayerHost(owner) then
		if owner then ClientCall(owner, "client.onError", "Only host can save presets") end
		return
	end
	ensureFunStateContainer(server)
	local slot = math.floor(tonumber(payload and payload.slot) or 0)
	if slot < 1 or slot > FUN_PRESET_SLOT_COUNT then
		ClientCall(owner, "client.onError", "Invalid preset slot")
		return
	end
	local incoming = payload and payload.preset or nil
	local funValues = (type(incoming) == "table" and incoming.fun) or (payload and payload.values) or server.funSettings
	local coreValues = (type(incoming) == "table" and incoming.core) or serverBuildCorePresetSnapshot()
	server.funPresets[slot] = normalizeFunPresetSlot({
		fun = normalizeFunSettings(funValues),
		core = normalizeCorePreset(coreValues)
	})
	serverBroadcastFunState(0)
	ClientCall(owner, "client.notify", "Saved host preset " .. tostring(slot) .. " (Core + Extra Fun)")
	if server and server.writeSettingsAtomic then
		server.writeSettingsAtomic()
	end
end

function server.loadFunPreset(payload)
	local owner = payload and payload.owner or nil
	if not owner or not IsPlayerHost(owner) then
		if owner then ClientCall(owner, "client.onError", "Only host can load presets") end
		return
	end
	ensureFunStateContainer(server)
	local slot = math.floor(tonumber(payload and payload.slot) or 0)
	if slot < 1 or slot > FUN_PRESET_SLOT_COUNT then
		ClientCall(owner, "client.onError", "Invalid preset slot")
		return
	end
	local preset = server.funPresets[slot]
	if type(preset) ~= "table" then
		ClientCall(owner, "client.onError", "Preset slot is empty")
		return
	end
	local normalizedPreset = normalizeFunPresetSlot(preset)
	if not normalizedPreset then
		ClientCall(owner, "client.onError", "Preset slot is invalid")
		return
	end
	local prevSharedMarkers = getFunFlag(server.funSettings, "sharedMarkers", true)
	local prevSharedMarkerAudio = getFunFlag(server.funSettings, "sharedMarkerAudio", true)
	server.funSettings = normalizeFunSettings(normalizedPreset.fun or server.funSettings)
	if type(normalizedPreset.core) == "table" then
		serverApplyCorePreset(normalizedPreset.core)
	end
	serverBroadcastFunState(0)
	if prevSharedMarkers ~= getFunFlag(server.funSettings, "sharedMarkers", true)
		or prevSharedMarkerAudio ~= getFunFlag(server.funSettings, "sharedMarkerAudio", true) then
		serverBroadcastPendingMarkers()
	end
	ClientCall(owner, "client.notify", "Loaded host preset " .. tostring(slot) .. " (Core + Extra Fun)")
	if server and server.writeSettingsAtomic then
		server.writeSettingsAtomic()
	end
end

function server.deleteFunPreset(payload)
	local owner = payload and payload.owner or nil
	if not owner or not IsPlayerHost(owner) then
		if owner then ClientCall(owner, "client.onError", "Only host can delete presets") end
		return
	end
	ensureFunStateContainer(server)
	local slot = math.floor(tonumber(payload and payload.slot) or 0)
	if slot < 1 or slot > FUN_PRESET_SLOT_COUNT then
		ClientCall(owner, "client.onError", "Invalid preset slot")
		return
	end
	server.funPresets[slot] = nil
	server.funPresetNames[slot] = nil
	serverBroadcastFunState(0)
	ClientCall(owner, "client.notify", "Deleted Extra Fun preset " .. tostring(slot))
	if server and server.writeSettingsAtomic then
		server.writeSettingsAtomic()
	end
end

function server.setFunPresetName(payload)
	local owner = payload and payload.owner or nil
	if not owner or not IsPlayerHost(owner) then
		if owner then ClientCall(owner, "client.onError", "Only host can rename presets") end
		return
	end
	ensureFunStateContainer(server)
	local slot = math.floor(tonumber(payload and payload.slot) or 0)
	if slot < 1 or slot > FUN_PRESET_SLOT_COUNT then
		ClientCall(owner, "client.onError", "Invalid preset slot")
		return
	end
	local name = sanitizeFunPresetName(payload and payload.name or nil)
	server.funPresetNames[slot] = name
	serverBroadcastFunState(0)
	if name then
		ClientCall(owner, "client.notify", "Preset " .. tostring(slot) .. " renamed to '" .. name .. "'")
	else
		ClientCall(owner, "client.notify", "Preset " .. tostring(slot) .. " name cleared")
	end
	if server and server.writeSettingsAtomic then
		server.writeSettingsAtomic()
	end
end

-- Atomic settings persistence helpers
function server.writeSettingsAtomic()
	-- Build a compact settings string:
	-- cooldown1,cooldown2,cooldown3;siren;modebits;bunkerDelay;penaltyCooldown;explosionShakeEnabled;propbits
	local a = {}
	for i=1,3 do a[#a+1] = tostring(math.floor(server.cooldownSecondsByMode[i] or (GetFloat("bunkerbuster.cooldown.mode" .. tostring(i)) or 10))) end
	local cooldowns = table.concat(a, ",")
	local siren = tostring(GetFloat("bunkerbuster.sirenDistance") or shared.sirenDistance or DEFAULT_SIREN_DISTANCE)
	local bunkerDelay = server.bunkerDelay
	if bunkerDelay == nil or bunkerDelay == 0 then bunkerDelay = GetFloat("bunkerbuster.bunkerDelay") end
	if bunkerDelay == nil or bunkerDelay == 0 then bunkerDelay = DEFAULT_BUNKER_DELAY end
	bunkerDelay = round2(blastClamp(tonumber(bunkerDelay) or DEFAULT_BUNKER_DELAY, MIN_BUNKER_DELAY, MAX_BUNKER_DELAY))
	local penaltyCooldown = blastClamp(math.floor((server.abortPenaltyCooldown or GetFloat("bunkerbuster.penaltyCooldown") or DEFAULT_PENALTY_COOLDOWN) + 0.5), MIN_PENALTY_COOLDOWN, MAX_PENALTY_COOLDOWN)
	local explosionShakeEnabled = (server.explosionShakeEnabled ~= false) and 1 or 0
	local bits = 0
	for i=1,3 do if shared.modeEnabled and shared.modeEnabled[i] then bits = bits + (2 ^ (i-1)) end end
	local propBits = 0
	for i = 1, #PROP_SETTINGS do
		if server.propEnabled and server.propEnabled[i] then
			propBits = propBits + (2 ^ (i - 1))
		end
	end
	local s = cooldowns .. ";" .. siren .. ";" .. tostring(bits) .. ";" .. string.format("%.2f", bunkerDelay) .. ";" .. tostring(penaltyCooldown) .. ";" .. tostring(explosionShakeEnabled) .. ";" .. tostring(propBits)
	-- Persist the atomic string; prefer the official savegame.mod key for durable mod data
	local key_mod = "savegame.mod.bunkerbuster.settings.v1"
	local key_legacy = "bunkerbuster.settings.v1"
	local attempts = 0
	local readback = GetString(key_mod)
	local wroteAny = false
	-- try a few non-blocking attempts for the savegame.mod key
	while attempts < 3 do
		SetString(key_mod, s, true)
		readback = GetString(key_mod)
		attempts = attempts + 1
		DebugLog("[BunkerBuster] server.writeSettingsAtomic SetString (savegame.mod) attempt " .. tostring(attempts) .. " readback=" .. tostring(readback))
		if tostring(readback) == tostring(s) then
			-- mark savegame.mod persisted flags so startup can detect them reliably
			SetFloat("savegame.mod.bunkerbuster.persisted", 1, true)
			SetFloat("savegame.mod.bunkerbuster.initialized", 1, true)
			SetFloat("savegame.mod.bunkerbuster.sirenDistance.persisted", 1, true)
			for i=1,3 do SetFloat("savegame.mod.bunkerbuster.cooldown.mode" .. tostring(i) .. ".persisted", 1, true) end
			SetFloat("savegame.mod.bunkerbuster.bunkerDelay.persisted", 1, true)
			SetFloat("savegame.mod.bunkerbuster.penaltyCooldown.persisted", 1, true)
			SetFloat("savegame.mod.bunkerbuster.explosionShakeEnabled.persisted", 1, true)
			for i = 1, #PROP_SETTINGS do
				SetFloat(PROP_SETTINGS[i].savePersistedKey, 1, true)
			end
			wroteAny = true
			break
		end
	end
	-- fallback: try legacy registry key if savegame.mod failed
	if not wroteAny then
		attempts = 0
		readback = GetString(key_legacy)
		while attempts < 3 do
			SetString(key_legacy, s, true)
			readback = GetString(key_legacy)
			attempts = attempts + 1
			DebugLog("[BunkerBuster] server.writeSettingsAtomic SetString (legacy) attempt " .. tostring(attempts) .. " readback=" .. tostring(readback))
			if tostring(readback) == tostring(s) then
				SetFloat("bunkerbuster.settings.v1.persisted", 1, true)
				SetFloat("bunkerbuster.initialized", 1, true)
				for i=1,3 do SetFloat("bunkerbuster.cooldown.mode" .. tostring(i) .. ".persisted", 1, true) end
				SetFloat("bunkerbuster.sirenDistance.persisted", 1, true)
				SetFloat("bunkerbuster.bunkerDelay.persisted", 1, true)
				SetFloat("bunkerbuster.penaltyCooldown.persisted", 1, true)
				SetFloat("bunkerbuster.explosionShakeEnabled.persisted", 1, true)
				for i = 1, #PROP_SETTINGS do
					SetFloat(PROP_SETTINGS[i].persistedKey, 1, true)
				end
				wroteAny = true
				break
			end
		end
		if not wroteAny then
			DebugPrint("[BunkerBuster] server.writeSettingsAtomic failed to persist either savegame.mod or legacy registry keys (last readback=" .. tostring(readback) .. ")")
		end
	end
	if wroteAny then
		DebugLog("[BunkerBuster] server.writeSettingsAtomic persisted settings and set markers")
	else
		DebugLog("[BunkerBuster] server.writeSettingsAtomic did not persist settings to any registry key")
	end
	ensureFunStateContainer(server)
	local funSettingsBlob = encodeFunSettings(server.funSettings)
	local funPresetsBlob = encodeFunPresets(server.funPresets)
	local funPresetNamesBlob = encodeFunPresetNames(server.funPresetNames)
	SetString(FUN_STORAGE_KEYS.settings.modV2, funSettingsBlob, true)
	SetString(FUN_STORAGE_KEYS.settings.legacyV2, funSettingsBlob, true)
	SetString(FUN_STORAGE_KEYS.presets.modV2, funPresetsBlob, true)
	SetString(FUN_STORAGE_KEYS.presets.legacyV2, funPresetsBlob, true)
	SetString("savegame.mod.bunkerbuster.funpresetnames.v1", funPresetNamesBlob, true)
	SetString("bunkerbuster.funpresetnames.v1", funPresetNamesBlob, true)
	-- File fallback writes disabled: the game's working directory may be non-writable or unpredictable.
	-- Rely on the savegame.mod registry keys (SetString/GetString) for durable persistence instead of attempting relative file writes.
	DebugPrint("[BunkerBuster] server.writeSettingsAtomic file fallbacks disabled; relying on savegame.mod")
	-- schedule a short verification to check persistence after any async flushes
	server._settingsVerificationTime = (server._settingsVerificationTime or 0)
	server._settingsVerificationTime = GetTime() + 1.0
	DebugLog("[BunkerBuster] server.writeSettingsAtomic scheduled verification at " .. tostring(server._settingsVerificationTime))
end

function server.readSettingsAtomic()
	-- defensive initialization: ensure cooldown table exists so reads don't nil-index it
	server.cooldownSecondsByMode = server.cooldownSecondsByMode or {}
	-- prefer the official savegame.mod key for persistent settings
	local key_mod = "savegame.mod.bunkerbuster.settings.v1"
	local key_legacy = "bunkerbuster.settings.v1"
	local s = GetString(key_mod)
	if not s or s == "" then
		-- try legacy registry key next
		s = GetString(key_legacy)
		if s and s ~= "" then
			DebugPrint("[BunkerBuster] server.readSettingsAtomic recovered from legacy registry key: " .. tostring(key_legacy) .. " -> " .. tostring(s))
		end
	end
	-- File fallback reads disabled: relying on savegame.mod and legacy registry keys only.
	if not s or s == "" then
		DebugPrint("[BunkerBuster] server.readSettingsAtomic file fallback reads disabled; not attempting file recovery")
	end
	if not s or s == "" then return false end
	DebugLog("[BunkerBuster] server.readSettingsAtomic read (source=" .. tostring((GetString(key_mod) and "savegame.mod") or (GetString(key_legacy) and "legacy") or "file") .. "): " .. tostring(s))
	local parts = {}
	for part in string.gmatch(s, "[^;]+") do parts[#parts+1] = part end
	local cds = {}
	for num in string.gmatch(parts[1] or "", "[^,]+") do cds[#cds+1] = tonumber(num) end
	local siren = tonumber(parts[2]) or GetFloat("bunkerbuster.sirenDistance") or DEFAULT_SIREN_DISTANCE
	local bits = tonumber(parts[3]) or 0
	local bunkerDelay = tonumber(parts[4])
	if bunkerDelay == nil or bunkerDelay == 0 then bunkerDelay = GetFloat("bunkerbuster.bunkerDelay") end
	if bunkerDelay == nil or bunkerDelay == 0 then bunkerDelay = DEFAULT_BUNKER_DELAY end
	bunkerDelay = round2(blastClamp(tonumber(bunkerDelay) or DEFAULT_BUNKER_DELAY, MIN_BUNKER_DELAY, MAX_BUNKER_DELAY))
	local penaltyCooldown = tonumber(parts[5])
	if penaltyCooldown == nil then penaltyCooldown = GetFloat("bunkerbuster.penaltyCooldown") end
	penaltyCooldown = blastClamp(math.floor((tonumber(penaltyCooldown) or DEFAULT_PENALTY_COOLDOWN) + 0.5), MIN_PENALTY_COOLDOWN, MAX_PENALTY_COOLDOWN)
	local explosionShakeEnabled = tonumber(parts[6])
	if explosionShakeEnabled == nil then
		local shakePersisted = (GetFloat("bunkerbuster.explosionShakeEnabled.persisted") == 1) or (GetFloat("savegame.mod.bunkerbuster.explosionShakeEnabled.persisted") == 1)
		if shakePersisted then
			explosionShakeEnabled = GetFloat("bunkerbuster.explosionShakeEnabled")
		else
			explosionShakeEnabled = DEFAULT_EXPLOSION_SHAKE_ENABLED
		end
	end
	explosionShakeEnabled = ((tonumber(explosionShakeEnabled) or DEFAULT_EXPLOSION_SHAKE_ENABLED) ~= 0) and 1 or 0
	local propBits = tonumber(parts[7])
	if propBits == nil then
		propBits = (2 ^ #PROP_SETTINGS) - 1
	end
	-- apply cooldowns
	for i=1,3 do
		local cd = cds[i] or server.cooldownSecondsByMode[i] or 10
		server.cooldownSecondsByMode[i] = cd
		SetFloat("bunkerbuster.cooldown.mode" .. tostring(i), cd, true)
		SetFloat("bunkerbuster.cooldown.mode" .. tostring(i) .. ".persisted", 1, true)
		-- also set savegame markers if we recovered from savegame.mod
		SetFloat("savegame.mod.bunkerbuster.cooldown.mode" .. tostring(i) .. ".persisted", 1, true)
	end
	SetFloat("bunkerbuster.sirenDistance", siren, true)
	SetFloat("bunkerbuster.sirenDistance.persisted", 1, true)
	SetFloat("savegame.mod.bunkerbuster.sirenDistance.persisted", 1, true)
	-- apply bunker delay and penalty cooldown settings
	SetFloat("bunkerbuster.bunkerDelay", bunkerDelay, true)
	SetFloat("bunkerbuster.bunkerDelay.persisted", 1, true)
	SetFloat("savegame.mod.bunkerbuster.bunkerDelay.persisted", 1, true)
	server.bunkerDelay = bunkerDelay
	ClientCall(0, "client.onBunkerDelayUpdated", bunkerDelay)
	SetFloat("bunkerbuster.penaltyCooldown", penaltyCooldown, true)
	SetFloat("bunkerbuster.penaltyCooldown.persisted", 1, true)
	SetFloat("savegame.mod.bunkerbuster.penaltyCooldown.persisted", 1, true)
	server.abortPenaltyCooldown = penaltyCooldown
	ClientCall(0, "client.onPenaltyCooldownUpdated", penaltyCooldown)
	SetFloat("bunkerbuster.explosionShakeEnabled", explosionShakeEnabled, true)
	SetFloat("bunkerbuster.explosionShakeEnabled.persisted", 1, true)
	SetFloat("savegame.mod.bunkerbuster.explosionShakeEnabled.persisted", 1, true)
	server.explosionShakeEnabled = (explosionShakeEnabled ~= 0)
	ClientCall(0, "client.onExplosionShakeEnabledUpdated", explosionShakeEnabled)
	-- apply mode flags
	shared.modeEnabled = shared.modeEnabled or {}
	for i=1,3 do
		local enabled = ((math.floor(bits / (2 ^ (i-1))) % 2) ~= 0) and 1 or 0
		SetFloat("bunkerbuster.mode" .. tostring(i) .. ".enabled", enabled, true)
		SetFloat("bunkerbuster.mode" .. tostring(i) .. ".enabled.persisted", 1, true)
		SetFloat("savegame.mod.bunkerbuster.mode" .. tostring(i) .. ".enabled.persisted", 1, true)
		shared.modeEnabled[i] = (enabled == 1)
		ClientCall(0, "client.onModeEnabledUpdated", i, enabled)
	end
	server.propEnabled = server.propEnabled or {}
	for i = 1, #PROP_SETTINGS do
		local enabled = ((math.floor(propBits / (2 ^ (i - 1))) % 2) ~= 0) and 1 or 0
		server.propEnabled[i] = (enabled == 1)
		persistPropEnabledState(i, enabled)
		ClientCall(0, "client.onPropEnabledUpdated", i, enabled)
	end
	local funSettingsBlob = GetString(FUN_STORAGE_KEYS.settings.modV2)
	local usedLegacyFunSettingsBlob = false
	if not funSettingsBlob or funSettingsBlob == "" then
		funSettingsBlob = GetString(FUN_STORAGE_KEYS.settings.legacyV2)
	end
	if not funSettingsBlob or funSettingsBlob == "" then
		funSettingsBlob = GetString(FUN_STORAGE_KEYS.settings.modV1)
		if not funSettingsBlob or funSettingsBlob == "" then
		funSettingsBlob = GetString(FUN_STORAGE_KEYS.settings.legacyV1)
		end
		usedLegacyFunSettingsBlob = (funSettingsBlob ~= nil and funSettingsBlob ~= "")
	end
	local funPresetsBlob = GetString(FUN_STORAGE_KEYS.presets.modV2)
	local usedLegacyFunPresetsBlob = false
	if not funPresetsBlob or funPresetsBlob == "" then
		funPresetsBlob = GetString(FUN_STORAGE_KEYS.presets.legacyV2)
	end
	if not funPresetsBlob or funPresetsBlob == "" then
		funPresetsBlob = GetString(FUN_STORAGE_KEYS.presets.modV1)
		if not funPresetsBlob or funPresetsBlob == "" then
		funPresetsBlob = GetString(FUN_STORAGE_KEYS.presets.legacyV1)
		end
		usedLegacyFunPresetsBlob = (funPresetsBlob ~= nil and funPresetsBlob ~= "")
	end
	local funPresetNamesBlob = GetString("savegame.mod.bunkerbuster.funpresetnames.v1")
	if not funPresetNamesBlob or funPresetNamesBlob == "" then
		funPresetNamesBlob = GetString("bunkerbuster.funpresetnames.v1")
	end
	server.funSettings = usedLegacyFunSettingsBlob and decodeLegacyFunSettings(funSettingsBlob) or decodeFunSettings(funSettingsBlob)
	server.funPresets = usedLegacyFunPresetsBlob and decodeLegacyFunPresets(funPresetsBlob) or decodeFunPresets(funPresetsBlob)
	server.funPresetNames = decodeFunPresetNames(funPresetNamesBlob)
	ensureFunStateContainer(server)
	serverBroadcastFunState(0)
	-- mark initialized
	SetFloat("bunkerbuster.initialized", 1, true)
	SetFloat("savegame.mod.bunkerbuster.initialized", 1, true)
	DebugLog("[BunkerBuster] server.readSettingsAtomic applied settings and set initialized=1")
	return true
end

-- RPC: respond to a specific client with the current persisted mode enabled states
function server.getModeStates(payload)
	local owner = payload and payload.owner or nil
	if not owner then return end
	-- read persisted values and send to caller (1 = enabled, 0 = disabled)
	-- If any persisted marker exists but the per-key value is missing, perform a single recovery read.
	local needsRecovery = false
	for i=1,3 do
		local k = "bunkerbuster.mode" .. tostring(i) .. ".enabled"
		local pmk = k .. ".persisted"
		local pmk_mod = "savegame.mod.bunkerbuster.mode" .. tostring(i) .. ".enabled.persisted"
		local marker = GetFloat(pmk)
		local marker_mod = GetFloat(pmk_mod)
		local v = GetFloat(k)
		if (marker == 1 or marker_mod == 1) and (v == nil or v == 0) then
			needsRecovery = true
			break
		end
	end
	if needsRecovery and server and server.readSettingsAtomic then
		DebugLog("[BunkerBuster] server.getModeStates attempting one-shot server.readSettingsAtomic recovery")
		server.readSettingsAtomic()
	end
	for i=1,3 do
		local k = "bunkerbuster.mode" .. tostring(i) .. ".enabled"
		local pmk = k .. ".persisted"
		local pmk_mod = "savegame.mod.bunkerbuster.mode" .. tostring(i) .. ".enabled.persisted"
		local marker = GetFloat(pmk)
		local marker_mod = GetFloat(pmk_mod)
		local v = GetFloat(k)
		if marker == 1 or marker_mod == 1 then
			if v == nil then v = 1 end
			DebugLog("[BunkerBuster] server.getModeStates responding (persisted marker) owner=" .. tostring(owner) .. " mode=" .. tostring(i) .. " value=" .. tostring(v))
		else
			DebugLog("[BunkerBuster] server.getModeStates no marker for mode=" .. tostring(i) .. " (read=" .. tostring(v) .. "); returning default enabled")
			v = 1
		end
		ClientCall(owner, "client.onModeEnabledUpdated", i, v)
	end
	for i = 1, #PROP_SETTINGS do
		ClientCall(owner, "client.onPropEnabledUpdated", i, getPropEnabledStateFromRegistry(i))
	end
end

-- Verification helper: check that the atomic string and file fallback exist after a short delay
function server.verifySettingsPersisted()
	local s_mod = GetString("savegame.mod.bunkerbuster.settings.v1")
	local s_legacy = GetString("bunkerbuster.settings.v1")
	DebugPrint("[BunkerBuster] server.verifySettingsPersisted savegame.mod = " .. tostring(s_mod) .. ", legacy = " .. tostring(s_legacy))
	local persisted_flag = GetFloat("savegame.mod.bunkerbuster.persisted")
	DebugPrint("[BunkerBuster] server.verifySettingsPersisted savegame.mod.persisted = " .. tostring(persisted_flag))
	-- File fallback verification disabled: file writes are disabled and environment paths are unreliable.
	DebugPrint("[BunkerBuster] server.verifySettingsPersisted file fallback verification disabled; relying on registry keys only")
end

-- Called when the server is being destroyed (e.g., host returns to main menu)
function server.destroy()
	DebugPrint("[BunkerBuster] server.destroy: queuing shutdown write of settings")
	-- request non-blocking write attempts for a short window to allow registry commit
	server._shutdownWriteRequested = true
	server._shutdownWriteDeadline = GetTime() + 2.0 -- 2s window to retry writes
	-- do an immediate write attempt
	if server and server.writeSettingsAtomic then server.writeSettingsAtomic() end
end

function client.init()
	client.mode = 1
	client.languageCode = "en"
	client.modes = {
		"Bunker Buster Mode",
		"Direct Attack Mode",
		"Cluster Mode",
	}
	client.settingsTab = "core"
	client.settingsScroll = {core = 0, fun = 0, presets = 0}
	client.funSettings = getDefaultFunSettings()
	client.funSettingsDigest = getFunSettingsDigest(client.funSettings)
	client.funPresets = {}
	client.funPresetNames = {}
	client.activePresetRenameSlot = nil
	client.activePresetRenameText = nil
	client.tempFunSettings = nil
	client.queuedNoRoomLocked = false
	client.noRoomNopeUntil = 0
	client.hudOutcomeToasts = {}
	client.lastStrikeRollPlan = nil
	client.rulesBriefUntil = 0
	client.rulesBriefReason = ""
	client.rulesBriefLines = {}
	client.rulesBriefHoldGraceUntil = 0
	client.rulesBriefPauseStart = 0
	client.pendingRulesBriefAt = 0
	client.pendingRulesBriefReason = nil
	client.allowAutoBriefAt = GetTime() + 1.5
	client.localToolVisual = {body = 0, shapes = {}, queued = nil}
	-- local cached mode enabled flags; populated from persisted settings or server broadcast
	client.modeEnabled = {}
	-- Default UI state for mode toggles; authoritative values are requested from the server
	for i=1,#client.modes do
		client.modeEnabled[i] = true
	end
	client.propEnabled = {}
	for i = 1, #PROP_SETTINGS do
		client.propEnabled[i] = (getPropEnabledStateFromRegistry(i) ~= 0)
	end
	client.requestSoundPath = "chopper-sound.ogg"
	client.targetSoundPath = "chopper-start.ogg"
	client.readySoundPath = "chopper-end.ogg"
	client.errorSoundPath = "MOD/errorbeep.ogg"
	client.modeSwitchSoundPath = "MOD/click.ogg"
	client.pendingUiCuePaths = {}
	-- Keep loaded handles as fallback for runtimes where UiSound may be unavailable.
	client.requestSound = LoadSound(client.requestSoundPath)
	client.targetSound = LoadSound(client.targetSoundPath)
	client.readySound = LoadSound(client.readySoundPath)
	client.errorSound = LoadSound(client.errorSoundPath)
	client.modeSwitchSound = LoadSound(client.modeSwitchSoundPath)
	-- effective siren radius is stored in persistent setting (bunkerbuster.sirenDistance)
	local initialSiren = GetFloat("bunkerbuster.sirenDistance")
	-- if key absent (nil) or unset (0) default to 50.0; note: 0 can still be set by host explicitly but we prefer 50 as a safe default on fresh launch
	if initialSiren == nil or initialSiren == 0 then initialSiren = DEFAULT_SIREN_DISTANCE end
	local initialBunkerDelay = GetFloat("bunkerbuster.bunkerDelay")
	local bunkerDelayPersisted = (GetFloat("bunkerbuster.bunkerDelay.persisted") == 1) or (GetFloat("savegame.mod.bunkerbuster.bunkerDelay.persisted") == 1)
	if not bunkerDelayPersisted or initialBunkerDelay == nil or initialBunkerDelay == 0 then initialBunkerDelay = DEFAULT_BUNKER_DELAY end
	initialBunkerDelay = round2(blastClamp(tonumber(initialBunkerDelay) or DEFAULT_BUNKER_DELAY, MIN_BUNKER_DELAY, MAX_BUNKER_DELAY))
	local initialPenaltyCooldown = GetFloat("bunkerbuster.penaltyCooldown")
	local penaltyCooldownPersisted = (GetFloat("bunkerbuster.penaltyCooldown.persisted") == 1) or (GetFloat("savegame.mod.bunkerbuster.penaltyCooldown.persisted") == 1)
	if not penaltyCooldownPersisted or initialPenaltyCooldown == nil then initialPenaltyCooldown = DEFAULT_PENALTY_COOLDOWN end
	initialPenaltyCooldown = blastClamp(math.floor((tonumber(initialPenaltyCooldown) or DEFAULT_PENALTY_COOLDOWN) + 0.5), MIN_PENALTY_COOLDOWN, MAX_PENALTY_COOLDOWN)
	local initialExplosionShakeEnabled = GetFloat("bunkerbuster.explosionShakeEnabled")
	local explosionShakePersisted = (GetFloat("bunkerbuster.explosionShakeEnabled.persisted") == 1) or (GetFloat("savegame.mod.bunkerbuster.explosionShakeEnabled.persisted") == 1)
	if not explosionShakePersisted or initialExplosionShakeEnabled == nil then
		initialExplosionShakeEnabled = DEFAULT_EXPLOSION_SHAKE_ENABLED
	end
	client.activeMarkerLoops = {}
	-- fade-out tracking: owner -> {pos, start, duration}
	client.activeMarkerFades = {}
	-- default fade duration in seconds
	client.markerSirenFadeDuration = 1.0
	client.sirenDistance = blastClamp(tonumber(initialSiren) or DEFAULT_SIREN_DISTANCE, MIN_SIREN_DISTANCE, MAX_SIREN_DISTANCE)
	client.bunkerDelaySetting = initialBunkerDelay
	client.penaltyCooldownSetting = initialPenaltyCooldown
	client.explosionShakeEnabledSetting = (tonumber(initialExplosionShakeEnabled) or DEFAULT_EXPLOSION_SHAKE_ENABLED) ~= 0
	local rawSavedLanguage = GetString(L10N.CLIENT_LANGUAGE_KEY)
	local savedLanguageText = tostring(rawSavedLanguage or "")
	if savedLanguageText == "" then
		local detectedLanguage, detectedNow = getTeardownLanguageCode()
		applyClientLanguage(detectedLanguage, true)
		client.pendingLanguageAutoDetect = not detectedNow
		if detectedNow then
			SetString(L10N.CLIENT_LANGUAGE_KEY, detectedLanguage, true)
		end
	else
		local savedLanguage = normalizeLanguageCode(rawSavedLanguage)
		applyClientLanguage(savedLanguage, true)
		client.pendingLanguageAutoDetect = false
		if string.lower(savedLanguageText) ~= savedLanguage then
			SetString(L10N.CLIENT_LANGUAGE_KEY, savedLanguage, true)
		end
	end
	client.firetime = 0
	client.fired = false
	client.pendingPostStrikeCueAt = 0
	client.activeLaunchMode = 0
	client.queued = false
	client.queuedMode = nil
	client.queuetime = 0
	client.queuedMarkers = {} -- maps playerId -> vec position for queued strikes
	client.queuedMarkerColors = {} -- maps playerId -> {r,g,b}
	client.queuedTarget = nil -- local authoritative position for our own queued strike (static)
	client.reacquireCooldown = 0 -- prevent immediate re-acquire after abort/clear
	client.penaltyCooldownUntil = 0 -- non-zero when abort penalty cooldown is active
	client.cinematicBlastLights = {}
	client.cinematicBlastPulses = {}
	client.baseBloom = nil
	client.currentBloom = nil
	client.blastFxDirty = false

	-- Request authoritative mode-enabled states from the server so we reflect what the server has persisted
	-- (avoid force-writing server state on startup to prevent accidental overwrites when startup ordering differs).
	ServerCall("server.getModeStates", {owner = GetLocalPlayer()})
	ServerCall("server.getFunSettings", {owner = GetLocalPlayer()})
	ServerCall("server.getPendingMarkers", {owner = GetLocalPlayer()})
	local initialLoopDistance = getMarkerSirenEngineDistance(client.sirenDistance)
	if initialLoopDistance > 0 then
		client.markerSirenLoop = LoadLoop("MOD/markersiren.ogg", initialLoopDistance)
	else
		client.markerSirenLoop = nil
	end
	client.defaultFOV = GetInt("options.gfx.fov")
	client.fov = client.defaultFOV

	-- client cooldown / state
	local okBloom, bloomVal = pcall(function() return GetPostProcessingProperty("bloom") end)
	if okBloom and type(bloomVal) == "number" then
		client.baseBloom = bloomVal
		client.currentBloom = bloomVal
	end
	client.showCooldownMenu = false -- settings UI visibility

	-- compatibility aliases for legacy code using globals
	DefaultFOV = client.defaultFOV
	fov = client.fov
	mode = client.mode
	modes = client.modes
	ready = true
end

local function queueUiCuePath(path)
	if not path or path == "" then
		return false
	end
	client.pendingUiCuePaths = client.pendingUiCuePaths or {}
	client.pendingUiCuePaths[#client.pendingUiCuePaths + 1] = path
	return true
end

local function flushUiCueQueue()
	local queue = client.pendingUiCuePaths
	if not queue or #queue == 0 then
		return
	end

	for i = 1, #queue do
		local path = queue[i]
		if path and path ~= "" then
			pcall(function()
				UiSound(path)
			end)
		end
	end

	client.pendingUiCuePaths = {}
end

local function playCue(handle, path)
	-- UI cues should be non-positional and follow listener/camera.
	if queueUiCuePath(path) then
		return true
	end

	-- Fallback only if a path is unavailable for some reason.
	if type(handle) == "number" and handle > 0 then
		return pcall(function()
			PlaySound(handle)
		end)
	end

	return false
end

local function playRequestCue()
	return playCue(client.requestSound, client.requestSoundPath)
end

local function playTargetCue()
	return playCue(client.targetSound, client.targetSoundPath)
end

local function playReadyCue()
	local ok = playCue(client.readySound, client.readySoundPath)
	if ok then
		return true
	end

	-- Fallback when ready cue isn't available.
	return playCue(client.targetSound, client.targetSoundPath)
end

local function playErrorCue()
	return playCue(client.errorSound, client.errorSoundPath)
end

local function playModeSwitchCue()
	return playCue(client.modeSwitchSound, client.modeSwitchSoundPath)
end

local function setPendingPostStrikeCueAt(value)
	client.pendingPostStrikeCueAt = tonumber(value) or 0
end

local function updatePostStrikeCueScheduler()
	local now = GetTime()
	if client._postStrikeCueSchedulerAt == now then
		return
	end
	client._postStrikeCueSchedulerAt = now
	local dueAt = tonumber(client.pendingPostStrikeCueAt) or 0
	if dueAt <= 0 or now < dueAt then
		return
	end

	local played = playReadyCue()
	if played then
		setPendingPostStrikeCueAt(0)
	else
		-- Retry shortly instead of dropping the cue.
		setPendingPostStrikeCueAt(now + 0.25)
	end
end

local function completeStrikeAndScheduleCue(delaySeconds)
	local d = tonumber(delaySeconds) or POST_STRIKE_CUE_DELAY
	if d < 0 then d = 0 end
	client.firetime = 0
	client.fired = false
	client.activeLaunchMode = 0
	client.queuedMode = nil
	ready = true
	setPendingPostStrikeCueAt(GetTime() + d)
	client.activeTarget = nil
	client.activeExpiry = nil
end

local function pushHudOutcomeToast(text, color, duration)
	local msg = tostring(text or "")
	if msg == "" then
		return
	end
	client.hudOutcomeToasts = client.hudOutcomeToasts or {}
	if #client.hudOutcomeToasts >= HUD_OUTCOME_TOAST_MAX then
		table.remove(client.hudOutcomeToasts, 1)
	end
	local rgba = color or {1.0, 0.92, 0.72, 1.0}
	client.hudOutcomeToasts[#client.hudOutcomeToasts + 1] = {
		text = msg,
		color = {rgba[1] or 1, rgba[2] or 1, rgba[3] or 1, rgba[4] or 1},
		expires = GetTime() + (tonumber(duration) or HUD_OUTCOME_TOAST_DURATION)
	}
end

local function purgeHudOutcomeToasts()
	local items = client.hudOutcomeToasts
	if not items then
		return
	end
	local now = GetTime()
	for i = #items, 1, -1 do
		if now >= (tonumber(items[i].expires) or 0) then
			table.remove(items, i)
		end
	end
end

local function getClientModeCooldown(modeIndex)
	local modeCd = shared and shared.cooldownsByMode and shared.cooldownsByMode[modeIndex]
	if modeCd == nil then
		modeCd = GetFloat("bunkerbuster.cooldown.mode" .. tostring(modeIndex))
	end
	if modeCd == nil then
		modeCd = shared and shared.cooldown
	end
	if modeCd == nil then
		modeCd = GetFloat("bunkerbuster.cooldown")
	end
	return tonumber(modeCd) or 10
end

local function getBriefModeCooldown(modeIndex)
	local modeCd = getClientModeCooldown(modeIndex)
	return tonumber(modeCd) or 10
end

local function getBriefCoreLines()
	local lines = {}
	local cd1 = getBriefModeCooldown(1)
	local cd2 = getBriefModeCooldown(2)
	local cd3 = getBriefModeCooldown(3)
	lines[#lines + 1] = string.format("%s: %s", getModeHudName(1), formatLocalizedShortSeconds(string.format("%.0f", cd1)))
	lines[#lines + 1] = string.format("%s: %s", getModeHudName(2), formatLocalizedShortSeconds(string.format("%.0f", cd2)))
	lines[#lines + 1] = string.format("%s: %s", getModeHudName(3), formatLocalizedShortSeconds(string.format("%.0f", cd3)))

	local penalty = blastClamp(
		math.floor((tonumber(client.penaltyCooldownSetting) or DEFAULT_PENALTY_COOLDOWN) + 0.5),
		MIN_PENALTY_COOLDOWN,
		MAX_PENALTY_COOLDOWN
	)
	local bunkerDelay = round2(blastClamp(tonumber(client.bunkerDelaySetting) or DEFAULT_BUNKER_DELAY, MIN_BUNKER_DELAY, MAX_BUNKER_DELAY))
	lines[#lines + 1] = string.format(
		"%s: %s | %s: %s",
		tr("label_penalty_cooldown", "Penalty cooldown"),
		formatLocalizedShortSeconds(tostring(penalty)),
		tr("label_bunker_delay", "Bunker Buster missile delay"),
		formatLocalizedShortSeconds(string.format("%.2f", bunkerDelay))
	)

	local siren = round2(blastClamp(tonumber(client.sirenDistance) or DEFAULT_SIREN_DISTANCE, MIN_SIREN_DISTANCE, MAX_SIREN_DISTANCE))
	local shakeOn = (client.explosionShakeEnabledSetting ~= false)
	lines[#lines + 1] = string.format(
		"%s: %s | %s: %s",
		tr("label_marker_siren_distance", "Marker siren distance"),
		formatLocalizedShortMeters(string.format("%.0f", siren)),
		tr("label_explosion_camera_shake", "Explosion camera shake"),
		shakeOn and tr("state_enabled", "Enabled") or tr("state_disabled", "Disabled")
	)

	local disabledModes = {}
	for i = 1, 3 do
		local enabled = true
		if client.modeEnabled and client.modeEnabled[i] ~= nil then
			enabled = client.modeEnabled[i]
		end
		if not enabled then
			local modeLabel = getModeHudName(i)
			modeLabel = string.gsub(modeLabel, " Mode$", "")
			disabledModes[#disabledModes + 1] = modeLabel
		end
	end
	if #disabledModes > 0 then
		lines[#lines + 1] = string.format(
			"%s: %s - %s",
			tr("section_mode_availability", "Mode availability"),
			tr("state_disabled", "Disabled"),
			table.concat(disabledModes, ", ")
		)
	end
	local disabledProps = {}
	for i = 1, #PROP_SETTINGS do
		local enabled = true
		if client.propEnabled and client.propEnabled[i] ~= nil then
			enabled = client.propEnabled[i]
		end
		if not enabled then
			disabledProps[#disabledProps + 1] = tr(PROP_SETTINGS[i].labelKey, PROP_SETTINGS[i].label)
		end
	end
	if #disabledProps > 0 then
		lines[#lines + 1] = string.format(
			"%s: %s - %s",
			tr("section_prop_availability", "Prop arming"),
			tr("state_prop_safe", "Safe"),
			table.concat(disabledProps, ", ")
		)
	end
	return lines
end

local function buildRulesBriefLinesForCurrentSettings(showAll)
	local lines = {}
	local fullLines = {}
	local coreLines = getBriefCoreLines()
	for i = 1, #coreLines do
		fullLines[#fullLines + 1] = coreLines[i]
	end

	local chips = buildActiveRuleChips(client.funSettings)
	if #chips == 0 then
		fullLines[#fullLines + 1] = string.format("%s: %s", tr("tab_fun", "Extra Fun"), tr("state_disabled", "Disabled"))
	else
		for i = 1, #chips do
			fullLines[#fullLines + 1] = chips[i]
		end
	end

	local maxLines = showAll and #fullLines or HUD_RULE_BRIEF_MAX_LINES
	for i = 1, #fullLines do
		if i > maxLines then
			lines[#lines + 1] = tr("brief_more_rules", "+{count} more - Hold P for full rules", {count = (#fullLines - maxLines)})
			break
		end
		lines[#lines + 1] = fullLines[i]
	end
	return lines
end

local function triggerRulesBrief(reason, duration)
	client.rulesBriefReason = HUD_RULE_BRIEF_REASON
	client.rulesBriefLines = buildRulesBriefLinesForCurrentSettings(false)
	client.rulesBriefUntil = GetTime() + (tonumber(duration) or HUD_RULE_BRIEF_DURATION)
	client.rulesBriefHoldGraceUntil = 0
	client.rulesBriefPauseStart = 0
end

local function scheduleRulesBrief(reason)
	local now = GetTime()
	if now < (tonumber(client.allowAutoBriefAt) or 0) then
		return
	end
	local pendingAt = now + 0.20
	client.pendingRulesBriefAt = math.max(tonumber(client.pendingRulesBriefAt) or 0, pendingAt)
	client.pendingRulesBriefReason = HUD_RULE_BRIEF_REASON
end

function client.notify(msg)
	DebugPrint("[BunkerBuster] " .. tostring(msg))
end

-- Apply a new siren radius locally: unload previous loop and (re)load with internal engine distance.
function client.setSirenDistance(value)
	value = blastClamp(tonumber(value) or 0, MIN_SIREN_DISTANCE, MAX_SIREN_DISTANCE)
	client._markerSirenFrameState = nil
	client._markerSirenLoopFrameAt = nil
	-- stop immediate loops and start fades if disabling
	if value == 0 then
		-- begin fade-out for any active loops and clear active loops
		client.activeMarkerFades = client.activeMarkerFades or {}
		if client.activeMarkerLoops then
			for owner, pos in pairs(client.activeMarkerLoops) do
				client.activeMarkerFades[owner] = { pos = pos, start = GetTime(), duration = client.markerSirenFadeDuration or 1.0 }
			end
			client.activeMarkerLoops = {}
		end
	end
	-- unload existing loop handle
	if client.markerSirenLoop then
		UnloadLoop(client.markerSirenLoop)
		client.markerSirenLoop = nil
	end
	-- load new loop if asked for
	if value and value > 0 then
		local loopDistance = getMarkerSirenEngineDistance(value)
		client.markerSirenLoop = LoadLoop("MOD/markersiren.ogg", loopDistance)
	end
	client.sirenDistance = value
end

function client.onSirenDistanceUpdated(value)
	client.setSirenDistance(value)
	if client.showCooldownMenu and client.tempSirenDistance ~= nil then
		client.tempSirenDistance = blastClamp(tonumber(value) or DEFAULT_SIREN_DISTANCE, MIN_SIREN_DISTANCE, MAX_SIREN_DISTANCE)
	end
	scheduleRulesBrief()
	client.notify("Siren distance set to " .. tostring(value) .. " m")
end

function client.onBunkerDelayUpdated(value)
	local v = round2(blastClamp(tonumber(value) or DEFAULT_BUNKER_DELAY, MIN_BUNKER_DELAY, MAX_BUNKER_DELAY))
	client.bunkerDelaySetting = v
	if client.showCooldownMenu and client.tempBunkerDelay ~= nil then
		client.tempBunkerDelay = v
	end
	scheduleRulesBrief()
end

function client.onPenaltyCooldownUpdated(value)
	local v = blastClamp(math.floor((tonumber(value) or DEFAULT_PENALTY_COOLDOWN) + 0.5), MIN_PENALTY_COOLDOWN, MAX_PENALTY_COOLDOWN)
	client.penaltyCooldownSetting = v
	if client.showCooldownMenu and client.tempPenaltyCooldown ~= nil then
		client.tempPenaltyCooldown = v
	end
	scheduleRulesBrief()
end

function client.onExplosionShakeEnabledUpdated(value)
	local enabled = (tonumber(value) or DEFAULT_EXPLOSION_SHAKE_ENABLED) ~= 0
	client.explosionShakeEnabledSetting = enabled
	if client.showCooldownMenu and client.tempExplosionShakeEnabled ~= nil then
		client.tempExplosionShakeEnabled = enabled
	end
	scheduleRulesBrief()
end

function client.onFunSettingsUpdated(values)
	local normalized = normalizeFunSettings(values)
	local oldDigest = client.funSettingsDigest
	local newDigest = getFunSettingsDigest(normalized)
	client.funSettings = normalized
	client.funSettingsDigest = newDigest
	if oldDigest and oldDigest ~= newDigest then
		scheduleRulesBrief()
	end
	if client.showCooldownMenu then
		client.tempFunSettings = shallowCopyTable(client.funSettings)
	end
end

function client.onFunPresetsUpdated(presets)
	client.funPresets = {}
	if type(presets) ~= "table" then
		return
	end
	for slot = 1, FUN_PRESET_SLOT_COUNT do
		if type(presets[slot]) == "table" then
			local normalized = normalizeFunPresetSlot(presets[slot])
			if normalized then
				client.funPresets[slot] = normalized
			end
		end
	end
end

function client.onFunPresetNamesUpdated(names)
	client.funPresetNames = {}
	if type(names) ~= "table" then
		return
	end
	for slot = 1, FUN_PRESET_SLOT_COUNT do
		local name = sanitizeFunPresetName(names[slot])
		if name then
			client.funPresetNames[slot] = name
		end
	end
end

function client.onModeEnabledUpdated(modeIndex, value)
	modeIndex = tonumber(modeIndex) or 1
	local v = tonumber(value) or 0
	client.modeEnabled = client.modeEnabled or {}
	client.modeEnabled[modeIndex] = (v ~= 0)
	-- keep UI staging consistent
	if client.showCooldownMenu and client.tempModeEnabled then
		client.tempModeEnabled[modeIndex] = client.modeEnabled[modeIndex]
	end
	-- if the host enabled this mode, clear any persistent disabled HUD marker
	if client.modeDisabledPersist and client.modeDisabledPersist == modeIndex and client.modeEnabled[modeIndex] == true then
		client.modeDisabledPersist = nil
	end
	-- if the host disabled this mode and it's currently selected locally, set persistent marker
	if client.modeEnabled[modeIndex] == false and mode == modeIndex then
		client.modeDisabledPersist = modeIndex
	end
	scheduleRulesBrief()
end

function client.onPropEnabledUpdated(propIndex, value)
	propIndex = tonumber(propIndex) or 1
	local v = tonumber(value) or 0
	client.propEnabled = client.propEnabled or {}
	client.propEnabled[propIndex] = (v ~= 0)
	if client.showCooldownMenu and client.tempPropEnabled then
		client.tempPropEnabled[propIndex] = client.propEnabled[propIndex]
	end
	scheduleRulesBrief()
end

function client.destroy()
	if client.blastFxDirty and client.baseBloom ~= nil then
		pcall(function() SetPostProcessingProperty("bloom", client.baseBloom) end)
		client.currentBloom = client.baseBloom
		client.blastFxDirty = false
	end
end

function client.onQueued(pos, queuedMode, noRoomLocked)
	client.queuedMarkers = client.queuedMarkers or {}
	client.queued = true
	client.queuetime = GetTime()
	client.queuedTarget = pos
	client.queuedNoRoomLocked = (tonumber(noRoomLocked) or 0) ~= 0
	client.noRoomNopeUntil = 0
	if queuedMode ~= nil then
		client.queuedMode = tonumber(queuedMode) or client.queuedMode
	end
	client.queuedMarkers[getLocalPlayerId()] = pos
	DebugPrint("[BunkerBuster] Queued at " .. (pos and VecStr(pos) or "nil"))
	-- Avoid double playback for remote clients:
	-- confirmation cue is already played on local confirm input path.
end

function client.onLaunched(launchMode)
	local localPlayerId = getLocalPlayerId()
	client.firetime = GetTime()
	client.fired = true
	client.activeLaunchMode = tonumber(launchMode) or client.queuedMode or mode or 0
	client.queued = false
	client.queuedNoRoomLocked = false
	client.noRoomNopeUntil = 0
	-- preserve the last queued target as activeTarget so we can keep alerts while missile is in-flight
	client.activeTarget = client.queuedTarget
	-- set a reasonable expiry for the active target (seconds); clear after this time if no other signal
	client.activeExpiry = GetTime() + 40
	-- clear our local queued & requested target
	client.queuedTarget = nil
	client.queuedMode = nil
	client.queuedMarkers[localPlayerId] = nil
	if client.queuedMarkerColors then client.queuedMarkerColors[localPlayerId] = nil end
	requested = false
	client.requestedTarget = nil
	DebugPrint("[BunkerBuster] Launched (activeTarget stored)")
end

function client.onStrikeCompleted(eventMode)
	completeStrikeAndScheduleCue(POST_STRIKE_CUE_DELAY)
end

function client.enqueueCinematicBlast(pos, scale)
	if not pos then
		return
	end
	client.cinematicBlastLights = client.cinematicBlastLights or {}
	client.cinematicBlastPulses = client.cinematicBlastPulses or {}
	scale = tonumber(scale) or 1.0
	if scale <= 0 then
		scale = 1.0
	end
	client.cinematicBlastLights[#client.cinematicBlastLights + 1] = {
		pos = Vec(pos[1], pos[2], pos[3]),
		time = 0,
		duration = BLAST_FX.lightDuration,
		peak = BLAST_FX.lightPeak * scale,
		seed = math.random() * 10000,
		flicker = 1.0,
		occlusionTimer = 0,
		viewAttenuation = 1.0,
		viewOcclusion = 1.0,
		bounceTimer = 0,
		bounceHits = {}
	}
	client.cinematicBlastPulses[#client.cinematicBlastPulses + 1] = {
		time = 0,
		duration = BLAST_FX.bloomPulseDuration,
		strength = scale
	}
end

function client.onStrikeRollPlan(summary)
	if type(summary) ~= "table" then
		return
	end
	client.lastStrikeRollPlan = summary
	if summary.noRoomForErrorLocked ~= nil then
		client.queuedNoRoomLocked = (tonumber(summary.noRoomForErrorLocked) or 0) ~= 0
	end

	local requestedMode = tonumber(summary.requestedMode) or mode or 1
	local primaryMode = tonumber(summary.primaryMode) or requestedMode
	local modeChanged = (tonumber(summary.randomModeApplied) or 0) ~= 0 and primaryMode ~= requestedMode
	local launchDelay = tonumber(summary.launchDelay) or 4.0
	local scatterApplied = (tonumber(summary.scatterApplied) or 0) ~= 0
	local scatterDistance = tonumber(summary.scatterDistance) or 0
	local extraLaunches = math.floor(tonumber(summary.extraLaunches) or 0)
	local bunkerShift = tonumber(summary.bunkerDelayShift) or 0
	local clusterDisp = tonumber(summary.clusterDispersionMul) or 1.0
	local clusterFuse = tonumber(summary.clusterFuseMul) or 1.0

	if (tonumber(summary.randomLaunchDelayApplied) or 0) ~= 0 then
		pushHudOutcomeToast(tr("toast_launch_delay_roll", "Launch delay roll: {seconds}s", {
			seconds = string.format("%.2f", launchDelay),
			secondsText = formatLocalizedShortSeconds(string.format("%.2f", launchDelay))
		}), {1.0, 0.92, 0.64, 1.0}, 3.2)
	end
	if modeChanged then
		pushHudOutcomeToast(tr("toast_random_mode", "Random mode -> {mode}", {mode = getModeHudName(primaryMode)}), {0.72, 0.96, 1.0, 1.0}, 3.6)
	end
	if scatterApplied and scatterDistance > 0 then
		pushHudOutcomeToast(tr("toast_scatter_offset", "Scatter offset: +{distance}m", {
			distance = string.format("%.1f", scatterDistance),
			distanceText = formatLocalizedShortMeters(string.format("%.1f", scatterDistance))
		}), {1.0, 0.85, 0.55, 1.0}, 3.4)
	end
	if extraLaunches > 0 then
		pushHudOutcomeToast(tr("toast_multi_launch", "Multi-launch: +{count} extra strike(s)", {count = tostring(extraLaunches)}), {1.0, 0.78, 0.52, 1.0}, 3.8)
	end
	if math.abs(bunkerShift) >= 0.01 then
		pushHudOutcomeToast(tr("toast_bunker_shift", "Bunker delay shift: {shift}s", {
			shift = string.format("%+0.2f", bunkerShift),
			shiftSeconds = formatLocalizedShortSeconds(string.format("%+0.2f", bunkerShift))
		}), {1.0, 0.78, 0.52, 1.0}, 3.4)
	end
	if primaryMode == 3 then
		if math.abs(clusterDisp - 1.0) > 0.01 then
			pushHudOutcomeToast(tr("toast_cluster_dispersion_roll", "Cluster dispersion roll: x{value}", {value = string.format("%.2f", clusterDisp)}), {0.74, 0.92, 1.0, 1.0}, 3.4)
		end
		if math.abs(clusterFuse - 1.0) > 0.01 then
			pushHudOutcomeToast(tr("toast_cluster_fuse_roll", "Cluster fuse roll: x{value}", {value = string.format("%.2f", clusterFuse)}), {0.74, 0.92, 1.0, 1.0}, 3.4)
		end
	end
end

function client.onStrikeCooldownVarianceRolled(payload)
	if type(payload) ~= "table" then
		return
	end
	local base = tonumber(payload.base) or 0
	local final = tonumber(payload.final) or 0
	local mult = tonumber(payload.mult) or 1.0
	pushHudOutcomeToast(
		tr("toast_cooldown_roll", "Cooldown roll: {base}s -> {final}s (x{mult})", {
			base = string.format("%.1f", base),
			final = string.format("%.1f", final),
			baseSeconds = formatLocalizedShortSeconds(string.format("%.1f", base)),
			finalSeconds = formatLocalizedShortSeconds(string.format("%.1f", final)),
			mult = string.format("%.2f", mult)
		}),
		{1.0, 0.78, 0.52, 1.0},
		4.0
	)
end

function client.onCooldownStart(seconds)
	-- seconds: number of seconds the cooldown lasts
	local s = tonumber(seconds) or 0
	if s > 0 then
		client.reacquireCooldown = GetTime() + s
		client.penaltyCooldownUntil = 0
		client.notify(tr("hud_reloading", "RELOADING: {seconds}", {seconds = formatLocalizedShortSeconds(tostring(s))}))
	end
end

function client.onCooldownUpdated(modeOrSeconds, maybeSeconds)
	-- update cooldown values on clients. If two args are provided it's (mode, seconds), otherwise legacy single seconds.
	if maybeSeconds ~= nil then
		local mode = tonumber(modeOrSeconds) or 1
		local s = tonumber(maybeSeconds) or 0
		shared.cooldownsByMode = shared.cooldownsByMode or {}
		shared.cooldownsByMode[mode] = s
		if client.showCooldownMenu and client.tempCooldowns then
			client.tempCooldowns[mode] = s
		end
		scheduleRulesBrief()
		client.notify("Reload time for " .. (client.modes[mode] or ("Mode "..mode)) .. " set to " .. tostring(s) .. "s")
	else
		local s = tonumber(modeOrSeconds) or 0
		shared.cooldown = s
		if client.showCooldownMenu and client.tempCooldowns then
			for i = 1, #client.modes do
				client.tempCooldowns[i] = s
			end
		end
		scheduleRulesBrief()
		client.notify("Reload time set to " .. tostring(s) .. "s")
	end
end

function client.showQueuedMarker(a,b)
	-- accepts either (playerId, pos) or single table {owner=..., pos=...}
	local owner, pos
	local showMarker = true
	local playAudio = true
	local markerColor = nil
	if type(a) == "table" then
		owner = a.owner
		pos = a.pos
		if a.showMarker ~= nil then showMarker = (tonumber(a.showMarker) or 0) ~= 0 end
		if a.playAudio ~= nil then playAudio = (tonumber(a.playAudio) or 0) ~= 0 end
		local r = tonumber(a.markerR)
		local g = tonumber(a.markerG)
		local bcol = tonumber(a.markerB)
		if r and g and bcol then
			markerColor = {blastClamp(r, 0, 1), blastClamp(g, 0, 1), blastClamp(bcol, 0, 1)}
		end
	else
		owner = a
		pos = b
	end
	owner = normalizePlayerId(owner)
	if not owner or not pos then return end
	client.queuedMarkers = client.queuedMarkers or {}
	client.queuedMarkerColors = client.queuedMarkerColors or {}
	if showMarker then
		client.queuedMarkers[owner] = pos
		client.queuedMarkerColors[owner] = markerColor
	else
		client.queuedMarkers[owner] = nil
		client.queuedMarkerColors[owner] = nil
	end
	-- start loop for this marker so players nearby hear the siren while marker exists
	if client.markerSirenLoop and pos then
		client.activeMarkerLoops = client.activeMarkerLoops or {}
		if playAudio and (tonumber(client.sirenDistance) or 0) > 0 then
			client.activeMarkerLoops[owner] = pos
			-- cancel any fade-out in progress for this owner
			if client.activeMarkerFades then client.activeMarkerFades[owner] = nil end
			-- play once immediately; tick will continue playing each frame
			local immediateVol = getMarkerSirenSpatialVolume(pos, 1.0)
			if immediateVol > 0.001 then
				PlayLoop(client.markerSirenLoop, pos, immediateVol)
			end
		else
			client.activeMarkerLoops[owner] = nil
		end
	end
end

function client.clearQueuedMarker(a)
	local owner = a
	local cooldown = nil
	local isPenalty = false
	if type(a) == "table" then
		owner = a.owner
		cooldown = a.cooldown
		isPenalty = (a.penalty == true)
	end
	owner = normalizePlayerId(owner)
	if not owner then return end
	client.queuedMarkers = client.queuedMarkers or {}
	local hadActiveLoop = client.activeMarkerLoops and client.activeMarkerLoops[owner]
	local hadActiveFade = client.activeMarkerFades and client.activeMarkerFades[owner]
	-- capture position (if any) then clear queued marker
	local pos = client.queuedMarkers[owner] or hadActiveLoop
	client.queuedMarkers[owner] = nil
	if client.queuedMarkerColors then
		client.queuedMarkerColors[owner] = nil
	end
	-- remove immediate active loop entry if present
	if client.activeMarkerLoops and client.activeMarkerLoops[owner] then client.activeMarkerLoops[owner] = nil end
	-- only fade out marker audio if this client was already playing or fading it
	if hadActiveLoop or hadActiveFade then
		client.activeMarkerFades = client.activeMarkerFades or {}
		local fadeDur = client.markerSirenFadeDuration or 1.0
		client.activeMarkerFades[owner] = {pos = pos, start = GetTime(), duration = fadeDur}
	elseif client.activeMarkerFades then
		client.activeMarkerFades[owner] = nil
	end
	if owner == getLocalPlayerId() then
		client.queuedTarget = nil
		client.queued = false
		client.queuedMode = nil
		requested = false -- ensure we don't auto re-acquire
		client.requestedTarget = nil
		local cd = tonumber(cooldown) or 10
		client.reacquireCooldown = GetTime() + cd -- short cooldown before we accept a new requested target
		if isPenalty then
			client.penaltyCooldownUntil = client.reacquireCooldown
		else
			client.penaltyCooldownUntil = 0
		end
	end
end

function client.onAbort()
	local localPlayerId = getLocalPlayerId()
	client.queued = false
	client.queuedNoRoomLocked = false
	client.noRoomNopeUntil = 0
	client.queuedTarget = nil
	client.queuedMode = nil
	client.queuedMarkers[localPlayerId] = nil
	if client.queuedMarkerColors then client.queuedMarkerColors[localPlayerId] = nil end
	-- clear active in-flight target as we aborted
	client.activeTarget = nil
	client.activeExpiry = nil
	-- clear any requested state
	requested = false
	client.requestedTarget = nil
	DebugPrint("[BunkerBuster] Aborted")
	playRequestCue()
end

function client.onError(msg)
	local msgText = string.lower(tostring(msg or ""))
	local keepQueued = string.find(msgText, "no room for error", 1, true) ~= nil
	if not keepQueued then
		local localPlayerId = getLocalPlayerId()
		client.queued = false
		client.queuedNoRoomLocked = false
		client.queuedTarget = nil
		client.queuedMode = nil
		client.queuedMarkers[localPlayerId] = nil
		if client.queuedMarkerColors then client.queuedMarkerColors[localPlayerId] = nil end
		-- clear any in-flight active target
		client.activeTarget = nil
		client.activeExpiry = nil
	end
	DebugPrint("[BunkerBuster] Error: " .. tostring(msg))
	playErrorCue()
end

local function playMarkerSirenLoopsFrame()
	if not client.markerSirenLoop then
		return
	end
	local frameState = getMarkerSirenFrameState()
	local frameNow = frameState.at or GetTime()
	if client._markerSirenLoopFrameAt == frameNow then
		return
	end
	client._markerSirenLoopFrameAt = frameNow
	if (frameState.radius or 0) <= 0 then
		return
	end

	-- Active marker loops use distance-aware volume based on configured effective radius.
	local activeMarkerLoops = client.activeMarkerLoops
	if activeMarkerLoops then
		for owner, pos in pairs(activeMarkerLoops) do
			if pos then
				local vol = getMarkerSirenSpatialVolume(pos, 1.0, frameState)
				if vol > 0.001 then
					PlayLoop(client.markerSirenLoop, pos, vol)
				end
			end
		end
	end

	-- Fading marker loops preserve the same spatial model and apply fade multiplier on top.
	local activeMarkerFades = client.activeMarkerFades
	if activeMarkerFades then
		for owner, info in pairs(activeMarkerFades) do
			local pos = info.pos or client.queuedMarkers[owner]
			local elapsed = frameNow - (info.start or 0)
			local dur = info.duration or client.markerSirenFadeDuration or 1.0
			local t = elapsed / dur
			if t >= 1.0 then
				activeMarkerFades[owner] = nil
			else
				local fadeMul = math.max(0, 1.0 - t)
				local vol = getMarkerSirenSpatialVolume(pos, fadeMul, frameState)
				if vol > 0.001 then
					PlayLoop(client.markerSirenLoop, pos, vol)
				end
			end
		end
	end
end

local function updateCinematicBlastLights(dt)
	local lights = client.cinematicBlastLights
	if not lights or #lights == 0 or not dt then
		return
	end

	local viewerPos = getBlastViewerPos()

	for i = #lights, 1, -1 do
		local e = lights[i]
		e.time = e.time + dt
		if e.time >= e.duration then
			table.remove(lights, i)
		else
			local seed = e.seed or 0.0
			e.occlusionTimer = (e.occlusionTimer or 0) + dt
			if e.occlusionTimer >= BLAST_FX.occlusionInterval then
				e.occlusionTimer = e.occlusionTimer - BLAST_FX.occlusionInterval
				e.viewAttenuation = getBlastViewerAttenuation(e.pos, viewerPos)
				e.viewOcclusion = getBlastViewerOcclusion(e.pos, viewerPos)
			end
			local viewFactor = (e.viewAttenuation or 1.0) * (e.viewOcclusion or 1.0)

			-- Three-stage cinematic rig: white-hot flash, orange fireball, amber fill.
			local flashW = math.exp(-e.time * 18.0)
			local fireRise = 1 - math.exp(-e.time * 46.0)
			local fireW = fireRise * math.exp(-e.time * 3.2)
			local amberRise = 1 - math.exp(-e.time * 11.0)
			local amberW = amberRise * math.exp(-e.time * 1.25)

			-- Irregular turbulent flicker (noise-based), damped over time.
			local flickerTarget = 0.88 + 0.24 * (0.55 * blastNoise(seed, e.time * 18.0) + 0.45 * blastNoise(seed + 3.7, e.time * 34.0))
			e.flicker = e.flicker or flickerTarget
			e.flicker = e.flicker + (flickerTarget - e.flicker) * math.min(1, dt * 14.0)
			local flicker = e.flicker

			local flashViewFactor = 0.58 + 0.42 * viewFactor
			local flashStrength = e.peak * 4.40 * flashW * flashViewFactor
			local fireStrength = e.peak * 0.90 * fireW * flicker * viewFactor
			local amberStrength = e.peak * 0.56 * amberW * (0.92 + 0.08 * flicker) * viewFactor
			local t = math.min(1, e.time / e.duration)
			local endFade = 1.0
			if t > 0.68 then
				local et = (t - 0.68) / 0.32
				if et > 1 then et = 1 end
				local et2 = et * et
				local et3 = et2 * et
				local smoother = et3 * (et * (et * 6 - 15) + 10)
				endFade = 1 - smoother
			end
			flashStrength = flashStrength * endFade
			fireStrength = fireStrength * endFade
			amberStrength = amberStrength * endFade

			if (flashStrength + fireStrength + amberStrength) < 0.004 then
				table.remove(lights, i)
			else
				PointLight(e.pos, 5.4, 4.8, 3.8, flashStrength)
				PointLight(e.pos, 2.0, 0.92, 0.23, fireStrength)

				local fillPos = VecAdd(e.pos, Vec(0, 1.2, 0))
				if viewerPos then
					local toViewer = VecSub(viewerPos, e.pos)
					local d = VecLength(toViewer)
					if d > 0.1 then
						fillPos = VecAdd(fillPos, VecScale(toViewer, 0.65 / d))
					end
				end
				PointLight(fillPos, 1.10, 0.45, 0.14, amberStrength)

				-- Bounce light probes to illuminate nearby facades naturally.
				e.bounceTimer = (e.bounceTimer or 0) + dt
				if e.bounceTimer >= BLAST_FX.bounceProbeInterval then
					e.bounceTimer = e.bounceTimer - BLAST_FX.bounceProbeInterval
					e.bounceHits = {}
					local probeRange = BLAST_FX.bounceProbeRange
					for p = 1, BLAST_FX.bounceProbeCount do
						local yaw = ((p / BLAST_FX.bounceProbeCount) * 6.28318) + seed + e.time * 1.7
						local yNoise = (blastNoise(seed + p * 5.19, e.time * 7.1 + p) - 0.5) * 0.9
						local y = blastClamp(0.15 + yNoise, -0.85, 0.95)
						local radial = math.sqrt(math.max(0.01, 1 - y * y))
						local dir = VecNormalize(Vec(math.cos(yaw) * radial, y, math.sin(yaw) * radial))
						local hit, hdist, hnormal = QueryRaycast(e.pos, dir, probeRange, 0, true)
						if hit and hnormal then
							local hitPos = VecAdd(e.pos, VecScale(dir, hdist))
							local strength = 1 - (hdist / probeRange)
							e.bounceHits[#e.bounceHits + 1] = {pos = hitPos, normal = hnormal, strength = strength}
							if #e.bounceHits >= 3 then
								break
							end
						end
					end
				end

				local bounceBase = e.peak * BLAST_FX.bouncePeakScale * (0.22 * fireW + 0.78 * amberW) * viewFactor * endFade
				if e.bounceHits and #e.bounceHits > 0 and bounceBase > 0.02 then
					for b = 1, #e.bounceHits do
						local h = e.bounceHits[b]
						local bouncePos = VecAdd(h.pos, VecScale(h.normal, 0.28))
						local bounceStrength = bounceBase * (0.35 + 0.65 * h.strength)
						PointLight(bouncePos, 1.05, 0.43, 0.12, bounceStrength)
					end
				end
			end
		end
	end
end

local function updateCinematicBlastPostFx(dt)
	local pulses = client.cinematicBlastPulses
	if not pulses or not dt then
		return
	end

	local bloomAdd = 0
	local active = false
	for i = #pulses, 1, -1 do
		local p = pulses[i]
		p.time = p.time + dt
		if p.time >= p.duration then
			table.remove(pulses, i)
		else
			active = true
			local t = p.time / p.duration
			local falloff = math.exp(-p.time * 13.0) * (1 - t)
			bloomAdd = bloomAdd + (BLAST_FX.bloomPulseStrength * p.strength) * falloff
		end
	end

	if client.baseBloom ~= nil then
		local targetBloom = client.baseBloom
		if active then
			targetBloom = client.baseBloom + math.min(1.1, bloomAdd)
		end
		if client.currentBloom == nil then
			client.currentBloom = client.baseBloom
		end
		local recoverRate = active and 18.0 or 7.0
		local lerp = math.min(1, dt * recoverRate)
		client.currentBloom = client.currentBloom + (targetBloom - client.currentBloom) * lerp
		pcall(function() SetPostProcessingProperty("bloom", client.currentBloom) end)
		client.blastFxDirty = active or math.abs(client.currentBloom - client.baseBloom) > 0.001
	end
end

local PRESET_RENAME_KEYMAP = {
	{"a", "a", "A"}, {"b", "b", "B"}, {"c", "c", "C"}, {"d", "d", "D"}, {"e", "e", "E"},
	{"f", "f", "F"}, {"g", "g", "G"}, {"h", "h", "H"}, {"i", "i", "I"}, {"j", "j", "J"},
	{"k", "k", "K"}, {"l", "l", "L"}, {"m", "m", "M"}, {"n", "n", "N"}, {"o", "o", "O"},
	{"p", "p", "P"}, {"q", "q", "Q"}, {"r", "r", "R"}, {"s", "s", "S"}, {"t", "t", "T"},
	{"u", "u", "U"}, {"v", "v", "V"}, {"w", "w", "W"}, {"x", "x", "X"}, {"y", "y", "Y"},
	{"z", "z", "Z"}, {"0", "0", "0"}, {"1", "1", "1"}, {"2", "2", "2"}, {"3", "3", "3"},
	{"4", "4", "4"}, {"5", "5", "5"}, {"6", "6", "6"}, {"7", "7", "7"}, {"8", "8", "8"},
	{"9", "9", "9"}, {"minus", "-", "_"}, {"period", ".", "."}
}

local function startPresetRename(slot)
	slot = math.floor(tonumber(slot) or 0)
	if slot < 1 or slot > FUN_PRESET_SLOT_COUNT then
		return
	end
	local currentName = sanitizeFunPresetName(client.funPresetNames and client.funPresetNames[slot] or nil)
	client.activePresetRenameSlot = slot
	client.activePresetRenameText = currentName or ""
end

local function cancelPresetRename()
	client.activePresetRenameSlot = nil
	client.activePresetRenameText = nil
end

local function commitPresetRename()
	local slot = math.floor(tonumber(client.activePresetRenameSlot) or 0)
	if slot < 1 or slot > FUN_PRESET_SLOT_COUNT then
		cancelPresetRename()
		return
	end
	local trimmed = sanitizeFunPresetName(client.activePresetRenameText or "")
	ServerCall("server.setFunPresetName", {owner = GetLocalPlayer(), slot = slot, name = trimmed})
	cancelPresetRename()
end

local function updatePresetRenameInput()
	local slot = math.floor(tonumber(client.activePresetRenameSlot) or 0)
	if slot < 1 or slot > FUN_PRESET_SLOT_COUNT then
		return
	end
	local text = tostring(client.activePresetRenameText or "")
	local shiftDown = InputDown("shift") or InputDown("lshift") or InputDown("rshift")
	local changed = false

	for i = 1, #PRESET_RENAME_KEYMAP do
		local entry = PRESET_RENAME_KEYMAP[i]
		local key = entry[1]
		if InputPressed(key) then
			local ch = shiftDown and entry[3] or entry[2]
			if string.len(text) < FUN_PRESET_NAME_MAX_LEN then
				text = text .. ch
				changed = true
			end
		end
	end

	if InputPressed("space") and string.len(text) < FUN_PRESET_NAME_MAX_LEN then
		text = text .. " "
		changed = true
	end

	if InputPressed("backspace") then
		if string.len(text) > 0 then
			text = string.sub(text, 1, string.len(text) - 1)
			changed = true
		end
	elseif InputPressed("delete") then
		if string.len(text) > 0 then
			text = ""
			changed = true
		end
	end

	if changed then
		client.activePresetRenameText = text
	end

	if InputPressed("return") or InputPressed("enter") then
		commitPresetRename()
		return
	end
	if InputPressed("escape") then
		cancelPresetRename()
	end
end

local function buildClientCorePresetSnapshot()
	local snapshot = {
		cooldowns = {},
		sirenDistance = client.tempSirenDistance or client.sirenDistance or DEFAULT_SIREN_DISTANCE,
		bunkerDelay = client.tempBunkerDelay or client.bunkerDelaySetting or DEFAULT_BUNKER_DELAY,
		penaltyCooldown = client.tempPenaltyCooldown or client.penaltyCooldownSetting or DEFAULT_PENALTY_COOLDOWN,
		explosionShakeEnabled = (client.tempExplosionShakeEnabled ~= nil)
			and ((client.tempExplosionShakeEnabled and 1) or 0)
			or ((client.explosionShakeEnabledSetting ~= false) and 1 or 0),
		modeEnabled = {},
		propEnabled = {}
	}
	for i = 1, 3 do
		snapshot.cooldowns[i] = (client.tempCooldowns and client.tempCooldowns[i])
			or (shared.cooldownsByMode and shared.cooldownsByMode[i])
			or GetFloat("bunkerbuster.cooldown.mode" .. tostring(i))
			or GetFloat("bunkerbuster.cooldown")
			or 10
		local enabled = nil
		if client.tempModeEnabled and client.tempModeEnabled[i] ~= nil then
			enabled = client.tempModeEnabled[i]
		elseif client.modeEnabled and client.modeEnabled[i] ~= nil then
			enabled = client.modeEnabled[i]
		end
		if enabled == nil then enabled = true end
		snapshot.modeEnabled[i] = enabled and 1 or 0
	end
	for i = 1, #PROP_SETTINGS do
		local enabled = nil
		if client.tempPropEnabled and client.tempPropEnabled[i] ~= nil then
			enabled = client.tempPropEnabled[i]
		elseif client.propEnabled and client.propEnabled[i] ~= nil then
			enabled = client.propEnabled[i]
		end
		if enabled == nil then enabled = true end
		snapshot.propEnabled[i] = enabled and 1 or 0
	end
	return normalizeCorePreset(snapshot)
end

local function closeHostSettingsMenu()
	client.showCooldownMenu = false
	client.tempCooldowns = nil
	client.tempSirenDistance = nil
	client.tempBunkerDelay = nil
	client.tempPenaltyCooldown = nil
	client.tempExplosionShakeEnabled = nil
	client.tempModeEnabled = nil
	client.tempPropEnabled = nil
	client.tempFunSettings = nil
	client.activePresetRenameSlot = nil
	client.activePresetRenameText = nil
	client.settingsSavedUntil = nil
end

local function drawHostSettingsModal()
	UiMakeInteractive()
	UiPush()

	local theme = {
		backdrop = {0.01, 0.02, 0.04, 0.62},
		panel = {0.035, 0.045, 0.065, 0.985},
		panelInset = {0.06, 0.075, 0.105, 0.95},
		line = {1.0, 0.90, 0.55, 0.42},
		row = {1, 1, 1, 0.035},
		valueBg = {0.08, 0.095, 0.125, 0.98},
		valueBorder = {1, 1, 1, 0.09},
	}

	local margin = 30
	local panelW = math.min(1460, math.max(1140, UiWidth() - 84))
	local panelH = math.min(1020, math.max(760, UiHeight() - 86))
	panelW = math.min(panelW, UiWidth() - 48)
	panelH = math.min(panelH, UiHeight() - 48)
	local panelX = math.floor(UiCenter() - panelW * 0.5 + 0.5)
	local panelY = math.floor(UiMiddle() - panelH * 0.5 + 0.5)

	UiColor(theme.backdrop[1], theme.backdrop[2], theme.backdrop[3], theme.backdrop[4])
	UiRect(UiWidth(), UiHeight())

	UiTranslate(panelX, panelY)
	UiWindow(panelW, panelH)

	UiPush()
	UiTranslate(10, 12)
	UiColor(0, 0, 0, 0.35)
	UiRect(panelW, panelH)
	UiPop()

	UiColor(theme.panel[1], theme.panel[2], theme.panel[3], theme.panel[4])
	UiRect(panelW, panelH)
	UiPush()
	UiColor(1, 1, 1, 0.06)
	UiRect(panelW, 2)
	UiTranslate(0, panelH - 2)
	UiColor(0, 0, 0, 0.30)
	UiRect(panelW, 2)
	UiPop()

	UiPush()
	UiTranslate(margin, margin)
	local contentW = panelW - margin * 2
	local contentH = panelH - margin * 2
	UiColor(theme.panelInset[1], theme.panelInset[2], theme.panelInset[3], theme.panelInset[4])
	UiRect(contentW, contentH)

	local smallW = 56
	local valueW = 140
	local gap = 12
	local btnH = 32
	local rowGap = 14
	local headerPad = 24 + rowGap
	local labelPad = 12
	local tabH = 34
	local tabW = 168
	local isHostViewer = IsPlayerHost()
	local hostControlsDisabled = not isHostViewer
	local buttonSave = tr("button_save", "Save")
	local buttonSaved = tr("button_saved", "Saved")
	local buttonReset = tr("button_reset", "Reset")
	local buttonClose = tr("button_close", "Close")
	local buttonDelete = tr("button_delete", "Delete")
	local buttonBack = tr("button_back", "Back")
	local buttonOn = tr("button_on", "On")
	local buttonOff = tr("button_off", "Off")
	local buttonPropSafe = tr("button_prop_safe", "Safe")
	local buttonPropArmed = tr("button_prop_armed", "Arm")
	local buttonLoad = tr("button_load", "Load")
	local buttonRename = tr("button_rename", "Rename")
	local buttonApply = tr("button_apply", "Apply")
	local buttonApplied = tr("button_applied", "Applied")
	local buttonCancel = tr("button_cancel", "Cancel")
	local stateEnabledText = tr("state_enabled", "Enabled")
	local stateDisabledText = tr("state_disabled", "Disabled")
	local statePropSafeText = tr("state_prop_safe", "Safe")
	local statePropArmedText = tr("state_prop_armed", "Armed")
	local stateSavedText = tr("state_saved", "Saved")
	local stateEmptyText = tr("state_empty", "Empty")

	local maxLabelLen = 0
	for i = 1, #client.modes do
		maxLabelLen = math.max(maxLabelLen, string.len(client.modes[i] or ""))
	end
	maxLabelLen = math.max(maxLabelLen, string.len(tr("label_marker_siren_distance", "Marker siren sound distance")))
	maxLabelLen = math.max(maxLabelLen, string.len(tr("label_bunker_delay", "Bunker Buster missile delay")))
	maxLabelLen = math.max(maxLabelLen, string.len(tr("label_penalty_cooldown", "Penalty cooldown")))
	maxLabelLen = math.max(maxLabelLen, string.len(tr("label_explosion_camera_shake", "Explosion camera shake")))
	maxLabelLen = math.max(maxLabelLen, string.len(tr("label_warhead_prop", "Standard missile")))
	maxLabelLen = math.max(maxLabelLen, string.len(tr("label_cluster_prop", "Cluster missile")))
	maxLabelLen = math.max(maxLabelLen, string.len(tr("label_language", "Language")))
	for i = 1, #FUN_SETTINGS_META.visible do
		maxLabelLen = math.max(maxLabelLen, string.len(getFunSettingLabel(FUN_SETTINGS_META.visible[i]) or ""))
	end
	local labelWidth = math.min(470, maxLabelLen * 9)
	local labelSpace = labelWidth + 122
	local startX = 16 + labelSpace

	local function recalcColumns()
		local colA = startX
		local colB = colA + smallW + gap
		local colC = colB + smallW + gap
		local colValue = colC + smallW + gap * 1.5
		local colD = colValue + valueW + gap * 1.5
		local colE = colD + smallW + gap
		local colF = colE + smallW + gap
		return colA, colB, colC, colValue, colD, colE, colF
	end

	local controlBandW = (smallW * 6) + valueW + (gap * 7)
	local layoutW = labelSpace + controlBandW
	local leftMargin = math.floor((contentW - layoutW) * 0.5 + 0.5)
	local minLeftMargin = 16
	if leftMargin < minLeftMargin then
		leftMargin = minLeftMargin
	end
	startX = leftMargin + labelSpace
	local minStartX = minLeftMargin + labelSpace

	local colA, colB, colC, colValue, colD, colE, colF = recalcColumns()
	local overflow = (colF + smallW + 10) - contentW
	if overflow > 0 then
		startX = math.max(minStartX, startX - overflow)
		colA, colB, colC, colValue, colD, colE, colF = recalcColumns()
	end

	local activeParamTooltip = nil

	local function DrawButtonAt(x, y, w, h, label, bgColor, textColor, bgShrink, disabled, styleKey)
		local style = styleKey or label
		if not bgColor then
			if style == "Save" then
				bgColor = {0.16, 0.50, 0.20, 0.96}
			elseif style == "Reset" then
				bgColor = {0.34, 0.28, 0.12, 0.96}
			elseif style == "Close" or style == "Delete" then
				bgColor = {0.34, 0.15, 0.15, 0.96}
			elseif style == "On" or style == "Load" then
				bgColor = {0.16, 0.36, 0.18, 0.95}
			elseif style == "Off" or style == "Back" then
				bgColor = {0.34, 0.16, 0.16, 0.95}
			elseif string.sub(label, 1, 1) == "+" then
				bgColor = {0.20, 0.27, 0.20, 0.95}
			elseif string.sub(label, 1, 1) == "-" then
				bgColor = {0.28, 0.22, 0.22, 0.95}
			else
				bgColor = {0.24, 0.24, 0.27, 0.95}
			end
		end
		textColor = textColor or {1, 1, 1, 1}
		local shrink = bgShrink or 0
		UiPush()
		UiTranslate(x, y)
		local rectH = math.max(1, h - shrink)
		local hover = (not disabled) and UiIsMouseInRect(w, rectH)
		local pressed = (not disabled) and hover and InputDown("lmb")
		local clicked = (not disabled) and hover and InputPressed("lmb")
		local drawColor = {bgColor[1], bgColor[2], bgColor[3], bgColor[4] or 1}
		if disabled then
			drawColor[4] = (drawColor[4] or 1) * 0.46
		end
		if hover then
			drawColor[1] = math.min(1, drawColor[1] + 0.05)
			drawColor[2] = math.min(1, drawColor[2] + 0.05)
			drawColor[3] = math.min(1, drawColor[3] + 0.05)
		end
		if pressed then
			drawColor[1] = math.max(0, drawColor[1] - 0.06)
			drawColor[2] = math.max(0, drawColor[2] - 0.06)
			drawColor[3] = math.max(0, drawColor[3] - 0.06)
			UiTranslate(0, 1)
		end
		UiColor(drawColor[1], drawColor[2], drawColor[3], drawColor[4])
		UiRect(w, rectH)
		UiPush()
		UiColor(1, 1, 1, hover and 0.15 or 0.07)
		UiRect(w, 1)
		UiTranslate(0, rectH - 1)
		UiColor(0, 0, 0, 0.30)
		UiRect(w, 1)
		UiPop()
		UiTranslate(w * 0.5, h * 0.5)
		UiAlign("center middle")
		UiFont("bold.ttf", 19)
		local ta = (textColor[4] or 1)
		if disabled then
			ta = ta * 0.52
		end
		UiColor(textColor[1], textColor[2], textColor[3], ta)
		UiText(label)
		UiPop()
		return clicked
	end

	local function DrawRowCard(y)
		UiPush()
		UiTranslate(8, y)
		UiColor(theme.row[1], theme.row[2], theme.row[3], theme.row[4])
		UiRect(contentW - 16, btnH)
		UiPop()
	end

	local function DrawValueBox(x, y, w, h, text, dimmed)
		local alphaMul = dimmed and 0.45 or 1.0
		UiPush()
		UiTranslate(x, y)
		UiColor(theme.valueBg[1], theme.valueBg[2], theme.valueBg[3], (theme.valueBg[4] or 1) * alphaMul)
		UiRect(w, h)
		UiColor(theme.valueBorder[1], theme.valueBorder[2], theme.valueBorder[3], (theme.valueBorder[4] or 1) * alphaMul)
		UiRect(w, 1)
		UiTranslate(0, h - 1)
		UiRect(w, 1)
		UiTranslate(w * 0.5, -h * 0.5 + 0.5)
		UiAlign("center middle")
		UiFont("bold.ttf", 19)
		UiColor(1, 0.96, 0.82, dimmed and 0.60 or 1.0)
		UiText(text)
		UiPop()
	end

	local function DrawSectionHeader(y, text)
		local textWidth = math.max(120, string.len(text) * 10)
		local centerX = math.floor(contentW * 0.5 + 0.5)
		local gapHalf = (textWidth * 0.5) + 26
		local lineY = y + 15
		local textY = y + 1
		UiPush()
		UiTranslate(10, lineY)
		UiColor(theme.line[1], theme.line[2], theme.line[3], theme.line[4])
		UiRect(math.max(0, centerX - gapHalf - 10), 2)
		UiTranslate(centerX + gapHalf - 10, 0)
		UiRect(math.max(0, contentW - (centerX + gapHalf) - 10), 2)
		UiPop()
		UiPush()
		UiTranslate(centerX, textY)
		UiAlign("center top")
		UiFont("bold.ttf", 21)
		UiPush()
		UiTranslate(1, 1)
		UiColor(0, 0, 0, 0.65)
		UiText(text)
		UiPop()
		UiColor(1.0, 0.93, 0.62)
		UiText(text)
		UiPop()
	end

	local function DrawParamLabelAt(x, yCenter, text, tooltip, dimmed)
		UiPush()
		UiFont("regular.ttf", 24)
		local tw, th = UiGetTextSize(text)
		UiTranslate(x, yCenter - th * 0.5)
		UiAlign("left top")
		if (not dimmed) and tooltip and tooltip ~= "" and UiIsMouseInRect(tw, th) then
			activeParamTooltip = tooltip
		end
		UiColor(1, 1, 1, dimmed and 0.52 or 1.0)
		UiText(text)
		UiPop()
	end

	local function IsVisibleRow(y, h, topY, bottomY)
		local rowTop = y
		local rowBottom = y + h
		return rowTop >= topY and rowBottom <= bottomY
	end

	local function IsVisibleHeader(y, h, topY, bottomY)
		return (y + h) >= topY and y <= bottomY
	end

	local function isFunSettingLocked(staged, key)
		staged = normalizeFunSettings(staged)
		if key == "randomLaunchDelayMin" or key == "randomLaunchDelayMax" then
			local chance = getFunPercentClamped(staged, "randomLaunchDelayEnabled", 0)
			return chance <= 0
		end
		if key == "strikeScatterRadius" then
			local chance = blastClamp(getFunNumber(staged, "strikeScatterChance", 0), 0, 100)
			return chance <= 0
		end
		if key == "bunkerEarlyShiftMax" or key == "bunkerLateShiftMax" then
			local chance = blastClamp(getFunNumber(staged, "bunkerDelayShiftChance", 0), 0, 100)
			return chance <= 0
		end
		return false
	end

	local function IsPremadePresetApplied(preset)
		if type(preset) ~= "table" then
			return false
		end

		local presetFun = preset.fun or preset.values
		local presetCore = preset.core
		local currentFun = normalizeFunSettings(client.tempFunSettings or client.funSettings or getDefaultFunSettings())

		if type(presetFun) == "table" then
			for key, rawExpected in pairs(presetFun) do
	local def = FUN_SETTINGS_META.index[key]
				if def then
					local expected = normalizeFunValue(def, rawExpected)
					local actual = normalizeFunValue(def, currentFun[key])
					if def.type == "float" then
						if math.abs((tonumber(actual) or 0) - (tonumber(expected) or 0)) > 0.0001 then
							return false
						end
					else
						if actual ~= expected then
							return false
						end
					end
				end
			end
		end

		if type(presetCore) == "table" then
			local expectedCore = normalizeCorePreset(presetCore)
			local currentCore = buildClientCorePresetSnapshot()
			for i = 1, 3 do
				if math.abs((tonumber(currentCore.cooldowns[i]) or 0) - (tonumber(expectedCore.cooldowns[i]) or 0)) > 0.0001 then
					return false
				end
				if (currentCore.modeEnabled[i] or 0) ~= (expectedCore.modeEnabled[i] or 0) then
					return false
				end
			end
			if math.abs((tonumber(currentCore.sirenDistance) or 0) - (tonumber(expectedCore.sirenDistance) or 0)) > 0.0001 then
				return false
			end
			if math.abs((tonumber(currentCore.bunkerDelay) or 0) - (tonumber(expectedCore.bunkerDelay) or 0)) > 0.0001 then
				return false
			end
			if (currentCore.penaltyCooldown or 0) ~= (expectedCore.penaltyCooldown or 0) then
				return false
			end
			if (currentCore.explosionShakeEnabled or 0) ~= (expectedCore.explosionShakeEnabled or 0) then
				return false
			end
		end

		return true
	end

	local function StageCorePreset(core)
		if type(core) ~= "table" then
			return
		end
		local normalized = normalizeCorePreset(core)
		client.tempCooldowns = client.tempCooldowns or {}
		for i = 1, 3 do
			client.tempCooldowns[i] = normalized.cooldowns[i]
		end
		client.tempSirenDistance = normalized.sirenDistance
		client.tempBunkerDelay = normalized.bunkerDelay
		client.tempPenaltyCooldown = normalized.penaltyCooldown
		client.tempExplosionShakeEnabled = (normalized.explosionShakeEnabled ~= 0)
		client.tempModeEnabled = client.tempModeEnabled or {}
		for i = 1, 3 do
			client.tempModeEnabled[i] = (normalized.modeEnabled[i] ~= 0)
		end
		client.tempPropEnabled = client.tempPropEnabled or {}
		for i = 1, #PROP_SETTINGS do
			client.tempPropEnabled[i] = (normalized.propEnabled[i] ~= 0)
		end
	end

	local function StageFunPreset(funValues)
		if type(funValues) ~= "table" then
			return
		end
		local staged = normalizeFunSettings(funValues)
		client.tempFunSettings = staged
		client.funSettings = shallowCopyTable(staged)
	end

	local function StagePremadePreset(preset)
		if type(preset) ~= "table" then
			return
		end
		StageFunPreset(preset.fun or preset.values)
		StageCorePreset(preset.core)
	end

	local function ApplyCoreSettings(closeAfterSave)
		if hostControlsDisabled then
			return
		end
		local values = {}
		for j = 1, #client.modes do
			values[j] = tonumber(string.format("%.2f", client.tempCooldowns[j] or ((shared.cooldownsByMode and shared.cooldownsByMode[j]) or GetFloat("bunkerbuster.cooldown") or 10)))
		end
		ServerCall("server.setCooldown", {owner = GetLocalPlayer(), values = values})
		local sd = tonumber(string.format("%.2f", client.tempSirenDistance or GetFloat("bunkerbuster.sirenDistance") or DEFAULT_SIREN_DISTANCE))
		ServerCall("server.setSirenDistance", {owner = GetLocalPlayer(), value = sd})
		local bd = tonumber(string.format("%.2f", client.tempBunkerDelay or GetFloat("bunkerbuster.bunkerDelay") or DEFAULT_BUNKER_DELAY))
		ServerCall("server.setBunkerDelay", {owner = GetLocalPlayer(), value = bd})
		local pc = blastClamp(math.floor((tonumber(client.tempPenaltyCooldown) or tonumber(GetFloat("bunkerbuster.penaltyCooldown")) or DEFAULT_PENALTY_COOLDOWN) + 0.5), MIN_PENALTY_COOLDOWN, MAX_PENALTY_COOLDOWN)
		ServerCall("server.setPenaltyCooldown", {owner = GetLocalPlayer(), value = pc})
		local shakeEnabled
		if client.tempExplosionShakeEnabled ~= nil then
			shakeEnabled = client.tempExplosionShakeEnabled
		else
			shakeEnabled = (client.explosionShakeEnabledSetting ~= false)
		end
		ServerCall("server.setExplosionShakeEnabled", {owner = GetLocalPlayer(), value = shakeEnabled and 1 or 0})
		for i = 1, #client.modes do
			local md
			if client.tempModeEnabled and client.tempModeEnabled[i] ~= nil then
				md = client.tempModeEnabled[i]
			elseif client.modeEnabled and client.modeEnabled[i] ~= nil then
				md = client.modeEnabled[i]
			else
				md = true
			end
			ServerCall("server.setModeEnabled", {owner = GetLocalPlayer(), mode = i, value = (md and 1 or 0)})
		end
		for i = 1, #PROP_SETTINGS do
			local enabled = true
			if client.tempPropEnabled and client.tempPropEnabled[i] ~= nil then
				enabled = client.tempPropEnabled[i]
			elseif client.propEnabled and client.propEnabled[i] ~= nil then
				enabled = client.propEnabled[i]
			end
			ServerCall("server.setPropEnabled", {owner = GetLocalPlayer(), prop = i, value = enabled and 1 or 0})
		end
		if closeAfterSave ~= false then
			closeHostSettingsMenu()
		end
	end

	local function ApplyFunSettings(closeAfterSave)
		if hostControlsDisabled then
			return
		end
		client.tempFunSettings = normalizeFunSettings(client.tempFunSettings or client.funSettings or getDefaultFunSettings())
		ServerCall("server.setFunSettings", {owner = GetLocalPlayer(), values = client.tempFunSettings})
		if closeAfterSave ~= false then
			closeHostSettingsMenu()
		end
	end

	-- Header
	local cursorY = 8
	UiPush()
	UiTranslate(contentW * 0.5, cursorY)
	UiAlign("center top")
	UiFont("bold.ttf", 30)
	UiColor(1, 1, 1)
	UiText(tr("settings_title", "BunkerBuster Settings"))
	UiPop()

	UiPush()
	UiTranslate(contentW * 0.5, cursorY + 31)
	UiAlign("center top")
	UiFont("bold.ttf", 20)
	local subtitle = isHostViewer and tr("settings_subtitle_host", "Host-only match configuration")
		or tr("settings_subtitle_client", "Viewing host match configuration")
	UiPush()
	UiTranslate(1, 1)
	UiColor(0, 0, 0, 0.65)
	UiText(subtitle)
	UiPop()
	UiColor(1, 1, 1, 0.86)
	UiText(subtitle)
	UiPop()
	if hostControlsDisabled then
		UiPush()
		UiTranslate(contentW * 0.5, cursorY + 55)
		UiAlign("center top")
		UiFont("regular.ttf", 18)
		UiColor(1, 0.95, 0.74, 0.82)
		UiText(tr("settings_language_note", "Language applies only on your game"))
		UiPop()
		cursorY = cursorY + 82
	else
		cursorY = cursorY + 62
	end

	-- Tabs
	local tabs = {
		{key = "core", label = tr("tab_core", "Core")},
		{key = "fun", label = tr("tab_fun", "Extra Fun")},
		{key = "presets", label = tr("tab_presets", "Presets")},
	}
	local tabsTotalW = #tabs * tabW + (#tabs - 1) * 10
	local tabX = (contentW - tabsTotalW) * 0.5
	for i = 1, #tabs do
		local t = tabs[i]
		local selected = (client.settingsTab == t.key)
		local color = selected and {0.24, 0.36, 0.24, 0.97} or {0.18, 0.18, 0.22, 0.96}
		if DrawButtonAt(tabX + (i - 1) * (tabW + 10), cursorY, tabW, tabH, t.label, color) then
			client.settingsTab = t.key
			client.settingsScroll = client.settingsScroll or {core = 0, fun = 0, presets = 0}
			if t.key ~= "presets" then
				cancelPresetRename()
			end
		end
	end
	cursorY = cursorY + tabH + 16

	local footerHeight = 60
	local listTop = cursorY
	local listHeight = math.max(120, contentH - listTop - footerHeight - 8)
	local listBottom = listTop + listHeight
	local listX = 8
	local listW = contentW - 16
	local stickyHeaderH = headerPad
	local listContentTop = listTop + stickyHeaderH
	local listContentBottom = listBottom

	client.settingsScroll = client.settingsScroll or {core = 0, fun = 0, presets = 0}
	local currentTab = client.settingsTab or "core"
	if currentTab == "presets" and not hostControlsDisabled then
		updatePresetRenameInput()
	end
	local function rowsHeight(count)
		if count <= 0 then
			return 0
		end
		return (count * btnH) + ((count - 1) * rowGap)
	end
	local estimatedContentHeight = 0
	if currentTab == "core" then
		estimatedContentHeight =
			headerPad + rowsHeight(1 + #client.modes) +
			(headerPad - rowGap - 15) + headerPad + rowsHeight(#client.modes) +
			(headerPad - rowGap - 15) + headerPad + rowsHeight(#PROP_SETTINGS) +
			(headerPad - rowGap - 15) + headerPad + rowsHeight(4) +
			(headerPad - rowGap - 15) + headerPad + rowsHeight(1) + btnH
	elseif currentTab == "fun" then
	estimatedContentHeight = headerPad + rowsHeight(#FUN_SETTINGS_META.visible)
	else
		estimatedContentHeight =
			headerPad + rowsHeight(#PREMADE_FUN_PRESETS) +
			(headerPad - rowGap - 15) + headerPad + rowsHeight(FUN_PRESET_SLOT_COUNT)
	end
	local scrollStep = btnH + rowGap
	local scrollViewportH = math.max(1, listHeight - stickyHeaderH)
	local maxScroll = math.max(0, estimatedContentHeight - scrollViewportH)
	-- Keep wheel scrolling aligned to whole rows to avoid the final "micro-shift" step.
	if maxScroll > 0 and scrollStep > 0 then
		maxScroll = math.ceil(maxScroll / scrollStep) * scrollStep
	end
	local scroll = blastClamp(tonumber(client.settingsScroll[currentTab]) or 0, 0, maxScroll)
	local wheel = InputValue("mousewheel") or 0
	UiPush()
	UiTranslate(listX, listTop)
	local listHovered = UiIsMouseInRect(listW, listHeight)
	UiPop()
	if listHovered and math.abs(wheel) > 0.001 then
		local wheelSteps = 0
		if wheel > 0 then
			wheelSteps = math.ceil(wheel)
		else
			wheelSteps = math.floor(wheel)
		end
		if wheelSteps == 0 then
			wheelSteps = (wheel > 0) and 1 or -1
		end
		scroll = blastClamp(scroll - (wheelSteps * scrollStep), 0, maxScroll)
	end
	client.settingsScroll[currentTab] = scroll

	if maxScroll > 0 then
		local trackX = listX + listW - 6
		local trackY = listTop + 3
		local trackW = 3
		local trackH = math.max(24, listHeight - 6)
		local scrollExtent = scrollViewportH + maxScroll
		local knobH = math.max(24, math.floor(trackH * (scrollViewportH / scrollExtent) + 0.5))
		if knobH > trackH then knobH = trackH end
		local travel = math.max(0, trackH - knobH)
		local t = (maxScroll > 0) and (scroll / maxScroll) or 0
		if t < 0 then t = 0 end
		if t > 1 then t = 1 end
		local knobY = trackY + travel * t

		UiPush()
		UiTranslate(trackX, trackY)
		UiColor(1, 1, 1, 0.08)
		UiRect(trackW, trackH)
		UiTranslate(0, knobY - trackY)
		UiColor(1.0, 0.90, 0.55, 0.85)
		UiRect(trackW, knobH)
		UiPop()
	end

	local topSectionTitle = tr("section_reload_per_mode", "Reload time per mode")
	if currentTab == "fun" then
		topSectionTitle = tr("section_extra_fun_modifiers", "Extra Fun Modifiers")
	elseif currentTab == "presets" then
		topSectionTitle = tr("section_ready_presets", "Ready Presets")
	end
	UiPush()
	UiTranslate(listX + 2, listTop + 1)
	UiColor(theme.panelInset[1], theme.panelInset[2], theme.panelInset[3], 0.96)
	UiRect(listW - 4, headerPad - 2)
	UiPop()
	DrawSectionHeader(listTop + 1, topSectionTitle)

	-- Content (clipped to list area to prevent overlap with tabs/footer)
	local rowY = listTop - scroll
	local footerY = contentH - 42
	local renameOverlaySlot = 0
	UiPush()
	UiTranslate(listX, listTop)
	UiWindow(listW, listHeight, true)
	UiTranslate(-listX, -listTop)

	if currentTab == "core" then
		-- Top section header is sticky (drawn above the scrolling list).
		rowY = rowY + headerPad

		local labelX = startX - labelSpace + labelPad
		if IsVisibleRow(rowY, btnH, listContentTop, listContentBottom) then
			DrawRowCard(rowY)
			DrawParamLabelAt(labelX, rowY + btnH * 0.5, tr("label_global", "Global"), tr("tooltip_global", "Adjust reload time for all missile modes at once."), hostControlsDisabled)
			if DrawButtonAt(colA, rowY, smallW, btnH, "-60", nil, nil, nil, hostControlsDisabled) then
				for j = 1, #client.modes do
					local cur = client.tempCooldowns[j] or (shared.cooldownsByMode and shared.cooldownsByMode[j]) or GetFloat("bunkerbuster.cooldown") or 10
					client.tempCooldowns[j] = math.max(0, math.floor((cur - 60) * 100 + 0.5) / 100)
				end
			end
			if DrawButtonAt(colB, rowY, smallW, btnH, "-10", nil, nil, nil, hostControlsDisabled) then
				for j = 1, #client.modes do
					local cur = client.tempCooldowns[j] or (shared.cooldownsByMode and shared.cooldownsByMode[j]) or GetFloat("bunkerbuster.cooldown") or 10
					client.tempCooldowns[j] = math.max(0, math.floor((cur - 10) * 100 + 0.5) / 100)
				end
			end
			if DrawButtonAt(colC, rowY, smallW, btnH, "-1", nil, nil, nil, hostControlsDisabled) then
				for j = 1, #client.modes do
					local cur = client.tempCooldowns[j] or (shared.cooldownsByMode and shared.cooldownsByMode[j]) or GetFloat("bunkerbuster.cooldown") or 10
					client.tempCooldowns[j] = math.max(0, math.floor((cur - 1) * 100 + 0.5) / 100)
				end
			end
			DrawValueBox(colValue, rowY, valueW, btnH, tr("value_apply_all", "Apply to all"), hostControlsDisabled)
			if DrawButtonAt(colD, rowY, smallW, btnH, "+1", nil, nil, nil, hostControlsDisabled) then
				for j = 1, #client.modes do
					local cur = client.tempCooldowns[j] or (shared.cooldownsByMode and shared.cooldownsByMode[j]) or GetFloat("bunkerbuster.cooldown") or 10
					client.tempCooldowns[j] = math.min(3600, math.floor((cur + 1) * 100 + 0.5) / 100)
				end
			end
			if DrawButtonAt(colE, rowY, smallW, btnH, "+10", nil, nil, nil, hostControlsDisabled) then
				for j = 1, #client.modes do
					local cur = client.tempCooldowns[j] or (shared.cooldownsByMode and shared.cooldownsByMode[j]) or GetFloat("bunkerbuster.cooldown") or 10
					client.tempCooldowns[j] = math.min(3600, math.floor((cur + 10) * 100 + 0.5) / 100)
				end
			end
			if DrawButtonAt(colF, rowY, smallW, btnH, "+60", nil, nil, nil, hostControlsDisabled) then
				for j = 1, #client.modes do
					local cur = client.tempCooldowns[j] or (shared.cooldownsByMode and shared.cooldownsByMode[j]) or GetFloat("bunkerbuster.cooldown") or 10
					client.tempCooldowns[j] = math.min(3600, math.floor((cur + 60) * 100 + 0.5) / 100)
				end
			end
		end
		rowY = rowY + btnH + rowGap

		for i = 1, #client.modes do
			local cur = client.tempCooldowns[i] or (shared.cooldownsByMode and shared.cooldownsByMode[i]) or GetFloat("bunkerbuster.cooldown") or 10
			if IsVisibleRow(rowY, btnH, listContentTop, listContentBottom) then
				DrawRowCard(rowY)
				local label = client.modes[i] or ("Mode " .. tostring(i))
				DrawParamLabelAt(labelX, rowY + btnH * 0.5, label, tr("tooltip_mode_cooldown", "Cooldown duration after firing in {mode}. During this reload, all modes are locked.", {mode = label}), hostControlsDisabled)
				if DrawButtonAt(colA, rowY, smallW, btnH, "-60", nil, nil, nil, hostControlsDisabled) then client.tempCooldowns[i] = math.max(0, math.floor((cur - 60) * 100 + 0.5) / 100) end
				if DrawButtonAt(colB, rowY, smallW, btnH, "-10", nil, nil, nil, hostControlsDisabled) then client.tempCooldowns[i] = math.max(0, math.floor((cur - 10) * 100 + 0.5) / 100) end
				if DrawButtonAt(colC, rowY, smallW, btnH, "-1", nil, nil, nil, hostControlsDisabled) then client.tempCooldowns[i] = math.max(0, math.floor((cur - 1) * 100 + 0.5) / 100) end
				DrawValueBox(colValue, rowY, valueW, btnH, formatLocalizedSettingsValue(string.format("%.2f", client.tempCooldowns[i] or cur), " s"), hostControlsDisabled)
				if DrawButtonAt(colD, rowY, smallW, btnH, "+1", nil, nil, nil, hostControlsDisabled) then client.tempCooldowns[i] = math.min(3600, math.floor((cur + 1) * 100 + 0.5) / 100) end
				if DrawButtonAt(colE, rowY, smallW, btnH, "+10", nil, nil, nil, hostControlsDisabled) then client.tempCooldowns[i] = math.min(3600, math.floor((cur + 10) * 100 + 0.5) / 100) end
				if DrawButtonAt(colF, rowY, smallW, btnH, "+60", nil, nil, nil, hostControlsDisabled) then client.tempCooldowns[i] = math.min(3600, math.floor((cur + 60) * 100 + 0.5) / 100) end
			end
			rowY = rowY + btnH + rowGap
		end

		rowY = rowY + (headerPad - rowGap - 15)
		if IsVisibleHeader(rowY, 34, listContentTop, listContentBottom) then
			DrawSectionHeader(rowY, tr("section_mode_availability", "Mode availability"))
		end
		rowY = rowY + headerPad

		for i = 1, #client.modes do
			if IsVisibleRow(rowY, btnH, listContentTop, listContentBottom) then
				DrawRowCard(rowY)
				local modeLabel = client.modes[i] or ("Mode " .. tostring(i))
				DrawParamLabelAt(labelX, rowY + btnH * 0.5, modeLabel, tr("tooltip_mode_enable", "Enable or disable {mode} for all players.", {mode = modeLabel}), hostControlsDisabled)
				if DrawButtonAt(colC, rowY, smallW, btnH, buttonOff, nil, nil, nil, hostControlsDisabled, "Off") then
					client.tempModeEnabled = client.tempModeEnabled or {}
					client.tempModeEnabled[i] = false
				end
				if DrawButtonAt(colD, rowY, smallW, btnH, buttonOn, nil, nil, nil, hostControlsDisabled, "On") then
					client.tempModeEnabled = client.tempModeEnabled or {}
					client.tempModeEnabled[i] = true
				end
				local state = (client.tempModeEnabled and (client.tempModeEnabled[i] and stateEnabledText or stateDisabledText))
					or (client.modeEnabled and (client.modeEnabled[i] and stateEnabledText or stateDisabledText))
					or stateEnabledText
				DrawValueBox(colValue, rowY, valueW, btnH, state, hostControlsDisabled)
			end
			rowY = rowY + btnH + rowGap
		end

		rowY = rowY + (headerPad - rowGap - 15)
		if IsVisibleHeader(rowY, 34, listContentTop, listContentBottom) then
			DrawSectionHeader(rowY, tr("section_prop_availability", "Prop arming"))
		end
		rowY = rowY + headerPad

		for i = 1, #PROP_SETTINGS do
			local def = PROP_SETTINGS[i]
			if IsVisibleRow(rowY, btnH, listContentTop, listContentBottom) then
				DrawRowCard(rowY)
				DrawParamLabelAt(
					labelX,
					rowY + btnH * 0.5,
					tr(def.labelKey, def.label),
					tr(def.tooltipKey, def.tooltip),
					hostControlsDisabled
				)
				if DrawButtonAt(colC, rowY, smallW, btnH, buttonPropSafe, nil, nil, nil, hostControlsDisabled, "Off") then
					client.tempPropEnabled = client.tempPropEnabled or {}
					client.tempPropEnabled[i] = false
				end
				if DrawButtonAt(colD, rowY, smallW, btnH, buttonPropArmed, nil, nil, nil, hostControlsDisabled, "On") then
					client.tempPropEnabled = client.tempPropEnabled or {}
					client.tempPropEnabled[i] = true
				end
				local state = (client.tempPropEnabled and (client.tempPropEnabled[i] and statePropArmedText or statePropSafeText))
					or (client.propEnabled and (client.propEnabled[i] and statePropArmedText or statePropSafeText))
					or statePropArmedText
				DrawValueBox(colValue, rowY, valueW, btnH, state, hostControlsDisabled)
			end
			rowY = rowY + btnH + rowGap
		end

		rowY = rowY + (headerPad - rowGap - 15)
		if IsVisibleHeader(rowY, 34, listContentTop, listContentBottom) then
			DrawSectionHeader(rowY, tr("section_other_settings", "Other Settings"))
		end
		rowY = rowY + headerPad

		if IsVisibleRow(rowY, btnH, listContentTop, listContentBottom) then
			DrawRowCard(rowY)
			DrawParamLabelAt(labelX, rowY + btnH * 0.5, tr("label_marker_siren_distance", "Marker siren sound distance"), tr("tooltip_marker_siren_distance", "Effective audible radius for marker siren (falloff included). 0 m disables the siren."), hostControlsDisabled)
			if DrawButtonAt(colA, rowY, smallW, btnH, "-10", nil, nil, nil, hostControlsDisabled) then client.tempSirenDistance = math.max(MIN_SIREN_DISTANCE, (client.tempSirenDistance or client.sirenDistance or DEFAULT_SIREN_DISTANCE) - 10) end
			if DrawButtonAt(colB, rowY, smallW, btnH, "-5", nil, nil, nil, hostControlsDisabled) then client.tempSirenDistance = math.max(MIN_SIREN_DISTANCE, (client.tempSirenDistance or client.sirenDistance or DEFAULT_SIREN_DISTANCE) - 5) end
			if DrawButtonAt(colC, rowY, smallW, btnH, "-1", nil, nil, nil, hostControlsDisabled) then client.tempSirenDistance = math.max(MIN_SIREN_DISTANCE, (client.tempSirenDistance or client.sirenDistance or DEFAULT_SIREN_DISTANCE) - 1) end
			DrawValueBox(colValue, rowY, valueW, btnH, formatLocalizedSettingsValue(string.format("%.2f", client.tempSirenDistance or client.sirenDistance or DEFAULT_SIREN_DISTANCE), " m"), hostControlsDisabled)
			if DrawButtonAt(colD, rowY, smallW, btnH, "+1", nil, nil, nil, hostControlsDisabled) then client.tempSirenDistance = math.min(MAX_SIREN_DISTANCE, (client.tempSirenDistance or client.sirenDistance or DEFAULT_SIREN_DISTANCE) + 1) end
			if DrawButtonAt(colE, rowY, smallW, btnH, "+5", nil, nil, nil, hostControlsDisabled) then client.tempSirenDistance = math.min(MAX_SIREN_DISTANCE, (client.tempSirenDistance or client.sirenDistance or DEFAULT_SIREN_DISTANCE) + 5) end
			if DrawButtonAt(colF, rowY, smallW, btnH, "+10", nil, nil, nil, hostControlsDisabled) then client.tempSirenDistance = math.min(MAX_SIREN_DISTANCE, (client.tempSirenDistance or client.sirenDistance or DEFAULT_SIREN_DISTANCE) + 10) end
		end
		rowY = rowY + btnH + rowGap

		if IsVisibleRow(rowY, btnH, listContentTop, listContentBottom) then
			DrawRowCard(rowY)
			DrawParamLabelAt(labelX, rowY + btnH * 0.5, tr("label_bunker_delay", "Bunker Buster missile delay"), tr("tooltip_bunker_delay", "Delay before Bunker Buster main detonation after impact trigger."), hostControlsDisabled)
			local bd = client.tempBunkerDelay or client.bunkerDelaySetting or DEFAULT_BUNKER_DELAY
			if DrawButtonAt(colA, rowY, smallW, btnH, "-1.0", nil, nil, nil, hostControlsDisabled) then bd = bd - 1.0 end
			if DrawButtonAt(colB, rowY, smallW, btnH, "-0.1", nil, nil, nil, hostControlsDisabled) then bd = bd - 0.1 end
			if DrawButtonAt(colC, rowY, smallW, btnH, "-0.01", nil, nil, nil, hostControlsDisabled) then bd = bd - 0.01 end
			bd = round2(blastClamp(bd, MIN_BUNKER_DELAY, MAX_BUNKER_DELAY))
			client.tempBunkerDelay = bd
			DrawValueBox(colValue, rowY, valueW, btnH, formatLocalizedSettingsValue(string.format("%.2f", bd), " s"), hostControlsDisabled)
			if DrawButtonAt(colD, rowY, smallW, btnH, "+0.01", nil, nil, nil, hostControlsDisabled) then bd = bd + 0.01 end
			if DrawButtonAt(colE, rowY, smallW, btnH, "+0.1", nil, nil, nil, hostControlsDisabled) then bd = bd + 0.1 end
			if DrawButtonAt(colF, rowY, smallW, btnH, "+1.0", nil, nil, nil, hostControlsDisabled) then bd = bd + 1.0 end
			client.tempBunkerDelay = round2(blastClamp(bd, MIN_BUNKER_DELAY, MAX_BUNKER_DELAY))
		end
		rowY = rowY + btnH + rowGap

		if IsVisibleRow(rowY, btnH, listContentTop, listContentBottom) then
			DrawRowCard(rowY)
			DrawParamLabelAt(labelX, rowY + btnH * 0.5, tr("label_penalty_cooldown", "Penalty cooldown"), tr("tooltip_penalty_cooldown", "Cooldown penalty applied when launch is cancelled after target confirmation."), hostControlsDisabled)
			local pc = tonumber(client.tempPenaltyCooldown) or client.penaltyCooldownSetting or DEFAULT_PENALTY_COOLDOWN
			if DrawButtonAt(colA, rowY, smallW, btnH, "-60", nil, nil, nil, hostControlsDisabled) then pc = pc - 60 end
			if DrawButtonAt(colB, rowY, smallW, btnH, "-10", nil, nil, nil, hostControlsDisabled) then pc = pc - 10 end
			if DrawButtonAt(colC, rowY, smallW, btnH, "-1", nil, nil, nil, hostControlsDisabled) then pc = pc - 1 end
			pc = blastClamp(math.floor(pc + 0.5), MIN_PENALTY_COOLDOWN, MAX_PENALTY_COOLDOWN)
			client.tempPenaltyCooldown = pc
			DrawValueBox(colValue, rowY, valueW, btnH, formatLocalizedSettingsValue(string.format("%d", pc), " s"), hostControlsDisabled)
			if DrawButtonAt(colD, rowY, smallW, btnH, "+1", nil, nil, nil, hostControlsDisabled) then pc = pc + 1 end
			if DrawButtonAt(colE, rowY, smallW, btnH, "+10", nil, nil, nil, hostControlsDisabled) then pc = pc + 10 end
			if DrawButtonAt(colF, rowY, smallW, btnH, "+60", nil, nil, nil, hostControlsDisabled) then pc = pc + 60 end
			client.tempPenaltyCooldown = blastClamp(math.floor(pc + 0.5), MIN_PENALTY_COOLDOWN, MAX_PENALTY_COOLDOWN)
		end
		rowY = rowY + btnH + rowGap

		if IsVisibleRow(rowY, btnH, listContentTop, listContentBottom) then
			DrawRowCard(rowY)
			DrawParamLabelAt(labelX, rowY + btnH * 0.5, tr("label_explosion_camera_shake", "Explosion camera shake"), tr("tooltip_explosion_camera_shake", "Enable or disable camera shake caused by missile and bomblet explosions for all players."), hostControlsDisabled)
			if DrawButtonAt(colC, rowY, smallW, btnH, buttonOff, nil, nil, nil, hostControlsDisabled, "Off") then
				client.tempExplosionShakeEnabled = false
			end
			if DrawButtonAt(colD, rowY, smallW, btnH, buttonOn, nil, nil, nil, hostControlsDisabled, "On") then
				client.tempExplosionShakeEnabled = true
			end
			local shakeEnabledState
			if client.tempExplosionShakeEnabled ~= nil then
				shakeEnabledState = client.tempExplosionShakeEnabled
			else
				shakeEnabledState = (client.explosionShakeEnabledSetting ~= false)
			end
			DrawValueBox(colValue, rowY, valueW, btnH, shakeEnabledState and stateEnabledText or stateDisabledText, hostControlsDisabled)
		end
		rowY = rowY + btnH + rowGap

		rowY = rowY + (headerPad - rowGap - 15)
		if IsVisibleHeader(rowY, 34, listContentTop, listContentBottom) then
			DrawSectionHeader(rowY, tr("section_language", "User Interface"))
		end
		rowY = rowY + headerPad

		if IsVisibleRow(rowY, btnH, listContentTop, listContentBottom) then
			DrawRowCard(rowY)
			DrawParamLabelAt(labelX, rowY + btnH * 0.5, tr("label_language", "Language"), tr("tooltip_language", "Local UI language for this mod. It does not affect other players and is not reset by the Reset button."))
			local languageIndex = getLanguageIndex(client.languageCode)
			if DrawButtonAt(colB, rowY, smallW, btnH, "<") then
				languageIndex = languageIndex - 1
				if languageIndex < 1 then languageIndex = #L10N.LANGUAGE_SEQUENCE end
				applyClientLanguage(L10N.LANGUAGE_SEQUENCE[languageIndex])
			end
			DrawValueBox(colValue, rowY, valueW, btnH, getLanguageDisplayName(client.languageCode))
			if DrawButtonAt(colE, rowY, smallW, btnH, ">") then
				languageIndex = languageIndex + 1
				if languageIndex > #L10N.LANGUAGE_SEQUENCE then languageIndex = 1 end
				applyClientLanguage(L10N.LANGUAGE_SEQUENCE[languageIndex])
			end
		end
	elseif currentTab == "fun" then
		client.tempFunSettings = normalizeFunSettings(client.tempFunSettings or client.funSettings or getDefaultFunSettings())
		-- Top section header is sticky (drawn above the scrolling list).
		rowY = rowY + headerPad

		local labelX = startX - labelSpace + labelPad
	for i = 1, #FUN_SETTINGS_META.visible do
		local def = FUN_SETTINGS_META.visible[i]
			local key = def.key
			local value = client.tempFunSettings[key]
			local locked = isFunSettingLocked(client.tempFunSettings, key) or hostControlsDisabled
			if IsVisibleRow(rowY, btnH, listContentTop, listContentBottom) then
				DrawRowCard(rowY)
				local rowLabel = getFunSettingLabel(def)
				DrawParamLabelAt(labelX, rowY + btnH * 0.5, rowLabel, getFunSettingTooltip(def), locked)
				if def.type == "bool" then
					if DrawButtonAt(colC, rowY, smallW, btnH, buttonOff, nil, nil, nil, locked, "Off") then value = 0 end
					if DrawButtonAt(colD, rowY, smallW, btnH, buttonOn, nil, nil, nil, locked, "On") then value = 1 end
					DrawValueBox(colValue, rowY, valueW, btnH, (tonumber(value) ~= 0) and stateEnabledText or stateDisabledText, locked)
				else
					local steps = def.steps or {1, 5, 10}
					local s1 = steps[1] or 1
					local s2 = steps[2] or (s1 * 5)
					local s3 = steps[3] or (s2 * 2)
					local function stepLabel(step, sign)
						local absStep = math.abs(step)
						local text
						if absStep >= 1 then
							if math.floor(absStep) == absStep then
								text = tostring(math.floor(absStep))
							else
								text = string.format("%.1f", absStep)
								text = string.gsub(text, "0+$", "")
								text = string.gsub(text, "%.$", "")
							end
						else
							text = string.format("%.2f", absStep)
							text = string.gsub(text, "0+$", "")
							text = string.gsub(text, "%.$", "")
						end
						return sign .. text
					end
					if DrawButtonAt(colA, rowY, smallW, btnH, stepLabel(s3, "-"), nil, nil, nil, locked) then value = (tonumber(value) or 0) - s3 end
					if DrawButtonAt(colB, rowY, smallW, btnH, stepLabel(s2, "-"), nil, nil, nil, locked) then value = (tonumber(value) or 0) - s2 end
					if DrawButtonAt(colC, rowY, smallW, btnH, stepLabel(s1, "-"), nil, nil, nil, locked) then value = (tonumber(value) or 0) - s1 end
					value = normalizeFunValue(def, value)
					DrawValueBox(colValue, rowY, valueW, btnH, formatFunValue(def, value), locked)
					if DrawButtonAt(colD, rowY, smallW, btnH, stepLabel(s1, "+"), nil, nil, nil, locked) then value = (tonumber(value) or 0) + s1 end
					if DrawButtonAt(colE, rowY, smallW, btnH, stepLabel(s2, "+"), nil, nil, nil, locked) then value = (tonumber(value) or 0) + s2 end
					if DrawButtonAt(colF, rowY, smallW, btnH, stepLabel(s3, "+"), nil, nil, nil, locked) then value = (tonumber(value) or 0) + s3 end
				end
			end
			client.tempFunSettings[key] = normalizeFunValue(def, value)
			rowY = rowY + btnH + rowGap
		end
		client.tempFunSettings = normalizeFunSettings(client.tempFunSettings)
	else
		client.tempFunSettings = normalizeFunSettings(client.tempFunSettings or client.funSettings or getDefaultFunSettings())
		local labelX = startX - labelSpace + labelPad
		-- Top section header is sticky (drawn above the scrolling list).
		rowY = rowY + headerPad
		local premadeApplyW = 104
		local premadeApplyX = contentW - premadeApplyW - 14
		local premadeValueX = colValue
		local premadeValueW = math.max(160, premadeApplyX - premadeValueX - 10)
		for i = 1, #PREMADE_FUN_PRESETS do
			local preset = PREMADE_FUN_PRESETS[i]
			if IsVisibleRow(rowY, btnH, listContentTop, listContentBottom) then
				DrawRowCard(rowY)
				DrawParamLabelAt(labelX, rowY + btnH * 0.5, getPremadePresetLabel(preset, i), getPremadePresetTooltip(preset), hostControlsDisabled)
				DrawValueBox(premadeValueX, rowY, premadeValueW, btnH, getPremadePresetSummary(preset), hostControlsDisabled)
				local isApplied = IsPremadePresetApplied(preset)
				local applyLabel = isApplied and buttonApplied or buttonApply
				local applyColor = isApplied and {0.18, 0.42, 0.22, 0.98} or nil
				if DrawButtonAt(premadeApplyX, rowY, premadeApplyW, btnH, applyLabel, applyColor, nil, nil, hostControlsDisabled or isApplied, "Load") then
					if not isApplied then
						StagePremadePreset(preset)
						ServerCall("server.applyPremadePreset", {owner = GetLocalPlayer(), key = preset.key})
					end
				end
			end
			rowY = rowY + btnH + rowGap
		end

		rowY = rowY + (headerPad - rowGap - 15)
		if IsVisibleHeader(rowY, 34, listContentTop, listContentBottom) then
			DrawSectionHeader(rowY, tr("section_host_presets", "Host Presets"))
		end
		rowY = rowY + headerPad
		local actionW = 78
		local actionGap = 8
		local presetValueW = 166
		local loadX = contentW - (actionW * 4 + actionGap * 3 + 14)
		local statusX = loadX - presetValueW - 12
		for slot = 1, FUN_PRESET_SLOT_COUNT do
			local preset = client.funPresets and client.funPresets[slot] or nil
			local customName = sanitizeFunPresetName(client.funPresetNames and client.funPresetNames[slot] or nil)
			local label = customName or tr("preset_slot", "Preset {slot}", {slot = slot})
			if IsVisibleRow(rowY, btnH, listContentTop, listContentBottom) then
				DrawRowCard(rowY)
				DrawParamLabelAt(labelX, rowY + btnH * 0.5, label, tr("tooltip_host_preset", "Save/Load full host configuration (Core + Extra Fun). Rename lets host assign an optional custom slot name."), hostControlsDisabled)
				DrawValueBox(statusX, rowY, presetValueW, btnH, (preset and preset.fun) and stateSavedText or stateEmptyText, hostControlsDisabled)
				if DrawButtonAt(loadX, rowY, actionW, btnH, buttonLoad, nil, nil, nil, hostControlsDisabled, "Load") then
					ServerCall("server.loadFunPreset", {owner = GetLocalPlayer(), slot = slot})
				end
				if DrawButtonAt(loadX + actionW + actionGap, rowY, actionW, btnH, buttonSave, nil, nil, nil, hostControlsDisabled, "Save") then
					ServerCall("server.saveFunPreset", {
						owner = GetLocalPlayer(),
						slot = slot,
						preset = {
							fun = normalizeFunSettings(client.tempFunSettings),
							core = buildClientCorePresetSnapshot()
						}
					})
				end
				if DrawButtonAt(loadX + (actionW + actionGap) * 2, rowY, actionW, btnH, buttonRename, nil, nil, nil, hostControlsDisabled) then
					startPresetRename(slot)
				end
				if DrawButtonAt(loadX + (actionW + actionGap) * 3, rowY, actionW, btnH, buttonDelete, nil, nil, nil, hostControlsDisabled, "Delete") then
					ServerCall("server.deleteFunPreset", {owner = GetLocalPlayer(), slot = slot})
					if client.activePresetRenameSlot == slot then
						cancelPresetRename()
					end
				end
			end
			rowY = rowY + btnH + rowGap
		end

		local renameSlot = math.floor(tonumber(client.activePresetRenameSlot) or 0)
		if not hostControlsDisabled and renameSlot >= 1 and renameSlot <= FUN_PRESET_SLOT_COUNT then
			renameOverlaySlot = renameSlot
		end
	end
	UiPop() -- clip list area

	-- Draw rename editor as an overlay outside the clipped scroll area, so it doesn't get cut off.
	if currentTab == "presets" and not hostControlsDisabled and renameOverlaySlot >= 1 and renameOverlaySlot <= FUN_PRESET_SLOT_COUNT then
		local editorY = footerY - btnH - 14
		local editorX = 8
		local editorW = contentW - 16
		UiPush()
		UiTranslate(editorX, editorY - 2)
		UiColor(0.02, 0.03, 0.05, 0.95)
		UiRect(editorW, btnH + 6)
		UiColor(theme.line[1], theme.line[2], theme.line[3], 0.42)
		UiRect(editorW, 2)
		UiTranslate(0, btnH + 4)
		UiRect(editorW, 2)
		UiPop()

		DrawParamLabelAt(
			editorX + 10,
			editorY + btnH * 0.5,
			tr("rename_preset_title", "Rename Preset {slot}", {slot = renameOverlaySlot}),
			tr("rename_preset_tooltip", "Type letters/numbers (max {max}). Enter to apply, Esc to cancel. Empty value restores default slot name.", {max = FUN_PRESET_NAME_MAX_LEN})
		)
		local editorActionW = 92
		local editorGap = 8
		local inputX = editorX + 304
		local inputW = math.max(200, editorW - (inputX - editorX) - (editorActionW * 2 + editorGap + 16))
		local preview = tostring(client.activePresetRenameText or "")
		local blinkOn = (math.floor(GetTime() * 2) % 2) == 0
		if preview == "" then
			preview = tr("rename_preset_placeholder", "Type name (empty = default)")
		end
		if blinkOn and string.len(preview) < (FUN_PRESET_NAME_MAX_LEN + 3) then
			preview = preview .. "|"
		end
		DrawValueBox(inputX, editorY, inputW, btnH, preview)
		local applyX = inputX + inputW + 8
		if DrawButtonAt(applyX, editorY, editorActionW, btnH, buttonApply) then
			commitPresetRename()
		end
		if DrawButtonAt(applyX + editorActionW + editorGap, editorY, editorActionW, btnH, buttonCancel) then
			cancelPresetRename()
		end
	end

	-- Footer buttons
	UiPush()
	UiTranslate(8, footerY - 10)
	UiColor(theme.line[1], theme.line[2], theme.line[3], 0.20)
	UiRect(contentW - 16, 2)
	UiPop()

	if currentTab == "presets" then
		local btnW = 130
		local gap2 = 16
		local totalW = btnW * 2 + gap2
		local bx = (contentW - totalW) * 0.5
		if DrawButtonAt(bx, footerY, btnW, 34, buttonBack, nil, nil, nil, false, "Back") then
			cancelPresetRename()
			client.settingsTab = "fun"
		end
		if DrawButtonAt(bx + btnW + gap2, footerY, btnW, 34, buttonClose, nil, nil, nil, false, "Close") then
			closeHostSettingsMenu()
		end
	else
		local btnW = 96
		local gap2 = 14
		local totalW = btnW * 3 + gap2 * 2
		local bx = (contentW - totalW) * 0.5
		local showSaved = (tonumber(client.settingsSavedUntil) or 0) > GetTime()
		local saveLabel = showSaved and buttonSaved or buttonSave
		local saveColor = showSaved and {0.22, 0.56, 0.24, 0.98} or nil
		if DrawButtonAt(bx, footerY, btnW, 34, saveLabel, saveColor, nil, nil, hostControlsDisabled, "Save") then
			ApplyCoreSettings(false)
			ApplyFunSettings(false)
			client.settingsSavedUntil = GetTime() + 1.4
		end
		if DrawButtonAt(bx + btnW + gap2, footerY, btnW, 34, buttonReset, nil, nil, nil, hostControlsDisabled, "Reset") then
			if currentTab == "core" then
				for i = 1, #client.modes do client.tempCooldowns[i] = 10 end
				client.tempSirenDistance = DEFAULT_SIREN_DISTANCE
				client.tempBunkerDelay = DEFAULT_BUNKER_DELAY
				client.tempPenaltyCooldown = DEFAULT_PENALTY_COOLDOWN
				client.tempExplosionShakeEnabled = (DEFAULT_EXPLOSION_SHAKE_ENABLED ~= 0)
				client.tempModeEnabled = client.tempModeEnabled or {}
				for i = 1, #client.modes do client.tempModeEnabled[i] = true end
				client.tempPropEnabled = client.tempPropEnabled or {}
				for i = 1, #PROP_SETTINGS do client.tempPropEnabled[i] = true end
			else
				client.tempFunSettings = getDefaultFunSettings()
			end
		end
		if DrawButtonAt(bx + (btnW + gap2) * 2, footerY, btnW, 34, buttonClose, nil, nil, nil, false, "Close") then
			closeHostSettingsMenu()
		end
	end

	-- Tooltip rendered last.
	if activeParamTooltip then
		UiPush()
		UiFont("regular.ttf", 21)
		local tipPadX, tipPadY = 12, 10
		local tipMaxTextW = math.max(220, math.min(contentW * 0.58, 560))
		local tipTextW = math.max(140, math.min(tipMaxTextW, contentW - 16 - tipPadX * 2))
		UiWordWrap(tipTextW)
		local tooltipW, tooltipH = UiGetTextSize(activeParamTooltip)
		local tipW = math.min(contentW - 16, math.max(tooltipW + tipPadX * 2, 190))
		local tipH = tooltipH + tipPadY * 2
		local tipX = 8
		local tipY = footerY - tipH - 10
		local okMouse, mx, my = pcall(function() return UiGetMousePos() end)
		if okMouse and mx and my then
			local localMouseX = mx - panelX - margin
			local localMouseY = my - panelY - margin
			if localMouseX < -8 or localMouseY < -8 or localMouseX > contentW + 8 or localMouseY > contentH + 8 then
				localMouseX = mx
				localMouseY = my
			end
			local offsetX = 14
			local offsetY = 12
			tipX = localMouseX + offsetX
			tipY = localMouseY + offsetY
			if tipX + tipW > contentW - 8 then
				tipX = localMouseX - tipW - offsetX
			end
			if tipY + tipH > contentH - 8 then
				tipY = localMouseY - tipH - offsetY
			end
		end
		tipX = blastClamp(tipX, 8, math.max(8, contentW - tipW - 8))
		tipY = blastClamp(tipY, 8, math.max(8, contentH - tipH - 8))
		UiTranslate(tipX, tipY)
		UiColor(0.01, 0.02, 0.03, 0.985)
		UiRect(tipW, tipH)
		UiPush()
		UiColor(1.0, 0.90, 0.55, 0.34)
		UiRect(tipW, 2)
		UiTranslate(0, tipH - 2)
		UiRect(tipW, 2)
		UiPop()
		UiPush()
		UiColor(1.0, 0.90, 0.55, 0.22)
		UiRect(2, tipH)
		UiTranslate(tipW - 2, 0)
		UiRect(2, tipH)
		UiPop()
		UiPush()
		UiTranslate(tipPadX + 1, tipPadY + 1)
		UiAlign("left top")
		UiWordWrap(tipTextW)
		UiColor(0, 0, 0, 0.55)
		UiText(activeParamTooltip)
		UiPop()
		UiTranslate(tipPadX, tipPadY)
		UiAlign("left top")
		UiWordWrap(tipTextW)
		UiColor(1, 1, 1, 0.98)
		UiText(activeParamTooltip)
		UiPop()
	end

	UiPop() -- content
	UiPop() -- modal
end

local function uiWorldToPixelSafe(pos)
	local ok, a, b, c = pcall(function()
		return UiWorldToPixel(pos)
	end)
	if not ok then
		return nil, nil, nil
	end
	if type(a) == "table" then
		return a[1], a[2], a[3]
	end
	return a, b, c
end

local function drawScatterPreviewRingWorld(centerPos, radius)
	if not centerPos or radius <= 0 then
		return
	end
	local dotSize = 3
	local heightOffset = 0.18
	local anyVisible = false
	UiPush()
	UiColor(1.0, 0.88, 0.42, 0.88)
	for i = 0, HUD_SCATTER_RING_SEGMENTS - 1 do
		local t = (i / HUD_SCATTER_RING_SEGMENTS) * math.pi * 2
		local p = Vec(
			centerPos[1] + math.cos(t) * radius,
			centerPos[2] + heightOffset,
			centerPos[3] + math.sin(t) * radius
		)
		local sx, sy, sz = uiWorldToPixelSafe(p)
		if sx and sy and (sz == nil or sz > 0) then
			anyVisible = true
			UiPush()
			UiTranslate(sx - dotSize * 0.5, sy - dotSize * 0.5)
			UiRect(dotSize, dotSize)
			UiPop()
		end
	end
	UiPop()
	return anyVisible
end

local function drawStrikeForecastPanel(selectedMode, previewActive)
	if not previewActive then
		return
	end
	if not hasForecastRelevantRules(client.funSettings) then
		return
	end
	local lines = buildStrikeForecastLines(client.funSettings, selectedMode)
	if not lines or #lines == 0 then
		return
	end

	UiPush()
	UiTranslate(UiWidth() * 0.56, UiHeight() * 0.36)
	UiAlign("left top")
	UiFont("bold.ttf", 22)
	UiColor(1.0, 0.93, 0.62, 0.96)
	UiText(tr("hud_strike_forecast", "Strike Forecast"))
	UiFont("bold.ttf", 19)
	for i = 1, #lines do
		UiTranslate(0, 24)
		UiColor(1, 1, 1, 0.96)
		UiText(lines[i])
	end
	UiPop()
end

local function drawOutcomeToasts()
	purgeHudOutcomeToasts()
	local items = client.hudOutcomeToasts
	if not items or #items == 0 then
		return
	end
	local now = GetTime()
	local x = UiWidth() * 0.5
	local y = UiHeight() * 0.20
	local gap = 26
	UiPush()
	UiAlign("center top")
	UiFont("bold.ttf", 21)
	for i = 1, #items do
		local item = items[i]
		local remaining = math.max(0, (tonumber(item.expires) or 0) - now)
		local alpha = blastClamp(math.min(1, remaining / 0.35), 0, 1)
		local c = item.color or {1, 1, 1, 1}
		UiPush()
		UiTranslate(x, y + (i - 1) * gap)
		UiColor(c[1] or 1, c[2] or 1, c[3] or 1, alpha)
		UiText(item.text or "")
		UiPop()
	end
	UiPop()
end

local function drawRulesBriefPanel()
	local now = GetTime()
	local expand = InputDown("p")
	local untilTs = tonumber(client.rulesBriefUntil) or 0
	local graceUntil = tonumber(client.rulesBriefHoldGraceUntil) or 0
	local pauseStart = tonumber(client.rulesBriefPauseStart) or 0

	-- Never allow bringing briefing back after it is fully expired.
	if untilTs <= 0 or (now >= untilTs and graceUntil <= now and pauseStart <= 0) then
		client.rulesBriefPauseStart = 0
		client.rulesBriefHoldGraceUntil = 0
		return
	end

	if expand and untilTs > 0 then
		-- Start hold-pause only while briefing is still active (or in short grace).
		if pauseStart <= 0 and (now < untilTs or graceUntil > now) then
			client.rulesBriefPauseStart = now
			pauseStart = now
		end
	elseif pauseStart > 0 then
		local heldFor = math.max(0, now - pauseStart)
		client.rulesBriefPauseStart = 0
		if untilTs > 0 and heldFor > 0 then
			untilTs = untilTs + heldFor
			client.rulesBriefUntil = untilTs
		end
		client.rulesBriefHoldGraceUntil = now + HUD_RULE_BRIEF_HOLD_GRACE
	end
	if now >= untilTs and not expand and graceUntil <= now then
		return
	end
	local lines = buildRulesBriefLinesForCurrentSettings(expand)
	if #lines == 0 then
		return
	end
	local reason = client.rulesBriefReason or HUD_RULE_BRIEF_REASON
	if reason == HUD_RULE_BRIEF_REASON then
		reason = tr("brief_reason_settings_updated", "BunkerBuster Settings updated")
	end
	local alpha = 1.0
	if not expand then
		if graceUntil > now then
			alpha = 1.0
		else
			alpha = blastClamp(math.min(1, (untilTs - now) / 0.35), 0, 1)
			if alpha <= 0 then
				return
			end
		end
	end
	UiPush()
	UiAlign("right top")
	UiTranslate(UiWidth() - 18, UiHeight() * 0.36)
	UiTextOutline(0, 0, 0, 0.35, 0.35)
	UiTextShadow(0, 0, 0, 0.2, 0.6, 0.15)
	UiFont("bold.ttf", 22)
	UiColor(1.0, 0.93, 0.62, 0.98 * alpha)
	UiText(reason)
	UiFont("bold.ttf", 19)
	for i = 1, #lines do
		UiTranslate(0, 24)
		UiColor(1, 1, 1, 0.96 * alpha)
		UiText(lines[i])
	end
	UiPop()
end

function client.tick(dt) 
	updatePostStrikeCueScheduler()

	updateCinematicBlastLights(dt)
	updateCinematicBlastPostFx(dt)

	local currentTool = GetString("game.player.tool")
	local toolEquipped = (currentTool == "bunkerbustermissile")
	local currentTime = GetTime()
	local localPlayerId = getLocalPlayerId()
	local canUseTool = toolEquipped and GetPlayerCanUseTool()
	local grabShape = toolEquipped and GetPlayerGrabShape() or 0
	local grabFree = (grabShape == 0)
	local reacquireReady = currentTime >= (client.reacquireCooldown or 0)

	if (tonumber(client.pendingRulesBriefAt) or 0) > 0 and currentTime >= (tonumber(client.pendingRulesBriefAt) or 0) then
		triggerRulesBrief(client.pendingRulesBriefReason or HUD_RULE_BRIEF_REASON, HUD_RULE_BRIEF_DURATION)
		client.pendingRulesBriefAt = 0
		client.pendingRulesBriefReason = nil
	end
	purgeHudOutcomeToasts()

	if not toolEquipped then 
		fov = DefaultFOV
		requested = false 
	end 

	-- Ensure other players holding this tool display it correctly
	if type(Players) == "function" then
		for id in Players() do
			if id ~= localPlayerId then
				if GetPlayerTool(id) == "bunkerbustermissile" then
					-- match thruster mod pose (remote) but with upright rotation
					local toolTransform = BUNKER_REMOTE_TOOL_TRANSFORM
					-- remote: rotate right-hand palm 90° yaw (0,90,0) and nudge palm into handle (left + forward)
					SetToolHandPoseLocalTransform(BUNKER_TOOL_HAND_POSE, nil, id)
					SetToolTransform( toolTransform, nil, id )
				end
			end
		end
	else
		-- Fallback: iterate a reasonable player id range and check safely
		for id = 1, 32 do
			if id ~= localPlayerId then
				local ok, tool = pcall(function() return GetPlayerTool(id) end)
				if ok and tool == "bunkerbustermissile" then
					local toolTransform = BUNKER_REMOTE_TOOL_TRANSFORM
					-- remote: rotate right-hand palm 90° yaw (0,90,0) and nudge palm into handle (left + forward)
					SetToolHandPoseLocalTransform(BUNKER_TOOL_HAND_POSE, nil, id)
					SetToolTransform( toolTransform, nil, id )
				end
			end
		end
	end


	-- Pause menu button is available to both host and clients; host-owned controls lock visually for clients.
	if PauseMenuButton(tr("pause_menu_settings", "BunkerBuster Settings"), "main_bottom") then
		client.showCooldownMenu = true
		client.settingsTab = client.settingsTab or "core"
		client.settingsScroll = {core = 0, fun = 0, presets = 0}
		client.tempCooldowns = client.tempCooldowns or {}
		for i=1, #client.modes do
			client.tempCooldowns[i] = getClientModeCooldown(i)
		end
		-- transient staging value for siren distance (meters); 0 means off
		local _sd = GetFloat("bunkerbuster.sirenDistance")
		if _sd == nil or _sd == 0 then _sd = client.sirenDistance or DEFAULT_SIREN_DISTANCE end
		client.tempSirenDistance = _sd
		local _bd = GetFloat("bunkerbuster.bunkerDelay")
		local _bdPersisted = (GetFloat("bunkerbuster.bunkerDelay.persisted") == 1) or (GetFloat("savegame.mod.bunkerbuster.bunkerDelay.persisted") == 1)
		if not _bdPersisted or _bd == nil or _bd == 0 then _bd = client.bunkerDelaySetting or DEFAULT_BUNKER_DELAY end
		client.tempBunkerDelay = round2(blastClamp(tonumber(_bd) or DEFAULT_BUNKER_DELAY, MIN_BUNKER_DELAY, MAX_BUNKER_DELAY))
		local _pc = GetFloat("bunkerbuster.penaltyCooldown")
		local _pcPersisted = (GetFloat("bunkerbuster.penaltyCooldown.persisted") == 1) or (GetFloat("savegame.mod.bunkerbuster.penaltyCooldown.persisted") == 1)
		if not _pcPersisted or _pc == nil then _pc = client.penaltyCooldownSetting or DEFAULT_PENALTY_COOLDOWN end
		client.tempPenaltyCooldown = blastClamp(math.floor((tonumber(_pc) or DEFAULT_PENALTY_COOLDOWN) + 0.5), MIN_PENALTY_COOLDOWN, MAX_PENALTY_COOLDOWN)
		local _shake = GetFloat("bunkerbuster.explosionShakeEnabled")
		local _shakePersisted = (GetFloat("bunkerbuster.explosionShakeEnabled.persisted") == 1) or (GetFloat("savegame.mod.bunkerbuster.explosionShakeEnabled.persisted") == 1)
		if not _shakePersisted or _shake == nil then
			_shake = (client.explosionShakeEnabledSetting ~= false) and 1 or 0
		end
		client.tempExplosionShakeEnabled = ((tonumber(_shake) or DEFAULT_EXPLOSION_SHAKE_ENABLED) ~= 0)
		client.tempModeEnabled = client.tempModeEnabled or {}
		for i=1,#client.modes do
			local existing = GetFloat("bunkerbuster.mode" .. tostring(i) .. ".enabled")
			if existing == nil then existing = (client.modeEnabled and (client.modeEnabled[i] and 1) or 1) end
			client.tempModeEnabled[i] = (existing ~= 0)
		end
		client.tempPropEnabled = client.tempPropEnabled or {}
		for i = 1, #PROP_SETTINGS do
			local existing = GetFloat(PROP_SETTINGS[i].registryKey)
			if existing == nil then
				existing = (client.propEnabled and (client.propEnabled[i] and 1) or 1)
			end
			client.tempPropEnabled[i] = (existing ~= 0)
		end
		client.tempFunSettings = normalizeFunSettings(client.funSettings or getDefaultFunSettings())
		ServerCall("server.getFunSettings", {owner = localPlayerId})
		-- ensure any RMB zoom is immediately reset when opening the settings UI
		fov = DefaultFOV
		SetValue("fov", DefaultFOV, "easeout", 0.0)
		SetCameraFov(DefaultFOV)
		UiMakeInteractive()
	end

		local toolVisual = client.localToolVisual
		if not toolVisual then
			toolVisual = {body = 0, shapes = {}, queued = nil}
			client.localToolVisual = toolVisual
		end
		local toolbody = toolEquipped and GetToolBody() or 0
		if toolbody ~= (toolVisual.body or 0) then
			toolVisual.body = toolbody
			toolVisual.queued = nil
			if toolbody and toolbody ~= 0 then
				toolVisual.shapes = GetBodyShapes(toolbody) or {}
			else
				toolVisual.shapes = {}
			end
		end
		local bodyshapes = toolVisual.shapes or {}

		-- Set local player's tool pose (first-person and third-person)
		-- Use upright rotation so tool faces forward/upright
		local defaultZ = -0.8
		local thirdpersonZ = -0.3
		local minDist = 0.25 -- minimum distance (meters) from player to tool
		local buffer = 0.08  -- safety buffer from walls to avoid clipping
		local fwdZ = defaultZ
		if GetBool( "game.thirdperson" ) then
			fwdZ = thirdpersonZ
		else
			-- Raycast from the player's eye to prevent the tool clipping into nearby geometry
			local eyeT = GetPlayerEyeTransform()
			local camDir = TransformToParentVec(eyeT, Vec(0,0,-1))
			camDir = VecNormalize(camDir)
			local maxCheck = math.abs(defaultZ) + 0.5
			local rhit, rdist = QueryRaycast(eyeT.pos, camDir, maxCheck, 0, true)
			if rhit and rdist then
				-- desired distance from eye, clamped between minDist and defaultZ
				local desiredFromEye = math.max(minDist, rdist - buffer)
				desiredFromEye = math.min(desiredFromEye, math.abs(defaultZ))
				fwdZ = -desiredFromEye
			end
		end
		local toolTransform = Transform( Vec( 0.4, -0.5, fwdZ ), QuatEuler( 0, 0, 0 ) )
		-- rotate right-hand palm 90° yaw (0,90,0) and nudge palm into handle (left + forward)
		if toolEquipped then
			SetToolHandPoseLocalTransform(BUNKER_TOOL_HAND_POSE, nil)
			SetToolTransform( toolTransform )
		end
		
		if InputPressed("r") and not client.queued and not requested then 
			mode = mode + 1
			if mode > #modes then 
				mode = 1
			end 
			if toolEquipped then
				playModeSwitchCue()
			end
			-- if the newly selected mode is disabled, mark it persistently so HUD shows MODE DISABLED
			if client.modeEnabled and client.modeEnabled[mode] == false then
				client.modeDisabledPersist = mode
			else
				-- clear any persistent marker when selecting an enabled mode
				if client.modeDisabledPersist == mode then client.modeDisabledPersist = nil end
			end
		end 
		
		if debugmode then 
			DebugWatch("queued", client.queued) 
		end 
		
		if #bodyshapes >= 3 and toolVisual.queued ~= client.queued then
			if client.queued then 
				SetShapeEmissiveScale(bodyshapes[2], 1)
				SetShapeEmissiveScale(bodyshapes[3], 0) 
			else 
				SetShapeEmissiveScale(bodyshapes[2], 0)
				SetShapeEmissiveScale(bodyshapes[3], 1) 
			end
			toolVisual.queued = client.queued and true or false
		end 
		
	
	
		camT = GetPlayerCameraTransform()
playerdirection = TransformToParentVec(camT, Vec(0,0,-1))
normalised = VecNormalize(playerdirection)

-- compute effective first-person aim origin and direction (simulate first-person while in third-person)
effCamPos, effDir = getFirstPersonAim()
effDir = effDir or normalised
effCamPos = effCamPos or camT.pos

if toolEquipped and InputPressed("grab") and not client.showCooldownMenu then 
	if grabFree then
		SetValue("fov", DefaultFOV*0.7, "easeout", 0.3)
	end 
end 
if toolEquipped and InputReleased("grab") and not client.showCooldownMenu then 
	SetValue("fov", DefaultFOV, "easeout", 0.3) 
end  
if debugmode then 
	DebugWatch("fov", fov) 
	DebugWatch("DefaultFOV", DefaultFOV) 
	DebugWatch("requested", requested) 
end 
if fov ~= DefaultFOV then 
	SetCameraFov(fov) 
end 
if debugmode then 
	DebugWatch("dist", dist) 
	DebugWatch("hitpoint", hitpoint) 
	
	DebugWatch("playerdistance", playerdistance) 
end 
playerdistance = hitpoint and VecLength(VecSub(effCamPos or camT.pos, hitpoint)) or 9999
		
		if toolEquipped and canUseTool and InputPressed("usetool") and not client.queued and ready and requested and grabFree and not client.showCooldownMenu then 
            if client.modeEnabled and client.modeEnabled[mode] == false then
                playErrorCue()
                client.notify(tr("hud_mode_disabled", "MODE DISABLED"))
                client.disabledFlashUntil = currentTime + 1.0
                -- clear any transient requested state
                requested = false
                client.requestedTarget = nil
            else
                local hitpointLocal = hitpoint or VecAdd(effCamPos or camT.pos, VecScale(effDir or playerdirection, dist))
                local chosenPos = client.requestedTarget or hitpointLocal
                -- set a local static queued target immediately for responsiveness (prefer requested target)
                client.queuedTarget = chosenPos
                client.queuedMode = mode
                client.queuedMarkers[localPlayerId] = chosenPos
                -- send single table payload to server with owner id
                ServerCall("server.queueStrike", {owner = localPlayerId, pos = chosenPos, mode = mode})
                -- clear requested state (we've confirmed)
                requested = false
                client.requestedTarget = nil
                client.queued = true
                client.queuetime = currentTime
                playTargetCue()
            end
        end

	-- Host pause menu moved to top of client.tick (always visible to host)

	-- Close settings UI if the player presses Pause (behave like pressing the "Close" button)
	if client.showCooldownMenu and InputPressed("pause") then
		closeHostSettingsMenu()
	end

	if toolEquipped and canUseTool and InputPressed("usetool") and not client.queued and ready and not requested and grabFree and reacquireReady and not client.showCooldownMenu then 
				if client.modeEnabled and client.modeEnabled[mode] == false then
					playErrorCue()
					client.notify(tr("hud_mode_disabled", "MODE DISABLED"))
					client.disabledFlashUntil = currentTime + 1.0
				elseif not hit then
					-- pointing into empty space: deny and play only the error sound (no notify or HUD flash)
					playErrorCue()
				else
					requested = true
					client.requestedTarget = hitpoint
					-- play local feedback sound on target acquisition
					playRequestCue()
			end
		end

		-- feedback when still on local cooldown
			if toolEquipped and canUseTool and InputPressed("usetool") and not client.queued and ready and not requested and grabFree and (not reacquireReady) and not client.showCooldownMenu then
				playErrorCue()
			client.reloadFlashUntil = currentTime + 1.0
		end
		
		if requested and InputPressed("r") and not client.queued then 
			requested = false 
			playRequestCue()
			
		end 	
	if InputPressed("r") and client.queued then
		if client.queuedNoRoomLocked then
			playErrorCue()
			client.notify(tr("hud_no_room_for_error", "NO ROOM FOR ERROR"))
			client.noRoomNopeUntil = currentTime + 1.0
		else
			-- ask the server to abort with owner id
			ServerCall("server.abort", {owner = localPlayerId})
			-- locally clear requested visuals immediately to avoid transient markers
			requested = false
			client.requestedTarget = nil
		end
		end
		
		
		--if InputPressed("h") then 
			--Explosion(hitpoint, 0.5) 
		--end 
		
	
	-- Play marker sirens with custom radius-aware attenuation.
	playMarkerSirenLoopsFrame()
end

-- queued launches are now handled by the server (server.queueStrike)
-- server will spawn the appropriate prefab after the queue delay
-- client keeps local queued UI/state and plays sounds

function client.update(dt)
	updatePostStrikeCueScheduler()
	local localPlayerId = getLocalPlayerId()

	if GetString("game.player.tool") == "bunkerbustermissile" then 
		-- compute camera & direction safely (don't rely on tick to have run first)
		local camT = GetPlayerCameraTransform()
		local eyeT = GetPlayerEyeTransform()
		local camDir = TransformToParentVec(eyeT, Vec(0,0,-1))
		camDir = VecNormalize(camDir)
		-- Raycast from player's eye (first-person) to determine the point under the crosshair (consistent across camera modes)
		local camHit, camDist, camNormal, camShape = QueryRaycast(eyeT.pos, camDir, 300, 0, true)
		local camHitPoint = camHit and VecAdd(eyeT.pos, VecScale(camDir, camDist)) or nil
		-- Prefer tool muzzle origin when available; otherwise fall back to camera origin
		local muzzlePos = getToolMuzzle()
		if muzzlePos then
			-- Use crosshair point as target to keep placement aligned with camera; compute distance from muzzle
			if camHitPoint then
				hit = true
				hitpoint = camHitPoint
				dist = VecLength(VecSub(muzzlePos, hitpoint))
				normal = camNormal
				shape = camShape
			else
				hit = false
				hitpoint = nil
				-- leave dist value as fallback (handled by draw logic)
			end
			-- update effective origin/dir for other code paths
			effCamPos = muzzlePos
			effDir = camDir
		else
			-- no muzzle available: fall back to camera-origin raycast
			hit, dist, normal, shape = QueryRaycast(camT.pos, camDir, 300, 0, true)
			if hit then
				hitpoint = VecAdd(camT.pos, VecScale(camDir, dist))
			else
				hitpoint = nil
			end
			-- update effective origin/dir for other code paths
			effCamPos = eyeT.pos
			effDir = camDir
		end
	end 
	
	-- spawn request particles only when we have a valid hitpoint or queued/requested target
	if requested and not client.queued then
		local p = client.requestedTarget or hitpoint
		if p then DrawRequestParticles(1, p) end
	end
	if client.queued then 
		local p = client.queuedTarget or hitpoint
		if p then
			local ownColor = client.queuedMarkerColors and client.queuedMarkerColors[localPlayerId]
			if ownColor or not getFunFlag(client.funSettings, "markerColorRandomizer", false) then
				DrawRequestParticles(ownColor or 0, p)
			end
		end
	end
	-- spawn orange smoke particles for queued markers belonging to other players
	for pid, pos in pairs(client.queuedMarkers) do
		local normalizedPid = normalizePlayerId(pid)
		if normalizedPid ~= localPlayerId and pos then
			local markerColor = client.queuedMarkerColors and client.queuedMarkerColors[normalizedPid]
			DrawRequestParticles(markerColor or {1,0.5,0}, pos)
		end
	end 

	-- Ensure marker siren plays even when tick is not called (e.g. map/UI open).
	playMarkerSirenLoopsFrame()

end

function drawHudAnchoredText(text, anchorX, topY, wordGap, referenceText, drawAsSingleString)
	local content = tostring(text or "")
	local referenceSample = tostring(referenceText or content)
	local function snapUiPixel(v)
		return math.floor((tonumber(v) or 0) + 0.5)
	end
	local function splitHudWords(value)
		local split = {}
		for part in string.gmatch(tostring(value or ""), "%S+") do
			split[#split + 1] = part
		end
		return split
	end
	local function getHudRenderedHeight(value, split)
		local measured = split or splitHudWords(value)
		if #measured <= 1 then
			local _, textHeight = UiGetTextSize(tostring(value or ""))
			return tonumber(textHeight) or 0
		end
		local tallest = 0
		for i = 1, #measured do
			local _, partHeight = UiGetTextSize(measured[i])
			partHeight = tonumber(partHeight) or 0
			if partHeight > tallest then
				tallest = partHeight
			end
		end
		return tallest
	end
	local gap = snapUiPixel(wordGap or 5)
	local baseX = snapUiPixel(anchorX)
	local baseY = snapUiPixel(topY)
	local renderWhole = drawAsSingleString == true
	local parts = renderWhole and {content} or splitHudWords(content)
	local referenceParts = renderWhole and {referenceSample} or splitHudWords(referenceSample)
	local referenceHeight = getHudRenderedHeight(referenceSample ~= "" and referenceSample or content, referenceParts)
	local contentHeight = getHudRenderedHeight(content ~= "" and content or referenceSample, parts)

	UiPush()
	UiAlign("left top")
	UiTranslate(baseX, baseY)
	if renderWhole or #parts <= 1 then
		UiTranslate(0, snapUiPixel((((tonumber(referenceHeight) or 0) - (tonumber(contentHeight) or 0)) * 0.5)))
		UiText(content)
	else
		local cursorX = 0
		for i = 1, #parts do
			local part = parts[i]
			local _, partHeight = UiGetTextSize(part)
			local partYOffset = snapUiPixel((((tonumber(referenceHeight) or 0) - (tonumber(partHeight) or 0)) * 0.5))
			UiPush()
			UiTranslate(snapUiPixel(cursorX), partYOffset)
			local w = UiText(part)
			UiPop()
			cursorX = cursorX + (tonumber(w) or 0)
			if i < #parts then
				cursorX = cursorX + gap
			end
		end
	end
	UiPop()
end


function client.draw(dt)
	if client.pendingLanguageAutoDetect and tostring(GetString(L10N.CLIENT_LANGUAGE_KEY) or "") == "" then
		local detectedLanguage, detectedNow = getTeardownLanguageCode()
		if detectedNow then
			applyClientLanguage(detectedLanguage, true)
			SetString(L10N.CLIENT_LANGUAGE_KEY, detectedLanguage, true)
			client.pendingLanguageAutoDetect = false
		end
	end
	updatePostStrikeCueScheduler()
	flushUiCueQueue()
	drawRulesBriefPanel()
	local currentTime = GetTime()
	local localPlayerId = getLocalPlayerId()
	local toolEquipped = GetString("game.player.tool") == "bunkerbustermissile"
	local canUseTool = toolEquipped and GetPlayerCanUseTool()
	local grabShape = toolEquipped and GetPlayerGrabShape() or 0
	local grabFree = (grabShape == 0)

	-- Improve text readability against bright/dark backgrounds.
	UiTextOutline(0, 0, 0, 0.35, 0.35)
	UiTextShadow(0, 0, 0, 0.2, 0.6, 0.15)
	drawOutcomeToasts()

	if toolEquipped and canUseTool then 
		local forecastPreviewActive = requested and (not client.queued) and grabFree
		local previewTarget = nil
		if requested and not client.queued then
			previewTarget = client.requestedTarget or hitpoint
		elseif client.queued then
			previewTarget = client.queuedTarget or client.queuedMarkers[localPlayerId]
		end
		local scatterChance = blastClamp(getFunNumber(client.funSettings, "strikeScatterChance", 0), 0, 100)
		local scatterRadius = blastClamp(getFunNumber(client.funSettings, "strikeScatterRadius", 0), 0, 120)
		if forecastPreviewActive and previewTarget and scatterChance > 0 and scatterRadius > 0 then
			drawScatterPreviewRingWorld(previewTarget, scatterRadius)
		end

		UiPush()
		UiColor(1,1,1)
		UiTranslate(UiWidth()/20, UiHeight()/20)
		--UiAlign("top left")
		--UiAlign("center middle")
		UiFont("bold.ttf", 24)
			local hudModeNames = {
				tr("hud_mode_bunker_buster", "MODE: Bunker Buster (R)"),
				tr("hud_mode_direct_attack", "MODE: Direct Attack (R)"),
				tr("hud_mode_cluster", "MODE: Cluster (R)")
			}
			UiText(hudModeNames[mode] or (modes[mode] or ("Mode "..mode)))
		UiTranslate(0, 30)
		local activeFunRuleCount = countActiveFunRules(client.funSettings)
		if activeFunRuleCount > 0 then
			UiFont("bold.ttf", 20)
			UiColor(1.0, 0.93, 0.62)
			UiText(tr("hud_active_fun_rules", "Active fun rules: {count}", {count = activeFunRuleCount}))
			UiTranslate(0, 28)
			UiColor(1, 1, 1)
		end
		-- match HUD font with other in-tool text (size increased)
		UiFont("bold.ttf", 22)
		local cdVal = getClientModeCooldown(mode)
		-- if the player just selected a disabled mode (transient) or selected a mode that is persistently disabled by host,
		-- show a pulsing MODE DISABLED instead of reload time
		local showDisabled = false
		if client.modeDisabledFlashUntil and currentTime < client.modeDisabledFlashUntil then showDisabled = true end
		if client.modeDisabledPersist and client.modeDisabledPersist == mode and (not client.modeEnabled or client.modeEnabled[mode] == false) then showDisabled = true end
		if showDisabled then
			local flash = (math.sin(currentTime*8) + 1) / 2
			UiColor(1, 0.6 + 0.4 * flash, 0.6 + 0.4 * flash)
			UiText(tr("hud_mode_disabled", "MODE DISABLED"))
			UiColor(1,1,1)
		else
			UiText(tr("hud_reload_time", "Reload time: {seconds}", {seconds = formatLocalizedShortSeconds(string.format("%.2f", cdVal))}))
		end
		-- show remaining local cooldown if present
		if client.reacquireCooldown and currentTime < client.reacquireCooldown then
			local rem = math.ceil(client.reacquireCooldown - currentTime)
			UiTranslate(0, 20)
			local penaltyActive = client.penaltyCooldownUntil and currentTime < client.penaltyCooldownUntil
			if penaltyActive then
				local flash = (math.sin(currentTime*8) + 1) / 2
				UiColor(1, 0.6 + 0.4 * flash, 0.6 + 0.4 * flash)
			else
				UiColor(1,0.8,0)
			end
			UiFont("bold.ttf", 22)
			UiText(penaltyActive
				and tr("hud_penalty", "PENALTY: {seconds}", {seconds = formatLocalizedShortSeconds(tostring(rem))})
				or tr("hud_reloading", "RELOADING: {seconds}", {seconds = formatLocalizedShortSeconds(tostring(rem))}))
		end
		UiPop()
		
		
		
		if (requested or client.queued) and grabFree then 
			UiPush()
			UiColor(1,1,1)
			UiAlign("center middle")
			UiTranslate(UiWidth()/2,UiHeight()/1.5)
			UiFont("bold.ttf", 24)
			if requested and not client.queued then
				UiText(tr("hud_target_acquired", "TARGET ACQUIRED"))
				UiTranslate(0, 30)
				UiFont("bold.ttf", 18)
				UiText(tr("hud_confirm_target", "LMB: CONFIRM"))
				UiTranslate(0, 30)
			else
				UiText(tr("hud_target_queued", "TARGET QUEUED"))
				UiTranslate(0, 30)
			end
			UiFont("bold.ttf", 18)
			local noRoomLocked = client.queued and (client.queuedNoRoomLocked == true)
			local showNope = noRoomLocked and currentTime < (tonumber(client.noRoomNopeUntil) or 0)
			if showNope then
				UiColor(1, 0.24, 0.24)
				UiText(tr("hud_nope", "Nope."))
			else
				UiColor(1, 1, 1)
				UiText(tr("hud_abort", "R: ABORT"))
			end
			UiPop() 
		end 
		
		if not requested and not client.queued and grabFree then 
		UiPush()
		UiColor(1,1,1)
		UiAlign("center middle")
		UiFont("bold.ttf", 24)
		UiTranslate(UiWidth()/2,UiHeight()/1.5)
		UiText(tr("hud_assign_target", "LMB: ASSIGN TARGET"))
		UiPop() 
		UiPush()
		UiFont("bold.ttf", 18)
		local crosshairHudWidthReference = "9.999m"
		local crosshairHudHeightReference = formatLocalizedShortMeters("88.888")
		local legacyCenterX = (UiWidth() / 1.9) + 25 - 32
		local referenceWidth = UiGetTextSize(crosshairHudWidthReference)
		local _, referenceHeight = UiGetTextSize(crosshairHudHeightReference)
		local crosshairHudAnchorX = math.floor((legacyCenterX - ((tonumber(referenceWidth) or 0) * 0.5)) + 0.5)
		local crosshairHudAnchorY = math.floor(((UiHeight() * 0.5) - ((tonumber(referenceHeight) or 0) * 0.5)) + 0.5)
			-- if we recently tried to interact while mode is disabled, show MODE DISABLED in HUD style
			if client.disabledFlashUntil and currentTime < client.disabledFlashUntil then
				local flash = (math.sin(currentTime*8) + 1) / 2
				local r,g,b = 1, 0.6 + 0.4 * flash, 0.6 + 0.4 * flash
				UiColor(r,g,b)
				UiFont("bold.ttf", 18)
				drawHudAnchoredText(tr("hud_mode_disabled", "MODE DISABLED"), crosshairHudAnchorX, crosshairHudAnchorY, 5, crosshairHudHeightReference)
			-- if we recently tried to interact while on cooldown, show RELOADING in HUD style
			elseif client.outOfRangeFlashUntil and currentTime < client.outOfRangeFlashUntil then
				UiColor(1,0,0)
				UiFont("bold.ttf", 18)
				drawHudAnchoredText(tr("hud_out_of_range", "OUT OF RANGE"), crosshairHudAnchorX, crosshairHudAnchorY, 5, crosshairHudHeightReference)
			elseif client.reloadFlashUntil and currentTime < client.reloadFlashUntil then
				local rem = math.ceil((client.reacquireCooldown or 0) - currentTime)
				local penaltyActive = client.penaltyCooldownUntil and currentTime < client.penaltyCooldownUntil
				if penaltyActive then
					local flash = (math.sin(currentTime*8) + 1) / 2
					UiColor(1, 0.6 + 0.4 * flash, 0.6 + 0.4 * flash)
				else
					UiColor(1,0.8,0)
				end
				UiFont("bold.ttf", 18)
				drawHudAnchoredText(
					penaltyActive
						and tr("hud_penalty", "PENALTY: {seconds}", {seconds = formatLocalizedShortSeconds(tostring(rem))})
						or tr("hud_reloading", "RELOADING: {seconds}", {seconds = formatLocalizedShortSeconds(tostring(rem))}),
					crosshairHudAnchorX,
					crosshairHudAnchorY,
					5,
					crosshairHudHeightReference,
					true
				)
			-- otherwise show distance or out-of-range as before
			elseif hit then 
				UiColor(1,1,1)
				local truncnum = string.format("%.3f", dist)
				drawHudAnchoredText(formatLocalizedShortMeters(truncnum), crosshairHudAnchorX, crosshairHudAnchorY, 5, crosshairHudHeightReference)
			else 
				if client.disabledFlashUntil and currentTime < client.disabledFlashUntil then
					local flash = (math.sin(currentTime*8) + 1) / 2
					local r,g,b = 1, 0.6 + 0.4 * flash, 0.6 + 0.4 * flash
					UiColor(r,g,b)
					drawHudAnchoredText(tr("hud_mode_disabled", "MODE DISABLED"), crosshairHudAnchorX, crosshairHudAnchorY, 5, crosshairHudHeightReference)
				else
					UiColor(1,0,0)
					drawHudAnchoredText(tr("hud_out_of_range", "OUT OF RANGE"), crosshairHudAnchorX, crosshairHudAnchorY, 5, crosshairHudHeightReference)
				end
			end 
		UiPop()
		end 

		drawStrikeForecastPanel(mode, forecastPreviewActive)
		
		-- show evacuation when the local player's queued marker is within 15 meters
		do
			-- prefer local queued marker, but if we've launched and have an active target use that while activeExpiry lasts
			local myPos = client.queuedMarkers[localPlayerId]
			local d = nil
			if myPos then
				local camPos = effCamPos or GetPlayerCameraTransform().pos
				d = VecLength(VecSub(camPos, myPos))
			else
				if client.activeTarget and client.activeExpiry and currentTime < client.activeExpiry then
					local camPos = effCamPos or GetPlayerCameraTransform().pos
					d = VecLength(VecSub(camPos, client.activeTarget))
				else
					client.activeTarget = nil
					client.activeExpiry = nil
				end
			end
			if d and d < 15 then
				UiPush()
				UiAlign("center middle")
				UiTranslate(UiWidth()/2,UiHeight()/1.35)
				-- flashing red effect for urgency
				local flash = (math.sin(currentTime*6) + 1) / 2
				UiColor(1, 0.2 + 0.8 * flash, 0.2 + 0.8 * flash)
				UiFont("bold.ttf", 18)
				UiFont("bold.ttf", 26)
			UiText(tr("hud_evacuate_strike_zone", "EVACUATE STRIKE ZONE"))
				-- show distance countdown below
				UiTranslate(0, 32)
				UiFont("bold.ttf", 20)
				UiColor(1,1,1)
				UiText(tr("hud_distance", "DISTANCE: {distance}{unit}", {distance = string.format("%.1f", d), unit = tr("unit_meters_short", "m")}))
				UiPop()
			end
		end 
	end 
	
	
	
	
	
	
	
	
	
	
	
	

	-- Settings modal (host settings are read-only for clients; language remains local)
	if client.showCooldownMenu then
		drawHostSettingsModal()
	end
	end

function DrawRequestParticles(colour, pos)
	-- guard against missing position
	local p = pos or hitpoint
	if not p then return end

	ParticleReset()
	ParticleType("smoke")
	local r,g,b
	-- accept either a color table {r,g,b} or legacy numeric flags (1 = green, else red)
	if type(colour) == "table" then
		r,g,b = colour[1] or 1, colour[2] or 1, colour[3] or 1
	elseif colour == 1 then 
		r,g,b = 0.2, 1, 0.2
	else
		r,g,b = 1, 0.2, 0.2
	end 
	ParticleColor(r, g, b)
	ParticleRadius(0.1, 0.4)
	ParticleAlpha(1.0, 0.0)
	ParticleGravity(2)
	ParticleEmissive(1, 0)
	ParticleCollide(0, 1, "constant", 0.16)
 
	local flip = math.random(0,1) 
	if flip == 0 then 
		flip = -1
	end 

	local randir = Vec(math.random()*flip, math.random()*4, math.random()*flip) 
	local finalspeed = VecAdd(randir, Vec(0.7, 0.1, 0.9))
	
	SpawnParticle(p, finalspeed, 1.5)

end

