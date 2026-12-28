# Plan: move secrets to sops-nix, with Bitwarden backing up the admin key

Status: approved approach, not started. Follow the AGENTS.md rules: no sudo, and no commit or push without the user's sign-off.

## Context
Right now Caddy reads the Cloudflare token from `/var/lib/caddy/cloudflare.env`, which was placed on ceres by hand. That breaks the "everything is declared here" idea, and the file is lost if the disk dies. With sops-nix, the token is encrypted and committed to git, then decrypted at activation into `/run/secrets` (never into the Nix store). Two age keys can decrypt it:
- **admin key**: the user's. It lives in `~/.config/sops/age/keys.txt` and is backed up in Bitwarden, so the user can recover it from any machine.
- **ceres host key**: derived from `/etc/ssh/ssh_host_ed25519_key` with `ssh-to-age`. The host never needs a separate key placed on it.

Bitwarden is for bootstrap only. The server never talks to Bitwarden: having it fetch secrets would mean placing a Bitwarden access token on the host by hand, and boot would depend on the network and on Bitwarden being up.

## Steps

### 1. User: create the admin age key (agents shouldn't handle private keys)
```sh
nix shell nixpkgs#age -c age-keygen -o ~/.config/sops/age/keys.txt
```
The user saves the file contents as a Bitwarden secure note (e.g. `sops-age-key`). To restore it on a new machine:
`bw get notes sops-age-key > ~/.config/sops/age/keys.txt`.
The agent needs only the **public** key (`age1...`) that it prints. If the key file already exists, read the public key with `age-keygen -y ~/.config/sops/age/keys.txt`.

### 2. Agent: add the flake input (`flake.nix`, `flake.lock`)
- `inputs.sops-nix.url = "github:Mic92/sops-nix";` plus `inputs.sops-nix.inputs.nixpkgs.follows = "nixpkgs";`
- Add `sops-nix` to the `outputs` arguments, and add `sops-nix.nixosModules.sops` to the module list in `mkHost`.
- Lock it with `nix flake lock`, which only adds the missing input. Do **not** run `nix flake update`, and leave the nixpkgs pin alone. Confirm with `git diff flake.lock` that only sops-nix was added.

### 3. Agent: create `.sops.yaml` at the repo root
Get the ceres key with `nix shell nixpkgs#ssh-to-age -c ssh-to-age < /etc/ssh/ssh_host_ed25519_key.pub`. This reads the public key and needs no sudo.
```yaml
keys:
  - &admin age1...   # user's admin key
  - &ceres age1...   # ceres host key (ssh-to-age)
creation_rules:
  - path_regex: secrets/[^/]+\.yaml$
    key_groups:
      - age: [*admin, *ceres]
```

### 4. User: create the encrypted secrets file
```sh
nix shell nixpkgs#sops -c sops secrets/secrets.yaml
# add:  cloudflare_api_token: <token>
```
Then the agent runs `git add secrets/secrets.yaml .sops.yaml`. The secrets file is encrypted, so it's safe to commit.

### 5. Agent: new `modules/sops.nix`, imported from `modules/common.nix`
- `sops.defaultSopsFile = ../secrets/secrets.yaml;`
- Leave `sops.age.sshKeyPaths` at its default, which is the openssh ed25519 host key.

### 6. Agent: update `modules/services/caddy.nix`
- Add `config` to the module arguments.
- `sops.secrets.cloudflare_api_token = { };`
- `sops.templates."caddy.env" = { content = "CLOUDFLARE_API_TOKEN=${config.sops.placeholder.cloudflare_api_token}"; owner = "caddy"; restartUnits = [ "caddy.service" ]; };`
- `services.caddy.environmentFile = config.sops.templates."caddy.env".path;`
- Remove the `systemd.tmpfiles.rules` line, which only existed so the hand-placed file had somewhere to go, and update the header comment.

### 7. Optional: declare SSH login keys
Add `users.users.nixos.openssh.authorizedKeys.keys = [ ... ];` in `modules/common.nix`, using the keys in `~/.ssh/authorized_keys`. Public keys aren't secret, so they can go straight into the config. Confirm with the user first.

### 8. Agent: update docs
- AGENTS.md: change the input rule to "nixpkgs + sops-nix". Add `secrets/`, `.sops.yaml` and `modules/sops.nix` to the Layout section. Add a short "Adding a secret" section: edit with `sops secrets/secrets.yaml`, declare it under `sops.secrets` in the service module, and point the service at `config.sops.secrets.<name>.path`.
- Adding a host: add its `ssh-to-age` key to `.sops.yaml`, then run `sops updatekeys secrets/secrets.yaml`.
- Update README.md too if it covers this.
- Delete this `plan.md` when done.

## Verification
- Run `just check` and `just build`. The token must not be in the store: `grep -r CLOUDFLARE_API_TOKEN= result/` and a search of `nix path-info -r ./result` for the token should both come up empty.
- Run `just diff`. Expect sops-nix activation changes and a new caddy `EnvironmentFile` path.
- The user then runs `just test` and checks: `/run/secrets/rendered/caddy.env` is owned by caddy with mode 0400; `systemctl status caddy` is healthy; `curl https://ishaat.party/ping` returns `pong`.
- Then the user runs `just switch` and deletes the old `/var/lib/caddy/cloudflare.env`.
- No commit until the user signs off.
