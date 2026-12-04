// Minimal SDL3 bindings for Linux (Wayland/X11) windowing, OpenGL context, input, clipboard, and dialogs.

#if OS != .LINUX {
    #assert false "SDL3 module is currently configured for Linux only.";
}

sdl3 :: #library,system "libSDL3";

//
// Basic types
//

SDL_InitFlags             :: u32;
SDL_WindowFlags           :: u64;
SDL_WindowID              :: u32;
SDL_DisplayID             :: u32;
SDL_KeyboardID            :: u32;
SDL_MouseID               :: u32;
SDL_MouseButtonFlags      :: u32;
SDL_Scancode              :: u32;
SDL_Keycode               :: u32;
SDL_Keymod                :: u16;
SDL_GLProfile             :: u32;
SDL_MessageBoxFlags       :: u32;
SDL_MessageBoxButtonFlags :: u32;

SDL_Window    :: struct {};
SDL_GLContext :: *void;

//
// Init flags
//

SDL_INIT_VIDEO  : SDL_InitFlags : 0x00000020;
SDL_INIT_EVENTS : SDL_InitFlags : 0x00004000;

//
// Window flags
//

SDL_WINDOW_FULLSCREEN         : SDL_WindowFlags : 0x0000000000000001;
SDL_WINDOW_OPENGL             : SDL_WindowFlags : 0x0000000000000002;
SDL_WINDOW_HIDDEN             : SDL_WindowFlags : 0x0000000000000008;
SDL_WINDOW_BORDERLESS         : SDL_WindowFlags : 0x0000000000000010;
SDL_WINDOW_RESIZABLE          : SDL_WindowFlags : 0x0000000000000020;
SDL_WINDOW_MINIMIZED          : SDL_WindowFlags : 0x0000000000000040;
SDL_WINDOW_MAXIMIZED          : SDL_WindowFlags : 0x0000000000000080;
SDL_WINDOW_HIGH_PIXEL_DENSITY : SDL_WindowFlags : 0x0000000000002000;

//
// OpenGL attributes & profiles
//

SDL_GLAttr :: enum s32 {
    RED_SIZE                  :: 0;
    GREEN_SIZE                :: 1;
    BLUE_SIZE                 :: 2;
    ALPHA_SIZE                :: 3;
    BUFFER_SIZE               :: 4;
    DOUBLEBUFFER              :: 5;
    DEPTH_SIZE                :: 6;
    STENCIL_SIZE              :: 7;
    CONTEXT_MAJOR_VERSION     :: 17;
    CONTEXT_MINOR_VERSION     :: 18;
    CONTEXT_FLAGS             :: 19;
    CONTEXT_PROFILE_MASK      :: 20;
    FRAMEBUFFER_SRGB_CAPABLE  :: 22;
}

SDL_GL_CONTEXT_PROFILE_CORE          : SDL_GLProfile : 0x0001;
SDL_GL_CONTEXT_PROFILE_COMPATIBILITY : SDL_GLProfile : 0x0002;
SDL_GL_CONTEXT_PROFILE_ES            : SDL_GLProfile : 0x0004;

//
// Display mode
//

SDL_DisplayMode :: struct {
    displayID:                SDL_DisplayID;
    format:                   u32;
    w:                        s32;
    h:                        s32;
    pixel_density:            float32;
    refresh_rate:             float32;
    refresh_rate_numerator:   s32;
    refresh_rate_denominator: s32;
    internal:                 *void;
}

//
// Events
//

SDL_EventType :: enum u32 {
    QUIT                         :: 0x100;

    WINDOW_SHOWN                 :: 0x202;
    WINDOW_EXPOSED               :: 0x204;
    WINDOW_RESIZED               :: 0x206;
    WINDOW_PIXEL_SIZE_CHANGED    :: 0x207;
    WINDOW_FOCUS_GAINED          :: 0x20E;
    WINDOW_FOCUS_LOST            :: 0x20F;
    WINDOW_CLOSE_REQUESTED       :: 0x210;
    WINDOW_DISPLAY_CHANGED       :: 0x213;
    WINDOW_DISPLAY_SCALE_CHANGED :: 0x214;

    KEY_DOWN                     :: 0x300;
    KEY_UP                       :: 0x301;
    TEXT_EDITING                 :: 0x302;
    TEXT_INPUT                   :: 0x303;

    MOUSE_MOTION                 :: 0x400;
    MOUSE_BUTTON_DOWN            :: 0x401;
    MOUSE_BUTTON_UP              :: 0x402;
    MOUSE_WHEEL                  :: 0x403;
}

