#!/bin/sh
# Sign a DKMS-built linuwu_sense.ko with the DAMX Machine Owner Key.
#
# Called by dkms.conf as POST_BUILD, so it also runs when DKMS rebuilds the
# module automatically for a new kernel:
#
#   dkms-sign.sh <kernel-version> <module-path>
#
# DKMS compresses the module before running POST_BUILD, so this accepts
# .ko, .ko.xz, .ko.gz and .ko.zst: it decompresses the payload, appends the
# DAMX signature and compresses it again.
#
# The key is read from /var/lib/damx/secureboot (root, never in the repo).
# If no key or no sign-file is available, the module is left unsigned and a
# warning is printed; the installer still reports the missing signature.

set -eu

KVER=${1:?usage: dkms-sign.sh <kernel-version> <module-path>}
MODULE_ARG=${2:?usage: dkms-sign.sh <kernel-version> <module-path>}
KEYDIR=${KEYDIR:-/var/lib/damx/secureboot}

# DKMS saves the module in its own tree before running POST_BUILD, and that
# copy is the one dkms install copies to /lib/modules. Sign it instead of the
# throwaway build directory. Fall back to the given path if not found.
if [ "$(basename "$PWD")" = "build" ]; then
  dkms_root=$(dirname "$PWD")
  for ext in xz gz zst ""; do
    saved=$(find "$dkms_root/$KVER" -type f -name "linuwu_sense.ko${ext:+.$ext}" 2>/dev/null | head -n 1)
    if [ -n "$saved" ]; then
      MODULE_ARG=$saved
      break
    fi
  done
fi

MODULE=$MODULE_ARG
COMPRESSED=""
case "$MODULE_ARG" in
  *.ko.xz) COMPRESSED=xz ;;
  *.ko.gz) COMPRESSED=gz ;;
  *.ko.zst) COMPRESSED=zst ;;
esac

if [ -z "$COMPRESSED" ] && [ ! -f "$MODULE" ]; then
  for ext in xz gz zst; do
    if [ -f "$MODULE_ARG.$ext" ]; then
      MODULE=$MODULE_ARG.$ext
      COMPRESSED=$ext
      break
    fi
  done
fi

if [ ! -f "$MODULE" ]; then
  echo "dkms-sign: module not found: $MODULE_ARG (.ko, .ko.xz, .ko.gz or .ko.zst)" >&2
  exit 1
fi

SIGN_TARGET=$MODULE_ARG
if [ -n "$COMPRESSED" ]; then
  SIGN_TARGET=$(mktemp "${MODULE_ARG}.XXXXXX") || exit 1
  trap 'rm -f "$SIGN_TARGET"' EXIT
  case $COMPRESSED in
    xz) xz -dc "$MODULE" > "$SIGN_TARGET" ;;
    gz) gzip -dc "$MODULE" > "$SIGN_TARGET" ;;
    zst) zstd -dc "$MODULE" > "$SIGN_TARGET" ;;
  esac
fi

SIGN_FILE=""
for candidate in \
  "/usr/src/linux-headers-$KVER/scripts/sign-file" \
  "/usr/lib/linux-kbuild-$KVER/scripts/sign-file" \
  "/lib/modules/$KVER/build/scripts/sign-file"; do
  if [ -x "$candidate" ]; then
    SIGN_FILE=$candidate
    break
  fi
done

if [ -z "$SIGN_FILE" ]; then
  echo "dkms-sign: sign-file not found for $KVER; module left unsigned" >&2
  exit 0
fi

# mokutil --test-key is unreliable; compare the real SHA-1 fingerprint.
is_enrolled() {
  cert=$1
  [ -r "$cert" ] || return 1
  command -v mokutil >/dev/null 2>&1 || return 1

  fp=$(openssl x509 -inform DER -in "$cert" -noout -fingerprint -sha1 2>/dev/null |
    sed 's/^.*=//' | tr -d ':' | tr 'A-F' 'a-f')
  [ -n "$fp" ] || return 1

  mokutil --list-enrolled 2>/dev/null |
    grep -i 'SHA1 Fingerprint' | tr -d ':' | tr 'A-F' 'a-f' |
    grep -qx "$fp"
}

sign_with() {
  base=$1
  "$SIGN_FILE" sha256 "$base.priv" "$base.der" "$SIGN_TARGET" || exit 1

  if [ -n "$COMPRESSED" ]; then
    case $COMPRESSED in
      xz) xz --check=crc32 --lzma2=dict=1MiB -6 -c "$SIGN_TARGET" > "$MODULE" ;;
      gz) gzip -6 -c "$SIGN_TARGET" > "$MODULE" ;;
      zst) zstd -q -c "$SIGN_TARGET" > "$MODULE" ;;
    esac
  fi

  echo "dkms-sign: signed $(basename "$MODULE_ARG") for $KVER with $(basename "$base.der")"
  exit 0
}

# Prefer an enrolled key; fall back to any available DAMX key.
for base in "$KEYDIR/MOK" "$KEYDIR/DAMX-MOK"; do
  if [ -s "$base.priv" ] && [ -s "$base.der" ] && is_enrolled "$base.der"; then
    sign_with "$base"
  fi
done

for base in "$KEYDIR/MOK" "$KEYDIR/DAMX-MOK"; do
  if [ -s "$base.priv" ] && [ -s "$base.der" ]; then
    sign_with "$base"
  fi
done

echo "dkms-sign: no DAMX MOK in $KEYDIR; module left unsigned" >&2
exit 0
