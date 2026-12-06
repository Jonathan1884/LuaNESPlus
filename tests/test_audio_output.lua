-- SDL frontend audio conversion regression tests.
-- Run with LuaJIT from the repository root: luajit tests/test_audio_output.lua
local ffi=require("ffi")
local Emulator=require("app.emulator")
local state={}
local bytes=Emulator.audio_to_f32({0.25,0.25,0.25},state,1)
assert(#bytes==12,"three samples must produce three float32 values")
local values=ffi.new("float[3]")
ffi.copy(values,bytes,#bytes)
assert(math.abs(tonumber(values[0])-0.5)<1e-6,"first sample is amplified to a useful range")
assert(math.abs(tonumber(values[1])-0.4975)<1e-5,"DC blocker removes steady-state offset")
assert(math.abs(tonumber(values[2])-0.4950125)<1e-4,"DC blocker state continues across samples")
local silent_samples={}
for i=1,2000 do silent_samples[i]=0 end
local silent=Emulator.audio_to_f32(silent_samples,state,1)
local zero=ffi.new("float[2000]")
ffi.copy(zero,silent,#silent)
assert(tonumber(zero[0])<0,"DC blocker removes the previous signal after it stops")
assert(math.abs(tonumber(zero[1999]))<1e-5,"DC blocker settles back to silence")
print("SDL audio conversion tests passed")
