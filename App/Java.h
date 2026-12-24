#include <stdbool.h>
#include <stddef.h>

/// Starts Java from `home` inside this app with `options`. What it prints goes to java.log in `folder`.
/// `asks`: Java gets its memory for code from StikDebug, which must be listening. Works once in an app's life, and the
/// thread that calls it must also call the two below. 0: it runs, 1: no libjvm (why is in `answer`), 2: it did not start.
int java_start(const char *_Nonnull home, const char *_Nonnull folder, bool asks, char *_Nullable *_Nonnull options, int count, char *_Nonnull answer, size_t size);

/// Runs Proba, whose answer goes to `answer`. 3: it failed, and java.log says why.
int java_try(char *_Nonnull answer, size_t size);

/// Runs one step of a loader's installer (boot/): from any thread but the one that started Java, before the game. What goes wrong is in java.log.
bool java_step(char *_Nullable *_Nonnull arguments, int count);

/// Runs `name` (with slashes) with `arguments` until the game ends. Only on the app's main thread, where iOS wants its windows
/// made. `natives`: the folder with the game's libraries.
void java_game(const char *_Nonnull natives, const char *_Nonnull name, char *_Nullable *_Nonnull arguments, int count);
