# OpenWrt RGB MQTT Bridge

🇺🇸 English | [🇧🇷 Português (BR)](./docs/README-PT_BR.md)

![Status](https://img.shields.io/badge/status-active-success)
![License](https://img.shields.io/badge/license-MIT-green)

![OpenWrt](https://img.shields.io/badge/OpenWrt-router-00B5E2?logo=openwrt&logoColor=white)
![Home Assistant](https://img.shields.io/badge/Home%20Assistant-automation-18BCF2?logo=homeassistant&logoColor=white)
![MQTT](https://img.shields.io/badge/MQTT-integration-660066?logo=mqtt&logoColor=white)

A lightweight native OpenWrt service that exposes a compatible RGB status LED as a Home Assistant MQTT light. It supports RGB color, brightness, on/off, MQTT discovery, availability and state restoration. It runs under procd and needs no container runtime.

## Requirements

- An OpenWrt router with a writable Linux multicolor LED sysfs interface.
- An MQTT broker and the Home Assistant MQTT integration with discovery enabled.
- `mosquitto_pub`, `mosquitto_sub`, `jsonfilter`, and standard OpenWrt shell utilities.

The default LED path is `/sys/class/leds/rgb:status`. The bridge expects `multi_index` to contain `red green blue` and the brightness range to be 0 to 255. Check the available devices with `ls /sys/class/leds` and inspect `multi_index`, `multi_intensity` and `max_brightness` before installing. Hardware with a different interface or range is unsupported.

**Hardware support**

The original implementation was tested on the Acer Predator Connect W6x. OpenWrt's [W6x support patch](https://lists.infradead.org/pipermail/lede-commits/2025-August/026748.html) documents the `rgb:status` path, GRB channel order and 0 to 255 brightness range. The example configuration follows that layout.

Other routers are unverified. The [Linux multicolor LED interface](https://www.kernel.org/doc/html/latest/leds/leds-class-multicolor.html) is shared across drivers, but device names, channel order and ranges can differ. This bridge currently requires `multi_index` to read `red green blue`, a 0 to 255 brightness range and writable `trigger`, `multi_intensity` and `brightness` files. `CHANNEL_ORDER` can account for RGB or GRB physical wiring. Matching these requirements makes a device a candidate for testing, not a guarantee of compatibility.

## Installation

1. Install the MQTT clients and check that `jsonfilter` is available. On OpenWrt releases using apk, run `apk update && apk add mosquitto-client-ssl`. On releases using opkg, run `opkg update && opkg install mosquitto-client-ssl`. Install `jsonfilter` with the same package manager if it is missing. Package availability depends on the release and enabled feeds.
2. Create a dedicated broker account. Allow it to subscribe to the command and Home Assistant status topics and publish to the discovery, state and availability topics listed below. Configure corresponding Home Assistant permissions.
3. Copy the files to the router from your workstation. Replace `ROUTER_HOST` with your router address and use an administrative SSH account.

   ```sh
   scp bridge.sh root@ROUTER_HOST:/tmp/router-rgb
   scp router-rgb.init root@ROUTER_HOST:/tmp/router-rgb.init
   scp config.example root@ROUTER_HOST:/tmp/router-rgb.config
   ```

4. On the router, install the files. Edit the configuration before starting the service.

   ```sh
   mkdir -p /etc/router-rgb
   cp /tmp/router-rgb /usr/sbin/router-rgb
   cp /tmp/router-rgb.init /etc/init.d/router-rgb
   cp /tmp/router-rgb.config /etc/router-rgb/config
   chmod 755 /usr/sbin/router-rgb /etc/init.d/router-rgb
   chmod 600 /etc/router-rgb/config
   rm /tmp/router-rgb.config
   vi /etc/router-rgb/config
   /etc/init.d/router-rgb enable
   /etc/init.d/router-rgb start
   ```

   Verify with `/etc/init.d/router-rgb status` and `logread -e router-rgb`. Home Assistant should discover an **OpenWrt Router** device with an **RGB** light.

## Configuration

The configuration file is sourced by `/bin/sh`. Use shell-safe quoting, especially for passwords, and keep it root-owned with mode 600. Never commit the real configuration.

| Variable | Purpose |
| --- | --- |
| `MQTT_HOST`, `MQTT_PORT` | Broker hostname and port (default port 1883). |
| `MQTT_USERNAME`, `MQTT_PASSWORD` | Dedicated broker credentials. Both are required. |
| `MQTT_CAFILE` | Optional path to a trusted CA file. Set the broker TLS port, commonly 8883, when using TLS. |
| `MQTT_BASE` | Topic prefix, default `openwrt/router/rgb`. Use letters, digits, underscores, hyphens and slashes. |
| `UNIQUE_ID` | Discovery and MQTT client identifier, default `openwrt_router_rgb`. Use letters, digits, underscores or hyphens. |
| `RGB_LED` | LED sysfs directory, default `/sys/class/leds/rgb:status`. |
| `CHANNEL_ORDER` | Physical intensity order, `rgb` or `grb`. The example defaults to `grb`; verify on your hardware. |
| `STATE_FILE` | Persistent state path, default `/etc/router-rgb/state.json`. Its parent directory must exist and be writable. |

Choose a distinct `MQTT_BASE` and `UNIQUE_ID` for each router. MQTT credentials are passed to the client processes as command-line arguments and may be visible to local privileged users. Prefer TLS with a trusted CA and a restricted broker account. Without `MQTT_CAFILE`, the connection is plaintext.

## Architecture

```text
Home Assistant <-- MQTT broker <---> OpenWrt bridge (procd)
                         commands       |
                         state          v
                                  Linux LED sysfs
```

The bridge publishes retained MQTT discovery, state and availability messages. It subscribes to commands and Home Assistant's birth message, validates RGB channels and brightness, disables the LED trigger before writing to sysfs, and reports the resulting state. It periodically reads sysfs to reflect external changes and republishes discovery and availability. A retained last will marks the device offline on unexpected MQTT disconnects. Accepted commands are saved to the state file and restored at startup. Periodic checks do not write the state file.

With the example configuration, the topics are

| Topic | Direction | Purpose |
| --- | --- | --- |
| `homeassistant/light/openwrt_router_rgb/config` | Publish | MQTT light discovery |
| `openwrt/router/rgb/set` | Subscribe | JSON light commands |
| `openwrt/router/rgb/state` | Publish | Actual LED state |
| `openwrt/router/rgb/availability` | Publish | `online` or `offline` |
| `homeassistant/status` | Subscribe | Rediscover when Home Assistant comes online |

The bridge controls only the selected LED. Other services writing to the same LED can conflict with it. Effects and transitions are not implemented.

## Examples

Publish a blue light at low brightness using a configured Mosquitto client. Supply broker authentication and TLS options as appropriate for your broker.

```sh
mosquitto_pub -h BROKER_HOST -q 1 -t openwrt/router/rgb/set \
  -m '{"state":"ON","brightness":32,"color":{"r":0,"g":0,"b":255}}'
mosquitto_pub -h BROKER_HOST -q 1 -t openwrt/router/rgb/set -m '{"state":"OFF"}'
mosquitto_pub -h BROKER_HOST -q 1 -t openwrt/router/rgb/set -m '{"state":"ON"}'
```

Home Assistant can control the discovered light from its UI or through a `light.turn_on` action with `rgb_color` and `brightness`. Brightness and each RGB channel range from 0 to 255.

## Development

Run the local tests with Python 3 and a POSIX shell.

```sh
sh -n bridge.sh
sh -n router-rgb.init
python3 -m unittest discover -s tests -v
```

Unit tests simulate sysfs and `jsonfilter` to check channel mapping, validation and state handling.

An optional end-to-end smoke test uses a local Mosquitto broker, BusyBox, Mosquitto clients and jq. Run it in an isolated environment with port 18883 available.

```sh
busybox sh tests/smoke.sh
```

Set `SMOKE_MQTT_PORT` to select another port. The smoke test checks discovery, command handling, availability and restart restoration using simulated sysfs and a jq-based `jsonfilter` stub. Real OpenWrt hardware and the OpenWrt `jsonfilter` implementation still need device-level verification.

## Removal

Run `/etc/init.d/router-rgb stop` and `/etc/init.d/router-rgb disable` to release control. Restore the router's normal LED configuration if needed. To remove the Home Assistant entity, delete the retained discovery message from the broker, then remove the installed files and state if desired. The example discovery topic can be cleared with `mosquitto_pub -h BROKER_HOST -q 1 -r -n -t homeassistant/light/openwrt_router_rgb/config`.

## License

MIT. See [LICENSE](LICENSE).
