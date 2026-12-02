# Registry definitions are ordinary definitions of the host's user; expected lists are the receiver's native order.
{ denTest, lib, ... }:
let
  groupsOpt = {
    den.schema.user.imports = [
      {
        options.groups = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
        };
        options.shell = lib.mkOption {
          type = lib.types.str;
          default = "sh";
        };
      }
      { groups = [ "base" ]; }
    ];
  };
  joinedDecl = {
    options.users = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule { config.groups = [ "joined" ]; });
    };
  };
  checkedDecl = {
    options.users = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.addCheck (lib.types.submodule { config.groups = [ "joined" ]; }) (
          v: !(builtins.isAttrs v && v ? planted)
        )
      );
    };
  };
  # The host user's `groups` as the effective element type merges its definitions
  # in one evaluation, read beside the composed value.
  typedProbe = {
    den.schema.host.imports = [
      (
        { options, ... }:
        {
          options.__typedTux = lib.mkOption {
            type = lib.types.raw;
            readOnly = true;
            default =
              let
                o = options.users;
                defs = lib.concatMap (
                  d:
                  lib.optional (d.value ? tux) {
                    inherit (d) file;
                    value = d.value.tux;
                  }
                ) o.definitionsWithLocations;
              in
              (o.type.nestedTypes.elemType.merge (o.loc ++ [ "tux" ]) defs).groups;
          };
        }
      )
    ];
  };
  tuxOf = den: den.hosts.x86_64-linux.igloo.users.tux;
