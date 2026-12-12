/** End-to-end test for the production client against an isolated local Samba share. */
#include "MusicShare.h"
#include <assert.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>

static void collect(void *data, const char *name, bool folder, uint64_t size) {
    int *mask = data;
    if (folder && !strcmp(name, "Альбом")) *mask |= 1;
    else if (!folder && !strcmp(name, "test.FLAC") && size > 42) *mask |= 2;
    else assert(0 && "Unexpected entry");
}

int main(void) {
    char text[] = "smb://127.0.0.1:1445/Music";
    IPAddress address;
    assert(IPParse(text, &address));
    struct smb2_context *session = IPConnect(&address, getenv("TEST_USER"), "", getenv("TEST_PASSWORD"));
    assert(session);
    int mask = 0;
    assert(IPList(session, address.path, collect, &mask) && mask == 1);
    assert(IPList(session, "Альбом", collect, &mask) && mask == 3);
    IPStreamInfo info;
    assert(IPInspect(session, "Альбом/test.FLAC", &info) == IPReadable);
    assert(info.channels == 2 && info.bits == 24 && info.rate == 96000);
    IPDisconnect(session);
    puts("Read stereo 24-bit 96000 Hz FLAC through Samba");
    return 0;
}
