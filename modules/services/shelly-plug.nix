# Wall power from the Shelly Plug US Gen4 the server is plugged into.
# https://shelly-api-docs.shelly.cloud/gen2/
#
# nixpkgs' shelly exporter goes through the Shelly cloud, so instead
# shelly-power reads the plug's local RPC API every 15s and writes
# wall.prom into node_exporter's textfile directory (prometheus.nix), the
# same way cpuidle-metrics works:
#
#   wall_plug_up                   1 if the last read worked, else 0
#   wall_power_watts               active power (apower)
#   wall_voltage_volts             mains voltage
#   wall_current_amperes           current
#   wall_energy_watthours_total    energy since the plug last reset
#   wall_plug_temperature_celsius  the plug's internal temperature
#
# When a read fails, only `wall_plug_up 0` is written, so the dashboard
# shows a gap instead of a stale flat line.
#
# The plug has local auth on: without it anyone on the LAN could switch the
# relay off and cut the server's power. It uses HTTP digest auth as user
# `admin`, with the password from the sops secret `shelly_password`. The
# password goes to curl in a config file (a sops template passed in with
# LoadCredential), so it never shows up in the store or on curl's command
# line. GET /shelly needs no auth, so the Gatus check (gatus.nix) doesn't
# need it either.
#
# Everything else on the plug counts too: it measures the whole outlet.
{ config, pkgs, ... }:

let
  plugIp = "192.168.1.3";
  textfileDir = "/var/lib/node-exporter-textfile";

  # Turns a Switch.GetStatus response into metrics, or fails before printing
  # anything if a field is missing, so a firmware change can't write "null"
  # values.
  toMetrics = pkgs.writeText "shelly-power.jq" ''
    [.apower, .voltage, .current, .aenergy.total, .temperature.tC] as $v
    | if ($v | all(type == "number")) then
        "wall_plug_up 1",
        "# HELP wall_power_watts Active power drawn from the wall, through the Shelly plug.",
        "# TYPE wall_power_watts gauge",
        "wall_power_watts \($v[0])",
        "# HELP wall_voltage_volts Mains voltage at the Shelly plug.",
        "# TYPE wall_voltage_volts gauge",
        "wall_voltage_volts \($v[1])",
        "# HELP wall_current_amperes Current drawn through the Shelly plug.",
        "# TYPE wall_current_amperes gauge",
        "wall_current_amperes \($v[2])",
        "# HELP wall_energy_watthours_total Energy through the Shelly plug since it last reset.",
        "# TYPE wall_energy_watthours_total counter",
        "wall_energy_watthours_total \($v[3])",
        "# HELP wall_plug_temperature_celsius Internal temperature of the Shelly plug.",
        "# TYPE wall_plug_temperature_celsius gauge",
        "wall_plug_temperature_celsius \($v[4])"
      else error("missing fields") end
  '';

  writeWall = pkgs.writeShellScript "shelly-power" ''
    set -uo pipefail
    out=${textfileDir}/wall.prom
    while :; do
      # -e: an empty response counts as a failure too.
      if ! metrics=$(${pkgs.curl}/bin/curl -sSf -m 5 -K "$CREDENTIALS_DIRECTORY/curlrc" \
            'http://${plugIp}/rpc/Switch.GetStatus?id=0' \
          | ${pkgs.jq}/bin/jq -er -f ${toMetrics}); then
        metrics="wall_plug_up 0"
      fi
      {
        echo "# HELP wall_plug_up Whether the last read of the Shelly plug worked."
        echo "# TYPE wall_plug_up gauge"
        echo "$metrics"
      } > "$out.tmp"
      mv "$out.tmp" "$out"
      sleep 15
    done
  '';
in
{
  sops.secrets.shelly_password = { };
  sops.templates."shelly-curlrc" = {
    content = ''
      digest
      user = "admin:${config.sops.placeholder.shelly_password}"
    '';
    restartUnits = [ "shelly-power.service" ];
  };

  systemd.services.shelly-power = {
    description = "Export wall power from the Shelly plug for node_exporter";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      ExecStart = writeWall;
      Restart = "always";
      Nice = 19;
      LoadCredential = "curlrc:${config.sops.templates."shelly-curlrc".path}";
      ProtectSystem = "strict";
      ReadWritePaths = [ textfileDir ];
    };
  };
}
