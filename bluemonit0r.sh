#!/usr/bin/env bash
# bt_scan_pretty.sh
# Scan for Bluetooth devices (no connecting), collect info, display color-coded categorized list.
# Requires: bluetoothctl, timeout (coreutils)
# Usage: ./bt_scan_pretty.sh [scan_seconds]
# Example: ./bt_scan_pretty.sh 10

set -euo pipefail

# ---- Config ----
SCAN_SECONDS="${1:-8}"      # default scan duration
TMP_DIR=$(mktemp -d)
SCAN_OUT="$TMP_DIR/scan_output.txt"
TIMEOUT_CMD=$(command -v timeout || true)
BTCTL_CMD=$(command -v bluetoothctl || true)

# Colors (ANSI)
RESET="\e[0m"
BOLD="\e[1m"
# Category colors
C_GENERAL="\e[38;5;75m"     # blue-ish
C_CONN="\e[38;5;214m"      # orange-ish
C_ADV="\e[38;5;141m"       # purple-ish
C_SERV="\e[38;5;120m"      # green-ish
C_HDR="\e[1;37;44m"        # white on blue header-like
C_WARN="\e[38;5;196m"      # red-ish

# Clean up on exit
cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

# Check prerequisites
if [[ -z "$BTCTL_CMD" ]]; then
  echo -e "${C_WARN}Error:${RESET} bluetoothctl not found. Install bluez (provides bluetoothctl) and try again."
  exit 2
fi

if [[ -z "$TIMEOUT_CMD" ]]; then
  echo -e "${C_WARN}Warning:${RESET} timeout command not found; scan will run but may not stop automatically."
fi

# Require privileges for scanning on many systems
if ! id -u >/dev/null 2>&1; then
  :
fi

# Attempt a quick permission check by running a harmless bluetoothctl command
if ! "$BTCTL_CMD" show >/dev/null 2>&1; then
  echo -e "${C_WARN}Notice:${RESET} bluetoothctl couldn't access the controller. Try running with sudo: ${BOLD}sudo $0${RESET}"
  echo
fi

echo -e "${C_HDR} Bluetooth Scanner (no connections) ${RESET}"
echo -e "Scanning for nearby Bluetooth devices for ${BOLD}${SCAN_SECONDS}s${RESET}..."
echo

# Start scanning and capture output
# Use timeout if available to auto-stop
if [[ -n "$TIMEOUT_CMD" ]]; then
  # We run bluetoothctl in interactive mode and send "scan on" then wait and "scan off".
  # Write the bluetoothctl output to $SCAN_OUT
  {
    # open a bluetoothctl session
    # The heredoc ensures we run "scan on", then sleep for SCAN_SECONDS, then "scan off" and "exit"
    "$BTCTL_CMD" <<-EOF
	scan on
	# wait handled by timeout wrapper
	EOF
  } > "$SCAN_OUT" 2>&1 &
  BT_PID=$!

  # Let the timeout wrapper manage duration by killing bluetoothctl after SCAN_SECONDS
  if [[ -n "$TIMEOUT_CMD" ]]; then
    sleep "$SCAN_SECONDS"
    # Turn scanning off (best-effort), then kill background bluetoothctl if still running
    # We call bluetoothctl to turn scan off (this spawns another short process)
    printf "scan off\n" | "$BTCTL_CMD" >/dev/null 2>&1 || true
    # Try to kill the background session gracefully
    kill "$BT_PID" 2>/dev/null || true
    sleep 0.2
  fi
else
  # No timeout available — run scan on a subshell and sleep
  "$BTCTL_CMD" > "$SCAN_OUT" 2>&1 &
  BT_PID=$!
  printf "scan on\n" | "$BTCTL_CMD" >/dev/null 2>&1 || true
  sleep "$SCAN_SECONDS"
  printf "scan off\n" | "$BTCTL_CMD" >/dev/null 2>&1 || true
  kill "$BT_PID" 2>/dev/null || true
fi

# We may have launched multiple bluetoothctl instances; to be safe give the system a moment
sleep 0.2

# Parse device lines from scan output.
# bluetoothctl prints lines like:
# [NEW] Device AA:BB:CC:DD:EE:FF DeviceName
# or
# Device AA:BB:CC:DD:EE:FF DeviceName
# We'll grep for "Device " patterns and deduplicate by MAC
mapfile -t DEVICE_LINES < <(grep -Eo '([0-9A-F]{2}:){5}[0-9A-F]{2}[^[:cntrl:]]*' "$SCAN_OUT" 2>/dev/null || true)

declare -A DEVICES_SEEN
DEV_ORDER=()

