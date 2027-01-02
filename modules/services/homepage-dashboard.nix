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
            Grafana = {
              icon = "grafana.png";
              href = "https://grafana.ishaat.party";
              description = "Metrics and logs";
            };
          }
          {
            ntfy = {
              icon = "ntfy.png";
              href = "https://ntfy.ishaat.party";
              description = "Alert notifications";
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
            "Speedtest Tracker" = {
              icon = "speedtest-tracker.png";
              href = "https://speed.ishaat.party";
              description = "Internet speed history";
            };
          }
          {
            Navidrome = {
              icon = "navidrome.png";
              href = "https://music.ishaat.party";
              description = "Music streaming";
            };
          }
          {
            "Calibre-Web" = {
              icon = "calibre-web.png";
              href = "https://books.ishaat.party";
              description = "Ebook library";
            };
          }
          {
            Kavita = {
              icon = "kavita.png";
              href = "https://kavita.ishaat.party";
              description = "Reading library";
            };
          }
          {
            Suwayomi = {
              icon = "suwayomi.png";
              href = "https://manga.ishaat.party";
              description = "Manga library";
            };
          }
          {
            OpenCloud = {
              icon = "sh-opencloud.png";
              href = "https://cloud.ishaat.party";
              description = "Files";
            };
          }
          {
            Immich = {
              icon = "immich.png";
              href = "https://photos.ishaat.party";
              description = "Photos and videos";
            };
          }
          {
            Readeck = {
              icon = "readeck.png";
              href = "https://later.ishaat.party";
              description = "Read-later articles";
            };
          }
          {
            NutriTrace = {
              icon = "mdi-food-apple";
              href = "https://nutrition.ishaat.party";
              description = "Nutrition and wellness";
            };
          }
          {
            Forgejo = {
              icon = "forgejo.png";
              href = "https://git.ishaat.party";
              description = "Git repositories";
            };
          }
          {
            "CrossPoint Sync" = {
              icon = "mdi-book-sync";
              href = "https://crosspoint.ishaat.party";
              description = "E-reader progress sync";
            };
          }
        ];
      }
    ];
  };
}
