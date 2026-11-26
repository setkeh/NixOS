# The site package cache (Nix binary cache and Ubuntu apt cache in one box), tried before
# cache.nixos.org. It advertises priority 10, ahead of cache.nixos.org's 40.
#
# The name only resolves through the internal split-horizon DNS. Off-site it's NXDOMAIN, so
# Nix skips it at once and falls back to cache.nixos.org.
#
# Plain HTTP is fine for integrity: Nix checks every path's signature against
# trusted-public-keys, and the cache re-signs what it serves with package-cache-1. Trusting
# that key means trusting the cache host to serve anything it signs.
{
  nix.settings = {
    extra-substituters = [ "http://package-cache.internal.atlasdigitalengineering.com.au:8501" ];
    extra-trusted-public-keys = [ "package-cache-1:0Th65u08EMkrROv5oTjJnkSsynavCvs/t4NXV/18tgk=" ];
  };
}
