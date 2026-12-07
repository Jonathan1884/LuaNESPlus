local band, bor, bxor, bnot, lshift, rshift = bit.band, bit.bor, bit.bxor, bit.bnot, bit.lshift, bit.rshift
local map, rotatePositiveIdx, nthBitIsSet, nthBitIsSetInt =
    UTILS.map,
    UTILS.rotatePositiveIdx,
    UTILS.nthBitIsSet,
    UTILS.nthBitIsSetInt

CPU = {
    RP2A03_CC = 12,
    FOREVER_CLOCK = 0xffffffff
}
local CPU = CPU
local DISPATCH
CPU._mt = { __index = CPU }

-- Exact master-clock ratios from the console crystal definitions.
-- NTSC: 236.25 MHz / 11; PAL/Dendy: 425.6274 MHz / 16.
-- CPU.CLK remains integer master-clock ticks because bus and PPU events
-- occur on discrete hardware clock edges.
CPU.TIMING_PROFILES = {
    NTSC = {
        master_clock_numerator = 236250000,
        master_clock_denominator = 11,
        cpu_divider = 12,
        ppu_divider = 4
    },
    PAL = {
        master_clock_numerator = 425627400,
        master_clock_denominator = 16,
        cpu_divider = 16,
        ppu_divider = 5
    },
    Dendy = {
        master_clock_numerator = 425627400,
        master_clock_denominator = 16,
        cpu_divider = 15,
        ppu_divider = 5
    }
}
CPU.ClockRates = {
    Ntsc = 236250000 / (11 * 12),
    Pal = 425627400 / (16 * 16),
    Dendy = 425627400 / (16 * 15)
}

do
    CPU.CLK = {}
    local clocks = { 1, 2, 3, 4, 5, 6, 7, 8 }
    for i = 1, #clocks do
        CPU.CLK[i] = clocks[i] * 12
    end
    function CPU.configure_timing(region)
        region = region or "NTSC"
        local profile = CPU.TIMING_PROFILES[region]
        if not profile then
            error("Unsupported CPU timing region: " .. tostring(region), 2)
        end

        local master_hz = profile.master_clock_numerator / profile.master_clock_denominator
        CPU.TIMING_REGION = region
        CPU.TIMING_PROFILE = profile
        CPU.MASTER_CLOCK_NUMERATOR = profile.master_clock_numerator
        CPU.MASTER_CLOCK_DENOMINATOR = profile.master_clock_denominator
        CPU.MASTER_CLOCK_HZ = master_hz
        CPU.RP2A03_CC = profile.cpu_divider
        CPU.CPU_CLOCK_HZ = master_hz / profile.cpu_divider
        CPU.PPU_CLOCK_HZ = master_hz / profile.ppu_divider
        CPU.PPU_DOTS_PER_CPU_CYCLE = profile.cpu_divider / profile.ppu_divider

        for i = 1, #clocks do
            CPU.CLK[i] = clocks[i] * profile.cpu_divider
        end
        return profile
    end
    CPU.configure_timing("NTSC")
end
CPU.UNDEFINED = {}
CPU.RAM_SIZE = 0x0800
CPU.MAINMEM_SIZE = 0x10000
CPU.NMI_VECTOR = 0xfffa
CPU.RESET_VECTOR = 0xfffc
CPU.IRQ_VECTOR = 0xfffe

CPU.IRQ_EXT = 0x01
CPU.IRQ_FRAME = 0x40
CPU.IRQ_DMC = 0x80

local RAM_SIZE, MAINMEM_SIZE, UNDEFINED, NMI_VECTOR, IRQ_VECTOR, FOREVER_CLOCK =
    CPU.RAM_SIZE,
    CPU.MAINMEM_SIZE,
    CPU.UNDEFINED,
    CPU.NMI_VECTOR,
    CPU.IRQ_VECTOR,
    CPU.FOREVER_CLOCK

local UNDEFINED = CPU.UNDEFINED
local CLK = CPU.CLK

local isDefined = UTILS.isDefined
local bind = UTILS.bind
local tSetter = UTILS.tSetter
local tGetter = UTILS.tGetter
local fill = UTILS.fill
local range = UTILS.range
local printf = UTILS.printf
local nthBitIsSetInt = UTILS.nthBitIsSetInt

CPU.PokeNop = function()
end

function CPU:steal_clocks(clk)
    self.clk = self.clk + clk
end

function CPU:odd_clock()
    return ((self.clk_total + self.clk) % CLK[2]) ~= 0
end

function CPU:update()
    self.apu:clock_dma(self.clk)
    return self.clk
end

function CPU:next_frame_clock()
    return self.clk_frame
end

function CPU:set_next_frame_clock(x)
    self.clk_frame = x
    self.clk_target = x < self.clk_target and x or self.clk_target
    return x
end

function CPU:current_clock()
    return self.clk
end

function CPU:peek_nop(_addr)
    -- Unmapped CPU space is open bus: return the last value driven on the
    -- CPU data bus, not an unrelated internal ALU temporary.
    return self.data_bus
end

function CPU:peek_jam_1(addr)
    self._pc = band(self._pc - 1, 0xffff)
    return 0xfc
end

function CPU:peek_jam_2(_addr)
    return 0xff
end

function CPU:peek_ram(addr)
    return self.ram[band(addr, RAM_SIZE - 1)]
end

function CPU:read_ram(addr)
    local value = self.ram[band(addr, RAM_SIZE - 1)]
    if type(value) == "number" then
        self.data = band(value, 0xff)
        self.data_bus = self.data
    end
    return value
end

function CPU:write_ram(addr, value)
    value = band(value, 0xff)
    self.ram[band(addr, RAM_SIZE - 1)] = value
    self.data = value
    self.data_bus = value
    return value
end

function CPU:poke_ram(addr, data)
    self.ram[addr % RAM_SIZE] = band(data, 0xff)
end

-- read an addr (8 bit)
function CPU:fetch(addr)
    -- Keep the common in-range bus path free of bit operations; only wrap
    -- boundary/invalid addresses that can arise from 16-bit arithmetic.
    if addr < 0 or addr >= MAINMEM_SIZE then
        addr = band(addr, 0xffff)
    end
    -- Unmapped/open-bus reads retain the last value on the 2A03 data bus.
    -- Every real read updates the internal bus latch, including opcode,
    -- operand, dummy and DMA reads.
    self.bus_addr = addr
    self.bus_rw = "read"

    -- MMC3 raster IRQs observe PPU A12 on individual CPU bus cycles. Advance
    -- the PPU to this bus edge before invoking a memory-mapped read handler;
    -- syncing only after the whole instruction is too late for mid-scanline
    -- PPU register and mapper effects.
    local cycle_clock
    if self._bus_cycle_clock ~= nil and (self.ppu_sync or self.bus_trace) then
        cycle_clock = self._bus_cycle_clock + CPU.RP2A03_CC
        self._bus_cycle_clock = cycle_clock
        if self.ppu_sync then
            self.ppu:sync(cycle_clock)
        end
    end

    local value = self._fetch[addr](addr)
    if value ~= nil then
        self.data = band(value, 0xff)
        self.data_bus = self.data
    end

    if self.bus_trace and cycle_clock ~= nil then
        self.bus_trace(self, "read", addr, self.data_bus, cycle_clock)
    end
    return self.data_bus
