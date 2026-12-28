# Homepage: dashboard linking the homelab services. https://gethomepage.dev
# Port 8082 stays closed; reach it via https://ishaat.party (caddy.nix).
{ ... }:

{
  services.homepage-dashboard = {
    enable = true;
    listenPort = 8082;
    # Homepage rejects requests whose Host header isn't listed here.
    allowedHosts = "ishaat.party";

    services = [
      {
        Homepage = [
          {
            Health = {
              icon = "gatus.png";
              href = "https://health.ishaat.party";
              description = "Server health dashboard";
            };
          }
          {
            FreshRSS = {
              icon = "freshrss.png";
              href = "https://rss.ishaat.party";
              description = "RSS reader";
            };
          }
          {
            Navidrome = {
              icon = "navidrome.png";
              href = "https://music.ishaat.party";
              description = "Music streaming";
            };
          }
        ];
      }
    ];
  };
}
