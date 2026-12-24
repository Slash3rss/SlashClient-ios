#include "Java.h"
#include "JIT.h"
#include <dlfcn.h>
#include <jni.h>
#include <stdio.h>
#include <stdlib.h>

int java_try(const char *home, const char *folder, bool asks, char *answer, size_t size) {
    char path[1024], jar[1100], errors[1100];
    // Java writes its troubles to the console, which nobody sees on a phone
    snprintf(path, sizeof path, "%s/java.log", folder);
    freopen(path, "w", stdout);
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
    snprintf(jar, sizeof jar, "-Djava.class.path=%s/proba.jar", home);
    snprintf(errors, sizeof errors, "-XX:ErrorFile=%s/java-crash.log", folder);
    JavaVMOption options[] = {
        {jar}, {errors},
        {"-XX:+MirrorMappedCodeCache"}, // code is written in one place and run in another, see jit_run
        {"-XX:ReservedCodeCacheSize=128m"},
        {"-Xmx512m"},
        {"-XX:-UsePerfData"},
    };
    JavaVMInitArgs args = {JNI_VERSION_21, sizeof options / sizeof *options, options, JNI_FALSE};
    JavaVM *vm;
    JNIEnv *env;
    jint status = create(&vm, (void **)&env, &args);
    if (asks) jit_detach();
    if (status != JNI_OK) {
        snprintf(answer, size, "%d", status);
        return 2;
    }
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
