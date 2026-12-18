// Qt Wayland client buffer integration "hybris-shm": OpenGL windows draw with
// the phone's GPU (libhybris EGL, off screen, in a pbuffer) and each finished
// picture is read back into a wl_shm buffer. For compositors that take only
// shared-memory buffers, such as linauto-compositor (pixman).
//   QT_WAYLAND_CLIENT_BUFFER_INTEGRATION=hybris-shm
// The system's libEGL/libGLESv2 (libhybris) must be the ones loaded, not Mesa.
#include <QtWaylandClient/private/qwaylandclientbufferintegrationplugin_p.h>
#include <QtWaylandClient/private/qwaylandclientbufferintegration_p.h>
#include <QtWaylandClient/private/qwaylandwindow_p.h>
#include <QtWaylandClient/private/qwaylandshmbackingstore_p.h>
#include <qpa/qplatformopenglcontext.h>
#include <QtGui/QOpenGLContext>
#include <QtCore/QElapsedTimer>
#include <EGL/egl.h>
#include <dlfcn.h>
#include <string.h>
#include <vector>

using namespace QtWaylandClient;

namespace {
#define GL_BGRA_EXT 0x80E1
#define GL_RGBA 0x1908
#define GL_UNSIGNED_BYTE 0x1401
#define GL_PACK_ALIGNMENT 0x0D05
#define GL_EXTENSIONS 0x1F03
#define GL_RENDERER 0x1F01

struct Egl {
    void *egl = nullptr, *gles = nullptr;
    EGLDisplay dpy = EGL_NO_DISPLAY;
    bool ok = false, bgra = false;
    EGLDisplay (*GetDisplay)(EGLNativeDisplayType);
    EGLBoolean (*Initialize)(EGLDisplay, EGLint *, EGLint *);
    EGLBoolean (*ChooseConfig)(EGLDisplay, const EGLint *, EGLConfig *, EGLint, EGLint *);
    EGLSurface (*CreatePbufferSurface)(EGLDisplay, EGLConfig, const EGLint *);
    EGLBoolean (*DestroySurface)(EGLDisplay, EGLSurface);
    EGLContext (*CreateContext)(EGLDisplay, EGLConfig, EGLContext, const EGLint *);
    EGLBoolean (*DestroyContext)(EGLDisplay, EGLContext);
    EGLBoolean (*MakeCurrent)(EGLDisplay, EGLSurface, EGLSurface, EGLContext);
    EGLBoolean (*BindAPI)(EGLenum);
    EGLint (*GetError)();
    void *(*GetProcAddress)(const char *);
    void (*ReadPixels)(int, int, int, int, unsigned, unsigned, void *);
    void (*PixelStorei)(unsigned, int);
    void (*Finish)();
    const unsigned char *(*GetString)(unsigned);
    template <class T> void get(T &f, void *lib, const char *n) { f = reinterpret_cast<T>(dlsym(lib, n)); }
    bool init() {
        egl = dlopen("libEGL.so.1", RTLD_NOW | RTLD_GLOBAL);
        gles = dlopen("libGLESv2.so.2", RTLD_NOW | RTLD_GLOBAL);
        if (!egl || !gles) { qWarning("hybris-shm: %s", dlerror()); return false; }
        get(GetDisplay, egl, "eglGetDisplay"); get(Initialize, egl, "eglInitialize"); get(ChooseConfig, egl, "eglChooseConfig");
        get(CreatePbufferSurface, egl, "eglCreatePbufferSurface"); get(DestroySurface, egl, "eglDestroySurface");
        get(CreateContext, egl, "eglCreateContext"); get(DestroyContext, egl, "eglDestroyContext");
        get(MakeCurrent, egl, "eglMakeCurrent"); get(BindAPI, egl, "eglBindAPI"); get(GetError, egl, "eglGetError");
        get(GetProcAddress, egl, "eglGetProcAddress");
        get(ReadPixels, gles, "glReadPixels"); get(PixelStorei, gles, "glPixelStorei"); get(Finish, gles, "glFinish"); get(GetString, gles, "glGetString");
        dpy = GetDisplay(EGL_DEFAULT_DISPLAY);
        EGLint ma, mi;
        if (dpy == EGL_NO_DISPLAY || !Initialize(dpy, &ma, &mi)) { qWarning("hybris-shm: eglInitialize failed 0x%x", GetError()); return false; }
        BindAPI(EGL_OPENGL_ES_API);
        ok = true;
        return true;
    }
};
Egl E;

class Context;

class Window : public QWaylandWindow
{
public:
    Window(QWindow *w, QWaylandDisplay *d) : QWaylandWindow(w, d) {}
    ~Window() override { drop(); for (auto b : pool) delete b; }
    WindowType windowType() const override { return Egl; }
    QSurfaceFormat format() const override { return fmt; }
    void drop() { if (pb != EGL_NO_SURFACE) { E.DestroySurface(E.dpy, pb); pb = EGL_NO_SURFACE; } }

