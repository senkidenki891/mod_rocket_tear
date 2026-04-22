#version 2

local missileshapes, explosionshapes
local missilestartT, speed, bodydirection, normalbodydir
local noseT, noseP
local fixDirectionChecked = false
local debugmode = false
local damageDebugMode = false
local debrisDebugMode = false
local debrisDebugNextLogAt = 0
-- Gate global debug functions to respect file-local debugmode
local _orig_DebugPrint = DebugPrint
local _orig_DebugWatch = DebugWatch
server = server or {}
client = client or {}
client.audioDebugMode = false
client.explosionAudioDebugMode = false
DebugPrint = function(...)
	if debugmode and _orig_DebugPrint then _orig_DebugPrint(...) end
end
DebugWatch = function(...)
	if debugmode and _orig_DebugWatch then _orig_DebugWatch(...) end
end
local doexplosions, explosioncounter
local triggerTime = 0
local bunker_delay = 0.07 -- seconds to wait in Bunker Buster mode
local arm_time = 0.20 -- seconds after spawn before we accept triggers (prevents immediate self-triggering)
-- explosion strength to use for a direct-mode-equivalent blast when running in delayed (Bunker Buster) mode
local explosion_strength_direct = 10
-- Staggered marker-explosion tuning to reduce destruction spikes while preserving blast feel
local marker_explosion_strength_delay = GetFloatParam("markersdelaystrength", 2.4)
local marker_explosion_strength_direct = GetFloatParam("markersdirectstrength", 1.6)
local marker_explosion_interval = GetFloatParam("markerinterval", 0.012)
local markerLastExplosionTime = 0
local primaryBlastPos = nil
local markerSnapshotPositions = nil
local directTriggerBlastPos = nil
local markerStrengthBase = marker_explosion_strength_direct
local secondaryBlastQueued = false
local secondaryBlastDone = false
local secondaryBlastAt = 0
local secondaryBlastPos = nil
local secondaryBlastEnabled = false
local secondaryBlastStrength = explosion_strength_direct * 0.55
local warheadFinished = false
local blastFxTriggered = false
local directPostBlastDampUntil = 0
local directPostBlastDampDuration = 1.40
local VEHICLE_OCCUPANT_OPEN_DAMAGE_MUL = 0.62
local VEHICLE_OCCUPANT_COVERED_DAMAGE_MUL = 0.36
local VEHICLE_OCCUPANT_OPEN_GUARANTEED_RADIUS_MUL = 0.65
local VEHICLE_OCCUPANT_COVERED_GUARANTEED_RADIUS_MUL = 0.38
local VEHICLE_OCCUPANT_OPEN_GUARANTEED_DAMAGE_MUL = 0.72
local VEHICLE_OCCUPANT_COVERED_GUARANTEED_DAMAGE_MUL = 0.36
local GUARANTEED_BLAST_EXPOSURE_THRESHOLD = 0.14
local COVER_DAMAGE_EXPOSURE_SCALE = 0.90
local COVER_DAMAGE_MIN_EXPOSURE = 0.10
local COVER_DAMAGE_MIN_THRESHOLD = 0.025
local COVER_PROXIMITY_BLEED_MUL = 0.75
local COVER_PROXIMITY_BLEED_CAP = 0.35
local PLAYER_DAMAGE_FALLOFF_EXPONENT = 3.0
local PLAYER_DAMAGE_MAIN_DELAY = {debugName = "main_delay", innerRadius = 12.0, outerRadius = 17.5, maxDamage = 1.52, minDamage = 0.02, minExposure = 0.90, guaranteedRadius = 12.0, guaranteedDamage = 1.60, coverProtectionMul = 0.80}
local PLAYER_DAMAGE_MAIN_DIRECT = {debugName = "main_direct", innerRadius = 12.0, outerRadius = 16.5, maxDamage = 1.35, minDamage = 0.015, minExposure = 0.85, guaranteedRadius = 12.0, guaranteedDamage = 1.45}
local PLAYER_DAMAGE_MARKER_DELAY = {debugName = "marker_delay", innerRadius = 12.0, outerRadius = 17.5, maxDamage = 0.27, minDamage = 0.008, minExposure = 0.90, guaranteedRadius = 12.0, guaranteedDamage = 0.27, coverProtectionMul = 0.80}
local PLAYER_DAMAGE_MARKER_DIRECT = {debugName = "marker_direct", innerRadius = 12.0, outerRadius = 16.5, maxDamage = 0.21, minDamage = 0.006, minExposure = 0.85, guaranteedRadius = 12.0, guaranteedDamage = 0.21}
local PLAYER_DAMAGE_SECONDARY = {debugName = "secondary", innerRadius = 2.6, outerRadius = 8.4, maxDamage = 0.48, minDamage = 0.015}
local warheadShakeQueue = {}
local warheadShakeTailDuration = 4.0
local warheadShakeTailInterval = 0.08
local warheadShakeTailScale = 0.45
local warheadFlashFx = {
	queue = {},
	flashDuration = 0.22,
	warmDuration = 0.55,
	baseIntensity = 220.0
}
local explosionYieldMul = 1.0
local secondaryBlastChance = 0.0
local secondaryBlastDelay = 0.25
local debrisChaosMul = 1.0
local cinematicFxMul = 1.0
local mainExplosionStrength = explosion_strength_direct
local secondaryBlastFxMul = 0.78
local strikeCompleteMode = 2
local audioLoudnessMul = 2.0
local igniteLoopDistance = 1000.0
local igniteLoopBoostMul = 100.0
-- Match ignite-loop playback ceiling to the close explosion bank.
local igniteLoopGain = 1.65 * audioLoudnessMul * igniteLoopBoostMul
local igniteLoopCap = 2.45 * audioLoudnessMul * igniteLoopBoostMul
local igniteLoopSoftKnee = 1.35 * igniteLoopBoostMul
local igniteLoopAttackRate = GetFloatParam("igniteloopattackrate", 4.6)
local igniteLoopReleaseRate = GetFloatParam("igniteloopreleaserate", 6.0)
if igniteLoopAttackRate < 0.1 then igniteLoopAttackRate = 0.1 end
if igniteLoopReleaseRate < 0.1 then igniteLoopReleaseRate = 0.1 end
local igniteLoopSmoothedVolume = 0
local explosionNominalDistance = 340.0
local explosionSoundGain = 7.425 * audioLoudnessMul
local explosionSoundCap = 11.025 * audioLoudnessMul
local explosionSoundSoftKnee = 6.075
local explosionNearCompStart = 10.0
local explosionNearCompEnd = 30.0
local explosionNearCompMin = 0.78
local warheadExplosionAudio = {
	closeMax = 35.0,
	midMax = 110.0,
	farMax = 260.0,
	bankGain = {
		close = 1.00,
		mid = 0.94,
		far = 0.82,
		veryfar = 0.76
	},
	midNearBoostPeak = 1.00,
	midNearBoostEnd = 90.0,
	paths = {
		close = "MOD/explosion-close.ogg",
		mid = "MOD/explosion-mid.ogg",
		far = "MOD/explosion-far.ogg",
		veryfar = "MOD/explosion-veryfar.ogg"
	},
	nominalDistance = {
		close = explosionNominalDistance,
		mid = 612.0,
		far = explosionNominalDistance * 2.80,
		veryfar = explosionNominalDistance * 4.20
	},
	playbackMix = {
		close = {world = 1.00, anchor = 0.00, pull = 0.00},
		mid = {world = 1.00, anchor = 0.00, pull = 0.00},
		far = {world = 0.80, anchor = 0.18, pull = 0.80},
		veryfar = {world = 0.78, anchor = 0.24, pull = 0.88}
	}
}
local igniteLoopBroadcastInterval = 0.06
local igniteLoopBroadcastNext = 0
local igniteLoopBroadcastActive = false
local igniteLoopBroadcastLastBase = -1
local igniteLoopBroadcastLastPos = nil
local clientIgniteLoopPos = nil
local clientIgniteLoopBaseVolume = 0
local clientIgniteLoopActive = false
local clientIgniteLoopLastNetAt = 0
local clientIgniteLoopTimeout = 0.35
local igniteLoopPlaybackState = {
	fadeTime = 0.18,
	floorVolume = 0.020,
	resumeLead = 0.40,
	edgeFade = 1.0,
	wasActive = false,
	resumeProgress = 0.0,
	closeHandle = nil,
	midHandle = nil,
	farWorldHandle = nil,
	farAnchorHandle = nil,
	-- Old-build carry philosophy with new assets:
	-- close and mid are detail layers, while far is the long-range carrier.
	closeNominalMul = 0.28,
	midNominalMul = 0.58,
	farWorldNominalMul = 1.20,
	farAnchorNominalMul = 1.75,
	closeMaxGain = 1.28,
	midMaxGain = 0.96,
	farWorldMaxGain = 0.92,
	farAnchorMaxGain = 0.11,
	closeFadeStart = 180.0,
	closeFadeEnd = 300.0,
	midFadeInStart = 80.0,
	midFadeInEnd = 180.0,
	midFadeOutStart = 430.0,
	midFadeOutEnd = 560.0,
	farFadeInStart = 150.0,
	farFadeInEnd = 500.0,
	farAnchorStart = 280.0,
	farAnchorFull = 700.0,
	farAnchorTrailSeconds = 0.22,
	farAnchorTrailMin = 36.0,
	farAnchorTrailMax = 140.0,
	farCarryBoostStart = 650.0,
	farCarryBoostFull = 1000.0,
	farWorldCarryBoost = 1.18,
	farAnchorCarryBoost = 1.55,
	midFarSuppress = 0.18,
	farNearSuppressStart = 180.0,
	farNearSuppressFull = 320.0,
	pitchRefSpeed = 280.0,
	pitchApproachMax = 0.034,
	pitchRecedeMax = 0.018,
	pitchResponse = 6.0,
	closePitchMix = 0.90,
	midPitchMix = 0.64,
	farWorldPitchMix = 0.34,
	farAnchorPitchMix = 0.10,
	pitchSmoothed = 1.0,
	netPos = nil,
	netPosTime = 0,
	netVel = nil,
	duckMul = 1.0,
	duckTarget = 1.0,
	duckHoldUntil = 0.0,
	duckHoldTime = 0.22,
	duckAttackRate = 18.0,
	duckReleaseRate = 4.5,
	duckMin = 0.45
}
local igniteLoopProgressApi = {
	setChecked = false,
	setSupported = false,
	getChecked = false,
	getSupported = false
}
local blastLightRegistryPrefix = "level.bunkerbuster.cinematiclight"
local blastLightRegistrySeqKey = blastLightRegistryPrefix .. ".seq"
local strikeEventRegistryPrefix = "level.bunkerbuster.strikeevent"
local strikeEventRegistrySeqKey = strikeEventRegistryPrefix .. ".seq"
local STRIKE_TAG_OWNER = "bunkerbuster_owner"
local STRIKE_TAG_QUEUE_ID = "bunkerbuster_queueid"
local STRIKE_TAG_TARGET_X = "bunkerbuster_target_x"
local STRIKE_TAG_TARGET_Y = "bunkerbuster_target_y"
local STRIKE_TAG_TARGET_Z = "bunkerbuster_target_z"
local STRIKE_TAG_BUNKER_DELAY = "bunkerbuster_bunkerdelay"
local STRIKE_TAG_YIELD_MUL = "bunkerbuster_yieldmul"
local armed, triggered, done, starttime
local serverTarget = nil
local launchOwner = nil
local strikeQueueId = 0
local targetAcquired = false
local delaymode = true
server.propMode = false
server.propArmed = true
server.propImpactSpeed = 9.0
server.propTriggerRaycastDist = 1.2
server.propTriggerRaycastRadius = 0.12
server.propEnabledKey = "bunkerbuster.prop.warhead.enabled"
server.propPersistedKey = "bunkerbuster.prop.warhead.enabled.persisted"
server.propSavePersistedKey = "savegame.mod.bunkerbuster.prop.warhead.enabled.persisted"
local clientExplosionSounds = {}
local clientExplosionLastTime = -10.0
local clientExplosionLastPos = nil
local clientExplosionDedupWindow = 0.08
local clientExplosionDedupDistance = 8.0
dampMissileMomentum = nil

server = server or {}
client = client or {}
shared = shared or {}

local abs = math.abs
local exp = math.exp
local floor = math.floor
local max = math.max
local min = math.min
local GetTime = GetTime
local GetBodyTransform = GetBodyTransform
local GetShapeWorldTransform = GetShapeWorldTransform
local QueryRaycast = QueryRaycast
local IsHandleValid = IsHandleValid
local ClientCall = ClientCall
local Explosion = Explosion
local GetTagValue = GetTagValue
local RemoveTag = RemoveTag

local missileShapeCount = 0
local explosionShapeCount = 0
local PRIMARY_BLAST_OVERLAP_DIST_SQ = 1.0

local function fxRand(minVal, maxVal)
	return minVal + (maxVal - minVal) * math.random()
end