end

function CPU:store(addr, value)
    if addr < 0 or addr >= MAINMEM_SIZE then
        addr = band(addr, 0xffff)
    end
    -- The CPU's write cycle drives all eight data-bus bits.
    value = band(value, 0xff)
    self.data = value
    self.data_bus = value
    self.bus_addr = addr
    self.bus_rw = "write"

    local cycle_clock
    if self._bus_cycle_clock ~= nil and (self.ppu_sync or self.bus_trace) then
        cycle_clock = self._bus_cycle_clock + CPU.RP2A03_CC
        self._bus_cycle_clock = cycle_clock
        if self.ppu_sync then
            self.ppu:sync(cycle_clock)
        end
    end
    if self.bus_trace and cycle_clock ~= nil then
        self.bus_trace(self, "write", addr, value, cycle_clock)
    end
    -- Keep mapper/device callbacks from receiving values wider than a byte.
    return self._store[addr](addr, value)
end

-- Read 16 bits (word) from addr
function CPU:peek16(addr)
    return self:fetch(addr) + lshift(self:fetch(addr + 1), 8)
end

function CPU:add_mappings(addr, peek, poke)
    self.peeks[peek] = isDefined(self.peeks[peek]) and self.peeks[peek] or peek
    peek = self.peeks[peek]
    self.pokes[poke] = isDefined(self.pokes[poke]) and self.pokes[poke] or poke
    poke = self.pokes[poke]
    if type(addr) == "number" then
        addr = { addr }
    end
    for i = addr[0] and 0 or 1, #addr do
        local x = addr[i]
        self._fetch[x] = peek
        if poke and type(poke) ~= "table" then
            self._store[x] = poke
        else
            self._store[x] = CPU.PokeNop
        end
    end
end

function CPU:reset()
    -- Reset all execution/timing state as well as the registers. NES:reset()
    -- can be called after a game has already run, so stale interrupt/DMA
    -- state must not survive a reset.
    self.clk = 0
    self.clk_total = 0
    self.clk_frame = 0
    self.clk_target = 0
    self.clk_nmi = FOREVER_CLOCK
    self.clk_irq = FOREVER_CLOCK
    self.irq_flags = 0
    self.jammed = false
    self.data = 0
    self.data_bus = 0
    self.addr = 0
    self.bus_addr = nil
    self.bus_rw = nil
    self.opcode = nil
    self._cycle_mode = false
    self._bus_cycle_clock = nil

    self._a = 0
    self._x = 0
    self._y = 0
    self._sp = 0xfd
    self._pc = 0xfffc
    self._p_nz = 1
    self._p_c = 0
    self._p_v = 0
    self._p_i = 0x04
    self._p_d = 0
    fill(self.ram, 0xff)
    local ram = self.ram
    self:add_mappings(
        range(0x0000, 0x07ff),
        function(i)
            return ram[i]
        end,
        tSetter(self.ram)
    )
    self:add_mappings(
        range(0x0800, 0x1fff),
        function(i)
            return ram[i % RAM_SIZE]
        end,
        bind(self.poke_ram, self)
    )
    self:add_mappings(range(0x2000, 0xffff), bind(self.peek_nop, self), UNDEFINED) -- 8 PPU registers mirrored
    --self:add_mappings(0xfffc, bind(self.peek_jam_1, self), UNDEFINED)
    --self:add_mappings(0xfffd, bind(self.peek_jam_2, self), UNDEFINED)
end

function CPU:new(conf)
    local cpu = {}
    setmetatable(cpu, CPU._mt)
    cpu.conf = conf or {}
    -- Callers commonly pass only a PC override; keep optional logging
    -- configuration safe for CPU:run() in that case.
    cpu.conf.loglevel = cpu.conf.loglevel or 0
    cpu.conf.debug = UTILS.print
    cpu.bus_trace = cpu.conf.bus_trace
    cpu.data_bus = 0
    cpu.ram = fill({}, UNDEFINED, RAM_SIZE)
    cpu.ram[0] = UNDEFINED
    cpu._store = fill({}, UNDEFINED, CPU.MAINMEM_SIZE)
    cpu._fetch = fill({}, UNDEFINED, CPU.MAINMEM_SIZE)
    cpu.peeks = {}
    cpu.pokes = {}
    cpu.clk_rate = CPU.CPU_CLOCK_HZ
    cpu.master_clock_rate = CPU.MASTER_CLOCK_HZ
    cpu.ppu_clock_rate = CPU.PPU_CLOCK_HZ
    cpu.clk = 0                 -- the current clock
    cpu.clk_frame = 0
    cpu.clk_target = 0          -- the goal clock for the current CPU#run
    cpu.clk_total = 0           -- the total elapsed clocks
    cpu.clk_nmi = FOREVER_CLOCK -- the next NMI clock (FOREVER_CLOCK means "not scheduled")
    cpu.clk_irq = FOREVER_CLOCK -- the next IRQ clock
    cpu.irq_flags = 0
    cpu.jammed = false
    cpu._raw_run_once = true
    cpu:reset()
    cpu.data = 0
    cpu.addr = 0
    cpu.opcode = nil
    cpu.ppu_sync = nil
    -- DUMMY APU
    cpu.apu = {
        clock_dma = function(clk)
        end,
        do_clock = function()
            return CLK[1]
        end
    }
    return cpu
end

function CPU:dmc_dma(addr)
    -- This is inaccurate; it must steal *up to* 4 clocks depending upon
    -- whether CPU writes in this clock, but this always steals 4 clocks.
    self.clk = CLK[3] + self.clk
    local dma_buffer = self:fetch(addr)
    self.clk = CLK[1] + self.clk
    return dma_buffer
end

function CPU:sprite_dma(addr, sp_ram)
    do
        local ram = self.ram
        for i = 1, 256 do
            sp_ram[i] = ram[addr + i - 1]
        end
    end
    for i = 0, 63 do
        local j = i * 4 + 3
        sp_ram[j] = band(sp_ram[j], 0xe3)
    end
end

function CPU:boot()
    self.clk = CLK[7] -- clocks it takes to boot
    self._pc = band(self.conf.pc or self:peek16(CPU.RESET_VECTOR), 0xffff)
end

function CPU:vsync()
    if self.ppu_sync then
        (self.ppu):sync(self.clk)
    end

    self.clk = self.clk - self.clk_frame
    self.clk_total = self.clk_total + self.clk_frame

    if self.clk_nmi ~= FOREVER_CLOCK then
        self.clk_nmi = self.clk_nmi - self.clk_frame
    end
    if self.clk_irq ~= FOREVER_CLOCK then
        self.clk_irq = self.clk_irq - self.clk_frame
        if self.clk_irq < 0 then
            self.clk_irq = 0
        end
    end
end

-------------------------------------------------------------------------------------------------------------------
-- interrupts

function CPU:clear_irq(line)
    local old_irq_flags = band(self.irq_flags, bor(CPU.IRQ_FRAME, CPU.IRQ_DMC))
    -- self.irq_flags = band(bxor(self.irq_flags, bxor(line, bor(bor(CPU.IRQ_EXT, CPU.IRQ_FRAME), CPU.IRQ_DMC))))
    self.irq_flags = band(self.irq_flags, bxor(line, bor(bor(CPU.IRQ_EXT, CPU.IRQ_FRAME), CPU.IRQ_DMC)))
    if self.irq_flags == 0 then
        self.clk_irq = FOREVER_CLOCK
    end
    return old_irq_flags
