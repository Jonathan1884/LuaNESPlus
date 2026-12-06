-- Native DirectInput 8 backend, exposed through the small x86 helper DLL.
local ffi=require("ffi")
local bit=require("bit")
local M={}; M.__index=M
local declared=false
local function declare()
 if declared then return end
 ffi.cdef[[
 typedef struct SDL_Window SDL_Window;
 typedef unsigned int SDL_PropertiesID;
 SDL_PropertiesID SDL_GetWindowProperties(SDL_Window *window);
 void *SDL_GetPointerProperty(SDL_PropertiesID props,const char *name,void *default_value);
 typedef struct LNP_DINPUT_STATE {
  long axes[8];
  unsigned char buttons[128];
  unsigned long pov[4];
 } LNP_DINPUT_STATE;
 int __stdcall LNP_DInputInitialize(void *window_handle);
 int __stdcall LNP_DInputGetDeviceCount(void);
 const char *__stdcall LNP_DInputGetDeviceName(int index);
 int __stdcall LNP_DInputGetState(int index,LNP_DINPUT_STATE *state);
 void __stdcall LNP_DInputShutdown(void);
 ]]
 declared=true
end
local function norm(v)
 v=tonumber(v) or 0
 return math.max(-1,math.min(1,v<0 and v/32768 or v/32767))
end
function M.new(sdl,window)
 declare()
 local self=setmetatable({sdl=sdl,window=window,dll=nil,error=nil},M)
 local ok,dll=pcall(ffi.load,"LuaNESPlusInput")
 if not ok then self.error="LuaNESPlusInput.dll is missing; rebuild the x86 DirectInput helper."; return self end
 self.dll=dll
 local props=sdl.SDL_GetWindowProperties(window)
 local hwnd=sdl.SDL_GetPointerProperty(props,"SDL.window.win32.hwnd",nil)
 if hwnd==nil or hwnd==ffi.NULL then self.error="SDL did not provide the Win32 window handle required by DirectInput."; return self end
 self.hwnd=hwnd
 if self.dll.LNP_DInputInitialize(hwnd)==0 then self.error="DirectInput8Create or DirectInput device enumeration failed."; return self end
 return self
end
function M:refresh()
 if not self.dll or not self.hwnd then return end
 if self.dll.LNP_DInputInitialize(self.hwnd)==0 then self.error="DirectInput device refresh failed." end
end
function M:list()
 local out={}
 if not self.dll then return out end
 local count=tonumber(self.dll.LNP_DInputGetDeviceCount())
 for i=0,count-1 do
  local p=self.dll.LNP_DInputGetDeviceName(i)
  out[#out+1]=p~=nil and ffi.string(p) or ("DirectInput Controller "..(i+1))
 end
 return out
end
function M:poll()
 if not self.dll or tonumber(self.dll.LNP_DInputGetDeviceCount())==0 then return nil end
 local raw=ffi.new("LNP_DINPUT_STATE[1]")
 if self.dll.LNP_DInputGetState(0,raw)==0 then return nil end
 local s=raw[0]
 local axes={}
 local aliases={"left_x","left_y","right_x","right_y","axis_4","axis_5","axis_6","axis_7"}
 for i=0,7 do
  local value=norm(s.axes[i])
  axes["axis_"..i]=value
  axes[aliases[i+1]]=value
 end
 local buttons={}
 for i=0,127 do buttons["button-"..(i+1)]=bit.band(tonumber(s.buttons[i]),0x80)~=0 end
 local standard={"south","east","west","north","left-shoulder","right-shoulder","back","start","left-stick","right-stick"}
 for i,name in ipairs(standard) do buttons[name]=buttons["button-"..i] or false end
 local pov=tonumber(s.pov[0])
 if pov~=0xffffffff then
  local angle=pov%36000
  buttons["dpad-up"]=angle>=31500 or angle<4500
  buttons["dpad-right"]=angle>=4500 and angle<13500
  buttons["dpad-down"]=angle>=13500 and angle<22500
  buttons["dpad-left"]=angle>=22500 and angle<31500
 else
  buttons["dpad-up"]=false; buttons["dpad-right"]=false
  buttons["dpad-down"]=false; buttons["dpad-left"]=false
 end
 local dz=0.35
 for _,pair in ipairs({{"left_x","left-stick-x-","left-stick-x+"},{"left_y","left-stick-y-","left-stick-y+"},{"right_x","right-stick-x-","right-stick-x+"},{"right_y","right-stick-y-","right-stick-y+"}}) do
  local v=axes[pair[1]] or 0
  buttons[pair[2]]=v < -dz; buttons[pair[3]]=v > dz
 end
 return {name=self:list()[1] or "DirectInput Controller",buttons=buttons,axes=axes}
end
function M:shutdown()
 if self.dll then self.dll.LNP_DInputShutdown() end
end
return M
