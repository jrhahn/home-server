{
  lib,
  server,
  ...
}:

let
  cfg = server.miniflux;
  protocol = if server.enablePublicTls then "https" else "http";
  port = 8085;
in
lib.mkIf cfg.enable {
  services.miniflux = {
    enable = true;
    # All state is in PostgreSQL (dumped in maintenance.nix); nothing under /srv.
    createDatabaseLocally = true;
    adminCredentialsFile = cfg.adminCredentialsFile;
    config = {
      LISTEN_ADDR = "127.0.0.1:${toString port}";
      # Behind the reverse proxy: needed for correct links and the API endpoints
      # mobile clients log in against.
      BASE_URL = "${protocol}://${server.minifluxDomain}/";
    };
  };

  services.nginx.virtualHosts.${server.minifluxDomain} = {
    enableACME = server.enablePublicTls;
    forceSSL = server.enablePublicTls;

    locations."/" = {
      proxyPass = "http://127.0.0.1:${toString port}";
      recommendedProxySettings = true;
    };
  };
}
