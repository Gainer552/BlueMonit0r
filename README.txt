                 BlueMonit0r


DESCRIPTION
BlueMonit0r is a Bash-based Bluetooth monitoring tool designed to scan for nearby
Bluetooth devices without initiating any connections.

The script leverages the BlueZ "bluetoothctl" utility
to detect and retrieve information about nearby
Bluetooth Classic (BR/EDR) and Bluetooth Low Energy
(LE) devices. It presents all discovered devices in
a color-coded, categorized, and human-readable list.

This project was inspired by network observability tools — combining sleek
terminal visuals with practical wireless insight.

FEATURES
• Scans for discoverable Bluetooth devices.
• Works with both Classic and Low Energy devices
  (depending on adapter and BlueZ support).
• Displays detailed categorized information:
    - Device MAC address
    - Name and Alias
    - Class and Icon (if available)
    - Paired / Trusted / Connected status
    - RSSI and TxPower (signal details)
    - ManufacturerData and UUIDs (services)
• Uses ANSI color formatting for readability.
• Does not connect to, pair with, or modify any
  devices — passive discovery only.

USAGE
Run the script from a terminal:

    sudo ./bluemonit0r.sh [scan_duration_seconds]

Example:

    sudo ./bluemonit0r.sh 10

This command runs a 10-second scan for nearby devices
and prints detailed, color-coded output for each one.

REQUIREMENTS
• Linux system with BlueZ installed.
• Utilities required:
    - bluetoothctl
    - timeout (coreutils)
• Sudo/root privileges (recommended) for scanning.
• A functional Bluetooth adapter (hci0) enabled.

HOW IT WORKS
1. The script starts a timed Bluetooth scan using:
       bluetoothctl scan on
2. It records all visible devices broadcasting
   advertisements or discovery beacons.
3. Each discovered MAC address is queried using:
       bluetoothctl info <MAC>
4. The results are parsed, categorized, and printed
   in a visually structured format.

No connection attempts, pairing, or intrusive actions
are ever performed — it is entirely passive.

KNOWN LIMITATIONS
• Only detects devices that are discoverable or
  advertising during the scan window.
• Non-discoverable or powered-down devices will not
  appear.
• Some BLE devices rotate MAC addresses for privacy.
• Short scan durations may miss intermittent devices.

TROUBLESHOOTING
If no devices appear:
    - Run as root or with sudo.
    - Ensure your Bluetooth adapter is active:
        sudo rfkill unblock bluetooth
        sudo hciconfig hci0 up
    - Increase scan time (e.g., 30 seconds).
    - Restart the Bluetooth service if needed:
        sudo systemctl restart bluetooth

EXAMPLE OUTPUT
    Device: 78:AB:BB:12:3C:EF
      General:
        Name: Galaxy Buds2
        Alias: Galaxy Buds2
        Class: 0x00240404
      Connection / Trust:
        Paired: no
        Trusted: no
        Connected: no
      Radio / Advertising:
        RSSI: -56
        TxPower: 0
        ManufacturerData: 0x0075 ...
      Services (UUIDs):
        - 0000180f-0000-1000-8000-00805f9b34fb
    Done.

LEGAL DISCLAIMER
This software is provided for educational and
research purposes only. BlueMonit0r performs passive
Bluetooth scanning using publicly broadcast device
information. Users are solely responsible for ensuring
that their use of this software complies with all
applicable local, national, and international laws.

The author assumes no liability for misuse, damage,
data loss, or legal consequences resulting from use
of this tool. By using BlueMonit0r, you acknowledge
and accept these terms.