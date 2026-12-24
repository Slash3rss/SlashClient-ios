#include <stdbool.h>
#include <stddef.h>

/// Asks iOS for the SRV record of a name: "priority weight port name." of the best one. False without one, or after 5 seconds.
bool dns_srv(const char *_Nonnull name, char *_Nonnull answer, size_t size);
