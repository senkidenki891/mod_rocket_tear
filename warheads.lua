Warheads = {
    list = {
        {
            id = "HEAT",
            title = "HEAT",
            description = "Кумулятивная: узкое направленное поражение",
            fuseModes = { "impact", "delay", "top-attack" },
            blast = 1.5,
            secondary = 0.7,
            penetrationDelay = 0.07,
        },
        {
            id = "HE_FRAG",
            title = "HE-FRAG",
            description = "Осколочно-фугасная: универсальный радиус",
            fuseModes = { "impact", "airburst", "delay" },
            blast = 4.2,
            secondary = 2.5,
        },
        {
            id = "CLUSTER",
            title = "CLUSTER",
            description = "Кассетная: раскрытие и серия суббоеприпасов",
            fuseModes = { "airburst", "impact" },
            blast = 2.8,
            secondary = 1.2,
            subCount = 12,
        },
        {
            id = "THERMOBARIC",
            title = "THERMOBARIC",
            description = "Термобарическая: объемный мощный удар",
            fuseModes = { "impact", "airburst" },
            blast = 6.0,
            secondary = 2.0,
        },
        {
            id = "PENETRATOR",
            title = "PENETRATOR",
            description = "Бетонобойная: задержка подрыва после контакта",
            fuseModes = { "delay", "impact" },
            blast = 3.1,
            secondary = 1.0,
            penetrationDelay = 0.35,
        },
    }
}

function WarheadsGet(index)
    local item = Warheads.list[index]
    if item then
        return item
    end
    return Warheads.list[1]
end

function WarheadsFuseSupported(wh, mode)
    if wh == nil then
        return false
    end
    for i = 1, #wh.fuseModes do
        if wh.fuseModes[i] == mode then
            return true
        end
    end
    return false
end
