Optics = {
    list = {
        {
            id = "TV",
            title = "TV",
            description = "Дневной ТВ-канал",
            zoom = 1.0,
            jitterMul = 1.0,
            trackBonus = 0.02,
            tint = { 0.75, 0.95, 0.78, 0.06 },
        },
        {
            id = "LOWLIGHT",
            title = "LOW LIGHT",
            description = "Низкоосвещенный режим",
            zoom = 1.05,
            jitterMul = 1.2,
            trackBonus = 0.00,
            tint = { 0.85, 1.0, 0.85, 0.12 },
        },
        {
            id = "THERMAL_SIM",
            title = "THERMAL (SIM)",
            description = "Имитация thermal через HUD-контраст (API-компромисс)",
            zoom = 1.1,
            jitterMul = 1.4,
            trackBonus = 0.04,
            tint = { 1.0, 0.58, 0.25, 0.10 },
        },
        {
            id = "CONTRAST_TRACK",
            title = "CONTRAST",
            description = "Контрастный режим сопровождения",
            zoom = 1.15,
            jitterMul = 0.9,
            trackBonus = 0.08,
            tint = { 0.92, 0.92, 1.0, 0.08 },
        },
        {
            id = "ZOOM",
            title = "ZOOM",
            description = "Оптика увеличения",
            zoom = 1.8,
            jitterMul = 1.6,
            trackBonus = -0.03,
            tint = { 0.8, 0.95, 1.0, 0.04 },
        },
    }
}

function OpticsGet(index)
    return Optics.list[index] or Optics.list[1]
end
