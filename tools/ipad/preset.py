"""Provision optional SMB form defaults on a paired tablet without storing a password."""
import plistlib

PATH = "/var/mobile/Documents/iplay3-smb.plist"


def prepare(settings):
    """Convert an explicitly selected share into a plist with just the address and login."""
    host = settings.get("host")
    share = settings.get("share")
    port = settings.get("smbPort", 445)
    domain = settings.get("domain", "")
    user = settings.get("user", "")
    if not all(isinstance(s, str) and s.isprintable() for s in (host, share, user, domain)):
        raise ValueError("Expected printable SMB fields")
    if not host or any(c in host for c in "/\\@?#%: ") or host in (".", ".."):
        raise ValueError("Expected a host without user info or port")
    if share in ("", ".", "..") or any(c in share for c in "/\\:"):
        raise ValueError("Expected a share name, not a path")
    if type(port) is not int or not 1 <= port <= 65535:
        raise ValueError("Invalid SMB port")
    if "\\" in domain or "\\" in user:
        raise ValueError("Keep domain and user separate")
    address = f"smb://{host}" + (f":{port}" if port != 445 else "") + "/" + share
    login = domain + "\\" + user if domain and user else user
    return plistlib.dumps(dict(address=address, login=login))


def install(device, settings):
    """Publish a new preset, preserving existing files and verifying the final bytes."""
    data = prepare(settings)
    current = device.read(PATH)
    if current == data:
        return
    if current is not None or device.read(PATH + ".part") is not None:
        raise ValueError("A different preset or transfer already exists")
    device.publish(PATH, data)
    if device.read(PATH) != data:
        raise OSError("Preset did not match after USB transfer")
