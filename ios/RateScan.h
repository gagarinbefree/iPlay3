#ifndef IPLAY_RATE_SCAN_H
#define IPLAY_RATE_SCAN_H

#include <stdbool.h>
#include <math.h>

static const unsigned IPRates[] = {32000, 44100, 48000, 88200, 96000, 176400, 192000};
enum { IPCount = sizeof(IPRates) / sizeof(IPRates[0]) };

/** A rejected preference is distinct from an accepted preference with a different result. */
typedef struct {
    double actual;
    bool requested, matched, pcm24;
} IPResult;

typedef enum { IPComplete, IPCancelled, IPRestoreFailed } IPScanStatus;

/** Platform operations for a single route. The context is borrowed until IPScan returns. */
typedef struct {
    void *context;
    bool (*current)(void *);
    bool (*request)(void *, unsigned, double *);
    bool (*accepts24)(void *, unsigned);
    void (*progress)(void *, unsigned);
} IPProbe;

/** Compare in Hz, allowing only sub-Hz measurement noise. */
static inline bool IPRateMatches(unsigned target, double actual) {
    return target > 0 && isfinite(actual) && fabs(actual - target) < 0.5;
}

/** A new device or a changed baseline invalidates the previous scan. */
static inline bool IPUseCache(unsigned count, bool sameRoute, bool sameBaseline, bool manual) {
    return count == IPCount && sameRoute && sameBaseline && !manual;
}

/** Run silently, restore the original rate, and discard results if the route changed. */
static inline IPScanStatus IPScan(IPProbe p, unsigned baseline, IPResult rows[IPCount]) {
    void *ctx = p.context;
    for (unsigned i = 0; i < IPCount; ++i) {
        if (!p.current(ctx)) return IPCancelled;
        IPResult row = {0};
        row.requested = p.request(ctx, IPRates[i], &row.actual);
        if (!p.current(ctx)) return IPCancelled;
        row.matched = row.requested && IPRateMatches(IPRates[i], row.actual);
        row.pcm24 = row.matched && p.accepts24(ctx, IPRates[i]);
        if (!p.current(ctx)) return IPCancelled;
        rows[i] = row;
        p.progress(ctx, i+1);
    }
    if (!p.current(ctx)) return IPCancelled;
    double actual = 0;
    bool ok = p.request(ctx, baseline, &actual);
    if (!p.current(ctx)) return IPCancelled;
    return ok && IPRateMatches(baseline, actual) ? IPComplete : IPRestoreFailed;
}

#endif
