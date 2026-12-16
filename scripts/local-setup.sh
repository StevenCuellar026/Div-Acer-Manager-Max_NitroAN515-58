#!/bin/bash

# DAMX Installer Script
# This script installs, uninstalls, or updates the DAMX Suite for Acer laptops on Linux
# Components: Linuwu-Sense (drivers), DAMM-Daemon, and DAMX-GUI

# Constants
SCRIPT_VERSION="0.9.1"
INSTALL_DIR="/opt/damx"
BIN_DIR="/usr/local/bin"
SYSTEMD_DIR="/etc/systemd/system"
DAEMON_SERVICE_NAME="damx-daemon.service"
DESKTOP_FILE_DIR="/usr/share/applications"
ICON_DIR="/usr/share/icons/hicolor/256x256/apps"
MODULE_SIGNING_DIR="/var/lib/damx/secureboot"
MODULE_SIGNING_KEY="${MODULE_SIGNING_DIR}/DAMX-MOK.priv"
MODULE_SIGNING_CERT="${MODULE_SIGNING_DIR}/DAMX-MOK.der"
MODULE_SIGNING_REQUIRED=false
ASSUME_YES=false
DRIVER_DIR=""

# Legacy paths for cleanup (uppercase naming convention)
LEGACY_INSTALL_DIR="/opt/DAMX"
LEGACY_DAEMON_SERVICE_NAME="DAMX-Daemon.service"

# Colors for terminal output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Function to pause script execution
pause() {
  if [ "$ASSUME_YES" = true ] || [ ! -t 0 ]; then
    return 0
  fi
  echo -e "${BLUE}Press any key to continue...${NC}"
  read -n 1 -s -r
}

# Locate the driver sources: this fork vendors them under driver/, while
# upstream packages use Linuwu-Sense/.
resolve_driver_dir() {
  if [ -f "driver/Makefile" ]; then
    DRIVER_DIR="driver"
  elif [ -f "Linuwu-Sense/Makefile" ]; then
    DRIVER_DIR="Linuwu-Sense"
  else
    DRIVER_DIR=""
  fi
}

# Stop a daemon that was started by hand (outside systemd) so the service can
# bind the socket and the module can be replaced.
stop_manual_daemon() {
  pkill -f 'DAMX-Daemon[.]py' 2>/dev/null || true
  rm -f /var/run/DAMX.sock /var/run/DAMX-Daemon.pid
}

# Function to check and elevate privileges
check_root() {
  if [ "$EUID" -ne 0 ]; then
    echo -e "${YELLOW}This script requires root privileges.${NC}"

    # Check if sudo is available
    if command -v sudo &> /dev/null; then
      echo -e "${BLUE}Attempting to run with sudo...${NC}"
      exec sudo "$0" "$@"
      exit $?
    else
      echo -e "${RED}Error: sudo not found. Please run this script as root.${NC}"
      pause
      exit 1
    fi
  fi
}

print_banner() {
  clear
  echo -e "${BLUE}==========================================${NC}"
  echo -e "${BLUE}       DAMX Suite Installer v${SCRIPT_VERSION}        ${NC}"
  echo -e "${BLUE}    Acer Laptop WMI Controls for Linux  ${NC}"
  echo -e "${BLUE}==========================================${NC}"
  echo ""
}

# Function to detect and clean up legacy installations
cleanup_legacy_installation() {
  echo -e "${YELLOW}Checking for legacy installations...${NC}"
  local cleanup_performed=false

  # Check for legacy service file (uppercase naming)
  if [ -f "${SYSTEMD_DIR}/${LEGACY_DAEMON_SERVICE_NAME}" ]; then
    echo -e "${BLUE}Found legacy service file: ${LEGACY_DAEMON_SERVICE_NAME}${NC}"

    # Stop the legacy service if it's running
    if systemctl is-active --quiet ${LEGACY_DAEMON_SERVICE_NAME} 2>/dev/null; then
      echo "Stopping legacy service..."
      systemctl stop ${LEGACY_DAEMON_SERVICE_NAME}
    fi

    # Disable the legacy service if it's enabled
    if systemctl is-enabled --quiet ${LEGACY_DAEMON_SERVICE_NAME} 2>/dev/null; then
      echo "Disabling legacy service..."
      systemctl disable ${LEGACY_DAEMON_SERVICE_NAME}
    fi

    # Remove the legacy service file
    echo "Removing legacy service file..."
    rm -f "${SYSTEMD_DIR}/${LEGACY_DAEMON_SERVICE_NAME}"
    cleanup_performed=true
  fi

  # Check for legacy installation directory (uppercase naming)
  if [ -d "${LEGACY_INSTALL_DIR}" ]; then
    echo -e "${BLUE}Found legacy installation directory: ${LEGACY_INSTALL_DIR}${NC}"
    echo "Removing legacy installation directory..."
    rm -rf "${LEGACY_INSTALL_DIR}"
    cleanup_performed=true
  fi

  # Check for other potential legacy artifacts
  local legacy_artifacts=(
    "/usr/local/bin/DAMX-Daemon"
    "/usr/share/applications/DAMX.desktop"
    "/usr/share/icons/hicolor/256x256/apps/DAMX.png"
  )

  for artifact in "${legacy_artifacts[@]}"; do
    if [ -f "$artifact" ] || [ -d "$artifact" ]; then
      echo "Removing legacy artifact: $artifact"
      rm -rf "$artifact"
      cleanup_performed=true
    fi
  done

  # Reload systemd daemon if any service changes were made
  if [ "$cleanup_performed" = true ]; then
    echo "Reloading systemd daemon configuration..."
    systemctl daemon-reload
    echo -e "${GREEN}Legacy installation cleanup completed.${NC}"
  else
    echo -e "${GREEN}No legacy installations found.${NC}"
  fi

  return 0
}

