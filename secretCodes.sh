#!/bin/bash

# -----------------------------------------------------------
# Android Secret Dialer Code Extraction Tool
# Supports: --csv | --json | --quiet | -wireless [HOST:PORT]
# -----------------------------------------------------------

# ---------------- Defaults ----------------
EXPORT_MODE="text"   # text | csv | json
QUIET=0
WIRELESS=0
WIRELESS_ENDPOINT=""

# ---------------- Colors ----------------
RED='\033[1;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[1;36m'
WHITE='\033[1;37m'
RESET='\033[0m'

# ---------------- Banner (Help) ----------------
banner() {
    color_code=$GREEN

    echo -e "${color_code}"
    cat << "EOF"
 ⠀⠀⠀⠀⢀⣀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⣀⡀⠀⠀⠀⠀
 ⠀⠀⠀⠀⠀⠙⢷⣤⣤⣴⣶⣶⣦⣤⣤⡾⠋⠀⠀⠀⠀⠀
 ⠀⠀⠀⠀⠀⣴⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣦⠀⠀⠀⠀⠀
 ⠀⠀⠀⠀⣼⣿⣿⣉⣹⣿⣿⣿⣿⣏⣉⣿⣿⣧⠀⠀⠀⠀
 ⠀⠀⠀⢸⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⡇⠀⠀⠀
 ⣠⣄⠀⢠⣤⣤⣤⣤⣤⣤⣤⣤⣤⣤⣤⣤⣤⣤⡄⠀⣠⣄
 ⣿⣿⡇⢸⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⡇⢸⣿⣿
 ⣿⣿⡇⢸ Secret Codes ⡇⢸⣿⣿
 ⣿⣿⡇⢸⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⡇⢸⣿⣿
 ⣿⣿⡇⢸⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⡇⢸⣿⣿
 ⠻⠟⠁⢸⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⣿⡇⠈⠻⠟
 ⠀⠀⠀⠀⠉⠉⣿⣿⣿⡏⠉⠉⢹⣿⣿⣿⠉⠉⠀⠀⠀⠀
 ⠀⠀⠀⠀⠀⠀⣿⣿⣿⡇⠀⠀⢸⣿⣿⣿⠀⠀⠀⠀⠀⠀
 ⠀⠀⠀⠀⠀⠀⣿⣿⣿⡇⠀⠀⢸⣿⣿⣿⠀⠀⠀⠀⠀⠀
 ⠀⠀⠀⠀⠀⠀⠈⠉⠉⠀⠀⠀⠀⠉⠉⠁⠀
EOF
    echo -e "${RESET}"
}

# ---------------- Help Menu ----------------
show_help() {
    banner
    echo -e "${WHITE}
Usage:
  $(basename "$0") [OPTIONS]

Options:
  --csv        Export results to CSV format
  --json       Export results to JSON format
  --quiet      Suppress console output (log file only)
  -wireless, --wireless [HOST:PORT]
               Use an authorized wireless ADB device.
               Optionally connect to a specific host and debugging port.
  --help       Show this help menu and exit

Examples:
  $(basename "$0") --csv
  $(basename "$0") --json --quiet
  $(basename "$0") -wireless
  $(basename "$0") -wireless 192.168.1.50:37123 --csv${RESET}"
}

# ---------------- Parse Args ----------------
while [ "$#" -gt 0 ]; do
    case "$1" in
        --csv)      EXPORT_MODE="csv" ;;
        --json)     EXPORT_MODE="json" ;;
        --quiet)    QUIET=1 ;;
        -wireless|--wireless)
            WIRELESS=1
            if [ "$#" -gt 1 ] && [[ "$2" != -* ]]; then
                WIRELESS_ENDPOINT="$2"
                shift
            fi
            ;;
        --help)
            show_help
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            echo "Use --help for usage information"
            exit 1
            ;;
    esac
    shift
done

# ---------------- Trap Ctrl-C ----------------
trap 'echo -e "\n${WHITE}Interrupted by user${RESET}"; exit 1' INT

# ---------------- Pre-flight Checks ----------------
command -v adb >/dev/null 2>&1 || {
    echo -e "${RED}ADB not found in PATH${RESET}"
    exit 1
}

# Pairing must be completed separately on Android 11+ before connecting.
if [ -n "$WIRELESS_ENDPOINT" ]; then
    if ! [[ "$WIRELESS_ENDPOINT" =~ ^([[:alnum:]][[:alnum:]_.-]*|\[[[:alnum:]:.%_-]+\]):[0-9]{1,5}$ ]]; then
        echo -e "${RED}Invalid wireless endpoint. Use HOST:PORT (or [IPv6]:PORT).${RESET}" >&2
        exit 1
    fi
    if ! connect_result=$(adb connect "$WIRELESS_ENDPOINT" 2>&1); then
        echo -e "${RED}Wireless ADB connection failed: $connect_result${RESET}" >&2
        exit 1
    fi
fi

# Select authorized, online devices. Wireless transports use a host:port
# serial or an Android wireless-debugging mDNS service name.
if ! device_list=$(adb devices); then
    echo -e "${RED}Unable to list ADB devices.${RESET}" >&2
    exit 1
fi

devices=()
while read -r serial state _; do
    state=${state%$'\r'}
    [ "$state" = "device" ] || continue
    if [ "$WIRELESS" -eq 1 ]; then
        if [ -n "$WIRELESS_ENDPOINT" ]; then
            [ "$serial" = "$WIRELESS_ENDPOINT" ] || continue
        elif ! [[ "$serial" =~ :[0-9]+$ || "$serial" == *._adb-tls-connect._tcp || "$serial" == *._adb-tls-connect._tcp. ]]; then
            continue
        fi
    fi
    devices+=("$serial")
