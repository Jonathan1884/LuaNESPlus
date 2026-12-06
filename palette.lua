local band, rshift = bit.band, bit.rshift

PALETTE = {}
local PALETTE = PALETTE

PALETTE.COLOR_COUNT = 64
PALETTE.EMPHASIS_COUNT = 8
PALETTE.ENTRY_COUNT = PALETTE.COLOR_COUNT * PALETTE.EMPHASIS_COUNT

local function clamp_byte(value)
    return math.min(math.max(math.floor(value), 0), 0xff)
end

-- The base RGB values are shared by both palette generation paths. Keeping
-- this table outside the generator avoids rebuilding it for each emphasis
-- group and makes the 64-color indexing explicit.
local BASE_COLORS = {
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
}

local EMPHASIS_FACTORS = {
    {1.00, 1.00, 1.00},
    {1.00, 0.80, 0.81},
    {0.78, 0.94, 0.66},
    {0.79, 0.77, 0.63},
    {0.82, 0.83, 1.12},
    {0.81, 0.71, 0.87},
    {0.68, 0.79, 0.79},
    {0.70, 0.70, 0.70}
}

function PALETTE:defacto_palette()
    local palette = {}
    for emphasis = 0, self.EMPHASIS_COUNT - 1 do
        local factors = EMPHASIS_FACTORS[emphasis + 1]
        local rf, gf, bf = factors[1], factors[2], factors[3]
        local base = emphasis * self.COLOR_COUNT
        for color = 1, self.COLOR_COUNT do
            local rgb = BASE_COLORS[color]
            palette[base + color] = {
                clamp_byte(band(rshift(rgb, 16), 0xff) * rf),
                clamp_byte(band(rshift(rgb, 8), 0xff) * gf),
                clamp_byte(band(rgb, 0xff) * bf)
            }
        end
    end
    return palette
end

-- Nestopia-style composite palette. The scalar form below is algebraically
-- equivalent to the original complex-number implementation, but avoids
-- creating temporary complex tables for every color/channel calculation.
local NESTOPIA_LEVELS = {
    {-0.12, 0.40},
    {0.00, 0.68},
    {0.31, 1.00},
    {0.72, 1.00}
}
local NESTOPIA_TINT_ANGLES = {0, 6, 10, 8, 2, 4, 0, 0}
local NESTOPIA_CHANNELS = {
    {105, 0.570},
    {251, 0.351},
    {15, 1.015}
}
local NESTOPIA_TINT_COS, NESTOPIA_TINT_SIN = {}, {}
for tint = 0, 7 do
    local angle = math.pi / 12 * NESTOPIA_TINT_ANGLES[tint + 1] * 2 - 7
    NESTOPIA_TINT_COS[tint + 1] = math.cos(angle)
    NESTOPIA_TINT_SIN[tint + 1] = math.sin(angle)
end
local NESTOPIA_CHANNEL_X, NESTOPIA_CHANNEL_Y = {}, {}
for channel = 1, 3 do
    local angle, gain = NESTOPIA_CHANNELS[channel][1], NESTOPIA_CHANNELS[channel][2]
    angle = (angle - 33) * math.pi / 180
    NESTOPIA_CHANNEL_X[channel] = gain * 2 * math.cos(angle)
    NESTOPIA_CHANNEL_Y[channel] = gain * 2 * math.sin(angle)
end

function PALETTE:nestopia_palette()
    local palette = {}
    local levels = NESTOPIA_LEVELS
    local tint_cos, tint_sin = NESTOPIA_TINT_COS, NESTOPIA_TINT_SIN
    local channel_x, channel_y = NESTOPIA_CHANNEL_X, NESTOPIA_CHANNEL_Y

    for n = 0, self.ENTRY_COUNT - 1 do
        local tint = band(rshift(n, 6), 7)
        local level = band(rshift(n, 4), 3)
        local color = band(n, 0x0f)
        local level0, level1 = levels[level + 1][1], levels[level + 1][2]

        if color == 0x00 then
            level0 = level1
        elseif color == 0x0d then
            level1 = level0
        elseif color >= 0x0e then
            level0, level1 = 0, 0
        end

        local y = (level1 + level0) * 0.5
        local saturation = (level1 - level0) * 0.5
        local phase = math.pi / 6 * (color - 3)
        local iq_x = saturation * math.cos(phase)
        local iq_y = saturation * math.sin(phase)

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
                iq_x = iq_x + tint_level * tint_cos[tint + 1]
                iq_y = iq_y + tint_level * tint_sin[tint + 1]
            end
        end

        palette[n + 1] = {
            clamp_byte((y + channel_x[1] * iq_x + channel_y[1] * iq_y) * 255),
            clamp_byte((y + channel_x[2] * iq_x + channel_y[2] * iq_y) * 255),
            clamp_byte((y + channel_x[3] * iq_x + channel_y[3] * iq_y) * 255)
        }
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
