#include "CMultitouch.h"

#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <math.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stddef.h>
#include <stdint.h>
#include <time.h>

typedef void *MTDeviceRef;

typedef struct {
    float x;
    float y;
} MTPoint;

typedef struct {
    MTPoint position;
    MTPoint velocity;
} MTVector;

typedef struct {
    int frame;
    double timestamp;
    int identifier;
    int state;
    int fingerId;
    int handId;
    MTVector normalized;
    float size;
    int zero1;
    float angle;
    float majorAxis;
    float minorAxis;
    MTVector mm;
    int zero2[2];
    float density;
} MTTouch;

typedef CFArrayRef (*MTDeviceCreateListFn)(void);
typedef void (*MTContactCallbackFn)(MTDeviceRef device, MTTouch *touches, int numTouches, double timestamp, int frame);
typedef void (*MTRegisterContactFrameCallbackFn)(MTDeviceRef device, MTContactCallbackFn callback);
typedef void (*MTUnregisterContactFrameCallbackFn)(MTDeviceRef device, MTContactCallbackFn callback);
typedef int (*MTDeviceStartFn)(MTDeviceRef device, int mode);
typedef int (*MTDeviceStopFn)(MTDeviceRef device);
typedef void (*MTDeviceReleaseFn)(MTDeviceRef device);

#define MAX_MT_DEVICES 16
#define MT_TOUCH_STATE_ACTIVE 4

static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;
static void *g_mt_handle = NULL;
static MTDeviceCreateListFn g_create_list = NULL;
static MTRegisterContactFrameCallbackFn g_register_cb = NULL;
static MTUnregisterContactFrameCallbackFn g_unregister_cb = NULL;
static MTDeviceStartFn g_device_start = NULL;
static MTDeviceStopFn g_device_stop = NULL;
static MTDeviceReleaseFn g_device_release = NULL;

static MTDeviceRef g_devices[MAX_MT_DEVICES];
static int g_device_count = 0;
static bool g_running = false;

static LGGestureCallback g_callback = NULL;
static void *g_context = NULL;
static _Atomic float g_sensitivity = 0.22f;
static _Atomic bool g_active_flag = false;
static _Atomic bool g_allow_pinch_in = true;
static _Atomic bool g_allow_spread_out = false;

static bool g_tracking = false;
static MTDeviceRef g_active_device = NULL;
static int g_locked_dir = 0;
static float g_initial_spread = 0.0f;
static float g_smoothed_spread = 0.0f;
static float g_initial_cx = 0.0f;
static float g_initial_cy = 0.0f;
static bool g_rejected_swipe = false;
static float g_last_progress = 0.0f;
static float g_last_velocity = 0.0f;
static double g_last_emit_time = 0.0;

static double monotonic_seconds(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec / 1e9;
}

static bool ensure_framework_loaded(void) {
    if (g_mt_handle != NULL) {
        return g_create_list && g_register_cb && g_unregister_cb && g_device_start && g_device_stop;
    }
    g_mt_handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY);
    if (!g_mt_handle) {
        return false;
    }
    g_create_list = (MTDeviceCreateListFn)dlsym(g_mt_handle, "MTDeviceCreateList");
    g_register_cb = (MTRegisterContactFrameCallbackFn)dlsym(g_mt_handle, "MTRegisterContactFrameCallback");
    g_unregister_cb = (MTUnregisterContactFrameCallbackFn)dlsym(g_mt_handle, "MTUnregisterContactFrameCallback");
    g_device_start = (MTDeviceStartFn)dlsym(g_mt_handle, "MTDeviceStart");
    g_device_stop = (MTDeviceStopFn)dlsym(g_mt_handle, "MTDeviceStop");
    g_device_release = (MTDeviceReleaseFn)dlsym(g_mt_handle, "MTDeviceRelease");

    return g_create_list && g_register_cb && g_unregister_cb && g_device_start && g_device_stop;
}

static void reset_tracking_state(void) {
    g_tracking = false;
    g_active_device = NULL;
    g_locked_dir = 0;
    g_initial_spread = 0.0f;
    g_smoothed_spread = 0.0f;
    g_initial_cx = 0.0f;
    g_initial_cy = 0.0f;
    g_rejected_swipe = false;
    g_last_progress = 0.0f;
    g_last_velocity = 0.0f;
    g_last_emit_time = 0.0;
}

