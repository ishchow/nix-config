# Gatus: status page and uptime checks. https://gatus.io
# Port 8080 stays closed; reach it via https://health.ishaat.party (caddy.nix).
{ ... }:

{
  services.gatus = {
    enable = true;
    settings = {
      web.port = 8080;
      endpoints = [
        {
          name = "gatus";
          url = "http://localhost:8080/health";
          interval = "5m";
          conditions = [ "[STATUS] == 200" ];
        }
      ];
    };
  };
}
