-- Dolphin-inspired LuaNESPlus frontend.
-- Settings is a dedicated in-app workspace with its own navigation sidebar.
local i18n=require("app.i18n")
local Setup=require("app.setup")
local Settings=require("app.settings")
local UI=require("app.ui_state")
local FS=require("app.fs")
local FileDialog=require("app.file_dialog")
local Formats=require("app.rom_formats")
local Metadata=require("app.rom_metadata")
local Emulator=require("app.emulator")
local Profiles=require("app.game_profiles")
local GameProperties=require("app.game_properties")
local InputEditor=require("app.input_editor")
local InputCapture=require("app.input_capture")
local Gui={}; Gui.__index=Gui
local C={
 bg={248,249,251},white={255,255,255},ink={35,39,46},muted={105,112,122},
 line={218,222,228},blue={49,105,170},blue_soft={230,239,249},
 row={240,242,245},toolbar={244,245,247},green={45,135,86}
}
local function clamp(v,a,b) return math.max(a,math.min(b,v)) end
function Gui.new(platform,settings_path)
 local saved=Settings.load(settings_path)
 local setup=Setup.new(settings_path)
 local self=setmetatable({
  p=platform,path=settings_path,setup=setup,stage=setup.stage,
  page=setup.stage=="complete" and "Games" or "Setup",
  settings_page="Emulation",prefs=UI.validate(saved.preferences),
  games={},status="",hits={},capture=nil,open_dropdown=nil,keyboard_state={},mouse_state={},
  slider=nil,slider_drag=false,scroll=0,selected=nil,window_title="LuaNESPlus",video_warning=false,jit_cache_warning=nil,fps_manual_warning=false,
  fps_limit_text=tostring(UI.validate(saved.preferences).fps_limit),fps_limit_editing=false
 },Gui)
 if self.stage=="complete" then self:scan() end
 if platform.set_video_backend and self.prefs.video_backend~="software" then
  local ok,why=platform:set_video_backend(self.prefs.video_backend,{glsl=self.prefs.opengl_glsl})
  if not ok then self.status="Video backend unavailable: "..tostring(why); self.prefs.video_backend="software" end
 end
 return self
end
function Gui:label(x,y,s,c,dir,maxw)
 s=tostring(s)
 local color=c or C.ink
 maxw=maxw or (1120-x-18)
 if not self.p.text_width or self.p:text_width(s)<=maxw then
  self.p:text(s,x,y,color[1],color[2],color[3],dir)
  return
 end
 local yy=y
 for paragraph in (s.."\n"):gmatch("(.-)\n") do
  local line=""
  for word in paragraph:gmatch("%S+") do
   local candidate=line=="" and word or (line.." "..word)
   if line~="" and self.p:text_width(candidate)>maxw then
    self.p:text(line,x,yy,color[1],color[2],color[3],dir)
    yy=yy+22
    line=word
   else
    line=candidate
   end
  end
  if line~="" then self.p:text(line,x,yy,color[1],color[2],color[3],dir); yy=yy+22 end
 end
end
function Gui:fit(s,maxw)
 s=tostring(s)
 if not self.p.text_width or self.p:text_width(s)<=maxw then return s end
 local ellipsis="..."
 while #s>0 and self.p:text_width(s..ellipsis)>maxw do
  local n=#s-1
  while n>0 do local b=s:byte(n); if not b or b<128 or b>191 then break end; n=n-1 end
  s=s:sub(1,math.max(0,n-1))
 end
 return s..ellipsis
end
function Gui:line_count(s,maxw)
 if not self.p.text_width then return 1 end
 local count=0
 for paragraph in (tostring(s).."\n"):gmatch("(.-)\n") do
  local line=""
  for word in paragraph:gmatch("%S+") do
   local candidate=line=="" and word or (line.." "..word)
   if line~="" and self.p:text_width(candidate)>maxw then
    count=count+1
    line=word
   else
    line=candidate
   end
  end
  count=count+1
 end
 return math.max(1,count)
