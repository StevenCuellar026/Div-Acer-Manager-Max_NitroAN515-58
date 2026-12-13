#!/usr/bin/env zsh
# Firma driver/src/linuwu_sense.ko con una clave MOK propia del proyecto.
#
# Uso:
#   make -C driver                 # compilar como usuario normal
#   sudo ./scripts/mok-sign.sh     # generar clave (si falta) y firmar
#   sudo ./scripts/mok-sign.sh --import
#                                  # además importa la clave en MOK
#
# La clave privada se guarda en /var/lib/damx/secureboot/MOK.priv con permisos
# 0600 y NUNCA debe subirse al repositorio.

emulate -L zsh
set -u

REPO_DIR=${0:A:h:h}
KEYDIR=${KEYDIR:-/var/lib/damx/secureboot}
KEY="$KEYDIR/MOK"
MODULE="$REPO_DIR/driver/src/linuwu_sense.ko"
KERNEL=$(uname -r)

IMPORT=false

usage() {
  print -- "Uso: sudo ${0:t} [--import]"
  print -- ""
  print -- "  --import   Importa la clave pública en MOK (pide contraseña y requiere reinicio)"
  print -- "  --help     Muestra esta ayuda"
}

for arg in "$@"; do
  case "$arg" in
    --import) IMPORT=true ;;
    --help|-h) usage; exit 0 ;;
    *) print -u2 "Opción desconocida: $arg"; usage; exit 2 ;;
  esac
done

fail() {
  print -u2 "ERROR: $*"
  exit 1
}

[[ $EUID -eq 0 ]] || fail "ejecuta este script con sudo: sudo ./scripts/mok-sign.sh"
[[ -f "$MODULE" ]] || fail "no existe $MODULE; compila primero con: make -C driver"

# Localiza sign-file para el kernel en ejecución.
SIGN_FILE=""
for candidate in \
  "/usr/src/linux-headers-$KERNEL/scripts/sign-file" \
  "/usr/lib/linux-kbuild-$KERNEL/scripts/sign-file" \
  "$(command -v sign-file 2>/dev/null)"; do
  if [[ -n "$candidate" && -x "$candidate" ]]; then
    SIGN_FILE="$candidate"
    break
  fi
done
[[ -n "$SIGN_FILE" ]] || fail "no se encontró scripts/sign-file para $KERNEL"

print -- "== DAMX — firma MOK del módulo =="
print -- "Kernel:    $KERNEL"
print -- "Módulo:    $MODULE"
print -- "sign-file: $SIGN_FILE"
print -- "Clave:     $KEY.priv / $KEY.der"
print -- ""

mkdir -p "$KEYDIR"
chmod 700 "$KEYDIR"

if [[ ! -f "$KEY.priv" || ! -f "$KEY.der" ]]; then
  print -- "No existe la clave MOK; generando una nueva..."
  openssl req -new -x509 -newkey rsa:2048 \
    -keyout "$KEY.priv" -outform DER -out "$KEY.der" \
    -nodes -days 36500 \
    -subj "/CN=DAMX-AN515-58 Module Signing/" >/dev/null 2>&1 \
    || fail "openssl no pudo generar la clave"
  chmod 600 "$KEY.priv"
  chmod 644 "$KEY.der"
  print -- "Clave creada en $KEYDIR"
  NEW_KEY=true
else
  print -- "Usando la clave MOK existente."
  NEW_KEY=false
fi

print -- ""
print -- "Firmando el módulo..."
"$SIGN_FILE" sha256 "$KEY.priv" "$KEY.der" "$MODULE" \
  || fail "sign-file falló"

SIG=$(modinfo -F signature "$MODULE" 2>/dev/null)
[[ -n "$SIG" ]] || fail "el módulo no quedó firmado (modinfo no reporta firma)"
SIG_ID=$(modinfo -F sig_id "$MODULE" 2>/dev/null)
SIG_HASH=$(modinfo -F sig_hashalgo "$MODULE" 2>/dev/null)
SIGNER=$(modinfo -F signer "$MODULE" 2>/dev/null)

# El módulo queda propiedad de root tras firmar; devuélvelo al usuario que
# invocó sudo para no romper futuras recompilaciones.
chown "${SUDO_UID:-0}:${SUDO_GID:-0}" "$MODULE" 2>/dev/null || true

FP=$(openssl x509 -inform DER -in "$KEY.der" -noout -fingerprint -sha256 2>/dev/null)
print -- "OK: firma aplicada (${SIG_ID:-desconocida}, ${SIG_HASH:-?})"
print -- "Firmante: ${SIGNER:-?}"
print -- "Huella SHA-256: ${FP#*=}"
print -- ""

# OJO: mokutil --test-key devuelve 0 incluso si la clave NO está inscrita en
# algunas versiones. Comparamos la huella SHA-1 contra las listas reales.
CERT_SHA1=$(openssl x509 -inform DER -in "$KEY.der" -noout -fingerprint -sha1 2>/dev/null \
  | sed 's/^.*=//' | tr 'A-F' 'a-f')
ENROLLED=$(mokutil --list-enrolled 2>/dev/null \
  | grep -i 'SHA1 Fingerprint' | sed 's/.*: //' | tr 'A-F' 'a-f')
PENDING=$(mokutil --list-new 2>/dev/null \
  | grep -i 'SHA1 Fingerprint' | sed 's/.*: //' | tr 'A-F' 'a-f')

if print -r -- "$ENROLLED" | grep -qxF "$CERT_SHA1"; then
  print -- "La clave YA está inscrita en MOK (SHA-1: $CERT_SHA1)."
  print -- "El módulo se puede cargar con Secure Boot activo."
  exit 0
fi

if print -r -- "$PENDING" | grep -qxF "$CERT_SHA1"; then
  print -- "La clave está PENDIENTE de inscripción (SHA-1: $CERT_SHA1)."
  print -- "Reinicia y completa Enroll MOK en la pantalla azul."
  exit 0
fi

print -- "La clave AÚN NO está inscrita en MOK (SHA-1: $CERT_SHA1)."
print -- ""
if $IMPORT; then
  [[ -t 0 ]] || fail "mokutil --import necesita una terminal interactiva"
  print -- "Importando la clave (te pedirá una contraseña temporal)..."
  mokutil --import "$KEY.der" || fail "mokutil --import falló"
  print -- ""
  print -- "Reinicia el equipo. En la pantalla azul de MOK elige:"
  print -- "  Enroll MOK -> Continue -> Yes -> introduce la contraseña temporal"
else
  print -- "Ejecuta:"
  print -- "  sudo mokutil --import $KEY.der"
  print -- ""
  print -- "O vuelve a lanzar este script con --import:"
  print -- "  sudo ./scripts/mok-sign.sh --import"
  print -- ""
  print -- "Después reinicia y, en la pantalla azul de MOK, elige:"
  print -- "  Enroll MOK -> Continue -> Yes -> introduce la contraseña temporal"
fi
