# Tailscale: private VPN for reaching services away from home. https://tailscale.com
# The public DNS records for *.ishaat.party point at this host's LAN IP. The
# host advertises a subnet route for just that IP, so any device on the
# tailnet reaches https://<sub>.ishaat.party at the same address used at home.
# No DNS, cert or Caddy changes are needed.
#
# One-time setup (not declarative): log in with
# `sudo tailscale up --advertise-routes=192.168.1.97/32`, then in the admin
# console approve the route and disable key expiry for this machine. Login
# state persists in /var/lib/tailscale.
{ ... }:

let
  # This host's LAN IP. Keep it fixed with a DHCP reservation on the router.
  lanIp = "192.168.1.97";
in
{
  services.tailscale = {
    enable = true;
    openFirewall = true; # UDP 41641, for direct (non-relayed) connections
    useRoutingFeatures = "server"; # IP forwarding, for the subnet route
    # Applied with `tailscale set` each time tailscaled starts.
    extraSetFlags = [ "--advertise-routes=${lanIp}/32" ];
  };
}