end

function CPU:next_interrupt_clock(clk)
    clk = clk + CLK[1] + CLK[1] / 2 -- interrupt edge
    if self.clk_target > clk then
        self.clk_target = clk
    end
    return clk
end

function CPU:do_irq(line, clk)
    self.irq_flags = bor(self.irq_flags, line)
    if self.clk_irq == FOREVER_CLOCK and self._p_i == 0 then
        self.clk_irq = self:next_interrupt_clock(clk)
    end
end

function CPU:do_nmi(clk)
    if self.clk_nmi == FOREVER_CLOCK then
        self.clk_nmi = self:next_interrupt_clock(clk)
    end
end

function CPU:do_isr(vector)
    if self.jammed then
        return
    end
    self:push16(self._pc)
    self:push8(self:flags_pack())
    self._p_i = 0x04
    self.clk = self.clk + CLK[7]
    local addr = vector == NMI_VECTOR and NMI_VECTOR or self:fetch_irq_isr_vector()
    self._pc = self:peek16(addr)
end

function CPU:fetch_irq_isr_vector()
    if self.clk >= self.clk_frame then
        self:fetch(0x3000)
    end
    if self.clk_nmi ~= FOREVER_CLOCK then
        if self.clk_nmi + CLK[2] <= self.clk then
            self.clk_nmi = FOREVER_CLOCK
            return NMI_VECTOR
        end
        self.clk_nmi = self.clk + 1
    end
    return IRQ_VECTOR
end

------------------------------------------------------------------------------------------------------------------------
-- instruction helpers

------ P regeister ------

function CPU:flags_pack()
    local nz = self._p_nz
    return bor(
        bor(
            bor(
                bor(
                    bor(bor(band(bor(rshift(nz, 1), nz), 0x80), (band(nz, 0xff) ~= 0 and 0 or 2)), self._p_c),
                    self._p_v ~= 0 and 0x40 or 0
                ),
                self._p_i
            ),
            self._p_d
        ),
        0x20
    )
end

function CPU:flags_unpack(f)
    self._p_nz = bor(band(bnot(f), 2), lshift(band(f, 0x80), 1))
    self._p_c = band(f, 0x01)
    self._p_v = band(f, 0x40)
    self._p_i = band(f, 0x04)
    self._p_d = band(f, 0x08)
end

------ branch helper ------
function CPU:branch_true()
    local offset = self:fetch(self._pc)
    local base = band(self._pc + 1, 0xffff)
    local target = band(base + (offset < 0x80 and offset or bor(offset, 0xff00)), 0xffff)

    -- A taken branch always performs a dummy read from the sequential PC.
    self:fetch(base)
    local page_crossed = band(base, 0xff00) ~= band(target, 0xff00)
    if page_crossed then
        -- On a page crossing, the extra read uses the old high byte and the
        -- target low byte before the corrected address is placed on the bus.
        self:fetch(bor(band(base, 0xff00), band(target, 0x00ff)))
    end

    self._pc = target
    self.clk = self.clk + (page_crossed and CLK[4] or CLK[3])
end

function CPU:branch_false()
    -- Even an untaken branch reads its signed displacement byte.
    self:fetch(self._pc)
    self._pc = band(self._pc + 1, 0xffff)
    self.clk = self.clk + CLK[2]
end

do
    local branch_table = {}
    branch_table[true] = CPU.branch_true
    branch_table[false] = CPU.branch_false
    function CPU:branch(cond)
        branch_table[cond](self)
        --[[
        if cond then
            local tmp = self._pc + 1
            local rel = self:fetch(self._pc)
            self._pc = band(tmp + (rel < 128 and rel or bor(rel, 0xff00)), 0xffff)
            self.clk = self.clk + (nthBitIsSetInt(tmp, 8) == nthBitIsSetInt(self._pc, 8) and CLK[3] or CLK[4])
        else
            self._pc = self._pc + 1
            self.clk = self.clk + CLK[2]
        end
        ]]
    end
end

--jit.off(CPU.branch)

------ storers ------
function CPU:store_mem()
    self:store(self.addr, self.data)
    self.clk = self.clk + CLK[1]
end

function CPU:store_zpg()
    self:store(self.addr, self.data)
end

------ stack management ------
function CPU:push8(data)
    local sp = self._sp
    self:store(0x0100 + sp, data)
    self._sp = band(sp - 1, 0xff)
end

function CPU:push16(data)
    data = band(data, 0xffff)
    self:push8(rshift(data, 8))
    self:push8(band(data, 0xff))
end

function CPU:pull8()
    self._sp = band(self._sp + 1, 0xff)
    return self:fetch(0x0100 + self._sp)
end

function CPU:pull16()
    local x = self:pull8()
    local b = self:pull8()
    return x + 256 * b
end

------------------------------------------------------------------------------------------------------------------------
-- addressing modes

-- immediate addressing (read only)
function CPU:imm(_read, _write)
    self.data = self:fetch(self._pc)
    self._pc = self._pc + 1
    self.clk = self.clk + CLK[2]
end

-- zero-page addressing
function CPU:zpg(read, write)
    self.addr = self:fetch(self._pc)
    self._pc = self._pc + 1
    self.clk = self.clk + CLK[3]

    self.data = read and self:fetch(self.addr) or self.data
    self.clk = self.clk + ((read and write) and CLK[2] or 0)
    --[[
        if read then
            self.data = self.ram[self.addr]
            --self.clk = self.clk + zpg_write_clk[write]
            --self.clk = self.clk + zpg_write_clk2[write and 2 or 1]
            self.clk = self.clk + (write and CLK[2] or 0)
            --[[
            if write then
                self.clk = self.clk + CLK[2]
            end
            --] ]
        end
        --]]
end

-- zero-page indexed addressing
function CPU:zpg_reg(indexed, read, write)
    self.addr = band(indexed + self:fetch(self._pc), 0xff)
    self._pc = self._pc + 1
    self.clk = self.clk + CLK[4]

    self.data = read and self:fetch(self.addr) or self.data
    self.clk = self.clk + ((read and write) and CLK[2] or 0)
    --[[
    if read then
        self.data = self.ram[self.addr]
        if write then
            self.clk = self.clk + CLK[2]
        end
    end
    --]]
end

function CPU:zpg_x(read, write)
    return self:zpg_reg(self._x, read, write)
end

function CPU:zpg_y(read, write)
    return self:zpg_reg(self._y, read, write)
end

-- absolute addressing
function CPU:abs(read, write)
    self.addr = self:peek16(self._pc)
    self._pc = self._pc + 2
    self.clk = self.clk + CLK[3]
    return self:read_write(read, write)
end

