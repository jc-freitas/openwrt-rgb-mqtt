#!/bin/sh
set -eu
ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d)
BROKER=
BRIDGE=
PORT=${SMOKE_MQTT_PORT:-18883}
cleanup() {
    [ -z "$BRIDGE" ] || kill "$BRIDGE" 2>/dev/null || :
    [ -z "$BROKER" ] || kill "$BROKER" 2>/dev/null || :
    [ -z "$BRIDGE" ] || wait "$BRIDGE" 2>/dev/null || :
    [ -z "$BROKER" ] || wait "$BROKER" 2>/dev/null || :
    rm -rf "$TMP"
}
trap cleanup EXIT
trap 'exit 1' INT TERM
mkdir "$TMP/led" "$TMP/bin"
printf 'red green blue\n' > "$TMP/led/multi_index"
printf '10 20 30\n' > "$TMP/led/multi_intensity"
printf '50\n' > "$TMP/led/brightness"
printf '255\n' > "$TMP/led/max_brightness"
printf 'none\n' > "$TMP/led/trigger"
cat > "$TMP/bin/jsonfilter" <<'STUB'
#!/bin/sh
# Only the fixed field selectors used by the bridge are supported.
exec jq -cr "${4#@} // empty" <<EOF_JSON
$2
EOF_JSON
STUB
chmod +x "$TMP/bin/jsonfilter"
cat > "$TMP/config" <<EOF_CONFIG
MQTT_HOST=127.0.0.1
MQTT_PORT=$PORT
MQTT_USERNAME=test
MQTT_PASSWORD=test
MQTT_BASE=smoke/router/rgb
UNIQUE_ID=smoke_router_rgb
RGB_LED=$TMP/led
STATE_FILE=$TMP/state.json
CHANNEL_ORDER=grb
EOF_CONFIG
printf 'listener %s 127.0.0.1\nallow_anonymous true\npersistence false\n' "$PORT" > "$TMP/broker.conf"
mosquitto -c "$TMP/broker.conf" > "$TMP/broker.log" 2>&1 &
BROKER=$!
sleep 1
kill -0 "$BROKER" || { cat "$TMP/broker.log"; exit 1; }
export PATH="$TMP/bin:$PATH" ROUTER_RGB_CONFIG="$TMP/config"
busybox sh "$ROOT/bridge.sh" > "$TMP/bridge.log" 2>&1 &
BRIDGE=$!
subscribe() { mosquitto_sub -h 127.0.0.1 -p "$PORT" -t "$1" -C 1 -W 8; }
send() { mosquitto_pub -h 127.0.0.1 -p "$PORT" -q 1 -t smoke/router/rgb/set -m "$1"; }
subscribe homeassistant/light/smoke_router_rgb/config | jq -e '.schema == "json"' >/dev/null
send '{"state":"ON","brightness":32,"color":{"r":1,"g":2,"b":3}}'
i=0
while [ "$(cat "$TMP/led/brightness")" != 32 ]; do
    i=$((i + 1))
    [ "$i" -lt 80 ] || { cat "$TMP/bridge.log"; exit 1; }
    sleep 0.1
done
[ "$(cat "$TMP/led/multi_intensity")" = '2 1 3' ]
send '{"state":"OFF"}'
i=0
while [ "$(cat "$TMP/led/brightness")" != 0 ]; do
    i=$((i + 1)); [ "$i" -lt 80 ] || exit 1
    sleep 0.1
done
i=0
while ! jq -e '.state == "OFF" and .brightness == 32' "$TMP/state.json" >/dev/null 2>&1; do
    i=$((i + 1)); [ "$i" -lt 80 ] || exit 1
    sleep 0.1
done
kill "$BRIDGE"
wait "$BRIDGE" || :
BRIDGE=
[ "$(subscribe smoke/router/rgb/availability)" = offline ]
busybox sh "$ROOT/bridge.sh" >> "$TMP/bridge.log" 2>&1 &
BRIDGE=$!
sleep 1
send '{"state":"ON"}'
i=0
while [ "$(cat "$TMP/led/brightness")" != 32 ]; do
    i=$((i + 1)); [ "$i" -lt 80 ] || { cat "$TMP/bridge.log"; exit 1; }
    sleep 0.1
done
echo 'MQTT smoke test passed'
