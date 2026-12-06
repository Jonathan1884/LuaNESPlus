#define WIN32_LEAN_AND_MEAN
#define DIRECTINPUT_VERSION 0x0800
#define COBJMACROS
#include <windows.h>
#include <dinput.h>
#include <stdint.h>
#include <string.h>

#define LNP_MAX_DEVICES 16
typedef struct LNP_DINPUT_STATE {
    LONG axes[8];
    BYTE buttons[128];
    DWORD pov[4];
} LNP_DINPUT_STATE;

static LPDIRECTINPUT8W g_input = NULL;
static LPDIRECTINPUTDEVICE8W g_devices[LNP_MAX_DEVICES];
static WCHAR g_names[LNP_MAX_DEVICES][MAX_PATH];
static int g_count = 0;
static HWND g_window = NULL;

static void release_devices(void) {
    int i;
    for (i = 0; i < g_count; ++i) {
        if (g_devices[i]) {
            IDirectInputDevice8_Unacquire(g_devices[i]);
            IDirectInputDevice8_Release(g_devices[i]);
            g_devices[i] = NULL;
        }
    }
    g_count = 0;
}

static BOOL CALLBACK set_axis_range(const DIDEVICEOBJECTINSTANCEW *object, VOID *context) {
    LPDIRECTINPUTDEVICE8W device = (LPDIRECTINPUTDEVICE8W)context;
    DIPROPRANGE range;
    if (!(object->dwType & DIDFT_AXIS)) return DIENUM_CONTINUE;
    memset(&range, 0, sizeof(range));
    range.diph.dwSize = sizeof(range);
    range.diph.dwHeaderSize = sizeof(range.diph);
    range.diph.dwObj = object->dwType;
    range.diph.dwHow = DIPH_BYID;
    range.lMin = -32768;
    range.lMax = 32767;
    IDirectInputDevice8_SetProperty(device, DIPROP_RANGE, &range.diph);
    return DIENUM_CONTINUE;
}

static BOOL CALLBACK add_device(const DIDEVICEINSTANCEW *instance, VOID *context) {
    LPDIRECTINPUTDEVICE8W device = NULL;
    HRESULT hr;
    (void)context;
    if (g_count >= LNP_MAX_DEVICES) return DIENUM_STOP;
    hr = IDirectInput8_CreateDevice(g_input, &instance->guidInstance, &device, NULL);
    if (FAILED(hr) || !device) return DIENUM_CONTINUE;
    hr = IDirectInputDevice8_SetDataFormat(device, &c_dfDIJoystick2);
    if (FAILED(hr)) {
        IDirectInputDevice8_Release(device);
        return DIENUM_CONTINUE;
    }
    hr = IDirectInputDevice8_SetCooperativeLevel(
        device, g_window, DISCL_BACKGROUND | DISCL_NONEXCLUSIVE);
    if (FAILED(hr)) {
        IDirectInputDevice8_Release(device);
        return DIENUM_CONTINUE;
    }
    IDirectInputDevice8_EnumObjects(device, set_axis_range, device, DIDFT_AXIS);
    IDirectInputDevice8_Acquire(device);
    g_devices[g_count] = device;
    wcsncpy_s(g_names[g_count], MAX_PATH, instance->tszProductName, _TRUNCATE);
    ++g_count;
    return DIENUM_CONTINUE;
}

__declspec(dllexport) int __stdcall LNP_DInputInitialize(void *window_handle) {
    HRESULT hr;
    release_devices();
    if (g_input) {
        IDirectInput8_Release(g_input);
        g_input = NULL;
    }
    g_window = (HWND)window_handle;
    if (!g_window) return 0;
    hr = DirectInput8Create(GetModuleHandleW(NULL), DIRECTINPUT_VERSION,
                            &IID_IDirectInput8W, (void **)&g_input, NULL);
    if (FAILED(hr) || !g_input) return 0;
    hr = IDirectInput8_EnumDevices(g_input, DI8DEVCLASS_GAMECTRL, add_device,
                                   NULL, DIEDFL_ATTACHEDONLY);
    return SUCCEEDED(hr) ? 1 : 0;
}

__declspec(dllexport) int __stdcall LNP_DInputGetDeviceCount(void) {
    return g_count;
}

__declspec(dllexport) const char *__stdcall LNP_DInputGetDeviceName(int index) {
    static char utf8[MAX_PATH * 4];
    if (index < 0 || index >= g_count) return "";
    utf8[0] = 0;
    WideCharToMultiByte(CP_UTF8, 0, g_names[index], -1, utf8,
                        (int)sizeof(utf8), NULL, NULL);
    return utf8;
}

__declspec(dllexport) int __stdcall LNP_DInputGetState(int index, LNP_DINPUT_STATE *out) {
    DIJOYSTATE2 state;
    HRESULT hr;
    if (!out || index < 0 || index >= g_count || !g_devices[index]) return 0;
    hr = IDirectInputDevice8_Poll(g_devices[index]);
    if (FAILED(hr)) {
        IDirectInputDevice8_Acquire(g_devices[index]);
        hr = IDirectInputDevice8_Poll(g_devices[index]);
    }
    if (FAILED(hr)) return 0;
    memset(&state, 0, sizeof(state));
    hr = IDirectInputDevice8_GetDeviceState(g_devices[index], sizeof(state), &state);
    if (hr == DIERR_INPUTLOST || hr == DIERR_NOTACQUIRED) {
        IDirectInputDevice8_Acquire(g_devices[index]);
        hr = IDirectInputDevice8_GetDeviceState(g_devices[index], sizeof(state), &state);
    }
    if (FAILED(hr)) return 0;
    out->axes[0] = state.lX;
    out->axes[1] = state.lY;
    out->axes[2] = state.lZ;
    out->axes[3] = state.lRx;
    out->axes[4] = state.lRy;
    out->axes[5] = state.lRz;
    out->axes[6] = state.rglSlider[0];
    out->axes[7] = state.rglSlider[1];
    memcpy(out->buttons, state.rgbButtons, sizeof(out->buttons));
    memcpy(out->pov, state.rgdwPOV, sizeof(out->pov));
    return 1;
}

__declspec(dllexport) void __stdcall LNP_DInputShutdown(void) {
    release_devices();
    if (g_input) {
        IDirectInput8_Release(g_input);
        g_input = NULL;
    }
    g_window = NULL;
}

BOOL WINAPI DllMain(HINSTANCE instance, DWORD reason, LPVOID reserved) {
    (void)instance; (void)reserved;
    if (reason == DLL_PROCESS_DETACH) LNP_DInputShutdown();
    return TRUE;
}
