{ config, pkgs, lib, ... }: {
  imports = [
    /* Packages */
    ./packages.nix

    /* Common Configs */
    ../../common/git.nix
    /*../../common/services.nix*/

    /* Fish Imports */
    ../../common/applications/fish/init.nix
    ../../common/applications/fish/plugins.nix
    ../../common/applications/fish/functions.nix

    /* Doom Emacs */
    ../../common/applications/doom-emacs

    /* Alacritty Terminal */
    ../../common/applications/alacritty/default.nix

    /* Kitty Terminal */
    ../../common/kitty

    /* herdr (agent/terminal workspaces) */
    ../../common/herdr

    /* Tmux Config */
    ../../common/applications/tmux/e7250.nix

    /* SSH Configuration */
    ../../common/ssh.nix

    /* Internal root CA in the browser NSS database */
    ../../common/pki/home.nix

    /* Btop */
    ../../common/applications/btop

    /* Restic backup of ~ to the NAS */
    ../../common/backup

    /* Wayland / Niri WM Config */
    ./mako.nix
    ./niri.nix
    ./waybar

    /* Lan-Mouse */
    ./lan-mouse

    /* Sandboxes */
    ./sandboxes/ollama.nix

    /* Hermes Desktop */
    ./hermes

    /* Gaming: Steam user tools + Wine/Lutris */
    ./steam
    ./wine

    /* Resin printing: PrusaSlicer presets + .sl1 -> .pwmx watch folder */
    ./resin-printing

    /* ComfyUI (desktop-style launcher) */
    ./comfyui-desktop

    /* Llama-cpp */
    ./llama-cpp

    /* Direnv */
    ./direnv

    /* Obsidian */
    ../../common/obsidian

    /* TideMail (terminal mail client) */
    ../../common/applications/tidemail
  ];

  xdg.configFile={
    "wallpapers" = {
      source = ../../common/wallpapers;
      recursive = true;
    };

    "openrazer/razer.conf".text = ''
      [General]
      verbose_logging = false

      [Startup]
      sync_effects = true
      devices_off_on_screensaver = false
    '';
  };

  programs = {
    alacritty = {
      settings = {
        font.size = lib.mkForce 8.0;
      };
    };

    kitty = {
      font.size = lib.mkForce 8.0;
    };

    btop = {
      settings = {
        show_battery = lib.mkForce false;
        net_iface = lib.mkForce "bond0";
      };
    };

    mc = {
      enable = true;
    };
  };

  xdg.mimeApps = {
  enable = true;
    defaultApplications = {
    "text/html"              = "vivaldi-stable.desktop";
    "x-scheme-handler/http"  = "vivaldi-stable.desktop";
    "x-scheme-handler/https" = "vivaldi-stable.desktop";
    "x-scheme-handler/about" = "vivaldi-stable.desktop";
    "x-scheme-handler/unknown" = "vivaldi-stable.desktop";
  };
  };

  setkeh.backup.enable = true;

  # The Foundry NFS share is mounted at /mnt/foundry (hosts/workstation/hardware-configuration.nix);
  # keep the old path working. Following the link mounts the share as before.
  home.file."Foundry".source = config.lib.file.mkOutOfStoreSymlink "/mnt/foundry";

  # Basic user info
  home.stateVersion = "26.05";
}