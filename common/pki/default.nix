# Trust the internal Atlas root CA (step-ca) system-wide, and nothing else besides the stock
# Mozilla bundle.
#
# step-ca issues the certificates for internal names such as the git ingress, so
# anything that talks to them has to trust this root. atlas-root.crt is the public
# certificate from Saltstack's pillar/common/stepca.sls (stepca:root_ca_crt), the same file
# salt/common/trust.sls installs on the minions. It isn't secret.
#
# security.pki adds it to /etc/ssl/certs/ca-certificates.crt, which curl, git, Go, nix
# and Python (nixpkgs patches certifi) read. Firefox keeps its own NSS store, so it gets
# the root through policy. Chromium-based browsers read ~/.pki/nssdb (see ./home.nix).
#
# Hardening, in layers:
#   - ./root.nix fails the build if the certificate doesn't match the pinned fingerprint.
#   - The assertions below fail evaluation if any other module adds a CA, points the system
#     bundle somewhere else, or sets a CA environment variable.
#   - atlas-pki-check re-checks /etc on every boot, every switch and hourly, and fails
#     (systemctl --failed) if the bundle in /etc isn't the one this config built.
#   - common/rebuild.nix refuses to switch to commits not signed with James's key.
{ config, lib, pkgs, ... }:
let
  cfg = config.security.pki;
  atlasRoot = import ./root.nix { inherit pkgs; };

  bundleLinks = [ "ssl/certs/ca-certificates.crt" "ssl/certs/ca-bundle.crt" "pki/tls/certs/ca-bundle.crt" ];

  # Variables that make TLS clients read a CA file or directory other than the system bundle.
  caVariables = [
    "SSL_CERT_FILE" "SSL_CERT_DIR" "NIX_SSL_CERT_FILE" "CURL_CA_BUNDLE" "REQUESTS_CA_BUNDLE"
    "NODE_EXTRA_CA_CERTS" "GIT_SSL_CAINFO" "GIT_SSL_CAPATH"
  ];
  setCaVariables = lib.filter
    (v: config.environment.variables ? ${v} || config.environment.sessionVariables ? ${v})
    caVariables;
in {
  security.pki.certificateFiles = [ atlasRoot ];

  programs.firefox.policies = lib.mkIf config.programs.firefox.enable {
    Certificates.Install = [ "${atlasRoot}" ];
  };

  assertions = [
    {
      assertion = map toString cfg.certificateFiles == [ "${atlasRoot}" ] && cfg.certificates == [ ];
      message = "common/pki: the Atlas root is the only extra CA allowed; another module adds one through security.pki.";
    }
    {
      assertion = cfg.installCACerts
        && lib.all (n: toString config.environment.etc.${n}.source == cfg.caBundle) bundleLinks;
      message = "common/pki: /etc/ssl and /etc/pki must link to security.pki.caBundle; something replaced or disabled them.";
    }
    {
      assertion = setCaVariables == [ ];
      message = "common/pki: CA environment variables are set (${toString setCaVariables}); TLS clients would bypass the system bundle.";
    }
    {
      assertion = !config.programs.firefox.enable
        || config.programs.firefox.policies.Certificates == { Install = [ "${atlasRoot}" ]; };
      message = "common/pki: Firefox certificate policy must install only the Atlas root.";
    }
  ];

  systemd.services.atlas-pki-check = {
    description = "Check that the system CA bundle is the one this configuration built";
    # Wanted by multi-user so it runs at boot and on every switch (it isn't active between runs).
    wantedBy = [ "multi-user.target" ];
    serviceConfig.Type = "oneshot";
    path = [ pkgs.coreutils ];
    script = ''
      expected=$(readlink -f ${cfg.caBundle})
      fail=0
      ${lib.concatMapStrings (n: ''
        if [ "$(readlink -f /etc/${n})" != "$expected" ]; then
          echo "/etc/${n} resolves to $(readlink -f /etc/${n}), expected $expected"
          fail=1
        fi
      '') bundleLinks}
      # Nothing else in the trust directories: some tools read every file in them.
      for f in /etc/ssl/certs/* /etc/pki/tls/certs/*; do
        case "$f" in
          ${lib.concatMapStringsSep "|" (n: "/etc/${n}") bundleLinks}) ;;
          *) echo "unexpected file in a trust directory: $f"; fail=1 ;;
        esac
      done
      [ "$fail" = 0 ] && echo "system CA bundle matches $expected"
      exit "$fail"
    '';
  };

  systemd.timers.atlas-pki-check = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "hourly";
      Persistent = true;
    };
  };
}
