#include <stdbool.h>
#include <stddef.h>

/// Asks StikDebug's universal.js script for memory the phone will run code from. NULL when it gave none;
/// `answered` says whether a script was listening at all.
void *_Nullable jit_prepare(size_t length, bool *_Nonnull answered);

/// Lets the debugger go. The memory it prepared stays.
void jit_detach(void);

/// Writes small functions at both ends of `code` and runs them, twice, because Java also replaces its code.
/// 0: it works, 1: the memory cannot be written, 2: a function gave a wrong answer. A phone that refuses closes the app.
int jit_run(void *_Nonnull code, size_t length);