static void emit_gesture(int phase, int direction, float progress, float velocity) {
    LGGestureCallback cb = g_callback;
    void *ctx = g_context;
    if (cb) {
        cb(phase, direction, progress, velocity, ctx);
    }
}

static void contact_frame_callback(MTDeviceRef device, MTTouch *touches, int numTouches, double timestamp, int frame) {
    (void)frame;

    if (!atomic_load_explicit(&g_active_flag, memory_order_acquire)) {
        return;
    }

    // Fast path for 1-3 finger touches (99% of daily trackpad usage)
    if (!g_tracking && (!touches || numTouches < 4)) {
        return;
    }

    // Multi-trackpad isolation: ignore other devices while one device owns an active gesture
    if (g_active_device != NULL && g_active_device != device) {
        return;
    }

    if (!touches || numTouches <= 0) {
        if (g_tracking && g_locked_dir != 0) {
            emit_gesture(LG_GESTURE_PHASE_ENDED, g_locked_dir, g_last_progress, g_last_velocity);
        }
        reset_tracking_state();
        return;
    }

    int activeCount = 0;
    float sumX = 0.0f;
    float sumY = 0.0f;

    for (int i = 0; i < numTouches; i++) {
        if (touches[i].state == MT_TOUCH_STATE_ACTIVE) {
            sumX += touches[i].normalized.position.x;
            sumY += touches[i].normalized.position.y;
            activeCount++;
        }
    }

    if (activeCount < 3) {
        if (g_tracking && g_locked_dir != 0) {
            emit_gesture(LG_GESTURE_PHASE_ENDED, g_locked_dir, g_last_progress, g_last_velocity);
        }
        reset_tracking_state();
        return;
    }

    if (activeCount < 4) {
        return;
    }

    float cx = sumX / (float)activeCount;
    float cy = sumY / (float)activeCount;

    float spreadSum = 0.0f;
    for (int i = 0; i < numTouches; i++) {
        if (touches[i].state == MT_TOUCH_STATE_ACTIVE) {
            float dx = touches[i].normalized.position.x - cx;
            float dy = touches[i].normalized.position.y - cy;
            spreadSum += sqrtf(dx * dx + dy * dy);
        }
    }
    float spread = spreadSum / (float)activeCount;

    if (!g_tracking) {
        if (spread < 0.08f) {
            return;
        }
        g_tracking = true;
        g_active_device = device;
        g_locked_dir = 0;
        g_initial_spread = spread;
        g_smoothed_spread = spread;
        g_initial_cx = cx;
        g_initial_cy = cy;
        g_rejected_swipe = false;
        g_last_progress = 0.0f;
        g_last_velocity = 0.0f;
        g_last_emit_time = (timestamp > 0.0) ? timestamp : monotonic_seconds();
        return;
    }

    if (g_rejected_swipe || g_initial_spread <= 0.001f) {
        return;
    }

    double now = (timestamp > 0.0) ? timestamp : monotonic_seconds();

    g_smoothed_spread = g_smoothed_spread * 0.45f + spread * 0.55f;
    float delta = (g_smoothed_spread - g_initial_spread) / g_initial_spread;
    if (g_locked_dir == 0) {
        float centroidDist = hypotf(cx - g_initial_cx, cy - g_initial_cy);
        float radialChange = fabsf(g_smoothed_spread - g_initial_spread);
        if (centroidDist > 0.045f && centroidDist > radialChange * 1.6f) {
            g_rejected_swipe = true;
            return;
        }
        if (fabsf(delta) < 0.025f) {
            return;
        }
        int dir = (delta < 0.0f) ? LG_GESTURE_DIR_PINCH_IN : LG_GESTURE_DIR_SPREAD_OUT;
        bool allowed = (dir == LG_GESTURE_DIR_PINCH_IN)
            ? atomic_load_explicit(&g_allow_pinch_in, memory_order_relaxed)
            : atomic_load_explicit(&g_allow_spread_out, memory_order_relaxed);
        if (!allowed) {
            g_rejected_swipe = true;
            return;
        }
        g_locked_dir = dir;
    }

    float sens = atomic_load_explicit(&g_sensitivity, memory_order_relaxed);
    if (sens < 0.08f) sens = 0.08f;
    if (sens > 0.50f) sens = 0.50f;
    float fullTravel = fmaxf(0.18f, sens * 1.85f);

    float raw = (g_locked_dir == LG_GESTURE_DIR_PINCH_IN) ? -delta : delta;
    float norm = raw / fullTravel;
    float progress = norm;
    if (progress < 0.0f) {
        progress = 0.0f;
    } else if (progress > 1.0f) {
        progress = 1.0f + 0.12f * tanhf((norm - 1.0f) * 1.4f);
    }

    double dt = now - g_last_emit_time;
    if (dt >= 0.008 || fabsf(progress - g_last_progress) >= 0.02f) {
        float v = (dt > 0.001) ? (float)((progress - g_last_progress) / dt) : 0.0f;
        g_last_velocity = g_last_velocity * 0.5f + v * 0.5f;
        g_last_progress = progress;
        g_last_emit_time = now;
        emit_gesture(LG_GESTURE_PHASE_CHANGED, g_locked_dir, progress, g_last_velocity);
    }
}

