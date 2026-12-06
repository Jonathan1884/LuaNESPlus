-- Palette generation and indexing invariants.
-- Run with LuaJIT from the repository root: luajit tests/test_palette.lua

bit = require("bit")
dofile("utils.lua")
local PALETTE = dofile("palette.lua")

local function check_palette(palette, label)
    assert(type(palette) == "table", label .. " must return a table")
    assert(palette[0] == nil, label .. " must be 1-based")
    assert(#palette == PALETTE.ENTRY_COUNT, label .. " must contain 512 entries")
    for i = 1, PALETTE.ENTRY_COUNT do
        local rgb = palette[i]
        assert(type(rgb) == "table", label .. " entry " .. i .. " must be RGB")
        for channel = 1, 3 do
            local value = rgb[channel]
            assert(type(value) == "number" and value >= 0 and value <= 255,
                label .. " entry " .. i .. " channel " .. channel .. " is invalid")
        end
    end
    assert(PALETTE:validate(palette) == palette, label .. " validation must preserve the palette")
end

local defacto = PALETTE:defacto_palette()
check_palette(defacto, "defacto palette")

local nestopia = PALETTE:nestopia_palette()
check_palette(nestopia, "Nestopia palette")

local ok = pcall(function()
    PALETTE:validate({})
end)
assert(not ok, "empty custom palettes must be rejected")

local zero_based = {[0] = {0, 0, 0}}
for i = 1, PALETTE.ENTRY_COUNT - 1 do
    zero_based[i] = {0, 0, 0}
end
ok = pcall(function()
    PALETTE:validate(zero_based)
end)
assert(not ok, "zero-based custom palettes must be rejected")


-- Golden samples lock down the existing RGB output while palette generation
-- is optimized. Values are from the pre-optimization generators.
local function rgb_eq(rgb, r, g, b, label)
    assert(rgb[1] == r and rgb[2] == g and rgb[3] == b,
        string.format("%s: expected (%d,%d,%d), got (%s,%s,%s)",
            label, r, g, b, tostring(rgb[1]), tostring(rgb[2]), tostring(rgb[3])))
end

rgb_eq(defacto[1], 102, 102, 102, "defacto base color")
rgb_eq(defacto[2], 0, 42, 136, "defacto blue")
rgb_eq(defacto[65], 102, 81, 82, "defacto red emphasis")
rgb_eq(defacto[129], 79, 95, 67, "defacto green emphasis")
rgb_eq(defacto[449], 71, 71, 71, "defacto combined emphasis")

rgb_eq(nestopia[1], 102, 102, 102, "Nestopia base color")
rgb_eq(nestopia[2], 0, 42, 135, "Nestopia blue")
rgb_eq(nestopia[17], 173, 173, 173, "Nestopia gray")
rgb_eq(nestopia[65], 100, 94, 53, "Nestopia first emphasis group")
rgb_eq(nestopia[129], 68, 102, 96, "Nestopia green emphasis group")
rgb_eq(nestopia[449], 68, 68, 68, "Nestopia final emphasis group")

print("Palette regression tests passed")
