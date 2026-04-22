Audio = {}

function AudioInit()
    Audio.state = "idle"
    Audio.lastLockState = ""
    Audio.warnTimer = 0
end

function AudioUpdate(missile, dt)
    if missile == nil then
        Audio.state = "idle"
        return
    end

    if missile.lock and missile.lock.state ~= Audio.lastLockState then
        Audio.lastLockState = missile.lock.state
        if missile.lock.state == Config.lockStates.TRACK then
            DebugPrint("[AUDIO] LOCK")
        elseif missile.lock.state == Config.lockStates.LOST then
            DebugPrint("[AUDIO] LOST")
        end
    end

    if missile.fuseState == "ARMED" and Audio.state ~= "armed" then
        Audio.state = "armed"
        DebugPrint("[AUDIO] ARM")
    end

    Audio.warnTimer = math.max(0, Audio.warnTimer - dt)
    if missile.linkQuality < 0.3 then
        if Audio.warnTimer <= 0 then
            DebugPrint("[AUDIO] LINK WARN")
            Audio.warnTimer = 0.7
        end
    end
end
