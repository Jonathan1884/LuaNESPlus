-- Focused regression tests for PPU register and lifecycle invariants.
-- Run with LuaJIT from the repository root: luajit tests/test_ppu_core.lua

bit = require("bit")
dofile("utils.lua")
dofile("cpu.lua")
dofile("ppu.lua")

local function eq(actual, expected, label)
    assert(actual == expected, string.format("%s: expected %s, got %s",
        label, tostring(expected), tostring(actual)))
end

local function make_ppu(fields)
    fields = fields or {}
    return setmetatable(fields, PPU._mt)
end

-- PPU power-up suppresses writes to the four registers whose latches
-- are not active until the first pre-render interval.
eq(PPU.POWERUP_IGNORE_CPU_CYCLES, 29658, "NTSC PPU power-up write interval")
local startup_clock = { clk_total = 0, clk = 0 }
local startup_ppu = make_ppu({
    cpu = startup_clock,
    powerup_ignore_until = 100,
    update = function() end,
    drive_io_latch = function(self, value) self.io_latch = value end,
    io_latch = 0,
    need_nmi = false,
    scroll_latch = 0,
    vram_addr_inc = 1,
    sp_base = 0,
    bg_pattern_base = 0,
    sp_height = 8,
    pattern_end = 0x0ff0,
    bg_pattern_base_15 = 0
})
startup_ppu:poke_2000(nil, 0x04)
eq(startup_ppu.io_latch, 0x04, "ignored PPUCTRL write still drives I/O bus")
eq(startup_ppu.vram_addr_inc, 1, "PPUCTRL register write ignored during power-up")
startup_clock.clk = 100
startup_ppu:poke_2000(nil, 0x04)
eq(startup_ppu.vram_addr_inc, 32, "PPUCTRL accepts writes after power-up interval")

PPU.configure_timing("PAL")
eq(PPU.POWERUP_IGNORE_CPU_CYCLES, 33132, "PAL PPU power-up write interval")
PPU.configure_timing("NTSC")

-- During rendering, PPUDATA increments both coarse X and Y, regardless
-- of PPUCTRL's normal +1/+32 increment setting.
local function make_rendering_increment_ppu(increment, coarse_x, scroll_high)
    return make_ppu({
        scanline = 12,
        any_show = true,
        vram_addr_inc = increment,
        scroll_addr_0_4 = coarse_x,
        scroll_addr_5_14 = scroll_high,
        name_io_addr = 0x2000 + coarse_x + scroll_high,
    })
end

local render_inc_one = make_rendering_increment_ppu(1, 5, 0x2000)
render_inc_one:update_vram_addr()
eq(render_inc_one.scroll_addr_0_4, 6, "$2007 rendering access increments coarse X in +1 mode")
eq(render_inc_one.scroll_addr_5_14, 0x3000, "$2007 rendering access increments fine Y in +1 mode")

local render_inc_32 = make_rendering_increment_ppu(32, 5, 0x2000)
render_inc_32:update_vram_addr()
eq(render_inc_32.scroll_addr_0_4, 6, "$2007 rendering access increments coarse X in +32 mode")
eq(render_inc_32.scroll_addr_5_14, 0x3000, "$2007 rendering access increments fine Y in +32 mode")

local render_inc_wrap = make_rendering_increment_ppu(1, 31, 0x7000)
render_inc_wrap:update_vram_addr()
eq(render_inc_wrap.scroll_addr_0_4, 0, "$2007 rendering access wraps coarse X")
eq(render_inc_wrap.scroll_addr_5_14, 0x0420, "$2007 rendering access wraps fine Y and increments coarse Y correctly")

-- Outside rendering, the PPUCTRL increment mode remains a linear +1/+32.
local blank_inc_one = make_ppu({
    scanline = PPU.SCANLINE_VBLANK,
    any_show = false,
    vram_addr_inc = 1,
    scroll_addr_0_4 = 5,
    scroll_addr_5_14 = 0x2000
})
blank_inc_one:update_vram_addr()
eq(blank_inc_one.scroll_addr_0_4, 6, "$2007 blanking access increments by one")

