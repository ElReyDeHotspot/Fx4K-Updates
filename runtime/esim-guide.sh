#!/bin/sh
# Only non-secret progress survives a reboot. Never store an activation code here.
esim_guide_file=$QM_ROOT/state/esim-guide.json
esim_boot_id() { cat /proc/sys/kernel/random/boot_id; }
esim_guide_read() {
    local value boot
    value=$(cat "$esim_guide_file" 2>/dev/null) || value='{"step":"idle"}'
    boot=$(esim_boot_id)
    printf '%s' "$value" | jq --arg boot "$boot" 'if .step=="reboot" and .boot_id!=$boot then .step="power" else . end'
}
esim_guide_write() {
    mkdir -p "$QM_ROOT/state" || return 1
    jq -n --arg step "$1" --arg boot "$(esim_boot_id)" '{step:$step,boot_id:$boot}' > "$esim_guide_file.new" &&
        chmod 600 "$esim_guide_file.new" && mv "$esim_guide_file.new" "$esim_guide_file"
}
esim_guide_check() {
    local step
    step=$(esim_guide_read | jq -r '.step') || return 1
    case "$step:$1" in unlock:unlock|reboot:guide_reboot|power:power|download:download|download:guide_use_existing|enable:enable|enable:use|apn:apn|finish:guide_finish) return 0;; esac
    return 1
}
