#include "JIT.h"
#include <libkern/OSCacheControl.h>
#include <mach/mach.h>
#include <signal.h>
#include <stdint.h>
#include <sys/ucontext.h>

// The two calls StikDebug documents for apps (StikJIT, INTEGRATION.md): it sees the breakpoint, does what x16 says
// and continues after it.
__attribute__((naked, noinline)) static void *ask_prepare(void *address, size_t length) {
    __asm__("mov x16, #1\n brk #0xf00d\n ret");
}

__attribute__((naked, noinline)) static void ask_detach(void) {
    __asm__("mov x16, #0\n brk #0xf00d\n ret");
}

static volatile sig_atomic_t unanswered;

// With no script listening the breakpoint comes back to us and would close the app: step over it instead.
static void on_trap(int number, siginfo_t *info, void *context) {
    uint64_t *pc = (uint64_t *)&((ucontext_t *)context)->uc_mcontext->__ss.__pc;
    if (*(uint32_t *)*pc != 0xD43E01A0) { // brk #0xf00d
        signal(SIGTRAP, SIG_DFL);
        return;
    }
    unanswered = 1;
    *pc += 4;
}

static struct sigaction catch_trap(void) {
    struct sigaction ours = {.sa_sigaction = on_trap, .sa_flags = SA_SIGINFO}, before;
    unanswered = 0;
    sigaction(SIGTRAP, &ours, &before);
    return before;
}

void *jit_prepare(size_t length, bool *answered) {
    struct sigaction before = catch_trap();
    void *code = ask_prepare(NULL, length);
    sigaction(SIGTRAP, &before, NULL);
    *answered = !unanswered;
    return code;
}

void jit_detach(void) {
    struct sigaction before = catch_trap();
    ask_detach();
    sigaction(SIGTRAP, &before, NULL);
}

int jit_run(void *code, size_t length) {
    // the same memory a second time, for writing: no page may be writable and runnable at once
    vm_address_t writable = 0;
    vm_prot_t now, most;
    if (vm_remap(mach_task_self(), &writable, length, 0, VM_FLAGS_ANYWHERE, mach_task_self(), (vm_address_t)code, FALSE, &now, &most, VM_INHERIT_NONE) != KERN_SUCCESS) return 1;
    int result = 0;
    if (vm_protect(mach_task_self(), writable, length, FALSE, VM_PROT_READ | VM_PROT_WRITE) != KERN_SUCCESS) result = 1;
    size_t places[] = {0, length - 8};
    for (uint32_t answer = 1; answer <= 4 && result == 0; answer++) {
        size_t place = places[answer % 2];
        uint32_t *to = (uint32_t *)(writable + place);
        to[0] = 0x52800000 | answer << 5; // mov w0, #answer
        to[1] = 0xD65F03C0;               // ret
        void *function = (char *)code + place;
        sys_icache_invalidate(function, 8);
        if (((uint32_t (*)(void))function)() != answer) result = 2;
    }
    vm_deallocate(mach_task_self(), writable, length);
    return result;
}