local blank_inc_32 = make_ppu({
    scanline = PPU.SCANLINE_VBLANK,
    any_show = false,
    vram_addr_inc = 32,
    scroll_addr_0_4 = 5,
    scroll_addr_5_14 = 0x2000
})
blank_inc_32:update_vram_addr()
eq(blank_inc_32.scroll_addr_0_4, 5, "$2007 blanking +32 preserves coarse X")
eq(blank_inc_32.scroll_addr_5_14, 0x2020, "$2007 blanking access increments by 32")

-- OAMDATA reads must return the value placed on the PPU I/O latch.
local oam = make_ppu({
    any_show = false,
    regs_oam = 7,
    sp_ram = { [8] = 0x9a },
    io_latch = 0
})
eq(oam:peek_2004(), 0x9a, "OAMDATA read returns OAM byte")

-- During rendering, OAMDATA exposes the internal OAM data latch.
local rendering_oam = make_ppu({
    any_show = true,
    regs_oam = 0,
    sp_ram = { [1] = 0x11 },
    sp_latch = 0x6d,
    io_latch = 0,
    cpu = {
        current_clock = function() return 0 end,
        next_frame_clock = function() return 1000000 end
    },
    update = function() end
})
eq(rendering_oam:peek_2004(), 0x6d, "OAMDATA rendering read returns OAM latch")

-- Palette reads are immediate, preserve the upper open-bus bits, and refill
-- the delayed PPUDATA buffer from the mirrored nametable address ($2Fxx).
local palette_ppu = make_ppu({
    update = function() end,
    update_vram_addr = function() end,
    scroll_addr_0_4 = 0,
    scroll_addr_5_14 = 0x3f10,
    io_latch = 0xc0,
    io_buffer = 0x55,
    palette_ram = { [1] = 0x2a, [17] = 0x15 },
    coloring = 0x3f,
    nmt_ref = {
        [0] = {},
        [1] = {},
        [2] = {},
        [3] = { [0x310] = 0x7b }
    },
    chr_peek = function() error("palette read must not read CHR at $3Fxx") end
})
eq(palette_ppu:peek_2007(), 0xea, "palette read uses mirrored entry and open bus")
eq(palette_ppu.io_buffer, 0x7b, "palette read refills PPUDATA buffer from $2F10")

-- Ordinary PPUDATA reads return the previous buffer, then fetch the new byte.
local buffered_ppu = make_ppu({
    update = function() end,
    update_vram_addr = function() end,
    scroll_addr_0_4 = 0,
    scroll_addr_5_14 = 0x2000,
    io_latch = 0,
    io_buffer = 0x34,
    nmt_ref = { [0] = { [0] = 0x56 }, [1] = {}, [2] = {}, [3] = {} },
    chr_peek = function() error("nametable read must not use CHR") end
})
eq(buffered_ppu:peek_2007(), 0x34, "PPUDATA returns previous buffer")
eq(buffered_ppu.io_buffer, 0x56, "PPUDATA fetches next nametable byte")

-- Sprite evaluation occurs on the scanline before the selected sprites
-- are rendered. OAM Y=$00 is selected while scanline 0 is being evaluated;
-- OAM Y=$FF is outside the visible range and must not wrap to scanline 0.
local y_zero_sprite = make_ppu({
    scanline = 0,
    sp_latch = 0x00,
    sp_index = 0,
    sp_height = 8,
    sp_addr = 0,
    sp_buffered = 0,
    sp_buffer = {}
})
y_zero_sprite:evaluate_sprites_odd_phase_1()
eq(y_zero_sprite.sp_buffer[1], 0x00, "OAM Y=$00 is selected for visible scanline 1")

local y_hidden_sprite = make_ppu({
    scanline = 0,
    sp_latch = 0xff,
    sp_index = 0,
    sp_height = 8,
    sp_addr = 0,
    sp_buffered = 0,
    sp_buffer = {}
})
y_hidden_sprite:evaluate_sprites_odd_phase_1()
eq(y_hidden_sprite.sp_buffer[1], nil, "OAM Y=$FF remains hidden above visible frame")

