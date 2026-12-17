local M={}
M.defaults={execution_mode="jit",jit_cache_size="4MB",audio_backend="sdl",audio_rate=44100,volume=1,input_backend="sdl",video_backend="software",opengl_glsl=true,fps_limit=60,fps_limit_auto=true,
bindings={up="W",down="S",left="A",right="D",select="I",start="Return",b="P",a="O"}}
M.choices={execution_mode={"interpreter","jit"},jit_cache_size={"512KB","1MB","2MB","3MB","4MB","8MB","16MB","24MB"},audio_backend={"sdl","openal"},audio_rate={44100,48000},
input_backend={"sdl","xinput","keyboard_mouse"},video_backend={"software","vulkan","d3d11","opengl_21","opengl_33","opengl_44","opengl_46"}}
function M.defaults_copy()
 local o={} for k,v in pairs(M.defaults) do
  if type(v)=="table" then o[k]={} for a,b in pairs(v) do o[k][a]=b end else o[k]=v end
 end return o
end
function M.validate(v)
 local o=M.defaults_copy() v=v or {}
 for _,k in ipairs({"execution_mode","jit_cache_size","audio_backend","audio_rate","input_backend","video_backend"}) do
  for _,choice in ipairs(M.choices[k]) do if v[k]==choice then o[k]=choice end end
 end
 if type(v.volume)=="number" then o.volume=math.max(0,math.min(1,v.volume)) end
 if type(v.fps_limit)=="number" and v.fps_limit==math.floor(v.fps_limit) then o.fps_limit=math.max(0,math.min(1000,v.fps_limit)) end
 if type(v.fps_limit_auto)=="boolean" then o.fps_limit_auto=v.fps_limit_auto end
 if type(v.opengl_glsl)=="boolean" then o.opengl_glsl=v.opengl_glsl end
 if type(v.bindings)=="table" then for k in pairs(o.bindings) do
  if type(v.bindings[k])=="string" and #v.bindings[k]<=512 then o.bindings[k]=v.bindings[k] end
 end end
 return o
end
return M