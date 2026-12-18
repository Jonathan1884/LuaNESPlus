-- Select the native filesystem adapter for the current platform.
if package.config:sub(1,1)=="\\" then
 return require("app.fs_windows")
end
return require("app.fs_posix")
