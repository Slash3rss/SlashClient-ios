// Desktop OpenGL for the game versions that do not draw with Vulkan. The OpenGL itself is Mesa: its Zink driver turns it
// into Vulkan, and MoltenVK turns that into Metal. This file is what EGL or GLFW would be elsewhere: it makes contexts and
// puts pictures in a Metal layer. The same file as in the launcher for Android but for the window. It is built inside Mesa (mesa.patch adds the target), because it talks to Mesa from the inside.
#import <QuartzCore/CAMetalLayer.h>
#include <stdarg.h>
#include <stdlib.h>
#include <vulkan/vulkan.h>
#include <vulkan/vulkan_metal.h>
#include "frontend/api.h"
#include "kopper_interface.h"
#include "main/context.h"
#include "main/glthread.h"
#include "pipe/p_context.h"
#include "pipe/p_screen.h"
#include "mapi/glapi/glapi.h"
#include "state_tracker/st_context.h"
#include "util/log.h"
#include "util/os_time.h"
#include "util/u_atomic.h"
#include "util/u_inlines.h"
#include "util/u_memory.h"
#include "zink/zink_kopper.h"
#include "zink/zink_public.h"
#include "slashgl.h"

#define VISIBLE __attribute__((visibility("default")))

struct slash {
    struct pipe_frontend_drawable base;  // first, Mesa hands it back to us
    struct st_context* st;
    CAMetalLayer* window;                // NULL: the game draws to memory
    struct pipe_resource* back;
    struct pipe_resource* depth;
    int width, height, interval;
};

static __thread char problem[256];
static int interval = 1;
static struct pipe_frontend_screen screen;
static simple_mtx_t lock = SIMPLE_MTX_INITIALIZER;
static struct st_visual visual = {
    .buffer_mask = ST_ATTACHMENT_BACK_LEFT_MASK | ST_ATTACHMENT_DEPTH_STENCIL_MASK,
    .color_format = PIPE_FORMAT_R8G8B8A8_UNORM,
    .depth_stencil_format = PIPE_FORMAT_Z24_UNORM_S8_UINT,  // not on Apple's chips, see slashgl_create
};

static void* fail(const char* format, ...) {
    va_list list;
    va_start(list, format);
    vsnprintf(problem, sizeof problem, format, list);
    va_end(list);
    mesa_loge("slashgl: %s", problem);
    return NULL;
}
static int noParam(struct pipe_frontend_screen* s, enum st_manager_param p) { return 0; }

// Mesa asks for our pictures again before the next draw
static void renew(struct slash* s) {
    p_atomic_inc(&s->base.stamp);
    st_context_invalidate_state(s->st, ST_INVALIDATE_FB_STATE);
}
static void sized(struct slash* s, int w, int h) {
    if (w <= 0 || h <= 0 || w == s->width && h == s->height) return;
    s->width = w;
    s->height = h;
    // the window's picture keeps its place and only learns the new size, a surface may not be made twice for one window
    if (s->back && s->window) {
        s->back->width0 = w;
        s->back->height0 = h;
    } else pipe_resource_reference(&s->back, NULL);
    pipe_resource_reference(&s->depth, NULL);
    renew(s);
}

