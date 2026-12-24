#include "Input.h"
#include <dlfcn.h>
#include <stdio.h>

static bool (*world)(void);
static bool (*field)(int *, int *);
static void (*key)(int, bool);
static void (*move)(float, float, bool);
static void (*button)(int, bool);
static void (*wheel)(float);
static void (*keyboard)(bool);
static void (*away)(bool);
static bool (*push)(void *);

void input_open(void *sdl) {
    if (!sdl) return;
    world = dlsym(sdl, "slash_world");
    field = dlsym(sdl, "slash_field");
    key = dlsym(sdl, "slash_key");
    move = dlsym(sdl, "slash_move");
    button = dlsym(sdl, "slash_button");
    wheel = dlsym(sdl, "slash_wheel");
    keyboard = dlsym(sdl, "slash_keyboard");
    away = dlsym(sdl, "slash_away");
    push = dlsym(sdl, "SDL_PushEvent");
    printf("touch buttons: %s\n", world && field && key && move && button && wheel && keyboard && away ? "ready" : "MISSING from SDL");
}

bool input_world(void) { return world && world(); }
bool input_field(int *top, int *height) { return field && field(top, height); }
void input_key(int scancode, bool down) { if (key) key(scancode, down); }
void input_move(float x, float y, bool relative) { if (move) move(x, y, relative); }
void input_button(int number, bool down) { if (button) button(number, down); }
void input_wheel(float y) { if (wheel) wheel(y); }
void input_keyboard(bool show) { if (keyboard) keyboard(show); }
void input_away(bool gone) { if (away) away(gone); }

void input_quit(void) {
    // an SDL_Event is 128 bytes and begins with its type; this one is SDL_EVENT_QUIT
    union { unsigned type; long long whole[16]; } event = { .type = 0x100 };
    if (push) push(&event);
}
