# Secrets via sops-nix. https://github.com/Mic92/sops-nix
# secrets/secrets.yaml is encrypted to post-quantum age keys (see .sops.yaml)
# and decrypted at activation into /run/secrets, never into the Nix store.
# Each host decrypts with its own key at /var/lib/sops-nix/key.txt, created
# once by hand with `age-keygen -pq`. The SSH host key is not used.
{ ... }:

{
  sops.defaultSopsFile = ../secrets/secrets.yaml;
  sops.age.keyFile = "/var/lib/sops-nix/key.txt";
  sops.age.sshKeyPaths = [ ];
}
