#include "MusicShare.h"
#include <fcntl.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <smb2/smb2.h>
#include <smb2/libsmb2.h>

static bool component(const char *s, size_t n) {
    if (!n || (n == 1 && *s == '.') || (n == 2 && s[0] == '.' && s[1] == '.')) return false;
    for (size_t i = 0; i < n; i++)
        if ((unsigned char)s[i] < 32 || s[i] == '\\' || s[i] == '/' || s[i] == ':') return false;
    return true;
}

static bool validPath(const char *path) {
    if (!*path) return true;
    for (;;) {
        const char *end = strchr(path, '/');
        if (!component(path, end ? (size_t)(end - path) : strlen(path))) return false;
        if (!end) return true;
        path = end + 1;
    }
}

bool IPParse(char *s, IPAddress *a) {
    if (!s || !a) return false;
    for (char *p = s; *p; ++p) if (*p == '\\') *p = '/';
    if (!strncmp(s, "smb://", 6)) s += 6;
    else if (!strncmp(s, "//", 2)) s += 2;
    char *share = strchr(s, '/');
    if (!share || share == s) return false;
    *share++ = 0;
    char *port = strchr(s, ':');
    if (port) {
        if (port == s || !port[1]) return false;
        unsigned number = 0;
        for (char *p = port + 1; *p; ++p) {
            if (*p < '0' || *p > '9') return false;
            number = number * 10 + (unsigned)(*p - '0');
            if (number > 65535) return false;
        }
        if (!number) return false;
    }
    for (char *p = s; *p && p != port; ++p)
        if ((unsigned char)*p <= 32 || strchr("@?#%", *p)) return false;
    size_t n = strlen(share);
    if (n && share[n-1] == '/') share[--n] = 0;
    char *path = strchr(share, '/');
    if (path) *path++ = 0;
    else path = share + n;
    if (!component(share, strlen(share)) || !validPath(path)) return false;
    *a = (IPAddress){s, share, path};
    return true;
}

static IPConnectionReason classify(int code, uint32_t status) {
    switch (status) {
        case SMB2_STATUS_LOGON_FAILURE:
        case SMB2_STATUS_NO_SUCH_USER:
        case SMB2_STATUS_WRONG_PASSWORD:
        case SMB2_STATUS_ACCOUNT_LOCKED_OUT: return IPLoginRejected;
        case SMB2_STATUS_BAD_NETWORK_NAME: return IPShareMissing;
        case SMB2_STATUS_ACCESS_DENIED: return IPForbidden;
        case SMB2_STATUS_NOT_SUPPORTED: return IPProtocol;
    }
    if (code == -ECONNREFUSED || code == -ETIMEDOUT || code == -EHOSTUNREACH ||
        code == -ENETUNREACH || code == -ENETDOWN) return IPUnreachable;
    if (code == -EACCES) return IPForbidden;
    return IPUnknown;
}

struct smb2_context *IPConnect(const IPAddress *a, const char *user,
                               const char *domain, const char *password,
                               bool smb2Only, IPConnection *report) {
    *report = (IPConnection){.code = -ENOMEM, .reason = IPUnknown};
    struct smb2_context *s = smb2_init_context();
    if (!s) return NULL;
    smb2_set_timeout(s, 7);
    smb2_set_version(s, smb2Only ? SMB2_VERSION_ANY2 : SMB2_VERSION_ANY);
    smb2_set_user(s, user);
    smb2_set_password(s, password);
    smb2_set_domain(s, domain);
    int code = smb2_connect_share(s, a->host, a->share, user);
    report->code = code;
    report->dialect = smb2_get_dialect(s);
    if (code < 0) {
        report->status = (uint32_t)smb2_get_nterror(s);
        report->reason = classify(code, report->status);
        smb2_destroy_context(s);
        return NULL;
    }
    report->reason = IPConnected;
    return s;
}

void IPDisconnect(struct smb2_context *s) {
    if (s) smb2_destroy_context(s);
}

static bool flac(const char *name, size_t n) {
    if (n <= 5 || name[n-5] != '.') return false;
    const char *suffix = name+n-4;
    for (int i = 0; i < 4; i++)
        if (suffix[i] != "flac"[i] && suffix[i] != "FLAC"[i]) return false;
    return true;
}

bool IPList(struct smb2_context *s, const char *path, IPVisitor visit, void *data) {
    if (!s || !validPath(path)) return false;
    struct smb2dir *dir = smb2_opendir(s, path);
    if (!dir) return false;
    struct smb2dirent *entry;
    while ((entry = smb2_readdir(s, dir))) {
        const char *name = entry->name;
        if (!name) continue;
        size_t n = strlen(name);
        if (!component(name, n)) continue;
        bool folder = entry->st.smb2_type == SMB2_TYPE_DIRECTORY;
        if (folder || (entry->st.smb2_type == SMB2_TYPE_FILE && flac(name, n)))
            visit(data, name, folder, entry->st.smb2_size);
    }
    smb2_closedir(s, dir);
    return true;
}

struct IPFile {
    struct smb2_context *session;
    struct smb2fh *handle;
    uint64_t offset;
    uint32_t limit;
};

IPFile *IPOpenFile(struct smb2_context *s, const char *path) {
    if (!s || !validPath(path) || !flac(path, strlen(path))) return NULL;
    IPFile *f = calloc(1, sizeof *f);
    if (!f) return NULL;
    f->session = s;
    f->limit = smb2_get_max_read_size(s);
    if (!f->limit || !(f->handle = smb2_open(s, path, O_RDONLY))) {
        free(f);
        return NULL;
    }
    return f;
}

int IPReadFile(void *context, uint8_t *bytes, unsigned capacity) {
    IPFile *f = context;
    unsigned n = capacity < f->limit ? capacity : f->limit;
    int got = smb2_pread(f->session, f->handle, bytes, n, f->offset);
    if (got < 0 || (unsigned)got > n) return -1;
    f->offset += (unsigned)got;
    return got;
}

int IPCloseFile(IPFile *f) {
    if (!f) return 0;
    int result = smb2_close(f->session, f->handle);
    free(f);
    return result;
}

IPFileStatus IPInspect(struct smb2_context *s, const char *path, IPStreamInfo *info) {
    IPFile *f = IPOpenFile(s, path);
    if (!f) return IPReadFailed;
    uint8_t b[42];
    unsigned offset = 0;
    while (offset < sizeof b) {
        int got = IPReadFile(f, b + offset, sizeof b - offset);
        if (got <= 0) break;
        offset += (unsigned)got;
    }
    if (IPCloseFile(f) < 0 || offset != sizeof b) return IPReadFailed;
    if (memcmp(b, "fLaC", 4) || (b[4] & 127) || b[5] || b[6] || b[7] != 34) return IPInvalid;
    // STREAMINFO packs sample rate, channels minus one and bit depth minus one into 28 bits.
    info->rate = (b[18] << 12) | (b[19] << 4) | (b[20] >> 4);
    info->channels = ((b[20] >> 1) & 7) + 1;
    info->bits = (((b[20] & 1) << 4) | (b[21] >> 4)) + 1;
    if (!info->rate || info->bits < 4) return IPInvalid;
    return info->channels > 2 ? IPMultichannel : IPReadable;
}
