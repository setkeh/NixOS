# Gaming packages taken from, or matched to, nixos-unstable.
#
# umu-launcher: 26.05 ships 1.4.0, which expects exactly two assets on a
# GE-Proton GitHub release. GE-Proton started publishing aarch64 builds
# alongside x86_64 in September 2026, so 1.4.0 discards the listing and Lutris
# installs fail with "Environment variable not set or is empty: PROTONPATH".
# 1.4.4 filters assets by architecture.
#
# lutris-unwrapped: 26.05 ships 0.5.22 and Lutris nags that it is a release
# behind. 0.5.23 is built here with 26.05's own recipe and Python (unstable only
# bumped the version and hash). Do NOT take lutris-unwrapped from unstable: its
# Python uses unstable's glibc 2.44 loader, but inside 26.05's FHS wrapper it
# loads glibc 2.42's libc.so.6, and every game launch aborts with
# "*** stack smashing detected ***" in __libc_early_init. Taking unstable's
# whole `lutris` instead needs unfree Steam from unstable. Drop this override
# once nixpkgs stable reaches 0.5.23.
unstable: final: prev: {
  umu-launcher = unstable.legacyPackages.${prev.stdenv.hostPlatform.system}.umu-launcher;

  lutris-unwrapped = prev.lutris-unwrapped.overrideAttrs (_: rec {
    version = "0.5.23";
    src = prev.fetchFromGitHub {
      owner = "lutris";
      repo = "lutris";
      tag = "v${version}";
      hash = "sha256-3kR7I9vG7bWbuqn5luomn3f6nuJIc+9z90NLXRFolRY=";
    };
  });
}
