# modules/den.nix
{
  inputs,
  den,
  lib,
  ...
}:
{
  imports = [ inputs.den.flakeModule ];

  den.schema.user.classes = lib.mkDefault [ "homeManager" ];
  den.schema.user.imports = [
    {
      options.editor = lib.mkOption {
        type = lib.types.str;
        default = "nano";
      };
    }
  ];

  den.default.homeManager.home.stateVersion = lib.mkDefault "25.11";

  den.users.tux.editor = lib.mkDefault "vim";

  den.hosts.x86_64-linux = {
    igloo.users.tux = { };
    iceberg.users.tux.editor = "helix";
  };

  den.homes.x86_64-linux.tux = { };

  den.default.includes = [ den.batteries.hostname ];

  den.aspects.igloo.nixos =
    { pkgs, ... }:
    {
      imports = [ ../configuration.nix ];
      environment.systemPackages = [ pkgs.hello ];
    };
  den.aspects.iceberg.nixos.imports = [ ../hosts/iceberg/configuration.nix ];

  den.aspects.tux = {
    includes = [
      den.batteries.define-user
      den.batteries.primary-user
      (
        { user, ... }:
        {
          homeManager =
            { pkgs, ... }:
            {
              home.packages = [ pkgs.${user.editor} ];
            };
        }
      )
    ];
    homeManager =
      { pkgs, ... }:
      {
        home.packages = [ pkgs.htop ];
      };
  };
}
