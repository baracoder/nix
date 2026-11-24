# Klipper/Katapult helper commands on voron2, for MCU maintenance.
#
# On Raspberry Pi OS these lived in ~/klipper/scripts and ~/katapult/scripts;
# here Klipper is in the Nix store, so wrap them as commands:
#
#   klipper-canbus-query [can0]          list unassigned CAN nodes (stop klipper first)
#   klipper-console -c can0 <uuid>       Klipper MCU debug console (console.py)
#   klipper-<script> ...                 every lib/scripts/*.py, e.g. klipper-flash-usb,
#                                        klipper-calibrate-shaper, klipper-graph-accelerometer
#   katapult-flashtool -i can0 -q        Katapult query / flash (flashtool.py)
#   klipper-shell                        shell with $KLIPPER, $KATAPULT and the python env
{
  config,
  lib,
  pkgs,
  ...
}:
let
  klipper = config.services.klipper.package;

  katapult = pkgs.fetchFromGitHub {
    owner = "Arksine";
    repo = "katapult";
    rev = "3b973a485388b4ef0f9efef46f78152e302aea8e";
    hash = "sha256-iC3ypiuSzZ0Yy/RoWHOWCp/7vUL38FmLDTbdSClxynA=";
  };

  # Klipper's own deps (console.py imports klippy modules) plus what the
  # graph/calibration scripts want.
  python = pkgs.python3.withPackages (ps: [
    ps.pyserial
    ps.python-can
    ps.cffi
    ps.greenlet
    ps.jinja2
    ps.markupsafe
    ps.numpy
    ps.matplotlib
  ]);

  # klipper-<name> for lib/scripts/<name>.py, "_" -> "-"
  scriptNames = lib.pipe (builtins.readDir "${klipper}/lib/scripts") [
    (lib.filterAttrs (n: t: t == "regular" && lib.hasSuffix ".py" n))
    builtins.attrNames
    (map (lib.removeSuffix ".py"))
  ];
  wrapScript =
    name:
    pkgs.writeShellScriptBin "klipper-${lib.replaceStrings [ "_" ] [ "-" ] name}" ''
      cd ${klipper}/lib/klipper
      exec ${python}/bin/python ${klipper}/lib/scripts/${name}.py "$@"
    '';

  tools = [
    (pkgs.writeShellScriptBin "klipper-console" ''
      cd ${klipper}/lib/klipper
      exec ${python}/bin/python ./console.py "$@"
    '')
    (pkgs.writeShellScriptBin "katapult-flashtool" ''
      exec ${python}/bin/python ${katapult}/scripts/flashtool.py "$@"
    '')
    (pkgs.writeShellScriptBin "klipper-shell" ''
      export KLIPPER=${klipper}/lib/klipper KLIPPER_SCRIPTS=${klipper}/lib/scripts KATAPULT=${katapult}
      export PATH=${python}/bin:$PATH
      echo "KLIPPER=$KLIPPER  KLIPPER_SCRIPTS=$KLIPPER_SCRIPTS  KATAPULT=$KATAPULT"
      exec ''${SHELL:-${pkgs.bashInteractive}/bin/bash} -i
    '')
  ]
  ++ map wrapScript scriptNames;
in
{
  environment.systemPackages = tools;
}