local sprite_row_ppu = make_ppu({
    scanline = 20,
    sp_height = 8,
    sp_base = 0x1000,
    sp_buffer = { [1] = 20, [2] = 3, [3] = 0, [4] = 40 }
})
eq(sprite_row_ppu:open_sprite(0), 0x1030, "sprite row zero fetched on preceding scanline")

sprite_row_ppu.scanline = 27
eq(sprite_row_ppu:open_sprite(0), 0x1037, "sprite row seven fetched on preceding scanline")

sprite_row_ppu.scanline = 20
sprite_row_ppu.sp_buffer[3] = 0x80
eq(sprite_row_ppu:open_sprite(0), 0x1037, "8x8 vertical flip reverses the eight rows")

local tall_sprite_ppu = make_ppu({
    scanline = 20,
    sp_height = 16,
    sp_base = 0,
    sp_buffer = { [1] = 20, [2] = 3, [3] = 0, [4] = 40 }
})
eq(tall_sprite_ppu:open_sprite(0), 0x1020, "8x16 sprite selects even tile pair and top half")
tall_sprite_ppu.scanline = 28
eq(tall_sprite_ppu:open_sprite(0), 0x1030, "8x16 sprite selects bottom tile half")
tall_sprite_ppu.scanline = 20
tall_sprite_ppu.sp_buffer[3] = 0x80
eq(tall_sprite_ppu:open_sprite(0), 0x1037, "8x16 vertical flip selects reversed bottom row")

-- Sprite X coordinates are zero-based: an OAM X value of zero must populate
-- screen pixel zero, not shift the sprite one pixel to the right.
local sprite_ppu = make_ppu({
    sp_buffer = { [3] = 0, [4] = 0 },
    sp_zero_in_line = false,
    sp_visible = false,
    sp_enabled = false,
    sp_map = {},
    sp_map_buffer = UTILS.map(UTILS.range(0, 264), function()
        return { false, false, 0 }
    end)
})
sprite_ppu:load_sprite(0x80, 0x00, 0)
assert(sprite_ppu.sp_map[0] ~= nil, "sprite with OAM X=0 must cover pixel 0")
eq(sprite_ppu.sp_map[0][2], 0x11, "sprite first pixel palette index")

-- Sprite 0 cannot hit at the final visible pixel (x=255). The previous
-- check compared the eight-pixel batch start with 255, which can never
-- happen, instead of checking the actual pixel coordinate.
local sprite_zero_edge = make_ppu({
    output_color = {},
    output_pixels = {},
    output_pixels_size = 0,
    bg_enabled = true,
    hclk = 248,
    sp_map = { [255] = { false, true, 0x11 } },
    index_bg_pxs = function() return 1 end
})
sprite_zero_edge:batch_render_eight_pixels_sp()
eq(sprite_zero_edge.sp_zero_hit, nil, "sprite 0 does not hit at x=255")

local sprite_zero_inside = make_ppu({
    output_color = {},
    output_pixels = {},
    output_pixels_size = 0,
    bg_enabled = true,
    hclk = 248,
    sp_map = { [254] = { false, true, 0x11 } },
    index_bg_pxs = function() return 1 end
})
sprite_zero_inside:batch_render_eight_pixels_sp()
eq(sprite_zero_inside.sp_zero_hit, true, "sprite 0 can hit at x=254")

-- Rendering-disabled dots must not clear or clock stale BG shift-register data.
local stale_bg_pixels = {}
for i = 1, 16 do stale_bg_pixels[i] = i end
local forced_blank_shifters = make_ppu({
    hclk = 0,
    scroll_addr_0_4 = 0,
    scroll_addr_5_14 = 0x2000,
    output_color = { [1] = "backdrop" },
    output_pixels = {},
    output_pixels_size = 0,
    bg_pixels = stale_bg_pixels,
    bg_pixels_idx = 0
})
forced_blank_shifters:render_pixel()
for i = 1, 16 do
    eq(forced_blank_shifters.bg_pixels[i], i,
        "forced blank leaves background shift-register byte " .. i .. " unchanged")
