#!/bin/sh
# /usr/sbin/wifi-watchdog.sh
# 1-minute automated Wi-Fi radio broadcasting & health watchdog

restart_needed=0
reason=""

# 1. Check if hostapd daemon is running
if ! pidof hostapd >/dev/null 2>&1; then
    restart_needed=1
    reason="hostapd daemon dead"
fi

# 2. Check netifd status for setup failure or unexpected down state
if [ $restart_needed -eq 0 ]; then
    st=$(wifi status 2>/dev/null)
    if echo "$st" | grep -q '"retry_setup_failed": true'; then
        restart_needed=1
        reason="retry_setup_failed"
    elif echo "$st" | grep -q '"up": false'; then
        if ! echo "$st" | grep -q '"disabled": true'; then
            restart_needed=1
            reason="radio up is false"
        fi
    fi
fi

# 3. Check if wireless interface(s) are actively in Master mode with our SSID
if [ $restart_needed -eq 0 ]; then
    for iface in wlan0 wlan1; do
        if [ -d "/sys/class/net/$iface" ]; then
            info=$(iwinfo "$iface" info 2>/dev/null)
            if ! echo "$info" | grep -q "Mode: Master"; then
                restart_needed=1
                reason="$iface not in Master mode"
                break
            fi
            if ! echo "$info" | grep -q "FAMILIA HENRIQUES 2"; then
                restart_needed=1
                reason="$iface wrong or missing ESSID"
                break
            fi
        fi
    done
fi

# 4. If any error was detected, restart Wi-Fi and re-apply neighbor reports
if [ $restart_needed -eq 1 ]; then
    logger -t wifi-watchdog "ALERT: Wi-Fi broadcasting failure ($reason). Restarting Wi-Fi now..."
    wifi reload 2>/dev/null || wifi 2>/dev/null || /sbin/wifi up
    sleep 3
    if [ -x /usr/sbin/set-rrm-neighbors.sh ]; then
        /usr/sbin/set-rrm-neighbors.sh >/dev/null 2>&1 &
    fi
    logger -t wifi-watchdog "SUCCESS: Wi-Fi restarted and neighbor reports refreshed."
fi

# 5. Ensure 802.11k neighbor reports are always populated
if [ $restart_needed -eq 0 ] && [ -x /usr/sbin/set-rrm-neighbors.sh ]; then
    if ! ubus call hostapd.wlan0 rrm_nr_list 2>/dev/null | grep -q "FAMILIA HENRIQUES 2"; then
        /usr/sbin/set-rrm-neighbors.sh >/dev/null 2>&1
        logger -t wifi-watchdog "RESTORED: 802.11k neighbor reports were empty; re-applied."
    fi
fi

exit 0
