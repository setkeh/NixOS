{
  description = "My Home Manager configuration flake";

  inputs = {
    /* Sops Inputs */
    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";

    /* Nixpkgs inputs */
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    nixpkgs-channel.url = "github:setkeh/nixpkgs-channel";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";

    /* ComfyUI with prebuilt ROCm torch wheels (validated on gfx1100). Keeps its
       own nixpkgs pin on purpose: the wheels are matched to it. */
    comfyui-nix.url = "github:utensils/comfyui-nix";

    /* Home Manager inputs */
    home-manager.url = "github:nix-community/home-manager/release-26.05";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    /* Doom Emacs built entirely in Nix from common/applications/doom-emacs/doom
       (no `doom sync` at runtime). The module and overlay don't use its nixpkgs. */
    nix-doom-emacs-unstraightened.url = "github:marienz/nix-doom-emacs-unstraightened";
    nix-doom-emacs-unstraightened.inputs.nixpkgs.follows = "";

    /* WSL Host inputs */
    nixos-wsl.url = "github:nix-community/NixOS-WSL/main";

    /* Ai-Server specific inputs */
    hermes-agent.url = "github:NousResearch/hermes-agent";

    /* Workstation: Hermes Desktop only. Separate pin from hermes-agent above so
       bumping the desktop never changes what the ai-server builds. */
    hermes-desktop.url = "github:NousResearch/hermes-agent";
    vscode-server.url = "github:nix-community/nixos-vscode-server";

    /* Non System Specific tooling imports */
    claude-desktop.url = "github:aaddrick/claude-desktop-debian";
    claude-code.url = "github:sadjow/claude-code-nix";
    lan-mouse.url = "github:feschber/lan-mouse";

    /* Workstation: custom Razer keyboard effects. Lives on Forgejo, push-mirrored
       to GitHub so it can be fetched without SSH keys. */
    razer-effects.url = "github:setkeh/RazerEffects";
    razer-effects.inputs.nixpkgs.follows = "nixpkgs";

    /* TideMail terminal mail client (workstation + laptop, see common/applications/tidemail).
       Pinned to an unreleased main commit for #205/#206/#209 (after v1.11.0). Once a release
       includes them, switch to the tag, e.g. "github:allisonhere/tidemail/v1.11.1". */
    tidemail.url = "github:allisonhere/tidemail/bfb4423081bd7561b5b20a9c4cbc56f97092a135";
    tidemail.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { 
    self,
    nixpkgs,
    home-manager,
    nixos-wsl,
    sops-nix,
    nixpkgs-channel,
    hermes-agent,
    vscode-server,
    claude-desktop,
    claude-code,
    lan-mouse,
    ...
    }@inputs: {
    lib = {
      mkClaudeInfra = import ./common/claude-infra;
      mkSandbox     = import ./common/sandbox;
    };

    nixosConfigurations = {
      /* Workstation Config */
      workstation = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = { inherit inputs; };
        modules = [
          ./hosts/workstation

          /* Overlay Module */
          ({ config, pkgs, ... }: {
            nixpkgs = {
              overlays = [
                /* My Custom Package Channel */
                nixpkgs-channel.overlays.default

                /* Claude */
                claude-desktop.overlays.default
                claude-code.overlays.default

                /* Custom Package Configuration */
                (import ./etc/overlays/age.nix)

                /* llama-cpp from nixos-unstable (see etc/overlays/llama-cpp.nix) */
                (import ./etc/overlays/llama-cpp.nix inputs.nixpkgs-unstable)

                /* ComfyUI ROCm build (see etc/overlays/comfyui.nix) */
                (import ./etc/overlays/comfyui.nix inputs.comfyui-nix)

                /* umu-launcher from nixos-unstable (see etc/overlays/gaming.nix) */
                (import ./etc/overlays/gaming.nix inputs.nixpkgs-unstable)

                /* OpenRazer from nixos-unstable (see etc/overlays/openrazer.nix) */
                (import ./etc/overlays/openrazer.nix inputs.nixpkgs-unstable)

                /* ghostel for Doom's claude-code-ide (see etc/overlays/emacs-ghostel.nix) */
                (import ./etc/overlays/emacs-ghostel.nix inputs.nixpkgs-unstable)

                /* NDI SDK at the version NDI currently serves (see etc/overlays/ndi.nix) */
                (import ./etc/overlays/ndi.nix)

                /* herdr from nixos-unstable (see etc/overlays/herdr.nix) */
                (import ./etc/overlays/herdr.nix inputs.nixpkgs-unstable)

                /* TideMail (see common/applications/tidemail) */
                inputs.tidemail.overlays.default
              ];
              config = {
                allowUnfree = true;
                allowUnfreePredicate = (_: true);
              };
            };
          })

          sops-nix.nixosModules.sops
          inputs.razer-effects.nixosModules.default

          ({ config, ...}: {
            sops = {
              age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
              defaultSopsFile = ./secrets/workstation.yaml;
              secrets = {
                /* Im not sure if there is a better way to do this but it works for now */
                "workstation/fish_aliases" = {
                  owner = config.users.users.setkeh.name;
                  path = "/home/setkeh/.config/fish/conf.d/alias.fish";
                };
                /* Read by the Home Manager restic backup (common/backup). Decrypted here
                   because HM sops runs as setkeh and has no key for this file. */
                "workstation/restic/repository".owner = config.users.users.setkeh.name;
                "workstation/restic/password".owner = config.users.users.setkeh.name;
              };
            };
          })
        
          home-manager.nixosModules.home-manager
          ({ config, lib, pkgs, ...}: {
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.backupFileExtension = "hm-bak";
            home-manager.sharedModules = [
              inputs.sops-nix.homeManagerModules.sops
              inputs.lan-mouse.homeManagerModules.default
              inputs.hermes-desktop.homeManagerModules.default
              inputs.nix-doom-emacs-unstraightened.homeModule
            ];
            home-manager.users.setkeh = { config, pkgs, ... }: {
              imports = [
                ./home/workstation
              ];
            };
          })
        ];
      };

      /* WSL Config */
      wsl = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          nixos-wsl.nixosModules.default
          ./hosts/wsl

          /* Overlay Module */
          ({ config, pkgs, ... }: {
            nixpkgs = {
              overlays = [
                /* My Custom Package Channel */
                nixpkgs-channel.overlays.default

                /* Local Package Overlays */
                (import ./etc/overlays/age.nix)
              ];
              config = {
                allowUnfree = true;
                allowUnfreePredicate = (_: true);
              };
            };
          })

          sops-nix.nixosModules.sops

          ({ config, ...}: {
            sops = {
              age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
              defaultSopsFile = ./secrets/nixos-e7250.yaml;
              secrets = {
                /* Im not sure if there is a better way to do this but it works for now */
                "nixos-e7250/fish_aliases" = {
                  owner = config.users.users.setkeh.name;
                  path = "/home/setkeh/.config/fish/conf.d/alias.fish";
                };
              };
            };
          })
        
          home-manager.nixosModules.home-manager
          ({ config, lib, pkgs, ...}: {
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.sharedModules = [
              inputs.sops-nix.homeManagerModules.sops
            ];
            home-manager.users.setkeh = { config, pkgs, ... }: {
              imports = [
                ./home/wsl
              ];
            };
          })
        ];
      };

      /* E7250 Laptop Config */
      nixos-e7250 = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          ./hosts/nixos-e7250

          /* Overlay Module */
          ({ config, pkgs, ... }: {
            nixpkgs = {
              overlays = [
                /* My Custom Package Channel */
                nixpkgs-channel.overlays.default

                /* Custom Package Configuration */
                (import ./etc/overlays/slstatus.nix)
                (import ./etc/overlays/dwm.nix)
                (import ./etc/overlays/age.nix)

                /* herdr from nixos-unstable (see etc/overlays/herdr.nix) */
                (import ./etc/overlays/herdr.nix inputs.nixpkgs-unstable)

                /* TideMail (see common/applications/tidemail) */
                inputs.tidemail.overlays.default
              ];
              config = {
                allowUnfree = true;
                allowUnfreePredicate = (_: true);
              };
            };
          })

          sops-nix.nixosModules.sops

          ({ config, ...}: {
            sops = {
              age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
              defaultSopsFile = ./secrets/nixos-e7250.yaml;
              secrets = {
                /* Im not sure if there is a better way to do this but it works for now */
                "nixos-e7250/fish_aliases" = {
                  owner = config.users.users.setkeh.name;
                  path = "/home/setkeh/.config/fish/conf.d/alias.fish";
                };
              };
            };
          })
        
          home-manager.nixosModules.home-manager
          ({ config, lib, pkgs, ...}: {
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.backupFileExtension = "hm-bak";
            home-manager.sharedModules = [
              inputs.sops-nix.homeManagerModules.sops
              inputs.lan-mouse.homeManagerModules.default
            ];
            home-manager.users.setkeh = { config, pkgs, ... }: {
              imports = [
                ./home/nixos-e7250
              ];
            };
          })
        ];
      };

      /* Ai-Server Config */
      nixos-ai-server = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          ./hosts/nixos-ai-server

          /* Overlay Module */
          ({ config, pkgs, ... }: {
            nixpkgs = {
              overlays = [
                /* My Custom Package Channel */
                nixpkgs-channel.overlays.default

                /* Custom Package Configuration */
                (import ./etc/overlays/slstatus.nix)
                (import ./etc/overlays/dwm.nix)
                (import ./etc/overlays/age.nix)
              ];
              config = {
                allowUnfree = true;
                allowUnfreePredicate = (_: true);
              };
            };
          })

          sops-nix.nixosModules.sops

          ({ config, ...}: {
            sops = {
              age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
              defaultSopsFile = ./secrets/nixos-ai-server.yaml;
              secrets = {
                # Im not sure if there is a better way to do this but it works for now 
                "nixos-ai-server/fish_aliases" = {
                  owner = config.users.users.setkeh.name;
                  path = "/home/setkeh/.config/fish/conf.d/alias.fish";
                };

                # Add Hermes secrets
                "hermes/env" = {
                  sopsFile = ./secrets/hermes.yaml;
                  owner = "hermes";
                  group = "hermes";
                  path = "/var/lib/sops/secrets/.hermes/.env";
                };

                # Add Honcho secrets
                "honcho/env" = {
                  sopsFile = ./secrets/honcho.yaml;
                  owner = "root";
                  group = "root";
                  path = "/var/lib/honcho/.honcho/.env";
                };

                # Add Honcho DB_PASSWORD secret
                "DB_PASSWORD" = {
                  sopsFile = ./secrets/honcho_db.yaml;
                  path = "/var/lib/sops/secrets/DB_PASSWORD";
                };
              };
            };
          })
        
          home-manager.nixosModules.home-manager
          ({ config, lib, pkgs, ...}: {
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.sharedModules = [
              inputs.sops-nix.homeManagerModules.sops
            ];
            home-manager.users.setkeh = { config, pkgs, ... }: {
              imports = [
                ./home/ai-server
              ];
            };
          })

          hermes-agent.nixosModules.default

          /* Setup VScode remote server */
          vscode-server.nixosModules.default
          ({ config, pkgs, ... }: {
            services.vscode-server.enable = true;
          })
        ];
      };
    };
  };
}
