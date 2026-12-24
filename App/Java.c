#include "Java.h"
#include "JIT.h"
#include "Input.h"
#include "Dns.h"
#include <dlfcn.h>
#include <jni.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

static JavaVM *vm;
static JNIEnv *env;

int java_start(const char *home, const char *folder, bool asks, char **own, int count, char *answer, size_t size) {
    char path[1024], errors[1100];
    // Java writes its troubles to the console, which nobody sees on a phone; the last game's stay for whoever looks why it closed
    char before[1024];
    snprintf(before, sizeof before, "%s/java-poprzedni.log", folder);
    snprintf(path, sizeof path, "%s/java.log", folder);
    rename(path, before);
    freopen(path, "w", stdout);
    // both write at the end, or one would write over what the other said
    freopen(path, "a", stdout);
    freopen(path, "a", stderr);
    setvbuf(stdout, NULL, _IONBF, 0);

    snprintf(path, sizeof path, "%s/lib/server/libjvm.dylib", home);
    void *library = dlopen(path, RTLD_NOW | RTLD_GLOBAL);
    jint (*create)(JavaVM **, void **, void *) = library ? dlsym(library, "JNI_CreateJavaVM") : NULL;
    if (!create) {
        snprintf(answer, size, "%s", dlerror());
        return 1;
    }
    setenv("XNU_HAS_TXM", asks ? "1" : "0", 1);
    snprintf(errors, sizeof errors, "-XX:ErrorFile=%s/java-crash.log", folder);
    JavaVMOption options[count + 4];
    options[0].optionString = errors;
    options[1].optionString = "-XX:+MirrorMappedCodeCache"; // code is written in one place and run in another, see jit_run
    options[2].optionString = "-XX:ReservedCodeCacheSize=128m";
    options[3].optionString = "-XX:-UsePerfData";
    for (int i = 0; i < count; i++) options[4 + i].optionString = own[i];
    JavaVMInitArgs args = {JNI_VERSION_21, count + 4, options, JNI_FALSE};
    jint status = create(&vm, (void **)&env, &args);
    if (asks) jit_detach();
    if (status == JNI_OK) return 0;
    snprintf(answer, size, "%d", status);
    return 2;
}

int java_try(char *answer, size_t size) {
    jclass proba = (*env)->FindClass(env, "Proba");
    jmethodID run = proba ? (*env)->GetStaticMethodID(env, proba, "run", "()Ljava/lang/String;") : NULL;
    jstring text = run ? (*env)->CallStaticObjectMethod(env, proba, run) : NULL;
    if ((*env)->ExceptionCheck(env) || !text) {
        (*env)->ExceptionDescribe(env);
        (*vm)->DetachCurrentThread(vm);
        return 3;
    }
    const char *chars = (*env)->GetStringUTFChars(env, text, NULL);
    snprintf(answer, size, "%s", chars);
    (*env)->ReleaseStringUTFChars(env, text, chars);
    (*vm)->DetachCurrentThread(vm);
    return 0;
}

static jobjectArray words(JNIEnv *env, char **from, int count) {
    jobjectArray list = (*env)->NewObjectArray(env, count, (*env)->FindClass(env, "java/lang/String"), NULL);
    for (int i = 0; i < count; i++) (*env)->SetObjectArrayElement(env, list, i, (*env)->NewStringUTF(env, from[i]));
    return list;
}

bool java_step(char **arguments, int count) {
    JNIEnv *here;
    if ((*vm)->AttachCurrentThread(vm, (void **)&here, NULL) != JNI_OK) return false;
    jclass type = (*here)->FindClass(here, "pl/slashclient/boot/Main");
    jmethodID run = type ? (*here)->GetStaticMethodID(here, type, "step", "([Ljava/lang/String;)V") : NULL;
    if (run) (*here)->CallStaticVoidMethod(here, type, run, words(here, arguments, count));
    bool bad = (*here)->ExceptionCheck(here);
    if (bad) {
        (*here)->ExceptionDescribe(here);
        printf("slash: a step failed\n"); // core.js says it in words
    }
    (*vm)->DetachCurrentThread(vm);
    return !bad;
}

static void *open_library(const char *folder, const char *name) {
    char path[1024];
    snprintf(path, sizeof path, "%s/%s", folder, name);
    void *library = dlopen(path, RTLD_NOW | RTLD_GLOBAL);
    if (!library) fprintf(stderr, "%s\n", dlerror());
    return library;
}

static jstring srv(JNIEnv *env, jclass type, jstring name) {
    char answer[300];
    const char *chars = (*env)->GetStringUTFChars(env, name, NULL);
    bool there = dns_srv(chars, answer, sizeof answer);
    (*env)->ReleaseStringUTFChars(env, name, chars);
    return there ? (*env)->NewStringUTF(env, answer) : NULL;
}

void java_game(const char *natives, const char *name, char **arguments, int count) {
    printf("main thread's stack: %zu KB\n", pthread_get_stacksize_np(pthread_self()) >> 10);
    // SDL finds Vulkan among what is already loaded
    open_library(natives, "libMoltenVK.dylib");
    // SDL usually starts the app itself; here the launcher did, so SDL is told that the main thread is ready and may handle touches
    void *sdl = open_library(natives, "libSDL3.dylib");
    void (*ready)(void) = sdl ? dlsym(sdl, "SDL_SetMainReady") : NULL;
    void (*pump)(bool) = sdl ? dlsym(sdl, "SDL_SetiOSEventPump") : NULL;
    if (ready) ready();
    if (pump) pump(true);
    input_open(sdl);

    jclass game = (*env)->FindClass(env, name);
    JNINativeMethod asked = {"srv", "(Ljava/lang/String;)Ljava/lang/String;", (void *)srv};
    if (game) (*env)->RegisterNatives(env, game, &asked, 1);
    jmethodID run = game ? (*env)->GetStaticMethodID(env, game, "main", "([Ljava/lang/String;)V") : NULL;
    if (run) {
        (*env)->CallStaticVoidMethod(env, game, run, words(env, arguments, count));
    }
    bool bad = (*env)->ExceptionCheck(env);
    if (bad) (*env)->ExceptionDescribe(env);
    (*vm)->DestroyJavaVM(vm);
    // Java cannot start again in the same app, so the app ends with the game
    _Exit(bad);
}