# Function to perform comprehensive cleanup for uninstall/reinstall
comprehensive_cleanup() {
  local keep_config=${1:-false}
  echo -e "${YELLOW}Performing comprehensive cleanup...${NC}"

  # Stop any daemon started by hand as well as the systemd service
  stop_manual_daemon

  # Stop and disable current daemon service
  if systemctl is-active --quiet ${DAEMON_SERVICE_NAME} 2>/dev/null; then
    echo "Stopping current DAMX-Daemon service..."
    systemctl stop ${DAEMON_SERVICE_NAME}
  fi

  if systemctl is-enabled --quiet ${DAEMON_SERVICE_NAME} 2>/dev/null; then
    echo "Disabling current DAMX-Daemon service..."
    systemctl disable ${DAEMON_SERVICE_NAME}
  fi

  # Remove current service file
  if [ -f "${SYSTEMD_DIR}/${DAEMON_SERVICE_NAME}" ]; then
    echo "Removing current service file..."
    rm -f "${SYSTEMD_DIR}/${DAEMON_SERVICE_NAME}"
  fi

  # Clean up nitro key detection service
  cleanup_nitro_service

  # Clean up legacy installations
  cleanup_legacy_installation

  # Remove current installed files
  echo "Removing current installation files..."
  rm -rf ${INSTALL_DIR}
  rm -f ${BIN_DIR}/DAMX
  rm -f ${DESKTOP_FILE_DIR}/damx.desktop
  rm -f ${ICON_DIR}/damx.png

  # Uninstall drivers from whichever layout this checkout uses
  resolve_driver_dir
  if [ -n "$DRIVER_DIR" ]; then
    echo "Uninstalling drivers from ${DRIVER_DIR}..."
    ( cd "$DRIVER_DIR" && make uninstall 2>/dev/null || true )
  fi

  # Remove nitro key configuration
  rm -rf /etc/damx

  # Remove runtime state; keep the daemon config on upgrades
  rm -f /var/run/DAMX.sock /var/run/DAMX-Daemon.pid
  if [ "$keep_config" != true ]; then
    rm -rf /etc/DAMX_Daemon
    rm -f /etc/four_zone_kb_state
  fi

  # Final systemd daemon reload
  systemctl daemon-reload

  echo -e "${GREEN}Comprehensive cleanup completed.${NC}"
  return 0
}

# Function to clean up nitro key detection service
cleanup_nitro_service() {
  echo -e "${YELLOW}Cleaning up Nitro Key Detection Service...${NC}"
  
  NITRO_SERVICE_NAME="nitro-key-detection.service"
  
  # Stop the service if it's running
  if systemctl is-active --quiet ${NITRO_SERVICE_NAME} 2>/dev/null; then
    echo "Stopping ${NITRO_SERVICE_NAME}..."
    systemctl stop ${NITRO_SERVICE_NAME}
  fi
  
  # Disable the service if it's enabled
  if systemctl is-enabled --quiet ${NITRO_SERVICE_NAME} 2>/dev/null; then
    echo "Disabling ${NITRO_SERVICE_NAME}..."
    systemctl disable ${NITRO_SERVICE_NAME}
  fi
  
  # Remove the service file
  if [ -f "${SYSTEMD_DIR}/${NITRO_SERVICE_NAME}" ]; then
    echo "Removing ${NITRO_SERVICE_NAME} file..."
    rm -f "${SYSTEMD_DIR}/${NITRO_SERVICE_NAME}"
  fi
  
  # Remove the nitro key detection script
  if [ -f "/usr/local/bin/nitro-key-detection.sh" ]; then
    echo "Removing nitro-key-detection.sh script..."
    rm -f "/usr/local/bin/nitro-key-detection.sh"
  fi
  
  # Remove nitro key configuration
  if [ -f "/etc/damx/nitro_key.conf" ]; then
    echo "Removing nitro_key.conf configuration..."
    rm -f "/etc/damx/nitro_key.conf"
  fi
  
  echo -e "${GREEN}Nitro Key Detection Service cleanup completed.${NC}"
}

# Detect the compiler used to build the running kernel.
is_llvm_kernel() {
  local kernel_release
  local kernel_build
  local config_file

  kernel_release=$(uname -r)
  kernel_build="/lib/modules/${kernel_release}/build"

  for config_file in "/boot/config-${kernel_release}" "${kernel_build}/.config"; do
    if [ -r "$config_file" ] && grep -q '^CONFIG_CC_IS_CLANG=y' "$config_file"; then
      return 0
    fi
  done

  if command -v zgrep &> /dev/null &&
     [ -r /proc/config.gz ] &&
     zgrep -q '^CONFIG_CC_IS_CLANG=y' /proc/config.gz; then
    return 0
  fi

  if grep -qsiE 'clang|llvm' /proc/version 2>/dev/null; then
    return 0
  fi

  if [ -r "${kernel_build}/include/generated/compile.h" ] &&
     grep -qsiE 'clang|llvm' "${kernel_build}/include/generated/compile.h"; then
    return 0
  fi

  # CachyOS kernels are LLVM-built by default. Keep this fallback for
  # installations where the running kernel does not expose its build config.
  if [ -r /etc/os-release ] && grep -qi 'cachyos' /etc/os-release; then
    return 0
  fi

  return 1
}

secure_boot_enabled() {
  local secure_boot_state
  local secure_boot_value
  local secure_boot_var

  if [ -r /sys/module/module/parameters/sig_enforce ] &&
     grep -qiE '^(1|y|yes)$' /sys/module/module/parameters/sig_enforce; then
    return 0
  fi

  if command -v mokutil &> /dev/null; then
    secure_boot_state=$(mokutil --sb-state 2>/dev/null || true)
    if echo "$secure_boot_state" | grep -qi 'SecureBoot enabled'; then
      return 0
    fi
    if echo "$secure_boot_state" | grep -qi 'SecureBoot disabled'; then
      return 1
    fi
  fi

  for secure_boot_var in /sys/firmware/efi/efivars/SecureBoot-*; do
    [ -r "$secure_boot_var" ] || continue
    secure_boot_value=$(od -An -j4 -N1 -t u1 "$secure_boot_var" 2>/dev/null | tr -d ' ')
    if [ "$secure_boot_value" = "1" ]; then
      return 0
    fi
  done

  return 1
}

