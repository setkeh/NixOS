# Gaming packages newer than nixos-26.05 ships, built with 26.05's own recipes.
#
# Do NOT take these from nixos-unstable. Lutris runs games inside 26.05's FHS
# environment with its libraries on LD_LIBRARY_PATH, so anything from unstable
# (glibc 2.44 loader) started in there loads glibc 2.42's libc.so.6 and aborts
# with "*** stack smashing detected ***" in __libc_early_init. That broke every
# Lutris launch after the 2026-12-13 flake update moved unstable to glibc 2.44
# (first lutris-wrapper, then umu-run's bash). In both cases unstable's recipe
# only bumps the version and hashes. Drop each override once stable catches up.
#
# umu-launcher 1.4.4: 26.05's 1.4.0 expects exactly two assets on a GE-Proton
# GitHub release. GE-Proton started publishing aarch64 builds alongside x86_64
# in September 2026, so 1.4.0 discards the listing and Lutris installs fail
# with "Environment variable not set or is empty: PROTONPATH". 1.4.4 filters
# assets by architecture.
#
# lutris 0.5.23: 26.05 ships 0.5.22 and Lutris nags that it is a release behind.
final: prev: {
  umu-launcher-unwrapped = prev.umu-launcher-unwrapped.overrideAttrs (_: rec {
    version = "1.4.4";
    src = prev.fetchFromGitHub {
      owner = "Open-Wine-Components";
      repo = "umu-launcher";
      tag = version;
      hash = "sha256-0KJtJd0tY8ewoaUIJ+1cIDlr7eRTWLGTpkkNMn60JIY=";
    };
    cargoDeps = prev.rustPlatform.fetchCargoVendor {
      inherit src;
      hash = "sha256-f9Me1dCS5GxXN4mADS6Z20M7YnX5ck3JXOXUFhM+h5o=";
    };
  });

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
