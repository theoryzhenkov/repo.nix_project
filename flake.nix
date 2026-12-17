{
  description = "Canonical Nix pins and project tooling for TheoR repositories";

  inputs = {
    # Keep this aligned with Nebula/theor-ops unless intentionally updating the
    # canonical project package set.
    nixpkgs.url = "github:NixOS/nixpkgs/b12141ef619e0a9c1c84dc8c684040326f27cdcc";
    flake-parts.url = "github:hercules-ci/flake-parts";
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    git-hooks-nix = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Rust toolchains from a project's rust-toolchain.toml, so rustup (CI,
    # release builds) and the nix devshell read one version pin.
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    special = {
      url = "github:theoryzhenkov/SPECial";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{ self, nixpkgs, ... }:
    let
      inherit (nixpkgs) lib;

      systems = [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ];

      forEachSystem = f: lib.genAttrs systems (system: f system (self.lib.mkPkgs system));

      baseToolNames = [
        "age"
        "bash"
        "bun"
        "copier"
        "coreutils"
        "deadnix"
        "direnv"
        "fd"
        "git"
        "jq"
        "jujutsu"
        "just"
        "nil"
        "nix"
        "nixd"
        "nixfmt"
        "nodejs"
        "python"
        "ripgrep"
        "shellcheck"
        "sops"
        "shfmt"
        "special"
        "statix"
        "uv"
        "yq"
      ];

      linuxToolNames = [
        "docker"
        "docker-buildx"
        "docker-compose"
      ];
    in
    {
      lib = {
        inherit systems baseToolNames linuxToolNames;

        mkPkgs =
          system:
          import nixpkgs {
            inherit system;
            config.allowUnfree = true;
          };

        toolsetFor =
          pkgs:
          {
            age = pkgs.age;
            bash = pkgs.bashInteractive;
            bun = pkgs.bun;
            copier = pkgs.copier;
            coreutils = pkgs.coreutils;
            deadnix = pkgs.deadnix;
            direnv = pkgs.direnv;
            fd = pkgs.fd;
            git = pkgs.git;
            jq = pkgs.jq;
            jujutsu = pkgs.jujutsu;
            just = pkgs.just;
            nil = pkgs.nil;
            nix = pkgs.nix;
            nixd = pkgs.nixd;
            nixfmt = pkgs.nixfmt;
            nodejs = pkgs.nodejs_24;
            python = pkgs.python313;
            ripgrep = pkgs.ripgrep;
            shellcheck = pkgs.shellcheck;
            sops = pkgs.sops;
            shfmt = pkgs.shfmt;
            special = inputs.special.packages.${pkgs.stdenv.hostPlatform.system}.special;
            statix = pkgs.statix;
            uv = pkgs.uv;
            yq = pkgs.yq;
          }
          // lib.optionalAttrs pkgs.stdenv.isLinux {
            docker = pkgs.docker;
            docker-buildx = pkgs.docker-buildx;
            docker-compose = pkgs.docker-compose;
          };

        toolPackages =
          pkgs: names:
          let
            toolset = self.lib.toolsetFor pkgs;
          in
          map (
            name:
            toolset.${name} or (throw "unknown TheoR project tool ${name} for ${pkgs.system}")
          ) names;

        # The Rust toolchain a project's rust-toolchain.toml names, with the
        # components it lists. Use the same file rustup reads, so local and CI
        # builds cannot drift:
        #   theor-project.lib.rustToolchainFromFile pkgs ./rust-toolchain.toml
        rustToolchainFromFile =
          pkgs: file: (pkgs.extend inputs.rust-overlay.overlays.default).rust-bin.fromRustupToolchainFile file;

        defaultToolNamesFor =
          pkgs:
          baseToolNames ++ lib.optionals pkgs.stdenv.isLinux linuxToolNames;

        mkDevShell =
          {
            system,
            tools ? null,
            extraPackages ? [ ],
            shellHook ? "",
          }:
          let
            pkgs = self.lib.mkPkgs system;
            selectedTools = if tools == null then self.lib.defaultToolNamesFor pkgs else tools;
          in
          pkgs.mkShell {
            packages = self.lib.toolPackages pkgs selectedTools ++ extraPackages;
            inherit shellHook;
          };
      };

      packages = forEachSystem (
        system: pkgs:
        let
          toolset = self.lib.toolsetFor pkgs;
          flakePolicy = pkgs.writeShellApplication {
            name = "theor-flake-policy";
            runtimeInputs = [ pkgs.python3 ];
            text = ''
              exec python3 ${./bin/theor-flake-policy.py} "$@"
            '';
          };
          toolbox = pkgs.buildEnv {
            name = "theor-project-tools";
            paths = self.lib.toolPackages pkgs (self.lib.defaultToolNamesFor pkgs);
          };
        in
        toolset
        // {
          default = toolbox;
          inherit flakePolicy toolbox;
        }
      );

      devShells = forEachSystem (system: pkgs: {
        default = self.lib.mkDevShell { inherit system; };
        minimal = self.lib.mkDevShell {
          inherit system;
          tools = [
            "git"
            "just"
            "nix"
            "nixfmt"
          ];
        };
      });

      checks = forEachSystem (system: pkgs: {
        flake-policy = pkgs.runCommand "theor-flake-policy-self" { } ''
          ${self.packages.${system}.flakePolicy}/bin/theor-flake-policy ${./.}
          touch $out
        '';
      });
    };
}