install_secure_boot_deps() {
  if command -v pacman &> /dev/null; then
    pacman -S --needed --noconfirm mokutil openssl
  elif command -v apt-get &> /dev/null; then
    apt-get update && apt-get install -y mokutil openssl
  elif command -v dnf &> /dev/null; then
    dnf install -y mokutil openssl
  elif command -v yum &> /dev/null; then
    yum install -y mokutil openssl
  elif command -v zypper &> /dev/null; then
    zypper install -y mokutil openssl
  else
    echo -e "${RED}Error: Install mokutil and openssl before continuing.${NC}"
    return 1
  fi
}

cert_fingerprint() {
  local fingerprint
  fingerprint=$(openssl x509 -inform DER -in "$1" -noout -fingerprint -sha1 2>/dev/null |
    sed 's/^.*=//' | tr -d ':' | tr 'A-F' 'a-f')
  if [ -z "$fingerprint" ]; then
    fingerprint=$(openssl x509 -inform PEM -in "$1" -noout -fingerprint -sha1 2>/dev/null |
      sed 's/^.*=//' | tr -d ':' | tr 'A-F' 'a-f')
  fi
  printf '%s' "$fingerprint"
}

# Check enrollment by comparing the real SHA-1 fingerprint. Parsing
# "mokutil --test-key" text alone is not reliable: it can report success for a
# key that is not enrolled, which is why the signing helper does the same check.
mok_key_enrolled() {
  local cert=$1 fingerprint enrolled
  fingerprint=$(cert_fingerprint "$cert")
  [ -n "$fingerprint" ] || return 2

  enrolled=$(LC_ALL=C mokutil --list-enrolled 2>/dev/null |
    grep -i "SHA1 Fingerprint" | tr -d ':' | tr 'A-F' 'a-f')
  if [ -n "$enrolled" ]; then
    printf '%s\n' "$enrolled" | grep -q "$fingerprint"
    return $?
  fi

  LC_ALL=C mokutil --test-key "$cert" 2>&1 | grep -q "is already enrolled"
}

# Use an existing enrolled key when possible. This fork's signing helper stores
# the key as MOK.priv/MOK.der, while the upstream installer expects DAMX-MOK.*.
select_module_signing_key() {
  local base

  for base in "${MODULE_SIGNING_DIR}/DAMX-MOK" "${MODULE_SIGNING_DIR}/MOK"; do
    if [ -s "${base}.priv" ] && [ -s "${base}.der" ] && mok_key_enrolled "${base}.der"; then
      MODULE_SIGNING_KEY="${base}.priv"
      MODULE_SIGNING_CERT="${base}.der"
      return 0
    fi
  done

  for base in "${MODULE_SIGNING_DIR}/DAMX-MOK" "${MODULE_SIGNING_DIR}/MOK"; do
    if [ -s "${base}.priv" ] && [ -s "${base}.der" ]; then
      MODULE_SIGNING_KEY="${base}.priv"
      MODULE_SIGNING_CERT="${base}.der"
      return 0
    fi
  done

  return 1
}

prepare_secure_boot_signing() {
  local key_check_output

  MODULE_SIGNING_REQUIRED=false
  if ! secure_boot_enabled; then
    return 0
  fi

  MODULE_SIGNING_REQUIRED=true
  echo -e "${YELLOW}Secure Boot is enabled; the Linuwu-Sense module must be signed.${NC}"

  if ! command -v mokutil &> /dev/null || ! command -v openssl &> /dev/null; then
    echo -e "${YELLOW}Installing Secure Boot signing tools...${NC}"
    install_secure_boot_deps || return 1
  fi

  install -d -m 700 "$MODULE_SIGNING_DIR" || return 1

  if ! select_module_signing_key; then
    echo -e "${YELLOW}Generating a DAMX Machine Owner Key...${NC}"
    (
      umask 077
      openssl req -new -x509 -newkey rsa:4096 \
        -keyout "${MODULE_SIGNING_KEY}.new" \
        -addext "extendedKeyUsage=codeSigning" \
        -outform DER \
        -out "${MODULE_SIGNING_CERT}.new" \
        -nodes \
        -days 36500 \
        -subj "/CN=DAMX Linuwu-Sense Module Signing/"
    ) || return 1
    mv -f "${MODULE_SIGNING_KEY}.new" "$MODULE_SIGNING_KEY"
    mv -f "${MODULE_SIGNING_CERT}.new" "$MODULE_SIGNING_CERT"
    chmod 600 "$MODULE_SIGNING_KEY"
    chmod 644 "$MODULE_SIGNING_CERT"
  fi

  if mok_key_enrolled "$MODULE_SIGNING_CERT"; then
    echo -e "${GREEN}Using enrolled signing key: $(basename "$MODULE_SIGNING_CERT")${NC}"
    return 0
  fi

  # Not enrolled: inspect the request state before scheduling a new enrollment.
  key_check_output=$(LC_ALL=C mokutil --test-key "$MODULE_SIGNING_CERT" 2>&1 || true)
  case "$key_check_output" in
    *"already in the enrollment request"*)
      echo -e "${YELLOW}MOK enrollment is already pending.${NC}"
      echo -e "${YELLOW}Reboot, complete enrollment in MOK Manager, then run this installer again.${NC}"
      return 2
      ;;
    *"blocked"*)
      echo -e "${RED}Error: The module-signing key is blocked by Secure Boot policy.${NC}"
      return 1
      ;;
  esac

  if [ ! -t 0 ]; then
    echo -e "${RED}Error: MOK enrollment requires an interactive terminal.${NC}"
    echo "Run the installer directly from a terminal, then reboot and enroll the key."
    return 1
  fi

  echo -e "${YELLOW}The signing key must be enrolled before the driver can load.${NC}"
  echo "You will be asked for a one-time password. After rebooting, choose:"
  echo "  Enroll MOK -> Continue -> Yes"
  echo "Then enter the same password and reboot once more."
  if ! mokutil --import "$MODULE_SIGNING_CERT"; then
    echo -e "${RED}Error: Failed to schedule MOK enrollment.${NC}"
    return 1
  fi

  echo -e "${YELLOW}MOK enrollment has been scheduled.${NC}"
  echo -e "${YELLOW}Reboot, complete enrollment, then run this installer again.${NC}"
  return 2
}