static void stop_locked(void) {
    atomic_store_explicit(&g_active_flag, false, memory_order_release);
    for (int i = 0; i < g_device_count; i++) {
        MTDeviceRef dev = g_devices[i];
        if (dev) {
            if (g_unregister_cb) {
                g_unregister_cb(dev, contact_frame_callback);
            }
            if (g_device_stop) {
                g_device_stop(dev);
            }
            if (g_device_release) {
                g_device_release(dev);
            }
            g_devices[i] = NULL;
        }
    }
    g_device_count = 0;
    g_running = false;
    reset_tracking_state();
}

static bool start_locked(void) {
    if (!ensure_framework_loaded()) {
        return false;
    }
    stop_locked();

    CFArrayRef list = g_create_list();
    if (!list) {
        return false;
    }

    CFIndex count = CFArrayGetCount(list);
    int started = 0;
    for (CFIndex i = 0; i < count && started < MAX_MT_DEVICES; i++) {
        MTDeviceRef dev = (MTDeviceRef)CFArrayGetValueAtIndex(list, i);
        if (!dev) continue;
        CFRetain(dev);
        g_register_cb(dev, contact_frame_callback);
        if (g_device_start(dev, 0) == 0) {
            g_devices[started++] = dev;
        } else {
            g_unregister_cb(dev, contact_frame_callback);
            if (g_device_release) {
                g_device_release(dev);
            }
        }
    }
    CFRelease(list);

    g_device_count = started;
    g_running = (started > 0);
    atomic_store_explicit(&g_active_flag, g_running, memory_order_release);
    return g_running;
}

bool lg_mt_start(LGGestureCallback callback, void *context, float sensitivity) {
    pthread_mutex_lock(&g_lock);
    g_callback = callback;
    g_context = context;
    atomic_store_explicit(&g_sensitivity, sensitivity, memory_order_relaxed);
    bool ok = start_locked();
    pthread_mutex_unlock(&g_lock);
    return ok;
}

void lg_mt_set_sensitivity(float sensitivity) {
    atomic_store_explicit(&g_sensitivity, sensitivity, memory_order_relaxed);
}

void lg_mt_set_filter(bool allowPinchIn, bool allowSpreadOut) {
    atomic_store_explicit(&g_allow_pinch_in, allowPinchIn, memory_order_relaxed);
    atomic_store_explicit(&g_allow_spread_out, allowSpreadOut, memory_order_relaxed);
}

void lg_mt_stop(void) {
    pthread_mutex_lock(&g_lock);
    stop_locked();
    pthread_mutex_unlock(&g_lock);
}

bool lg_mt_restart(void) {
    pthread_mutex_lock(&g_lock);
    bool ok = start_locked();
    pthread_mutex_unlock(&g_lock);
    return ok;
}

bool lg_mt_is_available(void) {
    pthread_mutex_lock(&g_lock);
    bool avail = ensure_framework_loaded();
    pthread_mutex_unlock(&g_lock);
    return avail;
}

int lg_mt_device_count(void) {
    pthread_mutex_lock(&g_lock);
    int c = g_device_count;
    pthread_mutex_unlock(&g_lock);
    return c;
}
