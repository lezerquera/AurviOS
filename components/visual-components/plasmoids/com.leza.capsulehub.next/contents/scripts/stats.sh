#!/bin/bash
# Capsule System stats — una línea KEY=VALUE por stdout. Sin red, sin sudo.
IFACE="${1:-wlan0}"

# CPU (jiffies acumulados para delta en QML).
read -r _ a b c d e f g h i j < /proc/stat
printf 'CPU_T=%s CPU_I=%s\n' "$((a+b+c+d+e+f+g+h+i+j))" "$((d+e))"

# Leer una vez el estado de memoria. Mantener nombres y unidades del consumidor.
MT= MA=
while read -r key value _; do
    case "$key" in
        MemTotal:) MT=$value ;;
        MemAvailable:) MA=$value ;;
    esac
    [[ -n "$MT" && -n "$MA" ]] && break
done </proc/meminfo
printf 'MEM_T=%s MEM_A=%s\n' "$MT" "$MA"

# Las lecturas de una línea no precisan crear un proceso por cada nodo.
read_value() {
    local -n result=$1
    local path=$2 default=$3
    result=$default
    local value
    if { IFS= read -r value < "$path"; } 2>/dev/null; then
        result=$value
    fi
}
read_value GU /sys/class/drm/card1/device/gpu_busy_percent -1
read_value CT /sys/class/hwmon/hwmon2/temp1_input 0
read_value GT /sys/class/hwmon/hwmon1/temp1_input 0
printf 'GPU_U=%s\nCPU_C=%s GPU_C=%s\n' "$GU" "$((CT/1000))" "$((GT/1000))"

# Conservar la semántica de df para el porcentaje de la raíz (incluye su redondeo).
disk=$(df / --output=pcent)
disk=${disk##*$'\n'}
printf 'DISK_P=%s\n' "${disk//[!0-9]/}"

read_value RX "/sys/class/net/$IFACE/statistics/rx_bytes" 0
read_value TX "/sys/class/net/$IFACE/statistics/tx_bytes" 0
printf 'NET_RX=%s NET_TX=%s\n' "$RX" "$TX"
read -r UP _ </proc/uptime
printf 'UP=%s\n' "${UP%%.*}"