sign_driver_module() {
  local module_path=$1
  local sign_file
  local signer

  sign_file="/lib/modules/$(uname -r)/build/scripts/sign-file"

  if [ ! -x "$sign_file" ]; then
    echo -e "${RED}Error: Kernel signing tool not found at ${sign_file}.${NC}"
    return 1
  fi
  if [ ! -f "$module_path" ]; then
    echo -e "${RED}Error: Built module not found at ${module_path}.${NC}"
    return 1
  fi

  echo -e "${YELLOW}Signing Linuwu-Sense for Secure Boot...${NC}"
  "$sign_file" sha256 "$MODULE_SIGNING_KEY" "$MODULE_SIGNING_CERT" "$module_path" ||
    return 1

  if command -v modinfo &> /dev/null; then
    signer=$(modinfo -F signer "$module_path" 2>/dev/null || true)
    if [ -z "$signer" ]; then
      echo -e "${RED}Error: The built module does not contain a verifiable signature.${NC}"
      return 1
    fi
    echo -e "${GREEN}Module signed by: ${signer}${NC}"
  fi
}

# Install build dependencies based on distribution
install_build_deps() {
  if command -v pacman &> /dev/null; then
    # Arch-based (including CachyOS, Manjaro, EndeavourOS)
    pacman -S --needed --noconfirm base-devel
    if is_llvm_kernel; then
      pacman -S --needed --noconfirm clang llvm lld
    fi
  elif command -v apt-get &> /dev/null; then
    apt-get update && apt-get install -y build-essential
  elif command -v dnf &> /dev/null; then
    dnf install -y gcc make kernel-devel
  elif command -v zypper &> /dev/null; then
    zypper install -y gcc make kernel-devel
  else
    echo -e "${RED}Error: Could not detect a supported package manager.${NC}"
    return 1
  fi
}

# Install the driver through DKMS so it is rebuilt and signed automatically
# when a new kernel is installed. Must run from the driver directory.
install_drivers_dkms() {
  local version srcdir kver

  kver=$(uname -r)
  version=$(sed -n 's/^PACKAGE_VERSION="\(.*\)"/\1/p' dkms.conf 2>/dev/null)

  if [ -z "$version" ]; then
    echo -e "${RED}Error: could not read PACKAGE_VERSION from driver/dkms.conf.${NC}"
    return 1
  fi
  if [ ! -f "/lib/modules/$kver/build/Makefile" ]; then
    echo -e "${RED}Error: kernel headers not found for $kver.${NC}"
    echo "Install them first: sudo apt install linux-headers-$kver"
    return 1
  fi

  srcdir="/usr/src/linuwu_sense-$version"
  echo -e "${BLUE}Using DKMS: linuwu_sense/${version}${NC}"

  install -d "$srcdir/src"
  install -m 644 Makefile dkms.conf dkms-sign.sh "$srcdir/"
  install -m 644 src/linuwu_sense.c "$srcdir/src/"
  chmod 755 "$srcdir/dkms-sign.sh"

  if [ -d "/var/lib/dkms/linuwu_sense/$version" ]; then
    dkms remove "linuwu_sense/$version" --all || return 1
  fi

  dkms add "$srcdir" || return 1
  dkms build "linuwu_sense/$version" -k "$kver" --force || return 1
  dkms install "linuwu_sense/$version" -k "$kver" --force || return 1

  # Drop the old manually installed copy so the DKMS build is authoritative.
  rm -f "/lib/modules/$kver/kernel/drivers/platform/x86/linuwu_sense.ko"
  depmod -a

  stop_manual_daemon
  /sbin/rmmod linuwu_sense 2>/dev/null || true

  if ! make config; then
    echo -e "${RED}Error: failed to configure the DKMS-installed module.${NC}"
    return 1
  fi

  return 0
}

