-- Video backend selection must not create a game window until a frame is uploaded.
-- Run with LuaJIT from the repository root: luajit tests/test_video_lifecycle.lua
local Video=require("app.video")
local fake_platform={sdl={}}
local software=assert(Video.new(fake_platform,{backend="software"}))
assert(software.game_window==nil,"software game window stays closed before launch")
assert(software.game_window_id==nil,"software window has no SDL id before launch")
local gl21=assert(Video.new(fake_platform,{backend="opengl_21",glsl=false}))
assert(gl21.game_window==nil,"OpenGL game window stays closed before launch")
assert(gl21.glsl==false,"OpenGL 2.1 can use fixed-function rendering")
local gl21_shader=assert(Video.new(fake_platform,{backend="opengl_21",glsl=true}))
assert(gl21_shader.glsl==true,"OpenGL 2.1 can use GLSL")
local gl33=assert(Video.new(fake_platform,{backend="opengl_33",glsl=false}))
assert(gl33.glsl==true,"OpenGL 3.3 core requires GLSL")
local gl46=assert(Video.new(fake_platform,{backend="opengl_46",glsl=false}))
assert(gl46.glsl==true,"OpenGL 4.6 core requires GLSL")
software:close_window()
assert(software.game_window==nil and software.game_window_id==nil,"stopping a game leaves no rendering window")
print("Video lifecycle and profile tests passed")
