# nixos-rebuild that only builds commits signed with James's YubiKey.
#
# The stock nixos-rebuild is replaced by this wrapper, so the usual `sudo nixos-rebuild switch`
# goes through the check. The real tool stays available as nixos-rebuild-unchecked for
# break-glass, so bypassing the check takes a deliberate command.
#
# It refuses unless every commit since the baseline is signed by the pinned key, so a push
# from a stolen GitHub login or SSH key can't change these machines. It builds the signed
# HEAD itself (git+file?rev=), so uncommitted edits, including an agent's staged work, aren't
# included unless --allow-dirty is passed. Uncommitted changes under common/pki are refused
# even then.
#
# Run under sudo, it drops back to the invoking user for the check and the build (their gpg
# keyring and flake checkout), and uses sudo only for activation.
#
# The check runs from the installed system, which was built from a signed commit, so a
# change to this file only takes effect once it is itself signed and switched to. Root can
# still run nixos-rebuild-unchecked or switch-to-configuration directly.
#
#   [sudo] nixos-rebuild [switch|boot|test|build|dry-build ...] [--allow-dirty] [flags]
{ config, lib, pkgs, ... }:
let
  # Primary fingerprint of James's OpenPGP key (git log %GP).
  signingKey = "FA929DF32F5BEA3FDBBDA2A86740B732D3507B5E";
  # The last commit before signing with that key became consistent (2026-03-30). Everything
  # after it must be signed by the key.
  baseline = "1d46ff81849ad27a3d5252ac974a12d1728d7738";

  unchecked = config.system.build.nixos-rebuild;

  checked = pkgs.writeShellApplication {
    name = "nixos-rebuild";
    runtimeInputs = [ pkgs.git pkgs.gawk pkgs.util-linux pkgs.getent ];
    text = ''
      if [ "$(id -u)" = 0 ]; then
        if [ -z "''${SUDO_USER:-}" ] || [ "$SUDO_USER" = root ]; then
          echo "nixos-rebuild: run as your own user (or via sudo); root has no keyring to check signatures with." >&2
          echo "Break-glass: nixos-rebuild-unchecked" >&2
          exit 1
        fi
        home=$(getent passwd "$SUDO_USER" | cut -d: -f6)
        exec runuser -u "$SUDO_USER" -- env HOME="$home" PATH="$PATH" "$0" "$@"
      fi

      flake="''${NIXOS_FLAKE:-$HOME/.config/home-manager}"
      host="${config.setkeh.rebuild.flakeHost}"

      allow_dirty=0
      args=()
      for a in "$@"; do
        if [ "$a" = --allow-dirty ]; then allow_dirty=1; else args+=("$a"); fi
      done
      action="''${args[0]:-switch}"
      rest=("''${args[@]:1}")

      if ! git -C "$flake" merge-base --is-ancestor ${baseline} HEAD; then
        echo "nixos-rebuild: baseline ${baseline} is not an ancestor of HEAD; history was rewritten" >&2
        exit 1
      fi

      unsigned=$(git -C "$flake" log --format='%h %G? %GP %s' ${baseline}..HEAD \
        | awk '!(($2 == "G" || $2 == "U") && $3 == "${signingKey}")')
      if [ -n "$unsigned" ]; then
        echo "nixos-rebuild: refusing, these commits are not signed by ${signingKey}:" >&2
        echo "$unsigned" >&2
        exit 1
      fi

      if [ -n "$(git -C "$flake" status --porcelain -- common/pki)" ]; then
        echo "nixos-rebuild: refusing, common/pki has uncommitted changes:" >&2
        git -C "$flake" status --short -- common/pki >&2
        exit 1
      fi

      rev=$(git -C "$flake" rev-parse HEAD)
      dirty=$(git -C "$flake" status --porcelain)
      if [ "$allow_dirty" = 1 ]; then
        ref="$flake"
        [ -n "$dirty" ] && echo "nixos-rebuild: --allow-dirty, building the working tree including:" >&2 && echo "$dirty" >&2
      else
        ref="git+file://$flake?rev=$rev"
        [ -n "$dirty" ] && echo "nixos-rebuild: building signed HEAD $rev; uncommitted changes are NOT included (--allow-dirty to include them)" >&2
      fi

      exec ${lib.getExe unchecked} "$action" --flake "$ref#$host" --sudo "''${rest[@]}"
    '';
  };

  breakGlass = pkgs.writeShellScriptBin "nixos-rebuild-unchecked" ''
    echo "nixos-rebuild-unchecked: skipping the signed-commit check" >&2
    exec ${lib.getExe unchecked} "$@"
  '';
in {
  options.setkeh.rebuild.flakeHost = lib.mkOption {
    type = lib.types.str;
    default = config.networking.hostName;
    description = "This host's name under nixosConfigurations in the flake.";
  };

  config = {
    system.tools.nixos-rebuild.enable = false;
    environment.systemPackages = [ checked breakGlass ];
  };
}