static bool validate(struct st_context* st, struct pipe_frontend_drawable* d, const enum st_attachment_type* what, unsigned count,
                     struct pipe_resource** out, struct pipe_resource** resolve) {
    struct slash* s = (struct slash*)d;
    struct pipe_resource t = {.target = PIPE_TEXTURE_2D, .width0 = s->width, .height0 = s->height, .depth0 = 1, .array_size = 1};
    for (unsigned i = 0; i < count; i++) {
        struct pipe_resource** r = NULL;
        if (what[i] == ST_ATTACHMENT_BACK_LEFT) {
            r = &s->back;
            t.format = visual.color_format;
            t.bind = PIPE_BIND_RENDER_TARGET | PIPE_BIND_SAMPLER_VIEW;
            if (!*r && s->window) {
                struct kopper_loader_info info = {.initial_swap_interval = interval, .present_opaque = true};
                VkMetalSurfaceCreateInfoEXT* a = (VkMetalSurfaceCreateInfoEXT*)&info.bos;
                STATIC_ASSERT(sizeof info.bos >= sizeof *a);
                a->sType = VK_STRUCTURE_TYPE_METAL_SURFACE_CREATE_INFO_EXT;
                a->pLayer = s->window;
                t.bind |= PIPE_BIND_DISPLAY_TARGET;
                *r = screen.screen->resource_create_drawable(screen.screen, &t, &info);
                s->interval = interval;
                if (!*r) {
                    fail("no picture for the window (%dx%d)", s->width, s->height);
                    CFRelease(s->window);
                    s->window = NULL;
                    t.bind &= ~PIPE_BIND_DISPLAY_TARGET;
                }
            }
        } else if (what[i] == ST_ATTACHMENT_DEPTH_STENCIL) {
            r = &s->depth;
            t.format = visual.depth_stencil_format;
            t.bind = PIPE_BIND_DEPTH_STENCIL;
        }
        if (r && !*r) *r = screen.screen->resource_create(screen.screen, &t);
        pipe_resource_reference(&out[i], r ? *r : NULL);
    }
    return true;
}
static bool nothing(struct st_context* st, struct pipe_frontend_drawable* d) { return true; }
static bool noFront(struct st_context* st, struct pipe_frontend_drawable* d, enum st_attachment_type t) { return true; }

static void finish(struct slash* s) {
    struct pipe_fence_handle* fence = NULL;
    _mesa_glthread_finish(s->st->ctx);
    st_context_flush(s->st, ST_FLUSH_WAIT, &fence, NULL, NULL);
}

VISIBLE void* slashgl_create(void* window, int major, int minor, int core, void* share) {
    static uint32_t id;
    static struct st_context_attribs wish;  // Mesa keeps pointers into it
    enum st_context_error error = ST_CONTEXT_SUCCESS;
    simple_mtx_lock(&lock);
    if (!screen.screen) {
        // with Metal heaps nothing shows when corners and their numbers share one large buffer, as in every display list
        setenv("MVK_CONFIG_USE_MTLHEAP", "0", 0);
        screen.screen = zink_create_screen(NULL, NULL);
        screen.get_param = noParam;
        if (screen.screen && !screen.screen->is_format_supported(screen.screen, visual.depth_stencil_format, PIPE_TEXTURE_2D, 0, 0, PIPE_BIND_DEPTH_STENCIL))
            visual.depth_stencil_format = PIPE_FORMAT_Z32_FLOAT;  // every device has it, and the game keeps its depth in a framebuffer of its own
    }
    struct slash* s = screen.screen ? CALLOC_STRUCT(slash) : NULL;
    if (s) {
        wish.profile = core ? API_OPENGL_CORE : API_OPENGL_COMPAT;
        wish.major = major;
        wish.minor = minor;
        wish.visual = visual;
        s->st = st_api_create_context(&screen, &wish, &error, share ? ((struct slash*)share)->st : NULL);
    }
    if (!s || !s->st) {
        if (!screen.screen) fail("this phone's Vulkan cannot carry OpenGL");
        else fail(error == ST_CONTEXT_ERROR_BAD_VERSION ? "OpenGL %d.%d is more than this phone has" : "no OpenGL %d.%d context", major, minor);
        FREE(s);
        simple_mtx_unlock(&lock);
        return NULL;
    }
    s->base.ID = ++id;
    s->base.stamp = 1;
    simple_mtx_unlock(&lock);
    s->base.fscreen = &screen;
    s->base.visual = &visual;
    s->base.validate = validate;
    s->base.flush_front = noFront;
    s->base.flush_swapbuffers = nothing;
    s->width = s->height = 1;
    slashgl_window(s, window);
    return s;
}

VISIBLE int slashgl_make_current(void* context) {
    struct slash* s = context;
    if (st_api_make_current(s ? s->st : NULL, s ? &s->base : NULL, s ? &s->base : NULL)) return 1;
    fail("the context could not be made current");
    return 0;
}

