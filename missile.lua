Missile = {}

local function clamp(v, mn, mx)
    if v < mn then return mn end
    if v > mx then return mx end
    return v
end

local function smoothTowards(value, target, speed, dt)
    local t = clamp(speed * dt, 0, 1)
    return value + (target - value) * t
end

local function pressedAny(keys)
    for i = 1, #keys do
        if InputPressed(keys[i]) then
            return true
        end
    end
    return false
end

local function setMissileState(missile, newState)
    if missile.state == newState then
        return true
    end

    local allowed = {
        IDLE = { PRELAUNCH = true, INBOUND = true },
        PRELAUNCH = { INBOUND = true, IDLE = true },
        INBOUND = { CAMERA_CONTROL = true, LOST = true },
        CAMERA_CONTROL = { ACQUIRING = true, TRACKING = true, TERMINAL = true, IMPACT = true, LOST = true },
        ACQUIRING = { TRACKING = true, CAMERA_CONTROL = true, LOST = true, TERMINAL = true },
        TRACKING = { TERMINAL = true, CAMERA_CONTROL = true, IMPACT = true, LOST = true },
        TERMINAL = { IMPACT = true, LOST = true },
        IMPACT = { DETONATED = true },
        DETONATED = { IDLE = true },
        LOST = { IDLE = true },
    }

    local from = missile.state
    local can = allowed[from] and allowed[from][newState]
    if not can then
        DebugPrint("[MISSILE] Invalid transition: " .. tostring(from) .. " -> " .. tostring(newState))
        missile.state = Config.states.LOST
        return false
    end

    missile.state = newState
    return true
end

local function makeForward(fromPos, toPos)
    local d = VecNormalize(VecSub(toPos, fromPos))
    if VecLength(d) < 0.0001 then
        return Vec(0, 0, -1)
    end
    return d
end

local function qualityFalloff(distance)
    local q = 1.0 - (distance / Config.missile.linkMaxRange)
    return clamp(q, 0.0, 1.0)
end

function MissileCreate(request)
    local target = VecCopy(request.targetPos)
    local profile = Config.attackProfiles[request.profileIndex] or Config.attackProfiles[1]
    local forward = request.launchForward or Vec(0, 0, -1)
    local launchPos = request.launchPos or GetPlayerTransform().pos
    local spawnBehind = VecScale(forward, -Config.missile.startDistance)
    local spawnPos = VecAdd(launchPos, VecAdd(spawnBehind, Vec(0, Config.missile.startHeight + 20 * profile.loftBias, 0)))
    local dir = makeForward(spawnPos, target)

    local missile = {
        state = Config.states.INBOUND,
        spawnTimer = Config.missile.spawnDelay,
        inboundTimer = Config.missile.inboundStageDuration,

        pos = spawnPos,
        vel = Vec(0, 0, 0),
        dir = dir,
        speed = 0,

        pitchCmd = 0,
        yawCmd = 0,
        pitchFiltered = 0,
        yawFiltered = 0,

        cameraYaw = 0,
        cameraPitch = 0,

        warheadIndex = request.warheadIndex,
        opticIndex = request.opticIndex,
        profileIndex = request.profileIndex,
        fuseMode = request.fuseMode,

        fuseState = "SAFE",
        fuseTimer = 0,

        maneuverResource = Config.missile.maneuverResourceMax,
        linkQuality = 1.0,

        targetPos = VecCopy(target),
        profilePhase = "INGRESS",

        detonateRequested = false,
        impactQueued = false,
        penetrationDelay = 0,
        controlLag = 0,
        terminalArmed = false,
        lostSignalTimer = 0,

        telemetryHold = {
            speed = 0,
            range = 0,
            tti = 0,
            flightPathAngle = 0,
            timer = 0,
        }
    }

    GuidanceInit(missile)
    DebugPrint("[MISSILE] Launch initiated")
    DebugPrint("[MISSILE] Spawn from behind player")
    return missile
end

function MissileSetState(missile, newState)
    if setMissileState(missile, newState) and newState == Config.states.CAMERA_CONTROL then
        DebugPrint("[MISSILE] Entered missile camera")
    end
end

function MissileHandleInput(missile, dt)
    local yawIn = 0
    local pitchIn = 0
    if InputDown("left") then yawIn = yawIn - 1 end
    if InputDown("right") then yawIn = yawIn + 1 end
    if InputDown("up") then pitchIn = pitchIn - 1 end
    if InputDown("down") then pitchIn = pitchIn + 1 end

    if missile.controlLag > 0 then
        missile.controlLag = missile.controlLag - dt
    else
        missile.yawFiltered = smoothTowards(missile.yawFiltered, yawIn, Config.missile.controlResponse, dt)
        missile.pitchFiltered = smoothTowards(missile.pitchFiltered, pitchIn, Config.missile.controlResponse, dt)
    end

    if pressedAny({ "lmb", "interact", "usetool" }) then
        local camTr = MissileCameraTransform(missile)
        if missile.lock.state == Config.lockStates.TRACK then
            missile.lock.state = Config.lockStates.NO_TARGET
        else
            if not GuidanceTryAcquire(missile, camTr) then
                GuidanceTryReacquire(missile, camTr)
            end
        end
    end

    if pressedAny({ "rmb", "grab" }) then
        missile.detonateRequested = true
    end
