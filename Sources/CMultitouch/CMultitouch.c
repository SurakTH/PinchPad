#include "CMultitouch.h"

#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <math.h>
#include <pthread.h>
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
static float g_sensitivity = 0.22f;

static bool g_tracking = false;
static bool g_armed = true;
static float g_initial_spread = 0.0f;
static double g_last_trigger_time = 0.0;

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

static void contact_frame_callback(MTDeviceRef device, MTTouch *touches, int numTouches, double timestamp, int frame) {
    (void)device;
    (void)timestamp;
    (void)frame;

    if (!touches || numTouches <= 0) {
        g_tracking = false;
        g_armed = true;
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
        g_tracking = false;
        g_armed = true;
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
        if (spread < 0.10f) {
            return;
        }
        g_tracking = true;
        g_initial_spread = spread;
        return;
    }

    if (!g_armed || g_initial_spread <= 0.001f) {
        return;
    }

    double now = monotonic_seconds();
    if (now - g_last_trigger_time < 0.45) {
        return;
    }

    float delta = (spread - g_initial_spread) / g_initial_spread;
    float sens = g_sensitivity;
    if (sens < 0.08f) sens = 0.08f;
    if (sens > 0.50f) sens = 0.50f;

    int triggered = 0;
    if (delta <= -sens) {
        triggered = LG_GESTURE_PINCH_IN;
    } else if (delta >= sens) {
        triggered = LG_GESTURE_SPREAD_OUT;
    }

    if (triggered != 0) {
        g_armed = false;
        g_last_trigger_time = now;
        LGGestureCallback cb = g_callback;
        void *ctx = g_context;
        if (cb) {
            cb(triggered, ctx);
        }
    }
}

static void stop_locked(void) {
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
    g_tracking = false;
    g_armed = true;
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
    return g_running;
}

bool lg_mt_start(LGGestureCallback callback, void *context, float sensitivity) {
    pthread_mutex_lock(&g_lock);
    g_callback = callback;
    g_context = context;
    g_sensitivity = sensitivity;
    bool ok = start_locked();
    pthread_mutex_unlock(&g_lock);
    return ok;
}

void lg_mt_set_sensitivity(float sensitivity) {
    pthread_mutex_lock(&g_lock);
    g_sensitivity = sensitivity;
    pthread_mutex_unlock(&g_lock);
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
