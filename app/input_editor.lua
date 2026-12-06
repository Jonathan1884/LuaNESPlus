-- Separate visual controller-expression editor.
local ffi=require("ffi")
local Expr=require("app.input_expression")
local M={}; M.__index=M
local C={bg={250,251,252},white={255,255,255},ink={35,39,46},muted={105,112,122},line={218,222,228},blue={49,105,170},soft={230,239,249},sidebar={243,245,247},track={235,237,240},red={194,62,62}}
local function inside(x,y,rx,ry,rw,rh) return x>=rx and x<=rx+rw and y>=ry and y<=ry+rh end
local function trim(s) return (s:gsub("^%s+",""):gsub("%s+$","")) end
function M.new(platform,binding,expression,provider,on_save,on_close)
 local win=platform.sdl.SDL_CreateWindow("Manual Input Mapping — "..tostring(binding),800,690,0x20)
 if win==nil then return nil,"Could not create input editor window: "..tostring(platform.sdl.SDL_GetError()) end
 local renderer=platform.sdl.SDL_CreateRenderer(win,"software")
 if renderer==nil then platform.sdl.SDL_DestroyWindow(win); return nil,"Could not create input editor renderer" end
 local self=setmetatable({p=platform,window=win,renderer=renderer,id=tonumber(platform.sdl.SDL_GetWindowID(win)),
  binding=binding,expression=expression or "",provider=provider,on_save=on_save,on_close=on_close,
  selected=nil,operator="OR",dropdown=false,scroll=0,editing=false,status=""},M)
 if self.expression~="" and not self.expression:find(":",1,true) and not self.expression:match("%s") and self.expression~="NOT" then
  self.expression="Key:"..self.expression
 end
 platform.input_editor_window=self
 if platform.sdl.SDL_StartTextInput then platform.sdl.SDL_StartTextInput(win) end
 return self
end
function M:close()
 if not self.window then return end
 if self.p.sdl.SDL_StopTextInput then self.p.sdl.SDL_StopTextInput(self.window) end
 self.p.sdl.SDL_DestroyRenderer(self.renderer); self.p.sdl.SDL_DestroyWindow(self.window)
 self.window,self.renderer=nil,nil
 if self.p.input_editor_window==self then self.p.input_editor_window=nil end
 if self.on_close then self.on_close() end
end
function M:rect(x,y,w,h,color)
 self.p.sdl.SDL_SetRenderDrawColor(self.renderer,color[1],color[2],color[3],255)
 self.p.sdl.SDL_RenderFillRect(self.renderer,ffi.new("SDL_FRect",{x,y,w,h}))
end
function M:text(value,x,y,color)
 local surface=self.p.ttf.TTF_RenderText_Blended(self.p.font,tostring(value or ""),0,ffi.new("SDL_Color",{color[1],color[2],color[3],255}))
 if surface==nil then return end
 local texture=self.p.sdl.SDL_CreateTextureFromSurface(self.renderer,surface)
 self.p.sdl.SDL_DestroySurface(surface)
 if texture~=nil then
  local w,h=ffi.new("float[1]"),ffi.new("float[1]")
  self.p.sdl.SDL_GetTextureSize(texture,w,h)
  self.p.sdl.SDL_RenderTexture(self.renderer,texture,nil,ffi.new("SDL_FRect",{x,y,w[0],h[0]}))
  self.p.sdl.SDL_DestroyTexture(texture)
 end
end
function M:button(x,y,w,h,label,active)
 self:rect(x,y,w,h,active and C.soft or C.white)
 self.p.sdl.SDL_SetRenderDrawColor(self.renderer,C.line[1],C.line[2],C.line[3],255)
 self.p.sdl.SDL_RenderLine(self.renderer,x,y,x+w,y)
 self.p.sdl.SDL_RenderLine(self.renderer,x,y+h,x+w,y+h)
 self.p.sdl.SDL_RenderLine(self.renderer,x,y,x,y+h)
 self.p.sdl.SDL_RenderLine(self.renderer,x+w,y,x+w,y+h)
 self:text(label,x+10,y+math.floor((h-18)/2),active and C.blue or C.ink)
