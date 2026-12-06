-- Accuracy Coin regression coverage for every undocumented NOP addressing mode.
-- Run from the repository root with: luajit tests/test_accuracy_coin_nop.lua

bit = require("bit")
dofile("utils.lua")
dofile("cpu.lua")

local function eq(actual, expected, label)
    assert(actual == expected, string.format("%s: expected %s, got %s",
        label, tostring(expected), tostring(actual)))
end

local function run_case(opcode, bytes, expected_reads, expected_pc, expected_cycles, x)
    local cpu = CPU:new({ loglevel = 0 })
    local reads = {}
    local memory = {}
    for i = 1, #bytes do memory[0x8000 + i - 1] = bytes[i] end
    for address, value in pairs(memory) do
        local mapped_address, mapped_value = address, value
        cpu:add_mappings(mapped_address, function()
            reads[#reads + 1] = mapped_address
            return mapped_value
        end, CPU.UNDEFINED)
    end
    for _, address in ipairs(expected_reads) do
        if memory[address] == nil then
            local mapped_address = address
            cpu:add_mappings(mapped_address, function()
                reads[#reads + 1] = mapped_address
                return 0x5a
            end, CPU.UNDEFINED)
        end
    end

    cpu._pc = 0x8000
    cpu._x = x or 0
    cpu.clk = 0
    cpu:run_once()

    local actual = {}
    for i = 1, #reads do actual[i] = string.format("%04X", reads[i]) end
    local expected = {}
    for i = 1, #expected_reads do expected[i] = string.format("%04X", expected_reads[i]) end
    eq(table.concat(actual, ","), table.concat(expected, ","), string.format("$%02X bus reads", opcode))
    eq(cpu._pc, expected_pc, string.format("$%02X PC", opcode))
    eq(cpu.clk, expected_cycles * CPU.RP2A03_CC, string.format("$%02X cycles", opcode))
end

-- Implied NOPs: opcode fetch plus the second-cycle dummy read at PC.
for _, opcode in ipairs({0x1a,0x3a,0x5a,0x7a,0xda,0xea,0xfa}) do
    run_case(opcode, {opcode,0x5a}, {0x8000,0x8001}, 0x8001, 2)
end

-- Immediate NOPs fetch and consume the operand.
for _, opcode in ipairs({0x80,0x82,0x89,0xc2,0xe2}) do
    run_case(opcode, {opcode,0x5a}, {0x8000,0x8001}, 0x8002, 2)
end

-- Zero-page NOPs read the addressed byte after fetching the operand.
for _, opcode in ipairs({0x04,0x44,0x64}) do
    run_case(opcode, {opcode,0x10}, {0x8000,0x8001,0x0010}, 0x8002, 3)
end

-- Zero-page,X NOPs perform the unindexed dummy read and indexed read.
for _, opcode in ipairs({0x14,0x34,0x54,0x74,0xd4,0xf4}) do
    run_case(opcode, {opcode,0x10}, {0x8000,0x8001,0x0010,0x0013}, 0x8002, 4, 3)
end

-- Absolute NOP fetches both address bytes and reads the target.
run_case(0x0c, {0x0c,0x34,0x12}, {0x8000,0x8001,0x8002,0x1234}, 0x8003, 4)

-- Absolute,X NOPs read the target, including the wrong-page dummy read
-- when indexing crosses a page boundary.
for _, opcode in ipairs({0x1c,0x3c,0x5c,0x7c,0xdc,0xfc}) do
    run_case(opcode, {opcode,0xff,0x20}, {0x8000,0x8001,0x8002,0x2000,0x2100}, 0x8003, 5, 1)
end

print("Accuracy Coin NOP bus-cycle tests passed")
