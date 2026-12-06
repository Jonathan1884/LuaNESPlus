-- DirectInput-style raw joystick backend.
-- Uses SDL's low-level joystick API (not SDL's standardized Gamepad mapping), so
-- legacy Windows joystick devices retain their raw button/axis/POV layout.
local ffi=require("ffi")
local bit=require("bit")
local M={}; M.__index=M
local declared=false
local function declare()
 if declared then return end
 ffi.cdef[[
 typedef struct SDL_Joystick SDL_Joystick;
 typedef int SDL_JoystickID;
 SDL_JoystickID *SDL_GetJoysticks(int *count);
 SDL_Joystick *SDL_OpenJoystick(SDL_JoystickID instance_id);
 void SDL_CloseJoystick(SDL_Joystick *joystick);
 const char *SDL_GetJoystickName(SDL_Joystick *joystick);
 bool SDL_JoystickConnected(SDL_Joystick *joystick);
 int SDL_GetNumJoystickAxes(SDL_Joystick *joystick);
 int SDL_GetNumJoystickButtons(SDL_Joystick *joystick);
 int SDL_GetNumJoystickHats(SDL_Joystick *joystick);
 short SDL_GetJoystickAxis(SDL_Joystick *joystick,int axis);
 bool SDL_GetJoystickButton(SDL_Joystick *joystick,int button);
 unsigned char SDL_GetJoystickHat(SDL_Joystick *joystick,int hat);
 void SDL_free(void *mem);
 ]]
 declared=true
end
local function clamp(v) return math.max(-1,math.min(1,v)) end
function M.new(sdl)
 declare()
 local self=setmetatable({sdl=sdl,devices={}},M)
 self:refresh()
 return self
end
function M:refresh()
 for _,d in ipairs(self.devices) do if d.handle~=nil then self.sdl.SDL_CloseJoystick(d.handle) end end
 self.devices={}
 local count=ffi.new("int[1]")
 local ids=self.sdl.SDL_GetJoysticks(count)
 if ids==nil then return self.devices end
 for i=0,count[0]-1 do
  local id=ids[i]
  local handle=self.sdl.SDL_OpenJoystick(id)
  if handle~=nil then
   local p=self.sdl.SDL_GetJoystickName(handle)
   self.devices[#self.devices+1]={id=tonumber(id),handle=handle,name=p~=nil and ffi.string(p) or ("Joystick "..(i+1))}
  end
 end
 self.sdl.SDL_free(ids)
 return self.devices
end
function M:list()
 local out={}
 for _,d in ipairs(self.devices) do out[#out+1]=d.name end
 return out
end
function M:poll()
 local d=self.devices[1]
 if d and not self.sdl.SDL_JoystickConnected(d.handle) then self:refresh(); d=self.devices[1] end
 if not d then return nil end
 local h=d.handle
 local buttons={}
 local count=tonumber(self.sdl.SDL_GetNumJoystickButtons(h)) or 0
 for i=0,count-1 do
  local pressed=self.sdl.SDL_GetJoystickButton(h,i)
  buttons["button-"..(i+1)]=pressed
 end
 local aliases={"south","east","west","north","left-shoulder","right-shoulder","back","start","left-stick","right-stick"}
 for i,name in ipairs(aliases) do buttons[name]=buttons["button-"..i] or false end
 local hats=tonumber(self.sdl.SDL_GetNumJoystickHats(h)) or 0
 if hats>0 then
  local hat=tonumber(self.sdl.SDL_GetJoystickHat(h,0))
  buttons["dpad-up"]=bit.band(hat,0x01)~=0
  buttons["dpad-right"]=bit.band(hat,0x02)~=0
  buttons["dpad-down"]=bit.band(hat,0x04)~=0
  buttons["dpad-left"]=bit.band(hat,0x08)~=0
 end
 local axes={}
 local axis_count=tonumber(self.sdl.SDL_GetNumJoystickAxes(h)) or 0
 local values={}
 for i=0,axis_count-1 do
  local raw=tonumber(self.sdl.SDL_GetJoystickAxis(h,i))
  local value=clamp(raw<0 and raw/32768 or raw/32767)
  values[i]=value
  axes["axis_"..i]=value
 end
 local standard={"left_x","left_y","right_x","right_y"}
 for i,name in ipairs(standard) do if values[i-1]~=nil then axes[name]=values[i-1] end end
 local dz=0.35
 for _,pair in ipairs({{"left_x","left-stick-x-","left-stick-x+"},{"left_y","left-stick-y-","left-stick-y+"},{"right_x","right-stick-x-","right-stick-x+"},{"right_y","right-stick-y-","right-stick-y+"}}) do
  local v=axes[pair[1]] or 0
  buttons[pair[2]]=v < -dz; buttons[pair[3]]=v > dz
 end
 return {name=d.name,buttons=buttons,axes=axes}
end
function M:shutdown()
 for _,d in ipairs(self.devices) do if d.handle~=nil then self.sdl.SDL_CloseJoystick(d.handle) end end
 self.devices={}
end
return M
