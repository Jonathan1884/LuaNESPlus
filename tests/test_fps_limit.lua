local UI=require("app.ui_state")
local FpsLimit=require("app.fps_limit")

local defaults=UI.validate({})
assert(defaults.fps_limit_auto==true,"automatic FPS is the default")
assert(UI.validate({fps_limit_auto=false}).fps_limit_auto==false,"manual mode is retained")
assert(UI.validate({fps_limit_auto="false"}).fps_limit_auto==true,"invalid automatic flag falls back to automatic")

assert(UI.validate({fps_limit=0}).fps_limit==0,"zero disables manual FPS limiting")
assert(UI.validate({fps_limit=60}).fps_limit==60,"normal FPS limit is retained")
assert(UI.validate({fps_limit=144}).fps_limit==144,"high FPS limit is retained")
assert(UI.validate({fps_limit=2000}).fps_limit==1000,"FPS limit is clamped to 1000")
assert(UI.validate({fps_limit=-10}).fps_limit==0,"negative FPS limit is clamped to zero")
assert(UI.validate({fps_limit=59.5}).fps_limit==60,"fractional FPS limit falls back to default")

local ntsc={nes={timing={frame_rate_hz=60.0988}}}
local pal={nes={timing={frame_rate_hz=50}}}
assert(math.abs(FpsLimit.frame_rate(ntsc,{fps_limit_auto=true,fps_limit=144})-60.0988)<0.0001,
 "automatic mode follows NTSC timing")
assert(FpsLimit.frame_rate(pal,{fps_limit_auto=true,fps_limit=144})==50,
 "automatic mode follows PAL timing")
assert(FpsLimit.frame_rate(ntsc,{fps_limit_auto=false,fps_limit=120})==120,
 "manual mode applies the exact user FPS limit, even above NTSC")
assert(FpsLimit.frame_rate(ntsc,{fps_limit_auto=false,fps_limit=30})==30,
 "manual mode can lower the frame rate")
assert(FpsLimit.frame_rate(ntsc,{fps_limit_auto=false,fps_limit=0})==nil,
 "manual zero means uncapped")

print("FPS limit validation and pacing tests passed.")
