-- Per-user settings for the standalone Windows application.
-- Format is line-oriented UTF-8 key=value with percent-escaped values.
local i18n = require("app.i18n")
local UI = require("app.ui_state")
local M = {}
local function encode(value)
    return (tostring(value):gsub("%%", "%%25"):gsub("\r", "%%0D"):gsub("\n", "%%0A"):gsub("=", "%%3D"))
end
local function decode(value)
    return (value:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end))
end
local function defaults() return { language = nil, games_directory = nil, first_run = true, preferences = UI.defaults_copy() } end
function M.load(path)
    local result = defaults()
    if type(path) ~= "string" or path == "" then return result end
    local file = io.open(path, "rb")
    if not file then return result end
    local first = file:read("*l")
    if first and first:sub(1, 9) ~= "version=1" then
        if i18n.is_supported(first) then result.language = first end
    else
        for line in file:lines() do
            local key, value = line:match("^([%w_]+)=(.*)$")
            if key == "language" then
                value = decode(value)
                if i18n.is_supported(value) then result.language = value end
            elseif key == "games_directory" then
                result.games_directory = decode(value)
                if result.games_directory == "" then result.games_directory = nil end
            elseif key:sub(1, 5) == "pref_" then
                local pref = key:sub(6)
                if pref == "audio_rate" then result.preferences.audio_rate = tonumber(value)
                elseif pref == "volume" then result.preferences.volume = tonumber(value)
                else result.preferences[pref] = decode(value) end
            elseif key:sub(1, 6) == "bind_" then
                result.preferences.bindings[key:sub(7)] = decode(value)
            end
        end
    end
    file:close()
    result.preferences = UI.validate(result.preferences)
    result.first_run = not (result.language and result.games_directory)
    return result
end
function M.save(path, values)
    if type(path) ~= "string" or path == "" then return nil, "A settings path is required" end
    values = values or {}
    if not i18n.is_supported(values.language) then return nil, "Unsupported language code" end
    if values.games_directory ~= nil and (type(values.games_directory) ~= "string" or values.games_directory == "") then
        return nil, "Games directory must be a non-empty path"
    end
    local temporary_path, backup_path = path .. ".tmp", path .. ".bak"
    local file, err = io.open(temporary_path, "wb")
    if not file then return nil, err end
    local prefs = UI.validate(values.preferences)
    local ok, write_err = file:write(
        "version=1\n", "language=", encode(values.language), "\n",
        "games_directory=", encode(values.games_directory or ""), "\n",
        "pref_execution_mode=", encode(prefs.execution_mode), "\n",
        "pref_audio_backend=", encode(prefs.audio_backend), "\n",
        "pref_audio_rate=", tostring(prefs.audio_rate), "\n",
        "pref_volume=", tostring(prefs.volume), "\n",
        "pref_input_backend=", encode(prefs.input_backend), "\n",
        "pref_video_backend=", encode(prefs.video_backend), "\n",
        "bind_up=", encode(prefs.bindings.up), "\n",
        "bind_down=", encode(prefs.bindings.down), "\n",
        "bind_left=", encode(prefs.bindings.left), "\n",
        "bind_right=", encode(prefs.bindings.right), "\n",
        "bind_select=", encode(prefs.bindings.select), "\n",
        "bind_start=", encode(prefs.bindings.start), "\n",
        "bind_b=", encode(prefs.bindings.b), "\n",
        "bind_a=", encode(prefs.bindings.a), "\n")
    if not ok then file:close(); os.remove(temporary_path); return nil, write_err end
    local close_ok, close_err = file:close()
    if close_ok == nil then os.remove(temporary_path); return nil, close_err end
    os.remove(backup_path)
    local existing = io.open(path, "rb")
    if existing then
        existing:close()
        local moved, move_err = os.rename(path, backup_path)
        if not moved then os.remove(temporary_path); return nil, move_err end
    end
    local moved, move_err = os.rename(temporary_path, path)
    if not moved then
        local backup = io.open(backup_path, "rb")
        if backup then backup:close(); os.rename(backup_path, path) end
        os.remove(temporary_path)
        return nil, move_err
    end
    os.remove(backup_path)
    return true
end
return M
