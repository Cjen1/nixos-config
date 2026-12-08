# MQTT broker

Mosquitto on Jasper, for home automation and small scripts.

## Connecting

| From | Host | Port |
| --- | --- | --- |
| Tailnet | `100.96.252.111` | 1883 |
| Home LAN | `192.168.1.48` (wired) or `192.168.1.201` (Wi-Fi) | 1883 |

Log in as user `mqtt`. The password is the agenix secret
[`mqtt-password.age`](../secrets/mqtt-password.age); on Jasper read it with:

```sh
sudo cat /run/agenix/mqtt-password
```

Quick test:

```sh
mosquitto_sub -h 100.96.252.111 -u mqtt -P "$pw" -t 'test/#' -v
mosquitto_pub -h 100.96.252.111 -u mqtt -P "$pw" -t test/hello -m hi
```

Home Assistant connects to `127.0.0.1:1883` as `mqtt`, with discovery on. The
broker settings live in Home Assistant's own storage (Settings → Devices &
services → MQTT), not in Nix, so update them there if the password changes.

## Access model

- The firewall opens 1883 only on `tailscale0`, `enp2s0` and `wlp3s0`. The
  router forwards nothing to Jasper, so the broker is not reachable from the
  internet.
- Anonymous clients are refused. The single `mqtt` user can read and write
  every topic.
- Traffic is plain MQTT. Tailscale encrypts its own hops; on the LAN, anyone who
  can sniff the network can read messages and the password. Add a TLS listener
  (8883) if that matters.

## Changing the password

```sh
cd hosts/jasper/secrets
openssl rand -base64 24 | tr -d '\n' | agenix -e mqtt-password.age
```

Then rebuild Jasper and update every client.
