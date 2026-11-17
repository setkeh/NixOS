# The Atlas root as a store path, only if its SHA-256 fingerprint matches the pin. Anything
# that trusts the root uses this, never ./atlas-root.crt directly, so a swapped certificate
# fails the build instead of being trusted.
{ pkgs }:
let
  # Atlas Digital Engineering Root CA, valid 2026-09-29 to 2036-09-26.
  fingerprint = "2A:DB:3C:E3:C3:BE:3F:96:18:E7:B4:E7:D1:76:67:23:AD:5B:C5:AA:02:06:CF:45:DE:D5:45:6A:FC:BC:40:50";
in
pkgs.runCommand "atlas-root.crt" { nativeBuildInputs = [ pkgs.openssl ]; } ''
  got=$(openssl x509 -in ${./atlas-root.crt} -noout -fingerprint -sha256 | cut -d= -f2)
  if [ "$got" != "${fingerprint}" ]; then
    echo "atlas-root.crt fingerprint $got does not match the pin ${fingerprint}" >&2
    exit 1
  fi
  # Exactly one certificate: a second block appended to the file would be trusted too.
  if [ "$(grep -c 'BEGIN CERTIFICATE' ${./atlas-root.crt})" != 1 ]; then
    echo "atlas-root.crt must hold exactly one certificate" >&2
    exit 1
  fi
  cp ${./atlas-root.crt} $out
''
