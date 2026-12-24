#include <stdbool.h>

/// What the touch buttons send to the game. The functions themselves are in our SDL (native/input.c), which is opened together with
/// the game; before that they do nothing. Only on the main thread.
void input_open(void *_Nullable sdl);

bool input_world(void);
bool input_field(int *_Nonnull top, int *_Nonnull height);
void input_key(int scancode, bool down);
void input_move(float x, float y, bool relative);
void input_button(int button, bool down);
void input_wheel(float y);
void input_keyboard(bool show);
/// The game stands still while the player is out of the app.
void input_away(bool away);
/// As if the player closed the game's window.
void input_quit(void);
