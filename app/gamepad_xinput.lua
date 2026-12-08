-- Native Windows XInput 1.4/1.3/9.1.0 adapter.
-- Reads the first connected XInput controller and preserves analog trigger/stick values.
local ffi=require("ffi")
local bit=require("bit")
local Axis=require("app.gamepad_axis")
local M={}; M.__index=M
local declared=false
local function declare()
 if declared then return end
 ffi.cdef[[
 typedef unsigned long LNP_DWORD;
 typedef unsigned short LNP_WORD;
 typedef unsigned char LNP_BYTE;
 typedef short LNP_SHORT;
 typedef struct LNP_XINPUT_GAMEPAD {
  LNP_WORD wButtons;
  LNP_BYTE bLeftTrigger,bRightTrigger;
  LNP_SHORT sThumbLX,sThumbLY,sThumbRX,sThumbRY;
 } LNP_XINPUT_GAMEPAD;
 typedef struct LNP_XINPUT_STATE {
  LNP_DWORD dwPacketNumber;
  LNP_XINPUT_GAMEPAD Gamepad;
 } LNP_XINPUT_STATE;
 LNP_DWORD __stdcall XInputGetState(LNP_DWORD user_index,LNP_XINPUT_STATE *state);
 ]]
 declared=true
end
local MASK={
 ["dpad-up"]=0x0001,["dpad-down"]=0x0002,["dpad-left"]=0x0004,["dpad-right"]=0x0008,
 start=0x0010,back=0x0020,["left-stick"]=0x0040,["right-stick"]=0x0080,
 ["left-shoulder"]=0x0100,["right-shoulder"]=0x0200,
 south=0x1000,east=0x2000,west=0x4000,north=0x8000
}
local function norm(v)
 v=tonumber(v) or 0
 return math.max(-1,math.min(1,v<0 and v/32768 or v/32767))
end
function M.new()
 declare()
 local self=setmetatable({dll=nil,error=nil},M)
 for _,name in ipairs({"xinput1_4","xinput1_3","xinput9_1_0"}) do
  local ok,lib=pcall(ffi.load,name)
  if ok then self.dll=lib; self.dll_name=name; break end
 end
 if not self.dll then self.error="No XInput runtime found (tried XInput 1.4, 1.3 and 9.1.0)." end
 return self
end
function M:list()
 local out={}
 if not self.dll then return out end
 local state=ffi.new("LNP_XINPUT_STATE[1]")
 for i=0,3 do
  if self.dll.XInputGetState(i,state)==0 then out[#out+1]="XInput Controller "..(i+1) end
 end
 return out
end
function M:refresh() return self:list() end
function M:poll()
 if not self.dll then return nil end
 local state=ffi.new("LNP_XINPUT_STATE[1]")
 for i=0,3 do
  if self.dll.XInputGetState(i,state)==0 then
   local g=state[0].Gamepad
   local buttons={}
   for name,mask in pairs(MASK) do buttons[name]=bit.band(tonumber(g.wButtons),mask)~=0 end
   local axes={
    left_x=norm(g.sThumbLX),left_y=norm(g.sThumbLY),
    right_x=norm(g.sThumbRX),right_y=norm(g.sThumbRY),
    left_trigger=tonumber(g.bLeftTrigger)/255,
    right_trigger=tonumber(g.bRightTrigger)/255
   }
   local lx,ly=Axis.directions(axes.left_x,axes.left_y,0.35)
   local rx,ry=Axis.directions(axes.right_x,axes.right_y,0.35)
   buttons["left-stick-x-"]=lx<0; buttons["left-stick-x+"]=lx>0
   buttons["left-stick-y-"]=ly<0; buttons["left-stick-y+"]=ly>0
   buttons["right-stick-x-"]=rx<0; buttons["right-stick-x+"]=rx>0
   buttons["right-stick-y-"]=ry<0; buttons["right-stick-y+"]=ry>0
   buttons["left-trigger"]=axes.left_trigger>0.05; buttons["right-trigger"]=axes.right_trigger>0.05
   return {name="XInput Controller "..(i+1),buttons=buttons,axes=axes}
  end
 end
 return nil
end
function M:shutdown() end
return M
