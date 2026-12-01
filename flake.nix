{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  inputs.nixos-hardware.url = "github:NixOS/nixos-hardware/master";
  # inputs.nixpkgs-xr.url = "github:nix-community/nixpkgs-xr";
  inputs.nixpkgs-patcher.url = "github:gepbird/nixpkgs-patcher";
  inputs.aspire.url = "github:microsoft/aspire/v13.6.4";
  inputs.aspire.inputs.nixpkgs.follows = "nixpkgs";
  inputs.llm-agents.url = "github:numtide/llm-agents.nix";
  # Raspberry Pi vendor kernel/firmware + bootloader for voron2. Deliberately
  # NOT following our nixpkgs: it pins a stable release and its binary cache
  # only has the vendor kernel built against that pin.
  inputs.nixos-raspberrypi.url = "github:nvmd/nixos-raspberrypi/main";

  # Applying an unmerged nixpkgs PR: nixpkgs-patcher picks up every input
  # whose name starts with "nixpkgs-patch-" and applies it to nixpkgs.
  # Name it after what the PR actually does, and remove it once the PR is
  # merged (otherwise the patch fails to apply / double-applies).
  #
  # # https://github.com/NixOS/nixpkgs/pull/<PR_NUMBER> — <PR title>
  # inputs.nixpkgs-patch-<short-description-of-pr> = {
  #   url = "https://github.com/NixOS/nixpkgs/pull/<PR_NUMBER>.diff";
  #   flake = false;
  # };
  inputs.nixpkgs-patch-rider = {
    url = "https://patch-diff.githubusercontent.com/raw/NixOS/nixpkgs/pull/593357.diff";
    flake = false;

  };

  outputs =
    {
      self,
      nixpkgs,
      nixos-hardware,
      # nixpkgs-xr,
      nixpkgs-patcher,
      ...
    }@inputs:
    {
      overlays.default = import ./overlays/local.nix;

      legacyPackages = nixpkgs.legacyPackages;

      devShells.x86_64-linux.firmware = import ./firmware-analysis/shell.nix {
        pkgs = import nixpkgs {
          system = "x86_64-linux";
          overlays = [ self.overlays.default ];
        };
      };
      nixosConfigurations = {
        hal = nixpkgs-patcher.lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = inputs;

          modules = [
            ./modules/common.nix
            ./modules/linux.nix
            ./modules/common-packages
            ./modules/gnome
            ./modules/gaming
            ./modules/linzone-hub
            ./modules/vds
            ./modules/ionwl
            ./machines/hal
            nixpkgs.nixosModules.notDetected
            nixos-hardware.nixosModules.common-pc-laptop
            nixos-hardware.nixosModules.common-pc-laptop-ssd
            nixos-hardware.nixosModules.common-hidpi
            nixos-hardware.nixosModules.common-cpu-amd
            nixos-hardware.nixosModules.common-cpu-amd-pstate
            nixos-hardware.nixosModules.common-gpu-amd
            {
              nixpkgs.overlays = [
                self.overlays.default
                (final: prev: {
                  # Currently all are recent enough
                  # wivrn = nixpkgs-xr.packages.x86_64-linux.wivrn;
                  # xrizer = nixpkgs-xr.packages.x86_64-linux.xrizer;
                  # wlx-overlay-s = nixpkgs-xr.packages.x86_64-linux.wlx-overlay-s;
                })
              ];
            }
          ];
        };

        killswitch = nixpkgs-patcher.lib.nixosSystem {
          specialArgs = inputs;
          system = "x86_64-linux";
          modules = [
            ./modules/common.nix
            ./modules/linux.nix
            ./modules/common-packages
            ./modules/gnome
            ./modules/falcon-sensor
            ./machines/killswitch
            nixos-hardware.nixosModules.lenovo-thinkpad-x1-11th-gen
            {
              nixpkgs.overlays = [
                self.overlays.default
              ];
            }
          ];

        };

        # Voron 2.4 printer host (Raspberry Pi 4). Runs on nixos-raspberrypi's
        # nixpkgs (stable), not ours. SD image:
        #   nix build .#nixosConfigurations.voron2.config.system.build.sdImage
        voron2 = inputs.nixos-raspberrypi.lib.nixosSystem {
          modules = [ ./machines/voron2 ];
        };

        iso-minimal = nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          modules = [
            "${nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-minimal-new-kernel-no-zfs.nix"
            ./machines/iso-minimal
          ];
        };
      };
    };
}
