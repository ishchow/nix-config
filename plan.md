# Plan: Full-disk encryption with TPM2 auto-unlock + boot hardening for ceres

## Context
ceres stores everything in the clear: XFS root and swap on `/dev/nvme0n1`, with no LUKS. The sops host key `/var/lib/sops-nix/key.txt` is on that same disk, so stealing the NVMe exposes every secret in `secrets/secrets.yaml`. The user wants what they had on MicroOS: data encrypted at rest, unattended 24/7 boots with no password on a normal reboot, and protection against theft.

Decisions made:
- **Unlock:** TPM2 auto-unlock, with SSH-in-initrd as the fallback (type the LUKS passphrase remotely if the TPM refuses to unseal).
- **Secure Boot:** add the `lanzaboote` flake input (approved). Bind the TPM to PCR 7 so changes to the boot chain are caught.
- **Filesystem:** stay on XFS inside LUKS. ZFS would add an out-of-tree kernel module (kernel pinning), ARC tuning and more install complexity. On a single disk it detects corruption but can't repair it. Snapshots are its one real gain, and they belong to a separate backup project. This fits the "keep it simple" rule in AGENTS.md.
- **Extras:** encrypted swap, a locked bootloader, SSH tightening.
- **Reinstall required** (XFS can't shrink, so encrypting in place isn't practical). The plan includes backup and restore.

**Does it stay unattended?** Yes. Normal reboots, power cuts and NixOS updates all unlock through the TPM. Lanzaboote signs each new UKI with your own keys, so PCR 7 doesn't change. The passphrase is needed only after a BIOS/firmware update, a TPM clear or a Secure Boot change. Then you SSH to port 2222 **from the LAN** (Tailscale doesn't run in the initrd), type it, and re-enroll the TPM.

**What it protects:** a pulled disk is fully protected. A whole stolen box boots to a login prompt and nothing more: SSH accepts keys only, Secure Boot blocks swapping in a different initrd or kernel, and the BIOS password plus disabled USB boot block the firmware route. Known limit: a determined attacker with physical access and time can still try advanced attacks (bus sniffing, filesystem-confusion). That's acceptable for a homelab.

## Changes

### 1. `flake.nix`
- Add `inputs.lanzaboote.url = "github:nix-community/lanzaboote/<latest release tag>"`, following `nixpkgs`.
- Add `lanzaboote.nixosModules.lanzaboote` to `mkHost` modules (inert unless enabled, like crosspoint-sync).
- `flake.lock`: add only the lanzaboote entry (`nix flake lock`, **not** `nix flake update`; nixpkgs stays pinned).

### 2. `hosts/ceres/disko.nix`
- `root` partition → `content.type = "luks"`, `name = "cryptroot"`, `settings.allowDiscards = true`, `settings.crypttabExtraOpts = [ "tpm2-device=auto" "tpm2-measure-pcr=yes" ]` (verify the option against the installed systemd), and the inner content is the existing XFS filesystem (`-L root`). The passphrase is prompted interactively at disko time, so nothing goes in the repo.
- `swap` partition → `randomEncryption = true` (new key every boot; no hibernation on a server).
- ESP unchanged (`/boot`, vfat, 0077).

### 3. New `modules/disk-encryption.nix` (imported by `hosts/ceres/default.nix`)
With comments explaining the threat model and the recovery flow:
- `boot.initrd.systemd.enable = true` (needed for TPM2 cryptsetup).
- `boot.loader.systemd-boot.enable = lib.mkForce false`; `boot.lanzaboote = { enable = true; pkiBundle = "/var/lib/sbctl"; }`. Turn off the loader editor through lanzaboote's loader settings if the pinned version exposes them. With Secure Boot on, systemd-stub ignores command-line edits anyway.
- `environment.systemPackages = [ pkgs.sbctl ]` (key enrollment and status).
- Initrd SSH fallback:
  - `boot.initrd.systemd.network` DHCP on the wired NIC.
  - `boot.initrd.network.ssh = { enable = true; port = 2222; hostKeys = [ "/etc/secrets/initrd/ssh_host_ed25519_key" ]; authorizedKeys = config.users.users.nixos.openssh.authorizedKeys.keys; }`.
  - `boot.initrd.systemd.users.root.shell = "/bin/systemd-tty-ask-password-agent"`, so logging in prompts straight for the passphrase.
  - Check that the pinned lanzaboote supports `boot.initrd.secrets`, which carries the host key. If it doesn't, fall back to its documented alternative.