-- absolute indexed addressing
function CPU:abs_reg(indexed, read, write)
    local addr = self._pc + 1
    local i = indexed + self:fetch(self._pc)
    local base_high = self:fetch(addr)
    self.unstable_store_mask = band(base_high + 1, 0xff)
    self.unstable_store_page_crossed = band(i, 0x100) ~= 0
    self.addr = band(lshift(base_high, 8) + i, 0xffff)
    if write then
        addr = band(self.addr - band(i, 0x100), 0xffff)
        self:fetch(addr)
        self.clk = self.clk + CLK[4]
    else
        self.clk = self.clk + CLK[3]
        if band(i, 0x100) ~= 0 then
            addr = band(self.addr - 0x100, 0xffff) -- for inlining fetch
            self:fetch(addr)
            self.clk = self.clk + CLK[1]
        end
    end
    self:read_write(read, write)
    self._pc = self._pc + 2
end

function CPU:abs_x(read, write)
    return self:abs_reg(self._x, read, write)
end

function CPU:abs_y(read, write)
    return self:abs_reg(self._y, read, write)
end

-- indexed indirect addressing
function CPU:ind_x(read, write)
    local addr = self:fetch(self._pc) + self._x
    self._pc = self._pc + 1
    self.clk = self.clk + CLK[5]
    self.addr = bor(self:fetch(band(addr, 0xff)), lshift(self:fetch(band(addr + 1, 0xff)), 8))
    return self:read_write(read, write)
end

-- indirect indexed addressing
function CPU:ind_y(read, write)
    local addr = self:fetch(self._pc)
    self._pc = self._pc + 1
    local ram = self.ram
    local indexed = self:fetch(addr) + self._y
    local base_high = self:fetch(band(addr + 1, 0xff))
    self.unstable_store_mask = band(base_high + 1, 0xff)
    self.unstable_store_page_crossed = indexed > 0xff
    self.clk = self.clk + CLK[4]
    if write then
        self.clk = self.clk + CLK[1]
        self.addr = band(lshift(base_high, 8) + indexed, 0xffff)
        addr = band(self.addr - band(indexed, 0x100), 0xffff) -- wrong-page dummy read
        self:fetch(addr)
    else
        self.addr = band(lshift(base_high, 8) + indexed, 0xffff)
        if band(indexed, 0x100) ~= 0 then
            addr = band(self.addr - 0x100, 0xffff) -- for inlining fetch
            self:fetch(addr)
            self.clk = self.clk + CLK[1]
        end
    end
    return self:read_write(read, write)
end

function CPU:read_write(read, write)
    if read then
        --print(string.format("%04X",self.addr))
        self.data = self:fetch(self.addr)
        --print(self.clk)
        self.clk = self.clk + CLK[1]
        --print(self.clk)
        if write then
            self:store(self.addr, self.data)
            --print(self.clk)
            self.clk = self.clk + CLK[1]
            --print(self.clk)
        end
    end
end

--jit.off(CPU.read_write)

--------------------------------------------------------------------------------------------------------------------
-- instructions

-- load instructions
function CPU:_lda()
    self._p_nz = self.data
    self._a = self.data
end

function CPU:_ldx()
    self._p_nz = self.data
    self._x = self.data
end

function CPU:_ldy()
    self._y = self.data
    self._p_nz = self.data
end

-- store instructions
function CPU:_sta()
    self.data = self._a
end

function CPU:_stx()
    self.data = self._x
end

function CPU:_sty()
    self.data = self._y
end

-- transfer instructions
function CPU:_tax()
    if not self._cycle_mode then self.clk = self.clk + CLK[2] end
    local a = self._a
    self._x = a
    self._p_nz = a
end

function CPU:_tay()
    if not self._cycle_mode then self.clk = self.clk + CLK[2] end
    local a = self._a
    self._y = a
    self._p_nz = a
end

function CPU:_txa()
    if not self._cycle_mode then self.clk = self.clk + CLK[2] end
    local x = self._x
    self._a = x
    self._p_nz = x
end

function CPU:_tya()
    if not self._cycle_mode then self.clk = self.clk + CLK[2] end
    local y = self._y
    self._a = y
    self._p_nz = y
end

-- flow control instructions
function CPU:_jmp_a()
    self._pc = self:peek16(self._pc)
    self.clk = self.clk + CLK[3]
end

function CPU:_jmp_i()
    local pos = self:peek16(self._pc)
    local low = self:fetch(pos)
    pos = bor(band(pos, 0xff00), band(pos + 1, 0x00ff))
    local high = self:fetch(pos)
    self._pc = high * 256 + low
    self.clk = self.clk + CLK[5]
end

function CPU:_jsr()
    -- 6502 JSR is not a normal absolute-address fetch: the low target byte
    -- is fetched first, then the stack is dummy-read, the return address is
    -- pushed high/low, and only then is the high target byte fetched.
    local low = self:fetch(self._pc)
    self._pc = band(self._pc + 1, 0xffff)
    self:fetch(0x0100 + self._sp) -- internal stack-page dummy read
    self:push16(self._pc) -- address of the high operand, as required by RTS
    local high = self:fetch(self._pc)
    self._pc = band(low + lshift(high, 8), 0xffff)
    self.clk = self.clk + CLK[6]
end

function CPU:_rts()
    self:fetch(0x0100 + self._sp)
    local low = self:pull8()
    local high = self:pull8()
    local return_addr = low + lshift(high, 8)
    self:fetch(return_addr)
    self._pc = band(return_addr + 1, 0xffff)
    self.clk = self.clk + CLK[6]
end

function CPU:_rti()
    self:fetch(0x0100 + self._sp)
    local packed = self:pull8()
    local low = self:pull8()
    local high = self:pull8()
    self._pc = low + lshift(high, 8)
    self:flags_unpack(packed)
    if self.irq_flags == 0 or self._p_i ~= 0 then
        self.clk_irq = FOREVER_CLOCK
    else
        self.clk_target = 0
        self.clk_irq = 0
    end
    self.clk = self.clk + CLK[6]
end

function CPU:_bne()
    return self:branch(band(self._p_nz, 0xff) ~= 0)
end

function CPU:_beq()
    return self:branch(band(self._p_nz, 0xff) == 0)
end

function CPU:_bmi()
    return self:branch(band(self._p_nz, 0x180) ~= 0)
end

function CPU:_bpl()
    return self:branch(band(self._p_nz, 0x180) == 0)
end

function CPU:_bcs()
    return self:branch(self._p_c ~= 0)
end

function CPU:_bcc()
    return self:branch(self._p_c == 0)
end

function CPU:_bvs()
    return self:branch(self._p_v ~= 0)
end

function CPU:_bvc()
    return self:branch(self._p_v == 0)
end

-- math operations
function CPU:_adc()
    local tmp = self._a + self.data + self._p_c
    self._p_v = band(bnot(bxor(self._a, self.data)), bxor(self._a, tmp), 0x80)
    self._a = band(tmp, 0xff)
    self._p_nz = self._a
    self._p_c = nthBitIsSetInt(tmp, 8)
end

function CPU:_sbc()
    local data = bxor(self.data, 0xff)
    local tmp = self._a + data + self._p_c
    self._p_v = band(bnot(bxor(self._a, data)), bxor(self._a, tmp), 0x80)
    self._a = band(tmp, 0xff)
    self._p_nz = self._a
    self._p_c = nthBitIsSetInt(tmp, 8)
end

-- logical operations
function CPU:_and()
    self._a = band(self._a, self.data)
    self._p_nz = self._a
end

function CPU:_ora()
    self._a = bor(self._a, self.data)
    self._p_nz = self._a
