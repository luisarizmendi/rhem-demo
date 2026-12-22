#!/bin/bash
# REQUIRED: required object-detection services must be active AND stable
# (continuously active for STABLE seconds) within TIMEOUT seconds.
# TensorRT inference is checked only when NVIDIA CDI devices exist.

UNITS="
object-detection-custom-camera-capture.service
object-detection-custom-stream-viewer.service
"

# nvidia-ctk cdi list normally prints one entry per available CDI device.
# An empty result, or a command failure, means CDI is not usable yet.
CDI_DEVICES=$(nvidia-ctk cdi list 2>/dev/null | sed '/^[[:space:]]*$/d')

if [ -n "$CDI_DEVICES" ]; then
  echo "NVIDIA CDI devices found; checking TensorRT inference service too:"
  echo "$CDI_DEVICES"

  UNITS="$UNITS
object-detection-custom-inference-tensorrt-jetson.service"
else
  echo "No NVIDIA CDI devices found; skipping TensorRT inference service check."
fi

TIMEOUT=${GB_SVC_TIMEOUT:-600}
STABLE=${GB_SVC_STABLE:-30}

unit_ok() {
  local u=$1 state now enter name

  state=$(systemctl show -p ActiveState --value "$u")
  [ "$state" = "active" ] || return 1

  now=$(awk '{printf "%d", $1 * 1000000}' /proc/uptime)
  enter=$(systemctl show -p ActiveEnterTimestampMonotonic --value "$u")
  [ -n "$enter" ] &&
    [ $(((now - enter) / 1000000)) -ge "$STABLE" ] || return 1

  # A Quadlet service can briefly be active even if its container exited.
  name=${u%.service}
  [ "$(podman inspect -f '{{.State.Running}}' "$name" 2>/dev/null)" = "true" ]
}

end=$((SECONDS + TIMEOUT))

while [ "$SECONDS" -lt "$end" ]; do
  bad=""

  for u in $UNITS; do
    unit_ok "$u" || bad="$bad $u"
  done

  if [ -z "$bad" ]; then
    echo "OK: all selected services active and stable >= ${STABLE}s"
    exit 0
  fi

  sleep 5
done

echo "FAIL: not active/stable after ${TIMEOUT}s:$bad"

for u in $bad; do
  systemctl status "$u" --no-pager -n 15
done

exit 1