end
function M:draw()
 if not self.window then return end
 self.p.sdl.SDL_SetRenderDrawColor(self.renderer,C.bg[1],C.bg[2],C.bg[3],255)
 self.p.sdl.SDL_RenderClear(self.renderer)
 self:rect(0,0,800,54,C.white)
 self:text("Manual Input Mapping — "..self.binding,20,17,C.ink)
 self:text("Input values update live from the selected backend.",20,40,C.muted)
 self:rect(18,70,366,420,C.white)
 self:rect(402,70,380,420,C.white)
 self:text("Available inputs",30,82,C.ink)
 self:text("Input actions",416,82,C.ink)
 local inputs=self.provider and self.provider() or {}
 self.inputs=inputs
 local visible=13
 local maxscroll=math.max(0,#inputs-visible)
 self.scroll=math.max(0,math.min(maxscroll,self.scroll))
 for row=1,visible do
  local index=self.scroll+row
  local item=inputs[index]
  if item then
   local y=112+(row-1)*28
   if self.selected==item.name then self:rect(24,y-2,354,26,C.soft) end
   self:text(item.name,30,y,C.ink)
   self:rect(174,y+5,142,12,C.track)
   local value=math.max(0,math.min(1,tonumber(item.value) or 0))
   if value>0 then self:rect(174,y+5,142*value,12,C.red) end
   self:text(string.format("%.2f",value),326,y,C.muted)
  end
 end
 self:text("Select an input, then insert it into the expression.",30,474,C.muted)
 self:button(416,116,350,44,"Insert selected input",false)
 self:button(416,172,350,44,"Remove last input / operator",false)
 self:button(416,228,350,44,"Clear expression",false)
 self:button(416,294,220,42,"Operator: "..self.operator,self.dropdown)
 self:button(646,294,120,42,"Insert operator",false)
 if self.dropdown then
  local ops={"OR","AND","XOR","NOT"}
  for i,op in ipairs(ops) do
   local y=338+(i-1)*32
   self:button(646,y,120,30,op,self.operator==op)
  end
 end
 self:text("OR = either input  |  AND = both  |  XOR = exactly one  |  NOT = invert",416,470,C.muted)
 self:text("Expression",20,505,C.ink)
 self:rect(18,530,764,58,C.white)
 self.p.sdl.SDL_SetRenderDrawColor(self.renderer,C.line[1],C.line[2],C.line[3],255)
 self.p.sdl.SDL_RenderLine(self.renderer,18,530,782,530); self.p.sdl.SDL_RenderLine(self.renderer,18,588,782,588)
 self.p.sdl.SDL_RenderLine(self.renderer,18,530,18,588); self.p.sdl.SDL_RenderLine(self.renderer,782,530,782,588)
 self:text(self.expression..(self.editing and "|" or ""),30,550,C.ink)
 if self.status~="" then self:text(self.status,20,598,C.red) end
 self:button(574,636,92,34,"Cancel",false)
 self:button(680,636,102,34,"Save",true)
 self.p.sdl.SDL_RenderPresent(self.renderer)
end
function M:insert_input()
 if not self.selected then self.status="Select an input from the left list first."; return end
 if self.expression~="" and not self.expression:match("%s$") then self.expression=self.expression.." " end
 self.expression=self.expression..self.selected
 self.editing=false; self.status=""
end
function M:insert_operator()
 if self.operator=="NOT" then
  if self.expression=="" or self.expression:match("[%s%(]$") then self.expression=self.expression.."NOT "
  else self.expression=self.expression.." NOT " end
 elseif self.expression=="" then self.status="Insert an input before a binary operator."
 else self.expression=trim(self.expression).." "..self.operator.." " end
 self.editing=false
end
function M:remove_last()
 local value=trim(self.expression)
 if value=="" then return end
 local start=value:match(".*()%s+")
 if start then self.expression=value:sub(1,start-1) else self.expression="" end
 self.editing=false
end
function M:save()
 local value=trim(self.expression)
 if value=="" then self.status="Enter at least one input expression."; return end
 local ok,tree=pcall(Expr.parse,value)
 if not ok or not tree then self.status="Invalid expression: "..tostring(tree); return end
 if self.on_save then self.on_save(self.binding,value) end
 self:close()
end
function M:handle(e)
 if not self.window then return end
 if e.type=="mouse_wheel" then self.scroll=self.scroll-math.floor(e.y or 0); return end
 if e.type=="mouse_down" then
  local x,y=e.x,e.y
  if inside(x,y,18,110,366,364) then
   local row=math.floor((y-112)/28)+1
   local item=self.inputs and self.inputs[self.scroll+row]
   if item then self.selected=item.name end
  elseif inside(x,y,416,116,350,44) then self:insert_input()
  elseif inside(x,y,416,172,350,44) then self:remove_last()
  elseif inside(x,y,416,228,350,44) then self.expression=""; self.status=""
  elseif inside(x,y,416,294,220,42) then self.dropdown=not self.dropdown
  elseif inside(x,y,646,294,120,42) then self:insert_operator()
  elseif self.dropdown and inside(x,y,646,338,120,128) then
   local index=math.floor((y-338)/32)+1
   local ops={"OR","AND","XOR","NOT"}
   if ops[index] then self.operator=ops[index]; self.dropdown=false end
  elseif inside(x,y,18,530,764,58) then self.editing=true
  elseif inside(x,y,574,636,92,34) then self:close()
  elseif inside(x,y,680,636,102,34) then self:save()
  end
 elseif e.type=="key_down" and self.editing then
  if e.name=="Backspace" then self.expression=self.expression:sub(1,-2)
  elseif e.name=="Return" then self.editing=false
  elseif e.name=="Escape" then self.editing=false end
 elseif e.type=="text_input" and self.editing then
  self.expression=self.expression..(e.text or "")
 end
end
return M
