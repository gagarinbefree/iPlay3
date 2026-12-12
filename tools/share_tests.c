#include "MusicShare.h"
#include <assert.h>
#include <fcntl.h>
#include <errno.h>
#include <string.h>
#include <time.h>
#include <smb2/smb2.h>
#include <smb2/libsmb2.h>

static struct smb2_context *ctx;
static int destroys, closed, delivered, indexInDir, failure, bytes;
static char handles[3];
static int connects;
static enum smb2_negotiate_version requested;
static uint32_t status;
int smb2_get_nterror(struct smb2_context *s) { assert(s); return (int)status; }
uint16_t smb2_get_dialect(struct smb2_context *s) {
    assert(s); return requested == SMB2_VERSION_ANY2 ? 0x210 : 0x311;
}
struct smb2_context *smb2_init_context(void) { return (struct smb2_context *)&handles[0]; }
void smb2_destroy_context(struct smb2_context *s) { assert(s); destroys++; }
void smb2_set_timeout(struct smb2_context *s, int seconds) { assert(s && seconds > 0 && seconds <= 10); }
void smb2_set_version(struct smb2_context *s, enum smb2_negotiate_version v) { assert(s); requested = v; }
void smb2_set_user(struct smb2_context *s, const char *v) { assert(s && !strcmp(v, "МУЗЫКА")); }
void smb2_set_password(struct smb2_context *s, const char *v) { assert(s && !strcmp(v, "")); }
void smb2_set_domain(struct smb2_context *s, const char *v) { assert(s && !strcmp(v, "HOME")); }
int smb2_connect_share(struct smb2_context *s, const char *host, const char *share, const char *user) {
    assert(s && !strcmp(host, "nas:1445") && !strcmp(share, "My Music") && !strcmp(user, "МУЗЫКА"));
    connects++;
    return failure == 1 ? -ECONNREFUSED : 0;
}
struct smb2dir *smb2_opendir(struct smb2_context *s, const char *path) {
    assert(s && !strcmp(path, "Jazz"));
    indexInDir = 0;
    return failure == 2 ? NULL : (struct smb2dir *)&handles[1];
}
struct smb2dirent *smb2_readdir(struct smb2_context *s, struct smb2dir *d) {
    static struct smb2dirent e;
    const char *names[] = {".", "..", "Live", "Track.FLaC", "x.mp3", "../bad.flac", "x\\bad.flac", "link.flac", NULL};
    assert(s && d);
    e.name = names[indexInDir++];
    e.st.smb2_type = indexInDir <= 3 ? SMB2_TYPE_DIRECTORY : indexInDir == 8 ? SMB2_TYPE_LINK : SMB2_TYPE_FILE;
    e.st.smb2_size = 5000000000ULL;
    return e.name ? &e : NULL;
}
void smb2_closedir(struct smb2_context *s, struct smb2dir *d) { assert(s && d); closed++; }
static void visit(void *p, const char *name, bool dir, uint64_t size) {
    assert(p == &delivered && size == 5000000000ULL);
    assert(dir ? !strcmp(name, "Live") : !strcmp(name, "Track.FLaC"));
    delivered++;
}
struct smb2fh *smb2_open(struct smb2_context *s, const char *name, int flags) {
    assert(s && flags == O_RDONLY && !strcmp(name, "Jazz/Track.FLaC"));
    bytes = 0;
    return (struct smb2fh *)&handles[2];
}
uint32_t smb2_get_max_read_size(struct smb2_context *s) { assert(s); return 11; }
int smb2_pread(struct smb2_context *s, struct smb2fh *f, uint8_t *b, uint32_t n, uint64_t offset) {
    uint8_t data[42] = {'f','L','a','C',0x80,0,0,34};
    assert(s && f && n && n <= 11 && offset == (unsigned)bytes && offset+n <= sizeof(data));
    if (failure == 3 && bytes) return 0;
    if (failure == 4) return -1;
    if (failure == 5) data[0] = 0;
    data[18]=0x17; data[19]=0x70; data[20]=failure == 6 ? 0x0b : 0x03; data[21]=0x70;
    if (n > 7) n = 7;
    memcpy(b, data + bytes, n);
    bytes += (int)n;
    return (int)n;
}
int smb2_close(struct smb2_context *s, struct smb2fh *f) { assert(s && f); closed++; return 0; }

