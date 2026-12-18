-- Standalone frontend adapter for the existing NES core.
-- One call to step() advances one emulated frame and presents the PPU output.
local ffi=require("ffi")
local M={}
local InputExpression=require("app.input_expression")
local GamepadDirections=require("app.gamepad_directions")
local BUTTONS
local WIDTH,HEIGHT=256,240
local PIXELS=WIDTH*HEIGHT
local AUDIO_GAIN=2
local GAMEPAD_DEFAULT={
 a="south",b="east",select="back",start="start",
 up="dpad-up",down="dpad-down",left="dpad-left",right="dpad-right"
}
local function clamp(v)
 v=tonumber(v) or 0
 if v<0 then return 0 elseif v>255 then return 255 end
 return math.floor(v)
end
local function color_key(rgb)
 -- Numeric RGB keys avoid allocating and hashing a new string for every
 -- rendered pixel (61,440 pixels per frame).
 return clamp(rgb[1])*65536+clamp(rgb[2])*256+clamp(rgb[3])
end
function M.frame_to_indexed(ppu)
 local output=ppu.output_pixels
 local default=ppu.palette[16] or ppu.palette[1]
 local colors,lookup={},{}
 local bytes=ffi.new("unsigned char[?]",PIXELS)
 for i=1,PIXELS do
  local rgb=output[i] or default
  if type(rgb)~="table" then return nil,nil,"PPU produced an invalid RGB pixel at "..i end
  local key=color_key(rgb)
  local index=lookup[key]
  if index==nil then
   index=#colors
   if index>=256 then return nil,nil,"PPU frame contains more than 256 unique colors" end
   lookup[key]=index
   colors[index+1]={clamp(rgb[1]),clamp(rgb[2]),clamp(rgb[3])}
  end
  bytes[i-1]=index
 end
 return ffi.string(bytes,PIXELS),colors
end
local JIT_CACHE_KB={["512KB"]=512,["1MB"]=1024,["2MB"]=2048,["3MB"]=3072,["4MB"]=4096,["8MB"]=8192,["16MB"]=16384,["24MB"]=24576}
local function configure_execution_engine(prefs)
 local mode=prefs.execution_mode or "jit"
 if not jit then
  if mode=="jit" then error("JIT Recompiler requires the LuaJIT runtime") end
  return
 end
 if mode=="jit" then
  jit.on()
  local cache_kb=JIT_CACHE_KB[prefs.jit_cache_size or "4MB"] or 4096
  local loaded,opt=pcall(require,"jit.opt")
  if not loaded or type(opt)~="table" or type(opt.start)~="function" then
   error("LuaJIT optimization controls are unavailable")
  end
  local ok,err=pcall(opt.start,"maxmcode="..cache_kb)
  if not ok then error("Could not configure JIT machine-code cache: "..tostring(err)) end
 else
  jit.off()
 end