install_drivers() {
  local build_args=()
  local signing_status

  echo -e "${YELLOW}Installing Linuwu-Sense drivers...${NC}"

  resolve_driver_dir
  if [ -z "$DRIVER_DIR" ]; then
    echo -e "${RED}Error: driver sources not found (expected driver/ or Linuwu-Sense/).${NC}"
    pause
    return 1
  fi
  echo -e "${BLUE}Using driver sources: ${DRIVER_DIR}/${NC}"

  cd "$DRIVER_DIR" || return 1

  # Install required build dependencies
  if ! command -v make &> /dev/null; then
    echo -e "${YELLOW}Installing build tools...${NC}"
    install_build_deps || {
      cd .. || return 1
      return 1
    }
  fi

  if [ "$MODULE_SIGNING_REQUIRED" != true ]; then
    prepare_secure_boot_signing
    signing_status=$?
    if [ $signing_status -ne 0 ]; then
      cd .. || return 1
      return $signing_status
    fi
  fi

  # Prefer DKMS: it rebuilds and re-signs the module for every new kernel.
  if command -v dkms &> /dev/null && [ -f dkms.conf ] && ! is_llvm_kernel; then
    if ! install_drivers_dkms; then
      cd .. || return 1
      pause
      return 1
    fi
    if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
      chown -R "${SUDO_USER}:${SUDO_USER}" . 2>/dev/null || true
    fi
    echo -e "${GREEN}Linuwu-Sense drivers installed successfully (DKMS)!${NC}"
    cd .. || return 1
    return 0
  fi

  # Build driver with appropriate compiler flags
  if is_llvm_kernel; then
    echo -e "${YELLOW}Detected LLVM-compiled kernel, using Clang...${NC}"
    if ! command -v clang &> /dev/null; then
      install_build_deps || {
        cd .. || return 1
        return 1
      }
    fi
    build_args=(LLVM=1 CC=clang)
  fi

  if ! make clean "${build_args[@]}" || ! make "${build_args[@]}"; then
    echo -e "${RED}Error: Failed to build Linuwu-Sense drivers${NC}"
    cd .. || return 1
    pause
    return 1
  fi

  if [ "$MODULE_SIGNING_REQUIRED" = true ] &&
     ! sign_driver_module "src/linuwu_sense.ko"; then
    echo -e "${RED}Error: Failed to sign Linuwu-Sense for Secure Boot${NC}"
    cd .. || return 1
    pause
    return 1
  fi

  # Make sure the installed module is the one that ends up loaded. If it cannot
  # be unloaded (in use), the install still succeeds and the new module loads on
  # reboot.
  stop_manual_daemon
  /sbin/rmmod linuwu_sense 2>/dev/null || true

  if ! make install "${build_args[@]}"; then
    echo -e "${RED}Error: Failed to install Linuwu-Sense drivers${NC}"
    cd .. || return 1
    pause
    return 1
  fi

  # The build ran as root; give the artifacts back to the invoking user.
  if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
    chown -R "${SUDO_USER}:${SUDO_USER}" . 2>/dev/null || true
  fi

  echo -e "${GREEN}Linuwu-Sense drivers installed successfully!${NC}"
  cd .. || return 1
  return 0
}

