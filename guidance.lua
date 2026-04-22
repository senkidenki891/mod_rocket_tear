Guidance = {}

local function vSafeNorm(v)
    local l = VecLength(v)
    if l < 0.0001 then
        return Vec(0, 0, -1)
    end
    return VecScale(v, 1.0 / l)
end

function GuidanceInit(missile)
    missile.lock = {
        state = Config.lockStates.NO_TARGET,
        shape = 0,
        body = 0,
        pos = VecCopy(missile.pos),
        prevPos = VecCopy(missile.pos),
        vel = Vec(0, 0, 0),
        timer = 0,
        losBlocked = false,
        reacquireTimer = 0,
        stress = 0,
        breakReason = "",
    }
end

function GuidanceTryAcquire(missile, camTr)
    local hit, dist, normal, shape = QueryRaycast(camTr.pos, TransformToParentVec(camTr, Vec(0, 0, -1)), Config.missile.lockRange)
    missile.lock.state = Config.lockStates.ACQUIRING
    missile.lock.timer = 0.25

    if hit and shape ~= 0 then
        missile.lock.shape = shape
        missile.lock.body = GetShapeBody(shape)
        missile.lock.pos = VecAdd(camTr.pos, VecScale(TransformToParentVec(camTr, Vec(0, 0, -1)), dist))
        missile.lock.prevPos = VecCopy(missile.lock.pos)
        missile.lock.vel = Vec(0, 0, 0)
        missile.lock.state = Config.lockStates.TRACK
        DebugPrint("[MISSILE] Target lock acquired")
        return true
    end

    missile.lock.state = Config.lockStates.NO_TARGET
    return false
end

function GuidanceUpdate(missile, dt)
    if missile.lock == nil then
        return
    end

    if missile.lock.timer > 0 then
        missile.lock.timer = missile.lock.timer - dt
    end
    if missile.lock.reacquireTimer > 0 then
        missile.lock.reacquireTimer = missile.lock.reacquireTimer - dt
    end

    if missile.lock.state ~= Config.lockStates.TRACK and missile.lock.state ~= Config.lockStates.REACQUIRE then
        return
    end

    if missile.lock.body == 0 or not HasBody(missile.lock.body) then
        if missile.lock.state ~= Config.lockStates.LOST then
            missile.lock.state = Config.lockStates.LOST
            DebugPrint("[MISSILE] Target lock lost: entity invalid")
        end
        return
    end

    local btr = GetBodyTransform(missile.lock.body)
    local pos = VecCopy(btr.pos)
    missile.lock.vel = VecScale(VecSub(pos, missile.lock.prevPos), 1.0 / math.max(dt, 0.001))
    missile.lock.prevPos = VecCopy(pos)
    missile.lock.pos = pos

    local toTarget = VecSub(missile.lock.pos, missile.pos)
    local dir = vSafeNorm(toTarget)
    local dotCone = VecDot(missile.dir, dir)
    local turnIntensity = math.abs(missile.yawFiltered) + math.abs(missile.pitchFiltered)
    local profile = Config.attackProfiles[missile.profileIndex] or Config.attackProfiles[1]
    local stressMul = profile.lockStressMul or 1.0
    local reacquireMul = profile.reacquireMul or 1.0
    missile.lock.stress = math.max(0, missile.lock.stress - Config.missile.lockStressRelief * dt)
    missile.lock.stress = missile.lock.stress + math.max(0, turnIntensity - 0.8) * Config.missile.lockStressBuild * stressMul * dt

    if missile.linkQuality < 0.35 then
        missile.lock.stress = missile.lock.stress + (0.35 - missile.linkQuality) * 0.7 * stressMul * dt
    end

    if missile.lock.stress > Config.missile.lockStressBreak then
        missile.lock.state = Config.lockStates.LOST
        missile.lock.breakReason = "TRACK OVERSTRESS"
        missile.lock.reacquireTimer = Config.missile.reacquireCooldown * reacquireMul
        DebugPrint("[MISSILE] Target lock lost: overstress")
        return
    end

    if dotCone < Config.missile.seekerConeDot then
        if missile.lock.state ~= Config.lockStates.LOST then
            missile.lock.state = Config.lockStates.LOST
            missile.lock.breakReason = "SEEKER LIMIT"
            missile.lock.reacquireTimer = Config.missile.reacquireCooldown * reacquireMul
            DebugPrint("[MISSILE] Target lock lost: seeker limit")
        end
        return
    end

    local losHit, losDist, losNorm, losShape = QueryRaycast(missile.pos, dir, VecLength(toTarget) - 1.0)
    missile.lock.losBlocked = losHit and (losShape ~= missile.lock.shape)
    if missile.lock.losBlocked then
        if missile.lock.state ~= Config.lockStates.LOST then
            missile.lock.state = Config.lockStates.LOST
            missile.lock.breakReason = "NO LINE OF SIGHT"
            missile.lock.reacquireTimer = Config.missile.reacquireCooldown * reacquireMul
            DebugPrint("[MISSILE] Target lock lost: no line of sight")
        end
        return
    end

    if missile.lock.state == Config.lockStates.REACQUIRE then
        missile.lock.state = Config.lockStates.TRACK
        DebugPrint("[MISSILE] Target reacquired")
    end
end

function GuidanceTryReacquire(missile, camTr)
    if missile.lock == nil then
        return false
    end

    if missile.lock.reacquireTimer > 0 then
        return false
    end

    if missile.lock.body ~= 0 and HasBody(missile.lock.body) then
        missile.lock.state = Config.lockStates.REACQUIRE
        return true
    end

    return GuidanceTryAcquire(missile, camTr)
end

function GuidanceAimPoint(missile)
    if missile.lock == nil then
        return nil
    end
    if missile.lock.state == Config.lockStates.TRACK or missile.lock.state == Config.lockStates.REACQUIRE then
        local leadTime = math.min(1.2, VecLength(VecSub(missile.lock.pos, missile.pos)) / math.max(missile.speed, 10))
        return VecAdd(missile.lock.pos, VecScale(missile.lock.vel, leadTime))
    end
    return nil
end
