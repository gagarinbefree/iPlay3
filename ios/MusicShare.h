#ifndef IPLAY_MUSIC_SHARE_H
#define IPLAY_MUSIC_SHARE_H
#include <stdbool.h>
#include <stdint.h>

struct smb2_context;
typedef struct { const char *host, *share, *path; } IPAddress;
typedef struct { unsigned rate, bits, channels; } IPStreamInfo;
typedef enum { IPReadable, IPReadFailed, IPInvalid, IPMultichannel } IPFileStatus;
typedef enum {
    IPConnected, IPLoginRejected, IPShareMissing, IPForbidden, IPUnreachable, IPProtocol, IPUnknown
} IPConnectionReason;
/** Safe diagnostic fields. The library error string may contain private details. */
typedef struct {
    int code;
    uint32_t status;
    uint16_t dialect;
    IPConnectionReason reason;
} IPConnection;
typedef void (*IPVisitor)(void *, const char *, bool, uint64_t);

/** Split a mutable UTF-8 address in place. Output fields borrow its storage. */
bool IPParse(char *text, IPAddress *address);
/** Open one session and fill report. Never retry authentication. Run on a serial worker. */
struct smb2_context *IPConnect(const IPAddress *address, const char *user,
                               const char *domain, const char *password,
                               bool smb2Only, IPConnection *report);
/** Enumerate only subdirectories and FLAC files. Copy names before returning from visit. */
bool IPList(struct smb2_context *context, const char *path, IPVisitor visit, void *data);
/** Sequential, read-only SMB file. Keep the session alive until IPCloseFile. */
typedef struct IPFile IPFile;
IPFile *IPOpenFile(struct smb2_context *session, const char *path);
/** Return bytes received, zero on EOF or -1 on transport failure. */
int IPReadFile(void *file, uint8_t *bytes, unsigned capacity);
int IPCloseFile(IPFile *file);

/** Inspect the first native FLAC metadata block with bounded read-only requests. */
IPFileStatus IPInspect(struct smb2_context *context, const char *path, IPStreamInfo *info);
/** Destroy the context, including any underlying socket. NULL is allowed. */
void IPDisconnect(struct smb2_context *context);

#endif
