#!/bin/bash
# REQUIRED: the three object-detection services must be active AND stable
# (continuously active for STABLE seconds) within TIMEOUT seconds.
# TIMEOUT is long because the TensorRT engine may need rebuilding (~5 min).
UNITS="object-detection-custom-camera-capture.service
object-detection-custom-inference-tensorrt-jetson.service
object-detection-custom-stream-viewer.service"
TIMEOUT=${GB_SVC_TIMEOUT:-600}
STABLE=${GB_SVC_STABLE:-30}

unit_ok() {
  local u=$1 state now enter
  state=$(systemctl show -p ActiveState --value "$u")
  [ "$state" = "active" ] || return 1
  now=$(awk '{printf "%d", $1*1000000}' /proc/uptime)
  enter=$(systemctl show -p ActiveEnterTimestampMonotonic --value "$u")
  [ -n "$enter" ] && [ $(( (now - enter) / 1000000 )) -ge "$STABLE" ] || return 1
  # container must really be running (Quadlet service can be 'active' briefly before exit)
  local name=${u%.service}
  [ "$(podman inspect -f '{{.State.Running}}' "$name" 2>/dev/null)" = "true" ]
}

end=$((SECONDS + TIMEOUT))
while [ $SECONDS -lt $end ]; do
  bad=""
  for u in $UNITS; do unit_ok "$u" || bad="$bad $u"; done
  if [ -z "$bad" ]; then echo "OK: all services active and stable >= ${STABLE}s"; exit 0; fi
  sleep 5
done
echo "FAIL: not active/stable after ${TIMEOUT}s:$bad"
for u in $bad; do systemctl status "$u" --no-pager -n 15; done
exit 1