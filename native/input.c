
// ---- SlashClient, added by native/build.sh: what the launcher's touch buttons send to the game (App/TouchControls.swift). It goes
// through SDL's own functions, not SDL_PushEvent, because the game also asks SDL which keys are held.
#include "SDL_keyboard_c.h"
#include <CoreFoundation/CoreFoundation.h>
#include <stdlib.h>

extern bool UIKit_StartTextInput(SDL_VideoDevice *_this, SDL_Window *window, SDL_PropertiesID props);
extern bool UIKit_StopTextInput(SDL_VideoDevice *_this, SDL_Window *window);
bool slash_wanted; // read by UIKit_StartTextInput

/// How much of the screen's own resolution the game draws in, as the launcher's settings say; 1 is all of it.
float slash_scale(void)
{
    const char *wanted = getenv("SLASH_SCALE");
    float scale = wanted ? (float)SDL_atof(wanted) : 1.0f;
    return scale >= 0.25f && scale < 1.0f ? scale : 1.0f;
}

static bool slash_gone;

/// The player has left the app. iOS lets no app draw in the background and Vulkan would be lost for good, so the game waits
/// inside its next look for events (UIKit_PumpEvents) until the player is back.
SDL_DECLSPEC void slash_away(bool away)
{
    slash_gone = away;
}

void slash_wait(void)
{
    while (slash_gone) {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, true);
    }
}

static SDL_Window *slash_window(void)
{
    SDL_VideoDevice *video = SDL_GetVideoDevice();
    return video ? video->windows : NULL;
}

/// The game holds the mouse: a world is on the screen and no menu.
SDL_DECLSPEC bool slash_world(void)
{
    SDL_Window *window = slash_window();
    return window && SDL_GetWindowRelativeMouseMode(window);
}

/// Where the text field that waits for typing is, in points; false without one.
SDL_DECLSPEC bool slash_field(int *top, int *height)
{
    SDL_Window *window = slash_window();
    SDL_Rect area = { 0, 0, 0, 0 };
    if (!window || !SDL_TextInputActive(window) || !SDL_GetTextInputArea(window, &area, NULL)) {
        return false;
    }
    *top = area.y;
    *height = area.h;
    return true;
}

SDL_DECLSPEC void slash_key(int scancode, bool down)
{
    SDL_SendKeyboardKey(0, SDL_GLOBAL_KEYBOARD_ID, 0, (SDL_Scancode)scancode, down);
}

SDL_DECLSPEC void slash_move(float x, float y, bool relative)
{
    SDL_SendMouseMotion(0, slash_window(), SDL_GLOBAL_MOUSE_ID, relative, x, y);
}

SDL_DECLSPEC void slash_button(int button, bool down)
{
    SDL_SendMouseButton(0, slash_window(), SDL_GLOBAL_MOUSE_ID, (Uint8)button, down);
}

SDL_DECLSPEC void slash_wheel(float y)
{
    SDL_SendMouseWheel(0, slash_window(), SDL_GLOBAL_MOUSE_ID, 0.0f, y, SDL_MOUSEWHEEL_NORMAL);
}

SDL_DECLSPEC void slash_keyboard(bool show)
{
    SDL_Window *window = slash_window();
    if (!window) {
        return;
    }
    slash_wanted = show;
    if (show) {
        UIKit_StartTextInput(SDL_GetVideoDevice(), window, 0);
    } else {
        UIKit_StopTextInput(SDL_GetVideoDevice(), window);
    }
    slash_wanted = false;
}
