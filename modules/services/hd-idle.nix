# hd-idle: spins the USB backup drive (restic.nix) down after 15 minutes
# without reads or writes. https://github.com/adelolmo/hd-idle
#
# The drive is only used by the nightly backup and restore test, but once
# woken it kept spinning. Spun down it draws about 1 W less at the wall
# (measured with the Shelly plug, shelly-plug.nix). The next access spins it
# back up, with a few seconds' delay.
#
# The enclosure rejects ATA commands (hdparm, SMART), so hd-idle sends a
# SCSI START STOP UNIT, its default (`-c scsi`), same as
# `sdparm --command=stop`. `-i 0` first turns off its default of spinning
# down every disk after 10 minutes, so only this drive is touched. `-s 1`
# looks the by-id path up again if the drive is unplugged and comes back as
# a different /dev/sdX.
#
# nixpkgs has no module for it, so this is a plain systemd service. It logs
# spin-ups and spin-downs to the journal: `journalctl -u hd-idle`.
{ pkgs, ... }:

let
  drive = "/dev/disk/by-id/usb-Seagate_Portable_NAAHTSTP-0:0";
in
{
  systemd.services.hd-idle = {
    description = "Spin down the USB backup drive when idle";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.hd-idle}/bin/hd-idle -i 0 -s 1 -a ${drive} -i 900";
      Restart = "always";
      ProtectSystem = "strict";
      ProtectHome = true;
    };
  };
}
