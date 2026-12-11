# Resin printing for the Anycubic Photon Mono X.
#
# Slice in PrusaSlicer (SLA mode) and export the .sl1 into ~/Prints/inbox. A path unit
# runs UVtools on it and writes a printer-ready .pwmx to ~/Prints/ready. UVtools picks the
# format and version from FILEFORMAT_PWMX / FILEVERSION_516 in the printer notes, and lift
# height, bottom layer count and the like from the custom keywords in the printer and
# material notes (material notes win).
#
# Only the preset files are managed. PrusaSlicer.ini is the app's own runtime state, so the
# export folder is picked once in the save dialog and remembered there. The presets are
# read-only store links: change one by saving it under a new name, or add it here.
{ config, lib, pkgs, ... }:
let
  prints = "${config.home.homeDirectory}/Prints";

  printerName = "Anycubic Photon Mono X";
  monoXCondition = "printer_notes=~/.*PRINTER_MODEL_PHOTON_MONO_X.*/";
  printName = "Universal 0.05 - Medium Supports";
  defaultMaterial = "eSun Hard-Tough Baseline 0.05";

  # Vendored presets as attrsets, so overrides and checks work on keys, not text.
  readPreset = file:
    let
      lines = lib.filter (l: l != "" && !lib.hasPrefix "#" l) (lib.splitString "\n" (builtins.readFile file));
      parse = l: let m = builtins.match "([^ =]+) = ?(.*)" l; in { name = lib.elemAt m 0; value = lib.elemAt m 1; };
    in
    builtins.listToAttrs (map parse lines);

  # Nix's toString gives floats six decimals (0.050000); PrusaSlicer writes 0.05.
  fmt = v:
    let m = builtins.match "(-?[0-9]+)(\\.[0-9]*[1-9])?\\.?0*" (toString v); in
    if builtins.isFloat v then lib.head m + (if lib.elemAt m 1 == null then "" else lib.elemAt m 1) else toString v;

  renderPreset = lib.generators.toKeyValue { mkKeyValue = k: v: "${k} = ${fmt v}"; };

  printer = readPreset ./profiles/printer/${printerName}.ini // {
    # Upstream points these at Prusa presets that don't exist here.
    default_sla_print_profile = printName;
    default_sla_material_profile = defaultMaterial;
  };

  print = readPreset ./profiles/sla_print/${printName}.ini;

  # Finer support tips for small detailed parts: the Medium preset with smaller, shallower
  # heads and fewer support points. Pillars, pad and hollowing are Medium's (hollowing
  # stays off; it's enabled per object). Only offered for the Mono X.
  detailPrintName = "Universal 0.05 - Detail Supports";
  detailOverrides = {
    support_head_front_diameter = "0.35";
    support_head_penetration = "0.2";
    support_head_width = "2";
    support_points_density_relative = "75";
  };
  detailPrint = print // detailOverrides // {
    compatible_printers_condition = monoXCondition;
  };

  # One resin profile. Exposures in seconds. `notes` are extra UVtools keywords
  # (e.g. "LiftHeight_6"), which override the printer's.
  mkMaterial = { name, vendor, type ? "Tough", exposure, bottomExposure, bottomLayers, layerHeight ? 0.05, notes ? [ ] }: {
    inherit name;
    value = {
      compatible_printers = "";
      compatible_printers_condition = monoXCondition;
      compatible_prints = "";
      compatible_prints_condition = "layer_height == ${fmt layerHeight}";
      exposure_time = exposure;
      initial_exposure_time = bottomExposure;
      initial_layer_height = layerHeight;
      material_correction = "1,1,1";
      # PrusaSlicer stores newlines in notes as a literal \n, and UVtools splits on that.
      material_notes = lib.concatStringsSep "\\n" ([ "BottomLayerCount_${toString bottomLayers}" ] ++ notes);
      material_type = type;
      material_vendor = vendor;
      sla_material_settings_id = "";
    };
  };

  # The baseline is the starting point for every resin (eSun and Elegoo) until each one is tuned.
  materials = builtins.listToAttrs [
    (mkMaterial { name = defaultMaterial; vendor = "eSun"; exposure = 2; bottomExposure = 45; bottomLayers = 6; })
  ];

  convert = pkgs.writeShellApplication {
    name = "resin-convert";
    runtimeInputs = with pkgs; [ uvtools coreutils findutils gnused gnugrep unzip zip ];
    text = ''
      inbox=${prints}/inbox
      ready=${prints}/ready
      mkdir -p "$ready" ${prints}/done ${prints}/failed
      # Scratch space on the same filesystem as ready/, so the finished file moves in atomically.
      work=$(mktemp -d "$ready/.work.XXXXXX")
      trap 'rm -rf "$work"' EXIT

      # Give PrusaSlicer time to finish writing. Anything changed in the last few seconds
      # is left for the next run: the path unit starts this again while inbox isn't empty.
      sleep 3
      now=$(date +%s)
      age() { echo $(( now - $(stat -c %Y "$1") )); }

      # BottomLayerCount_N from the material notes, else the printer notes. This keyword is
      # ours, not UVtools': UVtools takes the bottom layer count from numFade in the .sl1's
      # config.ini, which PrusaSlicer fills from the print preset's faded_layers.
      bottom_layers() {
        local notes
        notes=$(unzip -p "$1" prusaslicer.ini) || return 0
        { sed -n 's/^material_notes = //p' <<<"$notes"; sed -n 's/^printer_notes = //p' <<<"$notes"; } \
          | grep -o 'BottomLayerCount_[0-9]\+' | head -n1 | cut -d_ -f2 || true
      }

      # `convert auto` reads FILEFORMAT_xxx from the notes but always writes next to its
      # input, ignoring the output argument, so it runs on a copy in a directory of its own.
      # (`UVtoolsCmd set-properties` can't set the bottom layers: it fails to save .sl1 and
      # .pwmx files, so numFade is rewritten in the copy instead.)
      convert_one() {
        local dir name out bottom
        dir=$(mktemp -d "$work/XXXXXX") || return 1
        name=$(basename "$1")
        cp "$1" "$dir/$name" || return 1
        bottom=$(bottom_layers "$dir/$name")
        if [ -n "$bottom" ]; then
          unzip -p "$dir/$name" config.ini | sed "s/^numFade = .*/numFade = $bottom/" > "$dir/config.ini" || return 1
          (cd "$dir" && zip -q "$name" config.ini && rm config.ini) || return 1
        fi
        UVtoolsCmd --no-progress convert "$dir/$name" auto unused || return 1
        out=$(find "$dir" -maxdepth 1 -type f ! -name "$name" ! -name '*.tmp' -print -quit)
        [ -n "$out" ] || return 1
        mv -f "$out" "$ready/" || return 1
        echo "ready: $(basename "$out")"
      }

      shopt -s nullglob dotglob
      for sl1 in "$inbox"/*.sl1; do
        (( $(age "$sl1") >= 3 )) || continue
        if convert_one "$sl1"; then
          mv --backup=numbered "$sl1" ${prints}/done/
        else
          mv --backup=numbered "$sl1" ${prints}/failed/
          echo "<3>failed: $(basename "$sl1") (moved to failed/)"
        fi
      done

      # Anything else would keep the directory non-empty and retrigger this forever. Give
      # it longer to settle, in case it's an export still being written under a temp name.
      for other in "$inbox"/*; do
        case $other in *.sl1) continue ;; esac
        (( $(age "$other") >= 30 )) || continue
        mv --backup=numbered "$other" ${prints}/failed/
        echo "<4>not an .sl1: $(basename "$other") (moved to failed/)"
      done
    '';
  };
in
{
  home.packages = [ pkgs.prusa-slicer pkgs.uvtools ];

  xdg.configFile = {
    "PrusaSlicer/printer/${printerName}.ini".text = renderPreset printer;
    "PrusaSlicer/sla_print/${printName}.ini".text = renderPreset print;
    "PrusaSlicer/sla_print/${detailPrintName}.ini".text = renderPreset detailPrint;
  } // lib.mapAttrs' (name: value: {
    name = "PrusaSlicer/sla_material/${name}.ini";
    value.text = renderPreset value;
  }) materials;

  # The things the .pwmx depends on, checked at build time in case the vendored files
  # or an override drift.
  assertions =
    let
      want = {
        display_pixels_x = "3840"; display_pixels_y = "2400";
        display_width = "192"; display_height = "120";
        max_print_height = "245";
        display_orientation = "landscape"; display_mirror_x = "1";
        printer_technology = "SLA";
      };
      keywords = [ "FILEFORMAT_PWMX" "FILEVERSION_516" "PRINTER_VENDOR_ANYCUBIC" "PRINTER_MODEL_PHOTON_MONO_X" "LiftHeight_8" "BottomLiftHeight_8" ];
      notes = lib.splitString "\\n" printer.printer_notes;
      changedKeys = lib.attrNames detailOverrides ++ [ "compatible_printers_condition" ];
    in
    lib.mapAttrsToList (k: v: {
      assertion = (printer.${k} or null) == v;
      message = "resin-printing: printer preset ${k} is ${printer.${k} or "unset"}, expected ${v}";
    }) want
    ++ map (kw: {
      assertion = lib.elem kw notes;
      message = "resin-printing: printer_notes is missing ${kw}";
    }) keywords
    ++ [
      { assertion = !(printer ? inherits) && !(print ? inherits);
        message = "resin-printing: vendored presets must be standalone (no inherits)"; }
      { assertion = print.layer_height == "0.05";
        message = "resin-printing: print preset layer_height is ${print.layer_height}, expected 0.05"; }
    ]
    # Detail preset: Medium's values for the four support-head keys (so a vendored change
    # shows up here first), the overrides as written, and every other key still Medium's.
    ++ lib.mapAttrsToList (k: v: {
      assertion = print.${k} == v;
      message = "resin-printing: Medium preset ${k} is ${print.${k}}, expected ${v} (Detail is derived from it)";
    }) {
      support_head_front_diameter = "0.8";
      support_head_penetration = "0.4";
      support_head_width = "3";
      support_points_density_relative = "100";
    }
    ++ lib.mapAttrsToList (k: v: {
      assertion = detailPrint.${k} == v;
      message = "resin-printing: Detail preset ${k} is ${detailPrint.${k}}, expected ${v}";
    }) {
      support_head_front_diameter = "0.35";
      support_head_penetration = "0.2";
      support_head_width = "2";
      support_points_density_relative = "75";
      layer_height = "0.05";
      hollowing_enable = "0";
      compatible_printers_condition = monoXCondition;
    }
    ++ [
      { assertion = !(detailPrint ? inherits)
          && lib.attrNames detailPrint == lib.attrNames print
          && removeAttrs detailPrint changedKeys == removeAttrs print changedKeys;
        message = "resin-printing: Detail preset differs from Medium beyond its overrides"; }
    ];

  systemd.user.tmpfiles.rules = map (d: "d ${prints}/${d} 0755 - - -") [ "inbox" "ready" "done" "failed" ];

  systemd.user.paths.resin-inbox = {
    Unit.Description = "Convert PrusaSlicer .sl1 exports in ~/Prints/inbox";
    Path = {
      DirectoryNotEmpty = "%h/Prints/inbox";
      MakeDirectory = true;
      Unit = "resin-convert.service";
    };
    Install.WantedBy = [ "default.target" ];
  };

  systemd.user.services.resin-convert = {
    Unit = {
      Description = "Convert .sl1 in ~/Prints/inbox to .pwmx for the Photon Mono X";
      # Backstop against a retrigger loop (inbox never emptying). A run takes at least 3 s,
      # so a loop is about 20 starts a minute; normal use is one or two per export. Once
      # tripped, the path unit stops until `systemctl --user restart resin-inbox.path`.
      StartLimitIntervalSec = 600;
      StartLimitBurst = 60;
    };
    Service = {
      Type = "oneshot";
      ExecStart = lib.getExe convert;
    };
  };
}
