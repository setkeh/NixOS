# Edit this configuration file to define what should be installed on
# your system. Help is available in the configuration.nix(5) man page, on
# https://search.nixos.org/options and in the NixOS manual (`nixos-help`).

{ config, lib, pkgs, ... }:

{
  imports = [
    ./hardware-configuration.nix
    #./services.nix
    ../../common/gpg.nix
    ../../common/cleanup.nix
    ../../common/pki
    ../../common/rebuild.nix
    ../../common/nix-cache.nix
    ../../common/firewall.nix
  ];

  # Bootloader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Use latest kernel.
  boot.kernelPackages = pkgs.linuxPackages_latest;

  boot.initrd.luks.devices."luks-f8a9a2b4-2023-4248-8132-90cd855d9c2b".device = "/dev/disk/by-uuid/f8a9a2b4-2023-4248-8132-90cd855d9c2b";
  boot.loader.systemd-boot.configurationLimit = 10;

  networking.hostName = "nixos-e7250"; # Define your hostname.
  # networking.wireless.enable = true;  # Enables wireless support via wpa_supplicant.

  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  # Enable networking
  networking.networkmanager.enable = true;

  # Tailscale Client Options
  services.tailscale.useRoutingFeatures = "client";

  # Set your time zone.
  time.timeZone = "Australia/Sydney";

  # Select internationalisation properties.
  i18n.defaultLocale = "en_AU.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_AU.UTF-8";
    LC_IDENTIFICATION = "en_AU.UTF-8";
    LC_MEASUREMENT = "en_AU.UTF-8";
    LC_MONETARY = "en_AU.UTF-8";
    LC_NAME = "en_AU.UTF-8";
    LC_NUMERIC = "en_AU.UTF-8";
    LC_PAPER = "en_AU.UTF-8";
    LC_TELEPHONE = "en_AU.UTF-8";
    LC_TIME = "en_AU.UTF-8";
  };

  # ---------- X11 DWM Config ----------
  # Enable the X11 windowing system.
  #services.xserver.enable = true;

  # Enable the XFCE Desktop Environment.
  #services.xserver.displayManager.lightdm = {
  #  enable = true;
  #  background = "/etc/wallpaper/IMG-57dc78dcb5f8086349cdb611a4a0fe5f-V.jpg";
  #  extraConfig = ''
  #    background-style = centered
  #  '';
  #};

  #services.xserver.displayManager.sessionCommands = ''
    # Commands to run on login
  #  ${pkgs.feh}/bin/feh --bg-fill /home/setkeh/Wallpaper/uwp5001833.png &
  #'';

  #services.xserver.desktopManager.xfce.enable = true;
  #services.xserver.windowManager.dwm.enable = true;

  # Configure keymap in X11
  #services.xserver.xkb = {
  #  layout = "au";
  #  variant = "";
  #};

  programs.niri.enable = true;
  # programs.niri.package = pkgs.niri-stable;  # or niri-unstable

  # Login manager: greetd + tuigreet launching a niri session
  services.greetd = {
    enable = true;
    settings.default_session = {
      command = "${pkgs.greetd.tuigreet}/bin/tuigreet --time --cmd niri-session";
      user = "greeter";
    };
  };

  # XDG portals: screenshots, file pickers, screen share
  xdg.portal = {
    enable = true;
    extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
   };

  # Electron/Chromium apps run native Wayland (helps VS Code, Claude-in-Chrome, etc.)
  environment.sessionVariables.NIXOS_OZONE_WL = "1";

  users.users.setkeh = {
    isNormalUser = true;
    description = "setkeh";
    extraGroups = [ "networkmanager" "wheel" ];
  };

  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    # If you want to use JACK applications, uncomment this
    #jack.enable = true;

    # use the example session manager (no others are packaged yet so this is enabled by default,
    # no need to redefine it in your config for now)
    #media-session.enable = true;
  };

  # Enable touchpad support (enabled default in most desktopManager).
  # services.xserver.libinput.enable = true;

  /* These packages to make yubikey work */
  environment.systemPackages = with pkgs; [
    yubikey-manager
    libfido2
    ccid
    age-plugin-yubikey
    age
    nfs-utils
  ];

  environment.shellInit = ''
    export SSH_AUTH_SOCK=$(gpgconf --list-dirs agent-ssh-socket)
  '';

  services.openssh = {
    enable = true;
  };

  # Install firefox.
  programs.firefox.enable = true;

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  # Keyring
  services.gnome.gnome-keyring.enable = true;

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It's perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "25.11"; # Did you read the comment?
}
