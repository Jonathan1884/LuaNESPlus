require "libs/serpent"
require "utils"
require "cpu"
require "ppu"
require "apu"
require "rom"
require "palette"
require "pads"

local band, bor, bxor, bnot, lshift, rshift = bit.band, bit.bor, bit.bxor, bit.bnot, bit.lshift, bit.rshift
local map, rotatePositiveIdx, nthBitIsSet, nthBitIsSetInt =
    UTILS.map,
    UTILS.rotatePositiveIdx,
    UTILS.nthBitIsSet,
    UTILS.nthBitIsSetInt

NES = {}
local NES = NES
NES._mt = { __index = NES }

local function build_config(opts)
    if type(opts.file) ~= "string" or opts.file == "" then
        error("NES:new requires opts.file to be a non-empty ROM filename", 3)
    end
    if opts.pc ~= nil and
        (type(opts.pc) ~= "number" or opts.pc ~= math.floor(opts.pc) or opts.pc < 0 or opts.pc > 0xffff)
    then
        error("NES:new opts.pc must be an integer from 0x0000 through 0xffff", 3)
    end
    if opts.loglevel ~= nil and
        (type(opts.loglevel) ~= "number" or opts.loglevel ~= opts.loglevel or opts.loglevel < 0)
    then
        error("NES:new opts.loglevel must be a non-negative number", 3)
    end

    return {
        romfile = opts.file,
        pc = opts.pc,
        loglevel = opts.loglevel == nil and 0 or opts.loglevel
    }
end

function NES:reset()
    self.audio, self.video, self.input = { spec = {} }, { palette = {} }, {}

    local cpu = self.cpu
    cpu:reset()
    cpu.apu:reset(self.audio.spec)
    cpu.ppu:reset()
    self.rom:reset()
    self.pads:reset()
    cpu:boot()
    self.rom:load_battery()

    -- A reset begins a new emulated session, not merely a new CPU frame.
    self.frame = 0
end

function NES:run_once()
    self.cpu.ppu:setup_frame()
    self.cpu:run()
    self.cpu.ppu:vsync()
    self.cpu.apu:vsync()
    self.cpu:vsync()
    self.rom:vsync()

    self.frame = self.frame + 1
end

jit.off(NES.run_once)

function NES:run(counter)
    self:reset()
    if counter == nil then
        while true do
            self:run_once()
        end
    end
    local acum = 0
    while acum < counter do
        self:run_once()
        acum = acum + 1
    end
end

function NES:new(opts)
    opts = opts or {}
    if type(opts) ~= "table" then
        error("NES:new options must be a table", 2)
    end

    -- Fail before constructing the CPU/PPU when the caller supplied an
    -- invalid ROM path or palette. This keeps initialization errors clear.
    local conf = build_config(opts)
    local palette = opts.palette
    if palette == nil then
        palette = PALETTE:defacto_palette()
    end
    PALETTE:validate(palette)

    local nes = {}
    setmetatable(nes, NES._mt)
    nes.palette = palette
    nes.audio, nes.video, nes.input = { spec = {} }, { palette = {} }, {}

    nes.cpu = CPU:new(conf)
    nes.cpu.apu = APU:new(conf, nes.cpu)
    nes.cpu.ppu = PPU:new(conf, nes.cpu, palette)

    nes.rom = ROM.load(conf, nes.cpu, nes.cpu.ppu)
    nes.pads = Pads:new(conf, nes.cpu, nes.cpu.apu)

    nes.frame = 0
    nes.frame_target = nil
    return nes
end

return NES