### 4. `hosts/ceres/default.nix`
- Import `../../modules/disk-encryption.nix`.
- Remove the `boot.loader.systemd-boot.enable` line (lanzaboote replaces it). Keep `efi.canTouchEfiVariables`.
- `boot.initrd.availableKernelModules` += `"r8169"` (eno1's driver, for initrd networking).

### 5. `modules/common.nix`: SSH tightening
- `services.openssh.settings`: `PermitRootLogin = "no"`, `KbdInteractiveAuthentication = false`, `AllowUsers = [ "nixos" ]`.
- `users.users.nixos.openssh.authorizedKeys.keys = [ "<public key from current ~nixos/.ssh/authorized_keys>" ]`. Public keys are safe to commit. Declaring them lets the initrd reuse them and drops a manual BOOTSTRAP step.
- Firewall: no change needed. Only 22, 80/443 (Caddy) and UDP 41641 (Tailscale) are open. Port 2222 exists only in the initrd.

### 6. Docs
- **AGENTS.md:** add lanzaboote to the flake inputs list and the Layout section. Mention `modules/disk-encryption.nix`. In "Adding a host", add the LUKS passphrase, initrd host key, Secure Boot enroll and TPM enroll steps. Fix the duplicated "BOOTSTRAP.md is the user-facing version" line.
- **BOOTSTRAP.md:** checklist rows for the LUKS passphrase (Bitwarden), the initrd SSH host key, the BIOS password/USB boot setting, and Secure Boot keys (in `/var/lib/sbctl`, covered by the `/var/lib` backup). Remove the manual `authorized_keys` step. Add new sections: "Backup and restore for reinstall", "Enable Secure Boot + TPM unlock", and "Unlocking after a firmware update".

## Reinstall runbook (the user does this by hand; goes in BOOTSTRAP.md)
1. **Before:** commit and push the branch (needs your signoff). Save the LUKS passphrase in Bitwarden. Make sure the host age key is in Bitwarden.
2. **Backup** (services are stopped because you're in the installer): boot the installer, then `mount -o ro /dev/nvme0n1p2 /old` and `tar --xattrs --acls --numeric-owner -cpf <USB or scp target>/ceres.tar -C /old var/lib srv home/nixos etc/ssh`. Check that the tar lists cleanly. This keeps `/var/lib/nixos` (UID/GID map, so the DynamicUser/static IDs match), Tailscale state (no re-login), the sops key and the SSH host keys (no known_hosts warnings).
3. Run disko destroy,format,mount (asks for the LUKS passphrase), then restore the tar into `/mnt` **before** `nixos-install`.
4. Create the initrd host key: `ssh-keygen -t ed25519 -N "" -f /mnt/etc/secrets/initrd/ssh_host_ed25519_key`. Create the Secure Boot keys in `/mnt/var/lib/sbctl` (`sbctl create-keys`, or lanzaboote's auto-generate option if the pinned version has it).
5. `nixos-install --flake .#ceres` and reboot. Type the passphrase at the console this once.
6. BIOS: set an admin password, turn off USB/network boot, put Secure Boot into **Setup Mode**. Boot, run `sudo sbctl enroll-keys --microsoft` (keeps Microsoft's keys so HP option ROMs still load), enable Secure Boot, reboot, and check that `bootctl status` shows Secure Boot enabled.
7. Enroll the TPM: `sudo systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7 /dev/disk/by-partlabel/root`. Reboot and confirm it boots with no prompt.
8. Test the fallback once: from the LAN, `ssh -p 2222 root@192.168.1.97` during a boot where the TPM is bypassed (for example, temporarily wipe the TPM slot with `--wipe-slot=tpm2` and re-enroll afterwards).

## Verification (before reinstall, by the agent)
- `git add` the new module, `just check`, `just build`.
- `nix eval .#nixosConfigurations.ceres.config.boot.initrd.luks.devices --json` shows `cryptroot` with the tpm2 option. `config.boot.lanzaboote.enable` is true. `config.services.openssh.settings` has the new values.
- Confirm no passphrase or private key ends up in `./result` (`grep -r` for the initrd key path only shows a path, never key material).
- Keep `flake.lock`'s nixpkgs rev unchanged (`git diff flake.lock` shows only the lanzaboote addition).
- This can't be tested for real until the reinstall: TPM, Secure Boot and initrd SSH need the hardware. The runbook steps 5 to 8 are the end-to-end check.