end

function CPU:_eor()
    self._a = bxor(self._a, self.data)
    self._p_nz = self._a
end

function CPU:_bit()
    self._p_nz = bor(band(self.data, self._a) ~= 0 and 1 or 0, lshift(band(self.data, 0x80), 1))
    self._p_v = band(self.data, 0x40)
end

function CPU:_cmp()
    local data = self._a - self.data
    self._p_nz = band(data, 0xff)
    self._p_c = 1 - nthBitIsSetInt(data, 8)
end

function CPU:_cpx()
    local data = self._x - self.data
    self._p_nz = band(data, 0xff)
    self._p_c = 1 - nthBitIsSetInt(data, 8)
end

function CPU:_cpy()
    local data = self._y - self.data
    self._p_nz = band(data, 0xff)
    self._p_c = 1 - nthBitIsSetInt(data, 8)
end

-- shift operations
function CPU:_asl()
    self._p_c = rshift(self.data, 7)
    self._p_nz = band(lshift(self.data, 1), 0xff)
    self.data = self._p_nz
end

function CPU:_lsr()
    self._p_c = band(self.data, 1)
    self._p_nz = rshift(self.data, 1)
    self.data = self._p_nz
end

function CPU:_rol()
    self._p_nz = bor(band(lshift(self.data, 1), 0xff), self._p_c)
    self._p_c = rshift(self.data, 7)
    self.data = self._p_nz
end

function CPU:_ror()
    self._p_nz = bor(rshift(self.data, 1), lshift(self._p_c, 7))
    self._p_c = band(self.data, 1)
    self.data = self._p_nz
end

-- increment and decrement operations
function CPU:_dec()
    self._p_nz = band(self.data - 1, 0xff)
    self.data = self._p_nz
end

function CPU:_inc()
    self._p_nz = band(self.data + 1, 0xff)
    self.data = self._p_nz
end

function CPU:_dex()
    if not self._cycle_mode then self.clk = self.clk + CLK[2] end
    local x = band(self._x - 1, 0xff)
    self.data = x
    self._p_nz = x
    self._x = x
end

function CPU:_dey()
    if not self._cycle_mode then self.clk = self.clk + CLK[2] end
    self._y = band(self._y - 1, 0xff)
    self.data = self._y
    self._p_nz = self._y
end

function CPU:_inx()
    if not self._cycle_mode then self.clk = self.clk + CLK[2] end
    self._x = band(self._x + 1, 0xff)
    self.data = self._x
    self._p_nz = self._x
end

function CPU:_iny()
    if not self._cycle_mode then self.clk = self.clk + CLK[2] end
    self._y = band(self._y + 1, 0xff)
    self.data = self._y
    self._p_nz = self._y
end

-- flags instructions
function CPU:_clc()
    if not self._cycle_mode then self.clk = self.clk + CLK[2] end
    self._p_c = 0
end

function CPU:_sec()
    if not self._cycle_mode then self.clk = self.clk + CLK[2] end
    self._p_c = 1
end

function CPU:_cld()
    if not self._cycle_mode then self.clk = self.clk + CLK[2] end
    self._p_d = 0
end

function CPU:_sed()
    if not self._cycle_mode then self.clk = self.clk + CLK[2] end
    self._p_d = 8
end

function CPU:_clv()
    if not self._cycle_mode then self.clk = self.clk + CLK[2] end
    self._p_v = 0
end

function CPU:_sei()
    if not self._cycle_mode then self.clk = self.clk + CLK[2] end
    self._p_i = 0x04
    -- Setting I masks IRQs; it must never synchronously enter the IRQ
    -- handler from inside SEI. Any previously scheduled IRQ edge is canceled.
    self.clk_irq = FOREVER_CLOCK
end

function CPU:_cli()
    if not self._cycle_mode then self.clk = self.clk + CLK[2] end
    if self._p_i ~= 0 then
        self._p_i = 0
        if self.irq_flags ~= 0 then
            local clk = self.clk + 1
            self.clk_irq = clk
            if self.clk_target > clk then
                self.clk_target = clk
            end
        end
    end
end

-- stack operations
function CPU:_pha()
    self.clk = self.clk + CLK[3]
    return self:push8(self._a)
end

function CPU:_php()
    self.clk = self.clk + CLK[3]
    local data = bor(self:flags_pack(), 0x10)
    return self:push8(data)
end

function CPU:_pla()
    self:fetch(0x0100 + self._sp)
    self.clk = self.clk + CLK[4]
    self._a = self:pull8()
    self._p_nz = self._a
end

function CPU:_plp()
    self:fetch(0x0100 + self._sp)
    self.clk = self.clk + CLK[4]
    local i = self._p_i
    self:flags_unpack(self:pull8())
    if self.irq_flags ~= 0 then
        if i > self._p_i then
            local clk = self.clk + 1
            self.clk_irq = clk
            if self.clk_target > clk then
                self.clk_target = clk
            end
        elseif i < self._p_i then
            -- PLP changed I from clear to set: mask and cancel a pending IRQ.
            self.clk_irq = FOREVER_CLOCK
        end
    end
end

function CPU:_tsx()
    if not self._cycle_mode then self.clk = self.clk + CLK[2] end
    self._p_nz = self._sp
    self._x = self._sp
end

function CPU:_txs()
    if not self._cycle_mode then self.clk = self.clk + CLK[2] end
    self._sp = self._x
end

-- undocumented instructions, rarely used
function CPU:_anc()
    self._a = band(self._a, self.data)
    self._p_nz = self._a
    self._p_c = rshift(self._p_nz, 7)
end

function CPU:_ane()
    self._a = band(band(bor(self._a, 0xee), self._x), self.data)
    self._p_nz = self._a
end

function CPU:_arr()
    self._a = bor(rshift(band(self.data, self._a), 1), lshift(self._p_c, 7))
    self._p_nz = self._a
    self._p_c = nthBitIsSetInt(self._a, 6)
    self._p_v = bxor(nthBitIsSetInt(self._a, 6), nthBitIsSetInt(self._a, 5))
end

function CPU:_asr()
    self._p_c = band(band(self.data, self._a), 0x1)
    self._a = rshift(band(self.data, self._a), 1)
    self._p_nz = self._a
end

function CPU:_dcp()
    self.data = band(self.data - 1, 0xff)
    return self:_cmp()
end

function CPU:_isb()
    self.data = band(self.data + 1, 0xff)
    return self:_sbc()
end

function CPU:_las()
    self._sp = band(self._sp, self.data)
    self._x = self._sp
    self._p_nz = self._x
    self._a = self._x
end

function CPU:_lax()
    self._x = self.data
    self._p_nz = self._x
    self._a = self._x
end

function CPU:_lxa()
    self._x = self.data
    self._p_nz = self._x
    self._a = self._x
end

function CPU:_rla()
    local c = self._p_c
    self._p_c = rshift(self.data, 7)
    self.data = bor(band(lshift(self.data, 1), 0xff), c)
    self._a = band(self._a, self.data)
    self._p_nz = self._a
end

function CPU:_rra()
    local c = lshift(self._p_c, 7)
    self._p_c = band(self.data, 1)
    self.data = bor(rshift(self.data, 1), c)
    return self:_adc()
end