SDL_MouseWheelDirection :: enum u32 {
    NORMAL  :: 0;
    FLIPPED :: 1;
}

SDL_BUTTON_LEFT   : u8 : 1;
SDL_BUTTON_MIDDLE : u8 : 2;
SDL_BUTTON_RIGHT  : u8 : 3;

SDL_KMOD_NONE   : SDL_Keymod : 0x0000;
SDL_KMOD_LSHIFT : SDL_Keymod : 0x0001;
SDL_KMOD_RSHIFT : SDL_Keymod : 0x0002;
SDL_KMOD_SHIFT  : SDL_Keymod : 0x0003;
SDL_KMOD_LCTRL  : SDL_Keymod : 0x0040;
SDL_KMOD_RCTRL  : SDL_Keymod : 0x0080;
SDL_KMOD_CTRL   : SDL_Keymod : 0x00C0;
SDL_KMOD_LALT   : SDL_Keymod : 0x0100;
SDL_KMOD_RALT   : SDL_Keymod : 0x0200;
SDL_KMOD_ALT    : SDL_Keymod : 0x0300;
SDL_KMOD_LGUI   : SDL_Keymod : 0x0400;
SDL_KMOD_RGUI   : SDL_Keymod : 0x0800;
SDL_KMOD_GUI    : SDL_Keymod : 0x0C00;

SDLK_UNKNOWN     : SDL_Keycode : 0x00000000;
SDLK_BACKSPACE   : SDL_Keycode : 0x00000008;
SDLK_TAB         : SDL_Keycode : 0x00000009;
SDLK_RETURN      : SDL_Keycode : 0x0000000D;
SDLK_ESCAPE      : SDL_Keycode : 0x0000001B;
SDLK_SPACE       : SDL_Keycode : 0x00000020;
SDLK_DELETE      : SDL_Keycode : 0x0000007F;

SDLK_F1          : SDL_Keycode : 0x4000003A;
SDLK_F2          : SDL_Keycode : 0x4000003B;
SDLK_F3          : SDL_Keycode : 0x4000003C;
SDLK_F4          : SDL_Keycode : 0x4000003D;
SDLK_F5          : SDL_Keycode : 0x4000003E;
SDLK_F6          : SDL_Keycode : 0x4000003F;
SDLK_F7          : SDL_Keycode : 0x40000040;
SDLK_F8          : SDL_Keycode : 0x40000041;
SDLK_F9          : SDL_Keycode : 0x40000042;
SDLK_F10         : SDL_Keycode : 0x40000043;
SDLK_F11         : SDL_Keycode : 0x40000044;
SDLK_F12         : SDL_Keycode : 0x40000045;
SDLK_PRINTSCREEN : SDL_Keycode : 0x40000046;
SDLK_INSERT      : SDL_Keycode : 0x40000049;
SDLK_HOME        : SDL_Keycode : 0x4000004A;
SDLK_PAGEUP      : SDL_Keycode : 0x4000004B;
SDLK_END         : SDL_Keycode : 0x4000004D;
SDLK_PAGEDOWN    : SDL_Keycode : 0x4000004E;
SDLK_RIGHT       : SDL_Keycode : 0x4000004F;
SDLK_LEFT        : SDL_Keycode : 0x40000050;
SDLK_DOWN        : SDL_Keycode : 0x40000051;
SDLK_UP          : SDL_Keycode : 0x40000052;
SDLK_KP_ENTER    : SDL_Keycode : 0x40000058;

SDLK_LCTRL       : SDL_Keycode : 0x400000E0;
SDLK_LSHIFT      : SDL_Keycode : 0x400000E1;
SDLK_LALT        : SDL_Keycode : 0x400000E2;
SDLK_LGUI        : SDL_Keycode : 0x400000E3;
SDLK_RCTRL       : SDL_Keycode : 0x400000E4;
SDLK_RSHIFT      : SDL_Keycode : 0x400000E5;
SDLK_RALT        : SDL_Keycode : 0x400000E6;
SDLK_RGUI        : SDL_Keycode : 0x400000E7;

