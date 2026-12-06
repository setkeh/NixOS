{ pkgs, ... }:

# TideMail terminal mail client. pkgs.tidemail comes from the tidemail flake
# input's overlay. Accounts and settings are set up in its own settings screen
# and live in ~/.config/tidemail, so nothing is managed here.
{
  home.packages = [ pkgs.tidemail ];
}
