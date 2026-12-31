# Plan: wall power from a Shelly plug

Goal: graph what the server draws from the wall next to the CPU package
power (RAPL) already on the dashboard's "Power" row, so the gap shows what
the rest of the machine (RAM, NVMe, board, fan, PSU losses) costs.

## Hardware

- A Shelly plug with power metering, Gen2 or newer (Plus, Gen3, Gen4). Every
  generation from Gen2 on has the same local HTTP RPC API, which is all this
  plan relies on.
- The server plugs into it. Anything else on the same plug (e.g. a USB backup
  drive with its own power brick) is counted too.

## Approach: local API, no exporter

nixpkgs has `services.prometheus.exporters.shelly` (aexel90/shelly_exporter),
but it reads devices through the **Shelly cloud API** with an `auth_key`.
That needs the cloud and an account, so we don't use it.

Instead, read the plug directly, the same way `cpuidle-metrics` works in
`modules/services/prometheus.nix`: a small looping service writes a `.prom`
file into node_exporter's textfile directory (`/var/lib/node-exporter-textfile`)
every 15s.

`GET http://<plug-ip>/rpc/Switch.GetStatus?id=0` returns, among others:

| Field           | Meaning                          | Metric                              |
|-----------------|----------------------------------|-------------------------------------|
| `apower`        | Active power, W                  | `wall_power_watts`                  |
| `voltage`       | Mains voltage, V                 | `wall_voltage_volts`                |
| `current`       | Current, A                       | `wall_current_amperes`              |
| `aenergy.total` | Energy since plug reset, Wh      | `wall_energy_watthours_total`       |
| `temperature.tC`| Plug's internal temperature, °C  | `wall_plug_temperature_celsius`     |

Check these field names against a real response before writing the parser.

If a read fails, write `wall_plug_up 0` and drop the other values, so the
dashboard shows a gap instead of a stale flat line.

## Security

- **Local auth on.** Without it, anyone on the LAN can switch the relay off
  and cut the server's power through the same API. Shelly uses HTTP digest
  auth with user `admin`; curl handles it with `--digest -u admin:<password>`.
- The password lives in sops as `shelly_password`, read at runtime (via
  `LoadCredential` or an env file from `sops.templates`), never in the store.
- `GET /shelly` (device info) stays unauthenticated, so the uptime check
  doesn't need the password.

## Changes

1. **`modules/services/shelly-plug.nix`** (new; imported by
   `hosts/ceres/default.nix`):
   - `let plugIp = "<ip>";` at the top, plus a comment on what the module does.
   - `sops.secrets.shelly_password`.
   - `systemd.services.shelly-power`: loop of `curl` + `jq` every 15s,
     writing `wall.prom` via a tmp file + `mv`. Hardened like
     `backup-source-size` (`ProtectSystem = "strict"`,
     `ReadWritePaths = [ textfileDir ]`), `Restart = "always"`.
2. **`modules/services/gatus.nix`**: uptime check on `http://<ip>/shelly`,
   `[STATUS] == 200`, so an unreachable plug (Wi-Fi drop, new IP) alerts.
3. **`modules/services/grafana/homelab.json`**, "Power" row (all power in
   `suffix: W`, never auto-scaled to mW):
   - Stat: **Wall power** (now).
   - Stat: **Wall power, 24h average**, as
     `avg_over_time(wall_power_watts[24h])`, with a description noting
     "× 8.76 = kWh per year".
   - Stat: **Energy per year (estimate)** in kWh, from the 24h average.
   - Timeseries **Wall vs CPU power**: wall, CPU package, and
     "rest of machine" = wall − package.
   - Optional: mains voltage panel (US nominal 120 V).
4. **`modules/services/grafana.nix`** (optional alert): plug unreachable for
   15 min, or wall power above a threshold picked after a week of baseline
   data.
5. **`BOOTSTRAP.md`**: only the manual steps (see below).
6. Delete this `plan.md` before merging.

## Manual steps (for BOOTSTRAP.md)

1. Set up the plug with the Shelly app over Bluetooth and join it to Wi-Fi.
2. Give it a fixed IP with a DHCP reservation on the router.
3. In the plug's web UI (`http://<ip>`):
   - Update the firmware.
   - Turn **cloud** off, and Bluetooth off once it's on Wi-Fi.
   - Set **power-on default** to "On", so the server comes back after a
     power cut.
   - Turn on **authentication** and set a password
     (`openssl rand -base64 24`).
4. `just secrets`: add `shelly_password: <that password>`.

## Verify

- `curl --digest -u admin:<pw> http://<ip>/rpc/Switch.GetStatus?id=0`
  returns JSON with `apower`.
- `just check`, `just build`; `./result` contains no plaintext password, only
  the sops placeholder.
- After `just switch`: `curl -s localhost:9100/metrics | grep ^wall_` shows
  values, and the dashboard panels fill in within a few minutes.
- Sanity check: wall power should be several watts above CPU package power.
  Expect roughly 8–12 W at idle for an EliteDesk 705 G4 Mini.

## Open questions

- The plug's exact model and generation (Amazon wouldn't load the listing).
- Its IP, once reserved.
- Whether anything else shares the plug.