SDL_CommonEvent :: struct {
    type:      SDL_EventType;
    reserved:  u32;
    timestamp: u64;
}

SDL_WindowEvent :: struct {
    type:      SDL_EventType;
    reserved:  u32;
    timestamp: u64;
    windowID:  SDL_WindowID;
    data1:     s32;
    data2:     s32;
}

SDL_KeyboardEvent :: struct {
    type:      SDL_EventType;
    reserved:  u32;
    timestamp: u64;
    windowID:  SDL_WindowID;
    which:     SDL_KeyboardID;
    scancode:  SDL_Scancode;
    key:       SDL_Keycode;
    mod:       SDL_Keymod;
    raw:       u16;
    down:      bool;
    repeat:    bool;
}

SDL_TextInputEvent :: struct {
    type:      SDL_EventType;
    reserved:  u32;
    timestamp: u64;
    windowID:  SDL_WindowID;
    text:      *u8;
}

SDL_MouseMotionEvent :: struct {
    type:      SDL_EventType;
    reserved:  u32;
    timestamp: u64;
    windowID:  SDL_WindowID;
    which:     SDL_MouseID;
    state:     SDL_MouseButtonFlags;
    x:         float32;
    y:         float32;
    xrel:      float32;
    yrel:      float32;
}

SDL_MouseButtonEvent :: struct {
    type:      SDL_EventType;
    reserved:  u32;
    timestamp: u64;
    windowID:  SDL_WindowID;
    which:     SDL_MouseID;
    button:    u8;
    down:      bool;
    clicks:    u8;
    padding:   u8;
    x:         float32;
    y:         float32;
}

SDL_MouseWheelEvent :: struct {
    type:      SDL_EventType;
    reserved:  u32;
    timestamp: u64;
    windowID:  SDL_WindowID;
    which:     SDL_MouseID;
    x:         float32;
    y:         float32;
    direction: SDL_MouseWheelDirection;
    mouse_x:   float32;
    mouse_y:   float32;
    integer_x: s32;
    integer_y: s32;
}

SDL_Event :: union {
    type:    SDL_EventType;
    common:  SDL_CommonEvent;
    window:  SDL_WindowEvent;
    key:     SDL_KeyboardEvent;
    text:    SDL_TextInputEvent;
    motion:  SDL_MouseMotionEvent;
    button:  SDL_MouseButtonEvent;
    wheel:   SDL_MouseWheelEvent;
    padding: [128] u8;
}

//
// Message box
//

SDL_MESSAGEBOX_ERROR                    : SDL_MessageBoxFlags       : 0x00000010;
SDL_MESSAGEBOX_WARNING                  : SDL_MessageBoxFlags       : 0x00000020;
SDL_MESSAGEBOX_INFORMATION              : SDL_MessageBoxFlags       : 0x00000040;
SDL_MESSAGEBOX_BUTTON_RETURNKEY_DEFAULT : SDL_MessageBoxButtonFlags : 0x00000001;
SDL_MESSAGEBOX_BUTTON_ESCAPEKEY_DEFAULT : SDL_MessageBoxButtonFlags : 0x00000002;

SDL_MessageBoxButtonData :: struct {
    flags:    SDL_MessageBoxButtonFlags;
    buttonID: s32;
    text:     *u8;
}

SDL_MessageBoxData :: struct {
    flags:       SDL_MessageBoxFlags;
    window:      *SDL_Window;
    title:       *u8;
    message:     *u8;
    numbuttons:  s32;
    buttons:     *SDL_MessageBoxButtonData;
    colorScheme: *void;
}

//
// Compile-time ABI checks (verified against SDL3 3.4.x headers on x86_64 Linux)
//