done <<< "$device_list"

if [ "$WIRELESS" -eq 1 ] && [ "${#devices[@]}" -ne 1 ]; then
    echo -e "${RED}Expected exactly one authorized wireless ADB device, found: ${#devices[@]}${RESET}" >&2
    if [ -n "$WIRELESS_ENDPOINT" ]; then
        echo "$connect_result" >&2
    fi
    echo "Enable Wireless debugging, pair if required, and connect using -wireless HOST:PORT." >&2
    adb devices -l >&2
    exit 1
elif [ "${#devices[@]}" -ne 1 ]; then
    echo -e "${RED}Expected exactly one connected device, found: ${#devices[@]}${RESET}" >&2
    exit 1
fi

ADB_SERIAL="${devices[0]}"

# Pin every device command to the selected target, even with USB attached.
adb_target() {
    adb -s "$ADB_SERIAL" "$@"
}

# ---------------- Timestamp & Output ----------------
timestamp=$(date +'%Y-%m-%d_%H-%M-%S')
case "$EXPORT_MODE" in
    csv)  output_file="Secret_Codes_${timestamp}.csv" ;;
    json) output_file="Secret_Codes_${timestamp}.json" ;;
    *)    output_file="Secret_Codes_${timestamp}.txt" ;;
esac

# ---------------- Device Info ----------------
man=$(adb_target shell getprop ro.product.manufacturer 2>/dev/null)
model=$(adb_target shell getprop ro.product.model 2>/dev/null)
os_ver=$(adb_target shell getprop ro.build.version.release 2>/dev/null)

# ---------------- Banner ----------------
show_banner() {
    [ "$QUIET" -eq 1 ] && return
    echo -e "${WHITE}============================================================${RESET}"
    echo -e "${CYAN}      ANDROID SECRET DIALER CODE EXTRACTION TOOL${RESET}"
    echo -e "${WHITE}============================================================${RESET}"
    echo -e "${WHITE} Manufacturer: ${CYAN}${man}${RESET}"
    echo -e "${WHITE} Model:        ${CYAN}${model}${RESET}"
    echo -e "${WHITE} OS Version:   ${CYAN}${os_ver}${RESET}"
    echo -e "${WHITE} ADB Device:   ${CYAN}${ADB_SERIAL}${RESET}"
    echo -e "${WHITE} Output File:  ${CYAN}${output_file}${RESET}"
    echo -e "${WHITE} Mode:         ${CYAN}${EXPORT_MODE}${RESET}"
    echo -e "${WHITE}============================================================${RESET}"
    echo
}

# ---------------- Initialize Output ----------------
init_output() {
    case "$EXPORT_MODE" in
        csv)
            echo "manufacturer,model,os_version,package,secret_code" > "$output_file"
            ;;
        json)
            cat > "$output_file" <<EOF
{
  "manufacturer": "$(echo "$man" | sed 's/"/\\"/g')",
  "model": "$(echo "$model" | sed 's/"/\\"/g')",
  "os_version": "$(echo "$os_ver" | sed 's/"/\\"/g')",
  "generated_at": "$timestamp",
  "results": [
EOF
            ;;
        *)
            : > "$output_file"
            ;;
    esac
}

# ---------------- Finalize JSON ----------------
finalize_json() {
    [ "$EXPORT_MODE" != "json" ] && return
    # Remove trailing comma if present
    sed -i '$ s/,$//' "$output_file"
    echo "  ]" >> "$output_file"
    echo "}" >> "$output_file"
}

# ---------------- Secret Code Dump ----------------
android_secret_code_dump() {

    package_name_trim=$(adb_target shell 'pm list packages -s -f' \
        | awk -F 'package:' '{print $2}' \
        | awk -F '=' '{print $2}')

    for pkg in ${package_name_trim}; do

        # Show package name in white if not in QUIET mode
        [ "$QUIET" -eq 0 ] && echo -e "${WHITE}${pkg}${RESET}"

        # Write package name to output file if text export mode
        [ "$EXPORT_MODE" = "text" ] && echo "$pkg" >> "$output_file"

        # Extract secret codes using original reliable method
        codes=$(adb_target shell pm dump "$pkg" 2>/dev/null \
            | grep -E 'Scheme: "android_secret_code"|Authority: "[0-9].*"|Authority: "[A-Z].*"' \
            | awk -F '"' '/Authority:/ {print $2}' \
            | sort -u)

        # Skip packages with no codes
        [ -z "$codes" ] && continue

        # Process each found code
        while read -r code; do
            case "$EXPORT_MODE" in
                csv)
                    echo "\"$man\",\"$model\",\"$os_ver\",\"$pkg\",\"$code\"" >> "$output_file"
                    ;;
                json)
                    cat >> "$output_file" <<EOF
{
  "package": "$(echo "$pkg" | sed 's/"/\\"/g')",
  "secret_code": "$(echo "$code" | sed 's/"/\\"/g')"
},
EOF
                    ;;
                text|*)
                    [ "$QUIET" -eq 0 ] && echo -e "  ${GREEN}${code}${RESET}"
                    echo "  $code" >> "$output_file"
                    ;;
            esac
        done <<< "$codes"

        # Add a blank line between packages in text mode
        [ "$EXPORT_MODE" = "text" ] && echo >> "$output_file"
    done
}

# ---------------- Run ----------------
show_banner
init_output

[ "$QUIET" -eq 0 ] && echo -e "${WHITE}Extracting Android secret dialer codes...${RESET}"
android_secret_code_dump
finalize_json

[ "$QUIET" -eq 0 ] && echo
[ "$QUIET" -eq 0 ] && echo -e "${GREEN}✔ Output written to: ${CYAN}${output_file}${RESET}"

exit 0