    QSurfaceFormat fmt;
    EGLSurface pb = EGL_NO_SURFACE;
    QSize pbSize;
    std::vector<QWaylandShmBuffer *> pool;
    std::vector<unsigned char> tmp;
    int frames = 0; qint64 readNs = 0, finishNs = 0, copyNs = 0; QElapsedTimer since;

    QWaylandShmBuffer *freeBuffer(QSize s) {
        for (auto it = pool.begin(); it != pool.end();) {           // old size, not with the compositor: away
            if ((*it)->size() != s && !(*it)->busy()) { delete *it; it = pool.erase(it); } else ++it;
        }
        for (auto b : pool) if (!b->busy() && b->size() == s) return b;
        if (pool.size() >= 4) return nullptr;
        auto b = new QWaylandShmBuffer(display(), s, QImage::Format_ARGB32_Premultiplied);
        pool.push_back(b);
        return b;
    }
};

class Context : public QPlatformOpenGLContext
{
public:
    Context(const QSurfaceFormat &want, QPlatformOpenGLContext *share)
    {
        const EGLint ca[] = { EGL_SURFACE_TYPE, EGL_PBUFFER_BIT, EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT,
                              EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8,
                              EGL_DEPTH_SIZE, 24, EGL_STENCIL_SIZE, 8, EGL_NONE };
        EGLint n = 0;
        if (!E.ChooseConfig(E.dpy, ca, &cfg, 1, &n) || !n) { qWarning("hybris-shm: no pbuffer config"); return; }
        int major = want.majorVersion() >= 3 ? 3 : 2;
        const EGLint xa[] = { EGL_CONTEXT_CLIENT_VERSION, major, EGL_NONE };
        EGLContext sh = share ? static_cast<Context *>(share)->ctx : EGL_NO_CONTEXT;
        ctx = E.CreateContext(E.dpy, cfg, sh, xa);
        if (ctx == EGL_NO_CONTEXT && major == 3) {
            const EGLint x2[] = { EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE };
            ctx = E.CreateContext(E.dpy, cfg, sh, x2);
            major = 2;
        }
        fmt.setRenderableType(QSurfaceFormat::OpenGLES);
        fmt.setMajorVersion(major); fmt.setMinorVersion(0);
        fmt.setRedBufferSize(8); fmt.setGreenBufferSize(8); fmt.setBlueBufferSize(8); fmt.setAlphaBufferSize(8);
        fmt.setDepthBufferSize(24); fmt.setStencilBufferSize(8);
        fmt.setSwapBehavior(QSurfaceFormat::DoubleBuffer);
    }
    ~Context() override { if (ctx != EGL_NO_CONTEXT) E.DestroyContext(E.dpy, ctx); }
    QSurfaceFormat format() const override { return fmt; }
    bool isValid() const override { return ctx != EGL_NO_CONTEXT; }
    bool isSharing() const override { return false; }

    bool makeCurrent(QPlatformSurface *surface) override
    {
        auto w = static_cast<Window *>(surface);
        w->fmt = fmt;
        QSize s = w->surfaceSize() * w->scale();
        if (s.isEmpty()) s = QSize(1, 1);
        if (w->pb == EGL_NO_SURFACE || w->pbSize != s) {
            if (w->pb != EGL_NO_SURFACE) { E.MakeCurrent(E.dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT); w->drop(); }
            const EGLint sa[] = { EGL_WIDTH, s.width(), EGL_HEIGHT, s.height(), EGL_NONE };
            w->pb = E.CreatePbufferSurface(E.dpy, cfg, sa);
            w->pbSize = s;
            if (w->pb == EGL_NO_SURFACE) { qWarning("hybris-shm: pbuffer %dx%d failed 0x%x", s.width(), s.height(), E.GetError()); return false; }
        }
        bool ok = E.MakeCurrent(E.dpy, w->pb, w->pb, ctx);
        if (ok && !checked) {
            checked = true;
            const char *x = reinterpret_cast<const char *>(E.GetString(GL_EXTENSIONS));
            E.bgra = x && strstr(x, "GL_EXT_read_format_bgra") && qgetenv("HYBRIS_SHM_READ") != "rgba";
            qInfo("hybris-shm: GPU %s, ES %d, read back as %s", E.GetString(GL_RENDERER), fmt.majorVersion(), E.bgra ? "BGRA" : "RGBA");
        }
        return ok;
    }
    void doneCurrent() override { E.MakeCurrent(E.dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT); }

