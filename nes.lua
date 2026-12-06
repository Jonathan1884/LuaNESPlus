require "libs/serpent"
require "utils"
require "cpu"
require "ppu"
require "apu"
require "rom"
require "palette"
require "pads"

NES = {}
local NES = NES
NES._mt = { __index = NES }

local function is_finite_number(value)
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function build_config(opts)
    if type(opts.file) ~= "string" or opts.file == "" then
        error("NES:new requires opts.file to be a non-empty ROM filename", 3)
    end
    if opts.pc ~= nil and
        (not is_finite_number(opts.pc) or opts.pc ~= math.floor(opts.pc) or opts.pc < 0 or opts.pc > 0xffff)
    then
        error("NES:new opts.pc must be an integer from 0x0000 through 0xffff", 3)
    end
    if opts.loglevel ~= nil and
        (not is_finite_number(opts.loglevel) or opts.loglevel < 0)
    then
        error("NES:new opts.loglevel must be a finite, non-negative number", 3)
    end

    local audio_rate = opts.audio_rate
    if audio_rate == nil then
        audio_rate = 44100
    elseif not is_finite_number(audio_rate) or
        audio_rate ~= math.floor(audio_rate) or audio_rate < 11050
    then
        error("NES:new opts.audio_rate must be an integer of at least 11050 Hz", 3)
    end

    return {
        romfile = opts.file,
        pc = opts.pc,
        loglevel = opts.loglevel == nil and 0 or opts.loglevel,
        audio_rate = audio_rate
    }
end

function NES:reset()
    self.audio, self.video, self.input = { spec = {} }, { palette = {} }, {}

    local cpu = self.cpu
    cpu:reset()
    -- APU:reset expects a mapping flag, not the SDL audio-spec table.
    cpu.apu:reset(true)
    cpu.ppu:reset()
    self.rom:reset()
    self.pads:reset()
    cpu:boot()
    self.rom:load_battery()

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
    if counter ~= nil and
        (not is_finite_number(counter) or counter ~= math.floor(counter) or counter < 0)
    then
        error("NES:run counter must be a non-negative integer or nil", 2)
    end

    self:reset()
    if counter == nil then
        while true do
            self:run_once()
        end
    end

    for _ = 1, counter do
        self:run_once()
    end
end

function NES:new(opts)
    opts = opts or {}
    if type(opts) ~= "table" then
        error("NES:new options must be a table", 2)
    end

    local conf = build_config(opts)

    if opts.region ~= nil and
        (type(opts.region) ~= "string" or not CPU.TIMING_PROFILES[opts.region])
    then
        error("NES:new opts.region must be NTSC or PAL", 2)
    end

    local detected_region = ROM.detect_region(conf.romfile)
    local region = opts.region or
        (detected_region == "Multi-region" and "NTSC" or detected_region)
    if not CPU.TIMING_PROFILES[region] then
        error("Unsupported NES timing region: " .. tostring(region), 2)
    end

    local palette = opts.palette
    if palette == nil then
        palette = PALETTE:defacto_palette()
    end
    PALETTE:validate(palette)

    -- Configure all global timing tables before constructing any devices.
    CPU.configure_timing(region)
    PPU.configure_timing(region)
    APU.configure_timing(region)
    conf.region = region

    local nes = {}
    setmetatable(nes, NES._mt)
    nes.palette = palette
    nes.region = region
    nes.timing = {
        master_clock_hz = CPU.MASTER_CLOCK_HZ,
        cpu_clock_hz = CPU.CPU_CLOCK_HZ,
        ppu_clock_hz = PPU.PPU_CLOCK_HZ,
        frame_rate_hz = PPU.FRAME_RATE_HZ
    }
    nes.audio, nes.video, nes.input = { spec = {} }, { palette = {} }, {}

    nes.cpu = CPU:new(conf)
    nes.cpu.apu = APU:new(conf, nes.cpu, conf.audio_rate, 16)
    nes.cpu.ppu = PPU:new(conf, nes.cpu, palette)

    nes.rom = ROM.load(conf, nes.cpu, nes.cpu.ppu)
    nes.pads = Pads:new(conf, nes.cpu, nes.cpu.apu)

    nes.frame = 0
    nes.frame_target = nil
    return nes
end

return NES
