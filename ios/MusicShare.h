#ifndef IPLAY_MUSIC_SHARE_H
#define IPLAY_MUSIC_SHARE_H
#include <stdbool.h>
#include <stdint.h>

struct smb2_context;
typedef struct { char *host, *share, *path; } IPAddress;
typedef struct { unsigned rate, bits, channels; } IPStreamInfo;
typedef enum { IPReadable, IPReadFailed, IPInvalid, IPMultichannel } IPFileStatus;
typedef void (*IPVisitor)(void *, const char *, bool, uint64_t);

/** Split a mutable UTF-8 address in place. Output fields borrow its storage. */
bool IPParse(char *text, IPAddress *address);
/** Open one session. Run all operations on the same background queue. */
struct smb2_context *IPConnect(const IPAddress *address, const char *user,
                               const char *domain, const char *password);
/** Enumerate only subdirectories and FLAC files. Copy names before returning from visit. */
bool IPList(struct smb2_context *context, const char *path, IPVisitor visit, void *data);
/** Inspect the first native FLAC metadata block with bounded read-only requests. */
IPFileStatus IPInspect(struct smb2_context *context, const char *path, IPStreamInfo *info);
/** Destroy the context, including any underlying socket. NULL is allowed. */
void IPDisconnect(struct smb2_context *context);

#endif
