# Den without flake-parts

This template provides an example Den setup with stable Nix (no-flakes), no flake-parts and nix-maid instead of home-manager.

It uses [npins](https://github.com/andir/npins) to lock dependencies and [with-inputs](https://github.com/denful/with-inputs) to provide flakes-like inputs resolution.

It configures a single NixOS host with one user.

Try it with:

```shell
npins update den # make sure you use latest Den
```

This template provides runnable apps for each host/home (see modules/nh.nix)

```shell
# default action is `build`
nix-shell -A den.sh --run igloo

# you can specify any other action like `switch`, `repl`, `build`, `--help`
nix-shell -A den.sh --run 'igloo build'
```

or

```shell
nixos-rebuild build --file . -A nixosConfigurations.igloo
```

or

```shell
nix-build -A nixosConfigurations.igloo.config.system.build.toplevel
```

> NOTE: Den places configurations under its `flake` option, following the
> flake outputs schema, even though Den needs neither flakes nor flake-parts.
> `default.nix` returns `.config.flake`, so the attribute paths match a flake's.