local function clampRange(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

local function damageDebugFmt(value)
	return string.format("%.3f", tonumber(value) or 0)
end

local function damageDebugVec(value)
	if not value then
		return "(nil)"
	end
	return string.format("(%.2f %.2f %.2f)", tonumber(value[1]) or 0, tonumber(value[2]) or 0, tonumber(value[3]) or 0)
end

local function damageDebugPrint(message)
	if damageDebugMode and _orig_DebugPrint then
		_orig_DebugPrint("[BunkerDamage][warhead] " .. tostring(message))
	end
end

local function applyCoverProtectionMul(exposure, protectionMul)
	exposure = clampRange(tonumber(exposure) or 0, 0, 1)
	protectionMul = tonumber(protectionMul) or 1.0
	if exposure <= 0 or protectionMul >= 0.999 then
		return exposure
	end
	if protectionMul <= 0 then
		return 1.0
	end
	local protection = 1.0 - exposure
	return clampRange(1.0 - protection * protectionMul, 0, 1)
end

local function isGlobalExplosionShakeEnabled()
	local raw = GetFloat("bunkerbuster.explosionShakeEnabled")
	if raw == nil then
		return true
	end
	return (tonumber(raw) or 1) ~= 0
end

local function softLimitVolume(rawVolume, knee, cap)
	rawVolume = rawVolume or 0
	if rawVolume <= 0 then
		return 0
	end
	cap = cap or rawVolume
	if cap <= 0 then
		return 0
	end
	knee = clampRange(knee or (cap * 0.5), 0, cap)
	if rawVolume <= knee then
		return rawVolume
	end

	local room = cap - knee
	if room <= 0.0001 then
		return cap
	end

	local over = rawVolume - knee
	local compressed = knee + room * (1.0 - exp(-over / room))
	return clampRange(compressed, 0, cap)
end

local function getExplosionListenerPos()
	local okPlayerCam, playerCamT = pcall(function()
		return GetPlayerCameraTransform()
	end)
	if okPlayerCam and playerCamT and playerCamT.pos then
		return playerCamT.pos
	end
	local okCam, camT = pcall(function()
		return GetCameraTransform()
	end)
	if okCam and camT and camT.pos then
		return camT.pos
	end
	local pT = GetPlayerTransform()
	if pT and pT.pos then
		return pT.pos
	end
	return nil
end

local function getExplosionDistanceVolume(explosionPos, baseVolume)
	baseVolume = baseVolume or 1.0
	local closeComp = 1.0
	if explosionPos then
		local listenerPos = getExplosionListenerPos()
		if listenerPos then
			local dist = VecLength(VecSub(listenerPos, explosionPos))
			if dist <= explosionNearCompEnd then
				if dist <= explosionNearCompStart then
					closeComp = explosionNearCompMin
				else
					local ct = (dist - explosionNearCompStart) / (explosionNearCompEnd - explosionNearCompStart)
					closeComp = explosionNearCompMin + (1.0 - explosionNearCompMin) * clampRange(ct, 0, 1)
				end
			end
		end
	end

	local raw = baseVolume * explosionSoundGain * closeComp
	return softLimitVolume(raw, explosionSoundSoftKnee, explosionSoundCap)
end

local function getExplosionListenerDistance(explosionPos)
	if not explosionPos then
		return nil, 0
	end
	local listenerPos = getExplosionListenerPos()
	if not listenerPos then
		return nil, 0
	end
	return listenerPos, VecLength(VecSub(listenerPos, explosionPos))
end

local function pickWarheadExplosionBank(dist)
	local audio = warheadExplosionAudio
	if dist < audio.closeMax then
		return "close"
	end
	if dist < audio.midMax then
		return "mid"
	end
	if dist < audio.farMax then
		return "far"
	end
	return "veryfar"
end

local function getExplosionAnchorPos(explosionPos, listenerPos, pull, velocity, trailSeconds, trailMin, trailMax)
	if velocity then
		local speedSq = VecDot(velocity, velocity)
		if speedSq > 1.0 then
			local speed = math.sqrt(speedSq)
			local trailDist = speed * (trailSeconds or 0.22)
			if trailMin and trailDist < trailMin then
				trailDist = trailMin
			end
			if trailMax and trailDist > trailMax then
				trailDist = trailMax
			end
			return VecSub(explosionPos, VecScale(velocity, trailDist / speed))
		end
		return nil
	end
	if not explosionPos or not listenerPos or not pull or pull <= 0 then
		return explosionPos
	end
	return VecAdd(explosionPos, VecScale(VecSub(listenerPos, explosionPos), clampRange(pull, 0, 1)))
end

local function getIgniteDistanceVolume(loopPos, baseVolume)
	baseVolume = baseVolume or 0.0
	if baseVolume <= 0 then
		client.audioDebugLastIgniteBaseEffective = 0
		return 0
	end
	local distanceMul = 1.0
	local _, dist = getExplosionListenerDistance(loopPos)
	if dist and dist > 0 then
		local farBaseFloor = 0.0
		if dist > 500.0 then
			if dist >= 1000.0 then
				farBaseFloor = 0.18
			else
				local floorSpan = max(1.0, 1000.0 - 500.0)
				local floorT = clampRange((dist - 500.0) / floorSpan, 0, 1)
				farBaseFloor = 0.18 * (floorT * floorT * (3.0 - 2.0 * floorT))
			end
		end
		if baseVolume < farBaseFloor then
			baseVolume = farBaseFloor
		end
		local farRef = max(1.0, igniteLoopDistance * 3.10)
		local t = clampRange(dist / farRef, 0, 1)
		distanceMul = 1.00 + (1.30 - 1.00) * ((1.0 - t) ^ 0.90)
	end
	client.audioDebugLastIgniteBaseEffective = baseVolume
	return softLimitVolume(baseVolume * distanceMul * igniteLoopGain, igniteLoopSoftKnee, igniteLoopCap)
end

local function getIgniteLayerFadeIn(distance, startDist, endDist)
	if distance <= startDist then
		return 0.0
	end
	if distance >= endDist then
		return 1.0
	end
	local span = max(1.0, endDist - startDist)
	local t = clampRange((distance - startDist) / span, 0, 1)
	return t * t * (3.0 - 2.0 * t)
end

local function getIgniteLayerFadeOut(distance, startDist, endDist)
	if distance <= startDist then
		return 1.0
	end
	if distance >= endDist then
		return 0.0
	end
	local span = max(1.0, endDist - startDist)
	local t = clampRange((distance - startDist) / span, 0, 1)
	return 1.0 - (t * t * (3.0 - 2.0 * t))
end

local function getIgniteLoopMix(loopPos)
	local playback = igniteLoopPlaybackState
	local listenerPos, dist = getExplosionListenerDistance(loopPos)
	if not dist or dist <= 0 then
		return playback.closeMaxGain, 0.0, 0.0, 0.0, loopPos
	end
	local closeMul = playback.closeMaxGain * getIgniteLayerFadeOut(dist, playback.closeFadeStart, playback.closeFadeEnd)
	local midMul = playback.midMaxGain
	midMul = midMul * getIgniteLayerFadeIn(dist, playback.midFadeInStart, playback.midFadeInEnd)
	midMul = midMul * getIgniteLayerFadeOut(dist, playback.midFadeOutStart, playback.midFadeOutEnd)
	local farWorldMul = playback.farWorldMaxGain * getIgniteLayerFadeIn(dist, playback.farFadeInStart, playback.farFadeInEnd)
	local farAnchorMul = playback.farAnchorMaxGain * getIgniteLayerFadeIn(dist, playback.farAnchorStart, playback.farAnchorFull)
	local farNearSuppress = getIgniteLayerFadeIn(dist, playback.farNearSuppressStart or playback.farFadeInStart, playback.farNearSuppressFull or playback.farFadeInEnd)
	farWorldMul = farWorldMul * farNearSuppress
	farAnchorMul = farAnchorMul * farNearSuppress
	local farCarryBias = getIgniteLayerFadeIn(dist, playback.farCarryBoostStart or playback.farFadeInStart, playback.farCarryBoostFull or playback.farAnchorFull)
	if farCarryBias > 0 then
		local worldCarry = 1.0 + (((playback.farWorldCarryBoost or 1.0) - 1.0) * farCarryBias)
		local anchorCarry = 1.0 + (((playback.farAnchorCarryBoost or 1.0) - 1.0) * farCarryBias)
		farWorldMul = farWorldMul * worldCarry
		farAnchorMul = farAnchorMul * anchorCarry
		midMul = midMul * (1.0 - ((playback.midFarSuppress or 0.0) * farCarryBias))
	end
	local totalMul = closeMul + midMul + farWorldMul + farAnchorMul
	if totalMul > 1.0 then
		closeMul = closeMul / totalMul
		midMul = midMul / totalMul
		farWorldMul = farWorldMul / totalMul
		farAnchorMul = farAnchorMul / totalMul
	end
	local farAnchorPos = nil
	if farAnchorMul > 0.001 then
		farAnchorPos = getExplosionAnchorPos(
			loopPos,
			nil,
			nil,
			playback.netVel,
			playback.farAnchorTrailSeconds,
			playback.farAnchorTrailMin,
			playback.farAnchorTrailMax
		)
	end
	return closeMul, midMul, farWorldMul, farAnchorMul, farAnchorPos
end

local function trySetIgniteLoopProgress(loopHandle, progress)
	if not loopHandle or not progress or progress <= 0 then
		return
	end
	if igniteLoopProgressApi.setChecked then
		if igniteLoopProgressApi.setSupported then
			SetSoundLoopProgress(loopHandle, progress)
		end
		return
	end
	igniteLoopProgressApi.setChecked = true
	if type(SetSoundLoopProgress) ~= "function" then
		return
	end
	local ok = pcall(SetSoundLoopProgress, loopHandle, progress)
	if ok then
		igniteLoopProgressApi.setSupported = true
	end
end

local function readIgniteLoopProgress(loopHandle)
	if not loopHandle then
		return nil
	end
	if igniteLoopProgressApi.getChecked then
		if igniteLoopProgressApi.getSupported then
			return GetSoundLoopProgress(loopHandle)
		end
		return nil
	end
	igniteLoopProgressApi.getChecked = true
	if type(GetSoundLoopProgress) ~= "function" then
		return nil
	end
	local ok, progress = pcall(GetSoundLoopProgress, loopHandle)
	if ok then
		igniteLoopProgressApi.getSupported = true
		return progress
	end
	return nil
end

local function copyVec(v)
	if not v then return nil end
	return Vec(v[1], v[2], v[3])
end

function warheadApplyPerfLifecycleToHandle(handle, keepLive, cleanupReady)
	if not handle or handle == 0 then
		return
	end
	if type(IsHandleValid) == "function" and not IsHandleValid(handle) then
		return
	end
	pcall(function()
		RemoveTag(handle, "perf_keep")
		RemoveTag(handle, "leave_me_alone")
		RemoveTag(handle, "perf_cleanup_ok")
		if keepLive then
			SetTag(handle, "perf_keep")
			SetTag(handle, "leave_me_alone")
		elseif cleanupReady then
			SetTag(handle, "perf_cleanup_ok")
		end
	end)
end

function warheadMarkCleanupProtection(keepLive, cleanupReady)
	local seen = {}
	local function apply(handle)
		if handle and handle ~= 0 and not seen[handle] then
			seen[handle] = true
			warheadApplyPerfLifecycleToHandle(handle, keepLive, cleanupReady)
		end
	end

	apply(missilebody)
	apply(housing)
	apply(warhead)
	if missileshapes then
		for i = 1, #missileshapes do
			apply(missileshapes[i])
		end
	end
end

function isWarheadPropEnabled()
	local persisted = (GetFloat(server.propPersistedKey) == 1) or (GetFloat(server.propSavePersistedKey) == 1)
	local rawValue = GetFloat(server.propEnabledKey)
	if not persisted and rawValue == nil then
		return true
	end
	return (tonumber(rawValue) or 1) ~= 0
end

function getWarheadPropDirection()
	if missilebody and missilebody ~= 0 and IsHandleValid(missilebody) then
		local bodyVel = GetBodyVelocity(missilebody) or Vec(0, 0, 0)
		if VecDot(bodyVel, bodyVel) > 0.0001 then
			return VecNormalize(bodyVel), VecLength(bodyVel)
		end
		local bodyT = GetBodyTransform(missilebody)
		local forward = TransformToParentVec(bodyT, Vec(0, 0, 1))
		if VecDot(forward, forward) > 0.0001 then
			return VecNormalize(forward), 0
		end
	end
	return Vec(0, 0, 1), 0
end

function updateWarheadNoseState()
	if warhead and warhead ~= 0 and IsHandleValid(warhead) then
		noseT = GetShapeWorldTransform(warhead)
		noseP = noseT.pos
		return true
	end
	if missilebody and missilebody ~= 0 and IsHandleValid(missilebody) then
		noseT = GetBodyTransform(missilebody)
		noseP = TransformToParentPoint(noseT, Vec(0.0, 0.3, 2.98))
		return false
	end
	noseT = nil
	noseP = noseP or Vec(0, 0, 0)
	return false
end

function triggerWarheadPropDetonation(currentTime, blastPos, hitShape)
	server.directTriggerImpactShape = hitShape or 0
	server.directTriggerImpactBody = 0
	if type(GetShapeBody) == "function" and server.directTriggerImpactShape and server.directTriggerImpactShape ~= 0 then
		local okBody, impactBody = pcall(function()
			return GetShapeBody(server.directTriggerImpactShape)
		end)
		if okBody and impactBody and impactBody ~= 0 then
			server.directTriggerImpactBody = impactBody
		end
	end
	triggered = true
	triggerTime = currentTime
	directTriggerBlastPos = copyVec(blastPos or noseP)
	dampMissileMomentum(0.72, 14.0, 0.42)
	if debugmode then
		DebugPrint("[Warhead] prop triggered at " .. VecStr(directTriggerBlastPos or noseP) .. " time=" .. tostring(triggerTime))
	end
end

local function forEachConnectedPlayer(visitor)
	if type(visitor) ~= "function" then
		return
	end
	if type(_G.GetAllPlayers) == "function" then
		local players = GetAllPlayers() or {}
		for i = 1, #players do
			visitor(players[i])
		end
		return
	end
	if type(Players) == "function" then
		for playerId in Players() do
			visitor(playerId)
		end
	end
end

local function rejectBodyList(bodies)
	if type(QueryRejectBodies) ~= "function" or type(bodies) ~= "table" then
		return
	end
	local valid = {}
	for i = 1, #bodies do
		local body = bodies[i]
		if body and body ~= 0 then
			valid[#valid + 1] = body
		end
	end
	if #valid > 0 then
		QueryRejectBodies(valid)
	end
end

local function appendValidBodies(dst, bodies)
	if type(dst) ~= "table" or type(bodies) ~= "table" then
		return
	end
	for i = 1, #bodies do
		local body = bodies[i]
		if body and body ~= 0 then
			dst[#dst + 1] = body
		end
	end
end

local function buildBlastRejectBodies(baseBodies, playerId)
	local merged = {}
	appendValidBodies(merged, baseBodies)
	if type(_G.GetPlayerBodies) == "function" then
		appendValidBodies(merged, GetPlayerBodies(playerId))
	end
	if #merged > 0 then
		return merged
	end
	return nil
end

local function isBlastPathClear(blastPos, targetPos, playerId, rejectBodies)
	local delta = VecSub(targetPos, blastPos)
	local dist = VecLength(delta)
	if dist <= 0.05 then
		return true
	end
	local dir = VecScale(delta, 1 / dist)
	local origin = blastPos
	if dist > 0.35 then
		origin = VecAdd(blastPos, VecScale(dir, 0.35))
		dist = dist - 0.35
	end
	if type(QueryRejectPlayer) == "function" then
		QueryRejectPlayer(playerId)
	end
	if type(QueryRejectBody) == "function" and missilebody and missilebody ~= 0 then
		QueryRejectBody(missilebody)
	end
	-- Ignore debris-threshold small pieces so shattered ground clutter does not count as real blast cover.
	if type(QueryRequire) == "function" then
		QueryRequire("physical large")
	end
	rejectBodyList(rejectBodies)
	local hit, hitDist = QueryRaycast(origin, dir, dist, 0.12, false)
	return (not hit) or hitDist >= dist - 0.10
end

local function getVehicleOccupantProtection(blastPos, playerId, playerCenterPos, rejectBodies)
	if not blastPos or type(_G.GetPlayerVehicle) ~= "function" then
		return 1.0, 1.0, 1.0, "none"
	end
	local vehicle = GetPlayerVehicle(playerId)
	if not vehicle or vehicle == 0 then
		return 1.0, 1.0, 1.0, "none"
	end

	local samplePos = playerCenterPos
	if type(_G.GetVehicleTransform) == "function" and type(_G.GetVehicleDriverPos) == "function" then
		local okVehicle, vehicleT = pcall(function()
			return GetVehicleTransform(vehicle)
		end)
		local okDriver, driverLocalPos = pcall(function()
			return GetVehicleDriverPos(vehicle)
		end)
		if okVehicle and vehicleT and vehicleT.pos and okDriver and driverLocalPos then
			samplePos = TransformToParentPoint(vehicleT, driverLocalPos)
		end
	end

	if isBlastPathClear(blastPos, samplePos, playerId, rejectBodies) then
		return VEHICLE_OCCUPANT_OPEN_DAMAGE_MUL, VEHICLE_OCCUPANT_OPEN_GUARANTEED_RADIUS_MUL, VEHICLE_OCCUPANT_OPEN_GUARANTEED_DAMAGE_MUL, "open"
	end
	return VEHICLE_OCCUPANT_COVERED_DAMAGE_MUL, VEHICLE_OCCUPANT_COVERED_GUARANTEED_RADIUS_MUL, VEHICLE_OCCUPANT_COVERED_GUARANTEED_DAMAGE_MUL, "covered"
end

local function getGuaranteedBlastExposure(blastPos, playerId, playerCenterPos, rejectBodies)
	if not blastPos or not playerCenterPos then
		return 0
	end

	local delta = VecSub(playerCenterPos, blastPos)
	local flatDir = Vec(delta[1], 0, delta[3])
	local flatLen = VecLength(flatDir)
	local side = Vec(1, 0, 0)
	if flatLen > 0.001 then
		side = Vec(flatDir[3] / flatLen, 0, -flatDir[1] / flatLen)
	end

	-- Lift guaranteed-exposure sampling above ground contact so floor-level detonations
	-- do not read as blocked in open space, while real cover still blocks the rays.
	local originBase = Vec(blastPos[1], blastPos[2] + 0.85, blastPos[3])
	local originOffsets = {
		Vec(0, 0, 0),
		VecScale(side, 0.65),
		VecScale(side, -0.65),
		Vec(0, 0.45, 0),
		VecAdd(VecScale(side, 0.45), Vec(0, 0.25, 0)),
		VecAdd(VecScale(side, -0.45), Vec(0, 0.25, 0))
	}
	local targetOffsets = {
		Vec(0, 0.00, 0),
		Vec(0, 0.35, 0),
		Vec(0, -0.35, 0)
	}

	local visible = 0
	local total = 0
	for i = 1, #originOffsets do
		local origin = VecAdd(originBase, originOffsets[i])
		for j = 1, #targetOffsets do
			total = total + 1
			local target = VecAdd(playerCenterPos, targetOffsets[j])
			if isBlastPathClear(origin, target, playerId, rejectBodies) then
				visible = visible + 1
			end
		end
	end

	if total <= 0 then
		return 0
	end
	return visible / total
end

local function applyPlayerBlastDamage(blastPos, preset, damageMul, rejectBodies)
	if not blastPos or type(_G.ApplyPlayerDamage) ~= "function" or type(preset) ~= "table" then
		return
	end
	local innerRadius = tonumber(preset.innerRadius) or 0
	local outerRadius = tonumber(preset.outerRadius) or innerRadius
	local scale = tonumber(damageMul) or 1.0
	local maxDamage = (tonumber(preset.maxDamage) or 0) * scale
	local minDamage = (tonumber(preset.minDamage) or 0) * scale
	local guaranteedRadius = tonumber(preset.guaranteedRadius) or 0
	local guaranteedDamage = (tonumber(preset.guaranteedDamage) or maxDamage) * scale
	local maxRelevantRadius = max(outerRadius, guaranteedRadius)
	local presetName = tostring(preset.debugName or "unknown")
	if outerRadius <= 0 or (maxDamage <= 0 and minDamage <= 0) then
		return
	end

	forEachConnectedPlayer(function(playerId)
		local okPlayer, playerT = pcall(function()
			return GetPlayerTransform(playerId)
		end)
		if not okPlayer or not playerT or not playerT.pos then
			return
		end
		local playerCenterPos = Vec(playerT.pos[1], playerT.pos[2] + 1.0, playerT.pos[3])
		local playerCenterDist = VecLength(VecSub(playerCenterPos, blastPos))
		if playerCenterDist > maxRelevantRadius then
			if damageDebugMode then
				damageDebugPrint(
					presetName ..
					" result=skip_radius player=" .. tostring(playerId) ..
					" dist=" .. damageDebugFmt(playerCenterDist) ..
					" outer=" .. damageDebugFmt(outerRadius) ..
					" cover=" .. damageDebugFmt(0) ..
					" proxBleed=" .. damageDebugFmt(0) ..
					" veh=none" ..
					" blast=" .. damageDebugVec(blastPos) ..
					" playerPos=" .. damageDebugVec(playerCenterPos)
				)
			end
			return
		end
		local combinedRejectBodies = buildBlastRejectBodies(rejectBodies, playerId)
		local proximityBleedExposure = 0
		if outerRadius > 0 and playerCenterDist < outerRadius then
			local proximity = 1 - clampRange(playerCenterDist / outerRadius, 0, 1)
			proximityBleedExposure = clampRange(proximity * COVER_PROXIMITY_BLEED_MUL, 0, COVER_PROXIMITY_BLEED_CAP)
		end
		local vehicleDamageMul, vehicleGuaranteedRadiusMul, vehicleGuaranteedDamageMul, vehicleState = 1.0, 1.0, 1.0, "none"
		local vehicleProtectionChecked = false
		if guaranteedRadius > 0 and playerCenterDist <= guaranteedRadius then
			vehicleDamageMul, vehicleGuaranteedRadiusMul, vehicleGuaranteedDamageMul, vehicleState =
				getVehicleOccupantProtection(blastPos, playerId, playerCenterPos, combinedRejectBodies)
			vehicleProtectionChecked = true
		end
		local coverExposure = getGuaranteedBlastExposure(blastPos, playerId, playerCenterPos, combinedRejectBodies)
		local coverProtectionMul = clampRange(tonumber(preset.coverProtectionMul) or 1.0, 0, 1.5)
		if coverProtectionMul < 0.999 then
			coverExposure = applyCoverProtectionMul(coverExposure, coverProtectionMul)
			proximityBleedExposure = applyCoverProtectionMul(proximityBleedExposure, coverProtectionMul)
		end
		local effectiveGuaranteedRadius = guaranteedRadius * vehicleGuaranteedRadiusMul
		local effectiveGuaranteedDamage = guaranteedDamage * vehicleGuaranteedDamageMul
		if effectiveGuaranteedRadius > 0 and playerCenterDist <= effectiveGuaranteedRadius then
			local forcedDamage = effectiveGuaranteedDamage
			if coverExposure >= GUARANTEED_BLAST_EXPOSURE_THRESHOLD and forcedDamage > 0.001 then
				if damageDebugMode then
					damageDebugPrint(
						presetName ..
						" result=guaranteed_apply player=" .. tostring(playerId) ..
						" dist=" .. damageDebugFmt(playerCenterDist) ..
						" cover=" .. damageDebugFmt(coverExposure) ..
						" veh=" .. tostring(vehicleState) ..
						" vehDmgMul=" .. damageDebugFmt(vehicleDamageMul) ..
						" gRadius=" .. damageDebugFmt(effectiveGuaranteedRadius) ..
						" gDamage=" .. damageDebugFmt(forcedDamage) ..
						" blast=" .. damageDebugVec(blastPos) ..
						" playerPos=" .. damageDebugVec(playerCenterPos)
					)
				end
				ApplyPlayerDamage(playerId, forcedDamage, "explosion", tonumber(launchOwner) or 0)
				return
			end
		end

		local visibleCount = 0
		local bestVisibleDist = nil
		for i = 1, 2 do
			local sampleHeight = (i == 1) and 0.9 or 1.35
			local samplePos = Vec(playerT.pos[1], playerT.pos[2] + sampleHeight, playerT.pos[3])
			local sampleDist = VecLength(VecSub(samplePos, blastPos))
			if sampleDist <= outerRadius and isBlastPathClear(blastPos, samplePos, playerId, combinedRejectBodies) then
				visibleCount = visibleCount + 1
				if not bestVisibleDist or sampleDist < bestVisibleDist then
					bestVisibleDist = sampleDist
				end
			end
		end

		if visibleCount <= 0 or not bestVisibleDist then
			if playerCenterDist > outerRadius then
				if damageDebugMode then
					damageDebugPrint(
						presetName ..
						" result=skip_radius player=" .. tostring(playerId) ..
						" dist=" .. damageDebugFmt(playerCenterDist) ..
						" outer=" .. damageDebugFmt(outerRadius) ..
						" cover=" .. damageDebugFmt(coverExposure) ..
						" proxBleed=" .. damageDebugFmt(proximityBleedExposure) ..
						" veh=" .. tostring(vehicleState) ..
						" blast=" .. damageDebugVec(blastPos) ..
						" playerPos=" .. damageDebugVec(playerCenterPos)
					)
				end
				return
			end
			if coverExposure <= COVER_DAMAGE_MIN_THRESHOLD and proximityBleedExposure <= COVER_DAMAGE_MIN_THRESHOLD then
				if damageDebugMode then
					damageDebugPrint(
						presetName ..
						" result=skip_cover player=" .. tostring(playerId) ..
						" dist=" .. damageDebugFmt(playerCenterDist) ..
						" cover=" .. damageDebugFmt(coverExposure) ..
						" proxBleed=" .. damageDebugFmt(proximityBleedExposure) ..
						" veh=" .. tostring(vehicleState) ..
						" blast=" .. damageDebugVec(blastPos) ..
						" playerPos=" .. damageDebugVec(playerCenterPos)
					)
				end
				return
			end
			bestVisibleDist = playerCenterDist
		end

		if not vehicleProtectionChecked then
			vehicleDamageMul, vehicleGuaranteedRadiusMul, vehicleGuaranteedDamageMul, vehicleState =
				getVehicleOccupantProtection(blastPos, playerId, playerCenterPos, combinedRejectBodies)
		end
		local exposure = visibleCount / 2
		local coverBleedExposure = clampRange(max(coverExposure * COVER_DAMAGE_EXPOSURE_SCALE, proximityBleedExposure), 0, 1)
		if coverBleedExposure > exposure then
			exposure = coverBleedExposure
		end
		if visibleCount <= 0 and exposure < COVER_DAMAGE_MIN_EXPOSURE then
			exposure = COVER_DAMAGE_MIN_EXPOSURE
		end
		local minExposure = clampRange(tonumber(preset.minExposure) or 0, 0, 1)
		if minExposure > 0 then
			local exposureEvidence = clampRange(max(visibleCount / 2, coverExposure, proximityBleedExposure), 0, 1)
			local effectiveMinExposure = minExposure * exposureEvidence
			if exposure < effectiveMinExposure then
				exposure = effectiveMinExposure
			end
		end
		local t = 0
		if outerRadius > innerRadius and bestVisibleDist > innerRadius then
			t = clampRange((bestVisibleDist - innerRadius) / (outerRadius - innerRadius), 0, 1)
		end
		local falloff = 1 - (t ^ PLAYER_DAMAGE_FALLOFF_EXPONENT)
		local damage = (minDamage + (maxDamage - minDamage) * falloff) * exposure * vehicleDamageMul
		if damage > 0.001 then
			if damageDebugMode then
				damageDebugPrint(
					presetName ..
					" result=falloff_apply player=" .. tostring(playerId) ..
					" dist=" .. damageDebugFmt(playerCenterDist) ..
					" best=" .. damageDebugFmt(bestVisibleDist) ..
					" cover=" .. damageDebugFmt(coverExposure) ..
					" proxBleed=" .. damageDebugFmt(proximityBleedExposure) ..
					" visible=" .. tostring(visibleCount) ..
					" exposure=" .. damageDebugFmt(exposure) ..
					" falloff=" .. damageDebugFmt(falloff) ..
					" veh=" .. tostring(vehicleState) ..
					" vehDmgMul=" .. damageDebugFmt(vehicleDamageMul) ..
					" damage=" .. damageDebugFmt(damage) ..
					" blast=" .. damageDebugVec(blastPos) ..
					" playerPos=" .. damageDebugVec(playerCenterPos)
				)
			end
			ApplyPlayerDamage(playerId, damage, "explosion", tonumber(launchOwner) or 0)
		else
			if damageDebugMode then
				damageDebugPrint(
					presetName ..
					" result=skip_low_damage player=" .. tostring(playerId) ..
					" dist=" .. damageDebugFmt(playerCenterDist) ..
					" best=" .. damageDebugFmt(bestVisibleDist) ..
					" cover=" .. damageDebugFmt(coverExposure) ..
					" proxBleed=" .. damageDebugFmt(proximityBleedExposure) ..
					" visible=" .. tostring(visibleCount) ..
					" exposure=" .. damageDebugFmt(exposure) ..
					" falloff=" .. damageDebugFmt(falloff) ..
					" veh=" .. tostring(vehicleState) ..
					" vehDmgMul=" .. damageDebugFmt(vehicleDamageMul)
				)
			end
		end
	end)
end

local function readStrikeTagNumber(handle, tag)
	if not handle or handle == 0 or not IsHandleValid(handle) then
		return nil
	end
	local value = GetTagValue(handle, tag)
	if not value or value == "" then
		return nil
	end
	return tonumber(value)
end

local function readStrikeTaggedTarget(handle)
	local x = readStrikeTagNumber(handle, STRIKE_TAG_TARGET_X)
	local y = readStrikeTagNumber(handle, STRIKE_TAG_TARGET_Y)
	local z = readStrikeTagNumber(handle, STRIKE_TAG_TARGET_Z)
	if x and y and z then
		return Vec(x, y, z)
	end
	return nil
end

local function applyWarheadBodyMetadata(handle)
	local taggedOwner = readStrikeTagNumber(handle, STRIKE_TAG_OWNER)
	if taggedOwner and taggedOwner > 0 then
		launchOwner = taggedOwner
	end
	local taggedQueueId = readStrikeTagNumber(handle, STRIKE_TAG_QUEUE_ID)
	if taggedQueueId and taggedQueueId > 0 then
		strikeQueueId = taggedQueueId
	end
	if delaymode then
		local taggedDelay = readStrikeTagNumber(handle, STRIKE_TAG_BUNKER_DELAY)
		if taggedDelay then
			bunker_delay = clampRange(taggedDelay, 0.03, 5.0)
		end
	end
	local taggedYield = readStrikeTagNumber(handle, STRIKE_TAG_YIELD_MUL)
	if taggedYield then
		explosionYieldMul = clampRange(taggedYield, 0.2, 2.8)
		markerStrengthBase = ((delaymode and marker_explosion_strength_delay) or marker_explosion_strength_direct) * explosionYieldMul
		mainExplosionStrength = explosion_strength_direct * explosionYieldMul
		secondaryBlastStrength = mainExplosionStrength * 0.55
	end
	return readStrikeTaggedTarget(handle)
end

local function applyTrackedWarheadTarget(targetVec, originPos)
	if not targetVec then
		return false
	end
	serverTarget = targetVec
	targetAcquired = true
	local sourcePos = originPos
	if (not sourcePos) and missilebody and missilebody ~= 0 and IsHandleValid(missilebody) then
		local bodyT = GetBodyTransform(missilebody)
		sourcePos = bodyT and bodyT.pos or nil
	end
	if (not sourcePos) and missilestartT then
		sourcePos = missilestartT.pos
	end
	if not sourcePos then
		return false
	end
	normalbodydir = VecNormalize(VecSub(targetVec, sourcePos))
	bodynewvel = VecScale(normalbodydir, speed)
	fixDirectionChecked = false
	return true
end

local function shouldBroadcastIgniteLoop(now, loopPos, baseVolume, active)
	if now >= igniteLoopBroadcastNext then
		return true
	end
	if active ~= igniteLoopBroadcastActive then
		return true
	end
	if abs((baseVolume or 0) - (igniteLoopBroadcastLastBase or -1)) > 0.08 then
		return true
	end
	if loopPos and igniteLoopBroadcastLastPos then
		local delta = VecSub(loopPos, igniteLoopBroadcastLastPos)
		if VecDot(delta, delta) > 36.0 then
			return true
		end
	elseif loopPos ~= igniteLoopBroadcastLastPos then
		return true
	end
	return false
end

local function broadcastWarheadIgniteLoop(loopPos, baseVolume, active, force, now)
	now = now or GetTime()
	if (not force) and (not shouldBroadcastIgniteLoop(now, loopPos, baseVolume, active)) then
		return
	end
	ClientCall(0, "client.updateWarheadIgniteLoop", loopPos, baseVolume or 0, active and 1 or 0)
	igniteLoopBroadcastActive = active and true or false
	igniteLoopBroadcastLastBase = baseVolume or 0
	igniteLoopBroadcastLastPos = copyVec(loopPos)
	igniteLoopBroadcastNext = now + igniteLoopBroadcastInterval
end

local function updateClientIgniteLoop(dt)
	local playback = igniteLoopPlaybackState
	if not playback.closeHandle then
		playback.closeHandle = LoadLoop("MOD/igniteloop-close.ogg", igniteLoopDistance * playback.closeNominalMul)
	end
	if not playback.midHandle then
		playback.midHandle = LoadLoop("MOD/igniteloop-mid.ogg", igniteLoopDistance * playback.midNominalMul)
	end
	if not playback.farWorldHandle then
		playback.farWorldHandle = LoadLoop("MOD/igniteloop-far.ogg", igniteLoopDistance * playback.farWorldNominalMul)
	end
	if not playback.farAnchorHandle then
		playback.farAnchorHandle = LoadLoop("MOD/igniteloop-far.ogg", igniteLoopDistance * playback.farAnchorNominalMul)
	end
	if (not playback.closeHandle) and (not playback.midHandle) and (not playback.farWorldHandle) and (not playback.farAnchorHandle) then
		return
	end

	local now = GetTime()
	local activeNow = clientIgniteLoopActive and (now - (clientIgniteLoopLastNetAt or 0) <= clientIgniteLoopTimeout)
	local targetVol = 0
	local listenerDist = nil
	if activeNow and clientIgniteLoopPos then
		targetVol = getIgniteDistanceVolume(clientIgniteLoopPos, clientIgniteLoopBaseVolume or 0)
		_, listenerDist = getExplosionListenerDistance(clientIgniteLoopPos)
	end
	local risingEdge = activeNow and (not playback.wasActive)
	local fallingEdge = (not activeNow) and playback.wasActive
	if risingEdge then
		playback.edgeFade = 0.0
		client.audioDebugNextIgniteLogAt = 0
		local resumeAt = math.max(playback.resumeLead or 0.0, playback.resumeProgress or 0.0)
		trySetIgniteLoopProgress(playback.closeHandle, resumeAt)
		trySetIgniteLoopProgress(playback.midHandle, resumeAt)
		trySetIgniteLoopProgress(playback.farWorldHandle, resumeAt)
		trySetIgniteLoopProgress(playback.farAnchorHandle, resumeAt)
		if (client and client.audioDebugMode) ~= false and _orig_DebugPrint then
			_orig_DebugPrint("[BunkerAudio][warhead] " .. string.format(
				"ignite_start dist=%.1f base=%.3f eff=%.3f gain=%.3f cap=%.3f knee=%.3f boost=%.2f",
				tonumber(listenerDist) or -1,
				tonumber(clientIgniteLoopBaseVolume) or 0,
				tonumber(client.audioDebugLastIgniteBaseEffective) or 0,
				tonumber(igniteLoopGain) or 0,
				tonumber(igniteLoopCap) or 0,
				tonumber(igniteLoopSoftKnee) or 0,
				tonumber(igniteLoopBoostMul) or 1
			))
		end
	elseif activeNow then
		playback.edgeFade = clampRange(playback.edgeFade + ((dt or GetTimeStep()) / playback.fadeTime), 0, 1)
	else
		playback.edgeFade = 1.0
	end
	local rate = (targetVol > igniteLoopSmoothedVolume) and igniteLoopAttackRate or igniteLoopReleaseRate
	local alpha = clampRange((dt or GetTimeStep()) * rate, 0, 1)
	igniteLoopSmoothedVolume = igniteLoopSmoothedVolume + (targetVol - igniteLoopSmoothedVolume) * alpha
	local loopVol = igniteLoopSmoothedVolume * playback.edgeFade
	if clientIgniteLoopPos and (activeNow or loopVol > 0.001) then
		local playVol = loopVol
		if activeNow and targetVol > 0.001 then
			local edgeFloor = clampRange(playback.edgeFade, 0, 1)
			local runningFloor = playback.floorVolume * edgeFloor * edgeFloor
			if playVol < runningFloor then
				playVol = runningFloor
			end
		end
		local duckGoal = 1.0
		if now < (playback.duckHoldUntil or 0.0) then
			duckGoal = playback.duckTarget or 1.0
		else
			playback.duckTarget = 1.0
		end
		local duckCurrent = playback.duckMul or 1.0
		local duckRate = duckGoal < duckCurrent and (playback.duckAttackRate or 18.0) or (playback.duckReleaseRate or 4.5)
		local duckAlpha = clampRange((dt or GetTimeStep()) * duckRate, 0, 1)
		duckCurrent = duckCurrent + (duckGoal - duckCurrent) * duckAlpha
		playback.duckMul = clampRange(duckCurrent, playback.duckMin or 0.45, 1.0)
		playVol = playVol * playback.duckMul
		local closeMul, midMul, farWorldMul, farAnchorMul, farAnchorPos = getIgniteLoopMix(clientIgniteLoopPos)
		local closeVol = playVol * closeMul
		local midVol = playVol * midMul
		local farWorldVol = playVol * farWorldMul
		local farAnchorVol = playVol * farAnchorMul
		local listenerPos = getExplosionListenerPos()
		local pitchTarget = 1.0
		local radialVel = 0.0
		if clientIgniteLoopPos and listenerPos and playback.netVel then
			local toListener = VecSub(listenerPos, clientIgniteLoopPos)
			local distSq = VecDot(toListener, toListener)
			if distSq > 0.0001 then
				local dirToListener = VecScale(toListener, 1.0 / math.sqrt(distSq))
				radialVel = VecDot(playback.netVel, dirToListener)
				local radialNorm = clampRange(radialVel / (playback.pitchRefSpeed or 280.0), -1, 1)
				if radialNorm >= 0 then
					pitchTarget = 1.0 + ((playback.pitchApproachMax or 0.034) * radialNorm)
				else
					pitchTarget = 1.0 - ((playback.pitchRecedeMax or 0.018) * (-radialNorm))
				end
			end
		end
		local pitchAlpha = clampRange((dt or GetTimeStep()) * (playback.pitchResponse or 6.0), 0, 1)
		playback.pitchSmoothed = (playback.pitchSmoothed or 1.0) + (pitchTarget - (playback.pitchSmoothed or 1.0)) * pitchAlpha
		local pitchOffset = (playback.pitchSmoothed or 1.0) - 1.0
		local closePitch = 1.0 + (pitchOffset * (playback.closePitchMix or 0.90))
		local midPitch = 1.0 + (pitchOffset * (playback.midPitchMix or 0.64))
		local farWorldPitch = 1.0 + (pitchOffset * (playback.farWorldPitchMix or 0.28))
		local farAnchorPitch = 1.0 + (pitchOffset * (playback.farAnchorPitchMix or 0.16))
		client.audioDebugLastIgniteAt = now
		client.audioDebugLastIgniteDist = listenerDist
		client.audioDebugLastIgniteTarget = targetVol
		client.audioDebugLastIgnitePlay = playVol
		client.audioDebugLastIgniteClose = closeVol
		client.audioDebugLastIgniteMid = midVol
		client.audioDebugLastIgniteFar = farWorldVol + farAnchorVol
		client.audioDebugLastIgnitePitch = playback.pitchSmoothed or 1.0
		client.audioDebugLastIgniteRadialVel = radialVel
		if playback.closeHandle and closeVol > 0.001 then
			PlayLoop(playback.closeHandle, clientIgniteLoopPos, closeVol, true, closePitch)
		end
		if playback.midHandle and midVol > 0.001 then
			PlayLoop(playback.midHandle, clientIgniteLoopPos, midVol, true, midPitch)
		end
		if playback.farWorldHandle and farWorldVol > 0.001 then
			PlayLoop(playback.farWorldHandle, clientIgniteLoopPos, farWorldVol, true, farWorldPitch)
		end
		if playback.farAnchorHandle and farAnchorVol > 0.001 and farAnchorPos then
			PlayLoop(playback.farAnchorHandle, farAnchorPos, farAnchorVol, true, farAnchorPitch)
		end
		if (client and client.audioDebugMode) ~= false and _orig_DebugPrint and now >= (client.audioDebugNextIgniteLogAt or 0) then
			_orig_DebugPrint("[BunkerAudio][warhead] " .. string.format(
				"ignite_mix dist=%.1f base=%.3f eff=%.3f target=%.3f smooth=%.3f play=%.3f close=%.3f mid=%.3f far_world=%.3f far_anchor=%.3f pitch=%.3f rv=%.1f duck=%.3f",
				tonumber(listenerDist) or -1,
				tonumber(clientIgniteLoopBaseVolume) or 0,
				tonumber(client.audioDebugLastIgniteBaseEffective) or 0,
				tonumber(targetVol) or 0,
				tonumber(igniteLoopSmoothedVolume) or 0,
				tonumber(playVol) or 0,
				tonumber(closeVol) or 0,
				tonumber(midVol) or 0,
				tonumber(farWorldVol) or 0,
				tonumber(farAnchorVol) or 0,
				tonumber(playback.pitchSmoothed) or 1.0,
				tonumber(radialVel) or 0,
				tonumber(playback.duckMul) or 1.0
			))
			client.audioDebugNextIgniteLogAt = now + (client.audioDebugIgniteLogInterval or 0.35)
		end
		local progress = readIgniteLoopProgress(playback.closeHandle)
		if (not progress or progress < 0) and playback.midHandle then
			progress = readIgniteLoopProgress(playback.midHandle)
		end
		if (not progress or progress < 0) and playback.farWorldHandle then
			progress = readIgniteLoopProgress(playback.farWorldHandle)
		end
		if (not progress or progress < 0) and playback.farAnchorHandle then
			progress = readIgniteLoopProgress(playback.farAnchorHandle)
		end
		if progress and progress >= 0 then
			playback.resumeProgress = progress
		end
	elseif fallingEdge then
		if (client and client.audioDebugMode) ~= false and _orig_DebugPrint then
			_orig_DebugPrint("[BunkerAudio][warhead] " .. string.format(
				"ignite_stop dist=%.1f smooth=%.3f",
				tonumber(listenerDist) or -1,
				tonumber(igniteLoopSmoothedVolume) or 0
			))
		end
		local progress = readIgniteLoopProgress(playback.closeHandle)
		if (not progress or progress < 0) and playback.midHandle then
			progress = readIgniteLoopProgress(playback.midHandle)
		end
		if (not progress or progress < 0) and playback.farWorldHandle then
			progress = readIgniteLoopProgress(playback.farWorldHandle)
		end
		if (not progress or progress < 0) and playback.farAnchorHandle then
			progress = readIgniteLoopProgress(playback.farAnchorHandle)
		end
		if progress and progress >= 0 then
			playback.resumeProgress = progress
		end
	end
	playback.wasActive = activeNow and true or false
end

dampMissileMomentum = function(linearScale, maxSpeed, angularScale)
	linearScale = linearScale or 0.45
	maxSpeed = maxSpeed or 10.0
	angularScale = angularScale or 0.35
	local chaos = clampRange(debrisChaosMul or 1.0, 0.35, 3.0)
	local chaosScale = 0.82 + 0.28 * chaos
	linearScale = linearScale * chaosScale
	maxSpeed = maxSpeed * chaosScale
	angularScale = angularScale * (0.78 + 0.36 * chaos)

	local currentVel = bodynewvel or Vec(0, 0, 0)
	if missilebody and IsHandleValid(missilebody) then
		local okVel, bodyVel = pcall(function()
			return GetBodyVelocity(missilebody)
		end)
		if okVel and bodyVel then
			currentVel = bodyVel
		end
	end

	local currentLen = VecLength(currentVel)
	local dampedVel = VecScale(currentVel, linearScale)
	local dampedLen = VecLength(dampedVel)

	if dampedLen > maxSpeed and dampedLen > 0.0001 then
		dampedVel = VecScale(VecNormalize(dampedVel), maxSpeed)
		dampedLen = maxSpeed
	end

	-- Keep visible residual drift after detonation instead of a hard freeze.
	if currentLen > 1.0 and dampedLen < 1.25 then
		dampedVel = VecScale(VecNormalize(currentVel), 1.25)
	end

	bodynewvel = dampedVel
	if missilebody and IsHandleValid(missilebody) then
		SetBodyVelocity(missilebody, bodynewvel)
		pcall(function()
			local av = GetBodyAngularVelocity(missilebody)
			if av then
				SetBodyAngularVelocity(missilebody, VecScale(av, angularScale))
			end
		end)
	end
end

local function applyDirectPostBlastMomentumControl(currentTime)
	if delaymode then
		return
	end
	if (directPostBlastDampUntil or 0) <= 0 then
		return
	end
	if currentTime > directPostBlastDampUntil then
		directPostBlastDampUntil = 0
		return
	end
	if not missilebody or not IsHandleValid(missilebody) then
		if debrisDebugMode and _orig_DebugPrint and currentTime >= (debrisDebugNextLogAt or 0) then
			_orig_DebugPrint(
				"[BunkerDebris][warhead] event=controller_missing body=" .. tostring(missilebody) ..
				" until=" .. damageDebugFmt(directPostBlastDampUntil or 0)
			)
			debrisDebugNextLogAt = currentTime + 0.20
		end
		return
	end

	local vel = GetBodyVelocity(missilebody) or Vec(0, 0, 0)
	local forwardDir = normalbodydir
	if (not forwardDir) or VecLength(forwardDir) < 0.001 then
		local bT = GetBodyTransform(missilebody)
		if bT then
			forwardDir = VecNormalize(TransformToParentVec(bT, Vec(0, 0, 1)))
		end
	end
	if (not forwardDir) or VecLength(forwardDir) < 0.001 then
		forwardDir = Vec(0, 0, 1)
	end

	local startedAt = directPostBlastDampUntil - directPostBlastDampDuration
	local t = clampRange((currentTime - startedAt) / directPostBlastDampDuration, 0, 1)
	local maxSpeed = 1.40 - (0.55 * t)
	local backwardKeep = 0.16 - (0.05 * t)
	local sideKeep = 0.24 - (0.08 * t)
	local chaos = clampRange(debrisChaosMul or 1.0, 0.35, 3.0)
	local chaosScale = 0.88 + 0.14 * chaos
	maxSpeed = maxSpeed * chaosScale
	backwardKeep = backwardKeep * (0.88 + 0.08 * chaos)
	sideKeep = sideKeep * (0.90 + 0.10 * chaos)

	local axial = VecDot(vel, forwardDir)
	local forwardPart = Vec(0, 0, 0)
	local backwardPart = VecScale(forwardDir, min(0, axial) * backwardKeep)
	local lateralPart = VecScale(VecSub(vel, VecScale(forwardDir, axial)), sideKeep)

	local controlledVel = VecAdd(VecAdd(forwardPart, backwardPart), lateralPart)
	local controlledLen = VecLength(controlledVel)
	if controlledLen > maxSpeed and controlledLen > 0.0001 then
		controlledVel = VecScale(VecNormalize(controlledVel), maxSpeed)
	end
	if controlledLen < 0.24 and VecLength(lateralPart) > 0.0001 then
		controlledVel = VecScale(VecNormalize(lateralPart), 0.24)
	end

	bodynewvel = controlledVel
	SetBodyVelocity(missilebody, controlledVel)
	pcall(function()
		local av = GetBodyAngularVelocity(missilebody)
		if av then
			SetBodyAngularVelocity(missilebody, VecScale(av, 0.16))
		end
	end)
	if debrisDebugMode and _orig_DebugPrint and currentTime >= (debrisDebugNextLogAt or 0) then
		_orig_DebugPrint(
			"[BunkerDebris][warhead] event=controller body=" .. tostring(missilebody) ..
			" t=" .. damageDebugFmt(currentTime) ..
			" speedIn=" .. damageDebugFmt(VecLength(vel)) ..
			" speedOut=" .. damageDebugFmt(VecLength(controlledVel)) ..
			" velIn=" .. damageDebugVec(vel) ..
			" velOut=" .. damageDebugVec(controlledVel)
		)
		debrisDebugNextLogAt = currentTime + 0.08
	end
end

local function publishCinematicBlastLight(pos, scale)
	if not pos then
		return
	end

	local seq = GetInt(blastLightRegistrySeqKey) or 0
	seq = seq + 1
	local key = blastLightRegistryPrefix .. "." .. tostring(seq)
	SetFloat(key .. ".x", pos[1])
	SetFloat(key .. ".y", pos[2])
	SetFloat(key .. ".z", pos[3])
	SetFloat(key .. ".scale", scale or 1.0)
	SetInt(blastLightRegistrySeqKey, seq)
end

local function publishStrikeCompleteEvent(pos, owner, mode, queueId)
	if not pos then
		return
	end

	local seq = GetInt(strikeEventRegistrySeqKey) or 0
	seq = seq + 1
	local key = strikeEventRegistryPrefix .. "." .. tostring(seq)
	SetFloat(key .. ".x", pos[1])
	SetFloat(key .. ".y", pos[2])
	SetFloat(key .. ".z", pos[3])
	SetInt(key .. ".owner", tonumber(owner) or 0)
	SetInt(key .. ".mode", tonumber(mode) or 0)
	SetInt(key .. ".queueId", tonumber(queueId) or 0)
	SetInt(strikeEventRegistrySeqKey, seq)
end

local function getWarheadShakeAmount(explosionPos, peakAmount)
	if not explosionPos then
		return 0
	end

	local viewerPos = nil
	local okCamera, cameraT = pcall(function() return GetCameraTransform() end)
	if okCamera and cameraT and cameraT.pos then
		viewerPos = cameraT.pos
	else
		local playerT = GetPlayerTransform()
		if playerT and playerT.pos then
			viewerPos = playerT.pos
		end
	end

	if not viewerPos then
		return peakAmount
	end

	local dist = VecLength(VecSub(viewerPos, explosionPos))
	if dist >= 130 then
		return 0
	end
	if dist <= 40 then
		return peakAmount
	end

	local t = (dist - 40) / 90
	local linear = 1 - t
	local curved = linear * linear
	return peakAmount * curved
end

-- Custom detonation visuals tuned for this mod's warhead.
function client.playBunkerBlastFx(pos, delayedMode, fxScale)
	if not pos then
		return
	end

	-- Main blast visual profile.
	local paramFx = clampRange(tonumber(GetFloatParam("fxmul", 1.0)) or 1.0, 0.3, 2.4)
	local visualScale = clampRange(tonumber(fxScale) or paramFx, 0.25, 2.6)
	local intensityScale = (delayedMode and 1.05 or 0.94) * visualScale
	local repeatScale = clampRange(0.72 + 0.33 * visualScale, 0.55, 1.55)
	local repeatCount = max(18, floor((delayedMode and 50 or 42) * repeatScale + 0.5))
	local emberLoops = max(16, floor((delayedMode and 18 or 16) * clampRange(0.86 + 0.16 * visualScale, 0.8, 1.4) + 0.5))
	local coreBurstCount = max(18, floor((delayedMode and 24 or 20) * clampRange(0.78 + 0.22 * visualScale, 0.75, 1.5) + 0.5))

	for i = 1, repeatCount do
		ParticleReset()
		ParticleType("plain")
		ParticleTile(5)
		ParticleCollide(0)
		ParticleRotation(fxRand(2.0, 3.0), 0.0, "easeout")
		ParticleRadius(1.0 * intensityScale, 0.4 * intensityScale)
		ParticleDrag(0.46)
		ParticleEmissive(2.6, 0.2, "easeout")
		ParticleColor(
			fxRand(0.98, 1.0), fxRand(0.66, 0.76), fxRand(0.40, 0.48),
			fxRand(0.80, 0.90), fxRand(0.34, 0.46), fxRand(0.14, 0.22)
		)
		ParticleGravity(fxRand(2.0, 6.0))
		ParticleAlpha(1, 0, "smooth")
		SpawnParticle(
			VecAdd(pos, Vec(fxRand(-0.9, 0.9), fxRand(-0.9, 0.9), fxRand(-0.9, 0.9))),
			Vec(fxRand(-9.0, 9.0), fxRand(-2.0, 3.5), fxRand(-9.0, 9.0)),
			2.8 * intensityScale
		)

		ParticleReset()
		ParticleRotation(fxRand(2.0, 3.0), 0.0, "easeout")
		ParticleTile(5)
		ParticleType("plain")
		ParticleCollide(0)
		ParticleRadius(0.2 * intensityScale, 0.4 * intensityScale)
		ParticleDrag(0.5)
		ParticleEmissive(2.1, 0.1, "easeout")
		ParticleColor(
			fxRand(0.96, 1.0), fxRand(0.56, 0.66), fxRand(0.28, 0.36),
			fxRand(0.62, 0.74), fxRand(0.24, 0.34), fxRand(0.08, 0.15)
		)
		ParticleGravity(fxRand(1.0, 4.5))
		ParticleAlpha(1, 0, "smooth")
		SpawnParticle(
			VecAdd(pos, Vec(fxRand(-0.9, 0.9), fxRand(-0.9, 0.9), fxRand(-0.9, 0.9))),
			Vec(fxRand(-10.0, 10.0), fxRand(-3.0, 3.0), fxRand(-10.0, 10.0)),
			3.2 * intensityScale
		)

		-- Sparse smoke bursts: thicker look while still much cheaper than the original dense 10-spike loop.
		if i % 3 == 0 or i == repeatCount then
			local spike0 = Vec(fxRand(-44.0, 44.0), fxRand(-28.0, 28.0), fxRand(-44.0, 44.0))
			local spike1 = Vec(fxRand(-44.0, 44.0), fxRand(-28.0, 28.0), fxRand(-44.0, 44.0))
			local spike2 = Vec(fxRand(-36.0, 36.0), fxRand(-36.0, 36.0), fxRand(-36.0, 36.0))
			local spike3 = Vec(fxRand(-36.0, 36.0), fxRand(-36.0, 36.0), fxRand(-36.0, 36.0))
			local spike4 = Vec(fxRand(-36.0, 36.0), fxRand(-36.0, 36.0), fxRand(-36.0, 36.0))

			ParticleReset()
			ParticleType("plain")
			ParticleTile(5)
			ParticleCollide(0)
			ParticleRotation(fxRand(0.35, 1.05), 0.0, "easeout")
			ParticleRadius(
				fxRand(0.0015 * 450.0, 0.004 * 450.0) * intensityScale * 2.5,
				fxRand(0.004 * 450.0, 0.008 * 450.0) * intensityScale * 2.5
			)
			ParticleDrag(fxRand(0.40, 0.82))
			ParticleEmissive(0, 0)
			ParticleColor(
				fxRand(0.86, 0.94), fxRand(0.85, 0.92), fxRand(0.82, 0.89),
				fxRand(0.36, 0.45), fxRand(0.37, 0.47), fxRand(0.39, 0.50)
			)
			ParticleGravity(fxRand(-0.08, 0.16))
			ParticleAlpha(fxRand(0.68, 0.82), 0, "smooth")
			local spikeLifetime = fxRand(5.0, 10.0) * intensityScale
			SpawnParticle(VecAdd(pos, Vec(fxRand(-2.7, 2.7), fxRand(-2.7, 2.7), fxRand(-2.7, 2.7))), spike0, spikeLifetime)
			SpawnParticle(VecAdd(pos, Vec(fxRand(-2.7, 2.7), fxRand(-2.7, 2.7), fxRand(-2.7, 2.7))), spike1, spikeLifetime)
			SpawnParticle(VecAdd(pos, Vec(fxRand(-2.7, 2.7), fxRand(-2.7, 2.7), fxRand(-2.7, 2.7))), spike2, spikeLifetime)
			SpawnParticle(VecAdd(pos, Vec(fxRand(-2.7, 2.7), fxRand(-2.7, 2.7), fxRand(-2.7, 2.7))), spike3, spikeLifetime)
			SpawnParticle(VecAdd(pos, Vec(fxRand(-2.7, 2.7), fxRand(-2.7, 2.7), fxRand(-2.7, 2.7))), spike4, spikeLifetime)
		end

		for j = 1, emberLoops do
			ParticleReset()
			ParticleEmissive(fxRand(1.5, 2.4), 0.2, "easeout")
			ParticleGravity(fxRand(-7.0, -10.0))
			ParticleRadius(fxRand(0.06, 0.1), 0.0, "smooth")
			ParticleColor(1.0, 0.86, 0.62, 0.86, 0.25, 0.06)
			ParticleTile(4)
			ParticleDrag(0.04, 0.2)
			ParticleCollide(0, 1, "easeout")
			ParticleAlpha(fxRand(0.85, 0.98), 0, "smooth")
			SpawnParticle(
				VecAdd(pos, Vec(fxRand(-1.0, 1.0), fxRand(-1.0, 1.0), fxRand(-1.0, 1.0))),
				VecAdd(Vec(fxRand(-5.0, 5.0), fxRand(-5.0, 5.0), fxRand(-5.0, 5.0)), Vec(fxRand(-10.0, 10.0), fxRand(-10.0, 10.0), fxRand(-10.0, 10.0))),
				fxRand(5.0, 10.0) * intensityScale
			)
		end
	end

	for j = 1, coreBurstCount do
		local dir = VecNormalize(Vec(fxRand(-1.0, 1.0), fxRand(-0.18, 0.95), fxRand(-1.0, 1.0)))
		local speed = fxRand(24.0, 58.0) * intensityScale
		ParticleReset()
		ParticleType("plain")
		ParticleTile((j % 2 == 0) and 5 or 6)
		ParticleCollide(0)
		ParticleEmissive(fxRand(6.5, 10.0), 0.6, "easeout")
		ParticleGravity(fxRand(-1.5, 2.0))
		ParticleDrag(0.14)
		ParticleRadius(fxRand(0.04, 0.08) * intensityScale, 0.0, "easein")
		ParticleColor(
			1.0, fxRand(0.62, 0.78), fxRand(0.18, 0.28),
			1.0, fxRand(0.34, 0.48), fxRand(0.06, 0.12)
		)
		ParticleAlpha(fxRand(0.92, 1.0), 0, "smooth")
		SpawnParticle(
			VecAdd(pos, Vec(fxRand(-0.45, 0.45), fxRand(-0.45, 0.45), fxRand(-0.45, 0.45))),
			VecScale(dir, speed),
			fxRand(0.35, 1.0)
		)
	end

	local flashIntensity = warheadFlashFx.baseIntensity * intensityScale * (delayedMode and 1.18 or 1.08)
	PointLight(pos, 6.1, 5.5, 4.6, flashIntensity)
	PointLight(VecAdd(pos, Vec(0, 0.4, 0)), 2.6, 1.02, 0.20, flashIntensity * 0.54)
	local flashQueue = warheadFlashFx.queue
	flashQueue[#flashQueue + 1] = {
		pos = Vec(pos[1], pos[2], pos[3]),
		time = 0,
		flashPeak = flashIntensity * 1.16,
		warmPeak = flashIntensity * 0.64
	}
	publishCinematicBlastLight(pos, intensityScale * (delayedMode and 1.12 or 1.04))
	local strength = intensityScale
	local shakeMul = 0.0
	if isGlobalExplosionShakeEnabled() then
		shakeMul = clampRange(tonumber(GetFloatParam("screenshakemul", 1.0)) or 1.0, 0.0, 3.0)
	end
	local shakePeak = max(0.35, 1.2 * strength) * 1.5 * shakeMul
	local shakeAmount = getWarheadShakeAmount(pos, shakePeak)
	if shakeAmount > 0 then
		ShakeCamera(shakeAmount)
		warheadShakeQueue[#warheadShakeQueue + 1] = {
			pos = Vec(pos[1], pos[2], pos[3]),
			peak = shakePeak,
			time = 0,
			pulseTimer = 0
		}
	end
end

local function updateWarheadFlashQueue(dt)
	local flashQueue = warheadFlashFx.queue
	if not dt or #flashQueue == 0 then
		return
	end

	for i = #flashQueue, 1, -1 do
		local e = flashQueue[i]
		e.time = e.time + dt

		local warmT = e.time / warheadFlashFx.warmDuration
		if warmT >= 1 then
			table.remove(flashQueue, i)
		else
			local flashT = e.time / warheadFlashFx.flashDuration
			if flashT < 1 then
				local q = 1 - flashT
				local flashCurve = q * q
				PointLight(e.pos, 7.2, 6.8, 5.8, e.flashPeak * flashCurve)
			end

			local warmQ = 1 - warmT
			local warmCurve = warmQ * warmQ * (0.84 + 0.16 * exp(-e.time * 8.0))
			local fillPos = VecAdd(e.pos, Vec(0, 0.7, 0))
			PointLight(fillPos, 2.9, 1.08, 0.22, e.warmPeak * warmCurve)
		end
	end
end

function client.tick(dt)
	updateClientIgniteLoop(dt)

	if not dt then
		return
	end

	updateWarheadFlashQueue(dt)

	if not isGlobalExplosionShakeEnabled() then
		warheadShakeQueue = {}
		return
	end

	if #warheadShakeQueue == 0 then
		return
	end

	for i = #warheadShakeQueue, 1, -1 do
		local e = warheadShakeQueue[i]
		e.time = e.time + dt
		e.pulseTimer = e.pulseTimer + dt

		while e.pulseTimer >= warheadShakeTailInterval do
			e.pulseTimer = e.pulseTimer - warheadShakeTailInterval
			local t = min(1, e.time / warheadShakeTailDuration)
			local tailPeak = e.peak * (1 - t) * warheadShakeTailScale
			local tailAmount = getWarheadShakeAmount(e.pos, tailPeak)
			if tailAmount > 0.001 then
				ShakeCamera(tailAmount)
			end
		end

		if e.time >= warheadShakeTailDuration then
			table.remove(warheadShakeQueue, i)
		end
	end
end

function client.updateWarheadIgniteLoop(pos, baseVolume, activeFlag)
	local playback = igniteLoopPlaybackState
	local newActive = (tonumber(activeFlag) or 0) ~= 0
	local now = GetTime()
	if pos then
		local newPos = Vec(pos[1], pos[2], pos[3])
		if playback.netPos and (playback.netPosTime or 0) > 0 then
			local sampleDt = max(0.016, now - (playback.netPosTime or 0))
			local delta = VecSub(newPos, playback.netPos)
			if VecDot(delta, delta) > 0.0001 then
				playback.netVel = VecScale(delta, 1.0 / sampleDt)
			end
		end
		playback.netPos = copyVec(newPos)
		playback.netPosTime = now
		clientIgniteLoopPos = newPos
	elseif not newActive then
		playback.netPos = nil
		playback.netPosTime = 0
		playback.netVel = nil
	end
	clientIgniteLoopBaseVolume = max(0, tonumber(baseVolume) or 0)
	clientIgniteLoopActive = newActive
	clientIgniteLoopLastNetAt = now
end

local function ensureWarheadExplosionSounds()
	if clientExplosionSounds.close then
		return
	end
	local paths = warheadExplosionAudio.paths
	local nominal = warheadExplosionAudio.nominalDistance
	clientExplosionSounds.close = LoadSound(paths.close, nominal.close)
	clientExplosionSounds.mid = LoadSound(paths.mid, nominal.mid)
	clientExplosionSounds.far = LoadSound(paths.far, nominal.far)
	clientExplosionSounds.veryfar = LoadSound(paths.veryfar, nominal.veryfar)
end

local function playWarheadExplosionSample(bankName, listenerPos, pos, vol)
	ensureWarheadExplosionSounds()
	local soundHandle = clientExplosionSounds[bankName]
	if not soundHandle then
		return
	end
	local mix = warheadExplosionAudio.playbackMix[bankName] or warheadExplosionAudio.playbackMix.close
	local worldVol = vol * (mix.world or 1.0)
	if worldVol > 0.001 then
		PlaySound(soundHandle, pos, worldVol)
	end
	local anchorVol = vol * (mix.anchor or 0.0)
	if listenerPos and anchorVol > 0.001 then
		local anchorPos = getExplosionAnchorPos(pos, listenerPos, mix.pull or 0.0)
		PlaySoundForUser(soundHandle, 0, anchorPos, anchorVol)
	end
end

function client.playWarheadExplosionSound(pos, baseVolume)
	if not pos then
		return
	end

	local now = GetTime()
	if clientExplosionLastPos and (now - clientExplosionLastTime) <= clientExplosionDedupWindow then
		local dp = VecSub(pos, clientExplosionLastPos)
		if VecLength(dp) <= clientExplosionDedupDistance then
			return
		end
	end

	ensureWarheadExplosionSounds()
	local listenerPos, dist = getExplosionListenerDistance(pos)
	local bankName = pickWarheadExplosionBank(dist)
	local bankGainBase = warheadExplosionAudio.bankGain[bankName] or 1.0
	local bankGain = bankGainBase
	local midNearBoost = 1.0
	if bankName == "mid" then
		local midBoostStart = warheadExplosionAudio.closeMax or 35.0
		local midBoostEnd = warheadExplosionAudio.midNearBoostEnd or (warheadExplosionAudio.midMax or 110.0)
		if dist <= midBoostEnd then
			local span = max(1.0, midBoostEnd - midBoostStart)
			local t = clampRange((dist - midBoostStart) / span, 0, 1)
			local smooth = t * t * (3.0 - 2.0 * t)
			midNearBoost = 1.0 + (((warheadExplosionAudio.midNearBoostPeak or 1.0) - 1.0) * (1.0 - smooth))
			bankGain = bankGain * midNearBoost
		end
	end
	local playbackBaseVolume = (tonumber(baseVolume) or 1.0) * 0.72
	local baseDistVol = getExplosionDistanceVolume(pos, playbackBaseVolume)
	local vol = baseDistVol * bankGain
	if vol > 0.001 then
		local playback = igniteLoopPlaybackState
		local mix = warheadExplosionAudio.playbackMix[bankName] or warheadExplosionAudio.playbackMix.close
		local worldVol = vol * (mix.world or 1.0)
		local anchorVol = vol * (mix.anchor or 0.0)
		local duckMax = 0.14
		local desiredRatioBase = 1.02
		if bankName == "close" then
			duckMax = 0.42
			desiredRatioBase = 0.92
		elseif bankName == "mid" then
			duckMax = 0.34
			desiredRatioBase = 0.96
		elseif bankName == "far" then
			duckMax = 0.24
			desiredRatioBase = 0.99
		end
		local igniteBoost = max(0.0001, tonumber(igniteLoopBoostMul) or 1.0)
		local ignitePlay = tonumber(client.audioDebugLastIgnitePlay) or 0
		local ignitePlayBase = ignitePlay / igniteBoost
		local previousDuckMul = max(0.0001, tonumber(playback.duckMul) or 1.0)
		local duckStrength = clampRange(vol / 1.8, 0, 1)
		local duckTarget = 1.0 - (duckStrength * duckMax)
		if ignitePlayBase > 0.0001 and vol > 0.0001 then
			local ratioDuck = clampRange((vol * desiredRatioBase) / ignitePlayBase, playback.duckMin or 0.45, 1.0)
			duckTarget = min(duckTarget, ratioDuck)
		end
		playback.duckTarget = min(playback.duckTarget or 1.0, duckTarget)
		playback.duckMul = min(playback.duckMul or 1.0, playback.duckTarget)
		playback.duckHoldUntil = max(playback.duckHoldUntil or 0.0, now + (playback.duckHoldTime or 0.22))
		local ignitePostPlay = ignitePlay
		local ignitePostBase = ignitePlayBase
		if clientIgniteLoopPos and ignitePlay > 0.001 then
			local rawPlay = ignitePlay / previousDuckMul
			local immediatePlay = rawPlay * (playback.duckMul or 1.0)
			local closeMul, midMul, farWorldMul, farAnchorMul, farAnchorPos = getIgniteLoopMix(clientIgniteLoopPos)
			local pitchOffset = (playback.pitchSmoothed or 1.0) - 1.0
			local closePitch = 1.0 + (pitchOffset * (playback.closePitchMix or 0.90))
			local midPitch = 1.0 + (pitchOffset * (playback.midPitchMix or 0.64))
			local farWorldPitch = 1.0 + (pitchOffset * (playback.farWorldPitchMix or 0.28))
			local farAnchorPitch = 1.0 + (pitchOffset * (playback.farAnchorPitchMix or 0.16))
			local closeVol = immediatePlay * closeMul
			local midVol = immediatePlay * midMul
			local farWorldVol = immediatePlay * farWorldMul
			local farAnchorVol = immediatePlay * farAnchorMul
			if playback.closeHandle and closeVol > 0.001 then
				PlayLoop(playback.closeHandle, clientIgniteLoopPos, closeVol, true, closePitch)
			end
			if playback.midHandle and midVol > 0.001 then
				PlayLoop(playback.midHandle, clientIgniteLoopPos, midVol, true, midPitch)
			end
			if playback.farWorldHandle and farWorldVol > 0.001 then
				PlayLoop(playback.farWorldHandle, clientIgniteLoopPos, farWorldVol, true, farWorldPitch)
			end
			if playback.farAnchorHandle and farAnchorVol > 0.001 and farAnchorPos then
				PlayLoop(playback.farAnchorHandle, farAnchorPos, farAnchorVol, true, farAnchorPitch)
			end
			ignitePostPlay = immediatePlay
			ignitePostBase = immediatePlay / igniteBoost
			client.audioDebugLastIgnitePlay = immediatePlay
		end
		if (client and (client.explosionAudioDebugMode or client.audioDebugMode)) ~= false and _orig_DebugPrint then
			local igniteDist = tonumber(client.audioDebugLastIgniteDist) or -1
			local igniteAge = math.max(0, now - (tonumber(client.audioDebugLastIgniteAt) or now))
			local igniteRatio = 0
			local igniteRatioBase = 0
			local igniteRatioPost = 0
			local igniteRatioPostBase = 0
			local nominalDistance = ((warheadExplosionAudio.nominalDistance or {})[bankName]) or 0
			if vol > 0.0001 then
				igniteRatio = ignitePlay / vol
				igniteRatioBase = ignitePlayBase / vol
				igniteRatioPost = ignitePostPlay / vol
				igniteRatioPostBase = ignitePostBase / vol
			end
			_orig_DebugPrint("[BunkerAudio][warhead] " .. string.format(
				"explosion bank=%s dist=%.1f nominal=%.1f base=%.3f base_dist=%.3f bank_gain=%.3f near_boost=%.3f final=%.3f world=%.3f anchor=%.3f ignite_play=%.3f ignite_base=%.3f ignite_post=%.3f ignite_post_base=%.3f ignite_dist=%.1f ignite_age=%.2f ratio=%.2f ratio_base=%.2f ratio_post=%.2f ratio_post_base=%.2f",
				tostring(bankName),
				tonumber(dist) or -1,
				nominalDistance,
				tonumber(playbackBaseVolume) or 1.0,
				tonumber(baseDistVol) or 0,
				tonumber(bankGainBase) or 0,
				tonumber(midNearBoost) or 1.0,
				tonumber(vol) or 0,
				tonumber(worldVol) or 0,
				tonumber(anchorVol) or 0,
				ignitePlay,
				ignitePlayBase,
				ignitePostPlay,
				ignitePostBase,
				igniteDist,
				igniteAge,
				igniteRatio,
				igniteRatioBase,
				igniteRatioPost,
				igniteRatioPostBase
			))
		end
		playWarheadExplosionSample(bankName, listenerPos, pos, vol)
		clientExplosionLastTime = now
		clientExplosionLastPos = Vec(pos[1], pos[2], pos[3])
	end
end

-- DebugPrint removed: load-time debug message called before init can trigger API errors

local function initWarheadParams()
	delaymode = GetBoolParam("delay", true)
	server.propMode = GetBoolParam("propmode", false)
	bunker_delay = GetFloatParam("bunkerdelay", 0.07)
	if delaymode then
		local hostDelayPersisted = (GetFloat("bunkerbuster.bunkerDelay.persisted") == 1) or (GetFloat("savegame.mod.bunkerbuster.bunkerDelay.persisted") == 1)
		if hostDelayPersisted then
			local hostDelay = GetFloat("bunkerbuster.bunkerDelay")
			if hostDelay ~= nil and hostDelay > 0 then
				bunker_delay = hostDelay
			end
		end
	end
	bunker_delay = clampRange(tonumber(bunker_delay) or 0.07, 0.03, 5.0)
	arm_time = GetFloatParam("armtime", 0.20)
	server.propImpactSpeed = clampRange(tonumber(GetFloatParam("propimpactspeed", 9.0)) or 9.0, 2.0, 40.0)
	server.propTriggerRaycastDist = clampRange(tonumber(GetFloatParam("proptriggerraycastdist", 1.2)) or 1.2, 0.4, 3.0)
	server.propTriggerRaycastRadius = clampRange(tonumber(GetFloatParam("proptriggerraycastradius", 0.12)) or 0.12, 0.02, 0.5)
	explosionYieldMul = clampRange(tonumber(GetFloatParam("yieldmul", 1.0)) or 1.0, 0.2, 2.8)
	secondaryBlastChance = clampRange(tonumber(GetFloatParam("secondarychance", 0.0)) or 0.0, 0.0, 100.0)
	secondaryBlastDelay = clampRange(tonumber(GetFloatParam("secondarydelay", 0.25)) or 0.25, 0.05, 3.0)
	debrisChaosMul = clampRange(tonumber(GetFloatParam("debrismul", 1.0)) or 1.0, 0.35, 3.0)
	cinematicFxMul = clampRange(tonumber(GetFloatParam("fxmul", 1.0)) or 1.0, 0.3, 2.4)
	secondaryBlastChance = clampRange(secondaryBlastChance, 0, 100)
	markerStrengthBase = ((delaymode and marker_explosion_strength_delay) or marker_explosion_strength_direct) * explosionYieldMul
	mainExplosionStrength = explosion_strength_direct * explosionYieldMul
	secondaryBlastStrength = mainExplosionStrength * 0.55
	secondaryBlastFxMul = cinematicFxMul * 0.78
	secondaryBlastEnabled = secondaryBlastChance > 0
	strikeCompleteMode = delaymode and 1 or 2
end

local function initWarheadShapes()
	warhead = FindShape("warhead")
	housing = FindShape("housing")
	missileshapes = FindShapes("missile")
	explosionshapes = FindShapes("explosion")
	missileShapeCount = #missileshapes
	explosionShapeCount = #explosionshapes

	if warhead and warhead ~= 0 then
		SetTag(warhead, "unbreakable")
	end
	for i = 1, missileShapeCount do
		local shp = missileshapes[i]
		if shp and shp ~= 0 then
			RemoveTag(shp, "explosive")
			RemoveTag(shp, "explosive=10")
		end
	end
	RemoveTag(warhead, "explosive")
	RemoveTag(warhead, "explosive=10")
	if debugmode then
		DebugPrint("[Warhead] explosive tags removed for scripted primary detonation")
	end
end

local function resetWarheadRuntimeState()
	armed = true
	triggered = false
	done = false
	launchOwner = nil
	strikeQueueId = 0
	warheadFinished = false
	directPostBlastDampUntil = 0
	secondaryBlastQueued = false
	secondaryBlastDone = false
	secondaryBlastAt = 0
	secondaryBlastPos = nil
	missilebody = FindBody("missilebody")
	missilestartT = GetBodyTransform(missilebody)
	SetBodyActive(missilebody, true)
	warheadMarkCleanupProtection(true, false)
	if debugmode then
		DebugPrint("[Warhead] missilebody found=" .. tostring(missilebody) .. " startT=" .. VecStr(missilestartT.pos))
		local bInitT = GetBodyTransform(missilebody)
		local bodyFwd = TransformToParentVec(bInitT, Vec(0,0,1))
		DebugPrint("[Warhead] missile body fwd=" .. VecStr(bodyFwd))
	end

	if server.propMode then
		igniteLoopPlaybackState.closeHandle = nil
		igniteLoopPlaybackState.midHandle = nil
		igniteLoopPlaybackState.farWorldHandle = nil
		igniteLoopPlaybackState.farAnchorHandle = nil
	else
		igniteLoopPlaybackState.closeHandle = LoadLoop("MOD/igniteloop-close.ogg", igniteLoopDistance * igniteLoopPlaybackState.closeNominalMul)
		igniteLoopPlaybackState.midHandle = LoadLoop("MOD/igniteloop-mid.ogg", igniteLoopDistance * igniteLoopPlaybackState.midNominalMul)
		igniteLoopPlaybackState.farWorldHandle = LoadLoop("MOD/igniteloop-far.ogg", igniteLoopDistance * igniteLoopPlaybackState.farWorldNominalMul)
		igniteLoopPlaybackState.farAnchorHandle = LoadLoop("MOD/igniteloop-far.ogg", igniteLoopDistance * igniteLoopPlaybackState.farAnchorNominalMul)
	end
	igniteLoopPlaybackState.pitchSmoothed = 1.0
	igniteLoopPlaybackState.netPos = nil
	igniteLoopPlaybackState.netPosTime = 0
	igniteLoopPlaybackState.netVel = nil
	igniteLoopPlaybackState.duckMul = 1.0
	igniteLoopPlaybackState.duckTarget = 1.0
	igniteLoopPlaybackState.duckHoldUntil = 0.0
	volume = 0
	igniteLoopSmoothedVolume = 0
	igniteLoopBroadcastNext = 0
	igniteLoopBroadcastActive = false
	igniteLoopBroadcastLastBase = -1
	igniteLoopBroadcastLastPos = nil
	explosioncounter = 1
	doexplosions = false
	markerLastExplosionTime = 0
	primaryBlastPos = nil
	markerSnapshotPositions = nil
	directTriggerBlastPos = nil
	server.directTriggerImpactShape = 0
	server.directTriggerImpactBody = 0
	blastFxTriggered = false
	speed = GetIntParam("speed", 200)
end

function tryAcquireWarheadInitHandleTarget()
	return applyWarheadBodyMetadata(missilebody)
end

function findWarheadInitTarget()
	local targetStr = GetStringParam("target", "")
	DebugPrint("[Warhead] raw targetStr=" .. tostring(targetStr))
	local targetVec = nil
	if targetStr and targetStr ~= "" then
		local nums = {}
		for n in targetStr:gmatch("[-%d%.]+") do
			nums[#nums + 1] = tonumber(n)
		end
		if #nums == 3 then
			targetVec = Vec(nums[1], nums[2], nums[3])
		end
	end
	return targetVec
end

function applyWarheadInitMotion(targetVec)
	if server.propMode then
		bodydirection = Vec(0, 0, 1)
		local bodyT = GetBodyTransform(missilebody)
		bodydirection = TransformToParentVec(bodyT, bodydirection)
		normalbodydir = VecNormalize(bodydirection)
		bodynewvel = Vec(0, 0, 0)
		SetBodyVelocity(missilebody, bodynewvel)
		return
	end
	if targetVec then
		local warheadT = GetShapeWorldTransform(warhead)
		local dir = VecNormalize(VecSub(targetVec, warheadT.pos))
		if debugmode then
			DebugPrint("[Warhead] targetVec=" .. VecStr(targetVec))
			DebugPrint("[Warhead] warhead pos=" .. VecStr(warheadT.pos) .. " computed dir=" .. VecStr(dir))
		end
		serverTarget = targetVec
		targetAcquired = true
		normalbodydir = dir
		bodynewvel = VecScale(normalbodydir, speed)
		local impulse = VecScale(normalbodydir, speed * 8)
		SetBodyTransform(missilebody, missilestartT)
		if debugmode then
			DebugPrint("[Warhead] forced body transform to spawn=" .. VecStr(missilestartT.pos))
			DebugPrint("[Warhead] applying impulse=" .. VecStr(impulse) .. " velocity=" .. VecStr(bodynewvel))
		end
		ApplyBodyImpulse(missilebody, missilestartT.pos, impulse)
		SetBodyVelocity(missilebody, bodynewvel)
		return
	end

	bodydirection = Vec(0,0,1)
	local bodyT = GetBodyTransform(missilebody)
	bodydirection = TransformToParentVec(bodyT, bodydirection)
	normalbodydir = VecNormalize(bodydirection)
	bodynewvel = VecScale(normalbodydir, speed)
	ApplyBodyImpulse(missilebody, GetBodyTransform(missilebody).pos, VecScale(normalbodydir, speed * 6))
	SetBodyVelocity(missilebody, bodynewvel)
end

function finalizeWarheadInit()
	if server.propMode then
		volume = 0
	else
		volume = max(volume or 0, 0.12)
		SetValue("volume", 1, "easein", 1.8)
	end
	starttime = GetTime()
	counter = 0
	if server.propMode then
		RemoveTag(warhead, "unbreakable")
	elseif delaymode == false then
		RemoveTag(warhead, "unbreakable")
	end
end

function server.init()
	initWarheadParams()
	initWarheadShapes()
	resetWarheadRuntimeState()
	if server.propMode then
		server.propArmed = isWarheadPropEnabled()
		armed = server.propArmed
	else
		server.propArmed = true
	end
	local initTaggedTarget = tryAcquireWarheadInitHandleTarget()
	applyWarheadInitMotion(initTaggedTarget or findWarheadInitTarget())
	finalizeWarheadInit()
end



local function handleWarheadTimeoutTrigger(currentTime)
	if server.propMode then
		return
	end
	if currentTime > starttime + 20 and not triggered and not done then
		if debugmode then
			DebugPrint("[Warhead] timeout: forcing trigger")
		end
		triggered = true
		triggerTime = currentTime
		dampMissileMomentum(0.45, 8.0, 0.35)
		doexplosions = true
		RemoveTag(warhead, "unbreakable")
	end
end

local function debugWarheadPosition(currentTime)
	if debugmode and currentTime % 5 < 0.05 then
		local bT = GetBodyTransform(missilebody)
		DebugPrint("[Warhead] pos=" .. VecStr(bT.pos) .. " vel=" .. tostring(bodynewvel) .. " target=" .. tostring(serverTarget ~= nil))
	end
end

local function tryLateAcquireWarheadTarget(currentTime)
	if not (armed and not triggered) then
		return
	end
	local taggedTarget = applyWarheadBodyMetadata(missilebody)
	if taggedTarget and not serverTarget then
		applyTrackedWarheadTarget(taggedTarget)
	end
end

local function updateWarheadFlightState(currentTime)
	if server.propMode then
		return
	end
	if currentTime > starttime + 10 and not done then
		if not delaymode then
			dampMissileMomentum(0.45, 8.0, 0.35)
		end
		RemoveTag(warhead, "unbreakable")
		done = true
		armed = false
		SetValue("volume", 0, "easeout", 0.28)
	end

	if armed and not triggered and not doexplosions then
		SetBodyVelocity(missilebody, bodynewvel)
	end

	if armed and not triggered and targetAcquired and not fixDirectionChecked and serverTarget then
		if missilebody and missilebody ~= 0 and IsHandleValid(missilebody) then
			local bT = GetBodyTransform(missilebody)
			local distNow = VecLength(VecSub(serverTarget, bT.pos))
			local distStart = VecLength(VecSub(serverTarget, missilestartT.pos))
			if distNow > distStart + 0.01 then
				if debugmode then
					DebugPrint("[Warhead] detected movement away from target; flipping direction")
				end
				normalbodydir = VecScale(normalbodydir, -1)
				bodynewvel = VecScale(normalbodydir, speed)
				local flipImpulse = VecScale(normalbodydir, speed * 8)
				ApplyBodyImpulse(missilebody, bT.pos, flipImpulse)
				SetBodyVelocity(missilebody, bodynewvel)
			end
		end
		fixDirectionChecked = true
	end
end

local function updateWarheadIgniteLoopState(currentTime)
	if server.propMode then
		return
	end
	if armed and not triggered and volume and volume > 0 then
		local loopPos = nil
		if missilebody and missilebody ~= 0 and IsHandleValid(missilebody) then
			loopPos = GetBodyTransform(missilebody).pos
		elseif warhead and warhead ~= 0 and IsHandleValid(warhead) then
			loopPos = GetShapeWorldTransform(warhead).pos
		else
			loopPos = GetPlayerTransform().pos
		end
		broadcastWarheadIgniteLoop(loopPos, volume or 0, true, false, currentTime)
	else
		SetValue("volume", 0, "easeout", 0.28)
		broadcastWarheadIgniteLoop(nil, 0, false, false, currentTime)
	end
end

local function updateWarheadTriggerState(currentTime)
	if not armed then
		return
	end

	if server.propMode then
		local warheadValid = updateWarheadNoseState()
		local propDir, propSpeed = getWarheadPropDirection()
		normalbodydir = propDir
		bodynewvel = propSpeed > 0 and VecScale(propDir, propSpeed) or Vec(0, 0, 0)
		if not server.propArmed then
			return
		end
		if not triggered and currentTime >= starttime + arm_time then
			if not IsHandleValid(housing) or IsShapeBroken(housing) or (not warheadValid) or IsShapeBroken(warhead) then
				triggerWarheadPropDetonation(currentTime, noseP, 0)
			elseif IsPointInWater(noseP) then
				triggerWarheadPropDetonation(currentTime, noseP, 0)
			elseif propSpeed >= server.propImpactSpeed then
				if missileShapeCount > 0 then
					QueryRejectShapes(missileshapes)
				end
				local rayDist = clampRange(max(server.propTriggerRaycastDist, propSpeed * max(GetTimeStep(), 0.0166667) * 2.0), server.propTriggerRaycastDist, 2.6)
				local hit, hitDist, hitNormal, hitShape = QueryRaycast(noseP, propDir, rayDist, server.propTriggerRaycastRadius, false)
				if hit then
					local blastPos = VecAdd(noseP, VecScale(propDir, clampRange(tonumber(hitDist) or 0, 0, rayDist)))
					triggerWarheadPropDetonation(currentTime, blastPos, hitShape)
				end
			end
		end
		if triggered and not done then
			doexplosions = true
			RemoveTag(warhead, "unbreakable")
			done = true
			armed = false
		end
		return
	end

	noseT = GetShapeWorldTransform(warhead)
	noseP = noseT.pos

	local nosedirection = TransformToParentVec(noseT, Vec(0,0,1))

	if missileShapeCount > 0 then
		QueryRejectShapes(missileshapes)
	end

	local hit, hitDist, hitNormal, hitShape = QueryRaycast(noseP, nosedirection, 2, 0.04, false)
	if not triggered and hit then
		if currentTime < starttime + arm_time then
			if debugmode then DebugPrint("[Warhead] ignored early hit at " .. VecStr(noseP) .. " t=" .. tostring(currentTime)) end
		else
			server.directTriggerImpactShape = hitShape or 0
			server.directTriggerImpactBody = 0
			if type(GetShapeBody) == "function" and server.directTriggerImpactShape and server.directTriggerImpactShape ~= 0 then
				local okBody, impactBody = pcall(function()
					return GetShapeBody(server.directTriggerImpactShape)
				end)
				if okBody and impactBody and impactBody ~= 0 then
					server.directTriggerImpactBody = impactBody
				end
			end
			triggered = true
			triggerTime = currentTime
			if not delaymode then
				dampMissileMomentum(0.7, 26.0, 0.65)
				local resolvedHitDist = clampRange(tonumber(hitDist) or 0, 0, 2.0)
				directTriggerBlastPos = VecAdd(noseP, VecScale(nosedirection, resolvedHitDist))
			end
			if debugmode then DebugPrint("[Warhead] triggered by hit at " .. VecStr(noseP) .. " time=" .. tostring(triggerTime)) end
		end
	end

	if not triggered and IsShapeBroken(housing) then
		if currentTime < starttime + arm_time then
			if debugmode then DebugPrint("[Warhead] ignored early housing break at " .. VecStr(noseP) .. " t=" .. tostring(currentTime)) end
		else
			triggered = true
			triggerTime = currentTime
			if not delaymode then
				dampMissileMomentum(0.7, 26.0, 0.65)
				directTriggerBlastPos = copyVec(noseP)
			end
			if debugmode then DebugPrint("[Warhead] triggered by housing break at " .. VecStr(noseP) .. " time=" .. tostring(triggerTime)) end
		end
	end

	if not triggered and IsPointInWater(noseP) then
		if currentTime < starttime + arm_time then
			if debugmode then DebugPrint("[Warhead] ignored early water contact at " .. VecStr(noseP) .. " t=" .. tostring(currentTime)) end
		else
			triggered = true
			triggerTime = currentTime
			if not delaymode then
				dampMissileMomentum(0.7, 26.0, 0.65)
				directTriggerBlastPos = copyVec(noseP)
			end
		end
	end

	if triggered and not done then
		local delay = delaymode and bunker_delay or 0
		if currentTime >= (triggerTime + delay) then
			if not delaymode then
				dampMissileMomentum(0.52, 15.0, 0.4)
			end
			doexplosions = true
			RemoveTag(warhead, "unbreakable")
			done = true
			armed = false
			SetValue("volume", 0, "easeout", 0.28)
		end
	end
end

local function processWarheadExplosions(currentTime)
	if doexplosions ~= true then
		return
	end

	if explosioncounter == 1 then
		if not delaymode then
			-- Direct Attack should stop carrying forward after the blast while keeping some drift.
			dampMissileMomentum(0.26, 2.40, 0.18)
			directPostBlastDampUntil = currentTime + directPostBlastDampDuration
		else
			dampMissileMomentum(0.45, 11.0, 0.35)
		end
		local warheadT = GetShapeWorldTransform(warhead)
		local warheadPos = warheadT.pos
		if not delaymode and directTriggerBlastPos then
			warheadPos = directTriggerBlastPos
		end
		primaryBlastPos = copyVec(warheadPos)
		markerSnapshotPositions = {
			TransformToParentPoint(warheadT, Vec(-0.7, 0.2, -0.5)),
			TransformToParentPoint(warheadT, Vec(0.2, 0.7, -0.1)),
			TransformToParentPoint(warheadT, Vec(0.9, 0.2, -0.2)),
			TransformToParentPoint(warheadT, Vec(0.0, -0.3, -0.3))
		}
		if not blastFxTriggered then
			ClientCall(0, "client.playBunkerBlastFx", warheadPos, delaymode, cinematicFxMul)
			blastFxTriggered = true
		end
		ClientCall(0, "client.playWarheadExplosionSound", warheadPos, 1.18)
		publishStrikeCompleteEvent(warheadPos, launchOwner, strikeCompleteMode, strikeQueueId)
		if debugmode then DebugPrint("[Warhead] playing explosion sound at " .. VecStr(warheadPos)) end

		local blastRejectBodies = missilebody and {missilebody} or {}
		if server.directTriggerImpactBody and server.directTriggerImpactBody ~= 0 and server.directTriggerImpactBody ~= missilebody then
			blastRejectBodies[#blastRejectBodies + 1] = server.directTriggerImpactBody
		end
		if #blastRejectBodies <= 0 then
			blastRejectBodies = nil
		end
		Explosion(warheadPos, mainExplosionStrength)
		if debugmode then
			DebugPrint("[Warhead] primary scripted detonation at warhead pos (" .. tostring(mainExplosionStrength) .. ")")
		end
		applyPlayerBlastDamage(
			warheadPos,
			delaymode and PLAYER_DAMAGE_MAIN_DELAY or PLAYER_DAMAGE_MAIN_DIRECT,
			1.0,
			blastRejectBodies
		)
		if secondaryBlastEnabled and GetRandomFloat(0, 100) <= secondaryBlastChance then
			secondaryBlastQueued = true
			secondaryBlastAt = currentTime + secondaryBlastDelay
			secondaryBlastPos = Vec(warheadPos[1], warheadPos[2], warheadPos[3])
		end
		markerLastExplosionTime = currentTime - marker_explosion_interval
	end

	local explosionsPerTick = 1
	local explosionCount = explosionShapeCount
	if explosionsPerTick > 0 and explosioncounter <= explosionCount and currentTime >= (markerLastExplosionTime + marker_explosion_interval) then
		local snapshotPositions = markerSnapshotPositions
		local explosionShape = explosionshapes[explosioncounter]
		local markerPos = nil
		if snapshotPositions and snapshotPositions[explosioncounter] then
			markerPos = snapshotPositions[explosioncounter]
		elseif explosionShape and IsHandleValid(explosionShape) then
			markerPos = GetShapeWorldTransform(explosionShape).pos
		end

		if markerPos then
			local markerStrength = markerStrengthBase
			local blastPos = primaryBlastPos
			if blastPos then
				local markerOffset = VecSub(markerPos, blastPos)
				if VecDot(markerOffset, markerOffset) < PRIMARY_BLAST_OVERLAP_DIST_SQ then
					markerStrength = markerStrength * 0.65
				end
			end
			if markerStrength > 0 then
				Explosion(markerPos, markerStrength)
				applyPlayerBlastDamage(
					markerPos,
					delaymode and PLAYER_DAMAGE_MARKER_DELAY or PLAYER_DAMAGE_MARKER_DIRECT,
					markerStrength / max(markerStrengthBase, 0.001),
					blastRejectBodies
				)
			end
		end
		if explosionShape and IsHandleValid(explosionShape) then
			Delete(explosionShape)
		end
		markerLastExplosionTime = currentTime
		explosioncounter = explosioncounter + 1
	end

	if explosioncounter > explosionCount then
		doexplosions = false
		primaryBlastPos = nil
		markerSnapshotPositions = nil
		directTriggerBlastPos = nil
		server.directTriggerImpactShape = 0
		server.directTriggerImpactBody = 0
	end
end

local function processWarheadSecondaryBlast(currentTime)
	if secondaryBlastQueued and not secondaryBlastDone and secondaryBlastPos and currentTime >= secondaryBlastAt then
		local scatter = Vec(fxRand(-0.8, 0.8), fxRand(-0.3, 0.5), fxRand(-0.8, 0.8))
		local secPos = VecAdd(secondaryBlastPos, scatter)
		local blastRejectBodies = missilebody and {missilebody} or {}
		if server.directTriggerImpactBody and server.directTriggerImpactBody ~= 0 and server.directTriggerImpactBody ~= missilebody then
			blastRejectBodies[#blastRejectBodies + 1] = server.directTriggerImpactBody
		end
		if #blastRejectBodies <= 0 then
			blastRejectBodies = nil
		end
		Explosion(secPos, secondaryBlastStrength)
		applyPlayerBlastDamage(secPos, PLAYER_DAMAGE_SECONDARY, 1.0, blastRejectBodies)
		ClientCall(0, "client.playBunkerBlastFx", secPos, delaymode, secondaryBlastFxMul)
		ClientCall(0, "client.playWarheadExplosionSound", secPos, 0.92)
		secondaryBlastDone = true
	end
end

local function updateWarheadFinishedState(currentTime)
	if done and not doexplosions then
		local secondaryDone = (not secondaryBlastQueued) or secondaryBlastDone
		if secondaryDone and (delaymode or (directPostBlastDampUntil or 0) <= 0 or currentTime >= directPostBlastDampUntil) then
			warheadMarkCleanupProtection(false, true)
			warheadFinished = true
		end
	end
end

function server.tick()
	if warheadFinished then
		return
	end

	local currentTime = GetTime()
	if starttime == nil then
		starttime = currentTime
	end
	handleWarheadTimeoutTrigger(currentTime)
	debugWarheadPosition(currentTime)
	tryLateAcquireWarheadTarget(currentTime)
	updateWarheadFlightState(currentTime)
	updateWarheadIgniteLoopState(currentTime)
	updateWarheadTriggerState(currentTime)
	processWarheadExplosions(currentTime)
	processWarheadSecondaryBlast(currentTime)
	applyDirectPostBlastMomentumControl(currentTime)
	updateWarheadFinishedState(currentTime)
end

function server.update()
	-- no-op: timing now handled via explicit triggerTime + delay
end

-- DebugPrint removed: EOF debug message removed to avoid pre-init API calls





