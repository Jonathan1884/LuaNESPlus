-- SDL3 window close events must be routed to the owning window.
-- Run with LuaJIT from the repository root: luajit tests/test_sdl_window_events.lua
local ffi=require("ffi")
local Sdl=require("app.sdl3")
local function make_platform(window_id,game_id,credits)
 local event=ffi.new("SDL_Event")
 local sdl={
  SDL_PollEvent=function(out)
   out.type=0x210
   out.window.windowID=window_id
   return true
  end,
  SDL_DestroyRenderer=function() end,
  SDL_DestroyWindow=function() end
 }
 return setmetatable({sdl=sdl,window_id=11,video=game_id and {game_window_id=game_id} or nil,credits=credits}, {__index=Sdl})
end
assert(make_platform(11):poll().type=="quit","main window close exits the app")
assert(make_platform(22,22):poll().type=="game_window_closed","game window close stops emulation")
local credits={id=33,window={},renderer={},textures={},banner=nil,bold_font=nil}
assert(make_platform(33,nil,credits):poll().type=="credits_closed","credits window close is handled")
print("SDL window close event tests passed")
