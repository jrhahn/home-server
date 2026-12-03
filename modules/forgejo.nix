{
  config,
  lib,
  pkgs,
  server,
  utils,
  ...
}:

let
  forgejoAddress = "127.0.0.1";
  forgejoPort = 3001;
  protocol = if server.enablePublicTls then "https" else "http";
  actions = server.forgejo.actions;
  # Job images pinned by digest, never the moving tag (supply chain). Bump only
  # to a digest that is at least 3 days old; both built 2026-08-15.
  act2404 = "ghcr.io/catthehacker/ubuntu:act-24.04@sha256:62d572b92f9f32d3427b6d220ad1f9dca9c7b6ffad37d295425037dbff78abaf";
  act2204 = "ghcr.io/catthehacker/ubuntu:act-22.04@sha256:f5f5c29208c4fd541704fe7b8df33d3bf620ce4ac46f36853b7abeb0159705c4";
  runner =
    instance:
    {
      labels,
      extraOptions ? [ ],
    }:
    {
      enable = true;
      settings.runner.labels = labels;
      # The runner hands this URL to jobs as GITHUB_SERVER_URL (checkout, API),
      # so it must be reachable from inside the job containers; localhost is
      # the container itself there.
      settings.server.connections.default = {
        url = "${protocol}://${server.gitDomain}";
        # Swapped for the file's content before start (systemd.services below).
        uuid = "@UUID@";
      };
      secrets.server.connections.default.token_url = "${actions.secretsDir}/${instance}/token";
      # Two jobs at a time. With 4 GB for forgejo-jobs.slice, two (Rust release
      # build + Flutter tests, ~2 GB each) got OOM-killed together; the slice
      # now holds three full 3 GB jobs (16 GB host since 2026-10), so a device
      # runner's job fits beside the two default ones. One queue for all would
      # mean one runner with both label sets, which would pass the board into
      # every job.
      settings.runner.capacity = 2;
      settings.container.options = lib.concatStringsSep " " (
        [
          # Stability, not security: a job (an Android Gradle build takes 4-6 GB)
          # must not push the family services into zram. No swap, so it is
          # OOM-killed inside its container instead.
          "--memory=3g"
          "--memory-swap=3g"
          # All job containers share one memory budget (slice below). Podman puts
          # them in their own scopes, so a limit on the runner service would not
          # reach them.
          "--cgroup-parent=forgejo-jobs.slice"
          # Jobs reach Forgejo through the runner URL above; the name only
          # resolves through the host's /etc/hosts, which containers don't use.
          "--add-host=${server.gitDomain}:host-gateway"
        ]
        ++ extraOptions
      );
    };
