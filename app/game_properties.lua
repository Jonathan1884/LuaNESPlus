-- Separate per-game Properties window styled like the Settings workspace.
local ffi=require("ffi")
pcall(ffi.cdef,[[SDL_Texture *IMG_LoadTexture(SDL_Renderer*,const char*);]])
local FS=require("app.fs_windows")
local FileDialog=require("app.file_dialog")
local Profiles=require("app.game_profiles")
local Metadata=require("app.rom_metadata")
local M={}; M.__index=M
local function scan_presets()
 local names=FS.list("assets/banners")
 local out={}
 for _,name in ipairs(names) do
  local lower=name:lower()
  if lower:match("%.png$") and not lower:match("^custom_") then out[#out+1]=name end
 end
 table.sort(out,function(a,b) return a:lower()<b:lower() end)
 return out
end
local C={bg={250,251,252},white={255,255,255},ink={35,39,46},muted={105,112,122},line={218,222,228},blue={49,105,170},soft={230,239,249},sidebar={243,245,247},red={175,65,65}}
local function inside(x,y,rx,ry,rw,rh) return x>=rx and x<=rx+rw and y>=ry and y<=ry+rh end
local function utf8_pop(s)
 local n=#s
 while n>0 do local b=s:byte(n); if b<128 or b>191 then break end; n=n-1 end
 return s:sub(1,math.max(0,n-1))
end
function M.new(platform,game,profile,on_save,on_close)
 local self=setmetatable({p=platform,game=game,profile=profile or Profiles.load(game),tab="Title",editing=false,
  title=(profile and profile.title_mode=="manual" and profile.title) or game.title or game.auto_title or "",
  status="",on_save=on_save,on_close=on_close,images={},window=nil,renderer=nil,id=nil,pending_delete=nil,pending_created=nil,presets=scan_presets(),preset_scroll=0},M)
 local win=platform.sdl.SDL_CreateWindow("Game Properties — "..tostring(game.title),760,620,0x20)
 if win==nil then return nil,"Could not create Game Properties window: "..tostring(platform.sdl.SDL_GetError()) end
 local renderer=platform.sdl.SDL_CreateRenderer(win,"software")
 if renderer==nil then platform.sdl.SDL_DestroyWindow(win); return nil,"Could not create Game Properties renderer" end
 self.window,self.renderer=win,renderer
 self.id=tonumber(platform.sdl.SDL_GetWindowID(win))
 platform.game_properties_window=self
 if platform.sdl.SDL_StartTextInput then platform.sdl.SDL_StartTextInput(win) end
 return self
end
function M:close()
 if not self.window then return end
 if self.pending_created then FS.delete_file(self.pending_created); self.pending_created=nil end
 if self.p.sdl.SDL_StopTextInput then self.p.sdl.SDL_StopTextInput(self.window) end
 for _,texture in pairs(self.images) do self.p.sdl.SDL_DestroyTexture(texture) end
 self.images={}
 self.p.sdl.SDL_DestroyRenderer(self.renderer); self.p.sdl.SDL_DestroyWindow(self.window)
 self.window,self.renderer=nil,nil
 if self.p.game_properties_window==self then self.p.game_properties_window=nil end
 if self.on_close then self.on_close() end
end
function M:rect(x,y,w,h,color)
 self.p.sdl.SDL_SetRenderDrawColor(self.renderer,color[1],color[2],color[3],255)
 self.p.sdl.SDL_RenderFillRect(self.renderer,ffi.new("SDL_FRect",{x,y,w,h}))
end
function M:text(value,x,y,color,size)
 value=tostring(value or "")
 local font=self.p.font
 local surface=self.p.ttf.TTF_RenderText_Blended(font,value,0,ffi.new("SDL_Color",{color[1],color[2],color[3],255}))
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
 self:text(label,x+12,y+math.floor((h-18)/2),active and C.blue or C.ink)
end
function M:image(path,x,y,w,h)
 if not self.p.image then return end
 local texture=self.images[path]
 if texture==nil then
  texture=self.p.image.IMG_LoadTexture(self.renderer,path)
  if texture==nil then return end
  self.images[path]=texture
 end
 self.p.sdl.SDL_RenderTexture(self.renderer,texture,nil,ffi.new("SDL_FRect",{x,y,w,h}))
end
function M:draw()
 if not self.window then return end
 self.p.sdl.SDL_SetRenderDrawColor(self.renderer,C.bg[1],C.bg[2],C.bg[3],255)
 self.p.sdl.SDL_RenderClear(self.renderer)
 self:rect(0,0,760,54,C.white)
 self:text("Game Properties",20,16,C.ink,24)
 self:text(self.game.title or "",205,19,C.muted)
 self:rect(0,54,176,506,C.sidebar)
 local tabs={"Title","Banner","Region"}
 for i,name in ipairs(tabs) do
  local y=78+(i-1)*54
  if self.tab==name then self:rect(10,y,156,42,C.soft) end
  self:text(name,26,y+13,self.tab==name and C.blue or C.ink)
 end
 self:rect(176,54,1,506,C.line)
 if self.tab=="Title" then
  self:text("Game title",204,92,C.ink)
  self:text("Choose an automatic database/filename title or enter your own.",204,126,C.muted)
  self:button(204,174,260,42,"Use automatic title",self.profile.title_mode~="manual")
  self:text("Automatic: "..tostring(self.game.auto_title or self.game.title or ""),204,230,C.muted)
  self:button(204,284,260,42,"Edit title manually",self.profile.title_mode=="manual")
  self:rect(204,344,510,44,C.white)
  self.p.sdl.SDL_SetRenderDrawColor(self.renderer,C.line[1],C.line[2],C.line[3],255)
  self.p.sdl.SDL_RenderLine(self.renderer,204,344,714,344); self.p.sdl.SDL_RenderLine(self.renderer,204,388,714,388)
  self.p.sdl.SDL_RenderLine(self.renderer,204,344,204,388); self.p.sdl.SDL_RenderLine(self.renderer,714,344,714,388)
  self:text(self.title..(self.editing and "|" or ""),216,357,C.ink)
  self:text("The .nes extension is removed from automatic filename titles.",204,416,C.muted)
 elseif self.tab=="Banner" then
  self:text("Choose a game banner",204,76,C.ink)
  self:button(204,105,160,34,"Automatic",self.profile.banner=="auto" or self.profile.banner==nil)
  local visible_rows=3
  local total_rows=math.ceil(#self.presets/3)
  local max_scroll=math.max(0,total_rows-visible_rows)
  self.preset_scroll=math.max(0,math.min(self.preset_scroll,max_scroll))
  self:button(544,105,78,34,"▲ Up",false)
  self:button(630,105,84,34,"▼ Down",false)
  for i=1,#self.presets do
   local row=math.floor((i-1)/3)
   if row>=self.preset_scroll and row<self.preset_scroll+visible_rows then
    local col=(i-1)%3
    local name=self.presets[i]
    local x,y=204+col*170,150+(row-self.preset_scroll)*126
    local selected=self.profile.banner==name
    self:rect(x,y,156,116,selected and C.soft or C.white)
    self:image("assets/banners/"..name,x+34,y+5,88,88)
    self:text(name:gsub("%.png$",""),x+8,y+96,C.ink)
   end
  end
  if total_rows>visible_rows then
   self:rect(706,150,4,378,C.line)
   local thumb_h=math.max(30,378*visible_rows/total_rows)
   local thumb_y=150+(378-thumb_h)*(self.preset_scroll/max_scroll)
   self:rect(706,thumb_y,4,thumb_h,C.blue)
  end
  self:button(544,528,170,30,"Choose custom PNG",self.profile.banner=="custom")
  self:text(self.profile.banner=="custom" and "Custom image selected" or "Custom images can be any square PNG resolution",204,532,C.muted)
 elseif self.tab=="Region" then
  self:text("Emulation region",204,92,C.ink)
  self:text("Automatic uses the region detected from the ROM header/database.",204,126,C.muted)
  self:text("Detected region: "..tostring(self.game.region or "Unknown"),204,150,C.muted)
  local options={"Auto","NTSC","PAL","Dendy"}
  for i,name in ipairs(options) do
   local y=178+(i-1)*66
   self:button(204,y,430,48,name,self.profile.region==name or (name=="Auto" and not self.profile.region))
   self:text(name=="Auto" and "Detected" or ("Force "..name),650,y+16,C.muted)
  end
 end
 self:rect(0,560,760,1,C.line)
 if self.status~="" then self:text(self.status,18,579,C.red) end
 self:button(530,574,94,32,"Cancel",false)
 self:button(638,574,96,32,"Save",true)
 self.p.sdl.SDL_RenderPresent(self.renderer)
end
function M:choose_custom_banner()
 local path,err=FileDialog.choose(nil,"Choose a square PNG banner","PNG image","*.png","png")
 if not path then if err~="cancelled" then self.status=tostring(err or "No image selected") end; return end
 if not path:lower():match("%.png$") then self.status="Choose a PNG image."; return end
 if not self.p.image then self.status="SDL3_image is required to load custom PNG banners."; return end
 local test=self.p.image.IMG_LoadTexture(self.renderer,path)
 if test==nil then self.status="The selected PNG could not be decoded."; return end
 local w,h=ffi.new("float[1]"),ffi.new("float[1]")
 self.p.sdl.SDL_GetTextureSize(test,w,h); self.p.sdl.SDL_DestroyTexture(test)
 local width,height=tonumber(w[0]),tonumber(h[0])
 if width~=height then self.status="Banner must be square (width and height must match)."; return end
 local low_resolution=width<=64
 local bytes,read_error=FS.read_file(path)
 if not bytes then self.status="Could not read custom banner: "..tostring(read_error); return end
 local hash=Metadata.crc32(bytes)
 local key=self.game.profile_key or Profiles.key_for(self.game)
 local target="assets/banners/custom_"..key.."_"..hash..".png"
 local copied,copy_error=FS.copy_file(path,target)
 if not copied then self.status="Could not copy custom banner: "..tostring(copy_error); return end
 local previous=self.profile.custom_banner
 if self.pending_created and self.pending_created~=target then FS.delete_file(self.pending_created) end
 if previous~=target then self.pending_created=target end
 self.profile.banner="custom"; self.profile.custom_banner=target
 if previous and previous~=target and previous:match("^assets/banners/custom_[%x]+_[%x]+%.png$") then self.pending_delete=previous end
 if low_resolution then
  self.status="Warning: "..width.." × "..height.." is 64 × 64 or smaller. The banner is accepted, but may look blurry."
 else
  self.status="Custom banner copied ("..width.." × "..height.."); it will be scaled to the preset display size."
 end
end
function M:save()
 if self.profile.title_mode=="manual" then
  self.profile.title=self.title:gsub("^%s+",""):gsub("%s+$","")
  if self.profile.title=="" then self.status="Enter a title or choose automatic."; return end
 else self.profile.title=self.game.auto_title end
 local ok,err=Profiles.save(self.game,self.profile)
 if not ok then self.status="Could not save game properties: "..tostring(err); return end
 if self.pending_delete and self.pending_delete~=self.profile.custom_banner then FS.delete_file(self.pending_delete) end
 if self.pending_created and self.pending_created~=self.profile.custom_banner then FS.delete_file(self.pending_created) end
 self.pending_created=nil
 Profiles.apply(self.game,self.profile)
 if self.on_save then self.on_save(self.game,self.profile) end
 self:close()
end
function M:handle(e)
 if not self.window then return end
 if e.type=="mouse_wheel" and self.tab=="Banner" then
  local total_rows=math.ceil(#self.presets/3)
  self.preset_scroll=math.max(0,math.min(math.max(0,total_rows-3),self.preset_scroll-math.floor(tonumber(e.y) or 0)))
  return
 end
 if e.type=="mouse_down" then
  local x,y=e.x,e.y
  if inside(x,y,0,78,176,42) then self.tab="Title"
  elseif inside(x,y,0,132,176,42) then self.tab="Banner"; self.presets=scan_presets(); self.preset_scroll=0
  elseif inside(x,y,0,186,176,42) then self.tab="Region"
  elseif inside(x,y,204,174,260,42) and self.tab=="Title" then
   self.profile.title_mode="auto"; self.title=self.game.auto_title or self.game.title; self.editing=false
  elseif inside(x,y,204,284,260,42) and self.tab=="Title" then
   self.profile.title_mode="manual"; self.editing=true
  elseif inside(x,y,204,344,510,44) and self.tab=="Title" and self.profile.title_mode=="manual" then self.editing=true
  elseif self.tab=="Banner" and inside(x,y,204,105,160,34) then
   if self.profile.custom_banner then self.pending_delete=self.profile.custom_banner end
   self.profile.banner="auto"; self.profile.custom_banner=nil
  elseif self.tab=="Banner" and inside(x,y,544,105,78,34) then
   self.preset_scroll=math.max(0,self.preset_scroll-1)
  elseif self.tab=="Banner" and inside(x,y,630,105,84,34) then
   local total_rows=math.ceil(#self.presets/3)
   self.preset_scroll=math.min(math.max(0,total_rows-3),self.preset_scroll+1)
  elseif self.tab=="Banner" and y>=150 and y<528 and x>=204 and x<702 then
   local col=math.floor((x-204)/170); local row=math.floor((y-150)/126)+self.preset_scroll
   local index=row*3+col+1
   local name=self.presets[index]
   if name then
    if self.profile.custom_banner then self.pending_delete=self.profile.custom_banner; self.profile.custom_banner=nil end
    self.profile.banner=name
   end
  elseif self.tab=="Banner" and inside(x,y,544,528,170,30) then self:choose_custom_banner()

  elseif self.tab=="Region" and x>=204 and x<=634 then
   local index=math.floor((y-178)/66)+1
   local options={"Auto","NTSC","PAL","Dendy"}
   if options[index] and y>=178 and y<178+4*66 then self.profile.region=options[index] end
  elseif inside(x,y,530,574,94,32) then self:close()
  elseif inside(x,y,638,574,96,32) then self:save()
  end
 elseif e.type=="key_down" and self.editing then
  if e.name=="Backspace" then self.title=utf8_pop(self.title)
  elseif e.name=="Return" then self.editing=false
  elseif e.name=="Escape" then self.editing=false end
 elseif e.type=="text_input" and self.editing then
  self.title=self.title..(e.text or "")
 elseif e.type=="window_close" then self:close()
 end
end
return M