function CPU:_sax()
    self.data = band(self._a, self._x)
end

function CPU:_sbx()
    self.data = band(self._a, self._x) - self.data
    self._p_c = band(self.data, 0xffff) <= 0xff and 1 or 0
    self._x = band(self.data, 0xff)
    self._p_nz = self._x
end

-- AHX/SHX/SHY/TAS mask their data with the unindexed base high byte + 1.
-- On a page crossing, the data byte also corrupts the effective high address.
function CPU:unstable_store(value)
    self.data = band(value, self.unstable_store_mask or 0xff)
    if self.unstable_store_page_crossed then
        self.addr = bor(lshift(self.data, 8), band(self.addr, 0xff))
    end
end

function CPU:_sha()
    self:unstable_store(band(self._a, self._x))
end

function CPU:_shs()
    self._sp = band(self._a, self._x)
    self:unstable_store(self._sp)
end

function CPU:_shx()
    self:unstable_store(self._x)
end

function CPU:_shy()
    self:unstable_store(self._y)
end

function CPU:_slo()
    self._p_c = rshift(self.data, 7)
    self.data = band(lshift(self.data, 1), 0xff)
    self._a = bor(self.data, self._a)
    self._p_nz = self._a
end

function CPU:_sre()
    self._p_c = band(self.data, 1)
    self.data = rshift(self.data, 1)
    self._a = bxor(self._a, self.data)
    self._p_nz = self._a
end

-- nops
function CPU:_nop()
end

-- interrupts
function CPU:_brk()
    self:fetch(self._pc)
    self._pc = band(self._pc + 1, 0xffff)
    local data = self._pc
    self:push16(data)
    data = bor(self:flags_pack(), 0x10)
    self:push8(data)
    self._p_i = 0x04
    self.clk_irq = FOREVER_CLOCK
    self.clk = self.clk + CLK[7]
    local addr = self:fetch_irq_isr_vector() -- for inlining peek16
    self._pc = self:peek16(addr)
end

function CPU:_jam()
    self._pc = band((self._pc - 1), 0xffff)
    self.clk = self.clk + CLK[2]
    if not self.jammed then
        self.jammed = true
        -- interrupt reset
        self.clk_nmi = FOREVER_CLOCK
        self.clk_irq = FOREVER_CLOCK
        self.irq_flags = 0
    end
end

--------------------------------------------------------------------------------------------------------------------
-- default core
function CPU:printState()
    --[
    local ppuclk = 0
    if self.ppu then
        ppuclk = self.ppu.hclk
    end
    UTILS.print(
        string.format(
            "PC:%04X OP:%02X %02X %02X %s %04X %02X \t A:%02X X:%02X Y:%02X P:%02X SP:%02X CYC:%3d",
            self._pc,
            self.opcode or 0,
            self:fetch(self._pc + 1) or -1,
            self:fetch(self._pc + 2) or -1,
            table.concat(CPU.DISPATCH_NAMES[self.opcode] or {}, " "),
            self.data,
            self.addr,
            self._a,
            self._x,
            self._y,
            self:flags_pack(),
            self._sp,
            self.clk / 4 % 341
        --,tostring(ppuclk)
        )
    )
    --]]
    --[[
    print(
        string.format(
            "PC:%04X OP:%02X %02X %02X %s %04X %02X \t A:%02X X:%02X Y:%02X P:%02X SP:%02X CYC:%3d %d %d %d",
            self._pc,
            self.opcode or 0,
            doFetch and self:fetch(self._pc + 1) or -1,
            doFetch and self:fetch(self._pc + 2) or -1,
            table.concat(CPU.DISPATCH_NAMES[self.opcode] or {}, " "),
            self.data,
            self.addr,
            self._a,
            self._x,
            self._y,
            self:flags_pack(),
            self._sp,
            self.clk / 4 % 341,
            self.clk,
            self.clk_target,
            self.clk_frame
        )
    )
    --]]
end

function CPU:r_op(instr, mode)
    mode(self, true, false)
    instr(self)
end

function CPU:w_op(instr, mode, store)
    mode(self, false, true)
    instr(self)
    store(self)
end

function CPU:rw_op(instr, mode, store)
    mode(self, true, true)
    instr(self)
    store(self)
end

function CPU:a_op(instr)
    if not self._cycle_mode then self.clk = self.clk + CLK[2] end
    self.data = self._a
    instr(self)
    self._a = self.data
end

function CPU:no_op(_instr, ops, ticks)
    -- Undocumented NOPs still perform the operand and effective-address
    -- reads of their addressing mode. Skipping bytes and adding aggregate
    -- clocks gives the right PC/timing but misses memory-mapped side effects
    -- and leaves the CPU data bus holding the wrong value.
    if ops == 1 then
        local address = self:fetch(self._pc)
        self._pc = band(self._pc + 1, 0xffff)

        if ticks == 3 then
            -- Zero-page NOP: opcode, operand, effective-address read.
            self:fetch(address)
        elseif ticks == 4 then
            -- Zero-page,X NOP: the unindexed zero-page address is read
            -- during the indexing cycle, followed by the indexed address.
            self:fetch(address)
            self:fetch(band(address + self._x, 0xff))
        end
    elseif ops == 2 then
        -- Absolute NOP: fetch both operand bytes, then read the target.
        local low = self:fetch(self._pc)
        local high = self:fetch(band(self._pc + 1, 0xffff))
        self._pc = band(self._pc + 2, 0xffff)
        self:fetch(low + lshift(high, 8))
    end

    if not self._cycle_mode then
        self.clk = self.clk + ticks * CPU.RP2A03_CC
    end
end

function CPU:do_clock()
    local ticks = self.apu:do_clock()
    local clock = math.min(ticks, self.clk_frame)
    if self.clk < self.clk_nmi then
        clock = math.min(clock, self.clk_nmi)
        if self.clk < self.clk_irq then
            clock = math.min(clock, self.clk_irq)
        else
            self.clk_irq = FOREVER_CLOCK
            self:do_isr(IRQ_VECTOR)
        end
    else
        self.clk_nmi = FOREVER_CLOCK
        self.clk_irq = FOREVER_CLOCK
        self:do_isr(NMI_VECTOR)
    end
    self.clk_target = clock
end

function CPU:_dbgPrintState() end

-- Implied and accumulator instructions perform a real read from the next PC
-- address during cycle two. This makes memory-mapped side effects and the
-- internal CPU data bus observe the dummy read.
CPU.IMPLIED_DUMMY_READ = {}
for _, opcode in ipairs({
    0x0a, 0x1a, 0x2a, 0x3a, 0x4a, 0x5a, 0x6a, 0x7a,
    0x8a, 0x9a, 0xaa, 0xa8, 0xba, 0x98,
    0xca, 0x88, 0xe8, 0xc8,
    0x18, 0x38, 0x58, 0x78, 0xb8, 0xd8, 0xf8,
    0x48, 0x08, 0x68, 0x28, 0x60, 0x40,
    0x1a, 0x3a, 0x5a, 0x7a, 0xda, 0xea, 0xfa,
    0x02, 0x12, 0x22, 0x32, 0x42, 0x52,
    0x62, 0x72, 0x92, 0xb2, 0xd2, 0xf2
}) do CPU.IMPLIED_DUMMY_READ[opcode] = true end

