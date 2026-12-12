/* Exercise the exact scan used on the iPad without opening an audio device. */
#include "RateScan.h"
#include <assert.h>
#include <math.h>

typedef struct {
    int requests, probes, notifications, changesAt;
    double last;
    bool force48, failRestore, failRequest, switchDuringProbe;
} Fake;

static bool same(void *p) {
    Fake *f = p;
    return !f->changesAt || f->requests < f->changesAt;
}

static bool request(void *p, unsigned hz, double *actual) {
    Fake *f = p;
    f->requests++;
    f->last = hz;
    *actual = f->force48 ? 48000 : hz;
    if (f->failRestore && f->requests == IPCount + 1) *actual = 32000;
    return !(f->failRequest && f->requests == 1);
}

static bool accepts24(void *p, unsigned hz) {
    Fake *f = p;
    f->probes++;
    if (f->switchDuringProbe) f->changesAt = f->requests;
    return hz <= 96000;
}

static void progress(void *p, unsigned count) {
    Fake *f = p;
    assert((int)count == ++f->notifications);
}

static IPScanStatus scan(Fake *f, IPResult *rows) {
    IPProbe probe = {f, same, request, accepts24, progress};
    return IPScan(probe, 44100, rows);
}

int main(void) {
    IPResult rows[IPCount] = {0};
    unsigned expected[] = {32000,44100,48000,88200,96000,176400,192000};
    assert(IPCount == sizeof(expected)/sizeof(*expected));
    Fake native = {0};
    assert(scan(&native, rows) == IPComplete);
    for (unsigned i = 0; i < IPCount; i++) {
        assert(IPRates[i] == expected[i]);
        assert(rows[i].matched && rows[i].actual == expected[i]);
        assert(rows[i].pcm24 == (expected[i] <= 96000));
    }
    assert(native.last == 44100 && native.requests == IPCount+1);
    assert(native.notifications == IPCount && native.probes == IPCount);

    Fake fixed = {.force48=true};
    assert(scan(&fixed, rows) == IPRestoreFailed);
    for (unsigned i = 0; i < IPCount; i++) {
        assert(rows[i].actual == 48000);
        assert(rows[i].matched == (expected[i] == 48000));
    }
    assert(fixed.probes == 1);
    Fake rejected = {.failRequest=true};
    assert(scan(&rejected, rows) == IPComplete);
    assert(!rows[0].matched && !rows[0].requested && !rows[0].pcm24);
    assert(rejected.probes == IPCount-1);
    Fake unplugged = {.changesAt=3};
    assert(scan(&unplugged, rows) == IPCancelled);
    assert(unplugged.requests == 3 && unplugged.notifications == 2 && unplugged.probes == 2);
    Fake interrupted = {.switchDuringProbe=true};
    assert(scan(&interrupted, rows) == IPCancelled);
    assert(interrupted.requests == 1 && interrupted.notifications == 0);
    Fake failed = {.failRestore=true};
    assert(scan(&failed, rows) == IPRestoreFailed);
    assert(!IPRateMatches(44100, NAN) && !IPRateMatches(0, 0));
    assert(!IPRateMatches(48000, 47995) && IPRateMatches(44100, 44100.1));
    assert(IPUseCache(7, true, true, false));
    assert(!IPUseCache(6, true, true, false));
    assert(!IPUseCache(7, false, true, false));
    assert(!IPUseCache(7, true, false, false));
    assert(!IPUseCache(7, true, true, true));
    return 0;
}