int main(void) {
    IPAddress a;
    char url[] = "smb://nas:1445/My Music/Jazz/";
    char unc[] = "\\\\host\\Музыка";
    assert(IPParse(unc, &a) && !strcmp(a.share, "Музыка") && !*a.path);
    const char *invalid[] = {"", "host", "/Music", "x//y", "smb://user:secret@host/Music",
        "host/Music/../x", "host:0/share", "host:65536/share", "host/./abc", "http://host/x", NULL};
    for (int i = 0; invalid[i]; i++) {
        char bad[80];
        size_t length = strlen(invalid[i]) + 1;
        assert(length <= sizeof bad);
        memcpy(bad, invalid[i], length);
        assert(!IPParse(bad, &a));
    }
    assert(IPParse(url, &a) && !strcmp(a.path, "Jazz"));
    IPConnection report;
    failure = 1;
    status = SMB2_STATUS_LOGON_FAILURE;
    assert(!IPConnect(&a,"МУЗЫКА","HOME","",false,&report));
    assert(connects == 1 && destroys == 1 && requested == SMB2_VERSION_ANY);
    assert(report.status == status && report.reason == IPLoginRejected && report.dialect == 0x311);
    status = SMB2_STATUS_BAD_NETWORK_NAME;
    assert(!IPConnect(&a,"МУЗЫКА","HOME","",true,&report));
    assert(connects == 2 && destroys == 2 && requested == SMB2_VERSION_ANY2);
    assert(report.reason == IPShareMissing && report.dialect == 0x210);
    status = SMB2_STATUS_ACCESS_DENIED;
    assert(!IPConnect(&a,"МУЗЫКА","HOME","",true,&report) && report.reason == IPForbidden);
    status = 0;
    assert(!IPConnect(&a,"МУЗЫКА","HOME","",true,&report));
    assert(report.reason == IPUnreachable && report.code == -ECONNREFUSED);
    failure = 0;
    ctx = IPConnect(&a,"МУЗЫКА","HOME","",true,&report);
    assert(connects == 5 && requested == SMB2_VERSION_ANY2);
    assert(report.code == 0 && report.status == 0 && report.reason == IPConnected);
    assert(ctx && IPList(ctx, a.path, visit, &delivered) && delivered == 2 && closed == 1);
    failure = 2;
    assert(!IPList(ctx, a.path, visit, &delivered) && closed == 1);
    IPStreamInfo info;
    for (failure = 3; failure <= 6; failure++) {
        IPFileStatus status = IPInspect(ctx, "Jazz/Track.FLaC", &info);
        assert(status == (failure == 6 ? IPMultichannel : failure == 5 ? IPInvalid : IPReadFailed));
    }
    failure = 0;
    assert(IPInspect(ctx, "Jazz/Track.FLaC", &info) == IPReadable);
    assert(bytes == 42 && closed == 6 && info.rate == 96000 && info.bits == 24 && info.channels == 2);
    IPFile *stream = IPOpenFile(ctx, "Jazz/Track.FLaC");
    assert(stream && !IPOpenFile(ctx, "../Track.FLaC") && !IPOpenFile(ctx, "cover.jpg"));
    uint8_t chunk[16];
    assert(IPReadFile(stream, chunk, 16)==7 && !memcmp(chunk, "fLaC", 4));
    assert(IPReadFile(stream, chunk, 1)==1 && chunk[0]==34);
    failure = 4;
    assert(IPReadFile(stream, chunk, sizeof chunk)<0);
    IPCloseFile(stream);
    assert(closed==7);
    IPDisconnect(ctx);
    assert(destroys == 5);
    return 0;
}
