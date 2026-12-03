{ lib, config, ... }:

let
  inherit (lib) mkOption types;
  cfg = config.server;
in
{
  imports = [
    (lib.mkRemovedOptionModule [ "server" "forgejo" "actions" "tokenFile" ] ''
      forgejo-runner no longer registers with a registration token. Each runner
      now connects with a UUID and token under server.forgejo.actions.secretsDir;
      see scripts/create-forgejo-runner-credentials.sh.
    '')
  ];

  options.server = {
    isReferenceInstance = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Marks the placeholder reference instance (nixosConfigurations.example).
        When true, activation aborts immediately (see modules/system.nix) so the
        example config — which carries placeholder SSH keys — can never be
        switched onto a real machine. Leave false in your private config.
      '';
    };

    adminUser = mkOption {
      type = types.str;
      default = "admin";
      description = "Primary administrative (wheel) user.";
    };

    adminSshKeys = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [ "ssh-ed25519 AAAA... you@example.com" ];
      description = ''
        SSH public keys authorized for the admin user.
        Set this in your private config (see ./example/local.nix).
      '';
    };

    adguardDomain = mkOption {
      type = types.str;
      default = "adguard.home.arpa";
    };
    cloudDomain = mkOption {
      type = types.str;
      default = "cloud.home.arpa";
    };
    gitDomain = mkOption {
      type = types.str;
      default = "git.home.arpa";
    };
    homeAssistantDomain = mkOption {
      type = types.str;
      default = "ha.home.arpa";
    };
    photosDomain = mkOption {
      type = types.str;
      default = "photos.home.arpa";
    };
    paperlessDomain = mkOption {
      type = types.str;
      default = "paperless.home.arpa";
    };
    minifluxDomain = mkOption {
      type = types.str;
      default = "rss.home.arpa";
    };
    trmnlDomain = mkOption {
      type = types.str;
      default = "trmnl.home.arpa";
    };
    timeseriesDomain = mkOption {
      type = types.str;
      default = "iot.home.arpa";
    };

    localDomains = mkOption {
      type = types.listOf types.str;
      internal = true;
      readOnly = true;
      default = [
        cfg.adguardDomain
        cfg.cloudDomain
        cfg.gitDomain
        cfg.homeAssistantDomain
        cfg.photosDomain
      ]
      ++ lib.optional cfg.paperless.enable cfg.paperlessDomain
      ++ lib.optional cfg.miniflux.enable cfg.minifluxDomain
      ++ lib.optional cfg.trmnl.enable cfg.trmnlDomain
      ++ lib.optional cfg.smarthomeTimeseries.enable cfg.timeseriesDomain
      ++ lib.optional cfg.firmwareServer.enable cfg.firmwareServer.domain;
      description = ''
        Every hostname this server answers to, derived once so the two places
        that resolve them cannot drift apart: the AdGuard rewrites handed to
        tailnet clients (modules/adguard-home.nix) and the server's own
        /etc/hosts entries (modules/storage.nix). Each kept its own
        hand-maintained copy until 2026-09-15, which is twice now that one of
        them went missing a domain -- the timeseries console out of
        /etc/hosts, Paperless out of the rewrites. Optional services contribute
        a domain only once enabled, matching the `lib.mkIf cfg.enable` guarding
        their vhost.
      '';
    };

    enablePublicTls = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Enable ACME / public HTTPS. Leave off for a private deployment that is
        only reachable over the local network and Tailscale.
      '';
    };

    tailscaleAddress = mkOption {
      type = types.str;
      default = "";
      example = "100.64.0.1";
      description = ''
        Tailscale IP of this server, used for split-horizon DNS answers and
        /etc/hosts entries. Set this in your private config.
      '';
    };

    storage.externalDisk = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Relocate bulk, append-mostly data (Immich originals, Seafile files)
          onto a separate external disk via bind mounts, keeping the OS,
          databases, and caches on the internal disk. The service paths under
          /srv are unchanged, so backups and modules need no further edits.
        '';
      };
      device = mkOption {
        type = types.str;
        default = "";
        example = "/dev/disk/by-uuid/123e4567-e89b-12d3-a456-426614174000";
        description = ''
          Block device for the external disk. This is machine-specific — set it
          in your PRIVATE config, not the shared repo. Prefer a stable
          /dev/disk/by-uuid/... path (find it with `lsblk -f` or `blkid`).
        '';
      };
      fsType = mkOption {
        type = types.str;
        default = "ext4";
        description = "Filesystem type of the external disk.";
      };
      mountPoint = mkOption {
        type = types.str;
        default = "/srv/external";
        description = "Where the external disk itself is mounted.";
      };
      datasets = mkOption {
        type = types.listOf types.str;
        default = [
          "/srv/immich-originals"
          "/srv/seafile"
        ];
        description = ''
          Existing /srv data directories to relocate onto the external disk.
          Each PATH is bind-mounted from <mountPoint>/<basename PATH>, so
          /srv/immich-originals lives at <mountPoint>/immich-originals on the
          external disk. Databases are deliberately left off this list.
        '';
      };
    };

    miniflux = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Enable Miniflux (RSS reader) with a local PostgreSQL database and no
          files under /srv. Requires admin credentials at
          adminCredentialsFile.
        '';
      };
      adminCredentialsFile = mkOption {
        type = types.str;
        default = "/var/lib/secrets/miniflux-admin";
        description = ''
          Environment file with ADMIN_USERNAME= and ADMIN_PASSWORD= lines for
          the initial Miniflux admin. Kept on the server, not in the Nix store.
        '';
      };
    };

    paperless = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Enable Paperless-ngx (OCR document management) with its data under
          /srv/paperless and a local PostgreSQL database. Requires an admin
          password at passwordFile.
        '';
      };
      passwordFile = mkOption {
        type = types.str;
        default = "/var/lib/secrets/paperless-admin-password";
        description = ''
          File containing the Paperless admin user's password (plain text, one
          line). Kept on the server, not in the Nix store.
        '';
      };
      ocrLanguage = mkOption {
        type = types.str;
        default = "eng";
        example = "deu+eng";
        description = ''
          Tesseract OCR language(s); the matching language packs are installed
          automatically. Combine with '+', most-used first.
        '';
      };
    };

    firmwareServer = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Serve firmware images to the sensor fleet over plain HTTP, so a node
          can update itself over the air instead of being reached with a cable.

          The images are static files under `root`; what makes an update happen
          is a retained MQTT message naming a version, a URL and a SHA-256 (see
          docs/ota.md in rs-smarthome-nodes). Nothing here publishes that
          message, and nothing here builds an image — this is a directory and a
          vhost, and that is the whole of it.
        '';
      };
      domain = mkOption {
        type = types.str;
        default = "fw.home.arpa";
        description = "Hostname the images are served under.";
      };
      addresses = mkOption {
        type = types.listOf types.str;
        default = [ ];
        example = [ "192.168.1.67" ];
        description = ''
          Extra `server_name` entries for clients that address this machine by
          IP. The sensor nodes are exactly that: they carry no DNS resolver, so
          they send the dotted quad as their `Host` header, which matches no
          named vhost. Leave empty and the nodes get whichever vhost nginx
          happens to treat as the default — which is not this one.
        '';
      };
      root = mkOption {
        type = types.str;
        default = "/var/lib/smarthome-firmware";
        description = ''
          Directory served at `/fw/`, owned by `adminUser` so images can be
          copied in over SSH without root. Put an image here and it is
          fetchable; nothing prunes it.
        '';
      };
    };

    smarthomeTimeseries = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Archive the sensor fleet's MQTT readings into QuestDB and serve the
          history dashboard. Home Assistant already sees the same readings and
          keeps them for days; this keeps them for years, which is what the
          questions the fleet was built for need.

          Brings up QuestDB on this machine as well, since nixpkgs ships the
          package but no service. Needs the broker password at
          /var/lib/secrets/mosquitto-archiver-password and the `archiver` user
          on mosquitto (both created by modules/mosquitto.nix + by hand, see
          secrets/README.md).

          The service itself is not defined here. It comes from the fleet's
          deployment, whose NixOS module the private flake imports beside this
          module set; these options stay here because the backup
          (maintenance.nix) and the local DNS (localDomains) need to know
          whether it is on. Enabling this without that module fails
          evaluation on `services.smarthome-timeseries`.
        '';
      };
      retention = mkOption {
        type = types.str;
        default = "3y";
        example = "5y";
        description = ''
          How long readings are kept, as a QuestDB table TTL. Expiry happens a
          whole partition at a time, so this must be a whole number of days or
          coarser: H(OURS), D(AYS), W(EEKS), M(ONTHS), Y(EARS). Empty keeps
          everything.

          Three years is about a gigabyte for this fleet; see
          docs/long-term-history.md in rs-smarthome-nodes for the measurement
          behind that figure.
        '';
      };
      port = mkOption {
        type = types.port;
        default = 8087;
        description = ''
          Loopback port for the dashboard. Reached through nginx on
          timeseriesDomain; the service has no authentication of its own, so it
          never binds anything but loopback.
        '';
      };
    };

    trmnl = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Run Terminus, the self-hosted TRMNL server (BYOS), as a Podman stack
          with its own PostgreSQL and Valkey under /srv/trmnl. E-paper devices
          are pointed at it instead of trmnl.app by entering apiUri as the
          custom server URL in the device's WiFi captive portal. Requires
          secrets at secretsFile (see scripts/create-trmnl-secrets.sh).
        '';
      };
      apiUri = mkOption {
        type = types.str;
        default = "";
        example = "http://192.168.1.10:2300";
        description = ''
          Base URL the *device* uses to reach Terminus, including the port.
          Terminus builds the image URLs it hands out from this value, so it
          must be reachable from the LAN: a TRMNL device is not on the tailnet
          and cannot resolve or route the tailscaleAddress the other services
          use. A plain LAN IP is the reliable choice; a hostname only works if
          the device's DHCP-provided DNS resolves it to the LAN address.
          Changing it later means re-running the device's captive portal.
        '';
      };
      listenAddress = mkOption {
        type = types.str;
        default = "0.0.0.0";
        description = ''
          Host address the Terminus web container publishes on. Defaults to all
          interfaces because the device has to reach it directly; narrow it to
          the LAN IP if the machine has interfaces that should not serve it.
          The nginx vhost on trmnlDomain always proxies via loopback.
        '';
      };
      openFirewall = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Open TCP 2300 so devices on the LAN can reach Terminus. Without it the
          device cannot fetch its screen, so this defaults on; turn it off only
          if you front Terminus with something else that is already reachable.
        '';
      };
      imageTag = mkOption {
        type = types.str;
        default = "latest";
        example = "1.0.0";
        description = ''
          Tag of ghcr.io/usetrmnl/terminus to run. Pin this before an upgrade
          you care about: the container applies database migrations on start,
          and a NixOS rollback does not undo them.
        '';
      };
      secretsFile = mkOption {
        type = types.str;
        default = "/var/lib/secrets/trmnl.env";
        description = ''
          systemd EnvironmentFile holding APP_SECRET, POSTGRES_PASSWORD,
          DATABASE_URL, and KEYVALUE_URL. Kept on the server, not in the Nix
          store; generate it with scripts/create-trmnl-secrets.sh.
        '';
      };
    };

    githubRunner = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Run GitHub Actions self-hosted runners for private repositories in an
          isolated NixOS container (systemd-nspawn). The container has its own
          root file system (no /home, no /srv, no secrets except the runner
          token), reaches the internet through NAT but nothing on the LAN, the
          tailnet or the host, and is capped in memory and CPU so the family
          services keep priority. See docs/github-runner.md.
        '';
      };
      repos = mkOption {
        type = types.listOf types.str;
        default = [ ];
        example = [ "jrhahn/drinklight" ];
        description = ''
          Repositories (owner/name) that get one runner each. Only private
          repositories: on a public one, a fork's pull request could run code
          here.
        '';
      };
      tokenDir = mkOption {
        type = types.str;
        default = "/var/lib/secrets/github-runner";
        description = ''
          Directory with one registration token per repository, named after
          the repository with "/" replaced by "-" (e.g. jrhahn-drinklight).
          Bind-mounted read-only into the container. Use the short-lived
          registration token from Settings -> Actions -> Runners -> New
          self-hosted runner rather than a personal access token, which would
          need admin rights on the repository.
        '';
      };
      label = mkOption {
        type = types.str;
        default = "home-nixos";
        description = ''
          Label the runners register with; workflows select them with
          `runs-on: home-nixos`.
        '';
      };
      memoryMax = mkOption {
        type = types.str;
        default = "3G";
        description = "Hard memory limit of the whole container (systemd MemoryMax).";
      };
      cpuQuota = mkOption {
        type = types.str;
        default = "200%";
        description = "CPU limit of the whole container (systemd CPUQuota; 100% = one core).";
      };
      externalInterface = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "enp1s0";
        description = ''
          Uplink interface for the container's NAT. null masquerades on every
          interface, which is fine for a single uplink.
        '';
      };
    };

    printServer = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Run a CUPS print server for the USB-attached Brother TD-2020 label
          printer, shared to the LAN and tailnet and advertised over mDNS. Pulls
          in Brother's proprietary (unfree) TD-2020 driver.
        '';
      };
      printerName = mkOption {
        type = types.str;
        default = "TD-2020";
        description = "CUPS queue name for the label printer.";
      };
      deviceUri = mkOption {
        type = types.str;
        default = "usb://Brother/TD-2020";
        example = "usb://Brother/TD-2020?serial=000J2G377396";
        description = ''
          CUPS device URI for the printer. The serial-suffixed form is the most
          reliable for a USB printer; find the exact value with `lpinfo -v`
          after the server is up, and set it in your private config.
        '';
      };
      mediaSize = mkOption {
        type = types.str;
        default = "";
        example = "51x26";
        description = ''
          Default label media size for the queue, as a PageSize name from the
          driver's PPD (`lpoptions -p <queue> -l` lists them; the TD-2020 PPD
          has e.g. 30x30, 50x30, 51x26, 60x60). The TD-2020 does not sense the
          loaded roll, so set this to match your labels. Empty leaves the PPD
          default. This is what the queue rasterises to, so remote clients that
          send a plain PDF still get the right label size.
        '';
      };
    };

    forgejo.actions = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Enable Forgejo Actions and run a local forgejo-runner that executes
          jobs in containers via Podman. Requires each runner's credentials
          under secretsDir (see scripts/create-forgejo-runner-credentials.sh).
        '';
      };
      secretsDir = mkOption {
        type = types.str;
        default = "/var/lib/secrets/forgejo-runner";
        description = ''
          One directory per runner instance (`default` and each label of
          deviceRunners) holding the files `uuid` and `token` that the runner
          connects to Forgejo with. Kept on the server, not in the Nix store.
        '';
      };
      deviceRunners = mkOption {
        type = types.attrsOf types.str;
        default = { };
        example = {
          esp32c3-bench = "AC:27:6E:7E:5F:7C";
        };
        description = ''
          Boards on this server's USB for hardware-in-the-loop jobs: a runner
          label, mapped to the USB serial number of the board's serial port
          (`udevadm info /dev/ttyACM0 | grep ID_SERIAL_SHORT`). Each gets its
          own runner that takes only jobs with `runs-on: <label>` and passes
          the board into their containers as /dev/ttyACM0. The other runners
          never see it, and a missing board fails only these jobs.
        '';
      };
    };

    backups.aiTrainer = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Fetch the ai-trainer backup from its own host and include it in the
          family Borg jobs.

          Pulled rather than pushed, which is the point of doing it from here:
          the production host then holds no Storage Box credentials, so a
          compromise of it cannot reach or delete the backups of the data it was
          holding. The cost is that this server has to be up for a backup to
          happen, which the staleness check and the failure mail cover.

          The artefacts arrive already encrypted with their own GPG passphrase
          (ai-trainer's scripts/backup.sh), so this server can store ai-trainer's
          secrets bundle without being able to read it.
        '';
      };
      host = mkOption {
        type = types.str;
        default = "";
        example = "trainlikea.pro";
        description = "Host running ai-trainer, reachable over SSH from here.";
      };
      user = mkOption {
        type = types.str;
        default = "root";
        description = ''
          SSH user on that host. Needs to read its .env (mode 0600, root-owned)
          and talk to Docker, hence root by default — constrain the key with a
          forced command rather than widening the account. ai-trainer ships
          scripts/backup-over-ssh.sh for exactly that.
        '';
      };
      sshKeyFile = mkOption {
        type = types.str;
        default = "/var/lib/secrets/ai-trainer-backup-ed25519";
        description = "SSH key for that host, kept on the server, not in the Nix store.";
      };
      remoteDir = mkOption {
        type = types.str;
        default = "/var/backups/ai-trainer";
        description = "Where backup.sh writes its artefacts on the remote host.";
      };
      localDir = mkOption {
        type = types.str;
        default = "/srv/backups/ai-trainer";
        description = ''
          Where they land here. Added to the family Borg paths, following the
          same "dump to a directory, let borg pick it up" shape as
          /srv/backups/database-dumps.
        '';
      };
      startAt = mkOption {
        type = types.str;
        default = "03:30";
        description = ''
          Before the 04:00 local job, so each night's Borg run carries that
          night's artefacts. Deliberately not hooked into the jobs' preHooks:
          that would run a pg_dump on the production host twice a night, once
          for each Borg job.
        '';
      };
      keepDays = mkOption {
        type = types.int;
        default = 14;
        description = ''
          How long fetched artefacts stay here. Borg has its own retention
          (7 daily / 4 weekly / 12 monthly); this only bounds the staging copy.
        '';
      };
    };

    backups.hetzner = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = "Send a second Borg copy to a Hetzner Storage Box.";
      };
      user = mkOption {
        type = types.str;
        default = "";
        example = "u123456";
      };
      host = mkOption {
        type = types.str;
        default = "";
        example = "u123456.your-storagebox.de";
      };
      repoPrefix = mkOption {
        type = types.str;
        default = "borg/home-server";
      };
      sshKeyFile = mkOption {
        type = types.str;
        default = "/var/lib/secrets/borg-hetzner-ed25519";
        description = "Path to the Borg SSH key on the server (not in the Nix store).";
      };
      passphraseFile = mkOption {
        type = types.str;
        default = "/var/lib/secrets/borg-hetzner-passphrase";
        description = "Path to the Borg passphrase on the server (not in the Nix store).";
      };
    };

    backups.notify = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = "Email a summary after each Hetzner backup job (and on failure).";
      };
      onSuccess = mkOption {
        type = types.bool;
        default = true;
        description = "Email on success too. If false, only failures are sent.";
      };
      to = mkOption {
        type = types.str;
        default = "";
        example = "me@example.com";
      };
      from = mkOption {
        type = types.str;
        default = "";
        description = "Sender address. For Gmail this must equal smtpUser.";
      };
      smtpHost = mkOption {
        type = types.str;
        default = "";
        example = "smtp.gmail.com";
      };
      smtpPort = mkOption {
        type = types.port;
        default = 587;
      };
      smtpUser = mkOption {
        type = types.str;
        default = "";
        example = "me@gmail.com";
      };
      passwordFile = mkOption {
        type = types.str;
        default = "/var/lib/secrets/msmtp-password";
        description = "Path to the SMTP password / Gmail App Password (not in the Nix store).";
      };
    };
  };

  config = {
    # Keep the existing `{ server, ... }:` module argument working without
    # rewriting every module to read config.server directly.
    _module.args.server = cfg;

    assertions = [
      {
        assertion = cfg.tailscaleAddress != "";
        message = "server.tailscaleAddress must be set in your private config (see ./example/local.nix).";
      }
      {
        assertion = !cfg.storage.externalDisk.enable || cfg.storage.externalDisk.device != "";
        message = "server.storage.externalDisk.enable requires server.storage.externalDisk.device (set it in your private config, e.g. /dev/disk/by-uuid/...).";
      }
      {
        assertion = !cfg.trmnl.enable || cfg.trmnl.apiUri != "";
        message = "server.trmnl.enable requires server.trmnl.apiUri (the LAN URL the device connects to, e.g. http://192.168.1.10:2300).";
      }
      {
        assertion =
          !cfg.backups.hetzner.enable || (cfg.backups.hetzner.user != "" && cfg.backups.hetzner.host != "");
        message = "server.backups.hetzner.enable requires server.backups.hetzner.user and .host to be set.";
      }
      {
        assertion =
          !cfg.backups.notify.enable
          || (
            cfg.backups.notify.to != ""
            && cfg.backups.notify.from != ""
            && cfg.backups.notify.smtpHost != ""
            && cfg.backups.notify.smtpUser != ""
          );
        message = "server.backups.notify.enable requires to, from, smtpHost, and smtpUser to be set.";
      }
      {
        assertion = !cfg.backups.aiTrainer.enable || cfg.backups.aiTrainer.host != "";
        message = "server.backups.aiTrainer.enable requires server.backups.aiTrainer.host to be set.";
      }
      {
        # Fetching it here and not sending it anywhere would leave the only copy
        # on the same disk as everything else, which is not a backup of a remote
        # host — it is a second local copy that one disk failure takes with it.
        assertion = !cfg.backups.aiTrainer.enable || cfg.backups.hetzner.enable;
        message = "server.backups.aiTrainer.enable needs server.backups.hetzner.enable: the fetched artefacts leave this machine through the family Borg job, and without the Storage Box they never leave it at all.";
      }
    ];
  };
}