end

-- Both disabled must clear stale layer-enable state; sprite-only rendering
-- still clocks the background fetch/shift pipeline, and BG-only rendering
-- still runs sprite evaluation.
local disabled_flags = make_ppu({
    any_show = false, bg_show = false, sp_show = false,
    bg_enabled = true, sp_enabled = true, sp_visible = true,
    batch_render_eight_pixels_bg = function() end,
    batch_render_eight_pixels_sp = function() end
})
disabled_flags:update_enabled_flags()
eq(disabled_flags.bg_enabled, false, "both layers disabled clears BG enable")
eq(disabled_flags.sp_enabled, false, "both layers disabled clears sprite enable")
eq(disabled_flags.sp_active, false, "both layers disabled clears sprite active")

local sprite_only = make_ppu({
    any_show = true, bg_show = false, sp_show = true,
    bg_enabled = false, sp_enabled = false, sp_visible = false,
    bg_pixels = UTILS.fill({}, 0, 16), bg_pixels_idx = 0,
    scroll_xfine = 0, bg_pattern_lut = { [0] = { [0] = 1 } }, bg_pattern = 0,
    batch_render_eight_pixels_bg = function() end,
    batch_render_eight_pixels_sp = function() end
})
sprite_only:update_enabled_flags()
eq(sprite_only.sp_enabled, true, "sprite-only mode enables sprite rendering")
sprite_only:load_tiles()
eq(sprite_only:index_bg_pxs(1), 1, "sprite-only mode still loads BG shift-register data")

local sprite_evaluations = 0
local bg_only = make_ppu({
    any_show = true, bg_show = true, sp_show = false,
    evaluate_sprites_odd_phase = function() sprite_evaluations = sprite_evaluations + 1 end
})
bg_only:evaluate_sprites_odd()
eq(sprite_evaluations, 1, "BG-only mode still performs sprite evaluation")

-- OAMDATA follows the internal OAM bus phases during a visible rendered line.
local function oam_read_at(dot)
    local p = make_ppu({
        hclk = dot,
        scanline = 12,
        any_show = true,
        regs_oam = 0,
        sp_ram = { [1] = 0x22 },
        sp_latch = 0x44,
        io_latch = 0,
        io_latch_clocks = {},
        cpu = { current_clock = function() return 0 end },
        update = function(self) self.hclk = self.hclk + 1 end
    })
    return p:peek_2004()
end
eq(oam_read_at(0), 0xff, "$2004 clear phase exposes $FF")
eq(oam_read_at(63), 0xff, "$2004 final clear dot exposes $FF")
eq(oam_read_at(64), 0x44, "$2004 evaluation phase exposes OAM data latch")
eq(oam_read_at(255), 0x44, "$2004 final evaluation dot exposes OAM data latch")
eq(oam_read_at(256), 0xff, "$2004 sprite-fetch phase exposes $FF")
eq(oam_read_at(320), 0x44, "$2004 post-fetch phase returns OAM data latch")

-- Nametable writes must still work when the mapper has disabled LUT tracking.
local nametable_ppu = make_ppu({
    update = function() end,
    update_vram_addr = function() end,
    scroll_addr_0_4 = 0,
    scroll_addr_5_14 = 0x2000,
    io_latch = 0,
    palette = {},
    palette_ram = {},
    coloring = 0x3f,
    emphasis = 0,
    output_color = {},
    output_bg_color = 0,
    nmt_ref = { [0] = { [0] = 0 }, [1] = {}, [2] = {}, [3] = {} },
    lut_update = nil,
    chr_mem_writable = false
})
nametable_ppu:poke_2007(nil, 0x66)
eq(nametable_ppu.nmt_ref[0][0], 0x66, "nametable write without LUT tracking")