in
{
  flake.tests.user-registry-delivery = {

    # No registry definition: a host re-declaring `users` reads as main.
    test-legacy-joined = denTest (
      { den, ... }:
      {
        imports = [
          groupsOpt
          typedProbe
        ];
        den.schema.host.imports = [ joinedDecl ];
        den.hosts.x86_64-linux.igloo.users.tux.groups = [ "video" ];
        expr = {
          typed = den.hosts.x86_64-linux.igloo.__typedTux;
          composed = (tuxOf den).groups;
        };
        expected = {
          typed = [
            "base"
            "joined"
            "video"
          ];
          composed = [
            "base"
            "joined"
            "video"
          ];
        };
      }
    );

    # Native order: an attrset registry definition and a function one with the
    # same payload land where the receiver puts each shape.
    test-native-attr = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux.groups = [ "wheel" ];
        den.schema.host.imports = [ joinedDecl ];
        den.hosts.x86_64-linux.igloo.users.tux.groups = [ "video" ];
        expr = (tuxOf den).groups;
        expected = [
          "base"
          "joined"
          "video"
          "wheel"
        ];
      }
    );
    test-native-fn = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux =
          { ... }:
          {
            groups = [ "fn" ];
          };
        den.schema.host.imports = [ joinedDecl ];
        den.hosts.x86_64-linux.igloo.users.tux.groups = [ "video" ];
        expr = (tuxOf den).groups;
        expected = [
          "base"
          "fn"
          "joined"
          "video"
        ];
      }
    );

    # A registry-only field: the host lists the user, the registry sets it.
    test-registry-only = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux.groups = [ "wheel" ];
        den.schema.host.imports = [ joinedDecl ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        expr = (tuxOf den).groups;
        expected = [
          "base"
          "joined"
          "wheel"
        ];
      }
    );

    # The receiver's own check applies to a registry definition.
    test-checked-valid = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux.groups = [ "wheel" ];
        den.schema.host.imports = [ checkedDecl ];
        den.hosts.x86_64-linux.igloo.users.tux.groups = [ "video" ];
        expr = (tuxOf den).groups;
        expected = [
          "base"
          "joined"
          "video"
          "wheel"
        ];
      }
    );
    test-checked-invalid = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux.planted = true;
        den.schema.host.imports = [ checkedDecl ];
        den.hosts.x86_64-linux.igloo.users.tux.groups = [ "video" ];
        expr = (tuxOf den).groups;
        expectedError = {
          type = "ThrownError";
          msg = "is not of type";
        };
      }
    );

    # Priority and conflicts are the receiver's own.
    test-priority = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux.groups = lib.mkForce [ "wheel" ];
        den.hosts.x86_64-linux.igloo.users.tux.groups = [ "video" ];
        expr = (tuxOf den).groups;
        expected = [ "wheel" ];
      }
    );
    test-scalar-conflict = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux.shell = "zsh";
        den.hosts.x86_64-linux.igloo.users.tux.shell = "fish";
        expr = (tuxOf den).shell;
        expectedError = {
          type = "ThrownError";
          msg = "conflicting definition values";
        };
      }
    );

    # A function definition gets the host user's module arguments.
    test-receiver-args = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux =
          { host, name, ... }:
          {
            groups = [ "${name}@${host.name}" ];
          };
        den.hosts.x86_64-linux.igloo.users.tux.groups = [ "video" ];
        expr = (tuxOf den).groups;
        expected = [
          "base"
          "tux@igloo"
          "video"
        ];
      }
    );

    # Membership: a registry user a host doesn't name isn't added to it.
    test-membership = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux.groups = [ "wheel" ];
        den.users.carol.groups = [ "x" ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.igloo.users.bob = { };
        expr = builtins.attrNames den.hosts.x86_64-linux.igloo.users;
        expected = [
          "bob"
          "tux"
        ];
      }
    );

    # Lazy siblings: a poisoned registry user, on the host or not, and a poisoned
    # field of the read user, aren't forced by reading another field.
    test-lazy-siblings = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux.groups = [ "wheel" ];
        den.users.tux.shell = throw "den-test: tux.shell forced";
        den.users.bob.groups = throw "den-test: bob forced";
        den.users.carol = throw "den-test: carol forced";
        den.hosts.x86_64-linux.igloo.users.tux.groups = [ "video" ];
        den.hosts.x86_64-linux.igloo.users.bob = { };
        expr = (tuxOf den).groups;
        expected = [
          "base"
          "video"
          "wheel"
        ];
      }
    );

    # A false registry entry beside a host-listed user contributes nothing; the host still registers it.
    test-false-entry-listed = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux = lib.mkIf false { groups = [ "never" ]; };
        den.users.bob.groups = throw "den-test: bob forced";
        den.hosts.x86_64-linux.igloo.users.tux.groups = [ "video" ];
        expr = {
          groups = (tuxOf den).groups;
          registered = den.users ? tux;
        };
        expected = {
          groups = [
            "base"
            "video"
          ];
          registered = true;
        };
      }
    );

    # A false-only name no host lists is absent from the registry.
    test-false-entry-unlisted = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.ghost = lib.mkIf false { groups = [ "never" ]; };
        den.users.bob.groups = throw "den-test: bob forced";
        den.hosts.x86_64-linux.igloo.users.tux = { };
        expr = {
          names = builtins.attrNames den.users;
          has = den.users ? ghost;
          lookup = den.users.ghost or "absent";
        };
        expected = {
          names = [
            "bob"
            "tux"
          ];
          has = false;
          lookup = "absent";
        };
      }
    );

    # A priority on a whole entry acts as it would on the same definition in the host.
    test-entry-mkdefault = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux = lib.mkDefault { groups = [ "reg" ]; };
        den.hosts.x86_64-linux.igloo.users.tux.groups = [ "video" ];
        expr = (tuxOf den).groups;
        expected = [
          "base"
          "video"
        ];
      }
    );
    test-entry-mkdefault-host-form = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.hosts.x86_64-linux.igloo.users.tux = lib.mkMerge [
          (lib.mkDefault { groups = [ "reg" ]; })
          { groups = [ "video" ]; }
        ];
        expr = (tuxOf den).groups;
        expected = [
          "base"
          "video"
        ];
      }
    );
    test-entry-mkforce = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux = lib.mkForce { groups = [ "reg" ]; };
        den.hosts.x86_64-linux.igloo.users.tux.groups = [ "video" ];
        expr = (tuxOf den).groups;
        expected = [
          "base"
          "reg"
        ];
      }
    );
    test-entry-mkforce-host-form = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.hosts.x86_64-linux.igloo.users.tux = lib.mkMerge [
          (lib.mkForce { groups = [ "reg" ]; })
          { groups = [ "video" ]; }
        ];
        expr = (tuxOf den).groups;
        expected = [
          "base"
          "reg"
        ];
      }
    );
    test-entry-mkoverride = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux = lib.mkOverride 90 { groups = [ "reg" ]; };
        den.hosts.x86_64-linux.igloo.users.tux.groups = [ "video" ];
        expr = (tuxOf den).groups;
        expected = [
          "base"
          "reg"
        ];
      }
    );

    # A host whose `users` is wrapped still receives the registry.
    test-wrapped-host-users = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux.groups = [ "wheel" ];
        den.hosts.x86_64-linux.igloo.users = lib.mkIf true { tux = { }; };
        expr = (tuxOf den).groups;
        expected = [
          "base"
          "wheel"
        ];
      }
    );

    # Every host-listed user is registered, whatever shape declares it.
    test-auto-registration = denTest (
      { den, ... }:
      {
        imports = [
          groupsOpt
          (
            { ... }:
            {
              den.hosts.x86_64-linux.igloo.users.amy = { };
            }
          )
        ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.iceberg.users = lib.mkIf true { cy = { }; };
        den.hosts.flat = {
          system = "x86_64-linux";
          users.dee = { };
        };
        den.hosts.x86_64-linux.fnhost =
          { ... }:
          {
            users.eve = { };
          };
        den.hosts.x86_64-linux.offhost.users = lib.mkIf false { zed = { }; };
        expr = builtins.attrNames den.users;
        expected = [
          "amy"
          "cy"
          "dee"
          "eve"
          "tux"
        ];
      }
    );

    # A function-valued host entry receives the registry too; delivery, not placement, is checked.
    test-function-host-entry = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.eve.groups = [ "wheel" ];
        den.hosts.x86_64-linux.fnhost =
          { ... }:
          {
            users.eve.groups = [ "own" ];
          };
        expr = builtins.sort builtins.lessThan den.hosts.x86_64-linux.fnhost.users.eve.groups;
        expected = [
          "base"
          "own"
          "wheel"
        ];
      }
    );

    # A key listed under a false `mkIf` isn't membership: no delivery, no registration by that host.
    test-false-host-listing = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux.groups = [ "wheel" ];
        den.hosts.x86_64-linux.igloo.users = {
          tux = lib.mkIf false { };
          zed = lib.mkIf false { };
          amy = { };
        };
        expr = {
          onHost = builtins.attrNames den.hosts.x86_64-linux.igloo.users;
          registered = builtins.attrNames den.users;
        };
        expected = {
          onHost = [ "amy" ];
          registered = [
            "amy"
            "tux"
          ];
        };
      }
    );
  };
}
