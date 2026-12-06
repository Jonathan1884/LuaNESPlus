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

print("Palette regression tests passed")
