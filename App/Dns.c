#include "Dns.h"
#include <dns_sd.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <time.h>

typedef struct {
    char *answer;
    size_t size;
    int best; // the lowest priority so far, -1 for none
    bool over;
} Search;

/// The name in a record: a length before each part, 0 at the end.
static bool read_name(const uint8_t *at, const uint8_t *end, char *out, size_t size) {
    size_t n = 0;
    while (at < end && *at) {
        size_t part = *at++;
        if (part > 63 || part > (size_t)(end - at) || n + part + 2 > size) return false;
        for (size_t i = 0; i < part; i++) {
            // nothing but what a server's address may have: the game takes this text apart at its spaces
            if (at[i] <= ' ' || at[i] > '~') return false;
            out[n++] = (char)at[i];
        }
        out[n++] = '.';
        at += part;
    }
    out[n] = 0;
    return n > 0 && at < end;
}

static void found(DNSServiceRef service, DNSServiceFlags flags, uint32_t interface, DNSServiceErrorType error, const char *name,
                  uint16_t type, uint16_t class, uint16_t length, const void *data, uint32_t ttl, void *context) {
    Search *search = context;
    const uint8_t *d = data;
    char target[256];
    if (error == kDNSServiceErr_NoError && type == kDNSServiceType_SRV && length > 6 && (flags & kDNSServiceFlagsAdd)
        && read_name(d + 6, d + length, target, sizeof target)) {
        int priority = d[0] << 8 | d[1];
        if (search->best < 0 || priority < search->best) {
            search->best = priority;
            snprintf(search->answer, search->size, "%d %d %d %s", priority, d[2] << 8 | d[3], d[4] << 8 | d[5], target);
        }
    }
    // a name that only leads to another one comes first, and the record after it
    if (!(flags & kDNSServiceFlagsMoreComing) && (error || type == kDNSServiceType_SRV)) search->over = true;
}

bool dns_srv(const char *name, char *answer, size_t size) {
    Search search = {answer, size, -1, false};
    DNSServiceRef service;
    // with intermediates iOS also says that there is no such record, instead of waiting for one
    if (DNSServiceQueryRecord(&service, kDNSServiceFlagsReturnIntermediates, 0, name, kDNSServiceType_SRV, kDNSServiceClass_IN, found, &search)) return false;
    struct pollfd wait = {DNSServiceRefSockFD(service), POLLIN, 0};
    uint64_t end = clock_gettime_nsec_np(CLOCK_MONOTONIC) + 5000000000ull;
    while (!search.over) {
        uint64_t now = clock_gettime_nsec_np(CLOCK_MONOTONIC);
        if (now >= end || poll(&wait, 1, (int)((end - now) / 1000000) + 1) <= 0 || DNSServiceProcessResult(service)) break;
    }
    DNSServiceRefDeallocate(service);
    return search.best >= 0;
}