install_daemon() {
  local daemon_exec
  local attempt
  local daemon_dir=""
  local candidate

  echo -e "${YELLOW}Installing DAMX-Daemon...${NC}"

  # This fork keeps the daemon in DAMM-Daemon/ (Div Acer Manager Max); older
  # trees use DAMX-Daemon/. Accept both.
  for candidate in DAMM-Daemon DAMX-Daemon; do
    if [ -d "$candidate" ]; then
      daemon_dir="$candidate"
      break
    fi
  done
  if [ -z "$daemon_dir" ]; then
    echo -e "${RED}Error: daemon directory not found (expected DAMM-Daemon/ or DAMX-Daemon/).${NC}"
    pause
    return 1
  fi
  echo -e "${BLUE}Using daemon sources: ${daemon_dir}/${NC}"

  # Create installation directory and stop anything holding the socket
  mkdir -p ${INSTALL_DIR}/daemon
  stop_manual_daemon

  if [ -x "${daemon_dir}/DAMX-Daemon" ]; then
    # Packaged release: PyInstaller binary
    cp -f "${daemon_dir}/DAMX-Daemon" ${INSTALL_DIR}/daemon/
    chmod +x ${INSTALL_DIR}/daemon/DAMX-Daemon
    daemon_exec="${INSTALL_DIR}/daemon/DAMX-Daemon"
  else
    # Source checkout: run the Python daemon and its local modules
    if ! command -v python3 &> /dev/null; then
      echo -e "${RED}Error: python3 is required to run DAMX-Daemon from source.${NC}"
      return 1
    fi
    install -m 644 "${daemon_dir}"/*.py ${INSTALL_DIR}/daemon/
    daemon_exec="/usr/bin/python3 ${INSTALL_DIR}/daemon/DAMX-Daemon.py"
  fi

  # Preserve an existing config on upgrades; create a default one otherwise
  install -d -m 755 /etc/DAMX_Daemon
  if [ ! -f /etc/DAMX_Daemon/config.ini ]; then
    cat > /etc/DAMX_Daemon/config.ini << EOL
[General]
loglevel = INFO
autodetectfeatures = True
EOL
  fi

  # Create systemd service file with improved configuration
  cat > ${SYSTEMD_DIR}/${DAEMON_SERVICE_NAME} << EOL
[Unit]
Description=DAMX Daemon for Acer laptops
After=network.target linuwu_sense.service
Wants=linuwu_sense.service

[Service]
Type=simple
ExecStart=${daemon_exec}
Restart=on-failure
RestartSec=5
User=root
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
EOL

  # Enable and start the service
  systemctl daemon-reload
  systemctl enable ${DAEMON_SERVICE_NAME}
  systemctl start ${DAEMON_SERVICE_NAME}

  # The daemon creates the socket a moment after starting
  for attempt in 1 2 3 4 5 6 7 8 9 10; do
    if systemctl is-active --quiet ${DAEMON_SERVICE_NAME} && [ -S /var/run/DAMX.sock ]; then
      echo -e "${GREEN}DAMX-Daemon installed and service started successfully!${NC}"
      return 0
    fi
    sleep 1
  done

  echo -e "${RED}Warning: DAMX-Daemon service may not have started correctly. Check with 'systemctl status ${DAEMON_SERVICE_NAME}'${NC}"
  return 1
}

install_gui() {
  local gui_source=""
  local icon_source=""

  echo -e "${YELLOW}Installing DAMX-GUI...${NC}"

  # Packaged release layout
  if [ -d "DAMX-GUI" ] && [ -x "DAMX-GUI/DivAcerManagerMax" ]; then
    gui_source="DAMX-GUI"
    icon_source="DAMX-GUI/icon.png"
    [ -f "$icon_source" ] || icon_source="DivAcerManagerMax/icon.png"
  # Local source build (this fork)
  elif [ -x "DivAcerManagerMax/bin/Release/net9.0/DivAcerManagerMax" ]; then
    gui_source="DivAcerManagerMax/bin/Release/net9.0"
    icon_source="DivAcerManagerMax/icon.png"
  # Build on demand when the .NET SDK is available
  elif command -v dotnet &> /dev/null && [ -f "DivAcerManagerMax/DivAcerManagerMax.csproj" ]; then
    echo -e "${YELLOW}Building DAMX-GUI from source...${NC}"
    if ! dotnet build DivAcerManagerMax/DivAcerManagerMax.csproj -c Release --nologo; then
      echo -e "${RED}Error: Failed to build the GUI.${NC}"
      pause
      return 1
    fi
    if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
      chown -R "${SUDO_USER}:${SUDO_USER}" DivAcerManagerMax/bin DivAcerManagerMax/obj 2>/dev/null || true
    fi
    gui_source="DivAcerManagerMax/bin/Release/net9.0"
    icon_source="DivAcerManagerMax/icon.png"
  else
    echo -e "${RED}Error: DAMX GUI not found.${NC}"
    echo "Expected a packaged DAMX-GUI/ folder or DivAcerManagerMax/bin/Release/net9.0/."
    echo "Install the .NET 9 SDK and build the GUI first, or use a release package."
    pause
    return 1
  fi

  # Create installation directory and replace previous files
  rm -rf ${INSTALL_DIR}/gui
  mkdir -p ${INSTALL_DIR}/gui
  cp -a "${gui_source}/." ${INSTALL_DIR}/gui/
  chmod +x ${INSTALL_DIR}/gui/DivAcerManagerMax

  # Create icon directory if it doesn't exist
  mkdir -p ${ICON_DIR}

  # Copy icon
  if [ -f "$icon_source" ]; then
    cp -f "$icon_source" ${ICON_DIR}/damx.png
  fi

  # Create desktop entry (launch through the wrapper so a user-local .NET
  # runtime in ~/.dotnet is found even from the application menu)
  cat > ${DESKTOP_FILE_DIR}/damx.desktop << EOL
[Desktop Entry]
Name=DAMX
Comment=Div Acer Manager Max
Exec=${BIN_DIR}/DAMX
Icon=damx
Terminal=false
Type=Application
Categories=Utility;System;
Keywords=acer;laptop;system;
EOL

  # Create command shortcut and runtime wrapper
  cat > ${BIN_DIR}/DAMX << EOL
#!/bin/bash
if [ -z "\${DOTNET_ROOT:-}" ] && [ -x "\$HOME/.dotnet/dotnet" ]; then
  export DOTNET_ROOT="\$HOME/.dotnet"
  export PATH="\$DOTNET_ROOT:\$PATH"
fi
exec ${INSTALL_DIR}/gui/DivAcerManagerMax "\$@"
EOL
  chmod +x ${BIN_DIR}/DAMX

  echo -e "${GREEN}DAMX-GUI installed successfully!${NC}"
  return 0
}

configure_nitro_button() {
  echo -e "${YELLOW}Configuring Nitro/PredatorSense Button Hardware Code...${NC}"

  # Non-interactive installs must not block waiting for a key press.
  if [ "$ASSUME_YES" = true ] || [ ! -t 0 ]; then
    echo -e "${BLUE}Skipping Nitro button setup in non-interactive mode.${NC}"
    return 0
  fi

  # Ask user if they want to setup the key with 10 second timeout.
  # Default to No so installs/updates do not silently add a keyboard hook service.
  # Predator machines have the same dedicated button (the PredatorSense key) —
  # it even sends the same code as the Nitro key on the models tested so far.
  echo -e "${YELLOW}Do you want to setup your Nitro/PredatorSense Key? (y/N) - Waiting 10 seconds...${NC}"
  read -t 10 -n 1 -r response
  
  # Default to No if timeout or empty response
  if [[ $? -ne 0 ]] || [[ -z "$response" ]]; then
    echo -e "\n${BLUE}No response detected. Skipping Nitro button setup.${NC}"
    response="N"
  fi

  # Check if user wants to skip
  if [[ ! "$response" =~ ^[Yy]$ ]]; then
    echo -e "${BLUE}Skipping button configuration. You can run setup again later to enable it.${NC}"
    return 0
  fi

  if ! command -v evtest &> /dev/null; then
    echo -e "${BLUE}Installing evtest for hardware detection...${NC}"
    if command -v apt-get &> /dev/null; then
      apt-get update && apt-get install -y evtest
    elif command -v dnf &> /dev/null; then
      dnf install -y evtest
    elif command -v pacman &> /dev/null; then
      pacman -S --noconfirm --needed evtest
    else
      echo -e "${RED}Could not install evtest automatically. Install it with your package manager and re-run setup.${NC}"
      return 1
    fi
  fi

  DEVICE=$(grep -A 5 -B 5 "AT Translated Set 2 keyboard" /proc/bus/input/devices | grep -m 1 "event" | sed 's/.*event\([0-9]\+\).*/\/dev\/input\/event\1/')
  
  mkdir -p /etc/damx

  if [ -z "$DEVICE" ]; then
    echo -e "${RED}Error: Keyboard hardware not found! Using default Nitro code (425).${NC}"
    echo "NITRO_KEY=425" > /etc/damx/nitro_key.conf
    return 1
  fi

  echo -e "${GREEN}Keyboard detected at: $DEVICE${NC}"
  echo -e "${YELLOW}>>> PLEASE PRESS YOUR NITRO / PREDATORSENSE BUTTON NOW (Waiting 30 seconds)... <<<${NC}"

  # On both Nitro and Predator EC keyboards the button arrives as scancode
  # 0xf5, which the kernel maps to keycode 425 unless an hwdb quirk remaps
  # it (some models get prog1/148). Capturing beats hardcoding either one.
  CAPTURED_CODE=$(timeout 30 evtest "$DEVICE" | grep -m 1 "type 1 (EV_KEY).*value 1" | sed -n 's/.*code \([0-9]*\).*/\1/p')

  if [ -n "$CAPTURED_CODE" ]; then
    echo -e "${GREEN}Success! Button code captured: ${CAPTURED_CODE}${NC}"
    echo "NITRO_KEY=$CAPTURED_CODE" > /etc/damx/nitro_key.conf
  else
    echo -e "${RED}Timeout or no key detected. Falling back to default code (425).${NC}"
    echo -e "${YELLOW}If you DID press the button: key remappers like keyd or kmonad grab the${NC}"
    echo -e "${YELLOW}keyboard exclusively, so this capture (and the detection service) never${NC}"
    echo -e "${YELLOW}sees the key. Stop the remapper and re-run setup, or bind the key in the${NC}"
    echo -e "${YELLOW}remapper's own config instead.${NC}"
    echo "NITRO_KEY=425" > /etc/damx/nitro_key.conf
  fi
  
  # Install NitroKeyDetection.sh as a service
  install_nitro_service
}