in
{
  environment.systemPackages = [
    config.services.forgejo.package
    # The client side: issues, PRs and releases from the shell, what `gh` is
    # for GitHub.
    pkgs.tea
    # fj (forgejo-cli): the same from Forgejo's own project, closer to `gh`.
    pkgs.forgejo-cli
  ];

  services.forgejo = {
    enable = true;
    stateDir = "/srv/forgejo";
    repositoryRoot = "/srv/forgejo/repositories";

    database = {
      type = "postgres";
      createDatabase = true;
    };

    lfs.enable = true;

    dump = {
      enable = true;
      interval = "03:30";
    };

    settings = {
      DEFAULT.APP_NAME = "Home Forgejo";

      server = {
        DOMAIN = server.gitDomain;
        ROOT_URL = "${protocol}://${server.gitDomain}/";
        HTTP_ADDR = forgejoAddress;
        HTTP_PORT = forgejoPort;
        SSH_DOMAIN = server.gitDomain;

        # Git-SSH laeuft auf Forgejos eingebautem Server auf 2222, nicht ueber
        # den System-sshd auf 22. Grund: Tailscale SSH (siehe base.nix) faengt
        # Port 22 auf der Tailnet-IP ab. Je nach ACL vergibt es dort eine Shell
        # als `forgejo` oder lehnt ab -- in beiden Faellen kommt Forgejos forced
        # command nie zum Zug und Git ueber das Tailnet schlaegt fehl. Port 2222
        # bleibt davon unberuehrt, ohne dass der Notzugang ueber Tailscale SSH
        # angetastet werden muss.
        START_SSH_SERVER = true;
        SSH_PORT = 2222;
        SSH_LISTEN_PORT = 2222;
      };

      service = {
        DISABLE_REGISTRATION = true;
        REQUIRE_SIGNIN_VIEW = true;
      };

      session.COOKIE_SECURE = server.enablePublicTls;
      log.LEVEL = "Warn";

      actions = lib.mkIf actions.enable {
        ENABLED = true;
        # Resolve `uses: actions/checkout@v4` against github.com for
        # compatibility with GitHub-style workflows (needs outbound internet).
        DEFAULT_ACTIONS_URL = "github";
      };
    };
  };

  # Local Actions runner. The NixOS module joins the `podman` group for
  # `docker://` labels, so jobs run in containers via the already-enabled
  # Podman backend; DOCKER_HOST is set below.
  services.forgejo-runner = lib.mkIf actions.enable {
    instances = {
      default = runner "default" {
        # catthehacker's act images carry what GitHub-hosted runners have (jq,
        # sudo, build-essential, python, …), so GitHub-style workflows run
        # without installing their basics first; node:20-bookworm lacked e.g.
        # jq, which subosito/flutter-action needs.
        labels = [
          "ubuntu-latest:docker://${act2404}"
          "ubuntu-24.04:docker://${act2404}"
          "ubuntu-22.04:docker://${act2204}"
        ];
      };
    }
    // lib.mapAttrs (
      label: _:
      runner label {
        labels = [ "${label}:docker://${act2404}" ];
        # The udev symlink below: podman splits --device at ":", which the
        # by-id path of a USB serial port contains.
        extraOptions = [ "--device=/dev/forgejo-${label}:/dev/ttyACM0" ];
      }
    ) actions.deviceRunners;
  };

  # After a reboot on 2026-11-01 the runner started before Forgejo answered:
  # three 502s in 8 s. With the module's defaults (restart after 10 s, the
  # start limit of 5 in 10 s) a slower Forgejo start could leave it failed for
  # good: no deploys, no weekly workflows, and nothing says so. Start after
  # Forgejo, wait 15 s between tries, and never give up (ai-trainer-ops#338).
  #
  # The module takes the token from a file but wants the UUID in the Nix
  # config. Both identify this server's runners, so the UUID comes from
  # <secretsDir>/<instance>/uuid as well, swapped into a copy of the
  # config the way the NixOS test of the module does it.
  systemd.services = lib.mkIf actions.enable (
    lib.mapAttrs' (
      name: instance:
      lib.nameValuePair "forgejo-runner-${utils.escapeSystemdPath name}" {
        after = [
          "forgejo.service"
          "podman.socket"
        ];
        wants = [ "forgejo.service" ];
        requires = [ "podman.socket" ];
        startLimitIntervalSec = 0;
        # The old gitea-actions-runner module set this; forgejo-runner would
        # look for /var/run/docker.sock, which Podman does not provide here.
        environment.DOCKER_HOST = "unix:///run/podman/podman.sock";
        preStart = ''
          install -m 0600 ${instance.configFile} config.yaml
          ${lib.getExe pkgs.replace-secret} @UUID@ "$CREDENTIALS_DIRECTORY/uuid" config.yaml
          chmod 0400 config.yaml
        '';
        serviceConfig = {
          ExecStart = lib.mkForce "${lib.getExe config.services.forgejo-runner.package} daemon --config config.yaml";
          LoadCredential = [ "uuid:${actions.secretsDir}/${name}/uuid" ];
          RestartSec = lib.mkForce "15s";
        };
      }
    ) config.services.forgejo-runner.instances
  );

  # A name without ":" for each board of deviceRunners.
  services.udev.extraRules = lib.mkIf actions.enable (
    lib.concatStrings (
      lib.mapAttrsToList (label: serial: ''
        SUBSYSTEM=="tty", ATTRS{serial}=="${serial}", SYMLINK+="forgejo-${label}"
      '') actions.deviceRunners
    )
  );

  # Forgejo has no API for job logs, so the admin user reads them on disk
  # (`zstdcat` for finished jobs). The ACL grants exactly that: traverse into
  # the state dir, read actions_log, nothing else (app.ini, repos and the
  # database stay forgejo-only). d: makes new log files readable as well.
  systemd.tmpfiles.rules = lib.mkIf actions.enable [
    "a+ /srv/forgejo - - - - u:${server.adminUser}:x"
    "a+ /srv/forgejo/data - - - - u:${server.adminUser}:x"
    "A+ /srv/forgejo/data/actions_log - - - - u:${server.adminUser}:rX,d:u:${server.adminUser}:rX"
  ];

  # Joint cap for all job containers: 16 GB host, three 3 GB jobs (two default,
  # one device runner). The services take ~4-5 GB, the rest of the 16 GB is
  # page cache that the kernel gives up under build pressure. Over the cap the
  # kernel OOM-kills a job, not Home Assistant or Immich. No swap, so jobs don't
  # fill zram either. Low CPU and IO weight: two builds on four cores must not
  # make the family services sluggish.
  systemd.slices.forgejo-jobs = lib.mkIf actions.enable {
    sliceConfig = {
      MemoryMax = "9G";
      MemorySwapMax = "0";
      CPUWeight = 20;
      IOWeight = 20;
    };
  };

  # Git-SSH (Forgejos eingebauter Server, siehe START_SSH_SERVER oben). Der
  # System-sshd auf Port 22 bleibt unveraendert.
  networking.firewall.allowedTCPPorts = [ 2222 ];

  services.nginx.virtualHosts.${server.gitDomain} = {
    enableACME = server.enablePublicTls;
    forceSSL = server.enablePublicTls;

    locations."/" = {
      proxyPass = "http://${forgejoAddress}:${toString forgejoPort}";
      proxyWebsockets = true;
      recommendedProxySettings = true;
      extraConfig = ''
        client_max_body_size 512M;
        proxy_read_timeout 600s;
        proxy_send_timeout 600s;
      '';
    };
  };
}
