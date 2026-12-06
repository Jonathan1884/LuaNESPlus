-- Minimal SDL3 + SDL_ttf UI layer for LuaJIT x86.
-- Runtime DLLs: SDL3.dll, SDL3_ttf.dll and SDL3_image.dll. Font: assets/fonts/NotoSans-Regular.ttf.
local ffi=require("ffi")
local FolderDialog=require("app.folder_dialog")
ffi.cdef[[
typedef unsigned char Uint8; typedef unsigned int Uint32; typedef unsigned long long Uint64;
typedef struct SDL_Window SDL_Window; typedef struct SDL_Renderer SDL_Renderer;
typedef struct SDL_AudioStream SDL_AudioStream;
typedef struct SDL_AudioSpec { Uint32 format; int channels; int freq; } SDL_AudioSpec;
typedef struct SDL_Texture SDL_Texture; typedef struct SDL_Surface SDL_Surface; typedef struct TTF_Font TTF_Font;
typedef struct SDL_FRect { float x,y,w,h; } SDL_FRect;
typedef struct SDL_Color { Uint8 r,g,b,a; } SDL_Color;
typedef struct SDL_MouseMotionEvent { Uint32 type; Uint32 reserved; Uint64 timestamp; Uint32 windowID; Uint32 which; Uint32 state; float x,y,xrel,yrel; } SDL_MouseMotionEvent;
typedef struct SDL_MouseButtonEvent {
 Uint32 type; Uint32 reserved; Uint64 timestamp; Uint32 windowID; Uint32 which;
 Uint8 button; bool down; Uint8 clicks; Uint8 padding; float x,y;
} SDL_MouseButtonEvent;
typedef struct SDL_KeyboardEvent {
 Uint32 type; Uint32 reserved; Uint64 timestamp; Uint32 windowID; Uint32 which;
 int scancode; int key; unsigned short mod; unsigned short raw; bool down; bool repeat;
} SDL_KeyboardEvent;
typedef struct SDL_WindowEvent { Uint32 type; Uint32 reserved; Uint64 timestamp; Uint32 windowID; } SDL_WindowEvent;
typedef struct SDL_TextInputEvent { Uint32 type; Uint32 reserved; Uint64 timestamp; Uint32 windowID; const char *text; } SDL_TextInputEvent;
typedef struct SDL_MouseWheelEvent { Uint32 type; Uint32 reserved; Uint64 timestamp; Uint32 windowID; Uint32 which; float x,y; int direction; float mouse_x,mouse_y; } SDL_MouseWheelEvent;
typedef union SDL_Event { Uint32 type; SDL_MouseMotionEvent motion; SDL_MouseButtonEvent button; SDL_KeyboardEvent key; SDL_WindowEvent window; SDL_MouseWheelEvent wheel; SDL_TextInputEvent text; Uint8 padding[128]; } SDL_Event;
bool SDL_Init(Uint32 flags); void SDL_Quit(void); const char *SDL_GetError(void);
Uint64 SDL_GetPerformanceCounter(void); Uint64 SDL_GetPerformanceFrequency(void);
SDL_AudioStream *SDL_OpenAudioDeviceStream(Uint32, const SDL_AudioSpec*, void*, void*);
bool SDL_PutAudioStreamData(SDL_AudioStream*, const void*, int);
bool SDL_ResumeAudioStreamDevice(SDL_AudioStream*);
bool SDL_SetAudioStreamGain(SDL_AudioStream*, float);
void SDL_DestroyAudioStream(SDL_AudioStream*);
Uint32 SDL_GetWindowID(SDL_Window*);
SDL_Window *SDL_CreateWindow(const char*,int,int,Uint32); SDL_Renderer *SDL_CreateRenderer(SDL_Window*,const char*); void SDL_GetWindowSize(SDL_Window*,int*,int*);
void SDL_DestroyWindow(SDL_Window*); void SDL_DestroyRenderer(SDL_Renderer*); bool SDL_StartTextInput(SDL_Window*); bool SDL_StopTextInput(SDL_Window*);
bool SDL_PollEvent(SDL_Event*); bool SDL_SetRenderDrawColor(SDL_Renderer*,Uint8,Uint8,Uint8,Uint8);
bool SDL_RenderClear(SDL_Renderer*); bool SDL_RenderFillRect(SDL_Renderer*,const SDL_FRect*);
bool SDL_RenderPresent(SDL_Renderer*); bool SDL_RenderLine(SDL_Renderer*,float,float,float,float); bool SDL_RenderTexture(SDL_Renderer*,SDL_Texture*,const SDL_FRect*,const SDL_FRect*);
void SDL_DestroyTexture(SDL_Texture*); SDL_Texture *SDL_CreateTextureFromSurface(SDL_Renderer*,SDL_Surface*);
bool SDL_GetTextureSize(SDL_Texture*,float*,float*);
void SDL_DestroySurface(SDL_Surface*); void SDL_Delay(Uint32);
bool TTF_Init(void); void TTF_Quit(void); bool TTF_SetFontDirection(TTF_Font*,int); void TTF_SetFontStyle(TTF_Font*,int); TTF_Font *TTF_OpenFont(const char*,float); void TTF_CloseFont(TTF_Font*); bool TTF_AddFallbackFont(TTF_Font*,TTF_Font*);
SDL_Surface *TTF_RenderText_Blended(TTF_Font*,const char*,unsigned int,SDL_Color);
bool TTF_GetStringSize(TTF_Font*,const char*,unsigned int,int*,int*);
]]
local M={}
local function geterr(lib) local p=lib.SDL_GetError(); return p~=nil and ffi.string(p) or "unknown SDL error" end
function M.new()
 local ok,sdl=pcall(ffi.load,"SDL3"); if not ok then return nil,"SDL3.dll: "..tostring(sdl) end
 local tok,ttf=pcall(ffi.load,"SDL3_ttf"); if not tok then return nil,"SDL3_ttf.dll: "..tostring(ttf) end
 -- SDL_INIT_AUDIO (0x10), SDL_INIT_VIDEO (0x20), SDL_INIT_GAMEPAD (0x2000).
 if not sdl.SDL_Init(0x2030) then return nil,"SDL_Init: "..geterr(sdl) end
 if not ttf.TTF_Init() then sdl.SDL_Quit(); return nil,"TTF_Init: "..geterr(sdl) end
 local win=sdl.SDL_CreateWindow("LuaNESPlus",1120,760,0x20)
 if win==nil then ttf.TTF_Quit(); sdl.SDL_Quit(); return nil,"SDL_CreateWindow: "..geterr(sdl) end
 local renderer=sdl.SDL_CreateRenderer(win,"software")
 if renderer==nil then sdl.SDL_DestroyWindow(win); ttf.TTF_Quit(); sdl.SDL_Quit(); return nil,"SDL_CreateRenderer: "..geterr(sdl) end
 local image_ok,image=pcall(ffi.load,"SDL3_image")
 local self=setmetatable({sdl=sdl,ttf=ttf,image=image_ok and image or nil,window=win,window_id=tonumber(sdl.SDL_GetWindowID(win)),renderer=renderer,textures={},image_textures={},font_path=nil},{__index=M})
 local candidates={"assets/fonts/NotoSans-Regular.ttf",
  os.getenv("WINDIR") and os.getenv("WINDIR").."\\Fonts\\segoeui.ttf" or nil,
  os.getenv("WINDIR") and os.getenv("WINDIR").."\\Fonts\\arial.ttf" or nil}
 for _,path in ipairs(candidates) do if path then
  local font=ttf.TTF_OpenFont(path,18)
  if font~=nil then self.font=font; self.font_path=path; break end
 end end
 if self.font==nil then
  sdl.SDL_DestroyRenderer(renderer); sdl.SDL_DestroyWindow(win); ttf.TTF_Quit(); sdl.SDL_Quit()
  return nil,"No font found. Bundle assets/fonts/NotoSans-Regular.ttf."
 end
 self.fallback_fonts={}
 local fallback_paths={"assets/fonts/NotoSansCJK-Regular.ttc","assets/fonts/NotoSansArabic-Regular.ttf","assets/fonts/NotoSansHebrew-Regular.ttf"}
 for _,path in ipairs(fallback_paths) do
  local fallback=ttf.TTF_OpenFont(path,18)
  if fallback~=nil then
   if ttf.TTF_AddFallbackFont(self.font,fallback) then self.fallback_fonts[#self.fallback_fonts+1]=fallback
   else ttf.TTF_CloseFont(fallback) end
  end
 end
 local Video=require("app.video")
 local video,video_err=Video.new(self,{backend="software"})
 if not video then
  for _,texture in pairs(self.textures) do sdl.SDL_DestroyTexture(texture) end
  for _,font in ipairs(self.fallback_fonts) do ttf.TTF_CloseFont(font) end
  ttf.TTF_CloseFont(self.font); sdl.SDL_DestroyRenderer(renderer); sdl.SDL_DestroyWindow(win)
  ttf.TTF_Quit(); sdl.SDL_Quit()
  return nil,"Video backend initialization: "..tostring(video_err)
 end
 self.video=video
 local okpad,Gamepads=pcall(require,"app.gamepad_manager")
 if okpad then
  local okgame,pad=pcall(Gamepads.new,sdl,win)
  if okgame then self.gamepads=pad else self.gamepad_error=tostring(pad) end
 else self.gamepad_error=tostring(Gamepads) end
 return self
end
function M:open_audio_stream(rate)
 if self.audio_stream then self:close_audio_stream() end
 local spec=ffi.new("SDL_AudioSpec",{0x8120,1,tonumber(rate) or 44100}) -- AUDIO_F32 little-endian, mono
 local stream=self.sdl.SDL_OpenAudioDeviceStream(0xffffffff,spec,nil,nil)
 if stream==nil then return nil,"Could not open SDL playback stream: "..geterr(self.sdl) end
 if not self.sdl.SDL_ResumeAudioStreamDevice(stream) then
  self.sdl.SDL_DestroyAudioStream(stream)
  return nil,"Could not start SDL playback stream: "..geterr(self.sdl)
 end
 self.audio_stream=stream
 return true
end
function M:queue_audio(data,sample_count,volume)
 if not self.audio_stream then return nil,"SDL audio stream is not open" end
 if type(data)~="string" or #data~=sample_count*4 then return nil,"Invalid float audio buffer" end
 if not self.sdl.SDL_SetAudioStreamGain(self.audio_stream,math.max(0,math.min(1,tonumber(volume) or 1))) then
  return nil,"Could not set SDL audio gain: "..geterr(self.sdl)
 end
 if not self.sdl.SDL_PutAudioStreamData(self.audio_stream,data,#data) then
  return nil,"Could not queue SDL audio: "..geterr(self.sdl)
 end
 return true
end
function M:close_audio_stream()
 if self.audio_stream then self.sdl.SDL_DestroyAudioStream(self.audio_stream); self.audio_stream=nil end
end
function M:scale()
 -- Layout coordinates are proportional to the current client area.
 -- Keep glyphs uniformly scaled, while controls and hit regions follow
 -- the actual width/height ratios (including 21:9 and portrait windows).
 local w,h=ffi.new("int[1]"),ffi.new("int[1]")
 self.sdl.SDL_GetWindowSize(self.window,w,h)
 local sx=math.max(0.1,w[0]/1120)
 local sy=math.max(0.1,h[0]/760)
 return sx,sy
end
function M:to_ui(x,y)
 local sx,sy=self:scale()
 return x/sx,y/sy
end
function M:rect(x,y,w,h,r,g,b)
 local sx,sy=self:scale()
 self.sdl.SDL_SetRenderDrawColor(self.renderer,r,g,b,255)
 self.sdl.SDL_RenderFillRect(self.renderer,ffi.new("SDL_FRect",{x*sx,y*sy,w*sx,h*sy}))
end
function M:rounded_rect(x,y,w,h,r,fill,border)
 local c=fill or {255,255,255}; r=math.max(0,math.min(r,math.floor(math.min(w,h)/2)))
 for row=0,h-1 do
  local inset=0
  if row<r then inset=r-math.floor(math.sqrt(math.max(0,r*r-(r-row)*(r-row))))
  elseif row>=h-r then local d=h-1-row; inset=r-math.floor(math.sqrt(math.max(0,r*r-(r-d)*(r-d)))) end
  self:rect(x+inset,y+row,w-2*inset,1,c[1],c[2],c[3])
  if border then
   self:rect(x+inset,y+row,1,1,border[1],border[2],border[3])
   self:rect(x+w-inset-1,y+row,1,1,border[1],border[2],border[3])
  end
 end
 if border then
  self:rect(x+r,y,w-2*r,1,border[1],border[2],border[3])
  self:rect(x+r,y+h-1,w-2*r,1,border[1],border[2],border[3])
 end
end
function M:line(x,y,w,h,c) local sx,sy=self:scale(); self.sdl.SDL_SetRenderDrawColor(self.renderer,c[1],c[2],c[3],255); self.sdl.SDL_RenderLine(self.renderer,x*sx,y*sy,(x+w)*sx,(y+h)*sy) end
function M:text_width(value)
 local w,h=ffi.new("int[1]"),ffi.new("int[1]")
 if not self.ttf.TTF_GetStringSize(self.font,value,0,w,h) then return #value*9 end
 return w[0]
end
function M:text(value,x,y,r,g,b,direction)
 local rtl=direction=="rtl"
 self.ttf.TTF_SetFontDirection(self.font,rtl and 1 or 0)
 local key=value.."|"..r..","..g..","..b.."|"..tostring(direction or "ltr")
 local texture=self.textures[key]; local w,h=0,0
 if texture==nil then
  local wp,hp=ffi.new("int[1]"),ffi.new("int[1]")
  if not self.ttf.TTF_GetStringSize(self.font,value,0,wp,hp) then self.ttf.TTF_SetFontDirection(self.font,0); return end
  local surface=self.ttf.TTF_RenderText_Blended(self.font,value,0,ffi.new("SDL_Color",{r,g,b,255}))
  if surface==nil then self.ttf.TTF_SetFontDirection(self.font,4); return end
  texture=self.sdl.SDL_CreateTextureFromSurface(self.renderer,surface); self.sdl.SDL_DestroySurface(surface)
  if texture==nil then self.ttf.TTF_SetFontDirection(self.font,4); return end
  self.textures[key]=texture; w,h=wp[0],hp[0]
 else
  local wp,hp=ffi.new("int[1]"),ffi.new("int[1]")
  if not self.ttf.TTF_GetStringSize(self.font,value,0,wp,hp) then return end
  w,h=wp[0],hp[0]
 end
 local sx,sy=self:scale()
 local text_scale=math.min(sx,sy)
 self.sdl.SDL_RenderTexture(self.renderer,texture,nil,ffi.new("SDL_FRect",{x*sx,y*sy,w*text_scale,h*text_scale}))
 self.ttf.TTF_SetFontDirection(self.font,4)
end
function M:draw_image(path,x,y,w,h)
 if not self.image then return false end
 local texture=self.image_textures[path]
 if texture==nil then
  local ok,value=pcall(self.image.IMG_LoadTexture,self.renderer,path)
  if not ok or value==nil then return false end
  texture=value; self.image_textures[path]=texture
 end
 local sx,sy=self:scale()
 return self.sdl.SDL_RenderTexture(self.renderer,texture,nil,ffi.new("SDL_FRect",{x*sx,y*sy,w*sx,h*sy}))
end
function M:begin()
 self.sdl.SDL_SetRenderDrawColor(self.renderer,245,246,248,255); self.sdl.SDL_RenderClear(self.renderer)
end
function M:present() self.sdl.SDL_RenderPresent(self.renderer) end
-- Emulator-core contract: pixels is a width*height byte string of palette indices.
-- Palette is an array of {r,g,b} triples. Call between begin() and present().
function M:set_video_backend(backend,options)
 local Video=require("app.video")
 local old=self.video
 options=options or {}
 local next_video,why=Video.new(self,{backend=backend,glsl=options.glsl})
 if not next_video then return nil,why end
 self.video=next_video
 if old then old:shutdown() end
 return true
end
function M:present_indexed_frame(pixels,width,height,palette)
 if not self.video then return nil,"Video backend is not initialized" end
 local ok,err=self.video:upload_indexed(pixels,width,height,palette)
 if not ok then return nil,err end
 return self.video:draw_frame()
end
function M:poll()
 local e=ffi.new("SDL_Event")
 if not self.sdl.SDL_PollEvent(e) then return nil end
 if e.type==0x100 then return {type="quit"} end
 if e.type==0x210 then
  local id=tonumber(e.window.windowID)
  if self.video and self.video.game_window_id and id==self.video.game_window_id then return {type="game_window_closed"} end
  if self.credits and id==self.credits.id then self:close_credits(); return {type="credits_closed"} end
  if id==self.window_id then return {type="quit"} end
 end
 local function key_name(key)
  local names={[13]="Return",[27]="Escape",[32]="Space",[8]="Backspace",[9]="Tab",
   [1073741906]="Up",[1073741905]="Down",[1073741904]="Left",[1073741903]="Right"}
  return names[key] or (key>=97 and key<=122 and string.char(key-32))
   or (key>=48 and key<=57 and string.char(key)) or nil
 end
 local input_editor=self.input_editor_window
 if input_editor and input_editor.id then
  local event_window=(e.type==0x210 and e.window.windowID)
   or (e.type==0x400 and e.motion.windowID)
   or ((e.type==0x401 or e.type==0x402) and e.button.windowID)
   or ((e.type==0x300 or e.type==0x301) and e.key.windowID)
   or (e.type==0x303 and e.text.windowID)
   or (e.type==0x403 and e.wheel.windowID)
  if event_window and tonumber(event_window)==input_editor.id then
   if e.type==0x210 then return {type="input_editor_closed"} end
   if e.type==0x401 and e.button.down then return {type="input_editor_mouse_down",x=e.button.x,y=e.button.y} end
   if e.type==0x403 then return {type="input_editor_wheel",y=e.wheel.y} end
   if e.type==0x300 or e.type==0x301 then return {type=e.key.down and "input_editor_key_down" or "input_editor_key_up",name=key_name(e.key.key)} end
   if e.type==0x303 and e.text.text~=nil then return {type="input_editor_text_input",text=ffi.string(e.text.text)} end
   return {type="other"}
  end
 end
 local properties=self.game_properties_window
 if properties and properties.id then
  local event_window=(e.type==0x210 and e.window.windowID)
   or (e.type==0x400 and e.motion.windowID)
   or ((e.type==0x401 or e.type==0x402) and e.button.windowID)
   or ((e.type==0x300 or e.type==0x301) and e.key.windowID)
   or (e.type==0x303 and e.text.windowID)
   or (e.type==0x403 and e.wheel.windowID)
  if event_window and tonumber(event_window)==properties.id then
   if e.type==0x210 then return {type="game_properties_closed"} end
   if e.type==0x401 and e.button.down then return {type="game_properties_mouse_down",x=e.button.x,y=e.button.y} end
   if e.type==0x403 then return {type="game_properties_wheel",y=e.wheel.y} end
   if e.type==0x300 and e.key.down then return {type="game_properties_key_down",name=key_name(e.key.key)} end
   if e.type==0x303 and e.text.text~=nil then return {type="game_properties_text_input",text=ffi.string(e.text.text)} end
   return {type="other"}
  end
 end

 if self.video and self.video.game_window_id then
  local event_window=(e.type==0x400 and e.motion.windowID)
   or ((e.type==0x401 or e.type==0x402) and e.button.windowID)
   or ((e.type==0x300 or e.type==0x301) and e.key.windowID)
   or (e.type==0x210 and e.window.windowID)
  if event_window and tonumber(event_window)==self.video.game_window_id then
   if (e.type==0x300 or e.type==0x301) then
    local name=key_name(e.key.key)
    if name then return {type=e.key.down and "key_down" or "key_up",name=name} end
   elseif e.type==0x401 or e.type==0x402 then
    local names={[1]="Left",[2]="Middle",[3]="Right"}
    local name=names[tonumber(e.button.button)]
    if name then return {type=e.button.down and "game_mouse_down" or "game_mouse_up",name=name} end
   end
   return {type="other"}
  end
 end
 if self.credits and e.type==0x403 and tonumber(e.wheel.windowID)==self.credits.id then
  self.credits.scroll=math.max(0,math.min(math.max(0,self.credits.content_height-560),self.credits.scroll-e.wheel.y*42))
  self:draw_credits(); return {type="other"}
 end
 if self.credits and e.type==0x401 and e.button.down and tonumber(e.button.windowID)==self.credits.id then
  if e.button.x>=326 and e.button.x<=434 and e.button.y>=646 and e.button.y<=672 then self:close_credits() end
  return {type="other"}
 end
 if self.credits and e.type==0x300 and tonumber(e.key.windowID)==self.credits.id then
  if e.key.key==1073741899 or e.key.key==1073741906 then self.credits.scroll=math.max(0,self.credits.scroll-520)
  elseif e.key.key==1073741902 or e.key.key==1073741905 then self.credits.scroll=math.min(math.max(0,self.credits.content_height-560),self.credits.scroll+520) end
  self:draw_credits(); return {type="other"}
 end
 if self.credits and (e.type==0x400 or e.type==0x401 or e.type==0x402 or e.type==0x300) then
  local event_window=e.type==0x400 and e.motion.windowID or (e.type==0x300 and e.key.windowID or e.button.windowID)
  if tonumber(event_window)~=self.window_id then return {type="other"} end
 end
 if (e.type==0x605 or e.type==0x606 or e.type==0x650 or e.type==0x651 or e.type==0x653 or e.type==0x654) and self.gamepads then
  self.gamepads:refresh(); return {type="gamepad_changed"}
 end
 if e.type==0x403 then
  if tonumber(e.wheel.windowID)==self.window_id then return {type="mouse_wheel",y=e.wheel.y} end
  return {type="other"}
 end
 if e.type==0x400 then local x,y=self:to_ui(e.motion.x,e.motion.y); return {type="mouse_move",x=x,y=y} end
 if e.type==0x401 and e.button.down then
  local x,y=self:to_ui(e.button.x,e.button.y)
  return {type=e.button.button==3 and "mouse_right" or "mouse_down",x=x,y=y,clicks=e.button.clicks}
 end
 if e.type==0x402 then local x,y=self:to_ui(e.button.x,e.button.y); return {type="mouse_up",x=x,y=y} end
 if e.type==0x300 or e.type==0x301 then
  local name=key_name(e.key.key)
  if name then return {type=e.key.down and "key_down" or "key_up",name=name} end
 end
 return {type="other"}
end
function M:open_credits()
 if self.credits then return true end
 local f=io.open("assets/CREDITS.MD","rb")
 local content=f and f:read("*a") or "# LuaNESPlus Credits\n\nCREDITS.MD was not found."
 if f then f:close() end
 local win=self.sdl.SDL_CreateWindow("LuaNESPlus — Credits",760,680,0x20)
 if win==nil then return nil,"Could not create credits window: "..geterr(self.sdl) end
 local renderer=self.sdl.SDL_CreateRenderer(win,"software")
 if renderer==nil then self.sdl.SDL_DestroyWindow(win); return nil,"Could not create credits renderer: "..geterr(self.sdl) end

 local credits={
  window=win,renderer=renderer,id=tonumber(self.sdl.SDL_GetWindowID(win)),
  textures={},rules={},scroll=0,content_height=0
 }
 local fonts={heading2=nil,heading1=nil}
 fonts.heading2=self.ttf.TTF_OpenFont(self.font_path,22)
 fonts.heading1=self.ttf.TTF_OpenFont(self.font_path,27)
 if fonts.heading1 then credits.extra_fonts=credits.extra_fonts or {}; credits.extra_fonts[#credits.extra_fonts+1]=fonts.heading1 end
 if fonts.heading2 then credits.extra_fonts=credits.extra_fonts or {}; credits.extra_fonts[#credits.extra_fonts+1]=fonts.heading2 end

 local function add_fragment(value,x,y,font,style,color)
  if value=="" then return 0,0 end
  font=font or self.font
  self.ttf.TTF_SetFontStyle(font,style or 0)
  local w,h=ffi.new("int[1]"),ffi.new("int[1]")
  if not self.ttf.TTF_GetStringSize(font,value,0,w,h) then
   self.ttf.TTF_SetFontStyle(font,0)
   return 0,0
  end
  local tint=color or {35,39,46}
  local surface=self.ttf.TTF_RenderText_Blended(font,value,0,ffi.new("SDL_Color",{tint[1],tint[2],tint[3],255}))
  self.ttf.TTF_SetFontStyle(font,0)
  if surface==nil then return 0,0 end
  local texture=self.sdl.SDL_CreateTextureFromSurface(renderer,surface)
  self.sdl.SDL_DestroySurface(surface)
  if texture==nil then return 0,0 end
  credits.textures[#credits.textures+1]={texture=texture,x=x,y=y,w=w[0],h=h[0]}
  return w[0],h[0]
 end

 local function inline_runs(line)
  local runs={}
  local buffer={}
  local bold,italic,code=false,false,false
  local function flush()
   if #buffer>0 then
    runs[#runs+1]={text=table.concat(buffer),style=(bold and 1 or 0)+(italic and 2 or 0),code=code}
    buffer={}
   end
  end
  local i=1
  while i<=#line do
   local pair=line:sub(i,i+1)
   local ch=line:sub(i,i)
   if pair=="**" or pair=="__" then
    flush(); bold=not bold; i=i+2
   elseif ch=="*" or ch=="_" then
    flush(); italic=not italic; i=i+1
   elseif ch=="`" then
    flush(); code=not code; i=i+1
   elseif ch=="[" then
    local label,url,last=line:match("%[([^%]]+)%]%(([^%)]+)%)()",i)
    if label and last then
     buffer[#buffer+1]=label
     i=last
    else
     buffer[#buffer+1]=ch; i=i+1
    end
   else
    buffer[#buffer+1]=ch; i=i+1
   end
  end
  flush()
  return runs
 end

 local y=22
 local max_x=732
 for raw in (content.."\n"):gmatch("(.-)\n") do
  local line=raw:gsub("^%s+",""):gsub("%s+$","")
  if line=="" then
   y=y+12
  elseif line:match("^%-%-%-%s*$") or line:match("^%*%*%*%s*$") then
   credits.rules[#credits.rules+1]={y=y+5}
   y=y+18
  else
   local heading_marks,heading_text=line:match("^(#+)%s+(.+)$")
   local font=self.font
   local base_style=0
   local line_height=24
   local indent=28
   if heading_marks then
    line=heading_text
    base_style=1
    if #heading_marks==1 and fonts.heading1 then font=fonts.heading1; line_height=36
    elseif #heading_marks<=2 and fonts.heading2 then font=fonts.heading2; line_height=31
    else line_height=27 end
    y=y+5
   elseif line:match("^[-*+]%s+") then
    line="•  "..line:gsub("^[-*+]%s+","")
    indent=42
   else
    local number,rest=line:match("^(%d+%.?)%s+(.+)$")
    if number then line=number.."  "..rest; indent=42
    elseif line:match("^>%s*") then line="│  "..line:gsub("^>%s*",""); indent=42 end
   end

   local x=indent
   local runs=inline_runs(line)
   for _,run in ipairs(runs) do
    local style=run.style
    if heading_marks and style%2==0 then style=style+base_style end
    for token in run.text:gmatch("%S+%s*") do
     self.ttf.TTF_SetFontStyle(font,style)
     local tw,th=ffi.new("int[1]"),ffi.new("int[1]")
     self.ttf.TTF_GetStringSize(font,token,0,tw,th)
     if x+tw[0]>max_x and x>indent then
      x=indent; y=y+line_height
     end
     if x+tw[0]>max_x and #token>1 then
      local piece=""
      for ci=1,#token do
       local candidate=piece..token:sub(ci,ci)
       local cw,chh=ffi.new("int[1]"),ffi.new("int[1]")
       self.ttf.TTF_GetStringSize(font,candidate,0,cw,chh)
       if x+cw[0]>max_x and piece~="" then
        local pw,ph=add_fragment(piece,x,y,font,style)
        x=x+pw; piece=token:sub(ci,ci); x=indent; y=y+line_height
       else piece=candidate end
      end
      if piece~="" then local pw=add_fragment(piece,x,y,font,style); x=x+pw end
     else
      local pw=add_fragment(token,x,y,font,style)
      x=x+pw
     end
    end
    self.ttf.TTF_SetFontStyle(font,0)
   end
   y=y+line_height
   if heading_marks then y=y+3 end
  end
 end
 credits.content_height=y+16

 -- PNG support is provided by the matching 32-bit SDL3_image runtime.
 local image_ok,image=pcall(ffi.load,"SDL3_image")
 if image_ok then
  local loaded=pcall(function()
   ffi.cdef[[SDL_Texture *IMG_LoadTexture(SDL_Renderer*,const char*);]]
   credits.banner=image.IMG_LoadTexture(renderer,"assets/banner.png")
  end)
  if loaded then credits.image=image end
 end
 self.credits=credits
 self:draw_credits()
 return true
end
function M:draw_credits()
 local c=self.credits
 if not c then return end
 self.sdl.SDL_SetRenderDrawColor(c.renderer,250,251,253,255); self.sdl.SDL_RenderClear(c.renderer)
 for _,rule in ipairs(c.rules or {}) do
  local yy=rule.y-c.scroll
  if yy>=12 and yy<=574 then
   self.sdl.SDL_SetRenderDrawColor(c.renderer,218,222,228,255)
   self.sdl.SDL_RenderLine(c.renderer,28,yy,732,yy)
  end
 end
 for _,line in ipairs(c.textures) do
  local yy=line.y-c.scroll
  if yy+line.h>=12 and yy+line.h<=570 then
   self.sdl.SDL_RenderTexture(c.renderer,line.texture,nil,ffi.new("SDL_FRect",{line.x,yy,line.w,line.h}))
  end
 end
 -- Fixed footer: banner is anchored above the Close button and never scrolls away.
 if c.banner~=nil then
  local tw,th=ffi.new("float[1]"),ffi.new("float[1]")
  if self.sdl.SDL_GetTextureSize(c.banner,tw,th) then
   local factor=math.min(704/math.max(1,tw[0]),42/math.max(1,th[0]),1)
   local bw,bh=tw[0]*factor,th[0]*factor
   self.sdl.SDL_RenderTexture(c.renderer,c.banner,nil,ffi.new("SDL_FRect",{28+(704-bw)/2,582+(42-bh)/2,bw,bh}))
  end
 end
 self.sdl.SDL_SetRenderDrawColor(c.renderer,218,222,228,255)
 self.sdl.SDL_RenderFillRect(c.renderer,ffi.new("SDL_FRect",{0,636,760,1}))
 self.sdl.SDL_SetRenderDrawColor(c.renderer,49,105,170,255)
 self.sdl.SDL_RenderFillRect(c.renderer,ffi.new("SDL_FRect",{326,646,108,26}))
 local surface=self.ttf.TTF_RenderText_Blended(self.font,"Close",0,ffi.new("SDL_Color",{255,255,255,255}))
 if surface~=nil then
  local tex=self.sdl.SDL_CreateTextureFromSurface(c.renderer,surface); self.sdl.SDL_DestroySurface(surface)
  if tex~=nil then
   local w,h=ffi.new("int[1]"),ffi.new("int[1]"); self.ttf.TTF_GetStringSize(self.font,"Close",0,w,h)
   self.sdl.SDL_RenderTexture(c.renderer,tex,nil,ffi.new("SDL_FRect",{380-w[0]/2,651,w[0],h[0]})); self.sdl.SDL_DestroyTexture(tex)
  end
 end
 self.sdl.SDL_RenderPresent(c.renderer)
end
function M:close_credits()
 local c=self.credits
 if not c then return end
 if c.banner~=nil then self.sdl.SDL_DestroyTexture(c.banner) end
 for _,line in ipairs(c.textures) do self.sdl.SDL_DestroyTexture(line.texture) end
 for _,font in ipairs(c.extra_fonts or {}) do self.ttf.TTF_CloseFont(font) end
 self.sdl.SDL_DestroyRenderer(c.renderer); self.sdl.SDL_DestroyWindow(c.window); self.credits=nil
end
function M:choose_folder(_default_path,callback)
 local ok,path=pcall(FolderDialog.choose)
 if not ok then callback(nil,tostring(path))
 elseif path then callback(path,nil)
 else callback(nil,"cancelled") end
end
function M:shutdown()
 self:close_audio_stream()
 self:close_credits()
 if self.video then self.video:shutdown(); self.video=nil end
 if self.gamepads then self.gamepads:shutdown() end
 for _,texture in pairs(self.textures) do self.sdl.SDL_DestroyTexture(texture) end
 for _,texture in pairs(self.image_textures or {}) do self.sdl.SDL_DestroyTexture(texture) end
 for _,font in ipairs(self.fallback_fonts or {}) do self.ttf.TTF_CloseFont(font) end
 if self.font then self.ttf.TTF_CloseFont(self.font) end
 self.sdl.SDL_DestroyRenderer(self.renderer); self.sdl.SDL_DestroyWindow(self.window)
 self.ttf.TTF_Quit(); self.sdl.SDL_Quit()
end
return M
