-- Selects exactly one controller API according to the user's backend setting.
local M={}; M.__index=M
function M.new(sdl,window)
 local self=setmetatable({adapters={},errors={}},M)
 local modules={
  sdl="app.gamepad_sdl",
  xinput="app.gamepad_xinput",
  dinput="app.gamepad_dinput"
 }
 for name,path in pairs(modules) do
  local ok,mod=pcall(require,path)
  if ok then
   local made,adapter=pcall(mod.new,sdl,window)
   if made and adapter then
    self.adapters[name]=adapter
    if adapter.error then self.errors[name]=adapter.error end
   else self.errors[name]=tostring(adapter) end
  else self.errors[name]=tostring(mod) end
 end
 return self
end
function M:list(backend)
 local a=self.adapters[backend or "sdl"]
 if not a then return {} end
 local ok,result=pcall(a.list,a)
 return ok and result or {}
end
function M:poll(backend)
 local a=self.adapters[backend or "sdl"]
 if not a then return nil end
 local ok,result=pcall(a.poll,a)
 if ok then return result end
 self.errors[backend]=tostring(result)
 return nil
end
function M:refresh()
 for _,a in pairs(self.adapters) do if a.refresh then pcall(a.refresh,a) end end
end
function M:shutdown()
 for _,a in pairs(self.adapters) do if a.shutdown then pcall(a.shutdown,a) end end
 self.adapters={}
end
function M:error(backend)
 local adapter=self.adapters[backend]
 return self.errors[backend] or (adapter and adapter.error) or nil
end
return M