function CPU:_run_once()
    -- A 2A03 JAM/KIL opcode halts CPU instruction execution until reset.
    if self.jammed then
        self.clk = self.clk_target
        return
    end

    -- This core currently executes most instructions through its established
    -- instruction helpers, which own their aggregate timing and bus accesses.
    -- Do not dispatch from self.opcode before fetching it: that value is nil
    -- after reset and was the source of the operationData/CYCLE_* crashes.
    self._bus_cycle_clock = self.clk
    local opcode_addr = self._pc
    local opcode = self:fetch(opcode_addr)
    self.opcode = opcode
    self._pc = band(opcode_addr + 1, 0xffff)

    if CPU.IMPLIED_DUMMY_READ[opcode] then
        self:fetch(self._pc)
    end

    local operationData = DISPATCH[opcode]
    if not operationData then
        self._bus_cycle_clock = nil
        error(string.format("Unimplemented 2A03 opcode $%02X at $%04X",
            opcode, opcode_addr), 2)
    end

    -- Dispatch entries contain resolved function references, avoiding a
    -- string-keyed CPU table lookup for every emulated instruction.
    local operation = operationData[1]
    operation(self, operationData[2], operationData[3], operationData[4], operationData[5])

    -- OAM DMA requests are latched by writes to $4014 and begin only after
    -- the current instruction has completed. This is essential for RMW
    -- instructions, which write the old value and then the incremented value.
    if self.ppu and self.ppu.run_pending_oam_dma then
        self.ppu:run_pending_oam_dma()
    end

    self._pc = band(self._pc, 0xffff)
    self._bus_cycle_clock = nil
end

function CPU:_run_once_dbg()
    if self.jammed then
        self.clk = self.clk_target
        return
    end
    -- "we have breakpoints at home"
    -- "breakpoints at home:"
    local breakpoint = 0xE144
    if self._pc == breakpoint then
        asd = asd
    end

    self.opcode = self:fetch(self._pc)
    self.dbgPrintState()
    self._pc = band(self._pc + 1, 0xffff)
    if CPU.IMPLIED_DUMMY_READ[self.opcode] then self:fetch(self._pc) end

    local operationData = DISPATCH[self.opcode]
    local operation = operationData[1]
    operation(self, operationData[2], operationData[3], operationData[4], operationData[5])
    if self.ppu and self.ppu.run_pending_oam_dma then
        self.ppu:run_pending_oam_dma()
    end
    self._pc = band(self._pc, 0xffff)
    --self[operationData[1]](self, operationData[2], operationData[3], operationData[4])
end

function CPU:_run_once_ppu_sync()
    -- Keep debug dispatch and PPU synchronization composable per instance.
    local run_once = self._debug_enabled and self._run_once_dbg or self._run_once
    run_once(self)
    self.ppu:sync(self.clk)
end

CPU.run_once = CPU._run_once

function CPU:run()
    local debug_enabled = self.conf.loglevel >= 3 or not not self.dbgPrint
    self._debug_enabled = debug_enabled
    if debug_enabled then
        self.dbgPrintState = function()
            self:printState()
        end
    else
        self.dbgPrintState = self._dbgPrintState
    end

    -- Select the complete execution path for this CPU instance. Avoid the
    -- previous shared class flag, which let one NES instance affect another.
    if self.ppu_sync then
        self.run_once = self._run_once_ppu_sync
    else
        self.run_once = debug_enabled and self._run_once_dbg or self._run_once
    end

    -- The selected instruction runner is stable for the duration of this
    -- frame. Hoist it out of the per-instruction loop.
    local run_once = self.run_once

    self:do_clock()
    repeat
        --prof.push("inner_loop")
        repeat
            run_once(self)
        until not (self.clk < self.clk_target)
        self:do_clock()
        --prof.pop("inner_loop")
    until not (self.clk < self.clk_frame)
end

CPU.ADDRESSING_MODES = {
    ctl = { "imm", "zpg", "imm", "abs", UNDEFINED, "zpg_x", UNDEFINED, "abs_x" },
    rmw = { "imm", "zpg", "imm", "abs", UNDEFINED, "zpg_y", UNDEFINED, "abs_y" },
    alu = { "ind_x", "zpg", "imm", "abs", "ind_y", "zpg_x", "abs_y", "abs_x" },
    uno = { "ind_x", "zpg", "imm", "abs", "ind_y", "zpg_y", "abs_y", "abs_y" }
}
CPU.DISPATCH = {}
CPU.DISPATCH_NAMES = {}
DISPATCH = CPU.DISPATCH

