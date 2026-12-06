-- Lazily activates exactly one controller API at a time.
local M={}; M.__index=M
local MODULES={sdl="app.gamepad_sdl",xinput="app.gamepad_xinput",dinput="app.gamepad_dinput"}
function M.new(sdl,window)
 return setmetatable({sdl=sdl,window=window,active=nil,active_backend=nil,errors={}},M)
end
function M:set_backend(backend)
 backend=backend or "sdl"
 if backend=="keyboard_mouse" then
  if self.active and self.active.shutdown then pcall(self.active.shutdown,self.active) end
  self.active=nil; self.active_backend=backend
  return true
 end
 if self.active_backend==backend and self.active then return true end
 if self.active and self.active.shutdown then pcall(self.active.shutdown,self.active) end
 self.active=nil; self.active_backend=nil
 local path=MODULES[backend]
 if not path then self.errors[backend]="Unknown controller backend: "..tostring(backend); return nil,self.errors[backend] end
 local ok,mod=pcall(require,path)
 if not ok then self.errors[backend]=tostring(mod); return nil,self.errors[backend] end
 local made,adapter=pcall(mod.new,self.sdl,self.window)
 if not made or not adapter then
  self.errors[backend]=tostring(adapter)
  return nil,self.errors[backend]
 end
 self.active=adapter; self.active_backend=backend
 self.errors[backend]=adapter.error
 if adapter.error then return nil,adapter.error end
 return true
end
function M:list(backend)
 local ok=self:set_backend(backend)
 if not ok or not self.active then return {} end
 local success,result=pcall(self.active.list,self.active)
 if success then return result end
 self.errors[self.active_backend]=tostring(result)
 return {}
end
function M:poll(backend)
 local ok=self:set_backend(backend)
 if not ok or not self.active then return nil end
 local success,result=pcall(self.active.poll,self.active)
 if success then return result end
 self.errors[self.active_backend]=tostring(result)
 return nil
end
function M:refresh()
 if self.active and self.active.refresh then pcall(self.active.refresh,self.active) end
end
function M:shutdown()
 if self.active and self.active.shutdown then pcall(self.active.shutdown,self.active) end
 self.active=nil; self.active_backend=nil
end
function M:error(backend)
 local adapter=self.active_backend==backend and self.active or nil
 return self.errors[backend] or (adapter and adapter.error) or nil
end
return M
