#!/usr/bin/env bash
# Run only on an ephemeral GitHub-hosted Ubuntu runner. The share listens on loopback.
set -euo pipefail
[[ "$GITHUB_ACTIONS" == true && "$RUNNER_ENVIRONMENT" == github-hosted && "$RUNNER_OS" == Linux ]]
temp=$(mktemp -d "$RUNNER_TEMP/iplay3.XXXXXX")
cmake -S smb-source -B "$temp/build" -DCMAKE_DISABLE_FIND_PACKAGE_LibKrb5=ON -DHAVE_LIBKRB5=OFF -DHAVE_GSSAPI_GSSAPI_H=OFF -DBUILD_SHARED_LIBS=ON
cmake --build "$temp/build" --parallel 2
mkdir -p "$temp/flac"
python3 tools/flac_build.py objects "$temp/flac"
cc -std=gnu11 -Iios -Ismb-source/include -Ivendor tools/share_live.c ios/MusicShare.c ios/Decode.c "$temp/flac/"*.o -lm \
   -L"$temp/build/lib" -Wl,-rpath,"$temp/build/lib" -lsmb2 -o "$temp/check"
mkdir -p "$temp/music/Альбом" "$temp/private" "$temp/state" "$temp/cache" "$temp/run" "$temp/lock"
printf 'ignore' > "$temp/music/README.txt"
cp tools/fixtures/test-2.flac "$temp/music/Альбом/test.FLAC"
cat > "$temp/test.conf" <<EOF
[global]
  interfaces = 127.0.0.1
  bind interfaces only = yes
  smb ports = 1445
  server min protocol = SMB2
  private dir = $temp/private
  state directory = $temp/state
  cache directory = $temp/cache
  pid directory = $temp/run
  lock directory = $temp/lock
  log file = $temp/samba.log
  load printers = no
  disable spoolss = yes
[Music]
  path = $temp/music
  valid users = $(id -un)
  read only = yes
EOF
export TEST_USER="$(id -un | tr '[:lower:]' '[:upper:]')"
export TEST_PASSWORD="$(openssl rand -hex 16)"
printf '%s\n%s\n' "$TEST_PASSWORD" "$TEST_PASSWORD" | sudo smbpasswd -c "$temp/test.conf" -s -a "$(id -un)"
sudo smbd -D -s "$temp/test.conf"
trap 'sudo smbcontrol -s "$temp/test.conf" smbd shutdown || true' EXIT
for i in {1..20}; do
    if ss -ltn | grep -q '127.0.0.1:1445 '; then break; fi
    sleep 0.5
done
"$temp/check"
