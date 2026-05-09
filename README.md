# TheoR Nix Project Pins

Canonical flake input and tool pins for TheoR project flakes.

Projects should keep their own `flake.nix` and `flake.lock`, but follow this
flake for shared infrastructure inputs. That keeps project environments
reproducible while maximizing `/nix/store` reuse across projects.

## Consumer pattern

```nix
{
  inputs = {
    theor-project.url = "github:theoryzhenkov/repo.nix_project";

    nixpkgs.follows = "theor-project/nixpkgs";
  };
}
```

Use blessed tool packages explicitly when useful:

```nix
devShells.default = pkgs.mkShell {
  packages = [
    theor-project.packages.${system}.just
    theor-project.packages.${system}.bun
    theor-project.packages.${system}.uv
  ];
};
```

or use the helper:

```nix
devShells.default = theor-project.lib.mkDevShell {
  inherit system;
  tools = [ "just" "bun" "uv" ];
};
```

## Policy check

Template-generated repositories should include a check that runs:

```sh
theor-flake-policy .
```

The policy allows this repository to be the canonical source. In downstream
projects it requires shared inputs, especially `nixpkgs`, to follow the
`theor-project` input or resolve to the same locked node.
