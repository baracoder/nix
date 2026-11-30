{
  pkgs,
  ...
}:
{

  nix = {
    package = pkgs.nixVersions.latest;
    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
        "ca-derivations"
      ];
      trusted-users = [
        "root"
        "@wheel"
      ];
      substituters = [
        "https://cache.nixos.org/"
        # llm-agents.nix builds against its own pinned nixpkgs, so its packages
        # only substitute from here.
        "https://cache.numtide.com"
        # Raspberry Pi vendor kernels for voron2 (nixos-raspberrypi input).
        "https://nixos-raspberrypi.cachix.org"
      ];
      trusted-public-keys = [
        "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
        "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
        "nixos-raspberrypi.cachix.org-1:4iMO9LXa8BqhU+Rpg6LQKiGa2lsNh/j2oiYLNOQ5sPI="
      ];
      auto-optimise-store = true;

    };
    gc = {
      options = "--delete-older-than 30d";
    };
  };
  nixpkgs.config.allowUnfree = true;
  nixpkgs.config.android_sdk.accept_license = true;

  nixpkgs.overlays = [
  ];

  #documentation.man.generateCaches = false;

  programs.neovim = {
    enable = true;
    vimAlias = true;
  };

  programs.tack.enable = true;

  environment.systemPackages = with pkgs; [
    my-vim
    # Pre-built tree-sitter parsers for neovim, so LazyVim's nvim-treesitter
    # never needs a C compiler. See pkgs/nvim-treesitter-parsers.nix.
    nvim-treesitter-parsers
    (dotnetCorePackages.combinePackages (
      with pkgs.dotnetCorePackages;
      [
        sdk_10_0
        sdk_9_0
        sdk_8_0
      ]
    ))
  ];

  # directly run the missing commands via nix-shell (without installing anything)
  environment.variables.NIX_AUTO_RUN = "1";

}
