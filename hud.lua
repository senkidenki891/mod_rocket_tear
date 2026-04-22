Hud = {}

local function fmt(v, d)
    return string.format("%0." .. d .. "f", v)
end

local function drawCrosshair(cx, cy)
    UiColor(0.2, 1.0, 0.3, 0.9)
    UiRect(cx - 1, cy - 24, 2, 48)
    UiRect(cx - 24, cy - 1, 48, 2)
    UiRect(cx - 70, cy - 70, 140, 2)
    UiRect(cx - 70, cy + 68, 140, 2)
    UiRect(cx - 70, cy - 70, 2, 140)
    UiRect(cx + 68, cy - 70, 2, 140)
end

function HudDrawPrelaunch(ctx)
    local action = nil
    UiPush()
        UiAlign("center middle")
        UiTranslate(UiCenter(), UiMiddle())

        UiColor(0.05, 0.08, 0.07, 0.92)
        UiRect(Config.ui.prelaunchWidth, Config.ui.prelaunchHeight)

        UiColor(0.2, 1.0, 0.35, 1)
        UiFont("regular.ttf", 26)
        UiText("MISSILE STRIKE TERMINAL")

        UiTranslate(0, 42)
        UiFont("regular.ttf", 18)
        UiColor(0.8, 1.0, 0.86, 1)
        UiText("WARHEAD: " .. ctx.warhead.title)
        UiTranslate(0, 24)
        UiText("OPTIC: " .. ctx.optic.title)
        UiTranslate(0, 24)
        UiText("PROFILE: " .. ctx.profile.title)
        UiTranslate(0, 24)
        UiText("FUSE: " .. string.upper(ctx.fuseMode))
        UiTranslate(0, 24)
        UiText("LAUNCH MODE: " .. ctx.launchMode.title)

        UiTranslate(0, 34)
        UiColor(0.9, 0.95, 0.92, 1)
        UiFont("regular.ttf", 16)
        UiText("[Q/E] БЧ  [A/D] Оптика  [Z/C] Профиль  [F] Fuse  [R] LaunchMode")
        UiTranslate(0, 20)
        UiText("[INTERACT/ENTER] Запуск  [M] Закрыть меню")

        UiTranslate(0, 24)
        UiColor(0.2, 1.0, 0.35, 1)
        UiPush()
            UiTranslate(-96, 0)
            if UiTextButton("<< WARHEAD", 180, 28) then action = "warhead_prev" end
        UiPop()
        UiPush()
            UiTranslate(96, 0)
            if UiTextButton("WARHEAD >>", 180, 28) then action = "warhead_next" end
        UiPop()
        UiTranslate(0, 34)
        UiPush()
            UiTranslate(-96, 0)
            if UiTextButton("<< OPTIC", 180, 28) then action = "optic_prev" end
        UiPop()
        UiPush()
            UiTranslate(96, 0)
            if UiTextButton("OPTIC >>", 180, 28) then action = "optic_next" end
        UiPop()
        UiTranslate(0, 34)
        UiPush()
            UiTranslate(-96, 0)
            if UiTextButton("<< PROFILE", 180, 28) then action = "profile_prev" end
        UiPop()
        UiPush()
            UiTranslate(96, 0)
            if UiTextButton("PROFILE >>", 180, 28) then action = "profile_next" end
        UiPop()
        UiTranslate(0, 34)
        UiPush()
            UiTranslate(-96, 0)
            if UiTextButton("FUSE MODE", 180, 28) then action = "fuse_next" end
        UiPop()
        UiPush()
            UiTranslate(96, 0)
            if UiTextButton("LAUNCH", 180, 28) then action = "launch" end
        UiPop()
    UiPop()
    return action
end

