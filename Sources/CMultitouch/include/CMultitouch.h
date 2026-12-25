#ifndef CMULTITOUCH_H
#define CMULTITOUCH_H

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    LG_GESTURE_PHASE_CHANGED = 1,
    LG_GESTURE_PHASE_ENDED = 2
} LGGesturePhase;

typedef enum {
    LG_GESTURE_DIR_PINCH_IN = 1,
    LG_GESTURE_DIR_SPREAD_OUT = -1
} LGGestureDirection;

typedef void (*LGGestureCallback)(int phase, int direction, float progress, float velocity, void *context);

bool lg_mt_start(LGGestureCallback callback, void *context, float sensitivity);
void lg_mt_set_sensitivity(float sensitivity);
void lg_mt_set_filter(bool allowPinchIn, bool allowSpreadOut);
void lg_mt_stop(void);
bool lg_mt_restart(void);
bool lg_mt_is_available(void);
int lg_mt_device_count(void);

#ifdef __cplusplus
}
#endif

#endif /* CMULTITOUCH_H */
