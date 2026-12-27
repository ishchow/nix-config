# Gatus: status page and uptime checks. https://gatus.io
{ ... }:

{
  services.gatus = {
    enable = true;
    openFirewall = true; # reach the dashboard from the LAN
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