for line in "${DEVICE_LINES[@]}"; do
  # Extract MAC and name (if any)
  mac=$(echo "$line" | grep -Eo '([0-9A-F]{2}:){5}[0-9A-F]{2}')
  name=$(echo "$line" | sed -E "s/.*$mac[[:space:]]*//" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  # Some lines may be empty name; we'll fetch a name later from info if needed
  if [[ -z "${DEVICES_SEEN[$mac]:-}" ]]; then
    DEVICES_SEEN[$mac]="$name"
    DEV_ORDER+=("$mac")
  fi
done

# If scan_output produced nothing, we can also call 'bluetoothctl devices' to get cached/known devices discovered during scan session
if [[ ${#DEV_ORDER[@]} -eq 0 ]]; then
  while IFS= read -r line; do
    mac=$(echo "$line" | awk '{print $2}')
    name=$(echo "$line" | cut -d' ' -f3-)
    if [[ -n "$mac" && -z "${DEVICES_SEEN[$mac]:-}" ]]; then
      DEVICES_SEEN[$mac]="$name"
      DEV_ORDER+=("$mac")
    fi
  done < <("$BTCTL_CMD" devices 2>/dev/null || true)
fi

if [[ ${#DEV_ORDER[@]} -eq 0 ]]; then
  echo -e "${C_WARN}No Bluetooth devices discovered.${RESET}"
  exit 0
fi

# Function: get info for MAC using bluetoothctl info
get_info_for() {
  local mac="$1"
  # Use bluetoothctl info <mac> — wrap in timeout for safety
  local raw
  raw=$("$BTCTL_CMD" info "$mac" 2>/dev/null || true)
  echo "$raw"
}

# Helper: print category header
print_header() {
  local title="$1"
  printf "%b\n" "${C_HDR}${BOLD} ${title} ${RESET}"
}

# For each device, collect info and display nicely
for mac in "${DEV_ORDER[@]}"; do
  info_raw=$(get_info_for "$mac")
  # bluetoothctl info output lines look like:
  # Device AA:BB:... (with fields indented)
  # Name: DeviceName
  # Alias: ...
  # Class: 0x...
  # Icon: ...
  # Paired: yes/no
  # Trusted: yes/no
  # Blocked: yes/no
  # Connected: yes/no
  # LegacyPairing: yes/no
  # ManufacturerData: 0xXXXX ...
  # RSSI: -45
  # TxPower: 0
  # UUID: ...
  #
  # We'll extract a selection of these fields.
  name=$(echo "$info_raw" | awk -F': ' '/^\s*Name: /{print substr($0, index($0,$2)) ; exit}' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  alias=$(echo "$info_raw" | awk -F': ' '/^\s*Alias: /{print substr($0, index($0,$2)); exit}' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  class=$(echo "$info_raw" | awk -F': ' '/^\s*Class: /{print $2; exit}' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  paired=$(echo "$info_raw" | awk -F': ' '/^\s*Paired: /{print $2; exit}' | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  trusted=$(echo "$info_raw" | awk -F': ' '/^\s*Trusted: /{print $2; exit}' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  connected=$(echo "$info_raw" | awk -F': ' '/^\s*Connected: /{print $2; exit}' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  blocked=$(echo "$info_raw" | awk -F': ' '/^\s*Blocked: /{print $2; exit}' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  legacy=$(echo "$info_raw" | awk -F': ' '/^\s*LegacyPairing: /{print $2; exit}' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  manu=$(echo "$info_raw" | awk '/ManufacturerData:/{flag=1; print; next} /^\s*UUID:/{flag=0} flag' | sed 's/^[[:space:]]*//')
  # simpler single-line ManufacturerData
  manu_line=$(echo "$info_raw" | awk -F': ' '/^\s*ManufacturerData: /{print substr($0, index($0,$2)); exit}' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  rssi=$(echo "$info_raw" | awk -F': ' '/^\s*RSSI: /{print $2; exit}' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  txp=$(echo "$info_raw" | awk -F': ' '/^\s*TxPower: /{print $2; exit}' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')

  # Collect UUIDs (services) - could be multiple lines
  uuids=$(echo "$info_raw" | awk -F': ' '/^\s*UUID: /{ print substr($0, index($0,$2)) }' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | tr '\n' '|' )
  # Format UUIDs nicely; if empty, mark none
  if [[ -z "$uuids" ]]; then
    uuids="(none)"
  else
    uuids=$(echo "$uuids" | sed 's/|$//; s/|/\n    - /g')
    uuids="    - ${uuids}"
  fi

  # If name empty, fallback to earlier DEVICE_SEEN
  if [[ -z "$name" ]]; then
    name="${DEVICES_SEEN[$mac]:-(unknown)}"
  fi

  # Print device block
  echo -e "${BOLD}${C_GENERAL}Device: ${mac}${RESET}"
  # CATEGORY: General
  echo -e "${C_GENERAL}${BOLD}  General:${RESET}"
  printf "    Name: %s\n" "${name:-(unknown)}"
  [[ -n "$alias" ]] && printf "    Alias: %s\n" "$alias"
  [[ -n "$class" ]] && printf "    Class: %s\n" "$class"

  # CATEGORY: Connection / Trust
  echo -e "${C_CONN}${BOLD}  Connection / Trust:${RESET}"
  printf "    Paired: %s\n" "${paired:-no}"
  printf "    Trusted: %s\n" "${trusted:-no}"
  printf "    Connected: %s\n" "${connected:-no}"
  [[ -n "$blocked" ]] && printf "    Blocked: %s\n" "$blocked"
  [[ -n "$legacy" ]] && printf "    LegacyPairing: %s\n" "$legacy"

  # CATEGORY: Advertising / Radio
  echo -e "${C_ADV}${BOLD}  Radio / Advertising:${RESET}"
  printf "    RSSI: %s\n" "${rssi:-(unknown)}"
  [[ -n "$txp" ]] && printf "    TxPower: %s\n" "$txp"
  if [[ -n "$manu_line" ]]; then
    printf "    ManufacturerData: %s\n" "$manu_line"
  elif [[ -n "$manu" ]]; then
    printf "    ManufacturerData:\n"
    echo "$manu" | sed 's/^/      /'
  fi

  # CATEGORY: Services / UUIDs
  echo -e "${C_SERV}${BOLD}  Services (UUIDs):${RESET}"
  printf "%b\n" "$uuids"

  # Separator
  echo -e "${RESET}------------------------------------------------------------"
done

# End
echo -e "${BOLD}Done.${RESET}"
