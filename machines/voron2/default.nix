# Voron 2.4 R2 printer host: Raspberry Pi 4B + official 7" DSI touchscreen,
# USB CAN adapter (gs_usb), Logitech C615 webcam.
#
# The Klipper printer config itself lives in ~/src/voron24r2 and is rsynced to
# /home/pi/printer_data/config (Klipper runs with mutableConfig so SAVE_CONFIG
# keeps working). See klipper.nix for the service stack.
#
# Bootstrap: scripts/voron2-backup + scripts/voron2-flash-sd (see README).
# Update:    nixos-rebuild switch --flake .#voron2 --target-host pi@voron2.local --sudo
{
  config,
  lib,
  pkgs,
  nixos-raspberrypi,
  ...
}:
{
  imports = with nixos-raspberrypi.nixosModules; [
    raspberry-pi-4.base
    raspberry-pi-4.display-vc4
    # Same config is used for the SD image and for later deploys; the image
    # module only adds the NIXOS_SD/FIRMWARE filesystems and first-boot resize.
    sd-image
    ./klipper.nix
    ./plymouth.nix
    ./tools.nix
  ];

  system.stateVersion = "26.05";

  networking.hostName = "voron2";
  time.timeZone = "Europe/Berlin";
  i18n.defaultLocale = "en_GB.UTF-8";
  # Small locale archive (the full one isn't cached in this variant and is
  # slow to build under qemu).
  i18n.supportedLocales = [
    "en_GB.UTF-8/UTF-8"
    "en_US.UTF-8/UTF-8"
  ];

  # --- Boot ---------------------------------------------------------------
  # Firmware loads the kernel directly (no U-Boot); generational, see
  # nixos-raspberrypi README. Older generations: os_prefix= in config.txt.
  boot.loader.raspberry-pi.bootloader = "kernel";
  sdImage.compressImage = false;
  # profiles/base.nix (via sd-image) enables ZFS; it's unused and would mean
  # building the ZFS module for the vendor kernel.
  boot.supportedFilesystems.zfs = lib.mkForce false;

  # config.txt defaults (vc4-kms-v3d, display_auto_detect, camera_auto_detect)
  # come from nixos-raspberrypi and match Raspberry Pi OS. display_auto_detect
  # loads vc4-kms-dsi-7inch for the official touchscreen.
  #
  # The USB CAN adapter is plugged into the USB-C port; put that controller
  # (dwc2) into host mode, as the old Raspberry Pi OS config.txt did.
  hardware.raspberry-pi.config.all.dt-overlays.dwc2 = {
    enable = true;
    params.dr_mode = {
      enable = true;
      value = "host";
    };
  };

  # --- Network ------------------------------------------------------------
  networking.useNetworkd = true;
  networking.wireless = {
    enable = true;
    # Not in git. Written onto the SD card by scripts/voron2-flash-sd:
    #   psk_home=<passphrase>
    secretsFile = "/var/lib/secrets/wireless.conf";
    networks."WLAN-Kabel" = {
      pskRaw = "ext:psk_home";
      # WPA2 only. The router also offers WPA3 (SAE), which wpa_supplicant
      # prefers, but on the Pi's CYW43455 SAE goes through the firmware's
      # external-auth path and intermittently fails at boot ("brcmf_cyw_mgmt_tx:
      # TX Auth frame operation is timedout"), with retries failing the same
      # way. WPA2-PSK is what Raspberry Pi OS used reliably for years.
      authProtocols = [ "WPA-PSK" ];
    };
    extraConfig = "country=DE";
  };
  # wpa_supplicant runs as its own (dynamically numbered) user, so the flash
  # script can only write the file as root; hand it over at boot.
  systemd.tmpfiles.rules = [
    "z /var/lib/secrets 0711 root root -"
    "z /var/lib/secrets/wireless.conf 0600 wpa_supplicant wpa_supplicant -"
  ];
  # Raspbian's dhcpcd used a MAC-based client id; keep that so the router
  # hands out the same 192.168.1.199 lease.
  systemd.network.networks."30-wlan0" = {
    matchConfig.Name = "wlan0";
    networkConfig.DHCP = "yes";
    dhcpV4Config.ClientIdentifier = "mac";
  };
  # USB CAN adapter (gs_usb): toolhead (EBB), main MCU and Cartographer.
  systemd.network.links."40-can" = {
    matchConfig.Type = "can";
    linkConfig.TransmitQueueLength = 1024;
  };
  systemd.network.networks."40-can0" = {
    matchConfig.Name = "can0";
    canConfig.BitRate = "1M";
    linkConfig.RequiredForOnline = "no";
  };
  systemd.network.wait-online.anyInterface = true;

  services.avahi = {
    enable = true;
    nssmdns4 = true;
    publish = {
      enable = true;
      addresses = true;
    };
  };

  # --- Users / access -----------------------------------------------------
  # Klipper, Moonraker and KlipperScreen all run as `pi`, like on Raspberry Pi
  # OS, so rsync'd config files and SAVE_CONFIG share one owner.
  users.groups.pi.gid = 1000;
  users.users.pi = {
    isNormalUser = true;
    uid = 1000;
    group = "pi";
    extraGroups = [
      "wheel"
      "dialout"
      "video"
      "input"
      "users"
    ];
    openssh.authorizedKeys.keys = [
      "ssh-rsa AAAAB3NzaC1yc2EAAAABIwAAAQEAu15bVlKKQjOWWO9Vzy5ZVCHKKaqlX9w1A/aphQYwpJf2amcjvMHcGMfmgO7+S0Z6a4zKpxfAyTUQKuyHpvi1v46FZMFUkMMWhwcEiQc+j0PGjlXbn1pMHkA23RB/Jw0a4llX6YNoZM3XzRdO3OJbCJ8hBV/HgzSjfYYby6AawygKRMKAApRWj9oGZqamq0WWWG3lFerYKDnes9uZuLtxvDNN07x4XUXxWBb0A04ER0gsjFis06+d+8aQaupLOTmRfESnPvpIOGLlcNQgDqBPFIrRDESiQSnxkcpf2eTnA4hc+1JGUY1bNW+1CovuYVyjEUQ1jZsRCRa84BKSAV21Fw== bara@hal-id_rsa"
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQC2uZzO29aQnZP6S85giV/BrdUPg/yvi9lxYNcosozPY1fzsNR6WVsNiU1YdtCWxyZPehY/mMXgII1/iepSHjKXHcELVBhtAhbO9gIuC3e3PvadPqEL566RlG+CSoBl2avHHhULo4jFKoDUtlDIYKtk27K6/m94re3WJTmd6pmQtoxYUhaFkEU8C9cIiWwx0I535MiapPWJ++ZPOLlMKPNOND3kdbGBElzbmu72sa8pkt3BloUOT4lmUMo1wuuZpolUBsmuUuNH41/+bxOkzp/67eCriY1OhUkuuCp6Ddbr68jnQ9RKCAjgFcnj75qdokLuQ1ALvqQNCQa8gXHYWm4suo0l0EE5p697V0URamTj0rAHwzTAXZ1Udbe3kqRSdJRd5mO/KSIeR+8IKpFNeganhk5ICaD/I/MZ8hdUChvZYMMKBMchLdpQdS5ngUzuurqMszD2TbDy+N52tyfbIdGKL4QjPih6eVFoGFBVkj3D9y2UZddQ03MgLWf/mbrA1Zk= bara@hal"
    ];
  };
  # Needed for `nixos-rebuild --target-host pi@... --sudo`.
  security.sudo.wheelNeedsPassword = false;

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    trusted-users = [ "@wheel" ];
  };
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };

  # --- Misc ---------------------------------------------------------------
  # SD card: keep the journal in RAM-friendly bounds.
  services.journald.extraConfig = "SystemMaxUse=200M";
  zramSwap.enable = true;
  # Klipper is latency sensitive (MCU "Timer too close" shutdowns); avoid
  # schedutil frequency switching, as Klipper recommends for SBC hosts.
  # Kernel parameter rather than powerManagement.cpuFreqGovernor, which pulls
  # in cpupower built for the vendor kernel (uncached, slow under qemu).
  boot.kernelParams = [ "cpufreq.default_governor=performance" ];

  documentation.enable = false;

  environment.systemPackages = with pkgs; [
    can-utils
    usbutils
    git
    htop
    rsync
    v4l-utils
    # flash_can.py etc. for MCU firmware updates over CAN/USB
    (python3.withPackages (ps: [
      ps.pyserial
      ps.python-can
    ]))
    dfu-util
  ];
}
