#version 2

server = server or {}
client = client or {}
shared = shared or {}

local debugmode = false  -- Set to false to disable all debug output
local damageDebugMode = false
local _orig_DebugPrint = DebugPrint
client.audioDebugMode = false
client.explosionAudioDebugMode = false
local VEHICLE_OCCUPANT_OPEN_DAMAGE_MUL = 0.41
local VEHICLE_OCCUPANT_COVERED_DAMAGE_MUL = 0.24
local VEHICLE_OCCUPANT_OPEN_GUARANTEED_RADIUS_MUL = 0.44
local VEHICLE_OCCUPANT_COVERED_GUARANTEED_RADIUS_MUL = 0.25
local VEHICLE_OCCUPANT_OPEN_GUARANTEED_DAMAGE_MUL = 0.48
local VEHICLE_OCCUPANT_COVERED_GUARANTEED_DAMAGE_MUL = 0.24

speedP = GetIntParam("speed", 150)
server.propMode = GetBoolParam("propmode", false)
server.propDebugMode = GetBoolParam("propdebug", false)
server.propArmTime = GetFloatParam("armtime", 0.55)
if server.propArmTime < 0.10 then server.propArmTime = 0.10 end
if server.propArmTime > 3.00 then server.propArmTime = 3.00 end
server.propImpactSpeed = GetFloatParam("propimpactspeed", 8.0)
if server.propImpactSpeed < 2.0 then server.propImpactSpeed = 2.0 end
if server.propImpactSpeed > 40.0 then server.propImpactSpeed = 40.0 end
server.propTriggerRaycastDist = GetFloatParam("proptriggerraycastdist", 1.0)
if server.propTriggerRaycastDist < 0.4 then server.propTriggerRaycastDist = 0.4 end
if server.propTriggerRaycastDist > 3.0 then server.propTriggerRaycastDist = 3.0 end
server.propTriggerRaycastRadius = GetFloatParam("proptriggerraycastradius", 0.12)
if server.propTriggerRaycastRadius < 0.02 then server.propTriggerRaycastRadius = 0.02 end
if server.propTriggerRaycastRadius > 0.5 then server.propTriggerRaycastRadius = 0.5 end
server.propArmed = true
server.propEnabledKey = "bunkerbuster.prop.cluster.enabled"
server.propPersistedKey = "bunkerbuster.prop.cluster.enabled.persisted"
server.propSavePersistedKey = "savegame.mod.bunkerbuster.prop.cluster.enabled.persisted"
server.propPanelLocalTransforms = {}
server.propBombletLocalTransforms = {}
server.propDebugLastPrint = 0
server.propDebugStartTime = 0
server.propDebugLastCorePos = nil
server.propDebugSeq = 0
local serverTarget = nil
local launchOwner = nil
local strikeQueueId = 0
local targetAcquired = false
local coreFixDirectionChecked = false
local panelReleaseActive = false
local panelReleaseIndex = 1
local panelReleasePerTick = GetIntParam("panelreleasepertick", 1)
local panelReleaseStartTime = 0
local panelReleaseCompleteTime = 0
local bombletReleaseActive = false
local bombletReleaseIndex = 1
local bombletReleasePerTick = GetIntParam("bombletreleasepertick", 2)
local bombletReleaseStartTime = 0
local panelToBombletDelay = GetFloatParam("paneltobombletdelay", 0.60)
if panelToBombletDelay < 0.0 then panelToBombletDelay = 0.0 end
if panelToBombletDelay > 0.9 then panelToBombletDelay = 0.9 end
local bombletExplosionsPerTick = GetIntParam("bombletexplosionspertick", 2)
local bombletExplosionStrength = GetFloatParam("bombletexplosionstrength", 2.6)
local bombletBurstDecay = GetFloatParam("bombletburstdecay", 0.18)
local GUARANTEED_BLAST_EXPOSURE_THRESHOLD = 0.14
local COVER_DAMAGE_EXPOSURE_SCALE = 0.90
local COVER_DAMAGE_MIN_EXPOSURE = 0.10
local COVER_DAMAGE_MIN_THRESHOLD = 0.025
local COVER_PROXIMITY_BLEED_MUL = 0.75
local COVER_PROXIMITY_BLEED_CAP = 0.35
local PLAYER_DAMAGE_FALLOFF_EXPONENT = 3.0
local PLAYER_DAMAGE_BOMBLET = {debugName = "cluster_bomblet", innerRadius = 8.0, outerRadius = 14.0, maxDamage = 0.80, minDamage = 0.010, minExposure = 0.60, guaranteedRadius = 8.0, guaranteedDamage = 1.05, coverProtectionMul = 1.25}
local finalTailThreshold = GetIntParam("finaltailthreshold", 6)
local bombletDetonationInterval = GetFloatParam("bombletdetonationinterval", 0.02)
local nextBombletDetonationTime = 0
local triggerRaycastMaxDist = GetFloatParam("triggerraycastdist", 140)
local triggerRaycastRadius = GetFloatParam("triggerraycastradius", 0.03)
local triggerRaycastInterval = GetFloatParam("triggerraycastinterval", 0.03)
-- Lightweight release timing model:
-- keep raycast trigger, but tune bomblet arm delay to match a natural release distance.
local desiredBombletReleaseDistance = GetFloatParam("bombletreleasedistance", 50.0)
if desiredBombletReleaseDistance < 30.0 then desiredBombletReleaseDistance = 30.0 end
if desiredBombletReleaseDistance > 220.0 then desiredBombletReleaseDistance = 220.0 end
local defaultBombletArmDelay = (triggerRaycastMaxDist - desiredBombletReleaseDistance) / math.max(1.0, speedP)
if defaultBombletArmDelay < 0.08 then defaultBombletArmDelay = 0.08 end
if defaultBombletArmDelay > 1.20 then defaultBombletArmDelay = 1.20 end
local bombletArmDelay = GetFloatParam("bombletarmdelay", defaultBombletArmDelay)
if bombletArmDelay < 0.08 then bombletArmDelay = 0.08 end
if bombletArmDelay > 1.20 then bombletArmDelay = 1.20 end
local nextTriggerRaycastTime = 0
local remainingBomblets = 0
local bombletDetonationOrder = {}
local nextPendingBombletOrderIndex = 1
local bombletBaseFuseLengths = {}
local firstBombletFuse = 0
local clusterFinished = false
local finalBombletEventSent = false
local lastBombletExplosionPos = nil
local bombletFxScale = 0.26 -- 74% smaller than warhead blast visuals
local bombletFlashFx = {
	queue = {},
	flashDuration = 0.14,
	warmDuration = 0.28,
	maxQueue = 10
}
local clusterDispersionMul = 1.0
local clusterFuseMul = 1.0
local clusterYieldMul = 1.0
local clusterDebrisMul = 1.0
local releaseSpreadScale = 1.0
local releaseChaosScale = 1.0
local listedAudioLoudnessMul = 2.0
local hostNativeExplosionCompensationMul = 0.72
local igniteLoopDistance = 1000.0
local igniteLoopBoostMul = 100.0
-- Match ignite-loop playback ceiling to the close explosion bank.
local igniteLoopGain = 1.65 * listedAudioLoudnessMul * igniteLoopBoostMul
local igniteLoopCap = 2.45 * listedAudioLoudnessMul * igniteLoopBoostMul
local igniteLoopSoftKnee = 1.35 * igniteLoopBoostMul
local igniteLoopAttackRate = GetFloatParam("igniteloopattackrate", 4.6)
local igniteLoopReleaseRate = GetFloatParam("igniteloopreleaserate", 6.0)
if igniteLoopAttackRate < 0.1 then igniteLoopAttackRate = 0.1 end
if igniteLoopReleaseRate < 0.1 then igniteLoopReleaseRate = 0.1 end
local igniteLoopSmoothedVolume = 0
local explosionNominalDistance = 320.0
local explosionSoundGain = 6.1875
local explosionSoundCap = 9.1875
local explosionSoundSoftKnee = 5.0625
local explosionNearCompStart = 10.0
local explosionNearCompEnd = 30.0
local explosionNearCompMin = 0.78
local clusterExplosionAudio = {
	releasePaths = {
		[1] = "explosion/m6.ogg",
		[2] = "explosion/m3.ogg"
	},
	releaseGain = {
		[1] = 1.00,
		[2] = 1.00
	},
	bombletPaths = {
		close = "MOD/explosion-close.ogg",
		mid = "MOD/explosion-mid.ogg",
		far = "MOD/explosion-far.ogg",
		veryfar = "MOD/explosion-veryfar.ogg"
	},
	bombletNominalDistance = {
		close = explosionNominalDistance,
		mid = 512.0,
		far = explosionNominalDistance * 2.40,
		veryfar = explosionNominalDistance * 3.40
	},
	bombletBankGain = {
		close = 1.00 * listedAudioLoudnessMul,
		mid = 0.94 * listedAudioLoudnessMul,
		far = 0.80 * listedAudioLoudnessMul,
		veryfar = 0.74 * listedAudioLoudnessMul
	},
	bombletProfile = {
		closeMax = 35.0,
		midMax = 110.0,
		farMax = 260.0,
		gain = 0.86,
		midNearBoostPeak = 1.00,
		midNearBoostEnd = 58.0
	},
	bombletPlaybackMix = {
		close = {world = 1.00, anchor = 0.00, pull = 0.00},
		mid = {world = 1.00, anchor = 0.00, pull = 0.00},
		far = {world = 0.82, anchor = 0.14, pull = 0.78},
		veryfar = {world = 0.82, anchor = 0.18, pull = 0.86}
	},
	handles = {}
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
local STRIKE_TAG_YIELD_MUL = "bunkerbuster_yieldmul"
local STRIKE_TAG_CLUSTER_DISPERSION_MUL = "bunkerbuster_clusterdispersionmul"
local STRIKE_TAG_CLUSTER_FUSE_MUL = "bunkerbuster_clusterfusemul"
local clientExplosion1LastTime = -10.0
local clientExplosion2LastTime = -10.0
local clientExplosion1LastPos = nil
local clientExplosion2LastPos = nil
local clientBombletExplosionLastTime = -10.0
local clientBombletExplosionLastPos = nil
local clusterExplosionDedupWindow = 0.08
local clusterExplosionDedupDistance = 8.0
local bombletExplosionSoundDedupWindow = 0.03
local bombletExplosionSoundDedupDistance = 3.0
local panelCount = 0
local bombletCount = 0
local updateBombletFlashQueue
local sqrt = math.sqrt
local ZERO_VEC_EPS_SQ = 0.000001

local abs = math.abs
local exp = math.exp
local max = math.max

local function GetAdaptiveBombletDetonationBudget(step)
	step = step or GetTimeStep()
	if step > 0.024 then
		return 1
	elseif step > 0.018 then
		return math.max(1, bombletExplosionsPerTick - 1)
	end
	return bombletExplosionsPerTick
end

local function GetAdaptiveReleaseBudget(base, step)
	step = step or GetTimeStep()
	if step > 0.024 then
		return 1
	elseif step > 0.018 then
		return math.max(1, base - 1)
	end
	return base
end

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
		_orig_DebugPrint("[BunkerDamage][cluster] " .. tostring(message))
	end
end

local function applyCoverProtectionMul(exposure, protectionMul)
	exposure = clampRange(tonumber(exposure) or 0, 0, 1)
	protectionMul = tonumber(protectionMul) or 1.0
	if exposure <= 0 or protectionMul >= 0.999 and protectionMul <= 1.001 then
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

local function getScriptedExplosionBaseVolume(baseVolume)
	local playBaseVolume = tonumber(baseVolume) or 1.0
	playBaseVolume = playBaseVolume * hostNativeExplosionCompensationMul
	return playBaseVolume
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

local function ensureClusterReleaseExplosionSounds()
	if clusterExplosionAudio.handles.release1 then
		return
	end
	local paths = clusterExplosionAudio.releasePaths
	clusterExplosionAudio.handles.release1 = LoadSound(paths[1], explosionNominalDistance)
	clusterExplosionAudio.handles.release2 = LoadSound(paths[2], explosionNominalDistance)
end

local function ensureBombletExplosionSounds()
	if clusterExplosionAudio.handles.bombletClose then
		return
	end
	local paths = clusterExplosionAudio.bombletPaths
	local nominal = clusterExplosionAudio.bombletNominalDistance
	clusterExplosionAudio.handles.bombletClose = LoadSound(paths.close, nominal.close)
	clusterExplosionAudio.handles.bombletMid = LoadSound(paths.mid, nominal.mid)
	clusterExplosionAudio.handles.bombletFar = LoadSound(paths.far, nominal.far)
	clusterExplosionAudio.handles.bombletVeryFar = LoadSound(paths.veryfar, nominal.veryfar)
end

local function pickBombletExplosionBank(dist)
	local profile = clusterExplosionAudio.bombletProfile
	if dist < profile.closeMax then
		return "close", profile
	end
	if dist < profile.midMax then
		return "mid", profile
	end
	if dist < profile.farMax then
		return "far", profile
	end
	return "veryfar", profile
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
				local floorSpan = math.max(1.0, 1000.0 - 500.0)
				local floorT = clampRange((dist - 500.0) / floorSpan, 0, 1)
				farBaseFloor = 0.18 * (floorT * floorT * (3.0 - 2.0 * floorT))
			end
		end
		if baseVolume < farBaseFloor then
			baseVolume = farBaseFloor
		end
		local farRef = math.max(1.0, igniteLoopDistance * 3.10)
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
	local span = math.max(1.0, endDist - startDist)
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
	local span = math.max(1.0, endDist - startDist)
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

function clusterApplyPerfLifecycleToHandle(handle, keepLive, cleanupReady)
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

function clusterMarkCleanupProtection(keepLive, cleanupReady)
	local seen = {}
	local function apply(handle)
		if handle and handle ~= 0 and not seen[handle] then
			seen[handle] = true
			clusterApplyPerfLifecycleToHandle(handle, keepLive, cleanupReady)
		end
	end

	apply(corebody)
	apply(coreshape)
	apply(cone)
	apply(tail)
	apply(directionshape)
	apply(CoMShape)
	apply(raycastshape)
	if panels then
		for i = 1, #panels do
			apply(panels[i])
		end
	end
	if panelcentreshapes then
		for i = 1, #panelcentreshapes do
			apply(panelcentreshapes[i])
		end
	end
	if panelbodies then
		for i = 1, #panelbodies do
			apply(panelbodies[i])
		end
	end
	if bomblets then
		for i = 1, #bomblets do
			apply(bomblets[i])
		end
	end
	if bombletbodies then
		for i = 1, #bombletbodies do
			apply(bombletbodies[i])
		end
	end
end

local function clusterPropDebugPrint(msg)
	if not server.propDebugMode then
		return
	end
	DebugPrint("[ClusterPropDebug] " .. tostring(msg))
end

local function clusterPropDebugState(label, force)
	if not server.propDebugMode or not server.propMode or not corebody or corebody == 0 or not IsHandleValid(corebody) then
		return
	end
	local now = GetTime()
	if (not force) and now < (server.propDebugLastPrint or 0) + 0.50 then
		return
	end
	server.propDebugLastPrint = now
	server.propDebugSeq = (server.propDebugSeq or 0) + 1
	local coreT = GetBodyTransform(corebody)
	local coreVel = GetBodyVelocity(corebody) or Vec(0, 0, 0)
	local coreDynamic = IsBodyDynamic(corebody)
	local coreActive = IsBodyActive(corebody)
	local coreJointed = IsBodyJointedToStatic(corebody)
	local coreMass = GetBodyMass(corebody)
	local delta = Vec(0, 0, 0)
	if server.propDebugLastCorePos then
		delta = VecSub(coreT.pos, server.propDebugLastCorePos)
	end
	server.propDebugLastCorePos = copyVec(coreT.pos)
	clusterPropDebugPrint(
		tostring(label) ..
		" seq=" .. tostring(server.propDebugSeq or 0) ..
		" pos=" .. VecStr(coreT.pos) ..
		" vel=" .. VecStr(coreVel) ..
		" dpos=" .. VecStr(delta) ..
		" dyn=" .. tostring(coreDynamic) ..
		" active=" .. tostring(coreActive) ..
		" jointed=" .. tostring(coreJointed) ..
		" mass=" .. string.format("%.3f", tonumber(coreMass) or 0) ..
		" triggered=" .. tostring(triggered) ..
		" bombs=" .. tostring(bombstriggered) ..
		" panels=" .. tostring(panelCount or 0) ..
		" bomblets=" .. tostring(bombletCount or 0)
	)

	local function debugPeerBody(peerLabel, body)
		if not body or body == 0 or not IsHandleValid(body) then
			clusterPropDebugPrint(peerLabel .. " handle=invalid")
			return
		end
		local peerT = GetBodyTransform(body)
		local peerVel = GetBodyVelocity(body) or Vec(0, 0, 0)
		clusterPropDebugPrint(
			peerLabel ..
			" pos=" .. VecStr(peerT.pos) ..
			" vel=" .. VecStr(peerVel) ..
			" dyn=" .. tostring(IsBodyDynamic(body)) ..
			" active=" .. tostring(IsBodyActive(body)) ..
			" jointed=" .. tostring(IsBodyJointedToStatic(body)) ..
			" mass=" .. string.format("%.3f", tonumber(GetBodyMass(body)) or 0)
		)
	end

	if panelbodies and panelbodies[1] then
		debugPeerBody("panel1", panelbodies[1])
	end
	if bombletbodies and bombletbodies[1] then
		debugPeerBody("bomblet1", bombletbodies[1])
	end
end

local function isClusterPropEnabled()
	local persisted = (GetFloat(server.propPersistedKey) == 1) or (GetFloat(server.propSavePersistedKey) == 1)
	local rawValue = GetFloat(server.propEnabledKey)
	if not persisted and rawValue == nil then
		return true
	end
	return (tonumber(rawValue) or 1) ~= 0
end

local function shouldDetonateClusterBomblets()
	return (not server.propMode) or server.propArmed
end

local function cacheClusterPropAttachmentTransforms()
	server.propPanelLocalTransforms = {}
	server.propBombletLocalTransforms = {}
	if not coreStartT then
		return
	end
	for i = 1, panelCount do
		local body = panelbodies[i]
		if body and body ~= 0 and IsHandleValid(body) then
			server.propPanelLocalTransforms[i] = TransformToLocalTransform(coreStartT, GetBodyTransform(body))
		end
	end
	for i = 1, bombletCount do
		local body = bombletbodies[i]
		if body and body ~= 0 and IsHandleValid(body) then
			server.propBombletLocalTransforms[i] = TransformToLocalTransform(coreStartT, GetBodyTransform(body))
		end
	end
end

local function syncClusterPropAttachments()
	if not server.propMode or not corebody or corebody == 0 or not IsHandleValid(corebody) then
		return
	end
	local coreT = GetBodyTransform(corebody)
	for i = 1, panelCount do
		local body = panelbodies[i]
		local localT = server.propPanelLocalTransforms[i]
		local keepLatched = (not triggered) or (panelReleaseActive and i >= panelReleaseIndex)
		if keepLatched and body and body ~= 0 and IsHandleValid(body) and localT then
			local targetT = TransformToParentTransform(coreT, localT)
			local bodyT = GetBodyTransform(body)
			ConstrainPosition(body, corebody, bodyT.pos, targetT.pos, 24, 2600)
			ConstrainOrientation(body, corebody, bodyT.rot, targetT.rot, 18, 2200)
		end
	end
	for i = 1, bombletCount do
		local body = bombletbodies[i]
		local localT = server.propBombletLocalTransforms[i]
		local keepLatched = (not triggered) or (not bombstriggered) or ((not done) and (not bombletReleaseActive)) or (bombletReleaseActive and i >= bombletReleaseIndex)
		if keepLatched and body and body ~= 0 and IsHandleValid(body) and localT then
			local targetT = TransformToParentTransform(coreT, localT)
			local bodyT = GetBodyTransform(body)
			ConstrainPosition(body, corebody, bodyT.pos, targetT.pos, 28, 1800)
			ConstrainOrientation(body, corebody, bodyT.rot, targetT.rot, 22, 1200)
		end
	end
end

server.setClusterPropAttachmentCollisionEnabled = function(enable)
	local mask = enable and (255-2) or 0
	for i = 1, panelCount do
		local panelShape = panels[i]
		if panelShape and panelShape ~= 0 and IsHandleValid(panelShape) then
			SetShapeCollisionFilter(panelShape, 2, mask)
		end
	end
	for i = 1, bombletCount do
		local bombletShape = bomblets[i]
		if bombletShape and bombletShape ~= 0 and IsHandleValid(bombletShape) then
			SetShapeCollisionFilter(bombletShape, 2, mask)
		end
	end
end

server.ensureClusterPropAwake = function(forceNudge)
	if not server.propMode or triggered or bombstriggered or not corebody or corebody == 0 or not IsHandleValid(corebody) then
		return
	end
	if forceNudge then
		SetBodyActive(corebody, true)
	end
end

local function getClusterPropDirection()
	if corebody and corebody ~= 0 and IsHandleValid(corebody) then
		local bodyVel = GetBodyVelocity(corebody) or Vec(0, 0, 0)
		if VecDot(bodyVel, bodyVel) > ZERO_VEC_EPS_SQ then
			return VecNormalize(bodyVel), VecLength(bodyVel)
		end
	end
	local fallback = normalbodydir
	if (not fallback) or VecDot(fallback, fallback) < ZERO_VEC_EPS_SQ then
		fallback = Vec(0, 0, 1)
	end
	return VecNormalize(fallback), 0
end

server.clearReleasePlan = function()
	server.releasePlan = server.releasePlan or {}
	server.releasePlan.panelCenter = nil
	server.releasePlan.panelPositions = nil
	server.releasePlan.panelVelocities = nil
	server.releasePlan.panelImpulses = nil
	server.releasePlan.panelSpin = nil
	server.releasePlan.bombletCenter = nil
	server.releasePlan.bombletPositions = nil
	server.releasePlan.bombletVelocities = nil
	server.releasePlan.bombletImpulses = nil
	server.releasePlan.bombletSpin = nil
end

server.capturePanelReleasePlan = function(centerPos)
	if not centerPos then
		if corebody and corebody ~= 0 and IsHandleValid(corebody) then
			centerPos = GetBodyTransform(corebody).pos
		elseif CoMShape and CoMShape ~= 0 and IsHandleValid(CoMShape) then
			centerPos = GetShapeWorldTransform(CoMShape).pos
		else
			centerPos = Vec(0, 0, 0)
		end
	end
	server.releasePlan = server.releasePlan or {}
	server.releasePlan.panelCenter = copyVec(centerPos)
	server.releasePlan.panelPositions = {}
	server.releasePlan.panelVelocities = {}
	server.releasePlan.panelImpulses = {}
	server.releasePlan.panelSpin = {}
	local normalDir = normalbodydir
	if (not normalDir) or VecDot(normalDir, normalDir) < ZERO_VEC_EPS_SQ then
		normalDir = Vec(0, 0, 1)
	end
	if server.propMode and directionshape and directionshape ~= 0 and IsHandleValid(directionshape) then
		local shapeDir = TransformToParentVec(GetShapeWorldTransform(directionshape), Vec(0, 0, 1))
		if VecDot(shapeDir, shapeDir) > ZERO_VEC_EPS_SQ then
			normalDir = VecNormalize(shapeDir)
		end
	end
	local upDir = Vec(0, 1, 0)
	if corebody and corebody ~= 0 and IsHandleValid(corebody) then
		local bodyUp = TransformToParentVec(GetBodyTransform(corebody), Vec(0, 1, 0))
		if VecDot(bodyUp, bodyUp) > ZERO_VEC_EPS_SQ then
			upDir = VecNormalize(bodyUp)
		end
	end
	local baseCarrierVel = bodynewvel or Vec(0, 0, 0)
	if corebody and corebody ~= 0 and IsHandleValid(corebody) then
		baseCarrierVel = GetBodyVelocity(corebody) or baseCarrierVel
	end
	local spreadScale = releaseSpreadScale
	local chaosScale = releaseChaosScale
	for i = 1, panelCount do
		local panelShape = panelcentreshapes[i]
		if panelShape and panelShape ~= 0 and IsHandleValid(panelShape) then
			local panelPos = copyVec(GetShapeWorldTransform(panelShape).pos)
			server.releasePlan.panelPositions[i] = panelPos
			if server.propMode then
				local clustervec = VecSub(panelPos, server.releasePlan.panelCenter)
				local outward = upDir
				if VecDot(clustervec, clustervec) >= ZERO_VEC_EPS_SQ then
					outward = VecNormalize(clustervec)
				end
				local randomspread = Vec(
					fxRand(-0.45, 0.45) * spreadScale,
					fxRand(-0.08, 0.70) * spreadScale,
					fxRand(-0.45, 0.45) * spreadScale
				)
				local finalvec = VecAdd(VecScale(outward, 2.45 * spreadScale), VecAdd(VecScale(upDir, 0.95 * spreadScale), randomspread))
				local forwardLeak = VecDot(finalvec, normalDir)
				if forwardLeak > 0 then
					finalvec = VecSub(finalvec, VecScale(normalDir, forwardLeak * 0.85))
				end
				if VecDot(finalvec, finalvec) < ZERO_VEC_EPS_SQ then
					finalvec = upDir
				end
				local panelDir = VecNormalize(finalvec)
				server.releasePlan.panelVelocities[i] = VecAdd(VecScale(baseCarrierVel, 0.34), VecScale(panelDir, fxRand(6.2, 8.8) * spreadScale * chaosScale))
				server.releasePlan.panelImpulses[i] = VecScale(panelDir, fxRand(3600, 5000) * spreadScale * chaosScale)
				server.releasePlan.panelSpin[i] = Vec(
					fxRand(-12, 12) * chaosScale,
					fxRand(-12, 12) * chaosScale,
					fxRand(-12, 12) * chaosScale
				)
			end
		end
	end
end

server.captureBombletReleasePlan = function(centerPos)
	if not centerPos then
		if corebody and corebody ~= 0 and IsHandleValid(corebody) then
			centerPos = GetBodyTransform(corebody).pos
		elseif CoMShape and CoMShape ~= 0 and IsHandleValid(CoMShape) then
			centerPos = GetShapeWorldTransform(CoMShape).pos
		else
			centerPos = Vec(0, 0, 0)
		end
	end

	local normalDir = normalbodydir
	if (not normalDir) or VecDot(normalDir, normalDir) < ZERO_VEC_EPS_SQ then
		normalDir = Vec(0, 0, 1)
	end
	if server.propMode and directionshape and directionshape ~= 0 and IsHandleValid(directionshape) then
		local shapeDir = TransformToParentVec(GetShapeWorldTransform(directionshape), Vec(0, 0, 1))
		if VecDot(shapeDir, shapeDir) > ZERO_VEC_EPS_SQ then
			normalDir = VecNormalize(shapeDir)
		end
	end
	local upDir = Vec(0, 1, 0)
	if corebody and corebody ~= 0 and IsHandleValid(corebody) then
		local bodyUp = TransformToParentVec(GetBodyTransform(corebody), Vec(0, 1, 0))
		if VecDot(bodyUp, bodyUp) > ZERO_VEC_EPS_SQ then
			upDir = VecNormalize(bodyUp)
		end
	end

	local baseCarrierVel = bodynewvel or Vec(0, 0, 0)
	if corebody and corebody ~= 0 and IsHandleValid(corebody) then
		baseCarrierVel = GetBodyVelocity(corebody) or baseCarrierVel
	end
	local inheritedForward = VecDot(baseCarrierVel, normalDir)
	local inheritedForwardPart = VecScale(normalDir, math.max(0, inheritedForward) * (server.propMode and 0.10 or 0.20))
	local inheritedLateralPart = VecScale(VecSub(baseCarrierVel, VecScale(normalDir, inheritedForward)), server.propMode and 0.35 or 0.55)
	local spreadScale = releaseSpreadScale
	local chaosScale = releaseChaosScale

	server.releasePlan = server.releasePlan or {}
	server.releasePlan.bombletCenter = copyVec(centerPos)
	server.releasePlan.bombletPositions = {}
	server.releasePlan.bombletVelocities = {}
	server.releasePlan.bombletImpulses = {}
	server.releasePlan.bombletSpin = {}

	for i = 1, bombletCount do
		local pos = nil
		local bombletShape = bomblets[i]
		if bombletShape and bombletShape ~= 0 and IsHandleValid(bombletShape) then
			pos = GetShapeWorldTransform(bombletShape).pos
		elseif bombletbodies[i] and bombletbodies[i] ~= 0 and IsHandleValid(bombletbodies[i]) then
			pos = GetBodyTransform(bombletbodies[i]).pos
		end

		if pos then
			pos = copyVec(pos)
			server.releasePlan.bombletPositions[i] = pos

			local clustervec = VecSub(pos, server.releasePlan.bombletCenter)
			local outward = Vec(0, 1, 0)
			if VecDot(clustervec, clustervec) >= ZERO_VEC_EPS_SQ then
				outward = VecNormalize(clustervec)
			end
			local randomspread = nil
			local finalvec = nil
			if server.propMode then
				randomspread = Vec(
					fxRand(-0.65, 0.65) * spreadScale,
					fxRand(-0.15, 0.65) * spreadScale,
					fxRand(-0.65, 0.65) * spreadScale
				)
				finalvec = VecAdd(VecScale(outward, 1.55 * spreadScale), VecAdd(VecScale(upDir, 0.95 * spreadScale), randomspread))
			else
				randomspread = Vec(
					fxRand(-1.35, 1.35) * spreadScale,
					fxRand(-0.45, 1.20) * spreadScale,
					fxRand(-1.35, 1.35) * spreadScale
				)
				finalvec = VecAdd(VecScale(outward, 2.8 * spreadScale), randomspread)
			end
			local forwardLeak = VecDot(finalvec, normalDir)
			if forwardLeak > 0 then
				finalvec = VecSub(finalvec, VecScale(normalDir, forwardLeak * (server.propMode and 0.88 or 0.50)))
			end
			if VecDot(finalvec, finalvec) < ZERO_VEC_EPS_SQ then
				finalvec = server.propMode and upDir or Vec(0, 1, 0)
			end

			local scatterDir = VecNormalize(finalvec)
			if server.propMode then
				server.releasePlan.bombletVelocities[i] = VecAdd(
					VecAdd(inheritedForwardPart, inheritedLateralPart),
					VecScale(scatterDir, fxRand(6.5, 10.0) * spreadScale * chaosScale)
				)
				server.releasePlan.bombletImpulses[i] = VecScale(scatterDir, fxRand(900, 1550) * spreadScale * chaosScale)
				server.releasePlan.bombletSpin[i] = Vec(
					fxRand(-11, 11) * chaosScale,
					fxRand(-11, 11) * chaosScale,
					fxRand(-11, 11) * chaosScale
				)
			else
				server.releasePlan.bombletVelocities[i] = VecAdd(
					VecAdd(inheritedForwardPart, inheritedLateralPart),
					VecScale(scatterDir, fxRand(11.0, 16.0) * spreadScale * chaosScale)
				)
				server.releasePlan.bombletImpulses[i] = VecScale(scatterDir, fxRand(2200, 3400) * spreadScale * chaosScale)
				server.releasePlan.bombletSpin[i] = Vec(
					fxRand(-16, 16) * chaosScale,
					fxRand(-16, 16) * chaosScale,
					fxRand(-16, 16) * chaosScale
				)
			end
		end
	end
end

local function forEachConnectedPlayer(visitor)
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
	if type(GetPlayerBodies) == "function" then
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
	if type(QueryRejectBody) == "function" and corebody and corebody ~= 0 then
		QueryRejectBody(corebody)
	end
	rejectBodyList(rejectBodies)
	local hit, hitDist = QueryRaycast(origin, dir, dist, 0.12, false)
	return (not hit) or hitDist >= dist - 0.10
end

local function getCoverExposure(blastPos, playerId, playerCenterPos, rejectBodies)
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

	local originOffsets = {
		Vec(0, 0, 0),
		VecScale(side, 0.65),
		VecScale(side, -0.65),
		Vec(0, 0.45, 0)
	}
	local targetOffsets = {
		Vec(0, 0.00, 0),
		Vec(0, 0.35, 0),
		Vec(0, -0.35, 0)
	}

	local visible = 0
	local total = 0
	for i = 1, #originOffsets do
		local origin = VecAdd(blastPos, originOffsets[i])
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

local function getVehicleOccupantProtection(blastPos, playerId, playerCenterPos, rejectBodies)
	if not blastPos or type(GetPlayerVehicle) ~= "function" then
		return 1.0, 1.0, 1.0, "none"
	end
	local vehicle = GetPlayerVehicle(playerId)
	if not vehicle or vehicle == 0 then
		return 1.0, 1.0, 1.0, "none"
	end

	local samplePos = playerCenterPos
	if type(GetVehicleTransform) == "function" and type(GetVehicleDriverPos) == "function" then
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

local function applyPlayerBlastDamage(blastPos, preset, damageMul, rejectBodies)
	if not blastPos or type(ApplyPlayerDamage) ~= "function" or type(preset) ~= "table" then
		return
	end
	local innerRadius = tonumber(preset.innerRadius) or 0
	local outerRadius = tonumber(preset.outerRadius) or innerRadius
	local scale = tonumber(damageMul) or 1.0
	local maxDamage = (tonumber(preset.maxDamage) or 0) * scale
	local minDamage = (tonumber(preset.minDamage) or 0) * scale
	local minExposure = clampRange(tonumber(preset.minExposure) or 0, 0, 1)
	local guaranteedRadius = tonumber(preset.guaranteedRadius) or 0
	local guaranteedDamage = (tonumber(preset.guaranteedDamage) or maxDamage) * scale
	local maxRelevantRadius = math.max(outerRadius, guaranteedRadius)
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
		local vehicleDamageMul, vehicleGuaranteedRadiusMul, vehicleGuaranteedDamageMul, vehicleState = 1.0, 1.0, 1.0, "none"
		local vehicleProtectionChecked = false
		if guaranteedRadius > 0 and playerCenterDist <= guaranteedRadius then
			vehicleDamageMul, vehicleGuaranteedRadiusMul, vehicleGuaranteedDamageMul, vehicleState =
				getVehicleOccupantProtection(blastPos, playerId, playerCenterPos, combinedRejectBodies)
			vehicleProtectionChecked = true
		end
		local coverExposure = getCoverExposure(blastPos, playerId, playerCenterPos, combinedRejectBodies)
		local coverProtectionMul = clampRange(tonumber(preset.coverProtectionMul) or 1.0, 0, 2.0)
		if coverProtectionMul < 0.999 or coverProtectionMul > 1.001 then
			coverExposure = applyCoverProtectionMul(coverExposure, coverProtectionMul)
		end
		local effectiveGuaranteedRadius = guaranteedRadius * vehicleGuaranteedRadiusMul
		local effectiveGuaranteedDamage = guaranteedDamage * vehicleGuaranteedDamageMul
		if effectiveGuaranteedRadius > 0 and playerCenterDist <= effectiveGuaranteedRadius and effectiveGuaranteedDamage > 0.001 then
			if coverExposure >= GUARANTEED_BLAST_EXPOSURE_THRESHOLD then
				if damageDebugMode then
					damageDebugPrint(
						presetName ..
						" result=guaranteed_apply player=" .. tostring(playerId) ..
						" dist=" .. damageDebugFmt(playerCenterDist) ..
						" cover=" .. damageDebugFmt(coverExposure) ..
						" veh=" .. tostring(vehicleState) ..
						" vehDmgMul=" .. damageDebugFmt(vehicleDamageMul) ..
						" gRadius=" .. damageDebugFmt(effectiveGuaranteedRadius) ..
						" gDamage=" .. damageDebugFmt(effectiveGuaranteedDamage) ..
						" blast=" .. damageDebugVec(blastPos) ..
						" playerPos=" .. damageDebugVec(playerCenterPos)
					)
				end
				ApplyPlayerDamage(playerId, effectiveGuaranteedDamage, "explosion", tonumber(launchOwner) or 0)
				return
			end
		end
		local proximityBleedExposure = 0
		if outerRadius > 0 and playerCenterDist < outerRadius then
			local proximity = 1 - clampRange(playerCenterDist / outerRadius, 0, 1)
			proximityBleedExposure = clampRange(proximity * COVER_PROXIMITY_BLEED_MUL, 0, COVER_PROXIMITY_BLEED_CAP)
			if coverProtectionMul < 0.999 or coverProtectionMul > 1.001 then
				proximityBleedExposure = applyCoverProtectionMul(proximityBleedExposure, coverProtectionMul)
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
		local coverBleedExposure = clampRange(math.max(coverExposure * COVER_DAMAGE_EXPOSURE_SCALE, proximityBleedExposure), 0, 1)
		if coverBleedExposure > exposure then
			exposure = coverBleedExposure
		end
		if visibleCount <= 0 and exposure < COVER_DAMAGE_MIN_EXPOSURE then
			exposure = COVER_DAMAGE_MIN_EXPOSURE
		end
		if exposure < minExposure then
			exposure = minExposure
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

local function rebuildBombletFuseState()
	if not bombletBaseFuseLengths or #bombletBaseFuseLengths == 0 then
		return
	end
	firstBombletFuse = 0
	for i = 1, bombletCount do
		local baseFuse = bombletBaseFuseLengths[i] or 0
		local fuse = clampRange(baseFuse * clusterFuseMul, 0.45, 10.0)
		bombletfuselengths[i] = fuse
		if i == 1 or fuse < firstBombletFuse then
			firstBombletFuse = fuse
		end
	end
	table.sort(bombletDetonationOrder, function(a, b)
		local af = bombletfuselengths[a] or 0
		local bf = bombletfuselengths[b] or 0
		if af == bf then
			return a < b
		end
		return af < bf
	end)
	nextPendingBombletOrderIndex = 1
end

local function applyClusterBodyMetadata(handle)
	local taggedOwner = readStrikeTagNumber(handle, STRIKE_TAG_OWNER)
	if taggedOwner and taggedOwner > 0 then
		launchOwner = taggedOwner
	end
	local taggedQueueId = readStrikeTagNumber(handle, STRIKE_TAG_QUEUE_ID)
	if taggedQueueId and taggedQueueId > 0 then
		strikeQueueId = taggedQueueId
	end
	local fuseStateDirty = false
	local taggedDispersion = readStrikeTagNumber(handle, STRIKE_TAG_CLUSTER_DISPERSION_MUL)
	if taggedDispersion then
		local nextDispersion = clampRange(taggedDispersion, 0.5, 2.5)
		if math.abs(nextDispersion - clusterDispersionMul) > 0.0001 then
			clusterDispersionMul = nextDispersion
		end
	end
	local taggedFuse = readStrikeTagNumber(handle, STRIKE_TAG_CLUSTER_FUSE_MUL)
	if taggedFuse then
		local nextFuse = clampRange(taggedFuse, 0.35, 2.0)
		if math.abs(nextFuse - clusterFuseMul) > 0.0001 then
			clusterFuseMul = nextFuse
			fuseStateDirty = true
		end
	end
	local taggedYield = readStrikeTagNumber(handle, STRIKE_TAG_YIELD_MUL)
	if taggedYield then
		clusterYieldMul = clampRange(taggedYield, 0.2, 2.8)
	end
	releaseSpreadScale = clusterDispersionMul
	releaseChaosScale = 0.84 + 0.34 * clusterDebrisMul
	bombletExplosionStrength = clampRange((tonumber(GetFloatParam("bombletexplosionstrength", 2.6)) or 2.6) * clusterYieldMul, 0.5, 8.0)
	if fuseStateDirty and bombletfuselengths and bombletDetonationOrder and not bombstriggered and not bombletReleaseActive then
		rebuildBombletFuseState()
	end
	return readStrikeTaggedTarget(handle)
end

local function applyTrackedClusterTarget(targetVec, originPos)
	if not targetVec then
		return false
	end
	serverTarget = targetVec
	targetAcquired = true
	local sourcePos = originPos
	if (not sourcePos) and corebody and corebody ~= 0 and IsHandleValid(corebody) then
		local bodyT = GetBodyTransform(corebody)
		sourcePos = bodyT and bodyT.pos or nil
	end
	if not sourcePos and CoMShape and CoMShape ~= 0 and IsHandleValid(CoMShape) then
		sourcePos = GetShapeWorldTransform(CoMShape).pos
	end
	if not sourcePos then
		return false
	end
	normalbodydir = VecNormalize(VecSub(targetVec, sourcePos))
	bodynewvel = VecScale(normalbodydir, speed)
	coreFixDirectionChecked = false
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

local function broadcastClusterIgniteLoop(loopPos, baseVolume, active, force, now)
	now = now or GetTime()
	if (not force) and (not shouldBroadcastIgniteLoop(now, loopPos, baseVolume, active)) then
		return
	end
	ClientCall(0, "client.updateClusterIgniteLoop", loopPos, baseVolume or 0, active and 1 or 0)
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
			_orig_DebugPrint("[BunkerAudio][cluster] " .. string.format(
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
			_orig_DebugPrint("[BunkerAudio][cluster] " .. string.format(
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
			_orig_DebugPrint("[BunkerAudio][cluster] " .. string.format(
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

local function applyClusterBodyDebrisScatter(centerPos, includePanels, intensityMul)
	if not centerPos then
		return
	end
	local chaosScale = releaseChaosScale * (tonumber(intensityMul) or 1.0)

	local forwardDir = normalbodydir
	if (not forwardDir or VecDot(forwardDir, forwardDir) < ZERO_VEC_EPS_SQ) and corebody and IsHandleValid(corebody) then
		local coreVel = GetBodyVelocity(corebody)
		if coreVel and VecDot(coreVel, coreVel) > ZERO_VEC_EPS_SQ then
			forwardDir = VecNormalize(coreVel)
		end
	end
	if (not forwardDir) or VecDot(forwardDir, forwardDir) < ZERO_VEC_EPS_SQ then
		forwardDir = Vec(0, 0, 1)
	end

	local function scatterBody(body)
		if not (body and body ~= 0 and IsHandleValid(body)) then
			return
		end
		SetBodyActive(body, true)
		local bT = GetBodyTransform(body)
		local bPos = bT and bT.pos or centerPos
		local curVel = GetBodyVelocity(body) or Vec(0, 0, 0)

		local forwardComp = VecDot(curVel, forwardDir)
		local forwardPart = VecScale(forwardDir, math.max(0.0, forwardComp) * 0.14 * chaosScale)
		local sidePart = VecScale(VecSub(curVel, VecScale(forwardDir, forwardComp)), 0.55 * chaosScale)

		local outward = VecSub(bPos, centerPos)
		local jitter = Vec(fxRand(-1.0, 1.0) * chaosScale, fxRand(-0.3, 1.2) * chaosScale, fxRand(-1.0, 1.0) * chaosScale)
		outward = VecAdd(outward, jitter)
		if VecDot(outward, outward) < ZERO_VEC_EPS_SQ then
			outward = VecAdd(forwardDir, jitter)
		end
		outward = VecNormalize(outward)

		local scatterVel = VecAdd(
			VecAdd(forwardPart, sidePart),
			VecAdd(VecScale(outward, fxRand(10.0, 16.5) * chaosScale), Vec(0, fxRand(1.0, 3.0) * chaosScale, 0))
		)

		SetBodyVelocity(body, scatterVel)
		ApplyBodyImpulse(body, bPos, VecScale(outward, fxRand(9.0, 15.0) * chaosScale))
		SetBodyAngularVelocity(body, Vec(fxRand(-7.0, 7.0) * chaosScale, fxRand(-7.0, 7.0) * chaosScale, fxRand(-7.0, 7.0) * chaosScale))
	end

	scatterBody(corebody)
	if includePanels ~= false then
		for i = 1, panelCount do
			scatterBody(panelbodies[i])
		end
	end
end

local function playClusterReleaseExplosionSample(kind, pos, vol)
	ensureClusterReleaseExplosionSounds()
	local soundHandle = clusterExplosionAudio.handles["release" .. tostring(kind)]
	if not soundHandle then
		return
	end
	PlaySound(soundHandle, pos, vol)
end

local function playBombletExplosionSample(bankName, listenerPos, pos, vol)
	ensureBombletExplosionSounds()
	local soundHandle = nil
	if bankName == "close" then
		soundHandle = clusterExplosionAudio.handles.bombletClose
	elseif bankName == "mid" then
		soundHandle = clusterExplosionAudio.handles.bombletMid
	elseif bankName == "far" then
		soundHandle = clusterExplosionAudio.handles.bombletFar
	else
		soundHandle = clusterExplosionAudio.handles.bombletVeryFar
	end
	if not soundHandle then
		return
	end
	local mix = clusterExplosionAudio.bombletPlaybackMix[bankName] or clusterExplosionAudio.bombletPlaybackMix.close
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

function client.playClusterExplosionSound(kind, pos, baseVolume)
	if not pos then
		return
	end
	local now = GetTime()
	if kind == 1 then
		if clientExplosion1LastPos and (now - clientExplosion1LastTime) <= clusterExplosionDedupWindow then
			local dp1 = VecSub(pos, clientExplosion1LastPos)
			if VecLength(dp1) <= clusterExplosionDedupDistance then
				return
			end
		end
		ensureClusterReleaseExplosionSounds()
		local vol1 = getExplosionDistanceVolume(pos, baseVolume or 1.0) * (clusterExplosionAudio.releaseGain[1] or 1.0)
		if vol1 > 0.001 then
			local playback = igniteLoopPlaybackState
			local igniteBoost = math.max(0.0001, tonumber(igniteLoopBoostMul) or 1.0)
			local ignitePlay = tonumber(client.audioDebugLastIgnitePlay) or 0
			local ignitePlayBase = ignitePlay / igniteBoost
			local previousDuckMul = math.max(0.0001, tonumber(playback.duckMul) or 1.0)
			local duckTarget1 = 1.0 - (clampRange(vol1 / 1.8, 0, 1) * 0.28)
			if ignitePlayBase > 0.0001 and vol1 > 0.0001 then
				local ratioDuck1 = clampRange((vol1 * 0.98) / ignitePlayBase, playback.duckMin or 0.45, 1.0)
				duckTarget1 = math.min(duckTarget1, ratioDuck1)
			end
			playback.duckTarget = math.min(playback.duckTarget or 1.0, duckTarget1)
			playback.duckMul = math.min(playback.duckMul or 1.0, playback.duckTarget)
			playback.duckHoldUntil = math.max(playback.duckHoldUntil or 0.0, now + (playback.duckHoldTime or 0.22))
			local ignitePostPlay1 = ignitePlay
			local ignitePostBase1 = ignitePlayBase
			if clientIgniteLoopPos and ignitePlay > 0.001 then
				local rawPlay1 = ignitePlay / previousDuckMul
				local immediatePlay1 = rawPlay1 * (playback.duckMul or 1.0)
				local closeMul1, midMul1, farWorldMul1, farAnchorMul1, farAnchorPos1 = getIgniteLoopMix(clientIgniteLoopPos)
				local pitchOffset1 = (playback.pitchSmoothed or 1.0) - 1.0
				local closePitch1 = 1.0 + (pitchOffset1 * (playback.closePitchMix or 0.90))
				local midPitch1 = 1.0 + (pitchOffset1 * (playback.midPitchMix or 0.64))
				local farWorldPitch1 = 1.0 + (pitchOffset1 * (playback.farWorldPitchMix or 0.28))
				local farAnchorPitch1 = 1.0 + (pitchOffset1 * (playback.farAnchorPitchMix or 0.16))
				local closeVol1 = immediatePlay1 * closeMul1
				local midVol1 = immediatePlay1 * midMul1
				local farWorldVol1 = immediatePlay1 * farWorldMul1
				local farAnchorVol1 = immediatePlay1 * farAnchorMul1
				if playback.closeHandle and closeVol1 > 0.001 then
					PlayLoop(playback.closeHandle, clientIgniteLoopPos, closeVol1, true, closePitch1)
				end
				if playback.midHandle and midVol1 > 0.001 then
					PlayLoop(playback.midHandle, clientIgniteLoopPos, midVol1, true, midPitch1)
				end
				if playback.farWorldHandle and farWorldVol1 > 0.001 then
					PlayLoop(playback.farWorldHandle, clientIgniteLoopPos, farWorldVol1, true, farWorldPitch1)
				end
				if playback.farAnchorHandle and farAnchorVol1 > 0.001 and farAnchorPos1 then
					PlayLoop(playback.farAnchorHandle, farAnchorPos1, farAnchorVol1, true, farAnchorPitch1)
				end
				ignitePostPlay1 = immediatePlay1
				ignitePostBase1 = immediatePlay1 / igniteBoost
				client.audioDebugLastIgnitePlay = immediatePlay1
			end
			local _, dist1 = getExplosionListenerDistance(pos)
			if (client and (client.explosionAudioDebugMode or client.audioDebugMode)) ~= false and _orig_DebugPrint then
				local igniteDist = tonumber(client.audioDebugLastIgniteDist) or -1
				local igniteAge = math.max(0, now - (tonumber(client.audioDebugLastIgniteAt) or now))
				local igniteRatio = 0
				local igniteRatioBase = 0
				local igniteRatioPost1 = 0
				local igniteRatioPostBase1 = 0
				if vol1 > 0.0001 then
					igniteRatio = ignitePlay / vol1
					igniteRatioBase = ignitePlayBase / vol1
					igniteRatioPost1 = ignitePostPlay1 / vol1
					igniteRatioPostBase1 = ignitePostBase1 / vol1
				end
				_orig_DebugPrint("[BunkerAudio][cluster] " .. string.format(
					"release_explosion kind=1 dist=%.1f base=%.3f final=%.3f ignite_play=%.3f ignite_base=%.3f ignite_post=%.3f ignite_post_base=%.3f ignite_dist=%.1f ignite_age=%.2f ratio=%.2f ratio_base=%.2f ratio_post=%.2f ratio_post_base=%.2f",
					tonumber(dist1) or -1,
					tonumber(baseVolume) or 1.0,
					tonumber(vol1) or 0,
					ignitePlay,
					ignitePlayBase,
					ignitePostPlay1,
					ignitePostBase1,
					igniteDist,
					igniteAge,
					igniteRatio,
					igniteRatioBase,
					igniteRatioPost1,
					igniteRatioPostBase1
				))
			end
			playClusterReleaseExplosionSample(1, pos, vol1)
			clientExplosion1LastTime = now
			clientExplosion1LastPos = Vec(pos[1], pos[2], pos[3])
		end
	else
		if clientExplosion2LastPos and (now - clientExplosion2LastTime) <= clusterExplosionDedupWindow then
			local dp2 = VecSub(pos, clientExplosion2LastPos)
			if VecLength(dp2) <= clusterExplosionDedupDistance then
				return
			end
		end
		ensureClusterReleaseExplosionSounds()
		local vol2 = getExplosionDistanceVolume(pos, baseVolume or 1.0) * (clusterExplosionAudio.releaseGain[2] or 1.0)
		if vol2 > 0.001 then
			local playback = igniteLoopPlaybackState
			local igniteBoost = math.max(0.0001, tonumber(igniteLoopBoostMul) or 1.0)
			local ignitePlay = tonumber(client.audioDebugLastIgnitePlay) or 0
			local ignitePlayBase = ignitePlay / igniteBoost
			local previousDuckMul = math.max(0.0001, tonumber(playback.duckMul) or 1.0)
			local duckTarget2 = 1.0 - (clampRange(vol2 / 1.8, 0, 1) * 0.28)
			if ignitePlayBase > 0.0001 and vol2 > 0.0001 then
				local ratioDuck2 = clampRange((vol2 * 0.98) / ignitePlayBase, playback.duckMin or 0.45, 1.0)
				duckTarget2 = math.min(duckTarget2, ratioDuck2)
			end
			playback.duckTarget = math.min(playback.duckTarget or 1.0, duckTarget2)
			playback.duckMul = math.min(playback.duckMul or 1.0, playback.duckTarget)
			playback.duckHoldUntil = math.max(playback.duckHoldUntil or 0.0, now + (playback.duckHoldTime or 0.22))
			local ignitePostPlay2 = ignitePlay
			local ignitePostBase2 = ignitePlayBase
			if clientIgniteLoopPos and ignitePlay > 0.001 then
				local rawPlay2 = ignitePlay / previousDuckMul
				local immediatePlay2 = rawPlay2 * (playback.duckMul or 1.0)
				local closeMul2, midMul2, farWorldMul2, farAnchorMul2, farAnchorPos2 = getIgniteLoopMix(clientIgniteLoopPos)
				local pitchOffset2 = (playback.pitchSmoothed or 1.0) - 1.0
				local closePitch2 = 1.0 + (pitchOffset2 * (playback.closePitchMix or 0.90))
				local midPitch2 = 1.0 + (pitchOffset2 * (playback.midPitchMix or 0.64))
				local farWorldPitch2 = 1.0 + (pitchOffset2 * (playback.farWorldPitchMix or 0.28))
				local farAnchorPitch2 = 1.0 + (pitchOffset2 * (playback.farAnchorPitchMix or 0.16))
				local closeVol2 = immediatePlay2 * closeMul2
				local midVol2 = immediatePlay2 * midMul2
				local farWorldVol2 = immediatePlay2 * farWorldMul2
				local farAnchorVol2 = immediatePlay2 * farAnchorMul2
				if playback.closeHandle and closeVol2 > 0.001 then
					PlayLoop(playback.closeHandle, clientIgniteLoopPos, closeVol2, true, closePitch2)
				end
				if playback.midHandle and midVol2 > 0.001 then
					PlayLoop(playback.midHandle, clientIgniteLoopPos, midVol2, true, midPitch2)
				end
				if playback.farWorldHandle and farWorldVol2 > 0.001 then
					PlayLoop(playback.farWorldHandle, clientIgniteLoopPos, farWorldVol2, true, farWorldPitch2)
				end
				if playback.farAnchorHandle and farAnchorVol2 > 0.001 and farAnchorPos2 then
					PlayLoop(playback.farAnchorHandle, farAnchorPos2, farAnchorVol2, true, farAnchorPitch2)
				end
				ignitePostPlay2 = immediatePlay2
				ignitePostBase2 = immediatePlay2 / igniteBoost
				client.audioDebugLastIgnitePlay = immediatePlay2
			end
			local _, dist2 = getExplosionListenerDistance(pos)
			if (client and (client.explosionAudioDebugMode or client.audioDebugMode)) ~= false and _orig_DebugPrint then
				local igniteDist = tonumber(client.audioDebugLastIgniteDist) or -1
				local igniteAge = math.max(0, now - (tonumber(client.audioDebugLastIgniteAt) or now))
				local igniteRatio = 0
				local igniteRatioBase = 0
				local igniteRatioPost2 = 0
				local igniteRatioPostBase2 = 0
				if vol2 > 0.0001 then
					igniteRatio = ignitePlay / vol2
					igniteRatioBase = ignitePlayBase / vol2
					igniteRatioPost2 = ignitePostPlay2 / vol2
					igniteRatioPostBase2 = ignitePostBase2 / vol2
				end
				_orig_DebugPrint("[BunkerAudio][cluster] " .. string.format(
					"release_explosion kind=2 dist=%.1f base=%.3f final=%.3f ignite_play=%.3f ignite_base=%.3f ignite_post=%.3f ignite_post_base=%.3f ignite_dist=%.1f ignite_age=%.2f ratio=%.2f ratio_base=%.2f ratio_post=%.2f ratio_post_base=%.2f",
					tonumber(dist2) or -1,
					tonumber(baseVolume) or 1.0,
					tonumber(vol2) or 0,
					ignitePlay,
					ignitePlayBase,
					ignitePostPlay2,
					ignitePostBase2,
					igniteDist,
					igniteAge,
					igniteRatio,
					igniteRatioBase,
					igniteRatioPost2,
					igniteRatioPostBase2
				))
			end
			playClusterReleaseExplosionSample(2, pos, vol2)
			clientExplosion2LastTime = now
			clientExplosion2LastPos = Vec(pos[1], pos[2], pos[3])
		end
	end
end

function client.playBombletExplosionSound(pos, baseVolume)
	if not pos then
		return
	end
	local now = GetTime()
	if clientBombletExplosionLastPos and (now - clientBombletExplosionLastTime) <= bombletExplosionSoundDedupWindow then
		local dp = VecSub(pos, clientBombletExplosionLastPos)
		if VecLength(dp) <= bombletExplosionSoundDedupDistance then
			return
		end
	end

	ensureBombletExplosionSounds()
	local listenerPos, dist = getExplosionListenerDistance(pos)
	local bankName, profile = pickBombletExplosionBank(dist)
	local bankGainBase = clusterExplosionAudio.bombletBankGain[bankName] or 1.0
	local bankGain = bankGainBase
	local midNearBoost = 1.0
	if bankName == "mid" then
		local midBoostStart = profile.closeMax or 22.0
		local midBoostEnd = profile.midNearBoostEnd or (profile.midMax or 70.0)
		if dist <= midBoostEnd then
			local span = math.max(1.0, midBoostEnd - midBoostStart)
			local t = clampRange((dist - midBoostStart) / span, 0, 1)
			local smooth = t * t * (3.0 - 2.0 * t)
			midNearBoost = 1.0 + (((profile.midNearBoostPeak or 1.0) - 1.0) * (1.0 - smooth))
			bankGain = bankGain * midNearBoost
		end
	end
	local playbackBaseVolume = getScriptedExplosionBaseVolume(baseVolume)
	local baseDistVol = getExplosionDistanceVolume(pos, playbackBaseVolume)
	local profileGain = profile.gain or 1.0
	local vol = baseDistVol * bankGain * profileGain
	if vol > 0.001 then
		local playback = igniteLoopPlaybackState
		local mix = clusterExplosionAudio.bombletPlaybackMix[bankName] or clusterExplosionAudio.bombletPlaybackMix.close
		local worldVol = vol * (mix.world or 1.0)
		local anchorVol = vol * (mix.anchor or 0.0)
		local duckMax = 0.14
		local desiredRatioBase = 1.04
		if bankName == "close" then
			duckMax = 0.34
			desiredRatioBase = 0.96
		elseif bankName == "mid" then
			duckMax = 0.26
			desiredRatioBase = 1.00
		elseif bankName == "far" then
			duckMax = 0.18
			desiredRatioBase = 1.04
		end
		local igniteBoost = math.max(0.0001, tonumber(igniteLoopBoostMul) or 1.0)
		local ignitePlay = tonumber(client.audioDebugLastIgnitePlay) or 0
		local ignitePlayBase = ignitePlay / igniteBoost
		local previousDuckMul = math.max(0.0001, tonumber(playback.duckMul) or 1.0)
		local duckTarget = 1.0 - (clampRange(vol / 1.8, 0, 1) * duckMax)
		if ignitePlayBase > 0.0001 and vol > 0.0001 then
			local ratioDuck = clampRange((vol * desiredRatioBase) / ignitePlayBase, playback.duckMin or 0.45, 1.0)
			duckTarget = math.min(duckTarget, ratioDuck)
		end
		playback.duckTarget = math.min(playback.duckTarget or 1.0, duckTarget)
		playback.duckMul = math.min(playback.duckMul or 1.0, playback.duckTarget)
		playback.duckHoldUntil = math.max(playback.duckHoldUntil or 0.0, now + (playback.duckHoldTime or 0.22))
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
			local nominalDistance = ((clusterExplosionAudio.bombletNominalDistance or {})[bankName]) or 0
			if vol > 0.0001 then
				igniteRatio = ignitePlay / vol
				igniteRatioBase = ignitePlayBase / vol
				igniteRatioPost = ignitePostPlay / vol
				igniteRatioPostBase = ignitePostBase / vol
			end
			_orig_DebugPrint("[BunkerAudio][cluster] " .. string.format(
				"bomblet_explosion bank=%s dist=%.1f nominal=%.1f base=%.3f base_dist=%.3f bank_gain=%.3f near_boost=%.3f final=%.3f world=%.3f anchor=%.3f ignite_play=%.3f ignite_base=%.3f ignite_post=%.3f ignite_post_base=%.3f ignite_dist=%.1f ignite_age=%.2f ratio=%.2f ratio_base=%.2f ratio_post=%.2f ratio_post_base=%.2f",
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
		playBombletExplosionSample(bankName, listenerPos, pos, vol)
		clientBombletExplosionLastTime = now
		clientBombletExplosionLastPos = Vec(pos[1], pos[2], pos[3])
	end
end

function client.updateClusterIgniteLoop(pos, baseVolume, activeFlag)
	local playback = igniteLoopPlaybackState
	local newActive = (tonumber(activeFlag) or 0) ~= 0
	local now = GetTime()
	if pos then
		local newPos = Vec(pos[1], pos[2], pos[3])
		if playback.netPos and (playback.netPosTime or 0) > 0 then
			local sampleDt = math.max(0.016, now - (playback.netPosTime or 0))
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
	clientIgniteLoopBaseVolume = math.max(0, tonumber(baseVolume) or 0)
	clientIgniteLoopActive = newActive
	clientIgniteLoopLastNetAt = now
end

function client.tick(dt)
	updateClientIgniteLoop(dt)
	if not dt then
		return
	end
	updateBombletFlashQueue(dt)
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

local function getBombletShakeAmount(explosionPos, peakAmount)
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
	if dist >= 120 then
		return 0
	end
	if dist <= 30 then
		return peakAmount
	end

	local t = (dist - 30) / 90
	return peakAmount * (1 - t)
end

-- Warhead-style blast visuals scaled down for bomblet detonations.
function client.playBombletBlastFx(pos, strengthScale)
	if not pos then
		return
	end
	client.playBombletExplosionSound(pos, 0.62 * (tonumber(strengthScale) or 1.0))

	local strength = strengthScale or 1.0
	if strength < 0.55 then strength = 0.55 end
	if strength > 1.0 then strength = 1.0 end
	local fxMul = clampRange(tonumber(GetFloatParam("fxmul", 1.0)) or 1.0, 0.3, 2.4)
	local shakeMul = 0.0
	if isGlobalExplosionShakeEnabled() then
		shakeMul = clampRange(tonumber(GetFloatParam("screenshakemul", 1.0)) or 1.0, 0.0, 3.0)
	end

	local intensityScale = bombletFxScale * strength * fxMul
	local repeatCount = math.max(8, math.floor((50 * bombletFxScale) * clampRange(0.75 + 0.32 * fxMul, 0.55, 1.55) + 0.5))
	local emberLoops = math.max(7, math.floor((18 * bombletFxScale) * clampRange(1.05 + 0.16 * strength, 0.9, 1.35) + 0.5))
	local coreBurstCount = math.max(6, math.floor((18 * bombletFxScale) * clampRange(1.20 + 0.30 * strength, 1.0, 1.7) + 0.5))
	local spikeSpeed = 20.0 * bombletFxScale

	for i = 1, repeatCount do
		ParticleReset()
		ParticleType("plain")
		ParticleTile(5)
		ParticleCollide(0)
		ParticleRotation(fxRand(2.0, 3.0), 0.0, "easeout")
		ParticleRadius(1.0 * intensityScale, 0.4 * intensityScale)
		ParticleDrag(0.46)
		ParticleEmissive(2.5, 0.15, "easeout")
		ParticleColor(
			fxRand(0.98, 1.0), fxRand(0.64, 0.74), fxRand(0.38, 0.46),
			fxRand(0.80, 0.88), fxRand(0.32, 0.42), fxRand(0.14, 0.22)
		)
		ParticleGravity(fxRand(2.0, 6.0))
		ParticleAlpha(1, 0, "smooth")
		SpawnParticle(
			VecAdd(pos, Vec(fxRand(-0.9, 0.9) * bombletFxScale, fxRand(-0.9, 0.9) * bombletFxScale, fxRand(-0.9, 0.9) * bombletFxScale)),
			Vec(fxRand(-9.0, 9.0) * bombletFxScale, fxRand(-2.0, 3.5) * bombletFxScale, fxRand(-9.0, 9.0) * bombletFxScale),
			2.8
		)

		ParticleReset()
		ParticleRotation(fxRand(2.0, 3.0), 0.0, "easeout")
		ParticleTile(5)
		ParticleType("plain")
		ParticleCollide(0)
		ParticleRadius(0.2 * intensityScale, 0.4 * intensityScale)
		ParticleDrag(0.5)
		ParticleEmissive(1.95, 0.08, "easeout")
		ParticleColor(
			fxRand(0.95, 1.0), fxRand(0.54, 0.64), fxRand(0.26, 0.34),
			fxRand(0.62, 0.72), fxRand(0.24, 0.34), fxRand(0.08, 0.15)
		)
		ParticleGravity(fxRand(1.0, 4.5))
		ParticleAlpha(1, 0, "smooth")
		SpawnParticle(
			VecAdd(pos, Vec(fxRand(-0.9, 0.9) * bombletFxScale, fxRand(-0.9, 0.9) * bombletFxScale, fxRand(-0.9, 0.9) * bombletFxScale)),
			Vec(fxRand(-10.0, 10.0) * bombletFxScale, fxRand(-3.0, 3.0) * bombletFxScale, fxRand(-10.0, 10.0) * bombletFxScale),
			3.2
		)

		-- Sparse smoke bursts: visually close to warhead smoke but much cheaper in heavy cluster scenes.
		if i % 3 == 0 or i == repeatCount then
			local spike0 = Vec(fxRand(-spikeSpeed * 2.2, spikeSpeed * 2.2), fxRand(-28.0 * bombletFxScale, 28.0 * bombletFxScale), fxRand(-spikeSpeed * 2.2, spikeSpeed * 2.2))
			local spike1 = Vec(fxRand(-spikeSpeed * 2.2, spikeSpeed * 2.2), fxRand(-28.0 * bombletFxScale, 28.0 * bombletFxScale), fxRand(-spikeSpeed * 2.2, spikeSpeed * 2.2))
			local spike2 = Vec(fxRand(-spikeSpeed * 1.8, spikeSpeed * 1.8), fxRand(-36.0 * bombletFxScale, 36.0 * bombletFxScale), fxRand(-spikeSpeed * 1.8, spikeSpeed * 1.8))
			local spike3 = Vec(fxRand(-spikeSpeed * 1.8, spikeSpeed * 1.8), fxRand(-36.0 * bombletFxScale, 36.0 * bombletFxScale), fxRand(-spikeSpeed * 1.8, spikeSpeed * 1.8))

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
			ParticleAlpha(fxRand(0.66, 0.80), 0, "smooth")
			local spikeLifetime = fxRand(5.0, 10.0)
			SpawnParticle(VecAdd(pos, Vec(fxRand(-2.7, 2.7) * bombletFxScale, fxRand(-2.7, 2.7) * bombletFxScale, fxRand(-2.7, 2.7) * bombletFxScale)), spike0, spikeLifetime)
			SpawnParticle(VecAdd(pos, Vec(fxRand(-2.7, 2.7) * bombletFxScale, fxRand(-2.7, 2.7) * bombletFxScale, fxRand(-2.7, 2.7) * bombletFxScale)), spike1, spikeLifetime)
			SpawnParticle(VecAdd(pos, Vec(fxRand(-2.7, 2.7) * bombletFxScale, fxRand(-2.7, 2.7) * bombletFxScale, fxRand(-2.7, 2.7) * bombletFxScale)), spike2, spikeLifetime)
			SpawnParticle(VecAdd(pos, Vec(fxRand(-2.7, 2.7) * bombletFxScale, fxRand(-2.7, 2.7) * bombletFxScale, fxRand(-2.7, 2.7) * bombletFxScale)), spike3, spikeLifetime)
		end

		for j = 1, emberLoops do
			ParticleReset()
			ParticleEmissive(fxRand(1.35, 2.10), 0.16, "easeout")
			ParticleGravity(fxRand(-7.0, -10.0))
			ParticleRadius(fxRand(0.06, 0.1) * bombletFxScale, 0.0, "smooth")
			ParticleColor(1.0, 0.86, 0.62, 0.86, 0.25, 0.06)
			ParticleTile(4)
			ParticleDrag(0.04, 0.2)
			ParticleCollide(0, 1, "easeout")
			ParticleAlpha(fxRand(0.85, 0.98), 0, "smooth")
			SpawnParticle(
				VecAdd(pos, Vec(fxRand(-1.0, 1.0) * bombletFxScale, fxRand(-1.0, 1.0) * bombletFxScale, fxRand(-1.0, 1.0) * bombletFxScale)),
				VecAdd(
					Vec(fxRand(-5.0, 5.0) * bombletFxScale, fxRand(-5.0, 5.0) * bombletFxScale, fxRand(-5.0, 5.0) * bombletFxScale),
					Vec(fxRand(-10.0, 10.0) * bombletFxScale, fxRand(-10.0, 10.0) * bombletFxScale, fxRand(-10.0, 10.0) * bombletFxScale)
				),
				fxRand(5.0, 10.0)
			)
		end
	end

	for j = 1, coreBurstCount do
		local dir = VecNormalize(Vec(fxRand(-1.0, 1.0), fxRand(-0.14, 0.92), fxRand(-1.0, 1.0)))
		local speed = fxRand(18.0, 42.0) * intensityScale
		ParticleReset()
		ParticleType("plain")
		ParticleTile((j % 2 == 0) and 5 or 6)
		ParticleCollide(0)
		ParticleEmissive(fxRand(4.8, 7.4), 0.45, "easeout")
		ParticleGravity(fxRand(-1.0, 1.8))
		ParticleDrag(0.15)
		ParticleRadius(fxRand(0.035, 0.060) * intensityScale, 0.0, "easein")
		ParticleColor(
			1.0, fxRand(0.60, 0.74), fxRand(0.18, 0.27),
			1.0, fxRand(0.34, 0.46), fxRand(0.07, 0.12)
		)
		ParticleAlpha(fxRand(0.90, 1.0), 0, "smooth")
		SpawnParticle(
			VecAdd(pos, Vec(fxRand(-0.32, 0.32) * bombletFxScale, fxRand(-0.32, 0.32) * bombletFxScale, fxRand(-0.32, 0.32) * bombletFxScale)),
			VecScale(dir, speed),
			fxRand(0.28, 0.72)
		)
	end

	local flashPeak = (34.0 + 28.0 * strength) * intensityScale
	local warmPeak = flashPeak * 0.60
	PointLight(pos, 4.4, 3.9, 3.0, flashPeak)
	PointLight(VecAdd(pos, Vec(0, 0.18, 0)), 1.6, 0.72, 0.20, warmPeak)
	-- Cap transient flash tails so clustered detonations stay cheap when many bomblets overlap.
	local flashQueue = bombletFlashFx.queue
	if #flashQueue >= bombletFlashFx.maxQueue then
		table.remove(flashQueue, 1)
	end
	flashQueue[#flashQueue + 1] = {
		pos = Vec(pos[1], pos[2], pos[3]),
		time = 0,
		flashPeak = flashPeak * 0.94,
		warmPeak = warmPeak
	}
	publishCinematicBlastLight(pos, intensityScale * 1.55)
	local shakePeak = math.max(0.35, 1.2 * strength) * shakeMul
	local shakeAmount = getBombletShakeAmount(pos, shakePeak)
	if shakeAmount > 0.001 then
		ShakeCamera(shakeAmount)
	end
end

updateBombletFlashQueue = function(dt)
	local flashQueue = bombletFlashFx.queue
	if not dt or #flashQueue == 0 then
		return
	end

	for i = #flashQueue, 1, -1 do
		local e = flashQueue[i]
		e.time = e.time + dt

		local warmT = e.time / bombletFlashFx.warmDuration
		if warmT >= 1 then
			table.remove(flashQueue, i)
		else
			local flashT = e.time / bombletFlashFx.flashDuration
			if flashT < 1 then
				local q = 1 - flashT
				local flashCurve = q * q
				PointLight(e.pos, 5.0, 4.4, 3.4, e.flashPeak * flashCurve)
			end

			local warmQ = 1 - warmT
			local warmCurve = warmQ * warmQ * (0.88 + 0.12 * exp(-e.time * 10.0))
			local fillPos = VecAdd(e.pos, Vec(0, 0.24, 0))
			PointLight(fillPos, 1.72, 0.78, 0.18, e.warmPeak * warmCurve)
		end
	end
end

function server.init()
	launchOwner = nil
	strikeQueueId = 0
	server.propDebugLastPrint = 0
	server.propDebugStartTime = GetTime()
	server.propDebugLastCorePos = nil
	server.propDebugSeq = 0
	local propAnchorBody = FindBody("propanchor")
	corebody = FindBody("corebody") 
	coreshape = FindShape("coreshape") 
	directionshape = FindShape("direction") 
	CoMShape = FindShape("centreofmass")

	-- record the corebody start transform so we can apply impulses from spawn (not from where the body may end up)
	coreStartT = GetBodyTransform(corebody)

	speed = speedP
	clusterDispersionMul = clampRange(tonumber(GetFloatParam("dispersionmul", 1.0)) or 1.0, 0.5, 2.5)
	clusterFuseMul = clampRange(tonumber(GetFloatParam("fusemul", 1.0)) or 1.0, 0.35, 2.0)
	clusterYieldMul = clampRange(tonumber(GetFloatParam("yieldmul", 1.0)) or 1.0, 0.2, 2.8)
	clusterDebrisMul = clampRange(tonumber(GetFloatParam("debrismul", 1.0)) or 1.0, 0.35, 3.0)
	releaseSpreadScale = clusterDispersionMul
	releaseChaosScale = 0.84 + 0.34 * clusterDebrisMul
	bombletExplosionStrength = clampRange((tonumber(GetFloatParam("bombletexplosionstrength", 2.6)) or 2.6) * clusterYieldMul, 0.5, 8.0)
	bombletBurstDecay = clampRange(tonumber(GetFloatParam("bombletburstdecay", 0.18)) or 0.18, 0.06, 0.55)
	local initTaggedTarget = applyClusterBodyMetadata(corebody)


	bodydirection = Vec(0,0,1)
	bodydirection = TransformToParentVec(GetShapeWorldTransform(directionshape),bodydirection)
	normalbodydir = VecNormalize(bodydirection) 
	bodynewvel = VecScale(normalbodydir, speed)
	-- ensure panel/bomblet collections exist before target-acquire logic runs
	panels = FindShapes("panel")
	panelbodies = FindBodies("panelbody")
	panelcentreshapes = FindShapes("panelmiddle")
	bomblets = FindShapes("bomblet")
	panelCount = #panels
	bombletCount = #bomblets
	bombletbodies = {}
	server.bombletLastKnownPositions = {}
	for i=1, bombletCount do
		bombletbodies[i] = GetShapeBody(bomblets[i])
		server.bombletLastKnownPositions[i] = nil
		if bombletbodies[i] and bombletbodies[i] ~= 0 then
			server.bombletLastKnownPositions[i] = copyVec(GetBodyTransform(bombletbodies[i]).pos)
		elseif bomblets[i] and bomblets[i] ~= 0 and IsHandleValid(bomblets[i]) then
			server.bombletLastKnownPositions[i] = copyVec(GetShapeWorldTransform(bomblets[i]).pos)
		end
		if (not server.propMode) and bombletbodies[i] and bombletbodies[i] ~= 0 then
			-- keep bodies inactive until needed
			SetBodyActive(bombletbodies[i], false)
		end
	end
	if server.propMode then
		if propAnchorBody and propAnchorBody ~= 0 then
			clusterPropDebugPrint("deleting propanchor=" .. tostring(propAnchorBody))
			Delete(propAnchorBody)
		end
		for i = 1, panelCount do
			if panelbodies[i] and panelbodies[i] ~= 0 then
				SetBodyActive(panelbodies[i], true)
			end
		end
		for i = 1, bombletCount do
			if bombletbodies[i] and bombletbodies[i] ~= 0 then
				SetBodyActive(bombletbodies[i], true)
			end
		end
		cacheClusterPropAttachmentTransforms()
		server.propArmed = isClusterPropEnabled()
		clusterPropDebugPrint(
			"init core=" .. tostring(corebody) ..
			" coreshape=" .. tostring(coreshape) ..
			" panels=" .. tostring(panelCount or 0) ..
			" bomblets=" .. tostring(bombletCount or 0)
		)
	end
	clusterMarkCleanupProtection(true, false)
	
	-- try to parse an explicit target param from prefab (param1="target=(x y z)")
	local targetVec = initTaggedTarget
	local targetStr = GetStringParam("target", "")
	if (not targetVec) and targetStr and targetStr ~= "" then
		local nums = {}
		for n in targetStr:gmatch("[-%d%.]+") do nums[#nums+1] = tonumber(n) end
		if #nums == 3 then targetVec = Vec(nums[1], nums[2], nums[3]) end
	end
	if (not server.propMode) and targetVec then
		-- compute direction from centre-of-mass toward target and set initial velocity/impulse
		local CoMpos = GetShapeWorldTransform(CoMShape).pos
		local dir = VecNormalize(VecSub(targetVec, CoMpos))
		serverTarget = targetVec
		targetAcquired = true
		normalbodydir = dir
		bodynewvel = VecScale(normalbodydir, speed)
		local impulse = VecScale(normalbodydir, speed * 6)
		if debugmode then
			DebugPrint("[Cluster] target acquired at init target=" .. VecStr(serverTarget) .. " dir=" .. VecStr(dir) .. " impulse=" .. VecStr(impulse) .. " velocity=" .. VecStr(bodynewvel))
		end
		-- apply to core and panel/bomblet bodies so they begin moving toward the target immediately
		SetBodyActive(corebody, true)
		-- enforce spawn transform and apply impulse at core's spawn position
		SetBodyTransform(corebody, coreStartT)
		if debugmode then
			DebugPrint("[Cluster] forced corebody transform to spawn=" .. VecStr(coreStartT.pos))
		end
		ApplyBodyImpulse(corebody, coreStartT.pos, impulse)
		SetBodyVelocity(corebody, bodynewvel)
		for i=1,panelCount do
			SetBodyVelocity(panelbodies[i], bodynewvel)
		end
		for i=1,bombletCount do
			SetBodyVelocity(bombletbodies[i], bodynewvel)
		end
	end


	cone = FindShape("cone")
	tail = FindShape("tail") 
	
	SetShapeCollisionFilter(cone, 2, 255-2)
	SetShapeCollisionFilter(tail, 2, 255-2)
	
	for i=1, panelCount do 
		SetShapeCollisionFilter(panels[i], 2, 255-2)
	end
	for i=1, bombletCount do
		SetShapeCollisionFilter(bomblets[i], 2, 255-2)
	end

	triggered = false 
	if server.propMode then
		server.setClusterPropAttachmentCollisionEnabled(false)
		SetBodyActive(corebody, true)
		server.ensureClusterPropAwake(true)
		clusterPropDebugState("init-active", true)
	else
		SetBodyActive(corebody, false)
	end 
	
	bombletBaseFuseLengths = {}
	bombletfuselengths = {}
	explodedbomblets = {} 
	bombletDetonationOrder = {}
	firstBombletFuse = 0
	for i=1, bombletCount do
		if (not server.propMode) and bombletbodies[i] and bombletbodies[i] ~= 0 then
			SetBodyActive(bombletbodies[i], false) 
		end
		local baseFuse = math.random(2,4) + math.random()
		bombletBaseFuseLengths[i] = baseFuse
		local fuse = clampRange(baseFuse * clusterFuseMul, 0.45, 10.0)
		bombletfuselengths[i] = fuse
		bombletDetonationOrder[i] = i
		explodedbomblets[i] = false 
		if i == 1 or fuse < firstBombletFuse then
			firstBombletFuse = fuse
		end
		SetTag(bomblets[i], "unbreakable")
	end 
	table.sort(bombletDetonationOrder, function(a, b)
		local af = bombletfuselengths[a] or 0
		local bf = bombletfuselengths[b] or 0
		if af == bf then
			return a < b
		end
		return af < bf
	end)
	remainingBomblets = bombletCount
	nextPendingBombletOrderIndex = 1
	finalBombletEventSent = false
	lastBombletExplosionPos = nil
	server.clearReleasePlan()
	activetime = 0
	
	done = false 
    clusterFinished = false
	BombletTriggerTime = 999
	bombstriggered = false 

	raycastshape = FindShape("raycast") 

	triggerDone = false 
	panelReleaseActive = false
	panelReleaseIndex = 1
	panelReleaseStartTime = 0
	panelReleaseCompleteTime = 0
	bombletReleaseActive = false
	bombletReleaseIndex = 1
	bombletReleaseStartTime = 0
	----sounds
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
	-- Slightly longer envelope + runtime smoothing avoids abrupt loop pop-in.
	if server.propMode then
		volume = 0
	else
		volume = math.max(volume or 0, 0.12)
		SetValue("volume", 1, "easein", 1.8)
	end
	
	
	starttime = GetTime() 
	nextTriggerRaycastTime = starttime
	nextBombletDetonationTime = starttime
	
end 

function server.update()
	if server.propMode and not clusterFinished then
		syncClusterPropAttachments()
		if GetTime() <= (server.propDebugStartTime or 0) + 5.0 then
			clusterPropDebugState("update", false)
		end
	end
end


function server.tick()
    if clusterFinished then
        return
    end

	local currentTime = GetTime()  -- OPTIMIZATION: Cache GetTime() once per tick
	local timeStep = GetTimeStep()
	
	--DebugWatch("volume", volume) 
	
	if server.propMode then
		-- Prop mode stays silent until detonation.
	elseif currentTime < starttime + 15 then 
		local loopPos = nil
		if corebody and corebody ~= 0 and IsHandleValid(corebody) then
			loopPos = GetBodyTransform(corebody).pos
		elseif CoMShape and CoMShape ~= 0 and IsHandleValid(CoMShape) then
			loopPos = GetShapeWorldTransform(CoMShape).pos
		else
			loopPos = GetPlayerTransform().pos
		end
		broadcastClusterIgniteLoop(loopPos, volume or 0, true, false, currentTime)
	else
		broadcastClusterIgniteLoop(nil, 0, false, false, currentTime)
	end 



	if not bombstriggered or panelReleaseActive or bombletReleaseActive then
		CoM = GetShapeWorldTransform(CoMShape).pos
	end
	if server.propMode then
		local propDir, propSpeed = getClusterPropDirection()
		normalbodydir = propDir
		bodynewvel = propSpeed > 0 and VecScale(propDir, propSpeed) or Vec(0, 0, 0)
	else
		local taggedTarget = applyClusterBodyMetadata(corebody)
		if taggedTarget and not targetAcquired then
			applyTrackedClusterTarget(taggedTarget, CoM)
		end
		-- Once release is triggered, stop actively driving the carrier into the target surface.
		if not bombstriggered and not triggered then 
			SetBodyVelocity(corebody, bodynewvel)
			SetBodyAngularVelocity(corebody, Vec(0,0,0))
		end 

		-- sanity check initial motion toward target; flip if moving away
		if targetAcquired and not coreFixDirectionChecked and serverTarget then
			if corebody and corebody ~= 0 and IsHandleValid(corebody) then
				local cT = GetBodyTransform(corebody)
				local distNow = VecLength(VecSub(serverTarget, cT.pos))
				local distStart = VecLength(VecSub(serverTarget, coreStartT.pos))
				if distNow > distStart + 0.01 then
					if debugmode then
						DebugPrint("[Cluster] core moving away from target; flipping direction")
					end
					normalbodydir = VecScale(normalbodydir, -1)
					bodynewvel = VecScale(normalbodydir, speed)
					local flipImpulse = VecScale(normalbodydir, speed * 6)
					ApplyBodyImpulse(corebody, cT.pos, flipImpulse)
					SetBodyVelocity(corebody, bodynewvel)
				end
			end
			coreFixDirectionChecked = true
		end
		
		if not triggered then 
			for i=1, panelCount do 
				SetBodyVelocity(panelbodies[i], bodynewvel) 
			end 

		end
		
		if not bombstriggered and not triggered then
			for i=1, bombletCount do 
				SetBodyVelocity(bombletbodies[i], bodynewvel)
			end
		end
	end
	
if triggered and not triggerDone then 
	clusterPropDebugState("trigger", true)
	BombletTriggerTime = currentTime
	nextBombletDetonationTime = BombletTriggerTime + firstBombletFuse
	SetValue("volume", 0, "easeout", 0.28)
	activetime = currentTime
	-- Play once, then release panel impulses over multiple ticks.
	local triggerPos = nil
	if corebody and corebody ~= 0 and IsHandleValid(corebody) then
		triggerPos = GetBodyTransform(corebody).pos
	elseif CoM then
		triggerPos = CoM
	end
	if triggerPos then
		ClientCall(0, "client.playClusterExplosionSound", 1, triggerPos, 1.10)
		if server.propMode then
			server.capturePanelReleasePlan(CoM or triggerPos)
			applyClusterBodyDebrisScatter(triggerPos, false, 0.45)
		else
			applyClusterBodyDebrisScatter(triggerPos)
			server.capturePanelReleasePlan(CoM or triggerPos)
		end
	else
		if server.propMode then
			server.capturePanelReleasePlan(CoM)
			applyClusterBodyDebrisScatter(CoM, false, 0.45)
		else
			applyClusterBodyDebrisScatter(CoM)
			server.capturePanelReleasePlan(CoM)
		end
	end
	panelReleaseActive = true
	panelReleaseIndex = 1
	panelReleaseStartTime = currentTime + 0.03
	panelReleaseCompleteTime = 0
	triggerDone = true 
end 

if panelReleaseActive and currentTime >= panelReleaseStartTime then
	local panelBudget = GetAdaptiveReleaseBudget(panelReleasePerTick, timeStep)
	local processedPanels = 0
	local spreadScale = releaseSpreadScale
	local chaosScale = releaseChaosScale
	local normalDir = normalbodydir
	local panelBodyList = panelbodies
	local panelShapeList = panels
	local panelCenterShapeList = panelcentreshapes
	local clusterCenter = (server.releasePlan and server.releasePlan.panelCenter) or CoM
	local panelPositions = server.releasePlan and server.releasePlan.panelPositions or nil
	local panelVelocities = server.releasePlan and server.releasePlan.panelVelocities or nil
	local panelImpulses = server.releasePlan and server.releasePlan.panelImpulses or nil
	local panelSpin = server.releasePlan and server.releasePlan.panelSpin or nil
	while panelReleaseIndex <= panelCount and processedPanels < panelBudget do
		local i = panelReleaseIndex
		local panelpos = panelPositions and panelPositions[i] or nil
		if not panelpos then
			panelpos = GetShapeWorldTransform(panelCenterShapeList[i]).pos
		end
		local panelVel = panelVelocities and panelVelocities[i] or nil
		local panelImpulse = panelImpulses and panelImpulses[i] or nil
		local panelAngular = panelSpin and panelSpin[i] or nil
		if not panelImpulse then
			local clustervec = VecSub(panelpos, clusterCenter)
			local normalisedvec = Vec(0, 1, 0)
			if VecDot(clustervec, clustervec) >= ZERO_VEC_EPS_SQ then
				normalisedvec = VecNormalize(clustervec)
			end
			local multipliedvec = VecScale(normalisedvec, 2.8 * spreadScale)
			local randomspread = Vec(fxRand(-0.9, 0.9) * spreadScale, fxRand(-0.35, 1.05) * spreadScale, fxRand(-0.9, 0.9) * spreadScale)
			local finalvec = VecAdd(multipliedvec, randomspread)
			local forwardLeak = VecDot(finalvec, normalDir)
			if forwardLeak > 0 then
				finalvec = VecSub(finalvec, VecScale(normalDir, forwardLeak * 0.65))
			end
			if VecDot(finalvec, finalvec) < ZERO_VEC_EPS_SQ then
				finalvec = Vec(0, 1, 0)
			end
			panelImpulse = VecScale(VecNormalize(finalvec), fxRand(3600, 5200) * spreadScale * chaosScale)
		end
		SetBodyActive(panelBodyList[i], true) 
		if server.propMode and panelShapeList and panelShapeList[i] and panelShapeList[i] ~= 0 and IsHandleValid(panelShapeList[i]) then
			SetShapeCollisionFilter(panelShapeList[i], 2, 255-2)
		end
		if panelVel then
			SetBodyVelocity(panelBodyList[i], panelVel)
		end
		ApplyBodyImpulse(panelBodyList[i], panelpos, panelImpulse) 
		if panelAngular then
			SetBodyAngularVelocity(panelBodyList[i], panelAngular)
		end
		panelReleaseIndex = panelReleaseIndex + 1
		processedPanels = processedPanels + 1
	end
	if panelReleaseIndex > panelCount then
		panelReleaseActive = false
		panelReleaseCompleteTime = currentTime
		if server.releasePlan then
			server.releasePlan.panelCenter = nil
			server.releasePlan.panelPositions = nil
			server.releasePlan.panelVelocities = nil
			server.releasePlan.panelImpulses = nil
			server.releasePlan.panelSpin = nil
		end
	end
end 
	
	if triggered and currentTime > activetime + bombletArmDelay then
		bombstriggered = true 
	end 
	 
	if bombstriggered and not done and not bombletReleaseActive and not panelReleaseActive then
		local panelGapReady = (panelReleaseCompleteTime <= 0) or (currentTime >= panelReleaseCompleteTime + panelToBombletDelay)
		if panelGapReady then
			-- Play once, then release bomblet impulses over multiple ticks.
			local triggerPos = nil
			if corebody and corebody ~= 0 and IsHandleValid(corebody) then
				triggerPos = GetBodyTransform(corebody).pos
			elseif CoM then
				triggerPos = CoM
			end
			if triggerPos then
				ClientCall(0, "client.playClusterExplosionSound", 2, triggerPos, 0.98)
			end
			server.captureBombletReleasePlan(CoM or triggerPos)
			bombletReleaseActive = true
			bombletReleaseIndex = 1
			bombletReleaseStartTime = currentTime + 0.03
		end
	end

if bombletReleaseActive and currentTime >= bombletReleaseStartTime then
	local bombletBudget = GetAdaptiveReleaseBudget(bombletReleasePerTick, timeStep)
	local processedBomblets = 0
	local inertBombletProp = server.propMode and (not shouldDetonateClusterBomblets())
	local spreadScale = releaseSpreadScale
	local chaosScale = releaseChaosScale
	local normalDir = normalbodydir
	local bombletShapeList = bomblets
	local bombletBodyList = bombletbodies
	local bombletPlan = server.releasePlan
	local clusterCenter = (bombletPlan and bombletPlan.bombletCenter) or CoM
	local bombletPositions = bombletPlan and bombletPlan.bombletPositions or nil
	local bombletVelocities = bombletPlan and bombletPlan.bombletVelocities or nil
	local bombletImpulses = bombletPlan and bombletPlan.bombletImpulses or nil
	local bombletSpin = bombletPlan and bombletPlan.bombletSpin or nil
	while bombletReleaseIndex <= bombletCount and processedBomblets < bombletBudget do
		local i = bombletReleaseIndex
		local bombpos = bombletPositions and bombletPositions[i] or nil
		if not bombpos then
			if bombletShapeList[i] and bombletShapeList[i] ~= 0 and IsHandleValid(bombletShapeList[i]) then
				bombpos = GetShapeWorldTransform(bombletShapeList[i]).pos
			elseif bombletBodyList[i] and bombletBodyList[i] ~= 0 and IsHandleValid(bombletBodyList[i]) then
				bombpos = GetBodyTransform(bombletBodyList[i]).pos
			elseif server.bombletLastKnownPositions then
				bombpos = copyVec(server.bombletLastKnownPositions[i])
			end
		end
		if not bombpos then
			bombpos = copyVec(clusterCenter or CoM)
		end
		if bombpos and server.bombletLastKnownPositions then
			server.bombletLastKnownPositions[i] = copyVec(bombpos)
		end
		local scatterVel = bombletVelocities and bombletVelocities[i] or nil
		local scatterImpulse = bombletImpulses and bombletImpulses[i] or nil
		local scatterSpin = bombletSpin and bombletSpin[i] or nil
		if not scatterVel or not scatterImpulse then
			local clustervec = VecSub(bombpos, clusterCenter)
			local outward = Vec(0, 1, 0)
			if VecDot(clustervec, clustervec) >= ZERO_VEC_EPS_SQ then
				outward = VecNormalize(clustervec)
			end
			local randomspread = Vec(fxRand(-1.35, 1.35) * spreadScale, fxRand(-0.45, 1.20) * spreadScale, fxRand(-1.35, 1.35) * spreadScale)
			local finalvec = VecAdd(VecScale(outward, 2.8 * spreadScale), randomspread)
			local forwardLeak = VecDot(finalvec, normalDir)
			if forwardLeak > 0 then
				finalvec = VecSub(finalvec, VecScale(normalDir, forwardLeak * 0.500))
			end
			if VecDot(finalvec, finalvec) < ZERO_VEC_EPS_SQ then
				finalvec = Vec(0, 1, 0)
			end
			local scatterDir = VecNormalize(finalvec)
			local inheritedVel = GetBodyVelocity(bombletBodyList[i]) or Vec(0, 0, 0)
			local inheritedForward = VecDot(inheritedVel, normalDir)
			local inheritedForwardPart = VecScale(normalDir, math.max(0, inheritedForward) * 0.20)
			local inheritedLateralPart = VecScale(VecSub(inheritedVel, VecScale(normalDir, inheritedForward)), 0.55)
			scatterVel = VecAdd(
				VecAdd(inheritedForwardPart, inheritedLateralPart),
				VecScale(scatterDir, fxRand(11.0, 16.0) * spreadScale * chaosScale)
			)
			scatterImpulse = VecScale(scatterDir, fxRand(2200, 3400) * spreadScale * chaosScale)
			scatterSpin = Vec(fxRand(-16, 16) * chaosScale, fxRand(-16, 16) * chaosScale, fxRand(-16, 16) * chaosScale)
		end
		SetBodyActive(bombletBodyList[i], true) 
		if server.propMode and bombletShapeList[i] and bombletShapeList[i] ~= 0 and IsHandleValid(bombletShapeList[i]) then
			SetShapeCollisionFilter(bombletShapeList[i], 2, 255-2)
		end
		SetBodyVelocity(bombletBodyList[i], scatterVel)
		ApplyBodyImpulse(bombletBodyList[i], bombpos, scatterImpulse)
		SetBodyAngularVelocity(bombletBodyList[i], scatterSpin or Vec(fxRand(-16, 16) * chaosScale, fxRand(-16, 16) * chaosScale, fxRand(-16, 16) * chaosScale))
		if inertBombletProp and bombletShapeList[i] and bombletShapeList[i] ~= 0 and IsHandleValid(bombletShapeList[i]) then
			RemoveTag(bombletShapeList[i], "unbreakable")
			explodedbomblets[i] = true
		end
		processedBomblets = processedBomblets + 1
		bombletReleaseIndex = bombletReleaseIndex + 1
	end
	if bombletReleaseIndex > bombletCount then
		bombletReleaseActive = false
		if server.releasePlan then
			server.releasePlan.bombletCenter = nil
			server.releasePlan.bombletPositions = nil
			server.releasePlan.bombletVelocities = nil
			server.releasePlan.bombletImpulses = nil
			server.releasePlan.bombletSpin = nil
		end
		if inertBombletProp then
			remainingBomblets = 0
			nextPendingBombletOrderIndex = bombletCount + 1
		end
		done = true
	end
end
	
	
	if bombstriggered and shouldDetonateClusterBomblets() and currentTime >= nextBombletDetonationTime then 
	-- Limit per-tick detonation count adaptively to reduce destruction spikes when frametime climbs.
	local explodedThisTick = 0
	local detonationBudget = GetAdaptiveBombletDetonationBudget(timeStep)
	local bombletElapsed = currentTime - BombletTriggerTime
	local explodedBombletList = explodedbomblets
	local bombletFuseList = bombletfuselengths
	local bombletShapeList = bomblets
	local bombletBodyList = bombletbodies
	local detonationOrder = bombletDetonationOrder
	local orderIndex = nextPendingBombletOrderIndex
	local nextFutureFuse = nil
	if remainingBomblets <= finalTailThreshold then
		detonationBudget = 1
	end
	if server.bombletLastKnownPositions then
		for j = 1, bombletCount do
			if not explodedBombletList[j] then
				local trackedShape = bombletShapeList[j]
				local trackedBody = bombletBodyList[j]
				if trackedShape and trackedShape ~= 0 and IsHandleValid(trackedShape) then
					server.bombletLastKnownPositions[j] = copyVec(GetShapeWorldTransform(trackedShape).pos)
				elseif trackedBody and trackedBody ~= 0 and IsHandleValid(trackedBody) then
					server.bombletLastKnownPositions[j] = copyVec(GetBodyTransform(trackedBody).pos)
				end
			end
		end
	end
	while orderIndex <= bombletCount and explodedThisTick < detonationBudget do
		local i = detonationOrder[orderIndex]
		if not i then
			break
		end
		if explodedBombletList[i] then
			orderIndex = orderIndex + 1
		else
			local fuse = bombletFuseList[i]
			if bombletElapsed > fuse then
				local bombletShape = bombletShapeList[i]
				local bombpos = nil
				if bombletShape and bombletShape ~= 0 and IsHandleValid(bombletShape) then
					bombpos = GetShapeWorldTransform(bombletShape).pos
					if server.bombletLastKnownPositions then
						server.bombletLastKnownPositions[i] = copyVec(bombpos)
					end
					RemoveTag(bombletShape, "unbreakable")
				elseif bombletBodyList[i] and bombletBodyList[i] ~= 0 and IsHandleValid(bombletBodyList[i]) then
					bombpos = GetBodyTransform(bombletBodyList[i]).pos
					if server.bombletLastKnownPositions then
						server.bombletLastKnownPositions[i] = copyVec(bombpos)
					end
				elseif server.bombletLastKnownPositions then
					bombpos = copyVec(server.bombletLastKnownPositions[i])
				end

				if bombpos then
					local strengthScale = math.max(0.55, 1.0 - (explodedThisTick * bombletBurstDecay))
					Explosion(bombpos, bombletExplosionStrength * strengthScale)
					applyPlayerBlastDamage(bombpos, PLAYER_DAMAGE_BOMBLET, strengthScale, {bombletBodyList[i]})
					ClientCall(0, "client.playBombletBlastFx", bombpos, strengthScale)
					lastBombletExplosionPos = Vec(bombpos[1], bombpos[2], bombpos[3])
					explodedThisTick = explodedThisTick + 1
				end
				explodedBombletList[i] = true
				remainingBomblets = math.max(0, remainingBomblets - 1)
				orderIndex = orderIndex + 1
			else
				nextFutureFuse = fuse
				break
			end
		end
	end
	while orderIndex <= bombletCount do
		local pendingIndex = detonationOrder[orderIndex]
		if pendingIndex and not explodedBombletList[pendingIndex] then
			if not nextFutureFuse then
				nextFutureFuse = bombletFuseList[pendingIndex]
			end
			break
		end
		orderIndex = orderIndex + 1
	end
	nextPendingBombletOrderIndex = orderIndex
	if explodedThisTick > 0 then
		nextBombletDetonationTime = currentTime + bombletDetonationInterval
		if nextFutureFuse then
			local nextFuseTime = BombletTriggerTime + nextFutureFuse
			if nextFuseTime > nextBombletDetonationTime then
				nextBombletDetonationTime = nextFuseTime
			end
		end
	elseif nextFutureFuse then
		nextBombletDetonationTime = BombletTriggerTime + nextFutureFuse
	end
end

	
	
	
	
	
    -- Stop ticking once every bomblet has detonated.
    if bombstriggered and not bombletReleaseActive and remainingBomblets <= 0 then
		if not finalBombletEventSent then
			local eventPos = lastBombletExplosionPos
			if not eventPos then
				if corebody and corebody ~= 0 and IsHandleValid(corebody) then
					eventPos = GetBodyTransform(corebody).pos
				else
					eventPos = CoM
				end
			end
			publishStrikeCompleteEvent(eventPos, launchOwner, 3, strikeQueueId)
			finalBombletEventSent = true
		end
		clusterMarkCleanupProtection(false, true)
        clusterFinished = true
        return
    end

	--raycast code
	if not triggered and currentTime >= nextTriggerRaycastTime then
		nextTriggerRaycastTime = currentTime + triggerRaycastInterval
		if server.propMode then
			if currentTime >= starttime + server.propArmTime then
				local triggerPos = CoM
				if (not coreshape) or coreshape == 0 or (coreshape and coreshape ~= 0 and (not IsHandleValid(coreshape) or IsShapeBroken(coreshape))) then
					triggered = true
				elseif triggerPos and IsPointInWater(triggerPos) then
					triggered = true
				else
					local propDir, propSpeed = getClusterPropDirection()
					normalbodydir = propDir
					bodynewvel = propSpeed > 0 and VecScale(propDir, propSpeed) or Vec(0, 0, 0)
					if propSpeed >= server.propImpactSpeed then
						local rayOrigin = triggerPos
						if raycastshape and raycastshape ~= 0 and IsHandleValid(raycastshape) then
							rayOrigin = GetShapeWorldTransform(raycastshape).pos
						elseif corebody and corebody ~= 0 and IsHandleValid(corebody) then
							rayOrigin = GetBodyTransform(corebody).pos
						end
						if rayOrigin then
							local rayDist = clampRange(max(server.propTriggerRaycastDist, propSpeed * max(GetTimeStep(), 0.0166667) * 2.0), server.propTriggerRaycastDist, 2.8)
							QueryRequire("physical")
							if raycastshape and raycastshape ~= 0 then QueryRejectShape(raycastshape) end
							if coreshape and coreshape ~= 0 then QueryRejectShape(coreshape) end
							if cone and cone ~= 0 then QueryRejectShape(cone) end
							if tail and tail ~= 0 then QueryRejectShape(tail) end
							QueryRejectBodies(panelbodies)
							QueryRejectBodies(bombletbodies)
							local rayHit = QueryRaycast(rayOrigin, propDir, rayDist, server.propTriggerRaycastRadius, false)
							if rayHit then
								triggered = true
							end
						end
					end
				end
			end
		else
			local camT = GetShapeWorldTransform(raycastshape)
			local playerdirection = TransformToParentVec(camT, Vec(0,0,-1))
			local normalised = VecNormalize(playerdirection) 
			QueryRequire("physical")
			QueryRejectShape(raycastshape)
			QueryRejectShape(coreshape)
			QueryRejectShape(cone)
			QueryRejectShape(tail)
			QueryRejectBodies(panelbodies)
			QueryRejectBodies(bombletbodies)
			local rayHit = QueryRaycast(camT.pos, normalised, triggerRaycastMaxDist, triggerRaycastRadius, false)
			if rayHit then
				triggered = true
			end
		end
	end
	



end 
