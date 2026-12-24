// Only for trials in the simulator, whose graphics chip lacks two things every iPhone has.
// One the game refuses to start without: an indirect draw that
// begins at another copy than the first (drawIndirectFirstInstance). The game is told it is there, and MoltenVK is not asked for it.
// shortcut: such draws come out wrong there, good enough to see the menu; every iPhone that runs iOS 17 has the real thing.
// The other: indexed draws whose vertices do not begin at the buffer's start (vertexOffset). They are made here by moving the buffers.
#define VK_NO_PROTOTYPES
#include <dlfcn.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <vulkan/vulkan.h>

static PFN_vkGetInstanceProcAddr real;
static PFN_vkGetPhysicalDeviceFeatures2 features2;
static PFN_vkCreateDevice createDevice;

static VKAPI_ATTR void VKAPI_CALL fullFeatures(VkPhysicalDevice device, VkPhysicalDeviceFeatures2 *out) {
    features2(device, out);
    out->features.drawIndirectFirstInstance = VK_TRUE;
}

static VKAPI_ATTR VkResult VKAPI_CALL plainDevice(VkPhysicalDevice device, const VkDeviceCreateInfo *info, const VkAllocationCallbacks *a, VkDevice *out) {
    VkDeviceCreateInfo copy = *info;
    VkPhysicalDeviceFeatures plain;
    if (info->pEnabledFeatures) {
        plain = *info->pEnabledFeatures;
        plain.drawIndirectFirstInstance = VK_FALSE;
        copy.pEnabledFeatures = &plain;
    }
    for (VkBaseOutStructure *s = (VkBaseOutStructure *)info->pNext; s; s = s->pNext) {
        if (s->sType == VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2) ((VkPhysicalDeviceFeatures2 *)s)->features.drawIndirectFirstInstance = VK_FALSE;
    }
    return createDevice(device, &copy, a, out);
}

// ---- vertexOffset

enum { SLOTS = 16, ROOMS = 1 << 16 };
typedef struct { VkDeviceSize step[SLOTS]; VkBool32 dynamic; } Steps;
typedef struct { Steps steps; VkBuffer buffer[SLOTS]; VkDeviceSize at[SLOTS], step[SLOTS]; } Drawing;
typedef struct { const void *of; void *value; } Room;
static Room pipelines[ROOMS], drawings[ROOMS];
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static PFN_vkCreateGraphicsPipelines createPipelines;
static PFN_vkCmdBindPipeline bindPipeline;
static PFN_vkCmdBindVertexBuffers bindBuffers;
static PFN_vkCmdBindVertexBuffers2 bindBuffers2;
static PFN_vkCmdDrawIndexed drawIndexed;
static PFN_vkGetDeviceProcAddr deviceProc;

/// What is remembered about a pipeline or a command buffer; `size` makes it when it is not there. Rooms are never given back.
static void *kept(Room *rooms, const void *of, size_t size) {
    void *value = NULL;
    pthread_mutex_lock(&lock);
    for (size_t i = ((size_t)of >> 4) * 2654435761u % ROOMS, n = 0; n < ROOMS; i = (i + 1) % ROOMS, n++) {
        if (!rooms[i].of && size) rooms[i] = (Room){of, calloc(1, size)};
        if (!rooms[i].of || rooms[i].of == of) { value = rooms[i].value; break; }
    }
    pthread_mutex_unlock(&lock);
    return value;
}

static VKAPI_ATTR VkResult VKAPI_CALL steppedPipelines(VkDevice d, VkPipelineCache c, uint32_t count, const VkGraphicsPipelineCreateInfo *info, const VkAllocationCallbacks *a, VkPipeline *out) {
    for (uint32_t i = 0; i < count; i++) {
        // the simulator's Metal stops the app over a pipeline that draws into nothing, which a phone takes
        for (VkBaseOutStructure *s = (VkBaseOutStructure *)info[i].pNext; s; s = s->pNext) {
            if (s->sType != VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO) continue;
            VkPipelineRenderingCreateInfo *r = (VkPipelineRenderingCreateInfo *)s;
            bool any = r->depthAttachmentFormat || r->stencilAttachmentFormat;
            for (uint32_t k = 0; k < r->colorAttachmentCount; k++) any |= r->pColorAttachmentFormats[k] != VK_FORMAT_UNDEFINED;
            if (!any) r->depthAttachmentFormat = VK_FORMAT_D32_SFLOAT;
        }
    }
    VkResult result = createPipelines(d, c, count, info, a, out);
    for (uint32_t i = 0; i < count; i++) {
        Steps *s = out[i] ? kept(pipelines, (void *)out[i], sizeof *s) : NULL;
        if (!s) continue;
        memset(s, 0, sizeof *s);
        const VkPipelineVertexInputStateCreateInfo *in = info[i].pVertexInputState;
        for (uint32_t b = 0; in && b < in->vertexBindingDescriptionCount; b++) {
            VkVertexInputBindingDescription v = in->pVertexBindingDescriptions[b];
            if (v.binding < SLOTS && v.inputRate == VK_VERTEX_INPUT_RATE_VERTEX) s->step[v.binding] = v.stride ? v.stride : 1;
        }
        const VkPipelineDynamicStateCreateInfo *dynamic = info[i].pDynamicState;
        for (uint32_t k = 0; dynamic && k < dynamic->dynamicStateCount; k++) s->dynamic |= dynamic->pDynamicStates[k] == VK_DYNAMIC_STATE_VERTEX_INPUT_BINDING_STRIDE;
    }
    return result;
}

