/** End-to-end test for the production client against an isolated local Samba share. */
#include "MusicShare.h"
#include "Decode.h"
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

static void check(bool smb2Only) {
    char text[] = "smb://127.0.0.1:1445/Music";
    IPAddress address;
    assert(IPParse(text, &address));
    IPConnection result;
    struct smb2_context *session = IPConnect(&address, getenv("TEST_USER"), "", getenv("TEST_PASSWORD"), smb2Only, &result);
    assert(session && result.reason == IPConnected);
    assert(smb2Only ? result.dialect == 0x210 : result.dialect >= 0x300);
    int mask = 0;
    assert(IPList(session, address.path, collect, &mask) && mask == 1);
    assert(IPList(session, "Альбом", collect, &mask) && mask == 3);
    IPStreamInfo info;
    assert(IPInspect(session, "Альбом/test.FLAC", &info) == IPReadable);
    assert(info.channels == 2 && info.bits == 24 && info.rate == 96000);
    IPFile *file = IPOpenFile(session, "Альбом/test.FLAC");
    assert(file);
    IPDecoder *decoder = IPDecoderOpen(IPReadFile, file);
    assert(decoder && IPSourceRate(decoder) == 96000);
    int32_t pcm[2 * 512];
    int n, total = 0;
    while ((n = IPDecode(decoder, pcm, 512)) > 0) {
        for (int i = 0; i < n; ++i, ++total) {
            int sample = ((total*31)%2001 - 1000)*2003*256;
            assert(pcm[2*i] == sample && pcm[2*i+1] == -sample);
        }
    }
    assert(n == 0 && total == 12001);
    IPDecoderClose(decoder);
    assert(!IPCloseFile(file));
    IPDisconnect(session);
    printf("Read stereo 24-bit 96000 Hz FLAC through Samba, dialect %04x\n", result.dialect);
}

int main(void) {
    check(true);
    check(false);
    return 0;
}
