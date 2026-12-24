// Checks libslashgl.dylib without the game: makes a context, draws and reads the pixels back. The same as in the launcher for Android.
//   gltest [pictures]   (how many pictures the speed part draws, 20 when left out)
#import <QuartzCore/CAMetalLayer.h>
#define GL_GLEXT_PROTOTYPES
#include <GL/glcorearb.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include "slashgl.h"

#define LINE 0x1B01
static int bad;
#define CHECK(ok, ...) do { int fine = !!(ok); bad += !fine; printf("%s ", fine ? "ok  " : "FAIL"); printf(__VA_ARGS__); printf("\n"); fflush(stdout); } while (0)
#define SAME(p, r, g, b) (abs((p)[0] - (r)) < 3 && abs((p)[1] - (g)) < 3 && abs((p)[2] - (b)) < 3)

#define CALLS(X) X(GetString) X(GetStringi) X(GetIntegerv) X(GetError) X(CreateShader) X(ShaderSource) X(CompileShader) X(GetShaderiv) X(GetShaderInfoLog) \
  X(CreateProgram) X(AttachShader) X(LinkProgram) X(GetProgramiv) X(GetProgramInfoLog) X(UseProgram) X(BindAttribLocation) \
  X(GenVertexArrays) X(BindVertexArray) X(GenBuffers) X(BindBuffer) X(BufferData) X(BufferSubData) X(BindBufferBase) X(BindBufferRange) X(MapBufferRange) X(UnmapBuffer) \
  X(EnableVertexAttribArray) X(VertexAttribPointer) X(VertexAttribDivisor) X(GetUniformBlockIndex) X(UniformBlockBinding) X(GetUniformLocation) X(Uniform1i) X(Uniform4f) \
  X(GenTextures) X(ActiveTexture) X(BindTexture) X(TexImage2D) X(TexSubImage2D) X(TexParameteri) X(TexBuffer) X(GenFramebuffers) X(BindFramebuffer) X(FramebufferTexture2D) \
  X(CheckFramebufferStatus) X(Viewport) X(ClearColor) X(Clear) X(Enable) X(Disable) X(DepthFunc) X(BlendFuncSeparate) X(DrawArrays) X(DrawElementsBaseVertex) \
  X(DrawArraysInstanced) X(ReadPixels) X(BlitFramebuffer) X(FenceSync) X(ClientWaitSync) X(Finish) X(CopyBufferSubData) X(GenSamplers)
#define DECLARE(n) static __typeof__(&gl##n) n;
CALLS(DECLARE)
// desktop only, so the phone's own headers do not have them
static void (*ClearDepth)(double);
static void (*MultiDrawElementsBaseVertex)(GLenum, const GLsizei*, GLenum, const void* const*, GLsizei, const GLint*);
static void (*GetTexImage)(GLenum, GLint, GLenum, GLenum, void*);
static void (*PolygonMode)(GLenum, GLenum);
static void (*LogicOp)(GLenum);
static void* (*MapBuffer)(GLenum, GLenum);
static void (*BufferStorage)(GLenum, GLsizeiptr, const void*, GLbitfield);

static GLuint shader(GLenum type, const char* text) {
    GLuint s = CreateShader(type);
    GLint good;
    char log[1000] = "";
    ShaderSource(s, 1, &text, NULL);
    CompileShader(s);
    GetShaderiv(s, GL_COMPILE_STATUS, &good);
    if (!good) GetShaderInfoLog(s, sizeof log, NULL, log);
    CHECK(good, "shader %.12s %s", text, log);
    return s;
}
static GLuint program(const char* v, const char* f) {
    GLuint p = CreateProgram();
    GLint good;
    char log[1000] = "";
    AttachShader(p, shader(GL_VERTEX_SHADER, v));
    AttachShader(p, shader(GL_FRAGMENT_SHADER, f));
    BindAttribLocation(p, 0, "Position");
    BindAttribLocation(p, 1, "UV");
    LinkProgram(p);
    GetProgramiv(p, GL_LINK_STATUS, &good);
    if (!good) GetProgramInfoLog(p, sizeof log, NULL, log);
    CHECK(good, "program %s", log);
    return p;
}
static void pixel(int x, int y, unsigned char* p) { ReadPixels(x, y, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, p); }

#define LOAD(n) n = slashgl_proc("gl" #n); if (!n) CHECK(0, "gl" #n);