end

local function profileAimPoint(missile)
    local profile = Config.attackProfiles[missile.profileIndex] or Config.attackProfiles[1]
    local rangeNow = VecLength(VecSub(missile.targetPos, missile.pos))
    local aim = VecCopy(missile.targetPos)
    local prevPhase = missile.profilePhase

    if profile.id == "LOFT" or profile.id == "TOP_ATTACK" then
        if rangeNow > profile.phaseSwitchRange then
            missile.profilePhase = "CLIMB"
            aim[2] = aim[2] + profile.climbHeight
        else
            missile.profilePhase = "DIVE"
            aim[2] = aim[2] + profile.terminalDive * 8.0
        end
    elseif profile.id == "LOW_LEVEL" then
        missile.profilePhase = "MASKING"
        aim[2] = aim[2] + profile.climbHeight
    else
        missile.profilePhase = "DIRECT"
    end

    if prevPhase ~= missile.profilePhase then
        DebugPrint("[MISSILE] Attack profile phase: " .. missile.profilePhase)
    end

    return aim, profile
end

local function desiredDirection(missile)
    local profileAim, profile = profileAimPoint(missile)
    local aimPoint = GuidanceAimPoint(missile)
    if aimPoint == nil then
        aimPoint = profileAim
    end

    local d = VecNormalize(VecSub(aimPoint, missile.pos))
    local manual = TransformToParentVec(Transform(missile.pos, QuatLookAt(missile.pos, VecAdd(missile.pos, missile.dir))), Vec(missile.yawFiltered * 0.25, missile.pitchFiltered * 0.25, -1))
    manual = VecNormalize(manual)

    local authority = profile.manualAuthority or 1.0
    local autoWeight = clamp(Config.missile.stabilizer + (missile.lock.state == Config.lockStates.TRACK and 0.18 or 0.0), 0.15, 0.9)
    autoWeight = clamp(autoWeight * (2.0 - authority), 0.2, 0.97)
    return VecNormalize(VecLerp(manual, d, autoWeight))
end

local function updateLinkQuality(missile)
    local distance = VecLength(VecSub(missile.pos, GetPlayerTransform().pos))
    local q = qualityFalloff(distance)

    if missile.pos[2] < Config.missile.lowAltitudePenaltyHeight then
        q = q - 0.18
    end

    local profile = Config.attackProfiles[missile.profileIndex] or Config.attackProfiles[1]
    q = q + profile.linkPenalty

    local aggressiveTurn = math.abs(missile.yawFiltered) + math.abs(missile.pitchFiltered)
    if aggressiveTurn > 1.3 then
        q = q - Config.missile.hardTurnLockPenalty * 0.2
    end

    missile.linkQuality = clamp(q, 0, 1)
    missile.controlLag = Config.missile.controlLagMin + (1.0 - missile.linkQuality) * (Config.missile.controlLagMax - Config.missile.controlLagMin)
end

local function updateFuse(missile, dt)
    if missile.fuseState == "SAFE" then
        missile.fuseState = "ARMING"
        missile.fuseTimer = Config.fuse.armingTime
    elseif missile.fuseState == "ARMING" then
        missile.fuseTimer = missile.fuseTimer - dt
        if missile.fuseTimer <= 0 then
            missile.fuseState = "ARMED"
            DebugPrint("[MISSILE] Warhead armed")
        end
    end
end

local function shouldImpactDetonate(missile)
    if missile.fuseState ~= "ARMED" then
        return false
    end
    local hit, dist = QueryRaycast(missile.pos, missile.dir, math.max(2.0, missile.speed * 0.06))
    return hit
end

local function shouldFuseModeDetonate(missile)
    if missile.fuseState ~= "ARMED" then
        return false
    end

    local range = VecLength(VecSub(missile.targetPos, missile.pos))
    if missile.fuseMode == "airburst" then
        return range < 10.0
    end
    if missile.fuseMode == "top-attack" then
        return range < 16.0 and missile.pos[2] > missile.targetPos[2] + 4.0
    end
    return false
end

local function degradeTelemetry(missile, dt)
    local hold = missile.telemetryHold
    hold.timer = hold.timer - dt
    local updateInterval = 0.06 + (1.0 - missile.linkQuality) * 0.55

    if hold.timer <= 0 then
        hold.timer = updateInterval
        local drop = (1.0 - missile.linkQuality) * Config.missile.telemetryDropChance
        if math.random() > drop then
            hold.speed = missile.speed
            hold.range = VecLength(VecSub(missile.targetPos, missile.pos))
            hold.tti = hold.range / math.max(hold.speed, 0.1)
            hold.flightPathAngle = math.deg(math.asin(clamp(-missile.dir[2], -1, 1)))
        end
    end
