# Run `just` to list recipes. Host defaults to this machine's hostname;
# override with e.g. `just host=ceres build`.
set shell := ["bash", "-euo", "pipefail", "-c"]

host := `hostname`

default:
  @{{just_executable()}} --list

# Build the system into ./result (no sudo)
build:
  nixos-rebuild build --flake .#{{host}}

# Build, then show what would change vs. the running system
diff: build
  nix store diff-closures /run/current-system ./result

# Evaluate all hosts
check:
  nix flake check

# Activate without making it the boot default
test:
  sudo nixos-rebuild test --flake .#{{host}}

# Activate and make it the boot default
switch:
  sudo nixos-rebuild switch --flake .#{{host}}

# Make it the boot default without activating now
boot:
  sudo nixos-rebuild boot --flake .#{{host}}

# Run the local and B2 restic backups now (on this machine)
backup:
  sudo systemctl start restic-backups-local restic-backups-b2

# Upgrade nixpkgs in flake.lock (rebuild afterwards)
update:
  nix flake update

# Edit the encrypted secrets in $EDITOR (decrypts with ~/.config/sops/age/keys.txt)
secrets:
  nix shell --inputs-from . nixpkgs#sops -c sops secrets/secrets.yaml

# Re-encrypt secrets after changing the keys in .sops.yaml (e.g. new host)
rekey:
  nix shell --inputs-from . nixpkgs#sops -c sops updatekeys secrets/secrets.yaml
