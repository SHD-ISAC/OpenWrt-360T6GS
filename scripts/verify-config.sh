#!/usr/bin/env bash
set -euo pipefail

MODE="config"
if [[ "${1:-}" == "--seed" ]]; then
  MODE="seed"
  shift
fi

CONFIG_FILE="${1:-.config}"

if [[ ! -f "$CONFIG_FILE" ]]; then
  echo "ERROR: OpenWrt config file not found: $CONFIG_FILE" >&2
  exit 1
fi

errors=0

require_y() {
  local sym="$1"
  if ! grep -qxF "${sym}=y" "$CONFIG_FILE"; then
    echo "FAIL: Expected ${sym}=y in ${CONFIG_FILE}" >&2
    errors=$((errors + 1))
  fi
}

require_line() {
  local line="$1"
  if ! grep -qxF "$line" "$CONFIG_FILE"; then
    echo "FAIL: Expected ${line} in ${CONFIG_FILE}" >&2
    errors=$((errors + 1))
  fi
}

forbid_enabled() {
  local sym="$1"
  if grep -Eq "^${sym}=(y|m)$" "$CONFIG_FILE"; then
    echo "FAIL: Forbidden symbol ${sym} is enabled in ${CONFIG_FILE}" >&2
    errors=$((errors + 1))
  fi
}

echo "Verifying OpenWrt .config at ${CONFIG_FILE}..."

# 1. Target & single device profile
require_y "CONFIG_TARGET_ramips"
require_y "CONFIG_TARGET_ramips_mt7621"
require_y "CONFIG_TARGET_ramips_mt7621_DEVICE_qihoo_360t6gs"
forbid_enabled "CONFIG_TARGET_MULTI_PROFILE"

# 2. Image types (initramfs + squashfs)
require_y "CONFIG_TARGET_ROOTFS_INITRAMFS"
require_y "CONFIG_TARGET_ROOTFS_SQUASHFS"

# 3. Open-source mt76 driver & firmware
require_y "CONFIG_PACKAGE_kmod-mt7915e"
require_y "CONFIG_PACKAGE_kmod-mt7915-firmware"

# 4. Full wpad-mbedtls (802.11k/v/r + WPA3-SAE) and no slim/conflicting wpad variants
require_y "CONFIG_PACKAGE_wpad-mbedtls"
for variant in \
  CONFIG_PACKAGE_wpad \
  CONFIG_PACKAGE_wpad-basic \
  CONFIG_PACKAGE_wpad-basic-mbedtls \
  CONFIG_PACKAGE_wpad-basic-openssl \
  CONFIG_PACKAGE_wpad-basic-wolfssl \
  CONFIG_PACKAGE_wpad-mini \
  CONFIG_PACKAGE_wpad-mesh-mbedtls \
  CONFIG_PACKAGE_wpad-mesh-openssl \
  CONFIG_PACKAGE_wpad-mesh-wolfssl \
  CONFIG_PACKAGE_wpad-openssl \
  CONFIG_PACKAGE_wpad-wolfssl; do
  forbid_enabled "$variant"
done

# 5. Roaming, LuCI, IPv6, and required packages
require_y "CONFIG_PACKAGE_usteer"
require_y "CONFIG_PACKAGE_luci-app-usteer"
require_y "CONFIG_LUCI_LANG_zh_Hans"
require_y "CONFIG_PACKAGE_luci"
require_y "CONFIG_PACKAGE_luci-ssl"
require_y "CONFIG_PACKAGE_luci-i18n-base-zh-cn"
require_y "CONFIG_PACKAGE_luci-i18n-firewall-zh-cn"
require_y "CONFIG_PACKAGE_luci-i18n-usteer-zh-cn"
require_y "CONFIG_IPV6"
require_y "CONFIG_PACKAGE_odhcpd-ipv6only"
require_y "CONFIG_PACKAGE_odhcp6c"
require_y "CONFIG_PACKAGE_luci-proto-ipv6"
require_y "CONFIG_PACKAGE_iw-full"
require_y "CONFIG_PACKAGE_iwinfo"
require_y "CONFIG_PACKAGE_htop"
require_y "CONFIG_PACKAGE_openssh-sftp-server"
require_y "CONFIG_PACKAGE_curl"
require_y "CONFIG_PACKAGE_ca-bundle"

# 6. Optional ccache verification when CI enables use_ccache
if [[ "${EXPECT_CCACHE:-false}" == "true" ]]; then
  require_y "CONFIG_DEVEL"
  require_y "CONFIG_CCACHE"
fi

# 7. Native version branding & build signature (no LuCI/base-files source patches)
require_y "CONFIG_IMAGEOPT"
require_y "CONFIG_VERSIONOPT"
require_line 'CONFIG_VERSION_MANUFACTURER="SHD-ISAC"'
require_line 'CONFIG_VERSION_MANUFACTURER_URL="https://github.com/SHD-ISAC/OpenWrt-360T6GS"'
require_line 'CONFIG_VERSION_HOME_URL="https://github.com/SHD-ISAC/OpenWrt-360T6GS"'
forbid_enabled "CONFIG_VERSION_FILENAMES"
forbid_enabled "CONFIG_VERSION_CODE_FILENAMES"

if [[ "$MODE" != "seed" && "${EXPECT_VERSION_CODE:-true}" == "true" ]]; then
  vc_count="$(grep -c '^CONFIG_VERSION_CODE=' "$CONFIG_FILE" || true)"
  if [[ "$vc_count" -ne 1 ]]; then
    echo "FAIL: Expected exactly 1 CONFIG_VERSION_CODE line in ${CONFIG_FILE}, found ${vc_count}" >&2
    errors=$((errors + 1))
  elif ! grep -Eq '^CONFIG_VERSION_CODE="[^"'\'',\\&]+ / SHD-ISAC-[0-9]{2}\.[0-9]{2}\.[0-9]{2}-[0-9]{2}\.[0-9]{2}\.[0-9]{2}"$' "$CONFIG_FILE"; then
    echo "FAIL: Malformed CONFIG_VERSION_CODE in ${CONFIG_FILE} (expected '<rev> / SHD-ISAC-YY.MM.DD-HH.MM.SS')" >&2
    errors=$((errors + 1))
  fi
fi

# 8. Ensure no proprietary mt_wifi or bloated proxy/storage packages crept in
for unwanted in \
  CONFIG_PACKAGE_kmod-mt_wifi \
  CONFIG_PACKAGE_luci-app-passwall \
  CONFIG_PACKAGE_luci-app-homeproxy \
  CONFIG_PACKAGE_luci-app-openclash \
  CONFIG_PACKAGE_luci-app-samba4 \
  CONFIG_PACKAGE_luci-app-wol \
  CONFIG_PACKAGE_dockerd; do
  forbid_enabled "$unwanted"
done

if (( errors > 0 )); then
  echo "Verification FAILED with ${errors} error(s)." >&2
  exit 1
fi

echo "Verification PASSED: all required Qihoo 360 T6GS options are active."