end
function M.audio_to_f32(samples,state,volume)
 local out=ffi.new("float[?]",math.max(1,#samples))
 local previous_input=state and state.previous_input or 0
 local previous_output=state and state.previous_output or 0
 local gain=AUDIO_GAIN*(tonumber(volume) or 1)
 for i=1,#samples do
  local input=tonumber(samples[i]) or 0
  local filtered=input-previous_input+0.995*previous_output
  previous_input=input; previous_output=filtered
  filtered=filtered*gain
  if filtered>1 then filtered=1 elseif filtered< -1 then filtered=-1 end
  out[i-1]=filtered
 end
 if state then state.previous_input=previous_input; state.previous_output=previous_output end
 return ffi.string(out,#samples*ffi.sizeof("float"))
end
function M.new(path,platform,prefs,region_override)
 if type(path)~="string" or path=="" then error("A cartridge path is required",2) end
 prefs=prefs or {}
 configure_execution_engine(prefs)
 -- Load the heavy emulator core only when the user actually launches a ROM.
 -- Legacy core modules expect LuaJIT's bit library in the global namespace.
 bit=bit or require("bit")
 local NES=require("nes")
 BUTTONS=BUTTONS or {
  a=Pad.A,b=Pad.B,select=Pad.SELECT,start=Pad.START,
  up=Pad.UP,down=Pad.DOWN,left=Pad.LEFT,right=Pad.RIGHT
 }
 local audio_rate=tonumber(prefs.audio_rate) or 44100
 local nes=NES:new({file=path,loglevel=0,audio_rate=audio_rate,region=region_override})
 nes:reset()
 local audio_state={previous_input=0,previous_output=0}
 local audio_ok,audio_error=true,nil
 if platform.open_audio_stream then audio_ok,audio_error=platform:open_audio_stream(audio_rate) end
 return setmetatable({
  nes=nes,platform=platform,prefs=prefs or {},keys={},mouse={},closed=false,
  frames=0,game_path=path,audio_state=audio_state,audio_enabled=audio_ok==true,
  audio_error=audio_error
 },{__index=M})
end
function M:set_key(name,down)
 if type(name)=="string" then self.keys[name]=not not down end
end
function M:set_mouse(name,down)
 if type(name)=="string" then self.mouse[name]=not not down end
end
function M:update_input(gamepad)
 local pad=self.nes.pads
 local values={}
 for name,down in pairs(self.keys) do
  local value=down and 1 or 0
  values[name]=value
  values["Key:"..name]=value
 end
 if self.prefs.input_backend=="keyboard_mouse" then
  for name,down in pairs(self.mouse) do values["Mouse:"..name]=down and 1 or 0 end
 end
 if gamepad then
  for name,pressed in pairs(gamepad.buttons or {}) do
   values["Gamepad:"..name]=pressed and 1 or 0
  end
  local axes=gamepad.axes or {}
  local snapped={}
  for _,side in ipairs({"left","right"}) do
   local dx,dy=GamepadDirections.snap(axes[side.."_x"],axes[side.."_y"],0.35)
   snapped[side.."_x"]=dx
   snapped[side.."_y"]=dy
  end
  for name,axis in pairs(axes) do
   local value=tonumber(axis) or 0
   -- Use the combined 2D stick angle for directional mappings. Raw analog
   -- values from the controller adapter remain untouched.
   if snapped[name]~=nil then value=snapped[name] end
   values["Axis:"..name.."+"]=math.max(0,value)
   values["Axis:"..name.."-"]=math.max(0,-value)
  end
  -- Stick axis bindings use the same angular sectors as virtual stick buttons:
  -- cardinal cones suppress minor cross-axis drift; the gaps are diagonals.
  for _,stick in ipairs({"left","right"}) do
   -- Reuse the snapped vector calculated above. GamepadDirections exposes
   -- snap(), and the raw analog axis values remain available separately.
   local dx=snapped[stick.."_x"] or 0
   local dy=snapped[stick.."_y"] or 0
   values["Axis:"..stick.."_x+"]=math.max(0,dx)
   values["Axis:"..stick.."_x-"]=math.max(0,-dx)
   values["Axis:"..stick.."_y+"]=math.max(0,dy)
   values["Axis:"..stick.."_y-"]=math.max(0,-dy)
  end
 end
 for name,button in pairs(BUTTONS) do
  local binding=self.prefs.bindings and self.prefs.bindings[name] or ""
  local value=InputExpression.evaluate(binding,values)
  -- Preserve the original default gamepad mapping for untouched/simple keyboard bindings.
  if gamepad and self.prefs.input_backend~="keyboard_mouse" and binding~="" and
     not binding:find(":",1,true) and not binding:match("%s") then
   if gamepad.buttons and gamepad.buttons[GAMEPAD_DEFAULT[name]] then value=1 end
  end
  if value>0.5 then pad:keydown(1,button) else pad:keyup(1,button) end
 end
end
function M:step()
 if self.closed then return nil,"Emulator is closed" end
 self.nes:run_once()
 if self.audio_enabled and self.platform.queue_audio then
  local samples=self.nes.cpu.apu:take_output()
  if #samples>0 then
   local bytes=M.audio_to_f32(samples,self.audio_state,1)
   local queued,queue_error=self.platform:queue_audio(bytes,#samples,self.prefs.volume)
   if not queued then self.audio_enabled=false; self.audio_error=queue_error end
  end
 end
 local pixels,palette,why=M.frame_to_indexed(self.nes.cpu.ppu)
 if not pixels then return nil,why end
 local ok,err=self.platform:present_indexed_frame(pixels,WIDTH,HEIGHT,palette)
 if not ok then return nil,err end
 self.frames=self.frames+1
 return true
end
function M:shutdown()
 if self.closed then return end
 self.closed=true
 if self.nes and self.nes.rom then pcall(self.nes.rom.save_battery,self.nes.rom) end
 if self.platform and self.platform.close_audio_stream then pcall(self.platform.close_audio_stream,self.platform) end
 self.nes=nil
end
return M
