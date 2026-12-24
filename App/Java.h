#include <stdbool.h>
#include <stddef.h>

/// Starts Java from `home` inside this app and runs Proba from its proba.jar, whose answer goes to `answer`.
/// `asks`: Java gets its memory for code from StikDebug, which must be listening. Works once in an app's life.
/// 0: it works, 1: no libjvm (why is in `answer`), 2: Java did not start, 3: the program failed. Details are in the log.
int java_try(const char *_Nonnull home, const char *_Nonnull folder, bool asks, char *_Nonnull answer, size_t size);
