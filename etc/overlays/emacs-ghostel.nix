# ghostel, the terminal backend claude-code-ide recommends, plus its Evil
# integration, built from nixos-unstable's ghostel recipe against our own
# Emacs. The recipe and Zig come from unstable: ghostel 0.67.0 needs Zig 0.17,
# which 26.05 doesn't have (cached on cache.nixos.org, so it's a download). The
# module links unstable's glibc; that's fine while both are 2.42, but if a
# ghostel bump breaks loading, check the glibc versions first.
#
# 26.05 packages a May 2026 ghostel snapshot and no evil-ghostel at all;
# evil-ghostel must match the ghostel version.
#
# Exposed as functions of an Emacs package set, so Doom's package set
# (common/applications/doom-emacs) builds them for the Emacs it uses.
unstable: final: prev:
let
  ghostelFor =
    epkgs:
    epkgs.callPackage "${unstable}/pkgs/applications/editors/emacs/elisp-packages/manual-packages/ghostel/package.nix" {
      inherit (unstable.legacyPackages.${prev.stdenv.hostPlatform.system}) zig_0_17;
    };
in
{
  inherit ghostelFor;

  # Lives in ghostel's repo; built from the same source so the versions match.
  evilGhostelFor =
    epkgs:
    let
      ghostel = ghostelFor epkgs;
    in
    epkgs.trivialBuild {
      pname = "evil-ghostel";
      inherit (ghostel) version;
      src = "${ghostel.src}/extensions/evil-ghostel";
      packageRequires = [
        epkgs.evil
        ghostel
      ];
    };
}