detect_desktop_user() {
  if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ] && id -u "$SUDO_USER" >/dev/null 2>&1; then
    echo "$SUDO_USER"
    return 0
  fi

  if command -v loginctl >/dev/null 2>&1; then
    local session_user
    session_user=$(loginctl list-sessions --no-legend 2>/dev/null | awk '$3 != "root" && $3 != "gdm" { print $3; exit }')
    if [ -n "$session_user" ] && id -u "$session_user" >/dev/null 2>&1; then
      echo "$session_user"
      return 0
    fi
  fi

  awk -F: '$3 >= 1000 && $3 < 60000 && $1 != "nobody" { print $1; exit }' /etc/passwd
}

install_nitro_service() {
  echo -e "${YELLOW}Installing Nitro Key Detection Service...${NC}"
  
    # First, remove any existing installation
  # cleanup_nitro_service
  
  # Get the directory where the main script is located
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  NITRO_SCRIPT="$SCRIPT_DIR/nitro-key-detection.sh"
  TARGET_USER=$(detect_desktop_user)

  if [ -z "$TARGET_USER" ] || ! id -u "$TARGET_USER" >/dev/null 2>&1; then
    echo -e "${RED}Error: Could not determine desktop user for Nitro key launcher.${NC}"
    return 1
  fi

  echo -e "${BLUE}The button will launch DAMX for user: ${TARGET_USER}${NC}"
  
  # Check if NitroKeyDetection.sh exists
  if [ ! -f "$NITRO_SCRIPT" ]; then
    echo -e "${RED}Error: NitroKeyDetection.sh not found in $SCRIPT_DIR${NC}"
    return 1
  fi
  
  # Make the script executable
  chmod +x "$NITRO_SCRIPT"
  
  # Copy script to /usr/local/bin
  cp "$NITRO_SCRIPT" /usr/local/bin/
  chmod +x "/usr/local/bin/nitro-key-detection.sh"
  
  # Create systemd service file
  cat > /etc/systemd/system/nitro-key-detection.service << EOF
[Unit]
Description=Nitro/PredatorSense Key Detection Service
After=multi-user.target
After=network.target

[Service]
Type=simple
ExecStart=/usr/local/bin/nitro-key-detection.sh
Restart=always
RestartSec=10
StandardOutput=journal
StandardError=journal
User=root
Environment=DAMX_TARGET_USER=${TARGET_USER}

[Install]
WantedBy=multi-user.target
EOF

  # Reload systemd, enable and start the service
  systemctl daemon-reload
  systemctl enable nitro-key-detection.service
  systemctl start nitro-key-detection.service
  
  # Check if service is running
  if systemctl is-active --quiet nitro-key-detection.service; then
    echo -e "${GREEN}✓ Nitro Key Detection Service installed and running successfully!${NC}"
    echo -e "${GREEN}Service status: $(systemctl status nitro-key-detection.service --no-pager | grep Active)${NC}"
  else
    echo -e "${RED}✗ Service installation failed. Checking logs...${NC}"
    journalctl -u nitro-key-detection.service -n 10 --no-pager
    return 1
  fi
  
  echo -e "${BLUE}Service commands:${NC}"
  echo -e "  Start: systemctl start nitro-key-detection.service"
  echo -e "  Stop:  systemctl stop nitro-key-detection.service"
  echo -e "  Status: systemctl status nitro-key-detection.service"
  echo -e "  Logs:  journalctl -u nitro-key-detection.service -f"
}

# Example of how to call it from your main script
# configure_nitro_button

perform_install() {
  local skip_drivers=$1
  local is_update=$2
  local signing_status

  # Do this before cleanup so a pending MOK enrollment never removes an
  # otherwise working installation.
  if [ "$skip_drivers" = false ]; then
    prepare_secure_boot_signing
    signing_status=$?
    if [ $signing_status -ne 0 ]; then
      if [ $signing_status -eq 2 ]; then
        pause
      fi
      return $signing_status
    fi
  fi

  # If this is an update/reinstall, perform cleanup first
  if [ "$is_update" = true ]; then
    echo -e "${BLUE}Performing cleanup before installation...${NC}"
    comprehensive_cleanup true
    echo ""
  else
    # For fresh installs, still check for legacy installations
    cleanup_legacy_installation
    echo ""
  fi

  # Create main installation directory
  mkdir -p ${INSTALL_DIR}

  # Install components
  if [ "$skip_drivers" = false ]; then
    install_drivers
    DRIVER_RESULT=$?
    if [ $DRIVER_RESULT -ne 0 ]; then
      echo -e "${RED}Driver installation failed; daemon and GUI installation were not attempted.${NC}"
      return $DRIVER_RESULT
    fi
  else
    echo -e "${YELLOW}Skipping driver installation as requested.${NC}"
    DRIVER_RESULT=0
  fi

  install_daemon
  DAEMON_RESULT=$?

  install_gui
  GUI_RESULT=$?

  #Setup NitroButton shortcut
  configure_nitro_button

  # Check if all installations were successful
  if [ $DRIVER_RESULT -eq 0 ] && [ $DAEMON_RESULT -eq 0 ] && [ $GUI_RESULT -eq 0 ]; then
    echo -e "${GREEN}DAMX Suite installation completed successfully!${NC}"
    echo -e "You can now run the GUI using the ${BLUE}DAMX${NC} command or from your application launcher."

    # Show service status
    echo ""
    echo -e "${BLUE}Service Status:${NC}"
    systemctl status ${DAEMON_SERVICE_NAME} --no-pager -l
    pause
    return 0
  else
    echo -e "${RED}Some components failed to install. Please check the errors above.${NC}"
    pause
    return 1
  fi
}

