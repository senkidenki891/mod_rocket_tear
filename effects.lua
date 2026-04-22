Effects = {}

local function spawnSpallCone(origin, dir, count, spread, power)
    QueryRequire("physical")
    for i = 1, count do
        local randomVec = VecNormalize(Vec(
            dir[1] + (math.random() - 0.5) * spread,
            dir[2] + (math.random() - 0.5) * spread,
            dir[3] + (math.random() - 0.5) * spread
        ))
        local hit, dist = QueryRaycast(origin, randomVec, power)
        if hit then
            local hitPos = VecAdd(origin, VecScale(randomVec, dist))
            local hole = 0.07 + math.random() * 0.12
            MakeHole(hitPos, hole, hole * 0.8, hole * 0.5)
            if math.random() > 0.88 then
                Paint(hitPos, 0.15, "explosion")
            end
        end
    end
end

function EffectsDetonate(missile)
    local wh = WarheadsGet(missile.warheadIndex)
    local p = VecCopy(missile.pos)

    if wh.id == "HEAT" then
        -- API Teardown не дает готовый направленный кумулятивный конус урона,
        -- поэтому делаем правдоподобный компромисс: основной малый взрыв + второй вперед по оси.
        Explosion(p, wh.blast)
        Explosion(VecAdd(p, VecScale(missile.dir, 2.0)), wh.secondary)
        spawnSpallCone(p, missile.dir, 24, 0.35, 18.0)
    elseif wh.id == "HE_FRAG" then
        Explosion(p, wh.blast)
        for i = 1, 5 do
            local off = Vec((math.random() - 0.5) * 5, (math.random() - 0.5) * 4, (math.random() - 0.5) * 5)
            Explosion(VecAdd(p, off), wh.secondary)
        end
        spawnSpallCone(p, missile.dir, 18, 0.95, 12.0)
    elseif wh.id == "CLUSTER" then
        local count = math.min(wh.subCount or 10, 16)
        for i = 1, count do
            local rx = (math.random() - 0.5) * 18
            local rz = (math.random() - 0.5) * 18
            local ry = math.random() * 6
            Explosion(VecAdd(p, Vec(rx, ry, rz)), wh.secondary)
        end
    elseif wh.id == "THERMOBARIC" then
        Explosion(p, wh.blast)
        Explosion(p, wh.blast * 0.6)
    elseif wh.id == "PENETRATOR" then
        Explosion(p, wh.blast)
    else
        Explosion(p, 3.0)
    end

    DebugPrint("[MISSILE] Detonation: " .. wh.title)
end
