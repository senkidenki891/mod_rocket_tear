#include "config.lua"
#include "warheads.lua"
#include "optics.lua"
#include "guidance.lua"
#include "missile.lua"
#include "effects.lua"
#include "audio.lua"
#include "hud.lua"

App = {
    state = Config.states.IDLE,
    menuOpen = false,
    missile = nil,
    pendingLaunch = nil,
    lostTimer = 0,
    uiAction = nil,

    select = {
        warheadIndex = Config.prelaunchDefaults.warheadIndex,
        opticIndex = Config.prelaunchDefaults.opticIndex,
        profileIndex = Config.prelaunchDefaults.profileIndex,
        launchModeIndex = Config.prelaunchDefaults.launchModeIndex,
        fuseMode = Config.prelaunchDefaults.fuseMode,
    }
}

local function dbg(msg)
    if Config.debug then
        DebugPrint(msg)
    end
end

local function cycle(value, delta, maxVal)
    value = value + delta
    if value < 1 then
        value = maxVal
    elseif value > maxVal then
        value = 1
    end
    return value
end

local function getAimPointFromCamera(maxDist)
    local cam = GetCameraTransform()
    local dir = TransformToParentVec(cam, Vec(0, 0, -1))
    local hit, dist = QueryRaycast(cam.pos, dir, maxDist)
    if hit then
        return VecAdd(cam.pos, VecScale(dir, dist))
    end
    return VecAdd(cam.pos, VecScale(dir, maxDist * 0.8))
end

local function buildLaunchRequest()
    local launchMode = Config.launchModes[App.select.launchModeIndex]
    local playerCam = GetCameraTransform()
    local camForward = TransformToParentVec(playerCam, Vec(0, 0, -1))

    local targetPos
    if launchMode.id == "DESIGNATE" then
        targetPos = getAimPointFromCamera(450)
    elseif launchMode.id == "PRESET" then
        local p = GetPlayerTransform().pos
        targetPos = VecAdd(p, Vec(0, 0, -120))
    else
        local p = GetPlayerTransform().pos
        targetPos = VecAdd(p, Vec(0, 12, -80))
    end

    return {
        targetPos = targetPos,
        launchPos = VecCopy(playerCam.pos),
        launchForward = VecNormalize(camForward),
        warheadIndex = App.select.warheadIndex,
        opticIndex = App.select.opticIndex,
        profileIndex = App.select.profileIndex,
        fuseMode = App.select.fuseMode,
    }
end

local function nextFuseMode(current, warhead)
    local order = { "impact", "delay", "airburst", "top-attack" }
    local idx = 1
    for i = 1, #order do
        if order[i] == current then
            idx = i
            break
        end
    end

    for step = 1, #order do
        idx = idx + 1
        if idx > #order then idx = 1 end
        if WarheadsFuseSupported(warhead, order[idx]) then
            return order[idx]
        end
    end

    return warhead.fuseModes[1]
end