function HudDrawMissile(missile)
    local optic = OpticsGet(missile.opticIndex)
    local wh = WarheadsGet(missile.warheadIndex)
    local profile = Config.attackProfiles[missile.profileIndex] or Config.attackProfiles[1]

    local tti = missile.telemetryHold.tti
    if tti <= 0 then
        tti = missile.telemetryHold.range / math.max(missile.telemetryHold.speed, 1.0)
    end

    UiPush()
        UiColor(optic.tint[1], optic.tint[2], optic.tint[3], optic.tint[4])
        UiRect(UiWidth(), UiHeight())
    UiPop()

    local cx = UiWidth() * 0.5
    local cy = UiHeight() * 0.5
    drawCrosshair(cx, cy)

    local left = 24
    local top = 24
    local flightMode = missile.state
    local profilePhase = missile.profilePhase or "N/A"
    UiPush()
        UiTranslate(left, top)
        UiFont("regular.ttf", 22)
        UiColor(0.2, 1, 0.35, 0.95)
        UiText("TARGET LOCK STATUS: " .. missile.lock.state)

        UiTranslate(0, 24)
        UiFont("regular.ttf", 18)
        UiText("WARHEAD TYPE: " .. wh.title)
        UiTranslate(0, 20)
        UiText("OPTIC MODE: " .. optic.title)
        UiTranslate(0, 20)
        UiText("PROFILE: " .. profile.title)
        UiTranslate(0, 20)
        UiText("PROFILE PHASE: " .. profilePhase)
        UiTranslate(0, 20)
        UiText("FLIGHT MODE: " .. flightMode)
        UiTranslate(0, 20)
        UiText("ARM / SAFE: " .. missile.fuseState)
        UiTranslate(0, 20)
        UiText("LINK QUALITY: " .. fmt(missile.linkQuality * 100, 0) .. "%")
        UiTranslate(0, 20)
        UiText("SPEED: " .. fmt(missile.telemetryHold.speed, 1))
        UiTranslate(0, 20)
        UiText("RANGE: " .. fmt(missile.telemetryHold.range, 1))
        UiTranslate(0, 20)
        UiText("TIME TO IMPACT (EST): " .. fmt(tti, 1))
        UiTranslate(0, 20)
        UiText("FLIGHT PATH ANGLE (EST): " .. fmt(missile.telemetryHold.flightPathAngle, 1))
        UiTranslate(0, 20)
        UiText("MANEUVER RESOURCE: " .. fmt(missile.maneuverResource, 0))
    UiPop()

    UiPush()
        UiTranslate(UiWidth() - 320, 30)
        UiColor(1, 0.9, 0.4, 1)
        UiFont("regular.ttf", 18)

        local status = "LINK GOOD"
        local warn2 = ""
        if missile.linkQuality < 0.35 then
            status = "LINK DEGRADED"
        end
        if missile.lock.state == Config.lockStates.LOST then
            status = "TARGET LOST"
        elseif missile.lock.state == Config.lockStates.TRACK then
            status = "TRACK HOLD"
        elseif missile.lock.state == Config.lockStates.REACQUIRE then
            status = "REACQUIRE"
        end
        if missile.lock.losBlocked then
            status = "NO LINE OF SIGHT"
        end
        if missile.lock.breakReason ~= nil and missile.lock.breakReason ~= "" and missile.lock.state == Config.lockStates.LOST then
            status = missile.lock.breakReason
        end
        if missile.linkQuality < 0.12 then
            status = "LINK DROP"
        end
        if missile.fuseState == "ARMING" then
            warn2 = "WARHEAD ARMING"
        elseif missile.fuseState == "SAFE" then
            warn2 = "WARHEAD SAFE"
        elseif missile.fuseState == "ARMED" then
            warn2 = "WARHEAD ARMED"
        end
        UiText(status)
        UiTranslate(0, 20)
        UiText(warn2)

        UiTranslate(0, 20)
        UiText("FIRE: RMB | LOCK: LMB | OPTIC: X")
    UiPop()

    if missile.linkQuality < 0.55 then
        local noise = math.floor((1.0 - missile.linkQuality) * 24)
        UiPush()
            UiTranslate(0, 0)
            UiColor(0.8, 1.0, 0.85, 0.11)
            for i = 1, noise do
                UiTranslate(0, math.random(10, 35))
                UiRect(UiWidth(), 1 + math.random() * 2)
            end
        UiPop()
    end
end
