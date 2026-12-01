# NDI 6 SDK at the version NDI currently serves.
#
# NDI publishes the SDK at an unversioned URL, so the file changes under the package and the
# pinned hash fails whenever NDI ships. Only the version and hash move here; the build stays on
# 26.05's libraries, since libndi is loaded into the OBS process. 6.4.0.2 (SDK dated 2026-11-17)
# is ahead of nixos-unstable, which still has 6.3.2.0. The version comes from Version.txt in the
# tarball. Drop this once 26.05 catches up, or bump it when NDI ships again.
final: prev: {
  ndi-6 = prev.ndi-6.overrideAttrs (old: {
    version = "6.4.0.2";
    src = prev.fetchurl {
      inherit (old.src) url;
      hash = "sha256-GwZsygdtPotJpfHcf793BllnJWgH48teo4fFdBdurOY=";
    };
  });
}