-- add an op/instruction
-- opcodes is a table or a single intruction code
-- args is a table of strings or a string of the form {kind,funcName,addrmode} or funcName
local function op(opcodes, args)
    for _, opcode in ipairs(opcodes) do
        local send_args
        if type(args) == "table" then
            if (args[1] == "r_op" or args[1] == "w_op" or args[1] == "rw_op") then
                local kind, ope, addrmode = args[1], args[2], args[3]
                addrmode = CPU.ADDRESSING_MODES[addrmode][band(rshift(opcode, 2), 7) + 1]
                send_args = { kind, ope, addrmode }
                if kind ~= "r_op" then
                    send_args[#send_args + 1] = (addrmode:sub(1, 3) == "zpg" and "store_zpg" or "store_mem")
                end
            else
                -- Do not mutate the shared opcode template while resolving
                -- names to functions; several opcode groups reuse one table.
                send_args = {}
                for i = 1, #args do
                    send_args[i] = args[i]
                end
            end
        else
            send_args = { args }
        end
        -- Keep readable opcode names separately for debugger output, while
        -- the hot execution table stores direct function references.
        local names = {}
        for i = 1, #send_args do
            local value = send_args[i]
            names[i] = value
            if type(value) == "string" then
                local fn = CPU[value]
                assert(type(fn) == "function", "Invalid CPU dispatch function: " .. value)
                send_args[i] = fn
            end
        end
        DISPATCH[opcode] = send_args
        CPU.DISPATCH_NAMES[opcode] = names
    end
end

-- load instructions
op({ 0xa9, 0xa5, 0xb5, 0xad, 0xbd, 0xb9, 0xa1, 0xb1 }, { "r_op", "_lda", "alu" })
op({ 0xa2, 0xa6, 0xb6, 0xae, 0xbe }, { "r_op", "_ldx", "rmw" })
op({ 0xa0, 0xa4, 0xb4, 0xac, 0xbc }, { "r_op", "_ldy", "ctl" })

-- store instructions
op({ 0x85, 0x95, 0x8d, 0x9d, 0x99, 0x81, 0x91 }, { "w_op", "_sta", "alu" })
op({ 0x86, 0x96, 0x8e }, { "w_op", "_stx", "rmw" })
op({ 0x84, 0x94, 0x8c }, { "w_op", "_sty", "ctl" })

-- transfer instructions
op({ 0xaa }, "_tax")
op({ 0xa8 }, "_tay")
op({ 0x8a }, "_txa")
op({ 0x98 }, "_tya")
-- flow control instructions
op({ 0x4c }, "_jmp_a")
op({ 0x6c }, "_jmp_i")
op({ 0x20 }, "_jsr")
op({ 0x60 }, "_rts")
op({ 0x40 }, "_rti")
op({ 0xd0 }, "_bne")
op({ 0xf0 }, "_beq")
op({ 0x30 }, "_bmi")
op({ 0x10 }, "_bpl")
op({ 0xb0 }, "_bcs")
op({ 0x90 }, "_bcc")
op({ 0x70 }, "_bvs")
op({ 0x50 }, "_bvc")

-- math operations
op({ 0x69, 0x65, 0x75, 0x6d, 0x7d, 0x79, 0x61, 0x71 }, { "r_op", "_adc", "alu" })
op({ 0xe9, 0xeb, 0xe5, 0xf5, 0xed, 0xfd, 0xf9, 0xe1, 0xf1 }, { "r_op", "_sbc", "alu" })

-- logical operations
op({ 0x29, 0x25, 0x35, 0x2d, 0x3d, 0x39, 0x21, 0x31 }, { "r_op", "_and", "alu" })
op({ 0x09, 0x05, 0x15, 0x0d, 0x1d, 0x19, 0x01, 0x11 }, { "r_op", "_ora", "alu" })
op({ 0x49, 0x45, 0x55, 0x4d, 0x5d, 0x59, 0x41, 0x51 }, { "r_op", "_eor", "alu" })
op({ 0x24, 0x2c }, { "r_op", "_bit", "alu" })
op({ 0xc9, 0xc5, 0xd5, 0xcd, 0xdd, 0xd9, 0xc1, 0xd1 }, { "r_op", "_cmp", "alu" })
op({ 0xe0, 0xe4, 0xec }, { "r_op", "_cpx", "rmw" })
op({ 0xc0, 0xc4, 0xcc }, { "r_op", "_cpy", "rmw" })

-- shift operations
op({ 0x0a }, { "a_op", "_asl" })
op({ 0x06, 0x16, 0x0e, 0x1e }, { "rw_op", "_asl", "alu" })
op({ 0x4a }, { "a_op", "_lsr" })
op({ 0x46, 0x56, 0x4e, 0x5e }, { "rw_op", "_lsr", "alu" })
op({ 0x2a }, { "a_op", "_rol" })
op({ 0x26, 0x36, 0x2e, 0x3e }, { "rw_op", "_rol", "alu" })
op({ 0x6a }, { "a_op", "_ror" })
op({ 0x66, 0x76, 0x6e, 0x7e }, { "rw_op", "_ror", "alu" })

-- increment and decrement operations
op({ 0xc6, 0xd6, 0xce, 0xde }, { "rw_op", "_dec", "alu" })
op({ 0xe6, 0xf6, 0xee, 0xfe }, { "rw_op", "_inc", "alu" })
op({ 0xca }, "_dex")
op({ 0x88 }, "_dey")
op({ 0xe8 }, "_inx")
op({ 0xc8 }, "_iny")

-- flags instructions
op({ 0x18 }, "_clc")
op({ 0x38 }, "_sec")
op({ 0xd8 }, "_cld")
op({ 0xf8 }, "_sed")
op({ 0x58 }, "_cli")
op({ 0x78 }, "_sei")
op({ 0xb8 }, "_clv")

-- stack operations
op({ 0x48 }, "_pha")
op({ 0x08 }, "_php")
op({ 0x68 }, "_pla")
op({ 0x28 }, "_plp")
op({ 0xba }, "_tsx")
op({ 0x9a }, "_txs")

-- undocumented instructions, rarely used
op({ 0x0b, 0x2b }, { "r_op", "_anc", "uno" })
op({ 0x8b }, { "r_op", "_ane", "uno" })
op({ 0x6b }, { "r_op", "_arr", "uno" })
op({ 0x4b }, { "r_op", "_asr", "uno" })
op({ 0xc7, 0xd7, 0xc3, 0xd3, 0xcf, 0xdf, 0xdb }, { "rw_op", "_dcp", "alu" })
op({ 0xe7, 0xf7, 0xef, 0xff, 0xfb, 0xe3, 0xf3 }, { "rw_op", "_isb", "alu" })
op({ 0xbb }, { "r_op", "_las", "uno" })
op({ 0xa7, 0xb7, 0xaf, 0xbf, 0xa3, 0xb3 }, { "r_op", "_lax", "uno" })
op({ 0xab }, { "r_op", "_lxa", "uno" })
op({ 0x27, 0x37, 0x2f, 0x3f, 0x3b, 0x23, 0x33 }, { "rw_op", "_rla", "alu" })
op({ 0x67, 0x77, 0x6f, 0x7f, 0x7b, 0x63, 0x73 }, { "rw_op", "_rra", "alu" })
op({ 0x87, 0x97, 0x8f, 0x83 }, { "w_op", "_sax", "uno" })
op({ 0xcb }, { "r_op", "_sbx", "uno" })
op({ 0x9f, 0x93 }, { "w_op", "_sha", "uno" })
op({ 0x9b }, { "w_op", "_shs", "uno" })
op({ 0x9e }, { "w_op", "_shx", "rmw" })
op({ 0x9c }, { "w_op", "_shy", "ctl" })
op({ 0x07, 0x17, 0x0f, 0x1f, 0x1b, 0x03, 0x13 }, { "rw_op", "_slo", "alu" })
op({ 0x47, 0x57, 0x4f, 0x5f, 0x5b, 0x43, 0x53 }, { "rw_op", "_sre", "alu" })

-- nops
op({ 0x1a, 0x3a, 0x5a, 0x7a, 0xda, 0xea, 0xfa }, { "no_op", "_nop", 0, 2 })
op({ 0x80, 0x82, 0x89, 0xc2, 0xe2 }, { "no_op", "_nop", 1, 2 })
op({ 0x04, 0x44, 0x64 }, { "no_op", "_nop", 1, 3 })
op({ 0x14, 0x34, 0x54, 0x74, 0xd4, 0xf4 }, { "no_op", "_nop", 1, 4 })
op({ 0x0c }, { "no_op", "_nop", 2, 4 })
op({ 0x1c, 0x3c, 0x5c, 0x7c, 0xdc, 0xfc }, { "r_op", "_nop", "ctl" })
op({ 0x00 }, "_brk")
op({ 0x02, 0x12, 0x22, 0x32, 0x42, 0x52, 0x62, 0x72, 0x92, 0xb2, 0xd2, 0xf2 }, "_jam")
--[[
  --This aims to "cache" unpack (Maybe also "cache" self and op indexing?)
CPU.DISPATCHER = {}
for k, v in pairs(CPU.DISPATCH) do
  local op = v[1]
  local cacheF
  if #v == 2 then
    local a = unpack(v, 2)
    cacheF = function(self)
      self[op](self, a)
    end
  elseif #v == 1 then
    cacheF = function(self)
      self[op](self)
    end
  elseif #v == 3 then
    local a, b = unpack(v, 2)
    cacheF = function(self)
      self[op](self, a, b)
    end
  elseif #v == 4 then
    local a, b, c = unpack(v, 2)
    cacheF = function(self)
      self[op](self, a, b, c)
    end
  elseif #v == 5 then
    local a, b, c, d = unpack(v, 2)
    cacheF = function(self)
      self[op](self, a, b, c, d)
    end
  end
  CPU.DISPATCHER[k] = cacheF
end
]]
return CPU