uninstall() {
  echo -e "${YELLOW}Uninstalling DAMX Suite...${NC}"
  comprehensive_cleanup false
  echo -e "${GREEN}DAMX Suite uninstalled successfully!${NC}"
  pause
  return 0
}

# Function to check system compatibility
check_system() {
  echo -e "${BLUE}Checking system compatibility...${NC}"

  # Check if systemd is available
  if ! command -v systemctl &> /dev/null; then
    echo -e "${RED}Error: systemd is required but not found on this system.${NC}"
    return 1
  fi

  # Check if we're on a supported distribution
  if [ -f /etc/os-release ]; then
    . /etc/os-release
    echo "Detected OS: $PRETTY_NAME"
  fi

  echo -e "${GREEN}System compatibility check passed.${NC}"
  return 0
}

main_menu() {
  # Perform initial system check
  if ! check_system; then
    echo -e "${RED}System compatibility check failed. Exiting.${NC}"
    pause
    exit 1
  fi

  while true; do
    print_banner

    echo -e "Please select an option:"
    echo -e "  ${GREEN}1${NC}) Install DAMX Suite (complete)"
    echo -e "  ${GREEN}2${NC}) Install DAMX Suite (without drivers)"
    echo -e "  ${GREEN}3${NC}) Uninstall DAMX Suite"
    echo -e "  ${GREEN}4${NC}) Reinstall/Update DAMX Suite (recommended for upgrades)"
    echo -e "  ${GREEN}5${NC}) Check service status"
    echo -e "  ${GREEN}q${NC}) Quit"
    echo ""

    read -p "Enter your choice [1-5 or q]: " choice

    case $choice in
      1)
        print_banner
        echo -e "${BLUE}Starting complete installation...${NC}"
        perform_install false false
        if [ $? -eq 2 ]; then
          exit 2
        fi
        ;;
      2)
        print_banner
        echo -e "${BLUE}Starting installation without drivers...${NC}"
        perform_install true false
        ;;
      3)
        print_banner
        echo -e "${BLUE}Starting uninstallation...${NC}"
        uninstall
        ;;
      4)
        print_banner
        echo -e "${BLUE}Starting reinstallation/update...${NC}"
        echo -e "${YELLOW}This will completely remove the existing installation before installing the new version.${NC}"
        perform_install false true
        if [ $? -eq 2 ]; then
          exit 2
        fi
        ;;
      5)
        print_banner
        echo -e "${BLUE}Checking DAMX service status...${NC}"
        echo ""
        if systemctl list-unit-files | grep -q ${DAEMON_SERVICE_NAME}; then
          systemctl status ${DAEMON_SERVICE_NAME} --no-pager -l
        else
          echo -e "${YELLOW}DAMX service not found. The suite may not be installed.${NC}"
        fi
        echo ""
        pause
        ;;
      q|Q)
        echo -e "${BLUE}Exiting installer. Goodbye!${NC}"
        exit 0
        ;;
      *)
        echo -e "${RED}Invalid option. Please try again.${NC}"
        sleep 2
        ;;
    esac
  done
}

usage() {
  cat << EOF
DAMX Suite Installer v${SCRIPT_VERSION}

Usage: sudo ./scripts/local-setup.sh [option]

  --install             Install driver, daemon and GUI
  --install-no-drivers  Install daemon and GUI only (keep the loaded module)
  --update              Reinstall/update, preserving the daemon config
  --uninstall           Uninstall DAMX and restore acer_wmi
  --status              Show the daemon service status
  --yes, -y             Do not pause or prompt
  --help, -h            Show this help

Without options the interactive menu is shown.
EOF
}

AUTO_ACTION=""
for arg in "$@"; do
  case "$arg" in
    --install) AUTO_ACTION="install" ;;
    --install-no-drivers) AUTO_ACTION="install-no-drivers" ;;
    --update) AUTO_ACTION="update" ;;
    --uninstall) AUTO_ACTION="uninstall" ;;
    --status) AUTO_ACTION="status" ;;
    --yes|-y) ASSUME_YES=true ;;
    --help|-h) usage; exit 0 ;;
    *) echo -e "${RED}Opción desconocida: ${arg}${NC}"; usage; exit 1 ;;
  esac
done

# Check and elevate privileges if needed
check_root "$@"

if [ -n "$AUTO_ACTION" ]; then
  check_system || exit 1
fi

# Start the installer
case "$AUTO_ACTION" in
  install)
    perform_install false false
    exit $?
    ;;
  install-no-drivers)
    perform_install true false
    exit $?
    ;;
  update)
    perform_install false true
    exit $?
    ;;
  uninstall)
    uninstall
    exit $?
    ;;
  status)
    if systemctl list-unit-files | grep -q ${DAEMON_SERVICE_NAME}; then
      systemctl status ${DAEMON_SERVICE_NAME} --no-pager -l
    else
      echo -e "${YELLOW}DAMX service not found.${NC}"
    fi
    if command -v dkms &> /dev/null; then
      echo ""
      echo -e "${BLUE}DKMS status:${NC}"
      dkms status linuwu_sense 2>/dev/null || true
    fi
    exit 0
    ;;
  *)
    main_menu
    exit 0
    ;;
esac