end
function Gui:hit(x,y,w,h,fn)
 local item={x=x,y=y,w=w,h=h,fn=fn}
 self.hits[#self.hits+1]=item
 return item
end
function Gui:button(x,y,w,h,s,fn,active,quiet)
 if self.p.text_width then w=math.max(w,math.min(self.p:text_width(tostring(s))+24,1120-x-12)) end
 local lines=self:line_count(s,w-20)
 h=math.max(h,lines*22+8)
 local fill=active and C.blue or (quiet and C.toolbar or C.white)
 self.p:rounded_rect(x,y,w,h,4,fill,active and fill or C.line)
 self:label(x+10,y+math.floor((h-lines*22)/2),s,active and C.white or C.ink,nil,w-20)
 self:hit(x,y,w,h,fn)
end
function Gui:dropdown(x,y,w,label,value,choices,apply)
 local needed=self.p.text_width and self.p:text_width(tostring(value))+52 or w
 if self.p.text_width then
  for _,choice in ipairs(choices) do
   local display=type(choice)=="table" and choice.label or tostring(choice)
   needed=math.max(needed,self.p:text_width(display)+24)
  end
 end
 w=math.max(w,math.min(needed,1120-x-12))
 self:label(x,y,label,C.muted,nil,w)
 local top=y+23
 local value_lines=self:line_count(value,w-42)
 local height=math.max(36,value_lines*22+12)
 self.p:rounded_rect(x,top,w,height,4,C.white,C.line)
 self:label(x+10,top+math.floor((height-value_lines*22)/2),value,C.ink,nil,w-42)
 self:label(x+w-22,top+8,"▾",C.muted)
 self:hit(x,top,w,height,function()
  if self.open_dropdown and self.open_dropdown.label==label then
   self.open_dropdown=nil
  else
   self.open_dropdown={label=label,x=x,y=top,w=w,height=height,choices=choices,apply=apply,offset=0}
  end
 end)
end
function Gui:draw_dropdown_overlay()
 local open=self.open_dropdown
 if not open then return end
 local count=#open.choices
 local visible=math.min(count,6)
 local maxh=math.max(32,visible*32)
 local top=open.y+(open.height or 36)
 if top+maxh>748 then top=open.y-maxh end
 open.top=top
 self.p:rounded_rect(open.x,top,open.w,maxh,3,C.white,C.line)
 for row=1,visible do
  local i=(open.offset or 0)+row
  local item=open.choices[i]
  if item then
   local yy=top+(row-1)*32
   local display=type(item)=="table" and item.label or tostring(item)
   self.p:rect(open.x+1,yy+1,open.w-2,31,255,255,255)
   self:label(open.x+10,yy+7,display,C.ink,nil,open.w-20)
   self:hit(open.x,yy,open.w,32,function()
    open.apply(item)
    self.open_dropdown=nil
    self:save()
   end)
  end
 end
end
function Gui:save()
 local ok,err=Settings.save(self.path,{
  language=self.setup.language,games_directory=self.setup.games_directory,
  preferences=self.prefs
 })
 if not ok then self.status=tostring(err) end
end
function Gui:scan()
 self.games={}
 local path=self.setup.games_directory
 if not path then return end
 local results,errors=FS.scan(path,nil)
 local db=Metadata.load_dat("assets/dat/nes-roms.dat")
 for _,entry in ipairs(results) do
  local fallback=entry.member or entry.path:match("([^/\\]+)$") or entry.path
  local auto_title=fallback:gsub("%.[^%.]+$","")
  local meta=Metadata.read(entry.path,FS.read_file)
  local game
  if meta then
   meta=Metadata.resolve(meta,db,auto_title)
   game={title=meta.title,auto_title=meta.title,path=entry.path,member=entry.member,kind=entry.kind,region=meta.region,crc32=meta.crc32,format=meta.format}
  else
   game={title=auto_title,auto_title=auto_title,path=entry.path,member=entry.member,kind=entry.kind,region="Unknown"}
  end
  self.games[#self.games+1]=Profiles.apply(game,Profiles.load(game))
 end
 table.sort(self.games,function(a,b) return a.title:lower()<b.title:lower() end)
 self.status=#self.games.." game(s) found."
 if #errors>0 then self.status=self.status.." "..#errors.." archive(s) need archive support." end
end
function Gui:finish_setup()
 local ok,err=self.setup:finish()
 if not ok then self.status=tostring(err); return end
 self.stage="complete"; self.page="Games"; self:scan()
end
function Gui:draw_setup()
 self:label(42,28,"LuaNESPlus",C.ink)
 self:label(42,74,"First-time setup",C.muted)
 if self.stage=="language" then
  self:label(42,120,"Choose app language",C.ink)
  for i,lang in ipairs(i18n.languages) do
   local col=(i-1)%2; local row=math.floor((i-1)/2)
   self:button(42+col*360,160+row*58,330,44,lang.native,function()
    local ok,err=self.setup:choose_language(lang.code)
    if ok then self.stage="games_directory" else self.status=tostring(err) end
   end)
  end
 else
  self:label(42,122,"Choose your games directory",C.ink)
  self:label(42,164,self.setup.games_directory or "No folder selected",C.muted)
  self:button(42,214,190,42,"Browse for folder",function()
   if self.folder_pending then return end
   self.folder_pending=true
   self.p:choose_folder(self.setup.games_directory,function(path,err)
    self.folder_pending=false
    if path then self.setup:choose_games_directory(path)
    elseif err~="cancelled" then self.status=tostring(err) end
   end)
  end)
  self:button(248,214,170,42,"Finish setup",function() self:finish_setup() end)
 end
 if self.status~="" then self:label(42,690,self.status,{180,65,65}) end
end
function Gui:toolbar()
 -- Compact Dolphin-style toolbar; no placeholder desktop menu strip.
 self.p:rect(0,0,1120,100,244,245,247)
 local items={
  {x=14,w=78,t="Open",fn=function() self:open_rom() end},
  {x=96,w=86,t="Refresh",fn=function() self:scan() end},
  {x=184,w=78,t="Play",fn=function() if self.selected then self:launch_game(self.selected) else self.status="Select a game first." end end},
  {x=264,w=92,t="Stop",fn=function() self:stop_game() end},
  {x=372,w=110,t="Settings",fn=function() if self.page=="Settings" then self.page="Games" else self.page="Settings"; self.settings_page="Emulation" end; self.open_dropdown=nil end},
  {x=490,w=118,t="Graphics",fn=function() if self.page=="Settings" and self.settings_page=="Graphics" then self.page="Games" else self.page="Settings"; self.settings_page="Graphics" end; self.open_dropdown=nil end},
  {x=616,w=142,t="Controllers",fn=function() if self.page=="Controllers" then self.page="Games" else self.page="Controllers" end; self.open_dropdown=nil end},
  {x=770,w=110,t="Credits",fn=function() local ok,err=self.p:open_credits(); if not ok then self.status=tostring(err) end end}
 }
 for _,it in ipairs(items) do self:button(it.x,26,it.w,42,it.t,it.fn,false,true) end
 self.p:line(0,99,1120,0,C.line)
end
function Gui:draw_games()
 self:toolbar()
 self:label(18,116,"Game library",C.ink)
 self:button(884,108,218,32,"Rescan library",function() self:scan() end,false,true)
 self.p:rect(12,150,1096,28,239,241,244)
 self:label(26,157,"Platform",C.muted)
 self:label(126,157,"Banner",C.muted)
 self:label(238,157,"Title",C.muted)
 self:label(650,157,"Region",C.muted)
 self:label(790,157,"Format",C.muted)
 self:label(920,157,"CRC32",C.muted)
 local top,rowh=180,34
 local visible=math.max(1,math.floor((650-top)/rowh))
 for i=self.scroll+1,math.min(#self.games,self.scroll+visible) do
  local g=self.games[i]
  local y=top+(i-self.scroll-1)*rowh
  local bg=(i%2==0) and C.row or C.white
  self.p:rect(12,y,1096,rowh-1,bg[1],bg[2],bg[3])
  self:label(26,y+8,"NES",C.muted)
  if not self.p:draw_image(g.banner_path or "assets/banners/nes.png",163,y+3,27,27) then self.p:rect(163,y+3,27,27,220,222,226) end
  self:label(238,y+8,g.title,C.ink)
  self:label(650,y+8,g.region or "Unknown",C.muted)
  self:label(790,y+8,g.format or "ROM",C.muted)
  self:label(920,y+8,g.crc32 or "—",C.muted)
  local game_hit=self:hit(12,y,1096,rowh,function(e) self.selected=g; if e and (e.clicks or 0)>=2 then self:launch_game(g) else self.status="Selected: "..g.title end end)
  game_hit.game=g
 end
 self.p:line(0,674,1120,0,C.line)
 self:label(16,688,#self.games.." game(s) in your collection",C.muted)
 self:label(360,688,self.status,C.muted)
end
function Gui:settings_sidebar()
 self:toolbar()
 self.p:rect(0,100,1120,660,250,251,252)
 self.p:rect(0,100,220,574,243,245,247)
 self:label(22,120,"SETTINGS",C.muted)
 local tabs={"Emulation","CPU","Audio","Graphics","Interface"}
 for i,t in ipairs(tabs) do
  local y=148+(i-1)*46
  if self.settings_page==t then self.p:rounded_rect(10,y,198,38,4,C.blue_soft,nil) end
  self:label(26,y+10,t,self.settings_page==t and C.blue or C.ink)
  self:hit(10,y,198,38,function() self.settings_page=t; self.open_dropdown=nil end)
 end
 self:label(22,442,"CONTROLLERS",C.muted)
 self:label(26,480,"Configure controllers",C.ink)
 self:hit(10,468,198,42,function() self.page="Controllers"; self.open_dropdown=nil end)
 self:button(24,612,164,36,"Back to library",function() self.page="Games"; self.open_dropdown=nil end,false,true)
 self.p:line(220,100,0,574,C.line)
end
function Gui:draw_settings()
 self:settings_sidebar()
 self:label(250,122,self.settings_page,C.ink)
 if self.settings_page=="Emulation" then
  local engine_labels={jit="JIT Recompiler",interpreter="Interpreter"}
  local engine_choices={{label="JIT Recompiler",value="jit"},{label="Interpreter",value="interpreter"}}
  self:dropdown(250,170,300,"Execution Engine",engine_labels[self.prefs.execution_mode] or "JIT Recompiler",engine_choices,function(item)
   self.prefs.execution_mode=item.value
   self:save()
   self.status="Execution engine set to "..engine_labels[item.value]..". It is applied the next time a cartridge starts."
  end)
  self:dropdown(580,170,300,"Region Override",self.prefs.region_override or "Auto",{"Auto","NTSC","PAL","Dendy"},function(v) self.prefs.region_override=v end)
 elseif self.settings_page=="CPU" then
  local cache_choices={"512KB","1MB","2MB","3MB","4MB","8MB","16MB","24MB"}
  self:dropdown(250,170,300,"JIT Recompiler Cache Size",self.prefs.jit_cache_size or "4MB",cache_choices,function(v)
   if v=="512KB" or v=="1MB" then self.jit_cache_warning=v; return end
   self.prefs.jit_cache_size=v
   self:save()
   self.status="JIT machine-code cache size set to "..v..". It is applied the next time a cartridge starts."
  end)
  self:label(250,250,"JIT mode uses LuaJIT's native trace compiler for the emulator's hot Lua execution paths. Interpreter mode disables trace compilation. Cache size limits the LuaJIT machine-code cache.",C.muted,nil,760)
  self:label(250,340,"The 2A03 core has a 256-entry opcode dispatch, including unofficial opcodes. Cycle and interrupt accuracy still need ROM-suite validation.",C.muted,nil,760)
 elseif self.settings_page=="Audio" then
  local audio_labels={sdl="SDL",openal="OpenAL"}
  self:dropdown(250,170,300,"Audio Backend",audio_labels[self.prefs.audio_backend] or "SDL",{{label="SDL",value="sdl"},{label="OpenAL",value="openal"}},function(item) self.prefs.audio_backend=item.value end)
  self:dropdown(580,170,300,"Sample Rate",tostring(self.prefs.audio_rate).." Hz",{"44100","48000"},function(v) self.prefs.audio_rate=tonumber(v) end)
  self:label(250,270,"Master volume: "..math.floor(self.prefs.volume*100).."%",C.ink)
  self.p:rounded_rect(250,306,620,12,5,C.row,nil)
  self.p:rounded_rect(250,306,620*self.prefs.volume,12,5,C.blue,nil)
  self:hit(240,292,640,42,function(e) self.prefs.volume=clamp((e.x-250)/620,0,1); self.slider_drag=true; self:save() end)
  self.slider={x=250,y=292,w=620}
 elseif self.settings_page=="Graphics" then
  local is_windows=package.config:sub(1,1)==string.char(92)
  local is_macos=jit and jit.os=="OSX"
  local names={software="Software",vulkan="Vulkan",opengl_21="OpenGL 2.1",opengl_33="OpenGL 3.3"}
  local choices={{label="Software",value="software"},{label="Vulkan",value="vulkan"},{label="OpenGL 2.1",value="opengl_21"},{label="OpenGL 3.3",value="opengl_33"}}
  if is_windows then
   names.d3d11="Direct3D 11"
   table.insert(choices,3,{label="Direct3D 11",value="d3d11"})
  end
  if not is_macos then
   names.opengl_44="OpenGL 4.4"; names.opengl_46="OpenGL 4.6"
   choices[#choices+1]={label="OpenGL 4.4",value="opengl_44"}
   choices[#choices+1]={label="OpenGL 4.6",value="opengl_46"}
  end
  self:dropdown(250,170,360,"Video Backend",names[self.prefs.video_backend] or self.prefs.video_backend,choices,function(item)
   local v=item.value
   if v=="software" then self.software_warning=true; return end
   if v=="opengl_21" then self.video_warning=true; return end
   self:apply_video_backend(v,names)
  end)
  self:label(250,250,"The game runs in a separate window and preserves the NES aspect ratio.",C.muted)
  local manual_fps=not self.prefs.fps_limit_auto
  local checkbox_color=manual_fps and C.blue or C.white
  self.p:rounded_rect(250,382,20,20,3,checkbox_color,manual_fps and C.blue or C.line)
  if manual_fps then
   self.p:line(254,392,5,5,C.white)
   self.p:line(259,397,8,-10,C.white)
  end
  self:label(282,382,"Manual FPS Limit",C.ink)
  self:hit(246,376,220,34,function()
   if self.prefs.fps_limit_auto then
    self.fps_manual_warning=true
   else
    self.prefs.fps_limit_auto=true
    self.fps_limit_editing=false
    self:save()
    self.status="FPS mode set to Automatic (NES region timing)."
   end
  end)
  self:label(250,424,"FPS Limit (0 = unlimited)",manual_fps and C.muted or {155,160,168})
  local field_bg=manual_fps and C.white or {235,237,240}
  local field_border=manual_fps and C.line or {225,227,231}
  self.p:rounded_rect(250,448,150,36,4,field_bg,field_border)
  self:label(262,457,self.fps_limit_text or tostring(self.prefs.fps_limit),manual_fps and C.ink or {155,160,168})
  if manual_fps then
   self:hit(250,448,150,36,function()
    self.fps_limit_editing=true
    self.fps_limit_text=""
    self.status="Type an FPS limit from 0 to 1000, then press Enter. 0 disables the cap."
   end)
  end
  if self.prefs.video_backend:match("^opengl_") then
   local forced=self.prefs.video_backend~="opengl_21"
   local checked=forced or self.prefs.opengl_glsl
   self.p:rounded_rect(250,292,20,20,3,C.white,C.line)
   if checked then
    self.p:line(254,302,5,5,C.blue)
    self.p:line(259,307,8,-10,C.blue)
   end
   self:label(282,292,"Use GLSL shaders",C.ink)
   if forced then
    self:label(282,320,"Required by the OpenGL 3.3/4.4/4.6 core profile.",C.muted)
   else
    self:label(282,320,"Off uses the standard fixed-function OpenGL 2.1 pipeline.",C.muted)
    self:hit(246,286,270,34,function()
     local previous=self.prefs.opengl_glsl
     self.prefs.opengl_glsl=not previous
     local ok,why=self.p:set_video_backend("opengl_21",{glsl=self.prefs.opengl_glsl})
     if not ok then
      self.prefs.opengl_glsl=previous
      self.status="Could not switch OpenGL 2.1 mode: "..tostring(why)
      return
     end
     self.prefs.video_backend="opengl_21"; self:save()
     self.status="OpenGL 2.1 rendering mode set to "..(self.prefs.opengl_glsl and "GLSL" or "standard fixed-function").."."
    end)
   end
  end
  if self.prefs.video_backend=="opengl_21" then self:label(250,360,"Legacy compatibility renderer; use only when 3.3/4.6 is unavailable.",{170,90,45}) end
 elseif self.settings_page=="Interface" then
  local language_choices={}
  for _,lang in ipairs(i18n.languages) do language_choices[#language_choices+1]={label=lang.native,code=lang.code} end
  local current=i18n.get(self.setup.language or "en")
  self:dropdown(250,170,300,"Language",current.native,language_choices,function(v)
   self.setup.language=v.code
   self:save()
   self.status="Language preference saved. Some interface strings still need translation resources."
  end)
  self:label(250,250,"Selected language: "..current.name..". UI translations are being added incrementally.",C.muted)
 end
 self:label(250,688,self.status,C.muted)
end
function Gui:draw_controllers()
 self:toolbar()
 self:label(28,122,"Controller configuration",C.ink)
 self:button(950,110,150,34,"Back to library",function() self.page="Games" end,false,true)
 local backend_labels={sdl="SDL Gamepad",xinput="XInput",keyboard_mouse="Keyboard + Mouse"}
 self:dropdown(28,166,300,"Input Backend",backend_labels[self.prefs.input_backend] or "SDL Gamepad",
  {{label="SDL Gamepad",value="sdl"},{label="XInput",value="xinput"},{label="Keyboard + Mouse",value="keyboard_mouse"}},
  function(v)
   self.prefs.input_backend=v.value; self.capture=nil
   self.last_gamepad_buttons=nil; self.last_gamepad_axes=nil
   if self.p.gamepads and self.p.gamepads.set_backend then
    local ok,why=self.p.gamepads:set_backend(v.value)
    if not ok then self.status="Could not activate "..backend_labels[v.value]..": "..tostring(why); self:save(); return end
   end
   self.status="Input source changed to "..backend_labels[v.value]..". Only this backend is active."
  end)
 self:label(28,260,"Keyboard bindings",C.muted)
 for i,key in ipairs({"up","down","left","right","select","start","b","a"}) do
  local col=(i-1)%4; local row=math.floor((i-1)/4)
  self:button(28+col*220,296+row*58,200,42,key:upper().." : "..self:fit(self.prefs.bindings[key],150),
   function()
    self.capture=key; self.last_gamepad_buttons=nil; self.last_gamepad_axes=nil
    self.status="Press a button, move a stick past 0.90, or squeeze a trigger past 0.90 for "..key:upper()
   end,self.capture==key)
  self.hits[#self.hits].binding=key
 end
 local devices=(self.prefs.input_backend~="keyboard_mouse" and self.p.gamepads) and self.p.gamepads:list(self.prefs.input_backend) or {}
 self:label(28,442,"Detected gamepads: "..#devices,C.ink)
 for i,name in ipairs(devices) do self:label(28,472+(i-1)*24,name,C.muted) end
 local state=(self.prefs.input_backend~="keyboard_mouse" and self.p.gamepads) and self.p.gamepads:poll(self.prefs.input_backend) or nil
 if state then
  for name,pressed in pairs(state.buttons or {}) do
   if pressed and not (self.last_gamepad_buttons and self.last_gamepad_buttons[name]) and self.capture then
    self.prefs.bindings[self.capture]="Gamepad:"..name
    self.capture=nil; self:save(); self.status="Controller button mapping saved."
    break
   end
  end
  if self.capture then
   local chosen=InputCapture.choose(self.last_gamepad_axes,state.axes,0.90)
   if chosen then
    self.prefs.bindings[self.capture]=chosen
    self.capture=nil; self:save()
    self.status="Analog mapping saved: "..chosen.." (first direction above 0.90)."
   end
  end
  self.last_gamepad_buttons=state.buttons or {}
  self.last_gamepad_axes=state.axes or {}
  self:label(480,442,"Live controller inputs:",C.ink)
  local shown={}
  for name,pressed in pairs(state.buttons or {}) do if pressed then shown[#shown+1]=name end end
  table.sort(shown)
  self:label(480,472,#shown>0 and table.concat(shown,", ") or "No buttons pressed",C.muted)
  local active_axes={}
  for name,value in pairs(state.axes or {}) do if math.abs(value or 0)>0.05 then active_axes[#active_axes+1]=name.." "..string.format("%.2f",value) end end
  table.sort(active_axes)
  self:label(480,506,#active_axes>0 and table.concat(active_axes,", ") or "Axes centered",C.muted)
 elseif self.p.gamepads and self.p.gamepads.error and self.p.gamepads:error(self.prefs.input_backend) then
  self:label(28,506,"Backend unavailable: "..tostring(self.p.gamepads:error(self.prefs.input_backend)),{180,65,65},nil,900)
 end
 self:label(28,688,self.status,C.muted)
end
function Gui:open_rom()
 if self.open_rom_pending then return end
 self.open_rom_pending=true
 local ok,path,dialog_error=pcall(FileDialog.choose,self.setup.games_directory)
 self.open_rom_pending=false
 if not ok then self.status="Could not open ROM picker: "..tostring(path); return end
 if not path then
  if dialog_error~="cancelled" then self.status=tostring(dialog_error or "File selection failed.") end
  return
 end
 if not Formats.is_rom(path) then self.status="Please select a supported NES cartridge image (.nes, .fds, .nez, .unf or .unif)."; return end
 local meta,read_error=Metadata.read(path,FS.read_file)
 if not meta then self.status="Could not read ROM: "..tostring(read_error); return end
 local fallback=path:gsub("[/\\]+","/"):match("([^/]+)$") or path
 local auto_title=fallback:gsub("%.[^%.]+$","")
 meta=Metadata.resolve(meta,Metadata.load_dat("assets/dat/nes-roms.dat"),auto_title)
 local game={title=meta.title,auto_title=meta.title,path=path,kind="rom",region=meta.region,crc32=meta.crc32,format=meta.format}
 game=Profiles.apply(game,Profiles.load(game))
 local found=false
 for i,entry in ipairs(self.games) do
  if entry.path==path and not entry.member then self.games[i]=game; found=true; break end
 end
 if not found then self.games[#self.games+1]=game end
 table.sort(self.games,function(a,b) return a.title:lower()<b.title:lower() end)
 self.selected=game; self.page="Games"; self:launch_game(game)
end
function Gui:launch_game(game)
 if not game or type(game.path)~="string" then self.status="No valid cartridge selected."; return end
 if game.member then self.status="This archive entry must be extracted before it can be launched."; return end
 self:stop_game(false)
 local ok,core_or_error=pcall(Emulator.new,game.path,self.p,self.prefs,game.region_override)
 if not ok then
  self.core=nil
  self.status="Could not start "..tostring(game.title)..": "..tostring(core_or_error)
  return
 end
 self.core=core_or_error
 self.running_game=game
 self.status="Running: "..tostring(game.title)
 if self.core.audio_error then self.status=self.status.." (audio unavailable: "..tostring(self.core.audio_error)..")" end
end
function Gui:shutdown()
 if self.game_properties then self.game_properties:close(); self.game_properties=nil end
 if self.input_editor_window then self.input_editor_window:close(); self.input_editor_window=nil end
 self:stop_game(false)
end
function Gui:stop_game(update_status)
 if self.core then
  pcall(self.core.shutdown,self.core)
  self.core=nil
 end
 if self.p.video and self.p.video.close_window then pcall(self.p.video.close_window,self.p.video) end
 self.running_game=nil
 if update_status~=false then self.status="Emulation stopped." end
end
function Gui:update()
 if not self.core then return end
 local gamepad=(self.p.gamepads and self.prefs.input_backend~="keyboard_mouse") and self.p.gamepads:poll(self.prefs.input_backend) or nil
 local ok,err=pcall(function()
  self.core:update_input(gamepad)
  local stepped,step_error=self.core:step()
  if not stepped then error(step_error or "Frame execution failed") end
 end)
 if not ok then
  self:stop_game(false)
  self.status="Emulation stopped after an error: "..tostring(err)
 end
end
function Gui:apply_video_backend(backend,names)
 local ok,why=self.p:set_video_backend(backend,{glsl=self.prefs.opengl_glsl})
 if not ok then self.status="Could not switch renderer: "..tostring(why); return end
 self.prefs.video_backend=backend; self:save()
 self.status="Video backend set to "..((names and names[backend]) or backend)..". The game window will use it when a frame is presented."
end
function Gui:draw_software_warning()
 if not self.software_warning then return end
 local x,y,w,h=300,245,520,220
 self.p:rounded_rect(x,y,w,h,7,{255,255,255},{185,192,202})
 self.p:rect(x+1,y+1,w-2,42,246,247,249)
 self:label(x+18,y+14,"Software Renderer Warning",C.ink)
 self:label(x+20,y+68,"Software renderer may slow down gameplay, it is recommended",C.ink,nil,480)
 self:label(x+20,y+94,"you use OpenGL as it is much faster while being usable on all systems.",C.ink,nil,480)
 self:button(x+250,y+156,116,36,"Cancel",function() self.software_warning=false end,false,true)
 self:button(x+378,y+156,122,36,"Use",function()
  self.software_warning=false
  self:apply_video_backend("software",{software="Software"})
 end,true)
end
function Gui:draw_video_warning()
 if not self.video_warning then return end
 local x,y,w,h=300,245,520,220
 self.p:rounded_rect(x,y,w,h,7,{255,255,255},{185,192,202})
 self.p:rect(x+1,y+1,w-2,42,246,247,249)
 self:label(x+18,y+14,"Legacy OpenGL warning",C.ink)
 self:label(x+20,y+68,"OpenGL 2.1 is a legacy compatibility profile.",C.ink)
 self:label(x+20,y+96,"It supports GLSL 1.20 or the standard fixed-function pipeline.",C.muted)
 self:button(x+250,y+156,116,36,"Cancel",function() self.video_warning=false end,false,true)
 self:button(x+378,y+156,122,36,"Use",function()
  self.video_warning=false
  self:apply_video_backend("opengl_21",{opengl_21="OpenGL 2.1"})
 end,true)
end
function Gui:draw_fps_manual_warning()
 if not self.fps_manual_warning then return end
 local x,y,w,h=270,220,580,300
 self.p:rounded_rect(x,y,w,h,7,{255,255,255},{185,192,202})
 self.p:rect(x+1,y+1,w-2,42,246,247,249)
 self:label(x+18,y+14,"Manual FPS Limit Warning",C.ink)
 self:label(x+22,y+72,"Changing the FPS setting from automatic may make specific NES Games that use the FPS instead of CPU clock rates run faster or slower than usual! Use this only on games you know use CPU Clocks for timers.",C.ink,nil,w-44)
 self:button(x+300,y+238,116,36,"Cancel",function()
  self.fps_manual_warning=false
 end,false,true)
 self.hits[#self.hits].fps_modal=true
 self:button(x+428,y+238,122,36,"Confirm",function()
  self.fps_manual_warning=false
  self.prefs.fps_limit_auto=false
  self.fps_limit_text=tostring(self.prefs.fps_limit)
  self:save()
  self.status="Manual FPS limit enabled. Check game timing if gameplay speed seems unusual."
 end,true)
 self.hits[#self.hits].fps_modal=true
end
function Gui:draw_jit_cache_warning()
 local value=self.jit_cache_warning
 if not value then return end
 local x,y,w,h=300,245,520,220
 self.p:rounded_rect(x,y,w,h,7,{255,255,255},{185,192,202})
 self.p:rect(x+1,y+1,w-2,42,246,247,249)
 self:label(x+18,y+14,"Small JIT Cache Warning",C.ink)
 self:label(x+20,y+68,value.." is a very small cache and may cause frequent recompilation or reduced performance.",C.ink,nil,470)
 self:label(x+20,y+120,"Use this only on older systems with very limited memory.",C.muted,nil,470)
 self:button(x+250,y+156,116,36,"Cancel",function() self.jit_cache_warning=nil end,false,true)
 self:button(x+378,y+156,122,36,"Use",function()
  self.prefs.jit_cache_size=value
  self.jit_cache_warning=nil
  self:save()
  self.status="JIT cache size set to "..value..". It is applied the next time a cartridge starts."
 end,true)
end
function Gui:input_values()
 local values={}
 local inputs={}
 local keys={"W","A","S","D","I","Return","P","O","Space","Up","Down","Left","Right","J","K","L","U"}
 for _,name in ipairs(keys) do
  local value=(self.keyboard_state and self.keyboard_state[name]) and 1 or 0
  local key="Key:"..name
  values[key]=value; values[name]=value
  inputs[#inputs+1]={name=key,value=value}
 end
 for _,name in ipairs({"Left","Middle","Right"}) do
  local value=(self.prefs.input_backend=="keyboard_mouse" and self.mouse_state[name]) and 1 or 0
  values["Mouse:"..name]=value
  inputs[#inputs+1]={name="Mouse:"..name,value=value}
 end
 local state=(self.prefs.input_backend~="keyboard_mouse" and self.p.gamepads) and self.p.gamepads:poll(self.prefs.input_backend) or nil
 local gamepad_buttons={"south","east","west","north","back","guide","start","left-stick","right-stick",
  "left-shoulder","right-shoulder","dpad-up","dpad-down","dpad-left","dpad-right",
  "left-stick-x-","left-stick-x+","left-stick-y-","left-stick-y+",
  "right-stick-x-","right-stick-x+","right-stick-y-","right-stick-y+","left-trigger","right-trigger"}
 local known={}
 for _,name in ipairs(gamepad_buttons) do
  known[name]=true
  local value=state and state.buttons and state.buttons[name] and 1 or 0
  local key="Gamepad:"..name
  values[key]=value; inputs[#inputs+1]={name=key,value=value}
 end
 if state and state.buttons then
  local extras={}
  for name in pairs(state.buttons) do if not known[name] then extras[#extras+1]=name end end
  table.sort(extras)
  for _,name in ipairs(extras) do
   local key="Gamepad:"..name
   local value=state.buttons[name] and 1 or 0
   values[key]=value; inputs[#inputs+1]={name=key,value=value}
  end
 end
 local axes={"left_x","left_y","right_x","right_y","left_trigger","right_trigger"}
 local axis_seen={}
 for _,name in ipairs(axes) do axis_seen[name]=true end
 if state and state.axes then
  local extras={}
  for name in pairs(state.axes) do if not axis_seen[name] then extras[#extras+1]=name end end
  table.sort(extras)
  for _,name in ipairs(extras) do axes[#axes+1]=name end
 end
 for _,name in ipairs(axes) do
  local axis=state and state.axes and tonumber(state.axes[name]) or 0
  local positive="Axis:"..name.."+"
  local negative="Axis:"..name.."-"
  values[positive]=math.max(0,axis)
  values[negative]=math.max(0,-axis)
  inputs[#inputs+1]={name=positive,value=values[positive]}
  if name~="left_trigger" and name~="right_trigger" then inputs[#inputs+1]={name=negative,value=values[negative]} end
 end
 table.sort(inputs,function(a,b) return a.name<b.name end)
 return inputs
end
function Gui:open_input_editor(binding)
 if self.input_editor_window then self.input_editor_window:close() end
 local expression=self.prefs.bindings[binding] or ""
 local window,err=InputEditor.new(self.p,binding,expression,function() return self:input_values() end,
  function(name,value)
   self.prefs.bindings[name]=value
   self:save()
   self.status="Saved input expression for "..name:upper().."."
  end,function() self.input_editor_window=nil end)
 if not window then self.status=tostring(err); return end
 self.input_editor_window=window
end
function Gui:open_game_properties(game)
 if self.game_properties then self.game_properties:close() end
 local source=game.profile or Profiles.load(game)
 local profile={}; for key,value in pairs(source) do profile[key]=value end
 local window,err=GameProperties.new(self.p,game,profile,function(updated)
  self.selected=updated
  table.sort(self.games,function(a,b) return a.title:lower()<b.title:lower() end)
  self.status="Saved properties for "..updated.title.."."
 end,function() self.game_properties=nil end)
 if not window then self.status=tostring(err); return end
 self.game_properties=window
end
function Gui:draw()
 self.hits={}; self.slider=nil
 self.p:begin()
 if self.page=="Setup" then self:draw_setup()
 elseif self.page=="Settings" then self:draw_settings()
 elseif self.page=="Controllers" then self:draw_controllers()
 else self:draw_games() end
 self:draw_dropdown_overlay()
 self:draw_video_warning()
 self:draw_software_warning()
 self:draw_jit_cache_warning()
 self:draw_fps_manual_warning()
 self.p:present()
 if self.game_properties then self.game_properties:draw() end
 if self.input_editor_window then self.input_editor_window:draw() end
end
function Gui:handle(e)
 if e.type=="quit" then return false end
 if e.type=="game_mouse_down" or e.type=="game_mouse_up" then
  local down=e.type=="game_mouse_down"
  self.mouse_state[e.name]=down
  if self.core then self.core:set_mouse(e.name,down) end
  return true
 end
 if e.type=="input_editor_closed" then
  if self.input_editor_window then self.input_editor_window:close() end
  self.input_editor_window=nil
  return true
 end
 if e.type=="input_editor_mouse_down" or e.type=="input_editor_key_down" or e.type=="input_editor_key_up" or e.type=="input_editor_text_input" or e.type=="input_editor_wheel" then
  if self.input_editor_window then
   local kind=e.type:gsub("^input_editor_","")
   local mapped={mouse_down="mouse_down",key_down="key_down",key_up="key_up",text_input="text_input",wheel="mouse_wheel"}
   if kind=="key_down" or kind=="key_up" then self.keyboard_state[e.name]=kind=="key_down" end
   self.input_editor_window:handle({type=mapped[kind] or kind,x=e.x,y=e.y,name=e.name,text=e.text})
  end
  return true
 end
 if e.type=="game_properties_closed" then
  if self.game_properties then self.game_properties:close() end
  self.game_properties=nil
  return true
 end
 if e.type=="game_properties_mouse_down" or e.type=="game_properties_key_down" or e.type=="game_properties_text_input" or e.type=="game_properties_wheel" then
  if self.game_properties then
   local kind=e.type:gsub("^game_properties_","")
   local mapped={mouse_down="mouse_down",key_down="key_down",text_input="text_input",wheel="mouse_wheel"}
   self.game_properties:handle({type=mapped[kind] or kind,x=e.x,y=e.y,name=e.name,text=e.text})
  end
  return true
 end
 if e.type=="mouse_down" and self.fps_manual_warning then
  self.mouse_down=true
  for i=#self.hits,1,-1 do
   local h=self.hits[i]
   if h.fps_modal and e.x>=h.x and e.x<=h.x+h.w and e.y>=h.y and e.y<=h.y+h.h then
    h.fn(e)
    break
   end
  end
  return true
 elseif e.type=="mouse_down" then
  self.mouse_down=true
  for i=#self.hits,1,-1 do
   local h=self.hits[i]
   if e.x>=h.x and e.x<=h.x+h.w and e.y>=h.y and e.y<=h.y+h.h then h.fn(e); break end
  end
 elseif e.type=="mouse_wheel" and self.open_dropdown then
  local open=self.open_dropdown
  open.offset=clamp((open.offset or 0)-math.floor(e.y or 0),0,math.max(0,#open.choices-6))
 elseif e.type=="key_down" or e.type=="key_up" then
  if self.fps_limit_editing and not self.prefs.fps_limit_auto and e.type=="key_down" then
   if e.name=="Return" then
    local value=tonumber(self.fps_limit_text)
    if value and value==math.floor(value) and value>=0 and value<=1000 then
     self.prefs.fps_limit=value; self.fps_limit_text=tostring(value); self:save(); self.status=value==0 and "Manual FPS cap disabled." or ("Manual FPS limit set to "..value..".")
    else self.status="Enter a whole number from 0 to 1000." end
    self.fps_limit_editing=false
   elseif e.name=="Escape" then self.fps_limit_editing=false; self.fps_limit_text=tostring(self.prefs.fps_limit)
   elseif e.name=="Backspace" then self.fps_limit_text=(self.fps_limit_text or ""):sub(1,-2)
   elseif e.name and e.name:match("^%d$") and #(self.fps_limit_text or "")<4 then self.fps_limit_text=(self.fps_limit_text or "")..e.name end
   return true
  end
  self.keyboard_state[e.name]=e.type=="key_down"
  if self.core then self.core:set_key(e.name,e.type=="key_down") end
  if e.type=="key_down" and self.capture and self.prefs.input_backend=="keyboard_mouse" then
   self.prefs.bindings[self.capture]=e.name; self.capture=nil; self:save(); self.status="Mapping saved."
  end
 elseif e.type=="game_window_closed" then
  self:stop_game()
 elseif e.type=="mouse_right" then
  for i=#self.hits,1,-1 do
   local h=self.hits[i]
   if h.game and e.x>=h.x and e.x<=h.x+h.w and e.y>=h.y and e.y<=h.y+h.h then
    self.selected=h.game; self:open_game_properties(h.game); break
   elseif h.binding and e.x>=h.x and e.x<=h.x+h.w and e.y>=h.y and e.y<=h.y+h.h then
    self:open_input_editor(h.binding); break
   end
  end
 elseif e.type=="mouse_up" then
  if self.slider_drag then self:save() end
  self.mouse_down=false; self.slider_drag=false
 elseif e.type=="mouse_move" and self.mouse_down and self.slider and self.slider_drag then
  local s=self.slider
  self.prefs.volume=clamp((e.x-s.x)/s.w,0,1)
 end
 return true
end
return Gui
