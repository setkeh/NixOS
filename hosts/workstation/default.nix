{ config, lib, pkgs, inputs, ... }:

{
  imports = [
    ./hardware-configuration.nix
    ../../common/gpg.nix
    ../../common/cleanup.nix
    ../../common/pki
    ../../common/rebuild.nix
    ../../common/nix-cache.nix
    ../../common/firewall.nix
    ./pipewire
    ./printing-client.nix
    ./1password
    ./vr
  ];

  /* Bootloader. */

  /* There is some fuckery here for windows Dualboot */
  boot = {
    /* Use Latest Kernel */
    kernelPackages = pkgs.linuxPackages_latest;
    kernelModules = [ "v4l2loopback" ];
    extraModulePackages = with config.boot.kernelPackages; [ v4l2loopback ];
    extraModprobeConfig = ''
        options v4l2loopback exclusive_caps=1 card_label="Pixel 5 Webcam"
    '';

    kernel = {
      sysctl = {
        "vm.dirty_background_bytes" = 268435456;   # 256 MiB
        "vm.dirty_bytes"            = 1073741824;  # 1 GiB
        "kernel.task_delayacct"     = 1;
      };
    };
    
    /* Configure Loader */
    loader = {
      efi.canTouchEfiVariables = true;

      systemd-boot = {
        enable = true;
        configurationLimit = 10;

        windows = {
          "windows" =
            let
              /* 
                To determine the name of the windows boot drive, boot into edk2 first, then run
                map -c` to get drive aliases, and try out running `FS1:`, then `ls EFI` to check
                which alias corresponds to which EFI partition.
              */
              boot-drive = "HD3b";
            in
            {
              title = "Windows";
              efiDeviceHandle = boot-drive;
              sortKey = "y_windows";
            };
        };

        edk2-uefi-shell.enable = true;
        edk2-uefi-shell.sortKey = "z_edk2";
      };
    };
  };

  /* Setup networking */
  networking = {
    hostName = "workstation-nixos";

    useDHCP = false; /* Use Interface Specific Settings */

    /* Setup Bonds Using kernel bonding.
       bond0 is balance-alb (switch-independent) because it must survive a Windows
       dual-boot, which does not do LACP.
       bond-stor is the Linux-only 40G storage bond to the MXL stack
       (VLAN 1 / 172.0.0.0/24), so it runs 802.3ad against MXL Po6. */
    bonds = {
      bond0 = {
        interfaces = [ "enp65s0" "enp69s0" ];
        driverOptions = {
          mode = "802.3ad";
          miimon = "100";
          lacp_rate = "fast";
          xmit_hash_policy = "layer3+4";
        };
      };
      bond-stor = {
        interfaces = [ "enp131s0f0np0" "enp131s0f1np1" ];  /* Mellanox dual-port 40G */
        driverOptions = {
          mode = "802.3ad";          /* LACP, matches MXL Po6 "mode active" */
          lacp_rate = "fast";
          xmit_hash_policy = "layer3+4";
          miimon = "100";
        };
      };
    };

    interfaces = {
      bond0 = {
        useDHCP = true;
        /* enp65s0's permanent MAC, the one the DHCP lease for this host is tied to.
           Without a pin the bond takes whichever member enslaves first. */
        macAddress = "9c:6b:00:52:bf:5c";
      };
      enp65s0 = {
        useDHCP = false;
      };
      enp69s0 = {
        useDHCP = false;
      };
      wlp68s0 = {
        useDHCP = false;
      };
      /* 40G storage bond members: no L3 of their own, jumbo to match the NAS. */
      enp131s0f0np0 = {
        useDHCP = false;
        mtu = 9000;
      };
      enp131s0f1np1 = {
        useDHCP = false;
        mtu = 9000;
      };
      /* Storage bond: static on the chassis-internal 172.0.0.0/24, no gateway,
         jumbo end-to-end with the NAS (which runs 9000 on its storage NICs). */
      bond-stor = {
        useDHCP = false;
        mtu = 9000;
        ipv4.addresses = [ { address = "172.0.0.100"; prefixLength = 24; } ];
      };
    };
  };

  systemd = {
    network = {
      netdevs = {
        wlp68s0 = {
          enable = false;
        };
        /* enp131s0f0np0 / enp131s0f1np1 are no longer disabled here: they are now
           members of bond-stor (the 40G storage bond). */
      };
    };
  };

  /* nixos-switch (common/rebuild.nix): the flake attribute differs from the hostname. */
  setkeh.rebuild.flakeHost = "workstation";

  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  /* Build parallelism by memory, not core count. The default (max-jobs auto, cores 0)
     means 48 x 48 on this Threadripper: one C++ derivation ran -j48 at ~1.1 GB per
     compiler and swapped the desktop to a standstill (2026-10-05). Worst case here is
     2 x 16 = 32 compilers, ~35 GB, which leaves room for the desktop in 62 GB. */
  nix.settings.max-jobs = 2;
  nix.settings.cores = 16;
  nix.nixPath = [ "nixpkgs=${inputs.nixpkgs}" ];
  nix.registry.nixpkgs.flake = inputs.nixpkgs;

  /* Tailscale Client Options */
  services.tailscale.useRoutingFeatures = "client";

  /* Set your time zone. */
  time.timeZone = "Australia/Sydney";

  /* Select internationalisation properties. */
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

  programs.niri.enable = true;

  /* Login manager: greetd + tuigreet launching a niri session */
  services.greetd = {
    enable = true;
    settings.default_session = {
      command = "${pkgs.tuigreet}/bin/tuigreet --time --cmd niri-session";
      user = "greeter";
    };
  };

  /* XDG portals: screenshots, file pickers, screen share */
  xdg.portal = {
    enable = true;
    extraPortals = [ pkgs.xdg-desktop-portal-wlr ];
    config.common.default = "*";
   };

  /* Electron/Chromium apps run native Wayland (helps VS Code, Claude-in-Chrome, etc.) */
  environment.sessionVariables.NIXOS_OZONE_WL = "1";

  boot.initrd.kernelModules = [ "amdgpu" ];

  /* Ensure unprivaledge user namespaces are allowed for Bubblewrap */
  security.allowUserNamespaces = true;

  hardware.graphics = {
    enable = true;
    enable32Bit = true;                 /* 32-bit for Steam/Wine/Proton */
    extraPackages = with pkgs; [
      rocmPackages.clr.icd              /* OpenCL via ROCm runtime (optional) */
      /* NOTE: RADV (bundled with Mesa) is the default Vulkan driver — do NOT add amdvlk. */
    ];
  };

  users.users.setkeh = {
    isNormalUser = true;
    description = "setkeh";
    extraGroups = [ "networkmanager" "wheel" "video" "render" "kvm" "dialout" "uucp" "onepassword" "onepassword-cli" "openrazer" ];
  };

  /* Start the user manager at boot so user timers (the hourly restic backup) run
     without a login session. */
  users.users.setkeh.linger = true;

  hardware.openrazer.enable = true;

  /* BlackWidow V4 X reactive lighting (razer-effects flake input). Gives setkeh
     read-only access to that keyboard's input nodes and runs as a user service. */
  services.razer-reactive = {
    enable = true;
    user = "setkeh";
  };

  /* These packages to make yubikey work */
  environment.systemPackages = with pkgs; [
    yubikey-manager
    libfido2
    ccid
    age-plugin-yubikey
    age
    nfs-utils
    pciutils

    /* Claude Specific Packages */
    claude-desktop
    claude-code

    /* Claude Requires KVM for co-work*/
    qemu_kvm
    OVMF
    virtiofsd

    /* Sandbox Packages */
    bubblewrap
  ];

  /* Claude Desktop requires nix-ld */
  programs.nix-ld.enable = true;

  /* Systemd Config */
  systemd = {
    tmpfiles.rules = [
      "d /usr/share/OVMF 0755 root root -"
      "L+ /usr/share/OVMF/OVMF_CODE.fd    - - - - ${pkgs.OVMF.firmware}"
      "L+ /usr/share/OVMF/OVMF_CODE_4M.fd - - - - ${pkgs.OVMF.firmware}"
      "L+ /usr/share/OVMF/OVMF_VARS.fd    - - - - ${pkgs.OVMF.variables}"
      "L+ /usr/share/OVMF/OVMF_VARS_4M.fd - - - - ${pkgs.OVMF.variables}"

      "d /usr/libexec 0755 root root -"
      "L+ /usr/libexec/virtiofsd - - - - ${pkgs.virtiofsd}/bin/virtiofsd"
    ];

    coredump.settings.Coredump = {
      ProcessSizeMax = "1G";
      ExternalSizeMax = "1G";
    };
  };

  environment.shellInit = ''
    export SSH_AUTH_SOCK=$(gpgconf --list-dirs agent-ssh-socket)
  '';

  /* System Services */
  services = {
    openssh = {
      enable = true;
    };

    fstrim = {
      enable = true;
    };

    /* NDI discovery is mDNS, which libndi does through avahi on Linux. */
    avahi = {
      enable = true;
      openFirewall = true;  /* UDP 5353 */
    };

      /* Keyring */
    gnome = {
      gnome-keyring = {
        enable = true;
      };
    };
  };

  /* Program Defs*/
  programs = {
    /* Install firefox.*/
    firefox.enable = true;

  /* Steam. The FHS environment, controller udev rules and Proton compat tools
     are system-level; the user-side tools live in home/workstation/steam. */
    steam = {
      enable = true;
      extraCompatPackages = [ pkgs.proton-ge-bin ];  /* Proton-GE for stubborn titles */
      protontricks.enable = true;
      gamescopeSession.enable = true;
    };

    gamemode = {
      enable = true;
    };

  /* OBS lives here rather than in home packages: the virtual camera needs the
     v4l2loopback kernel module, which only the system can load. */
    obs-studio = {
      enable = true;
      enableVirtualCamera = true;
      /* NDI in and out (DistroAV, formerly obs-ndi); pulls in the unfree NDI 6 runtime. */
      plugins = [
        pkgs.obs-studio-plugins.distroav
        pkgs.obs-studio-plugins.obs-backgroundremoval
      ];
    };
  };

  /* NDI stream ports (docs.ndi.video, "NDI Related Network Ports"): 5960 source query,
     5961+ one per stream, 6960+ receiving and 7960+ sending in multi-TCP/UDP modes.
     Thirty of each is far more than a few streams use. */
  networking.firewall = {
    allowedTCPPortRanges = [
      { from = 5960; to = 5990; }
      { from = 6960; to = 6990; }
      { from = 7960; to = 7990; }
    ];
    allowedUDPPortRanges = [
      { from = 5960; to = 5990; }
      { from = 6960; to = 6990; }
      { from = 7960; to = 7990; }
    ];
  };

  /* Allow unfree packages */
  nixpkgs.config.allowUnfree = true;

  /* RECOMMENDED: run ROCm PyTorch in a container, not a Nix build. */
  virtualisation.podman.enable = true;
  /*   podman run --device=/dev/kfd --device=/dev/dri \
       --group-add keep-groups --security-opt seccomp=unconfined \
       -it rocm/pytorch:latest

   Non-7900 RDNA3 (7800/7700 = gfx1101/1102) may need this; 7900s do NOT:
   environment.variables.HSA_OVERRIDE_GFX_VERSION = "11.0.0";

   ---------- optional: NATIVE ROCm instead of containers ----------
   environment.systemPackages = with pkgs; [ rocmPackages.rocminfo rocmPackages.rocm-smi ];
   systemd.tmpfiles.rules = [ "L+ /opt/rocm - - - - ${pkgs.rocmPackages.clr}" ];*/

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It's perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "26.05"; # Did you read the comment?
}
