#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stddef.h>
#include <stdio.h>
#include <wchar.h>
#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"

#define MODULE_PATH_CAPACITY 32768

static void show_error(const char *message) {
    wchar_t wide[2048];
    int converted = MultiByteToWideChar(CP_UTF8, 0, message, -1, wide, 2048);
    if (converted <= 0) {
        converted = MultiByteToWideChar(CP_ACP, 0, message, -1, wide, 2048);
        if (converted <= 0) {
            wcscpy_s(wide, 2048, L"An unknown LuaNESPlus startup error occurred.");
        }
    }
    MessageBoxW(NULL, wide, L"LuaNESPlus", MB_OK | MB_ICONERROR);
}

static void show_win32_error(const wchar_t *operation, DWORD error) {
    wchar_t message[512];
    swprintf_s(message, 512, L"%ls failed (Windows error %lu).",
               operation, (unsigned long)error);
    MessageBoxW(NULL, message, L"LuaNESPlus", MB_OK | MB_ICONERROR);
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE previous, PWSTR command_line, int show) {
    wchar_t module_path[MODULE_PATH_CAPACITY];
    DWORD length = GetModuleFileNameW(NULL, module_path, MODULE_PATH_CAPACITY);
    if (length == 0 || length >= MODULE_PATH_CAPACITY) {
        show_win32_error(L"Finding the application executable", GetLastError());
        return 10;
    }

    wchar_t *slash = wcsrchr(module_path, L'\\');
    if (!slash) {
        show_error("Could not locate the application directory.");
        return 11;
    }
    *slash = L'\0';

    /* The executable directory is already in the Windows DLL search path.
       Only change the working directory; SetDllDirectoryW is unnecessary
       and can fail on otherwise valid application paths. */
    if (!SetCurrentDirectoryW(module_path)) {
        show_win32_error(L"Setting the application working directory", GetLastError());
        return 12;
    }

    lua_State *state = luaL_newstate();
    if (!state) {
        show_error("LuaJIT could not create a Lua state.");
        return 13;
    }

    luaL_openlibs(state);
    int status = luaL_loadfile(state, "standalone.lua");
    if (status == 0) {
        status = lua_pcall(state, 0, LUA_MULTRET, 0);
    }

    if (status != 0) {
        const char *message = lua_tolstring(state, -1, NULL);
        show_error(message ? message : "Unknown LuaJIT error.");
    }

    lua_close(state);
    return status == 0 ? 0 : 14;
}
