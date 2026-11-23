# Boot splash on the official 7" DSI touchscreen.
#
# Plymouth runs in the (systemd) initrd and needs KMS there, so the whole
# display chain from the vc4-kms-dsi-7inch overlay (loaded by the firmware via
# display_auto_detect) has to be in the initrd, not just vc4:
#   vc4 -> tc358762 (DSI->DPI bridge) -> panel-simple ("raspberrypi,7inch-dsi")
#   + rpi-panel-attiny-regulator (panel power/backlight) on the muxed
#     i2c_csi_dsi bus (i2c-bcm2835 + i2c-mux-pinctrl).
# drm/drm_kms_helper/backlight are built into the vendor kernel.
#
# Handover to KlipperScreen: Plymouth normally quits as soon as user sessions
# are allowed, ~5s before cage has its PAM session and opens the display, so
# the text console (blinking cursor) showed in between. Instead cage quits
# Plymouth itself right before it starts, with --retain-splash so the last
# splash frame stays on screen until cage draws.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  plymouth = config.boot.plymouth.package;

  # Voron logo as shipped with Fluidd (colour comes from a CSS variable there;
  # pin it to Voron red). The hexagon spans 10..46 of the 56 unit viewBox:
  # crop to 8..48 and add 4 units at the bottom as a gap above the throbber.
  voronLogo = pkgs.runCommand "voron-logo.svg" { } ''
    sed -e 's/var(--v-primary-base, *\(#[0-9a-fA-F]*\))/\1/' \
        -e 's/width="56" height="56" viewBox="0 0 56 56"/width="40" height="44" viewBox="8 8 40 44"/' \
        ${config.services.fluidd.package}/share/fluidd/htdocs/logo_voron.svg > $out
    grep -q 'viewBox="8 8 40 44"' $out
    ! grep -q 'var(' $out
  '';

  # The stock "spinner" (two-step) theme laid out for the 800x480 panel:
  # Voron logo in the middle (two-step's header-image, drawn directly above
  # the throbber), throbber below it, the NixOS logo at the bottom as before.
  # ImageDir is rewritten to the initrd copy by the NixOS module.
  theme = pkgs.runCommand "plymouth-theme-voron" { nativeBuildInputs = [ pkgs.librsvg ]; } ''
    dir=$out/share/plymouth/themes/voron
    mkdir -p $dir
    cp ${plymouth}/share/plymouth/themes/spinner/*.png $dir/
    rsvg-convert -w 220 ${voronLogo} -o $dir/header-image.png
    cp ${config.boot.plymouth.logo} $dir/watermark.png

    cat > $dir/voron.plymouth <<EOF
    [Plymouth Theme]
    Name=Voron
    Description=Voron logo with spinner and NixOS logo for the voron2 touchscreen
    ModuleName=two-step

    [two-step]
    ImageDir=$dir
    Font=DejaVu Sans 12
    DialogHorizontalAlignment=.5
    DialogVerticalAlignment=.5
    # 32px throbber at y=(480-32)*.78 = 349..381. The header image (220x242)
    # ends at .78*480-16 = 358, so the hexagon spans ~127..325 and sits
    # around the middle of the screen with a ~24px gap above the throbber.
    HorizontalAlignment=.5
    VerticalAlignment=.78
    # NixOS logo at the bottom, as in the stock spinner theme
    WatermarkHorizontalAlignment=.5
    WatermarkVerticalAlignment=.96
    Transition=none
    TransitionDuration=0.0
    BackgroundStartColor=0x000000
    BackgroundEndColor=0x000000
    MessageBelowAnimation=true

    [boot-up]
    UseEndAnimation=false

    [shutdown]
    UseEndAnimation=false

    [reboot]
    UseEndAnimation=false
    EOF
  '';

  # The same picture as a full-screen 800x480 still (without the throbber),
  # using the positions two-step computes for the theme above:
  #   header-image: x=(800-220)/2=290, y=.78*480-32/2-242=116
  #   watermark:    x=(800-48)/2=376,  y=(480-48)*.96=415
  # klipper.nix shows it as cage's first window so the screen doesn't go
  # blank between Plymouth handing over and KlipperScreen's first frame.
  splashImage = pkgs.runCommand "voron2-splash.png" { nativeBuildInputs = [ pkgs.imagemagick ]; } ''
    t=${theme}/share/plymouth/themes/voron
    magick -size 800x480 xc:black \
      $t/header-image.png -geometry +290+116 -composite \
      $t/watermark.png -geometry +376+415 -composite \
      png32:$out
  '';
in
{
  environment.etc."voron2/splash.png".source = splashImage;

  boot.plymouth = {
    enable = true;
    themePackages = [ theme ];
    theme = "voron";
  };

  boot.initrd.kernelModules = [
    "vc4"
    "tc358762"
    "panel-simple"
    "rpi-panel-attiny-regulator"
    "i2c-bcm2835"
    "i2c-mux-pinctrl"
    # HDMI DDC buses. vc4 is a component driver: the DRM device (and with it
    # the DSI output) only binds once *all* components are up, including both
    # HDMI encoders, which defer until their DDC i2c adapters exist. Without
    # this, vc4 only bound after switch-root and Plymouth had nothing to draw on.
    "i2c-brcmstb"
  ];

  # Quiet boot so the splash isn't drawn over by kernel/systemd messages.
  # nixos-raspberrypi defaults to loglevel 7 (mkDefault); serial console
  # stays enabled for debugging.
  boot.consoleLogLevel = 3;
  boot.initrd.verbose = false;
  boot.kernelParams = [
    "quiet"
    # ("splash" is added by boot.plymouth)
    "udev.log_level=3"
    "systemd.show_status=auto"
    # nixos-raspberrypi puts console=serial0 on the cmdline. With any serial
    # console active Plymouth falls back to its built-in text "details" splash
    # forever and never opens the DRM device. Keep the serial console (handy
    # for debugging), just tell Plymouth to ignore it.
    "plymouth.ignore-serial-consoles"
  ];

  # --- Handover to KlipperScreen ---------------------------------------------
  # The cage module orders cage-tty1 after plymouth-quit; drop that (these are
  # the module's lists minus plymouth-quit, plus moonraker from klipper.nix)
  # and let cage quit Plymouth itself.
  systemd.services.cage-tty1 = {
    after = lib.mkForce [
      "systemd-user-sessions.service"
      "plymouth-start.service"
      "systemd-logind.service"
      "getty@tty1.service"
      "moonraker.service"
    ];
    wants = lib.mkForce [
      "dbus.socket"
      "systemd-logind.service"
    ];
    serviceConfig = {
      # "+": as root, outside the PAM session; "-": fine if Plymouth isn't
      # running (e.g. when cage restarts later). --wait: DRM is released.
      ExecStartPre = [
        "-+${plymouth}/bin/plymouth quit --retain-splash --wait"
      ];
      # The cage module resets/hangs up/deallocates tty1 when the unit starts.
      # That puts the VT back into text mode, so the console replaced the
      # retained splash ~7s before cage (after PAM + user manager) modesets.
      # cage sets up the VT itself via logind/libseat, so leave it alone.
      TTYReset = lib.mkForce false;
      TTYVHangup = lib.mkForce false;
      TTYVTDisallocate = lib.mkForce false;
    };
  };
  # Fallback if cage never starts: still quit, but only after cage had its go.
  systemd.services.plymouth-quit = {
    after = [ "cage-tty1.service" ];
    serviceConfig.ExecStart = [
      ""
      "-${plymouth}/bin/plymouth quit --retain-splash"
    ];
  };
}
