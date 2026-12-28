# Disk layout for ceres. Describes the existing disk; disko generates
# fileSystems/swapDevices from it.
#
# WARNING: running the disko CLI against this file (e.g. --mode
# destroy,format,mount) WIPES the disk. Only do that on a fresh install.
{
  disko.devices.disk.main = {
    type = "disk";
    device = "/dev/disk/by-id/nvme-CT4000P3SSD8_2344E883DB32";
    content = {
      type = "gpt";
      partitions = {
        ESP = {
          label = "EFI";
          size = "1G";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            mountOptions = [ "fmask=0077" "dmask=0077" ];
          };
        };
        root = {
          label = "root";
          end = "-33G";
          content = {
            type = "filesystem";
            format = "xfs";
            mountpoint = "/";
            extraArgs = [ "-L" "root" ];
          };
        };
        swap = {
          label = "swap";
          size = "100%";
          content = {
            type = "swap";
            extraArgs = [ "-L" "swap" ];
          };
        };
      };
    };
  };
}
