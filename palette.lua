local complex = require "libs/complex"

local band, rshift = bit.band, bit.rshift

PALETTE = {}
local PALETTE = PALETTE

PALETTE.COLOR_COUNT = 64
PALETTE.EMPHASIS_COUNT = 8
PALETTE.ENTRY_COUNT = PALETTE.COLOR_COUNT * PALETTE.EMPHASIS_COUNT

local function clamp_byte(value)
    return math.min(math.max(math.floor(value), 0), 0xff)
end

function PALETTE:defacto_palette()
    return UTILS.flat_map(
        {
            {1.00, 1.00, 1.00}, -- default
            {1.00, 0.80, 0.81}, -- emphasize R
            {0.78, 0.94, 0.66}, -- emphasize G
            {0.79, 0.77, 0.63}, -- emphasize RG
            {0.82, 0.83, 1.12}, -- emphasize B
            {0.81, 0.71, 0.87}, -- emphasize RB
            {0.68, 0.79, 0.79}, -- emphasize GB
            {0.70, 0.70, 0.70}  -- emphasize RGB
        },
        function(t)
            local rf, gf, bf = t[1], t[2], t[3]
            -- This is the project's original RGB palette. Its source and
            -- hardware calibration are not documented, so keep its colors
            -- intact while making its output layout consistent.
            return UTILS.map(
                {
                    0x666666, 0x002a88, 0x1412a7, 0x3b00a4,
                    0x5c007e, 0x6e0040, 0x6c0600, 0x561d00,
                    0x333500, 0x0b4800, 0x005200, 0x004f08,
                    0x00404d, 0x000000, 0x000000, 0x000000,
                    0xadadad, 0x155fd9, 0x4240ff, 0x7527fe,
                    0xa01acc, 0xb71e7b, 0xb53120, 0x994e00,
                    0x6b6d00, 0x388700, 0x0c9300, 0x008f32,
                    0x007c8d, 0x000000, 0x000000, 0x000000,
                    0xfffeff, 0x64b0ff, 0x9290ff, 0xc676ff,
                    0xf36aff, 0xfe6ecc, 0xfe8170, 0xea9e22,
                    0xbcbe00, 0x88d800, 0x5ce430, 0x45e082,
                    0x48cdde, 0x4f4f4f, 0x000000, 0x000000,
                    0xfffeff, 0xc0dfff, 0xd3d2ff, 0xe8c8ff,
                    0xfbc2ff, 0xfec4ea, 0xfeccc5, 0xf7d8a5,
                    0xe4e594, 0xcfef96, 0xbdf4ab, 0xb3f3cc,
                    0xb5ebf2, 0xb8b8b8, 0x000000, 0x000000
                },
                function(rgb)
                    local r = clamp_byte(band(rshift(rgb, 16), 0xff) * rf)
                    local g = clamp_byte(band(rshift(rgb, 8), 0xff) * gf)
                    local b = clamp_byte(band(rgb, 0xff) * bf)
                    return {r, g, b}
                end
            )
        end
    )
end

-- A systematic composite-style palette generator based on the Nestopia
-- algorithm. Like defacto_palette(), this returns exactly 512 RGB triplets
-- using the same 1-based indexing convention expected by the PPU.
function PALETTE:nestopia_palette()
    local palette = {}
    local levels = {
        {-0.12, 0.40},
        {0.00, 0.68},
        {0.31, 1.00},
        {0.72, 1.00}
    }
    local tint_angles = {0, 6, 10, 8, 2, 4, 0, 0}
    local channels = {
        {105, 0.570},
        {251, 0.351},
        {15, 1.015}
    }

    for n = 0, self.ENTRY_COUNT - 1 do
        local tint = band(rshift(n, 6), 7)
        local level = band(rshift(n, 4), 3)
        local color = band(n, 0x0f)
        local level0, level1 = levels[level + 1][1], levels[level + 1][2]

        if color == 0x00 then
            level0 = level1
        end
        if color == 0x0d then
            level1 = level0
        end
        if color >= 0x0e then
            level0, level1 = 0, 0
        end

        local y = (level1 + level0) * 0.5
        local saturation = (level1 - level0) * 0.5
        local iq = complex.convpolar(saturation, math.pi / 6 * (color - 3))

        if tint ~= 0 and color <= 0x0d then
            if tint == 7 then
                y = (y * 0.79399 - 0.0782838) * 1.13
            else
                local tint_level = (level1 * (1 - 0.79399) + 0.0782838) * 0.5
                y = y - tint_level * 0.5
                if tint == 3 or tint == 5 or tint == 6 then
                    tint_level = tint_level * 0.6
                    y = y - tint_level
                end
                iq = iq + complex.convpolar(
                    tint_level,
                    math.pi / 12 * tint_angles[tint + 1] * 2 - 7
                )
            end
        end

        local rgb = {}
        for channel = 1, 3 do
            local angle, gain = channels[channel][1], channels[channel][2]
            local chroma = complex.convpolar(gain * 2, (angle - 33) * math.pi / 180)
            local value = y + (chroma * complex.conjugate(iq))[1]
            rgb[channel] = clamp_byte(value * 255)
        end
        palette[n + 1] = rgb
    end

    return palette
end

function PALETTE:validate(palette)
    if type(palette) ~= "table" then
        error("Palette must be a table of 512 RGB colors", 2)
    end
    if palette[0] ~= nil then
        error("Palette must use 1-based indexing (entries 1 through 512)", 2)
    end

    for i = 1, self.ENTRY_COUNT do
        local rgb = palette[i]
        if type(rgb) ~= "table" then
            error(string.format("Palette entry %d must be an RGB triplet", i), 2)
        end
        for channel = 1, 3 do
            local value = rgb[channel]
            if type(value) ~= "number" or value ~= value or value < 0 or value > 255 then
                error(string.format("Palette entry %d channel %d must be between 0 and 255", i, channel), 2)
            end
        end
    end

    if #palette ~= self.ENTRY_COUNT then
        error(string.format("Palette must contain exactly %d RGB entries", self.ENTRY_COUNT), 2)
    end
    return palette
end

return PALETTE