    void swapBuffers(QPlatformSurface *surface) override
    {
        auto w = static_cast<Window *>(surface);
        QSize s = w->pbSize;
        QWaylandShmBuffer *b = w->freeBuffer(s);
        if (!b) return;                         // the compositor still has every buffer: skip this picture
        QElapsedTimer t; t.start();
        E.Finish();                             // drawing done: measured apart from the read back
        w->finishNs += t.nsecsElapsed(); t.restart();
        QImage *img = b->image();
        const int W = s.width(), H = s.height(), row = W * 4;
        w->tmp.resize(size_t(row) * H);
        E.PixelStorei(GL_PACK_ALIGNMENT, 4);
        E.ReadPixels(0, 0, W, H, E.bgra ? GL_BGRA_EXT : GL_RGBA, GL_UNSIGNED_BYTE, w->tmp.data());
        w->readNs += t.nsecsElapsed(); t.restart();
        for (int y = 0; y < H; y++) {           // GL rows go upwards
            const unsigned char *src = w->tmp.data() + size_t(H - 1 - y) * row;
            unsigned char *dst = img->scanLine(y);
            if (E.bgra) { memcpy(dst, src, row); continue; }
            for (int x = 0; x < W; x++) { dst[4 * x] = src[4 * x + 2]; dst[4 * x + 1] = src[4 * x + 1]; dst[4 * x + 2] = src[4 * x]; dst[4 * x + 3] = src[4 * x + 3]; }
        }
        w->copyNs += t.nsecsElapsed();
        w->handleUpdate();                      // asks for the next frame callback
        w->commit(b, QRegion(0, 0, W / w->scale(), H / w->scale()));
        if (!w->since.isValid()) w->since.start();
        if (++w->frames % 300 == 0) {
            qInfo("hybris-shm: %d pictures %dx%d, per picture: drawing %.2f ms, read back %.2f ms (%s), copy %.2f ms; %.1f/s", w->frames, W, H,
                  w->finishNs / 300 / 1e6, w->readNs / 300 / 1e6, E.bgra ? "BGRA" : "RGBA", w->copyNs / 300 / 1e6, 300e3 / w->since.restart());
            w->readNs = w->finishNs = w->copyNs = 0;
        }
    }
    GLuint defaultFramebufferObject(QPlatformSurface *) const override { return 0; }
    QFunctionPointer getProcAddress(const char *name) override
    {
        void *p = dlsym(E.gles, name);
        if (!p) p = E.GetProcAddress(name);
        return reinterpret_cast<QFunctionPointer>(p);
    }

    EGLConfig cfg = nullptr;
    EGLContext ctx = EGL_NO_CONTEXT;
    QSurfaceFormat fmt;
    bool checked = false;
};

class Integration : public QWaylandClientBufferIntegration
{
public:
    void initialize(QWaylandDisplay *d) override { display = d; if (!E.ok) E.init(); }
    bool isValid() const override { return E.ok; }
    QWaylandWindow *createEglWindow(QWindow *w) override { return new Window(w, display); }
    QPlatformOpenGLContext *createPlatformOpenGLContext(const QSurfaceFormat &f, QPlatformOpenGLContext *share) const override
    {
        return new Context(f, share);
    }
    QWaylandDisplay *display = nullptr;
};
} // namespace

class HybrisShmPlugin : public QWaylandClientBufferIntegrationPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QWaylandClientBufferIntegrationFactoryInterface_iid FILE "hybris-shm.json")
public:
    QWaylandClientBufferIntegration *create(const QString &, const QStringList &) override { return new Integration; }
};

#include "hybris-shm.moc"
