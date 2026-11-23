# Klipper + Moonraker + Fluidd + KlipperScreen + webcam for voron2.
#
# Layout matches what KIAUH/Raspberry Pi OS used, so the voron24r2 repo's
# apply.sh/fetch.sh and moonraker's DB/history carry over unchanged:
#
#   /home/pi/printer_data/{config,gcodes,logs,database}
#
# Versions of Klipper, Moonraker, Fluidd and the Klipper extras are pinned in
# pins.json (initially the exact commits from the old Raspberry Pi OS install,
# 2026-11-21). Bump with scripts/voron2-bump, then deploy; if Klipper reports
# an MCU protocol mismatch afterwards, reflash the MCUs.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  user = "pi";
  group = "pi";
  dataDir = "/home/pi/printer_data";

  pins = lib.importJSON ./pins.json;
  fetchPin =
    name:
    let
      p = pins.${name};
      owner-repo = lib.splitString "/" p.github;
    in
    pkgs.fetchFromGitHub {
      owner = lib.elemAt owner-repo 0;
      repo = lib.elemAt owner-repo 1;
      inherit (p) rev hash;
    };

  # --- Klipper extras ------------------------------------------------------
  led-effect-src = fetchPin "led_effect";
  tmc-autotune-src = fetchPin "tmc_autotune";
  trad-rack-src = fetchPin "trad_rack";

  cartographer-plugin =
    ps:
    ps.buildPythonPackage rec {
      pname = pins.cartographer.pypi;
      inherit (pins.cartographer) version;
      format = "wheel";
      src = ps.fetchPypi {
        inherit pname version;
        inherit (pins.cartographer) hash;
        format = "wheel";
        dist = "py3";
        python = "py3";
      };
      dependencies = [
        ps.typing-extensions
        ps.scipy
      ];
    };

  klipperVersion = pins.klipper.version;
  klipper =
    (pkgs.klipper.override {
      extraPythonPackages = ps: [
        (cartographer-plugin ps)
        ps.scipy
      ];
    }).overrideAttrs
      (old: {
        version = klipperVersion;
        src = fetchPin "klipper";
        postInstall = (old.postInstall or "") + ''
          echo "${klipperVersion}-NixOS" > $out/lib/klipper/.version

          extras=$out/lib/klipper/extras
          cp ${led-effect-src}/src/led_effect.py $extras/
          cp ${tmc-autotune-src}/{autotune_tmc.py,motor_constants.py,motor_database.cfg} $extras/
          cp ${trad-rack-src}/Kalico/klippy_module/trad_rack.py $extras/
          # What cartographer's installer drops into klippy/extras.
          echo 'from cartographer.extra import *' > $extras/cartographer.py
        '';
      });

  moonraker = pkgs.moonraker.overrideAttrs {
    inherit (pins.moonraker) version;
    src = fetchPin "moonraker";
  };

  # Release build (nixpkgs stable lags behind).
  fluidd = pkgs.stdenvNoCC.mkDerivation rec {
    pname = "fluidd";
    inherit (pins.fluidd) version;
    src = pkgs.fetchzip {
      url = "https://github.com/${pins.fluidd.github}/releases/download/v${version}/fluidd.zip";
      inherit (pins.fluidd) hash;
      stripRoot = false;
    };
    installPhase = ''
      mkdir -p $out/share/fluidd
      cp -r . $out/share/fluidd/htdocs
    '';
  };

  klipperscreen = pkgs.klipperscreen;
  # KlipperScreen needs ~3.5s (Python/GTK start) after cage takes over the
  # display from Plymouth. Show the boot splash as a still in the meantime:
  # cage stacks the newest window on top, so KlipperScreen simply covers it.
  # The viewer is killed once KlipperScreen has long been up.
  klipperscreenLauncher = pkgs.writeShellScript "klipperscreen" ''
    if [ -e /etc/voron2/splash.png ]; then
      ${pkgs.imv}/bin/imv -f -s none -b 000000 /etc/voron2/splash.png &
      splash=$!
      (sleep 60; kill "$splash" 2>/dev/null) &
    fi
    exec ${klipperscreen}/bin/KlipperScreen \
      -c ${dataDir}/config/KlipperScreen.conf \
      -l ${dataDir}/logs/KlipperScreen.log
  '';
