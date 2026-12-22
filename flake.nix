{
  description = "Reusable NixOS modules for a self-hosted family server (Seafile, Immich, Forgejo, Home Assistant, AdGuard)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    # claude-code only: unstable trails master by days. It is a fetched, unfree
    # binary that is never in the cache, so master costs no extra build time.
    # Lock it to a commit at least 3 days old, not to master's head:
    #   nix flake lock --override-input nixpkgs-master github:NixOS/nixpkgs/<rev>
    nixpkgs-master.url = "github:NixOS/nixpkgs/master";
  };

  outputs =
    {
      self,
      nixpkgs,
      nixpkgs-unstable,
      nixpkgs-master,
      ...
    }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      # Instantiated with allowUnfree because some packages pulled from
      # unstable or master (e.g. claude-code) have unfree licenses. The NixOS
      # `nixpkgs.config` option does not apply here, since this package set is
      # created outside the NixOS module evaluation.
      pkgsUnstable = import nixpkgs-unstable {
        inherit system;
        config.allowUnfree = true;
      };
    in
    {
      # The shareable part. Import this from your own private flake and add a
      # local.nix (your Tailscale IP, SSH keys, Storage Box) plus a
      # hardware-configuration.nix. See ./example for a template.
      nixosModules.default = {
        imports = [
          {
            _module.args.pkgsUnstable = pkgsUnstable;
            _module.args.claudeCode =
              (import nixpkgs-master {
                inherit system;
                config.allowUnfree = true;
              }).claude-code;
          }
          ./modules/options.nix
          ./modules/system.nix
          ./modules/adguard-home.nix
          ./modules/base.nix
          ./modules/claude-code.nix
          ./modules/docker.nix
          ./modules/external-storage.nix
          ./modules/firmware-server.nix
          ./modules/forgejo.nix
          ./modules/github-runner.nix
          ./modules/home-assistant.nix
          ./modules/immich.nix
          ./modules/maintenance.nix
          ./modules/miniflux.nix
          ./modules/mosquitto.nix
          ./modules/paperless.nix
          ./modules/print-server.nix
          ./modules/reverse-proxy.nix
          ./modules/seafile.nix
          ./modules/storage.nix
          ./modules/time-server.nix
          ./modules/trmnl.nix
        ];
      };

      # Reference instance, built from placeholder values in ./example. Useful
      # for `nix flake check` and as the canonical reference for a private flake.
      # Do NOT deploy this directly; deploy your own private flake instead.
      #
      # Deliberately named `example` (not `family-server`): so a stray
      # `nixos-rebuild switch --flake .#family-server` in this repo errors out
      # instead of silently deploying placeholder SSH keys onto the real host.
      # It is also tagged `isReferenceInstance`, which makes activation abort
      # outright (see modules/system.nix) as a second line of defence.
      nixosConfigurations.example = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [
          self.nixosModules.default
          ./example/local.nix
          ./example/hardware-configuration.nix
          { server.isReferenceInstance = true; }
        ];
      };

      formatter.${system} = pkgs.nixfmt;
    };
}
