#!/bin/sh
# /usr/sbin/fast-band-steer.sh
# Gentle hysteresis band steering: steers 5 GHz clients to 2.4 GHz only if
# signal stays below -70 dBm for 6 consecutive seconds (3 checks x 2s),
# then applies a 30-second 5 GHz cooldown to prevent ping-ponging.

THRESHOLD=68
REQUIRED_STRIKES=3
BAN_MS=30000
STATE_DIR="/tmp/band-steer-strikes"

mkdir -p "$STATE_DIR"

while true; do
    active_macs=""
    iwinfo wlan1 assoclist 2>/dev/null | grep "dBm" | while read -r mac sig rest; do
        val=${sig#-}
        case "$val" in
            ''|*[!0-9]*) continue ;;
        esac
        safe_mac=$(echo "$mac" | tr ':' '_')
        strike_file="$STATE_DIR/$safe_mac"
        if [ "$val" -gt "$THRESHOLD" ]; then
            strikes=0
            [ -f "$strike_file" ] && strikes=$(cat "$strike_file" 2>/dev/null || echo 0)
            strikes=$((strikes + 1))
            if [ "$strikes" -ge "$REQUIRED_STRIKES" ]; then
                logger -t band-steer "5GHz client $mac stayed weak (${sig}dBm < -${THRESHOLD}dBm for 6s). Steering to 2.4GHz (30s cooldown)..."
                ubus call hostapd.wlan1 del_client "{\"addr\":\"$mac\",\"deauth\":true,\"reason\":5,\"ban_time\":$BAN_MS}"
                rm -f "$strike_file"
            else
                echo "$strikes" > "$strike_file"
            fi
        else
            rm -f "$strike_file"
        fi
    done
    sleep 2
done
