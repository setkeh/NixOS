# nixos-switch: nixos-rebuild that only builds commits signed with James's YubiKey.
#
# It refuses unless every commit since the baseline is signed by the pinned key, so a push
# from a stolen GitHub login or SSH key can't change these machines. It builds the signed
# HEAD itself (git+file?rev=), so uncommitted edits, including an agent's staged work, aren't
# included unless --allow-dirty is passed. Uncommitted changes under common/pki are refused
# even then.
#
# The check runs from the installed system, which was built from a signed commit, so a
# change to this file only takes effect once it is itself signed and switched to.
# nixos-rebuild itself still works and bypasses all of this.
#
#   nixos-switch [switch|boot|test|build|dry-build ...] [--allow-dirty] [nixos-rebuild flags]
{ config, lib, pkgs, ... }:
let
  # Primary fingerprint of James's OpenPGP key (git log %GP).
  signingKey = "FA929DF32F5BEA3FDBBDA2A86740B732D3507B5E";
  # The last commit before signing with that key became consistent (2026-03-30). Everything
  # after it must be signed by the key.
  baseline = "1d46ff81849ad27a3d5252ac974a12d1728d7738";

  nixosSwitch = pkgs.writeShellApplication {
    name = "nixos-switch";
    runtimeInputs = [ pkgs.git pkgs.gawk ];
    text = ''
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
        echo "nixos-switch: baseline ${baseline} is not an ancestor of HEAD; history was rewritten" >&2
        exit 1
      fi

      unsigned=$(git -C "$flake" log --format='%h %G? %GP %s' ${baseline}..HEAD \
        | awk '!(($2 == "G" || $2 == "U") && $3 == "${signingKey}")')
      if [ -n "$unsigned" ]; then
        echo "nixos-switch: refusing, these commits are not signed by ${signingKey}:" >&2
        echo "$unsigned" >&2
        exit 1
      fi

      if [ -n "$(git -C "$flake" status --porcelain -- common/pki)" ]; then
        echo "nixos-switch: refusing, common/pki has uncommitted changes:" >&2
        git -C "$flake" status --short -- common/pki >&2
        exit 1
      fi

      rev=$(git -C "$flake" rev-parse HEAD)
      dirty=$(git -C "$flake" status --porcelain)
      if [ "$allow_dirty" = 1 ]; then
        ref="$flake"
        [ -n "$dirty" ] && echo "nixos-switch: --allow-dirty, building the working tree including:" >&2 && echo "$dirty" >&2
      else
        ref="git+file://$flake?rev=$rev"
        [ -n "$dirty" ] && echo "nixos-switch: building signed HEAD $rev; uncommitted changes are NOT included (--allow-dirty to include them)" >&2
      fi

      exec nixos-rebuild "$action" --flake "$ref#$host" --sudo "''${rest[@]}"
    '';
  };
in {
  options.setkeh.rebuild.flakeHost = lib.mkOption {
    type = lib.types.str;
    default = config.networking.hostName;
    description = "This host's name under nixosConfigurations in the flake.";
  };

  config.environment.systemPackages = [ nixosSwitch ];
}