static VKAPI_ATTR void VKAPI_CALL steppedPipeline(VkCommandBuffer c, VkPipelineBindPoint point, VkPipeline p) {
    Steps *s = point == VK_PIPELINE_BIND_POINT_GRAPHICS ? kept(pipelines, (void *)p, 0) : NULL;
    if (s) ((Drawing *)kept(drawings, c, sizeof(Drawing)))->steps = *s;
    bindPipeline(c, point, p);
}

static VKAPI_ATTR void VKAPI_CALL steppedBuffers2(VkCommandBuffer c, uint32_t first, uint32_t count, const VkBuffer *b, const VkDeviceSize *at, const VkDeviceSize *sizes, const VkDeviceSize *steps) {
    Drawing *d = kept(drawings, c, sizeof *d);
    for (uint32_t i = 0; i < count && first + i < SLOTS; i++) {
        d->buffer[first + i] = b[i];
        d->at[first + i] = at[i];
        if (steps) d->step[first + i] = steps[i];
    }
    if (sizes || steps) bindBuffers2(c, first, count, b, at, sizes, steps); else bindBuffers(c, first, count, b, at);
}
static VKAPI_ATTR void VKAPI_CALL steppedBuffers(VkCommandBuffer c, uint32_t first, uint32_t count, const VkBuffer *b, const VkDeviceSize *at) { steppedBuffers2(c, first, count, b, at, NULL, NULL); }

static VKAPI_ATTR void VKAPI_CALL steppedDraw(VkCommandBuffer c, uint32_t indices, uint32_t copies, uint32_t first, int32_t offset, uint32_t firstCopy) {
    Drawing *d = offset ? kept(drawings, c, 0) : NULL;
    for (int turn = 0; turn < (d ? 2 : 1); turn++) {
        for (uint32_t i = 0; d && i < SLOTS; i++) {
            if (!d->steps.step[i] || !d->buffer[i]) continue;
            VkDeviceSize step = d->steps.dynamic ? d->step[i] : d->steps.step[i], at = d->at[i] + (turn ? 0 : (int64_t)offset * (int64_t)step);
            if (d->steps.dynamic) bindBuffers2(c, i, 1, &d->buffer[i], &at, NULL, &step); else bindBuffers(c, i, 1, &d->buffer[i], &at);
        }
        if (!turn) drawIndexed(c, indices, copies, first, d ? 0 : offset, firstCopy);
    }
}

static PFN_vkVoidFunction stepped(const char *name, PFN_vkVoidFunction found) {
#define OURS(text, keep, ours) if (!strcmp(name, text) || !strcmp(name, text "EXT")) { keep = (__typeof__(keep))found; return (PFN_vkVoidFunction)ours; }
    if (!found) return found;
    OURS("vkCreateGraphicsPipelines", createPipelines, steppedPipelines)
    OURS("vkCmdBindPipeline", bindPipeline, steppedPipeline)
    OURS("vkCmdBindVertexBuffers", bindBuffers, steppedBuffers)
    OURS("vkCmdBindVertexBuffers2", bindBuffers2, steppedBuffers2)
    OURS("vkCmdDrawIndexed", drawIndexed, steppedDraw)
    return found;
}
static VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL steppedProc(VkDevice device, const char *name) {
    // whichever of these the caller asks for, the others are needed too
    if (!bindBuffers) bindBuffers = (PFN_vkCmdBindVertexBuffers)deviceProc(device, "vkCmdBindVertexBuffers");
    return stepped(name, deviceProc(device, name));
}

static void *from(const char *name) { return dlsym(dlopen("@loader_path/libMoltenVK-real.dylib", RTLD_NOW), name); }

/// OpenGL (native/gl) asks for this one by itself.
VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL vkGetDeviceProcAddr(VkDevice device, const char *name) {
    if (!deviceProc) deviceProc = (PFN_vkGetDeviceProcAddr)from("vkGetDeviceProcAddr");
    return steppedProc(device, name);
}

VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL vkGetInstanceProcAddr(VkInstance instance, const char *name) {
    if (!real) real = (PFN_vkGetInstanceProcAddr)from("vkGetInstanceProcAddr");
    PFN_vkVoidFunction found = real(instance, name);
    if (found && !strncmp(name, "vkGetPhysicalDeviceFeatures2", 28)) {
        features2 = (PFN_vkGetPhysicalDeviceFeatures2)found;
        return (PFN_vkVoidFunction)fullFeatures;
    }
    if (found && !strcmp(name, "vkCreateDevice")) {
        createDevice = (PFN_vkCreateDevice)found;
        return (PFN_vkVoidFunction)plainDevice;
    }
    if (found && !strcmp(name, "vkGetDeviceProcAddr")) {
        deviceProc = (PFN_vkGetDeviceProcAddr)found;
        return (PFN_vkVoidFunction)steppedProc;
    }
    return stepped(name, found);
}