local function updatePrelaunchInput()
    local action = App.uiAction
    App.uiAction = nil

    if action == "warhead_prev" then
        App.select.warheadIndex = cycle(App.select.warheadIndex, -1, #Warheads.list)
    elseif action == "warhead_next" then
        App.select.warheadIndex = cycle(App.select.warheadIndex, 1, #Warheads.list)
    elseif action == "optic_prev" then
        App.select.opticIndex = cycle(App.select.opticIndex, -1, #Optics.list)
        dbg("[MISSILE] Optic mode changed")
    elseif action == "optic_next" then
        App.select.opticIndex = cycle(App.select.opticIndex, 1, #Optics.list)
        dbg("[MISSILE] Optic mode changed")
    elseif action == "profile_prev" then
        App.select.profileIndex = cycle(App.select.profileIndex, -1, #Config.attackProfiles)
        dbg("[MISSILE] Attack profile changed")
    elseif action == "profile_next" then
        App.select.profileIndex = cycle(App.select.profileIndex, 1, #Config.attackProfiles)
        dbg("[MISSILE] Attack profile changed")
    elseif action == "fuse_next" then
        local wh = WarheadsGet(App.select.warheadIndex)
        App.select.fuseMode = nextFuseMode(App.select.fuseMode, wh)
    elseif action == "launch" then
        App.pendingLaunch = buildLaunchRequest()
        App.state = Config.states.INBOUND
        App.menuOpen = false
        dbg("[MISSILE] Launch accepted from prelaunch")
        return
    end

    if InputPressed("q") then
        App.select.warheadIndex = cycle(App.select.warheadIndex, -1, #Warheads.list)
    elseif InputPressed("e") then
        App.select.warheadIndex = cycle(App.select.warheadIndex, 1, #Warheads.list)
    end

    if InputPressed("a") then
        App.select.opticIndex = cycle(App.select.opticIndex, -1, #Optics.list)
        dbg("[MISSILE] Optic mode changed")
    elseif InputPressed("d") then
        App.select.opticIndex = cycle(App.select.opticIndex, 1, #Optics.list)
        dbg("[MISSILE] Optic mode changed")
    end

    if InputPressed("z") then
        App.select.profileIndex = cycle(App.select.profileIndex, -1, #Config.attackProfiles)
        dbg("[MISSILE] Attack profile changed")
    elseif InputPressed("c") then
        App.select.profileIndex = cycle(App.select.profileIndex, 1, #Config.attackProfiles)
        dbg("[MISSILE] Attack profile changed")
    end

    if InputPressed("r") then
        App.select.launchModeIndex = cycle(App.select.launchModeIndex, 1, #Config.launchModes)
    end

    if InputPressed("f") or InputPressed("flashlight") then
        local wh = WarheadsGet(App.select.warheadIndex)
        App.select.fuseMode = nextFuseMode(App.select.fuseMode, wh)
    end

    local wh = WarheadsGet(App.select.warheadIndex)
    if not WarheadsFuseSupported(wh, App.select.fuseMode) then
        App.select.fuseMode = wh.fuseModes[1]
    end

    if InputPressed("interact") or InputPressed("return") then
        App.pendingLaunch = buildLaunchRequest()
        App.state = Config.states.INBOUND
        App.menuOpen = false
        dbg("[MISSILE] Launch accepted from prelaunch")
    end
end

function init()
    AudioInit()
    App.state = Config.states.IDLE
end

function tick(dt)
    if InputPressed("m") and (App.missile == nil) then
        App.menuOpen = not App.menuOpen
        App.state = App.menuOpen and Config.states.PRELAUNCH or Config.states.IDLE
        if App.menuOpen then
            dbg("[MISSILE] Prelaunch started")
        end
    end

    if App.state == Config.states.PRELAUNCH then
        updatePrelaunchInput()
    end

    if App.state == Config.states.INBOUND and App.missile == nil and App.pendingLaunch ~= nil then
        App.missile = MissileCreate(App.pendingLaunch)
        App.pendingLaunch = nil
    end

    if App.missile ~= nil then
        if App.missile.state == nil then
            dbg("[MISSILE] Error: invalid missile state")
            App.missile = nil
            App.state = Config.states.IDLE
            return
        end
        if MissileShouldControlCamera(App.missile) then
            MissileHandleInput(App.missile, dt)
            local cam = MissileCameraTransform(App.missile)
            local zoom = OpticsGet(App.missile.opticIndex).zoom
            SetCameraTransform(cam, 90 / zoom)
        end

        MissileUpdate(App.missile, dt)
        AudioUpdate(App.missile, dt)

        if App.missile.state == Config.states.IMPACT then
            if App.missile.penetrationDelay > 0 then
                App.missile.penetrationDelay = App.missile.penetrationDelay - dt
            else
                EffectsDetonate(App.missile)
                MissileSetState(App.missile, Config.states.DETONATED)
            end
        end

        if App.missile.state == Config.states.DETONATED then
            App.state = Config.states.IDLE
            App.missile = nil
            App.menuOpen = false
        elseif App.missile.state == Config.states.LOST then
            dbg("[MISSILE] Missile lost")
            App.state = Config.states.IDLE
            App.missile = nil
            App.menuOpen = false
        end
    else
        AudioUpdate(nil, dt)
    end
end

function draw()
    if App.menuOpen and App.missile == nil then
        local wh = WarheadsGet(App.select.warheadIndex)
        local optic = OpticsGet(App.select.opticIndex)
        local profile = Config.attackProfiles[App.select.profileIndex] or Config.attackProfiles[1]
        local launchMode = Config.launchModes[App.select.launchModeIndex] or Config.launchModes[1]

        App.uiAction = HudDrawPrelaunch({
            warhead = wh,
            optic = optic,
            profile = profile,
            launchMode = launchMode,
            fuseMode = App.select.fuseMode,
        })
    end

    if App.missile ~= nil and MissileShouldControlCamera(App.missile) then
        HudDrawMissile(App.missile)
    end
end