// ---- how the games from before 1.17 draw: no shaders of their own, squares given corner by corner or from the game's memory
static int only, timed;
static double now(void);
static int old(CAMetalLayer* window) {
    static void (*Begin)(GLenum), (*End)(void), (*Vertex3f)(float, float, float), (*TexCoord2f)(float, float), (*Color4f)(float, float, float, float);
    static void (*MatrixMode)(GLenum), (*LoadIdentity)(void), (*Ortho)(double, double, double, double, double, double), (*Translatef)(float, float, float);
    static void (*AlphaFunc)(GLenum, float), (*Fogf)(GLenum, float), (*Fogi)(GLenum, GLint), (*EnableClientState)(GLenum), (*DisableClientState)(GLenum);
    static void (*VertexPointer)(GLint, GLenum, GLsizei, const void*), (*TexCoordPointer)(GLint, GLenum, GLsizei, const void*), (*ColorPointer)(GLint, GLenum, GLsizei, const void*);
    static GLuint (*GenLists)(GLsizei);
    static void (*NewList)(GLuint, GLenum), (*EndList)(void), (*CallList)(GLuint), (*ShadeModel)(GLenum), (*TexEnvi)(GLenum, GLenum, GLint);
    void* c = slashgl_create(window, 2, 1, 0, NULL);
    CHECK(c && slashgl_make_current(c), "an old context %s", c ? "" : slashgl_error());
    if (!c) return 0;
    CALLS(LOAD)
    LOAD(Begin) LOAD(End) LOAD(Vertex3f) LOAD(TexCoord2f) LOAD(Color4f) LOAD(MatrixMode) LOAD(LoadIdentity) LOAD(Ortho) LOAD(Translatef) LOAD(AlphaFunc) LOAD(Fogf) LOAD(Fogi)
    LOAD(EnableClientState) LOAD(DisableClientState) LOAD(VertexPointer) LOAD(TexCoordPointer) LOAD(ColorPointer) LOAD(GenLists) LOAD(NewList) LOAD(EndList) LOAD(CallList) LOAD(ShadeModel) LOAD(TexEnvi) LOAD(ClearDepth)
    if (timed) {  // the window the way 1.12 fills it: 400 pieces of the world, each with its own place, and sheets of blended squares over them
        GLuint piece; float corners[6 * 5 * 60];
        for (int i = 0; i < 360; i++) { float* f = corners + i * 5; f[0] = i % 3 == 1 ? 640 : 0; f[1] = i % 3 == 2 ? 360 : 0; f[2] = -i / 6; f[3] = f[4] = .5f; }
        GenBuffers(1, &piece); BindBuffer(GL_ARRAY_BUFFER, piece); BufferData(GL_ARRAY_BUFFER, sizeof corners, corners, GL_STATIC_DRAW);
        Viewport(0, 0, 640, 360); MatrixMode(0x1701); LoadIdentity(); Ortho(0, 640, 360, 0, 1000, 3000); MatrixMode(0x1700);
        for (int heavy = 0; heavy < 2; heavy++) {
            double t = 0, own = 0;
            for (int f = -20; f < 200 * timed; f++) {
                if (!f) { t = now(); own = 0; }
                double from = now();
                Clear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT); Color4f(1, .5f, 0, .1f); Enable(GL_BLEND);
                for (int i = 0; i < 400; i++) {
                    LoadIdentity(); Translatef(i % 20 * 32, i / 20 * 18, -2000); BindBuffer(GL_ARRAY_BUFFER, piece);
                    VertexPointer(3, GL_FLOAT, 20, NULL); EnableClientState(0x8074); DrawArrays(GL_TRIANGLES, 0, heavy ? 360 : 6);
                }
                own += now() - from;
                slashgl_swap(c);
            }
            printf("speed: %.2f ms for a picture on the window, %.2f ms of it 400 pieces of a%s world, errors %x\n", (now() - t) * 5 / timed, own * 5 / timed, heavy ? " heavy" : "n easy", GetError());
        }
        fflush(stdout); _exit(0);
    }
    printf("GL_VERSION  %s\n", GetString(GL_VERSION));
    unsigned char a[4], b[4], picture[16 * 16 * 4];
    memset(picture, 255, sizeof picture);
    GLuint tex[2], fbo;
    GenTextures(2, tex); BindTexture(GL_TEXTURE_2D, tex[0]);
    TexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 16, 16, 0, GL_RGBA, GL_UNSIGNED_BYTE, picture);
    TexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST); TexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    if (only) {  // one small piece at a time, to see which one the graphics chip gives up on
        static const char* names[] = {"", "clear", "triangles", "triangles, color array", "triangles, one color", "squares, one color", "textured triangles", "textured squares", "textured squares, alpha test", "squares, color array",
            "textured triangles, color array", "textured with a shader", "textured with a shader, divided", "textured into a texture", "textured, the picture sent before", "textured, one pixel", "textured, color of the picture alone", "textured, no array, one place", "textured with a shader, gl_TexCoord",
            "a list", "a list with a color array", "fog", "depth", "textured list with a color array", "squares from the middle of the memory", "a list made of corners",
            "big numbers, written later", "one memory for both, written later", "one memory for both, written at once", "small numbers, written later", "one memory for both, with a wait"};
        float at[] = {0, 360, 320, 360, 320, 0, 0, 360, 320, 0, 0, 0}, four[] = {0, 360, 320, 360, 320, 0, 0, 0};
        float uv[] = {0, 1, 1, 1, 1, 0, 0, 1, 1, 0, 0, 0}, uv4[] = {0, 1, 1, 1, 1, 0, 0, 0};
        unsigned char color[24];
        for (int i = 0; i < 24; i++) color[i] = i % 4 == 1 ? 128 : i % 4 == 2 ? 0 : 255;
        int quads = only == 5 || only >= 7 && only <= 9 || only == 23, textured = only >= 6 && only != 9 && only < 19 || only == 23;
        if (only == 13) {
            BindTexture(GL_TEXTURE_2D, tex[1]); TexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 640, 360, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL); TexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
            GenFramebuffers(1, &fbo); BindFramebuffer(GL_FRAMEBUFFER, fbo); FramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex[1], 0); BindTexture(GL_TEXTURE_2D, tex[0]);
        }
        if (only == 15) TexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, picture);
        Viewport(0, 0, 640, 360); Disable(GL_DEPTH_TEST);
        ClearColor(0, 0, 1, 1); Clear(GL_COLOR_BUFFER_BIT);
        if (only == 14) { pixel(1, 1, a); Finish(); }
        if (only == 18) UseProgram(program("#version 120\nvoid main() { gl_Position = gl_ModelViewProjectionMatrix * gl_Vertex; gl_TexCoord[0] = gl_MultiTexCoord0; gl_FrontColor = gl_Color; }",
            "#version 120\nuniform sampler2D t; void main() { gl_FragColor = texture2D(t, gl_TexCoord[0].xy) * gl_Color; }"));
        if (only == 11 || only == 12) UseProgram(program("#version 120\nvarying vec4 uv; void main() { gl_Position = gl_ModelViewProjectionMatrix * gl_Vertex; uv = gl_MultiTexCoord0; }",
            only == 11 ? "#version 120\nuniform sampler2D t; varying vec4 uv; void main() { gl_FragColor = texture2D(t, uv.xy) * vec4(1.0, 0.5, 0.0, 1.0); }"
                       : "#version 120\nuniform sampler2D t; varying vec4 uv; void main() { gl_FragColor = texture2DProj(t, uv) * vec4(1.0, 0.5, 0.0, 1.0); }"));
        MatrixMode(0x1701); LoadIdentity(); Ortho(0, 640, 360, 0, -1, 1); MatrixMode(0x1700); LoadIdentity();
        if (only >= 4 && only != 9 && only != 10 && only != 20 && only != 23) Color4f(1, .5f, 0, 1);
        if (only == 16) TexEnvi(0x2300, 0x2200, 0x1E01 /* REPLACE */);
        if (textured) Enable(GL_TEXTURE_2D);
        if (textured && only != 17) { TexCoordPointer(2, GL_FLOAT, 0, quads ? uv4 : uv); EnableClientState(0x8078); }
        if (only == 8) { Enable(0x0BC0); AlphaFunc(GL_GREATER, .1f); }
        if (only == 3 || only == 9 || only == 10 || only == 20 || only == 23) { ColorPointer(4, GL_UNSIGNED_BYTE, 0, color); EnableClientState(0x8076); }
        VertexPointer(2, GL_FLOAT, 0, quads ? four : at); EnableClientState(0x8074);
        if (only == 21) { Enable(0x0B60); Fogi(0x0B65, 0x2601); Fogf(0x0B63, 5000); Fogf(0x0B64, 6000); }
        if (only == 22) { Enable(GL_DEPTH_TEST); DepthFunc(GL_LEQUAL); ClearDepth(1); Clear(GL_DEPTH_BUFFER_BIT); }
        float eight[] = {0, 0, 0, 0, 0, 0, 0, 0, 0, 360, 320, 360, 320, 0, 0, 0};
        if (only == 24) { VertexPointer(2, GL_FLOAT, 0, eight); DrawArrays(7, 4, 4); }
        else if (only == 19 || only == 20 || only == 23 || only == 25) {
            GLuint list = GenLists(1); NewList(list, 0x1300);
            if (only == 25) { Begin(7); for (int i = 0; i < 4; i++) Vertex3f(four[i * 2], four[i * 2 + 1], 0); End(); } else DrawArrays(quads ? 7 : GL_TRIANGLES, 0, quads ? 4 : 6);
            EndList();
            GLenum wrong = GetError(); if (wrong) printf("error %x\n", wrong);
            DisableClientState(0x8074); DisableClientState(0x8078); DisableClientState(0x8076); CallList(list);
            wrong = GetError(); if (wrong) printf("error %x\n", wrong);
        }
        else if (only >= 26) {  // how a list is kept: corners and their numbers in graphics memory
            GLuint made[2]; GenBuffers(2, made);
            int one = only == 27 || only == 28 || only == 30, small = only == 29; long numbers = one ? sizeof at : 0;
            unsigned int big[6] = {0, 1, 2, 3, 4, 5}; unsigned short little[6] = {0, 1, 2, 3, 4, 5};
            const void* from = small ? (void*)little : big; int size = small ? 12 : 24;
            char whole[sizeof at + sizeof big]; memcpy(whole, at, sizeof at); memcpy(whole + sizeof at, big, sizeof big);
            BindBuffer(GL_ARRAY_BUFFER, made[0]); BufferData(GL_ARRAY_BUFFER, 1 << 20, NULL, GL_STATIC_DRAW);
            if (only == 28) BufferData(GL_ARRAY_BUFFER, sizeof whole, whole, GL_STATIC_DRAW); else BufferSubData(GL_ARRAY_BUFFER, 0, sizeof at, at);
            BindBuffer(GL_ELEMENT_ARRAY_BUFFER, made[!one]);
            if (!one) BufferData(GL_ELEMENT_ARRAY_BUFFER, 1 << 20, NULL, GL_STATIC_DRAW);
            if (only != 28) BufferSubData(GL_ELEMENT_ARRAY_BUFFER, numbers, size, from);
            if (only == 30) Finish();
            VertexPointer(2, GL_FLOAT, 0, NULL);
            DrawElementsBaseVertex(GL_TRIANGLES, 6, small ? GL_UNSIGNED_SHORT : GL_UNSIGNED_INT, (void*)numbers, 0);
            Finish();
            float* f = MapBufferRange(GL_ARRAY_BUFFER, 0, sizeof at, GL_MAP_READ_BIT); if (f) printf("corners %g %g %g %g %g %g\n", f[0], f[1], f[2], f[3], f[4], f[5]); UnmapBuffer(GL_ARRAY_BUFFER);
            unsigned int* n = MapBufferRange(GL_ELEMENT_ARRAY_BUFFER, numbers, size, GL_MAP_READ_BIT); if (n) printf("numbers %x %x %x\n", n[0], n[1], n[2]); UnmapBuffer(GL_ELEMENT_ARRAY_BUFFER);
        }
        else if (only > 1) DrawArrays(quads ? 7 : GL_TRIANGLES, 0, quads ? 4 : 6);
        pixel(100, 100, a); pixel(500, 100, b);
        CHECK(SAME(b, 0, 0, 255) && (only == 1 ? SAME(a, 0, 0, 255) : only == 2 || only == 16 ? SAME(a, 255, 255, 255) : SAME(a, 255, 128, 0)), "only %s: %d %d %d, %d %d %d", names[only], a[0], a[1], a[2], b[0], b[1], b[2]);
        fflush(stdout); _exit(bad);
    }
    // 0: to the window, as before 1.3; 1: to a picture of the game's own
    for (int way = 0; way < 2; way++) {
        if (way) {
            BindTexture(GL_TEXTURE_2D, tex[1]); TexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 640, 360, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
            TexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
            GenFramebuffers(1, &fbo); BindFramebuffer(GL_FRAMEBUFFER, fbo);
            FramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex[1], 0);
            BindTexture(GL_TEXTURE_2D, tex[0]);
        }
        const char* to = way ? "texture" : "window";
        Viewport(0, 0, 640, 360);
        ClearColor(0, 0, 1, 1); ClearDepth(1); Clear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
        MatrixMode(0x1701); LoadIdentity(); Ortho(0, 640, 360, 0, 1000, 3000); MatrixMode(0x1700); LoadIdentity(); Translatef(0, 0, -2000);
        ShadeModel(0x1D01); Enable(GL_TEXTURE_2D); Enable(0x0BC0 /* ALPHA_TEST */); AlphaFunc(GL_GREATER, .1f); Disable(GL_DEPTH_TEST);
        Color4f(1, .5f, 0, 1);
        Begin(7 /* QUADS */); TexCoord2f(0, 1); Vertex3f(0, 360, 0); TexCoord2f(1, 1); Vertex3f(320, 360, 0); TexCoord2f(1, 0); Vertex3f(320, 0, 0); TexCoord2f(0, 0); Vertex3f(0, 0, 0); End();
        pixel(100, 100, a); pixel(500, 100, b);
        CHECK(SAME(a, 255, 128, 0) && SAME(b, 0, 0, 255), "%s: a square corner by corner %d %d %d, %d %d %d", to, a[0], a[1], a[2], b[0], b[1], b[2]);
        // the game's Tessellator: 32 bytes for a corner, squares, straight from its memory
        struct { float at[3], uv[2]; unsigned char color[4]; int rest[2]; } v[8] = {
            {{320, 360, 0}, {0, 1}, {0, 255, 0, 255}}, {{640, 360, 0}, {1, 1}, {0, 255, 0, 255}}, {{640, 180, 0}, {1, 0}, {0, 255, 0, 255}}, {{320, 180, 0}, {0, 0}, {0, 255, 0, 255}},
            {{320, 180, 0}, {0, 1}, {255, 0, 0, 255}}, {{640, 180, 0}, {1, 1}, {255, 0, 0, 255}}, {{640, 0, 0}, {1, 0}, {255, 0, 0, 255}}, {{320, 0, 0}, {0, 0}, {255, 0, 0, 255}}};
        VertexPointer(3, GL_FLOAT, 32, v[0].at); TexCoordPointer(2, GL_FLOAT, 32, v[0].uv); ColorPointer(4, GL_UNSIGNED_BYTE, 32, v[0].color);
        EnableClientState(0x8074); EnableClientState(0x8078); EnableClientState(0x8076);
        DrawArrays(7, 0, 8);
        pixel(500, 100, a); pixel(500, 300, b);
        CHECK(SAME(a, 0, 255, 0) && SAME(b, 255, 0, 0), "%s: squares from memory %d %d %d, %d %d %d", to, a[0], a[1], a[2], b[0], b[1], b[2]);
        // blocks were kept in lists, with fog and depth
        GLuint list = GenLists(1);
        NewList(list, 0x1300 /* COMPILE */); DrawArrays(7, 4, 4); EndList();
        DisableClientState(0x8074); DisableClientState(0x8078); DisableClientState(0x8076);
        Enable(0x0B60 /* FOG */); Fogi(0x0B65, 0x2601); Fogf(0x0B63, 5000); Fogf(0x0B64, 6000);
        Enable(GL_DEPTH_TEST); DepthFunc(GL_LEQUAL); Clear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT); CallList(list);
        pixel(500, 300, a); pixel(500, 100, b);
        CHECK(SAME(a, 255, 0, 0) && SAME(b, 0, 0, 255), "%s: a list with fog and depth %d %d %d, %d %d %d", to, a[0], a[1], a[2], b[0], b[1], b[2]);
        Disable(0x0B60); Disable(GL_DEPTH_TEST);
        CHECK(GetError() == 0, "%s: no OpenGL errors", to);
        // and the finished picture is one more square, over the window
        if (way) { BindFramebuffer(GL_FRAMEBUFFER, 0); BindTexture(GL_TEXTURE_2D, tex[1]); Color4f(1, 1, 1, 1); }
        for (int i = 0; i < 4; i++) {
            if (way) { Begin(7); TexCoord2f(0, 0); Vertex3f(0, 360, 0); TexCoord2f(1, 0); Vertex3f(640, 360, 0); TexCoord2f(1, 1); Vertex3f(640, 0, 0); TexCoord2f(0, 1); Vertex3f(0, 0, 0); End(); }
            if (way && i == 3) { pixel(500, 300, a); CHECK(SAME(a, 255, 0, 0), "the game's picture on the window %d %d %d", a[0], a[1], a[2]); }
            slashgl_swap(c);
        }
        Finish();
    }
    CHECK(GetError() == 0, "no OpenGL errors in the old context");
    slashgl_destroy(c);
    return 0;
}
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }

int main(int argc, char** argv) {
    int pictures = argc > 1 ? atoi(argv[1]) : 20;
    CAMetalLayer *window = [CAMetalLayer new], *other = [CAMetalLayer new];
    window.bounds = CGRectMake(0, 0, 640, 360);
    other.bounds = CGRectMake(0, 0, 320, 200);

    only = argc > 2 ? atoi(argv[2]) : 0;
    if (pictures < 0) timed = -pictures, old(window);
    if (pictures == 0) { old(window); printf(bad ? "%d FAILED\n" : "ALL GOOD\n", bad); return bad != 0; }
    CHECK(!slashgl_create(window, 9, 9, 1, NULL), "OpenGL 9.9 is refused: %s", slashgl_error());
    void* c = slashgl_create(window, 3, 2, 1, NULL);
    if (!c) return printf("FAIL no context: %s\n", slashgl_error()), 1;
    CHECK(slashgl_make_current(c), "current");
    CALLS(LOAD)
    LOAD(ClearDepth) LOAD(MultiDrawElementsBaseVertex) LOAD(GetTexImage) LOAD(PolygonMode) LOAD(LogicOp) LOAD(MapBuffer) LOAD(BufferStorage)
    printf("GL_VERSION  %s\nGL_RENDERER %s\nGLSL        %s\n", GetString(GL_VERSION), GetString(GL_RENDERER), GetString(GL_SHADING_LANGUAGE_VERSION));
    GLint n = 0, size = 0;
    GetIntegerv(GL_NUM_EXTENSIONS, &n);
    GetIntegerv(GL_MAX_TEXTURE_SIZE, &size);
    printf("%d extensions, textures up to %d:", n, size);
    for (int i = 0; i < n; i++) {
        const char* e = (const char*)GetStringi(GL_EXTENSIONS, i);
        if (strstr("GL_ARB_buffer_storage GL_ARB_multi_draw_indirect GL_ARB_direct_state_access GL_ARB_shader_storage_buffer_object GL_ARB_compute_shader GL_KHR_debug GL_ARB_clip_control GL_ARB_texture_storage GL_ARB_vertex_attrib_binding", e)) printf(" %s", e + 3);
    }
    printf("\n");

    // the game's own way of drawing: 150 shaders, a uniform block, a texture, triangles with a base vertex, depth
    GLuint p = program(
        "#version 150\nin vec3 Position; in vec2 UV; layout(std140) uniform Block { mat4 ModelViewMat; vec4 ColorModulator; }; out vec2 uv;\n"
        "void main() { gl_Position = ModelViewMat * vec4(Position, 1.0); uv = UV; }",
        "#version 150\nuniform sampler2D Sampler0; layout(std140) uniform Block { mat4 ModelViewMat; vec4 ColorModulator; }; in vec2 uv; out vec4 fragColor;\n"
        "void main() { vec4 c = texture(Sampler0, uv); if (c.a < 0.1) discard; fragColor = c * ColorModulator; }");
    GLuint vao, vbo, ibo, ubo, tex[4], fbo[2];
    GenVertexArrays(1, &vao); BindVertexArray(vao);
    GenBuffers(1, &vbo); BindBuffer(GL_ARRAY_BUFFER, vbo);
    // four corners that must never be drawn, then a near and a far square
    float corners[12][5] = {[4] = {-1, -1, 0, 0, 0}, {0, -1, 0, 1, 0}, {0, 1, 0, 1, 1}, {-1, 1, 0, 0, 1}, {-1, -1, .5f, 0, 0}, {1, -1, .5f, 1, 0}, {1, 1, .5f, 1, 1}, {-1, 1, .5f, 0, 1}};
    BufferData(GL_ARRAY_BUFFER, sizeof corners, NULL, GL_STATIC_DRAW);
    void* m = MapBufferRange(GL_ARRAY_BUFFER, 0, sizeof corners, GL_MAP_WRITE_BIT | GL_MAP_INVALIDATE_BUFFER_BIT);
    CHECK(m, "glMapBufferRange");
    if (m) memcpy(m, corners, sizeof corners);
    CHECK(UnmapBuffer(GL_ARRAY_BUFFER), "glUnmapBuffer");
    EnableVertexAttribArray(0); VertexAttribPointer(0, 3, GL_FLOAT, 0, 20, 0);
    EnableVertexAttribArray(1); VertexAttribPointer(1, 2, GL_FLOAT, 0, 20, (void*)12);
    unsigned short index[] = {0, 1, 2, 2, 3, 0};
    GenBuffers(1, &ibo); BindBuffer(GL_ELEMENT_ARRAY_BUFFER, ibo); BufferData(GL_ELEMENT_ARRAY_BUFFER, sizeof index, index, GL_STATIC_DRAW);
    float block[20] = {1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 1, .5f, 1, 1};
    GenBuffers(1, &ubo); BindBuffer(GL_UNIFORM_BUFFER, ubo); BufferData(GL_UNIFORM_BUFFER, sizeof block, block, GL_DYNAMIC_DRAW);
    UseProgram(p);
    UniformBlockBinding(p, GetUniformBlockIndex(p, "Block"), 3); BindBufferBase(GL_UNIFORM_BUFFER, 3, ubo);
    Uniform1i(GetUniformLocation(p, "Sampler0"), 2);
    GenTextures(4, tex);
    ActiveTexture(GL_TEXTURE2);
    unsigned char red[] = {255, 200, 0, 255};
    BindTexture(GL_TEXTURE_2D, tex[0]);
    TexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 1, 1, 0, 0x80E1 /* BGRA */, 0x8367 /* 8_8_8_8_REV, how the game sends pictures */, NULL);
    TexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, red);
    TexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST); TexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    ActiveTexture(GL_TEXTURE0);
    BindTexture(GL_TEXTURE_2D, tex[1]); TexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 256, 256, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
    TexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    BindTexture(GL_TEXTURE_2D, tex[2]); TexImage2D(GL_TEXTURE_2D, 0, GL_DEPTH_COMPONENT, 256, 256, 0, GL_DEPTH_COMPONENT, GL_FLOAT, NULL);
    TexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    GenFramebuffers(2, fbo); BindFramebuffer(GL_FRAMEBUFFER, fbo[0]);
    FramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex[1], 0);
    FramebufferTexture2D(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D, tex[2], 0);
    CHECK(CheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE, "framebuffer with depth");
    Viewport(0, 0, 256, 256);
    ClearColor(0, 0, 1, 1); ClearDepth(1);
    Clear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
    Enable(GL_DEPTH_TEST); DepthFunc(GL_LEQUAL);
    DrawElementsBaseVertex(GL_TRIANGLES, 6, GL_UNSIGNED_SHORT, 0, 4);
    unsigned char a[4], b[4];
    pixel(64, 128, a); pixel(192, 128, b);
    CHECK(SAME(a, 255, 100, 0), "textured square %d %d %d", a[0], a[1], a[2]);
    CHECK(SAME(b, 0, 0, 255), "nothing drawn beside it %d %d %d", b[0], b[1], b[2]);
    // the far square, in another colour: hidden where the near one is
    block[16] = 0; BufferData(GL_UNIFORM_BUFFER, sizeof block, block, GL_DYNAMIC_DRAW);
    const GLsizei counts[] = {6}; const void* starts[] = {0}; const GLint bases[] = {8};
    MultiDrawElementsBaseVertex(GL_TRIANGLES, counts, GL_UNSIGNED_SHORT, starts, 1, bases);
    pixel(64, 128, a); pixel(192, 128, b);
    CHECK(SAME(a, 255, 100, 0), "depth keeps the near square %d %d %d", a[0], a[1], a[2]);
    CHECK(SAME(b, 0, 100, 0), "far square beside it, second uniform block %d %d %d", b[0], b[1], b[2]);
    unsigned char* all = malloc(256 * 256 * 4);
    BindTexture(GL_TEXTURE_2D, tex[1]); GetTexImage(GL_TEXTURE_2D, 0, GL_RGBA, GL_UNSIGNED_BYTE, all);
    CHECK(SAME(all + 4 * (128 * 256 + 192), 0, 100, 0), "glGetTexImage");

    // 330 shaders, instances (clouds and Sodium), a texture buffer, a sampler left without a texture
    GLuint q = program(
        "#version 330 core\nlayout(location = 2) in vec4 shift; const vec2 at[3] = vec2[](vec2(-1,-1), vec2(0,-1), vec2(-1,1));\n"
        "void main() { gl_Position = vec4(at[gl_VertexID] + shift.xy, 0.0, 1.0); }",
        "#version 330 core\nuniform samplerBuffer data; uniform sampler2D empty; layout(location = 0) out vec4 color;\n"
        "void main() { color = texelFetch(data, 1) + vec4(texture(empty, vec2(0.5)).rgb, 0.0); }");
    UseProgram(q);
    GLuint extra[2]; GenBuffers(2, extra);
    float data[] = {1, 1, 1, 1, 0, 1, 1, 1}, shift[] = {0, 0, 0, 0, 1, 0, 0, 0};
    BindBuffer(GL_TEXTURE_BUFFER, extra[0]); BufferData(GL_TEXTURE_BUFFER, sizeof data, data, GL_STATIC_DRAW);
    ActiveTexture(GL_TEXTURE5); BindTexture(GL_TEXTURE_BUFFER, tex[3]); TexBuffer(GL_TEXTURE_BUFFER, GL_RGBA32F, extra[0]);
    Uniform1i(GetUniformLocation(q, "data"), 5); Uniform1i(GetUniformLocation(q, "empty"), 7);
    BindBuffer(GL_ARRAY_BUFFER, extra[1]); BufferData(GL_ARRAY_BUFFER, sizeof shift, shift, GL_STATIC_DRAW);
    GLuint vao2; GenVertexArrays(1, &vao2); BindVertexArray(vao2);
    EnableVertexAttribArray(2); VertexAttribPointer(2, 4, GL_FLOAT, 0, 16, 0); VertexAttribDivisor(2, 1);
    Clear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
    DrawArraysInstanced(GL_TRIANGLES, 0, 3, 2);
    pixel(20, 60, a); pixel(148, 60, b);
    CHECK(SAME(a, 0, 255, 255), "first instance %d %d %d", a[0], a[1], a[2]);
    CHECK(SAME(b, 0, 255, 255), "second instance %d %d %d", b[0], b[1], b[2]);
    GLuint kept = 0; char* ring = NULL;
    if (BufferStorage) {
        GenBuffers(1, &kept); BindBuffer(GL_COPY_READ_BUFFER, kept);
        BufferStorage(GL_COPY_READ_BUFFER, 1 << 20, NULL, 0x40 | 0x80 | GL_MAP_WRITE_BIT);
        ring = MapBufferRange(GL_COPY_READ_BUFFER, 0, 1 << 20, 0x40 | 0x80 | GL_MAP_WRITE_BIT);
        CHECK(ring, "buffer that stays mapped");
    }
    // Mali drew nothing with the depth test off, neither here nor when copying to the window
    Disable(GL_DEPTH_TEST);
    for (int i = 0; i < 2; i++) {
        unsigned char off[4];
        BindFramebuffer(GL_FRAMEBUFFER, i ? 0 : fbo[0]); Clear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
        DrawArraysInstanced(GL_TRIANGLES, 0, 3, 2); pixel(20, 60, off);
        CHECK(SAME(off, 0, 255, 255), "no depth test, %s %d %d %d", i ? "window" : "texture", off[0], off[1], off[2]);
    }
    BindFramebuffer(GL_FRAMEBUFFER, fbo[0]); Enable(GL_DEPTH_TEST);
    // 1.20 maps buffers for writing only; on a graphics card with its own memory that gave nothing and ended the game
    static unsigned char bytes7[65536];
    memset(bytes7, 7, sizeof bytes7);
    GLuint plain; GenBuffers(1, &plain); BindBuffer(GL_ARRAY_BUFFER, plain); BufferData(GL_ARRAY_BUFFER, sizeof bytes7, bytes7, GL_STATIC_DRAW); Finish();
    unsigned char* w = MapBuffer(GL_ARRAY_BUFFER, 0x88B9 /* WRITE_ONLY */);
    CHECK(w, "glMapBuffer for writing");
    if (w) { w[100] = 9; UnmapBuffer(GL_ARRAY_BUFFER); }
    unsigned char* back = MapBufferRange(GL_ARRAY_BUFFER, 99, 3, GL_MAP_READ_BIT);
    CHECK(back && back[0] == 7 && back[1] == 9 && back[2] == 7, "only the written byte changed %d %d %d", back ? back[0] : -1, back ? back[1] : -1, back ? back[2] : -1);
    if (back) UnmapBuffer(GL_ARRAY_BUFFER);
    BindBuffer(GL_ARRAY_BUFFER, vbo);
    // both are missing on Mali: they may do nothing, but must not end the game
    PolygonMode(GL_FRONT_AND_BACK, LINE); Enable(0x0BF2 /* COLOR_LOGIC_OP */); LogicOp(0x150B /* OR_REVERSE */);
    DrawArraysInstanced(GL_TRIANGLES, 0, 3, 2); Finish();
    Disable(0x0BF2); PolygonMode(GL_FRONT_AND_BACK, 0x1B02);
    CHECK(GetError() == 0, "no OpenGL errors");

    // the window: what the screen would get. The game draws into its own framebuffer and copies it over.
    BindFramebuffer(GL_READ_FRAMEBUFFER, fbo[0]); BindFramebuffer(GL_DRAW_FRAMEBUFFER, 0);
    CHECK(CheckFramebufferStatus(GL_DRAW_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE, "window framebuffer");
    ClearColor(1, 0, 1, 1);
    for (int i = 0; i < 3; i++) { BindFramebuffer(GL_DRAW_FRAMEBUFFER, 0); Clear(GL_COLOR_BUFFER_BIT); BlitFramebuffer(0, 0, 256, 256, 0, 0, 256, 256, GL_COLOR_BUFFER_BIT, GL_NEAREST); slashgl_swap(c); }
    Finish(); usleep(200000);
    CHECK(GetError() == 0, "pictures went to the window");
    // the player leaves the game and comes back to a new window
    slashgl_window(c, NULL);
    BindFramebuffer(GL_FRAMEBUFFER, 0); Clear(GL_COLOR_BUFFER_BIT); slashgl_swap(c);
    slashgl_window(c, other);
    ClearColor(1, 1, 0, 1);
    for (int i = 0; i < 2; i++) { BindFramebuffer(GL_FRAMEBUFFER, 0); Viewport(0, 0, 320, 200); Clear(GL_COLOR_BUFFER_BIT); slashgl_swap(c); }
    Finish(); usleep(200000);
    CHECK(GetError() == 0, "pictures went to another window");
    // speed: many small draws with new values each, the way the game draws entities and the interface
    GLuint u = program("#version 150\nin vec3 Position; void main() { gl_Position = vec4(Position, 1.0); }", "#version 150\nuniform vec4 color; out vec4 o; void main() { o = color; }");
    slashgl_window(c, NULL);
    BindFramebuffer(GL_FRAMEBUFFER, fbo[0]); Viewport(0, 0, 256, 256);
    BindVertexArray(vao); UseProgram(p); BindBuffer(GL_UNIFORM_BUFFER, ubo);
    Finish();
    GLint color = GetUniformLocation(u, "color");
    for (int way = 0; way < 4; way++) {  // 1.20 sets plain uniforms, newer versions fill uniform blocks
        UseProgram(way == 0 ? u : p);
        double t = now();
        for (int f = 0; f < pictures; f++) {
            Clear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
            for (int i = 0; i < 1000; i++) {
                block[17] = i / 1000.f;
                if (way == 0) Uniform4f(color, 1, i / 1000.f, 0, 1);
                if (way == 1) BufferSubData(GL_UNIFORM_BUFFER, 64, 16, block + 16);
                if (way == 2) BufferData(GL_UNIFORM_BUFFER, sizeof block, block, GL_DYNAMIC_DRAW);
                if (way == 3) { memcpy(ring + i * 256, block, sizeof block); BindBufferRange(GL_UNIFORM_BUFFER, 3, kept, i * 256, sizeof block); }
                DrawElementsBaseVertex(GL_TRIANGLES, 6, GL_UNSIGNED_SHORT, 0, 4);
            }
            slashgl_swap(c);
        }
        Finish();
        printf("speed: %.2f ms for a picture of 1000 draws, %s\n", (now() - t) * 1000 / pictures, way == 0 ? "glUniform" : way == 1 ? "glBufferSubData" : way == 2 ? "glBufferData" : "glBindBufferRange on a mapped buffer");
    }
    CHECK(GetError() == 0, "no OpenGL errors at the end");

    void* d = slashgl_create(NULL, 3, 2, 1, c);
    CHECK(d && slashgl_make_current(d) && slashgl_make_current(NULL), "second context that shares, without a window");
    slashgl_destroy(d);
    slashgl_destroy(c);
    void* e = slashgl_create(window, 3, 3, 1, NULL);
    CHECK(e && slashgl_make_current(e), "a context again, on the first window, 3.3");
    slashgl_destroy(e);
    old(window);
    printf(bad ? "%d FAILED\n" : "ALL GOOD\n", bad);
    return bad != 0;
}
