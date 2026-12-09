{ lib, den, ... }:
let

  mkApp =
    getCommand:
    {
      outPrefix ? [ ],
      fromFlake ? true,
      fromPath ? ".",
      defaultAction ? "build",
      defaultArgs ? [ ],
    }:
    pkgs: item:
    pkgs.writeShellApplication {
      name = item.name;
      runtimeInputs = [ pkgs.nh ];
      text =
        let
          command = getCommand item;
          path = published item;
          attr = if command == "home" then "" else lib.concatStringsSep "." (outPrefix ++ path);
          from =
            (
              if fromFlake then
                [ "${fromPath}#${attr}" ]
              else
                [
                  "--file"
                  fromPath
                  attr
                ]
            )
            ++ (lib.optionals (command == "home") [
              "-c"
              (lib.last path)
            ]);

          args = lib.concatStringsSep " " (from ++ defaultArgs);
        in
        ''
          action="''${1:-${defaultAction}}"
          shift || true
          exec nh ${command} "$action" ${args} "$@"
        '';
    };

  os = mkApp (
    host:
    {
      darwin = "darwin";
      nixos = "os";
    }
    .${host.class}
  );
  hm = mkApp (_: "home");

  # An `external` host is never built, so it has no nh command.
  hosts = lib.filter (h: h.class != "external") (
    lib.concatMap lib.attrValues (lib.attrValues den.hosts)
  );
  homes = lib.concatMap lib.attrValues (lib.attrValues den.homes);

  # The output path den publishes: a name on two systems becomes `name@system`,
  # as in aspects/fx/edges/instantiate.nix (disambiguate).
  published =
    item:
    let
      same = lib.filter (i: i.intoAttr == item.intoAttr) (hosts ++ homes);
      multiSystem = builtins.length (lib.unique (map (i: i.system) same)) > 1;
    in
    if multiSystem then
      lib.init item.intoAttr ++ [ "${lib.last item.intoAttr}@${item.system}" ]
    else
      item.intoAttr;

  # Like flake packages, each system's set has only the items on that system.
  onSystem = pkgs: lib.filter (i: i.system == pkgs.stdenv.hostPlatform.system);

  hostApps = args: pkgs: map (os args pkgs) (onSystem pkgs hosts);
  homeApps = args: pkgs: map (hm args pkgs) (onSystem pkgs homes);
  denApps = args: pkgs: (hostApps args pkgs) ++ (homeApps args pkgs);

  denShell =
    args: pkgs:
    pkgs.mkShell {
      buildInputs = [ pkgs.nh ] ++ (denApps args pkgs);
    };

  denPackages =
    args: pkgs:
    lib.listToAttrs (
      map (a: {
        name = a.name;
        value = a;
      }) (denApps args pkgs)
    );

in
{
  inherit
    denPackages
    denShell
    homeApps
    hostApps
    denApps
    ;
}