VISIBLE void slashgl_window(void* context, void* layer) {
    CAMetalLayer* window = layer;
    struct slash* s = context;
    if (!s || s->window == window) return;
    bool current = st_api_get_current() == s->st;
    if (s->back) finish(s);
    CAMetalLayer* old = s->window;
    s->window = window;
    pipe_resource_reference(&s->back, NULL);
    renew(s);
    if (window) {
        CFRetain(window);
        // what MoltenVK will answer when asked for the window's size
        sized(s, window.bounds.size.width * window.contentsScale, window.bounds.size.height * window.contentsScale);
    }
    if (old) {
        // lets go of the old window's picture now, not at the next draw
        if (current) {
            st_api_make_current(s->st, &s->base, &s->base);
            finish(s);
        }
        CFRelease(old);
    }
}

static void beforeSwap(void* context) {
    struct slash* s = context;
    if (s->back) s->st->pipe->flush_resource(s->st->pipe, s->back);
}
// Where the time of a picture goes, into the game's log. Every five seconds the next of three ways gets its turn (zink_kopper.c).
static void measure(int64_t begin) {
    extern int64_t slash_spent[4];
    extern int slash_trial;
    static int64_t since, before, own, longest, was[4];
    static int pictures;
    int64_t end = os_time_get_nano(), now[4];
    if (before) {
        own += begin - before;
        longest = MAX2(longest, end - before);
        pictures++;
    } else since = end;
    before = end;
    if (end - since < 5000000000) return;
    double each = 1e6 * pictures;
    for (int i = 0; i < 4; i++) now[i] = p_atomic_read(&slash_spent[i]);
    fprintf(stderr, "SLASHGL %d: %.0f FPS, %.1f ms (max %.0f): game %.1f, screen %.1f, chip %.1f, driver %.1f, show %.1f\n", slash_trial, pictures * 1e9 / (end - since), (end - since) / each, longest / 1e6,
            own / each, (now[0] - was[0]) / each, (now[1] - was[1]) / each, (now[2] - was[2]) / each, (now[3] - was[3]) / each);
    memcpy(was, now, sizeof was);
    since = end;
    own = longest = pictures = 0;
    slash_trial = (slash_trial + 1) % 3;
}
static void swap(struct slash* s);
VISIBLE void slashgl_swap(void* context) {
    if (!context) return;
    int64_t begin = os_time_get_nano();
    swap(context);
    measure(begin);
}
static void swap(struct slash* s) {
    _mesa_glthread_finish(s->st->ctx);
    st_context_flush(s->st, ST_FLUSH_END_OF_FRAME, NULL, beforeSwap, s);
    if (!s->window || !s->back) return;
    screen.screen->flush_frontbuffer(screen.screen, s->st->pipe, s->back, 0, 0, NULL, 0, NULL);
    renew(s);
    int w = s->width, h = s->height;
    // false when the window is lost: draw to memory until slashgl_window brings a new one
    if (!zink_kopper_check(s->back) || !zink_kopper_update(screen.screen, s->back, &w, &h)) {
        fail("the window is gone");
        slashgl_window(s, NULL);
        return;
    }
    if (s->interval != interval) zink_kopper_set_swap_interval(screen.screen, s->back, s->interval = interval);
    sized(s, w, h);
}
VISIBLE void slashgl_swap_interval(int i) { interval = i < 0 ? 0 : i; }

VISIBLE void slashgl_destroy(void* context) {
    struct slash* s = context;
    if (!s) return;
    slashgl_window(s, NULL);
    if (st_api_get_current() == s->st) st_api_make_current(NULL, NULL, NULL);
    pipe_resource_reference(&s->back, NULL);
    pipe_resource_reference(&s->depth, NULL);
    st_api_destroy_drawable(&s->base);
    st_destroy_context(s->st);
    FREE(s);
}

VISIBLE void* slashgl_proc(const char* name) { return (void*)_mesa_glapi_get_proc_address(name); }
VISIBLE const char* slashgl_error(void) { return problem; }
