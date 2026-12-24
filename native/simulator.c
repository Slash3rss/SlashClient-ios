// Only for trials in the simulator, whose graphics chip lacks one thing the game refuses to start without: an indirect draw that
// begins at another copy than the first (drawIndirectFirstInstance). The game is told it is there, and MoltenVK is not asked for it.
// shortcut: such draws come out wrong there, good enough to see the menu; every iPhone that runs iOS 17 has the real thing.
#define VK_NO_PROTOTYPES
#include <dlfcn.h>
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

VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL vkGetInstanceProcAddr(VkInstance instance, const char *name) {
    if (!real) real = (PFN_vkGetInstanceProcAddr)dlsym(dlopen("@loader_path/libMoltenVK-real.dylib", RTLD_NOW), "vkGetInstanceProcAddr");
    PFN_vkVoidFunction found = real(instance, name);
    if (found && !strncmp(name, "vkGetPhysicalDeviceFeatures2", 28)) {
        features2 = (PFN_vkGetPhysicalDeviceFeatures2)found;
        return (PFN_vkVoidFunction)fullFeatures;
    }
    if (found && !strcmp(name, "vkCreateDevice")) {
        createDevice = (PFN_vkCreateDevice)found;
        return (PFN_vkVoidFunction)plainDevice;
    }
    return found;
}
