# Gaming packages taken from nixos-unstable.
#
# umu-launcher: 26.05 ships 1.4.0, which expects exactly two assets on a
# GE-Proton GitHub release. GE-Proton started publishing aarch64 builds
# alongside x86_64 in September 2026, so 1.4.0 discards the listing and Lutris
# installs fail with "Environment variable not set or is empty: PROTONPATH".
# 1.4.4 filters assets by architecture.
#
# lutris-unwrapped: 26.05 ships 0.5.22 and Lutris nags that it is a release
# behind (0.5.23, November 2026). Only the unwrapped program comes from
# unstable; 26.05's `lutris` FHS wrapper picks it up. Taking unstable's whole
# `lutris` fails, because its wrapper pulls in unstable's Steam, which is unfree
# and the unstable package set here is imported without allowUnfree.
unstable: final: prev: let
  u = unstable.legacyPackages.${prev.stdenv.hostPlatform.system};
in {
  inherit (u) umu-launcher lutris-unwrapped;
}
