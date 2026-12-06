-- Standalone Windows x86 entry point. Run from the repository root:
-- luajit.exe standalone.lua
package.path="./?.lua;./?/init.lua;"..package.path
local Paths=require("app.paths")
local Sdl=require("app.sdl3")
local Gui=require("app.gui")
local settings_path,err=Paths.get_settings_path()
if not settings_path then io.stderr:write("LuaNESPlus: "..tostring(err).."\\n"); os.exit(1) end
local platform,platform_err=Sdl.new()
if not platform then io.stderr:write("LuaNESPlus: "..tostring(platform_err).."\\n"); os.exit(1) end
local gui=Gui.new(platform,settings_path)
if jit then
 if gui.prefs.execution_mode=="interpreter" then jit.off() else jit.on() end
end

-- Use SDL's monotonic high-resolution clock. Emulated hardware clocks remain
-- entirely inside the NES core; this deadline only paces presentation.
local performance_frequency=tonumber(platform.sdl.SDL_GetPerformanceFrequency())
if not performance_frequency or performance_frequency<=0 then
 io.stderr:write("LuaNESPlus: SDL performance counter is unavailable.\\n")
 gui:stop_game(false)
 platform:shutdown()
 os.exit(1)
end
local function now()
 return tonumber(platform.sdl.SDL_GetPerformanceCounter())/performance_frequency
end
local function frame_rate(core)
 local rate=core and core.nes and core.nes.timing and core.nes.timing.frame_rate_hz
 if type(rate)~="number" or rate<=0 then return 60 end
 return rate
end

local running=true
local scheduled_core,scheduled_rate,next_frame_deadline=nil,nil,nil
while running do
 local loop_start=now()
 local event=platform:poll()
 while event do
  running=gui:handle(event)
  event=platform:poll()
 end
 if not running then break end

 local core=gui.core
 local rate=frame_rate(core)
 if core~=scheduled_core or rate~=scheduled_rate then
  scheduled_core,scheduled_rate=core,rate
  next_frame_deadline=loop_start
 end

 gui:update()
 gui:draw()

 core=gui.core
 if core then
  rate=frame_rate(core)
  if core~=scheduled_core or rate~=scheduled_rate then
   scheduled_core,scheduled_rate=core,rate
   next_frame_deadline=loop_start
  end

  -- Advance the deadline by the exact region-specific frame period. Do not
  -- add a fixed delay after emulation: that would slow the game by the time
  -- spent executing the CPU/PPU and drawing the frame.
  next_frame_deadline=next_frame_deadline+(1/rate)
  local remaining=next_frame_deadline-now()
  if remaining>=0.001 then
   platform.sdl.SDL_Delay(math.max(1,math.floor(remaining*1000)))
  end

  -- If rendering falls several frames behind, discard accumulated wall-clock
  -- debt rather than entering a long catch-up spiral. No emulated frames are
  -- skipped; the core continues at full speed until it catches up.
  local after_wait=now()
  if after_wait-next_frame_deadline>(4/rate) then
   next_frame_deadline=after_wait
  end
 else
  scheduled_core,scheduled_rate,next_frame_deadline=nil,nil,nil
  -- Keep the library/game-selection UI responsive without busy-spinning.
  platform.sdl.SDL_Delay(16)
 end
end
gui:stop_game(false)
platform:shutdown()