in
{
  # (dataDir itself is created by the moonraker module.)
  systemd.tmpfiles.rules = map (d: "d ${dataDir}/${d} 0755 ${user} ${group} - -") [
    "config"
    "gcodes"
    "logs"
    "database"
  ]
  ++ [
    # Old Raspberry Pi OS paths, still used by printer.cfg (virtual_sdcard,
    # save_variables) and by voron24r2's apply.sh/fetch.sh.
    "L /home/pi/klipper_config - - - - ${dataDir}/config"
    "L /home/pi/gcode_files - - - - ${dataDir}/gcodes"
  ];

  # --- Klipper -------------------------------------------------------------
  services.klipper = {
    enable = true;
    package = klipper;
    inherit user group;
    configDir = "${dataDir}/config";
    # printer.cfg is managed from ~/src/voron24r2 (apply.sh) + SAVE_CONFIG.
    mutableConfig = true;
    # Only used if printer.cfg does not exist yet (fresh card without backup).
    configFile = pkgs.writeText "printer.cfg" ''
      # Placeholder. Run ./apply.sh from the voron24r2 repo.
      [printer]
      kinematics: none
      max_velocity: 1
      max_accel: 1
    '';
    logFile = "${dataDir}/logs/klippy.log";
    # voron24r2/apply.sh does `echo FIRMWARE_RESTART | ssh ... tee /tmp/printer`.
    inputTTY = "/tmp/printer";
  };
  systemd.services.klipper = {
    # CAN MCUs need can0 up before klippy connects.
    after = [ "systemd-networkd.service" ];
    wants = [ "systemd-networkd.service" ];
  };

  # --- Moonraker -----------------------------------------------------------
  services.moonraker = {
    enable = true;
    package = moonraker;
    inherit user group;
    stateDir = dataDir;
    address = "0.0.0.0";
    port = 7125;
    # Reboot/shutdown and service restarts from Fluidd/KlipperScreen.
    allowSystemControl = true;
    settings = {
      file_manager = { };
      data_store = {
        temperature_store_size = 600;
        gcode_store_size = 1000;
      };
      authorization = {
        force_logins = true;
        cors_domains = [
          "*.local"
          "*.lan"
        ];
        trusted_clients = [
          "10.0.0.0/8"
          "127.0.0.0/8"
          "169.254.0.0/16"
          "172.16.0.0/12"
          "192.168.0.0/16"
          "FE80::/10"
          "::1/128"
        ];
      };
      octoprint_compat = { };
      history = { };
      spoolman = {
        server = "http://192.168.1.3:7912";
        sync_rate = 5;
      };
      # KlipperScreen/klippy services are managed by NixOS, so no
      # [update_manager] sections.
    };
  };

  # --- Fluidd + webcam -----------------------------------------------------
  services.fluidd = {
    enable = true;
    package = fluidd;
    nginx.locations."/webcam/".proxyPass = "http://127.0.0.1:8080/";
  };
  # Gcode uploads; nginx defaults to 1M.
  services.nginx.clientMaxBodySize = "0";

  # Replaces mjpg-streamer/webcamd. ustreamer also answers the mjpg-streamer
  # style /?action=stream and /?action=snapshot URLs, so the camera entry in
  # Fluidd's (migrated) settings keeps working.
  services.ustreamer = {
    enable = true;
    device = "/dev/v4l/by-id/usb-046d_HD_Webcam_C615_84D534E0-video-index0";
    listenAddress = "127.0.0.1:8080";
    extraArgs = [
      "--resolution=1280x720"
      "--format=MJPEG"
      "--encoder=HW"
      "--desired-fps=15"
    ];
  };
  # The module sets DeviceAllow=<device>; systemd resolves that path once at
  # unit start, and at boot the by-id symlink isn't there yet, so the cgroup
  # blocks /dev/video0 ("No access to capture device"). Allow the v4l class.
  systemd.services.ustreamer.serviceConfig.DeviceAllow = lib.mkForce [ "char-video4linux rw" ];

  networking.firewall.allowedTCPPorts = [
    80
    7125
  ];

  # --- KlipperScreen on the DSI touchscreen ---------------------------------
  hardware.graphics.enable = true;
  services.cage = {
    enable = true;
    inherit user;
    program = klipperscreenLauncher;
    # -d: no client-side decorations, -s: allow VT switching (like upstream's
    # KlipperScreen-start.sh).
    extraArguments = [
      "-d"
      "-s"
    ];
  };
  systemd.services."cage-tty1" = {
    after = [ "moonraker.service" ];
    serviceConfig = {
      Restart = "always";
      RestartSec = 2;
    };
  };
  systemd.defaultUnit = "graphical.target";
  # cage-tty1 conflicts with the tty1 getty, but switch-to-configuration
  # (re)starts the getty on every deploy, which kills KlipperScreen.
  systemd.services."getty@tty1".enable = false;
  systemd.services."autovt@tty1".enable = false;
}