#assert size_of(SDL_DisplayMode)          == 40;
#assert size_of(SDL_CommonEvent)          == 16;
#assert size_of(SDL_WindowEvent)          == 32;
#assert size_of(SDL_KeyboardEvent)        == 40;
#assert size_of(SDL_TextInputEvent)       == 32;
#assert size_of(SDL_MouseMotionEvent)     == 48;
#assert size_of(SDL_MouseButtonEvent)     == 40;
#assert size_of(SDL_MouseWheelEvent)      == 56;
#assert size_of(SDL_Event)                == 128;
#assert size_of(SDL_MessageBoxButtonData) == 16;
#assert size_of(SDL_MessageBoxData)       == 56;

//
// Foreign procedures
//

SDL_Init     :: (flags: SDL_InitFlags) -> bool #foreign sdl3;
SDL_Quit     :: () #foreign sdl3;
SDL_GetError :: () -> *u8 #foreign sdl3;
SDL_free     :: (mem: *void) #foreign sdl3;

SDL_CreateWindow            :: (title: *u8, w: s32, h: s32, flags: SDL_WindowFlags) -> *SDL_Window #foreign sdl3;
SDL_DestroyWindow           :: (window: *SDL_Window) #foreign sdl3;
SDL_GetWindowID             :: (window: *SDL_Window) -> SDL_WindowID #foreign sdl3;
SDL_GetWindowFlags          :: (window: *SDL_Window) -> SDL_WindowFlags #foreign sdl3;
SDL_GetWindowSize           :: (window: *SDL_Window, w: *s32, h: *s32) -> bool #foreign sdl3;
SDL_GetWindowSizeInPixels   :: (window: *SDL_Window, w: *s32, h: *s32) -> bool #foreign sdl3;
SDL_GetWindowDisplayScale   :: (window: *SDL_Window) -> float32 #foreign sdl3;
SDL_GetWindowPixelDensity   :: (window: *SDL_Window) -> float32 #foreign sdl3;
SDL_GetDisplayForWindow     :: (window: *SDL_Window) -> SDL_DisplayID #foreign sdl3;
SDL_GetCurrentDisplayMode   :: (displayID: SDL_DisplayID) -> *SDL_DisplayMode #foreign sdl3;
SDL_SetWindowFullscreen     :: (window: *SDL_Window, fullscreen: bool) -> bool #foreign sdl3;
SDL_GetCurrentVideoDriver   :: () -> *u8 #foreign sdl3;

SDL_GL_SetAttribute   :: (attr: SDL_GLAttr, value: s32) -> bool #foreign sdl3;
SDL_GL_CreateContext  :: (window: *SDL_Window) -> SDL_GLContext #foreign sdl3;
SDL_GL_DestroyContext :: (gl_context: SDL_GLContext) -> bool #foreign sdl3;
SDL_GL_MakeCurrent    :: (window: *SDL_Window, gl_context: SDL_GLContext) -> bool #foreign sdl3;
SDL_GL_SetSwapInterval :: (interval: s32) -> bool #foreign sdl3;
SDL_GL_SwapWindow     :: (window: *SDL_Window) -> bool #foreign sdl3;
SDL_GL_GetProcAddress :: (proc: *u8) -> *void #foreign sdl3;

SDL_PollEvent        :: (event: *SDL_Event) -> bool #foreign sdl3;
SDL_WaitEvent        :: (event: *SDL_Event) -> bool #foreign sdl3;
SDL_WaitEventTimeout :: (event: *SDL_Event, timeoutMS: s32) -> bool #foreign sdl3;

SDL_StartTextInput     :: (window: *SDL_Window) -> bool #foreign sdl3;
SDL_StopTextInput      :: (window: *SDL_Window) -> bool #foreign sdl3;
SDL_GetModState        :: () -> SDL_Keymod #foreign sdl3;
SDL_GetKeyFromScancode :: (scancode: SDL_Scancode, modstate: SDL_Keymod, key_event: bool) -> SDL_Keycode #foreign sdl3;

SDL_GetMouseState :: (x: *float32, y: *float32) -> SDL_MouseButtonFlags #foreign sdl3;

SDL_GetClipboardText :: () -> *u8 #foreign sdl3;
SDL_SetClipboardText :: (text: *u8) -> bool #foreign sdl3;

SDL_ShowMessageBox :: (messageboxdata: *SDL_MessageBoxData, buttonid: *s32) -> bool #foreign sdl3;
