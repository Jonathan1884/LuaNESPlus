-- NES constructor validation and bounded-run lifecycle tests.
-- Run from the repository root with LuaJIT:
--   luajit tests/test_nes_lifecycle.lua

bit = require("bit")
dofile("utils.lua")
dofile("cpu.lua")
dofile("ppu.lua")

package.preload["table.clear"] = package.preload["table.clear"] or function()
    table.clear = function(t)
        for k in pairs(t) do t[k] = nil end
    end
    return true
end

dofile("apu.lua")
dofile("rom.lua")
dofile("palette.lua")
dofile("pads.lua")
dofile("nes.lua")

local function expect_error(fn, label)
    local ok, err = pcall(fn)
    assert(not ok, label .. " must be rejected")
    assert(type(err) == "string" and #err > 0, label .. " reports a useful error")
end

expect_error(function()
    NES:new({ file = "unused.nes", audio_rate = 0 })
end, "zero audio sample rate")
expect_error(function()
    NES:new({ file = "unused.nes", audio_rate = 44100.5 })
end, "fractional audio sample rate")
expect_error(function()
    NES:new({ file = "unused.nes", region = "DENDY" })
end, "unsupported region")
expect_error(function()
    NES:new({ file = "unused.nes", pc = 0x10000 })
end, "out-of-range program counter")

local reset_count, frame_count = 0, 0
local fake_nes = setmetatable({
    reset = function(self)
        reset_count = reset_count + 1
    end,
    run_once = function(self)
        frame_count = frame_count + 1
    end
}, NES._mt)

expect_error(function()
    fake_nes:run(-1)
end, "negative frame count")
assert(reset_count == 0 and frame_count == 0,
    "invalid run count is rejected before resetting the machine")

fake_nes:run(0)
assert(reset_count == 1 and frame_count == 0,
    "zero-frame run resets but executes no frames")
fake_nes:run(3)
assert(reset_count == 2 and frame_count == 3,
    "bounded run executes exactly the requested number of frames")

print("NES configuration and lifecycle tests passed")