end

function MissileUpdate(missile, dt)
    if missile.state == Config.states.INBOUND then
        missile.spawnTimer = missile.spawnTimer - dt
        if missile.spawnTimer <= 0 then
            missile.inboundTimer = missile.inboundTimer - dt
            if missile.inboundTimer <= 0 then
                MissileSetState(missile, Config.states.CAMERA_CONTROL)
            end
        end
        return
    end

    if missile.state ~= Config.states.CAMERA_CONTROL and
       missile.state ~= Config.states.ACQUIRING and
       missile.state ~= Config.states.TRACKING and
       missile.state ~= Config.states.TERMINAL then
        return
    end

    updateFuse(missile, dt)
    updateLinkQuality(missile)
    GuidanceUpdate(missile, dt)
    if missile.lock.state == Config.lockStates.ACQUIRING then
        setMissileState(missile, Config.states.ACQUIRING)
    elseif missile.lock.state == Config.lockStates.TRACK or missile.lock.state == Config.lockStates.REACQUIRE then
        if missile.state ~= Config.states.TERMINAL then
            setMissileState(missile, Config.states.TRACKING)
        end
    elseif missile.lock.state == Config.lockStates.LOST and missile.state ~= Config.states.TERMINAL then
        setMissileState(missile, Config.states.CAMERA_CONTROL)
    end

    if missile.linkQuality < 0.12 then
        missile.lostSignalTimer = missile.lostSignalTimer + dt
        if missile.lostSignalTimer > 3.5 then
            setMissileState(missile, Config.states.LOST)
            return
        end
    else
        missile.lostSignalTimer = math.max(0, missile.lostSignalTimer - dt * 2.0)
    end

    local turnScale = clamp((Config.missile.maxSpeed - missile.speed) / Config.missile.maxSpeed + 0.3, 0.2, 1.0)
    local maxTurnRate = math.rad(Config.missile.angularRateDeg) * turnScale
    local desired = desiredDirection(missile)
    missile.dir = VecNormalize(VecLerp(missile.dir, desired, clamp(maxTurnRate * dt, 0.04, 0.26)))

    missile.speed = clamp(missile.speed + Config.missile.cruiseAccel * dt, 0, Config.missile.maxSpeed)
    missile.vel = VecScale(missile.dir, missile.speed)
    missile.pos = VecAdd(missile.pos, VecScale(missile.vel, dt))

    local rangeNow = VecLength(VecSub(missile.targetPos, missile.pos))
    if rangeNow < Config.missile.terminalRange and missile.state ~= Config.states.TERMINAL then
        setMissileState(missile, Config.states.TERMINAL)
    end

    local maneuvering = (math.abs(missile.yawFiltered) + math.abs(missile.pitchFiltered)) > 0.1
    if maneuvering then
        missile.maneuverResource = clamp(missile.maneuverResource - Config.missile.maneuverDrain * dt, 0, Config.missile.maneuverResourceMax)
    else
        missile.maneuverResource = clamp(missile.maneuverResource + Config.missile.maneuverRecover * dt, 0, Config.missile.maneuverResourceMax)
    end

    degradeTelemetry(missile, dt)

    if shouldImpactDetonate(missile) then
        missile.impactQueued = true
    end
    if shouldFuseModeDetonate(missile) then
        missile.impactQueued = true
    end

    if missile.detonateRequested and missile.fuseState == "ARMED" and rangeNow > Config.missile.minDetonationRange then
        missile.impactQueued = true
    end

    if missile.impactQueued then
        setMissileState(missile, Config.states.IMPACT)
        local wh = WarheadsGet(missile.warheadIndex)
        missile.penetrationDelay = (missile.fuseMode == "delay") and (wh.penetrationDelay or 0.18) or 0
    end
end

function MissileCameraTransform(missile)
    local optic = OpticsGet(missile.opticIndex)
    local jitter = (Config.missile.cameraJitterBase * optic.jitterMul) * (0.5 + missile.speed / Config.missile.maxSpeed)
    jitter = jitter + (1.0 - missile.linkQuality) * Config.missile.hudNoiseMax * 0.01
    local n1 = (math.random() - 0.5) * jitter
    local n2 = (math.random() - 0.5) * jitter

    local back = VecScale(missile.dir, -2.2)
    local camPos = VecAdd(missile.pos, back)
    local target = VecAdd(missile.pos, VecAdd(missile.dir, Vec(n1, n2, 0)))

    return Transform(camPos, QuatLookAt(camPos, target))
end

function MissileShouldControlCamera(missile)
    return missile ~= nil and (
        missile.state == Config.states.CAMERA_CONTROL or
        missile.state == Config.states.ACQUIRING or
        missile.state == Config.states.TRACKING or
        missile.state == Config.states.TERMINAL
    )
end
    if pressedAny({ "x" }) then
        missile.opticIndex = missile.opticIndex + 1
        if missile.opticIndex > #Optics.list then
            missile.opticIndex = 1
        end
        DebugPrint("[MISSILE] Optic mode changed")
    end
