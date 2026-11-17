# The Atlas root in the user's NSS database (~/.pki/nssdb), for Chromium-based browsers
# (Vivaldi, Chromium), which ignore /etc/ssl and read only this database. The system side is
# ./default.nix.
#
# The entry is deleted and re-added on every activation, so the trust flags always match
# this file, even if they were edited by hand. atlas-nssdb-check runs at login and hourly,
# and fails if any other certificate in the database is trusted as a CA for websites.
{ config, pkgs, lib, ... }:
let
  certutil = "${pkgs.nssTools}/bin/certutil";
  atlasRoot = import ./root.nix { inherit pkgs; };

  caVariables = [
    "SSL_CERT_FILE" "SSL_CERT_DIR" "NIX_SSL_CERT_FILE" "CURL_CA_BUNDLE" "REQUESTS_CA_BUNDLE"
    "NODE_EXTRA_CA_CERTS" "GIT_SSL_CAINFO" "GIT_SSL_CAPATH"
  ];
  setCaVariables = lib.filter (v: config.home.sessionVariables ? ${v}) caVariables;

  check =pkgs.writeShellApplication {
    name = "atlas-nssdb-check";
    runtimeInputs = [ pkgs.nssTools pkgs.gawk ];
    text = ''
      db="sql:$HOME/.pki/nssdb"
      # certutil -L: four header lines, then "<nickname, may contain spaces> <SSL,S/MIME,JAR>".
      # The SSL field holds C (trusted CA), c (valid CA) or T (trusted client CA) for a CA.
      bad=$(certutil -d "$db" -L | awk 'NR > 4 && NF {
        trust = $NF; nick = $0; sub(/[ \t]+[^ \t]+[ \t]*$/, "", nick)
        split(trust, t, ",")
        if (nick == "atlas-root") { if (trust != "C,,") print nick " has trust " trust ", expected C,," }
        else if (t[1] ~ /[CcT]/) print nick " is trusted as a CA (" trust ")"
      }')
      if [ -n "$bad" ]; then
        echo "$bad"
        exit 1
      fi
      echo "NSS database trusts only atlas-root as an extra CA"
    '';
  };
in {
  assertions = [{
    assertion = setCaVariables == [ ];
    message = "common/pki: CA environment variables are set in home.sessionVariables (${toString setCaVariables}); TLS clients would bypass the system bundle.";
  }];

  home.activation.atlasRootNssdb = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    nssdir="$HOME/.pki/nssdb"
    run mkdir -p "$nssdir"
    if [ ! -f "$nssdir/cert9.db" ]; then
      run ${certutil} -d "sql:$nssdir" -N --empty-password
    fi
    ${certutil} -d "sql:$nssdir" -D -n atlas-root 2>/dev/null || true
    run ${certutil} -d "sql:$nssdir" -A -t "C,," -n atlas-root -i ${atlasRoot}
  '';

  systemd.user.services.atlas-nssdb-check = {
    Unit.Description = "Check that the browser NSS database trusts no extra CA but the Atlas root";
    Service = {
      Type = "oneshot";
      ExecStart = lib.getExe check;
    };
    Install.WantedBy = [ "default.target" ];
  };

  systemd.user.timers.atlas-nssdb-check = {
    Timer = {
      OnCalendar = "hourly";
      Persistent = true;
    };
    Install.WantedBy = [ "timers.target" ];
  };
}