-- A12 monitoring must install the instance method, not a nil global.
local a12_signals = 0
local monitor
monitor = {
    a12_signaled = function(self, clock)
        eq(self, monitor, "A12 callback receiver")
        eq(clock, 1234, "A12 callback clock")
        a12_signals = a12_signals + 1
    end
}
local monitor_ppu = make_ppu({
    a12_state = false,
    scroll_addr_0_4 = 0,
    scroll_addr_5_14 = 0x1000,
    io_addr = 0x1000,
    vclk = 300,
    hclk = 10,
    cpu = { current_clock = function() return 1234 end }
})
monitor_ppu:monitor_a12_rising_edge(monitor)
eq(monitor_ppu.update_scroll_address_line, monitor_ppu.update_scroll_address_line_monitor_a12,
    "A12 monitor installs scroll-address callback")
monitor_ppu:update_scroll_address_line()
eq(a12_signals, 1, "scroll A12 rising edge notifies mapper")
monitor_ppu:update_address_line()
eq(a12_signals, 1, "same A12 level does not notify twice")

-- Reset must discard a suspended PPU coroutine so the next run starts a new frame.
local reset_palette = {}
for i = 0, 63 do reset_palette[i] = i end
local reset_ppu = make_ppu({
    conf = { sprite_limit = true },
    cpu = { add_mappings = function() error("mapping=false must skip CPU mappings") end },
    palette = reset_palette,
    output_color = {},
    nmt_mem = { [0] = {}, [1] = {} },
    nmt_ref = {},
    fiber = function() end,
    bound_main_loop = function() end
})
reset_ppu:reset(false)
eq(reset_ppu.fiber, nil, "reset clears PPU coroutine")
eq(reset_ppu.bound_main_loop, nil, "reset clears bound PPU coroutine")

-- Palette indices are consistently 1-based across both palette generators
-- and the PPU. Index zero previously selected nil for universal background.
local generated_palette = {}
for i = 1, 512 do
    generated_palette[i] = {i % 256, (i + 1) % 256, (i + 2) % 256}
end
local palette_ram = {}
for i = 1, 0x20 do palette_ram[i] = 0 end
palette_ram[1] = 0x3f
local color_ppu = make_ppu({
    palette = generated_palette,
    palette_ram = palette_ram,
    coloring = 0x3f,
    emphasis = 0,
    output_color = {}
})
color_ppu:update_output_color()
eq(color_ppu.output_color[1], generated_palette[0x40],
    "PPU color lookup adds one to the 6-bit palette index")
color_ppu.emphasis = 0x1c0
color_ppu:update_output_color()
eq(color_ppu.output_color[1], generated_palette[512],
    "PPU color lookup reaches final emphasis palette entry")



-- With both rendering layers disabled, the PPU outputs the universal
-- background color unless v points into palette RAM. Palette addresses
-- must use the full 14-bit v value, including the coarse-X low bits.
local function make_forced_blank_ppu(coarse_x, upper_v)
    return make_ppu({
        hclk = 0,
        scroll_addr_0_4 = coarse_x,
        scroll_addr_5_14 = upper_v,
        output_color = {
            [1] = "universal",
            [3] = "palette-entry-2",
            [5] = "palette-entry-4"
        },
        output_pixels = {},
        output_pixels_size = 0,
        set_bg_pxs = function() end
    })
end

local forced_blank_universal = make_forced_blank_ppu(0, 0x2000)
forced_blank_universal:render_pixel()
eq(forced_blank_universal.output_pixels[1], "universal",
    "forced blank outside palette RAM uses universal background color")

local forced_blank_palette = make_forced_blank_ppu(0x02, 0x3f00)
forced_blank_palette:render_pixel()
eq(forced_blank_palette.output_pixels[1], "palette-entry-2",
    "forced blank uses low five bits of the full palette address")

local forced_blank_mirror = make_forced_blank_ppu(0x10, 0x3f00)
forced_blank_mirror:render_pixel()
eq(forced_blank_mirror.output_pixels[1], "universal",
    "forced blank palette universal entry mirrors $3F00")

print("PPU core regression tests passed")
