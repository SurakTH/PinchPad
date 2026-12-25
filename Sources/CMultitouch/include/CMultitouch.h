#ifndef CMULTITOUCH_H
#define CMULTITOUCH_H

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    LG_GESTURE_PINCH_IN = 1,
    LG_GESTURE_SPREAD_OUT = 2
} LGGestureType;

typedef void (*LGGestureCallback)(int gestureType, void *context);

bool lg_mt_start(LGGestureCallback callback, void *context, float sensitivity);
void lg_mt_set_sensitivity(float sensitivity);
void lg_mt_stop(void);
bool lg_mt_restart(void);
bool lg_mt_is_available(void);
int lg_mt_device_count(void);

#ifdef __cplusplus
}
#endif

#endif /* CMULTITOUCH_H */
