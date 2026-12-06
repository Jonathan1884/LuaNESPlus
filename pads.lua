local band, bor, bxor, bnot, lshift, rshift =
    bit.band, bit.bor, bit.bxor, bit.bnot, bit.lshift, bit.rshift
local nthBitIsSetInt = UTILS.nthBitIsSetInt

Pads = {}
local Pads = Pads
Pads._mt = { __index = Pads }

function Pads:new(conf, cpu, apu)
    local pads = {}
    setmetatable(pads, Pads._mt)
    pads:initialize(conf, cpu, apu)
    return pads
end

function Pads:initialize(conf, cpu, apu)
    self.conf = conf
    self.cpu = cpu
    self.apu = apu
    self.pads = { Pad:new(), Pad:new() }

    -- Reuse the same callbacks across resets. CPU:add_mappings caches callback
    -- identities, so allocating fresh closures on every reset leaks cache keys.
    self.peek_401x_handler = UTILS.bind(self.peek_401x, self)
    self.poke_4016_handler = UTILS.bind(self.poke_4016, self)
    self.poke_4017_handler = UTILS.bind(self.apu.poke_4017, self.apu)
end

function Pads:reset()
    self.cpu:add_mappings(0x4016, self.peek_401x_handler, self.poke_4016_handler)
    self.cpu:add_mappings(0x4017, self.peek_401x_handler, self.poke_4017_handler)
    self.pads[1]:reset()
    self.pads[2]:reset()
end

function Pads:peek_401x(addr)
    self.cpu:update()
    local index = addr - 0x4016 + 1
    return bor(self.pads[index]:peek(), 0x40)
end

function Pads:poke_4016(_addr, data)
    self.pads[1]:poke(data)
    self.pads[2]:poke(data)
end

-- Public input API: pad is 1 or 2; button is one of Pad's 0-based constants.
function Pads:keydown(pad, btn)
    if type(pad) ~= "number" or pad ~= math.floor(pad) or pad < 1 or pad > 2 then
        error("Pads:keydown pad must be 1 or 2", 2)
    end
    if type(btn) ~= "number" or btn ~= math.floor(btn) or btn < 0 or btn > 7 then
        error("Pads:keydown button must be an integer from 0 through 7", 2)
    end
    self.pads[pad].buttons = bor(self.pads[pad].buttons, lshift(1, btn))
end

function Pads:keyup(pad, btn)
    if type(pad) ~= "number" or pad ~= math.floor(pad) or pad < 1 or pad > 2 then
        error("Pads:keyup pad must be 1 or 2", 2)
    end
    if type(btn) ~= "number" or btn ~= math.floor(btn) or btn < 0 or btn > 7 then
        error("Pads:keyup button must be an integer from 0 through 7", 2)
    end
    self.pads[pad].buttons = band(self.pads[pad].buttons, bnot(lshift(1, btn)))
end

-- Standard serial controller (A, B, Select, Start, Up, Down, Left, Right).
Pad = UTILS.class()
Pad.A = 0
Pad.B = 1
Pad.SELECT = 2
Pad.START = 3
Pad.UP = 4
Pad.DOWN = 5
Pad.LEFT = 6
Pad.RIGHT = 7

function Pad:initialize()
    self:reset()
end

function Pad:reset()
    self.strobe = false
    self.buttons = 0
    self.stream = 0
end

function Pad:poke(data)
    local strobe = band(data, 1) ~= 0
    -- While strobe is high the register continuously tracks button state.
    -- The high-to-low transition takes the snapshot used by serial reads.
    if strobe or self.strobe then
        self.stream = self:poll_state()
    end
    self.strobe = strobe
end

function Pad:peek()
    if self.strobe then
        return band(self:poll_state(), 1)
    end

    local value = band(self.stream, 1)
    -- The standard 4021 controller shifts in ones after its eight buttons.
    self.stream = bor(rshift(self.stream, 1), 0x80)
    return value
end

function Pad:poll_state()
    local state = band(self.buttons, 0xff)

    -- Preserve the existing keyboard policy: opposing directions cancel.
    if band(state, 0x30) == 0x30 then
        state = band(state, 0xcf)
    end
    if band(state, 0xc0) == 0xc0 then
        state = band(state, 0x3f)
    end

    return state
end
