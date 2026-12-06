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
  rec3 = den: {
    inherit ((tuxOf den)) shell userName groups;
  };
  # A registry entry with one field a host may override, beside fields it doesn't touch.
  regWith = shell: {
    inherit shell;
    userName = "tux-reg";
    groups = [ "wheel" ];
  };
  # Refusals assert the conflict class, not one fold's wording.
  refuses = {
    type = "ThrownError";
    msg = "conflicting definition";
  };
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

    # A registry entry that can't be evaluated at all is a config error: finding the users that carry
    # `hosts` reads every entry once. The error keeps its own message; den adds the user's name as
    # context ("while finding user assignments: den.users.carol could not be evaluated").
    test-lazy-siblings-broken-entry = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux.groups = [ "wheel" ];
        den.users.carol = throw "den-test: carol forced";
        den.hosts.x86_64-linux.igloo.users.tux.groups = [ "video" ];
        expr = (tuxOf den).groups;
        expectedError = {
          type = "ThrownError";
          msg = "den-test: carol forced";
        };
      }
    );

    # A false registry entry beside a host-listed user contributes nothing; the user stays the host's alone.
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
          registered = false;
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
          names = [ "bob" ];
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

    # `den.users` holds declarations only: a user only hosts list is delivered on each host, whatever shape
    # lists it, and is not a key of `den.users`.
    test-host-only-not-registered = denTest (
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
        den.hosts.x86_64-linux.igloo.users.tux.groups = [ "video" ];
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
        expr = {
          registered = builtins.attrNames den.users;
          onHosts = lib.mapAttrs (_: h: builtins.attrNames h.users) den.hosts.x86_64-linux;
          delivered = {
            tux = (tuxOf den).groups;
            eve = den.hosts.x86_64-linux.fnhost.users.eve.groups;
          };
        };
        expected = {
          registered = [ ];
          delivered = {
            tux = [
              "base"
              "video"
            ];
            eve = [ "base" ];
          };
          onHosts = {
            flat = [ "dee" ];
            fnhost = [ "eve" ];
            iceberg = [ "cy" ];
            igloo = [
              "amy"
              "tux"
            ];
            offhost = [ ];
          };
        };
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

    # A key listed under a false `mkIf` isn't membership: no delivery.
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
          amy = den.hosts.x86_64-linux.igloo.users.amy.groups;
          registered = builtins.attrNames den.users;
        };
        expected = {
          onHost = [ "amy" ];
          amy = [ "base" ];
          registered = [ "tux" ];
        };
      }
    );

    # Overriding a registry field: the registry writes `mkDefault`, the host a plain
    # value. Native priority decides; den adds no tie-break.

    # The host's plain value wins; the registry's other fields stay (no whole-record demotion).
    test-registry-default-host-plain-wins = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux = regWith (lib.mkDefault "zsh");
        den.hosts.x86_64-linux.igloo.users.tux.shell = "bash";
        expr = rec3 den;
        expected = {
          shell = "bash";
          userName = "tux-reg";
          groups = [
            "base"
            "wheel"
          ];
        };
      }
    );
    test-registry-default-host-silent = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux = regWith (lib.mkDefault "zsh");
        den.hosts.x86_64-linux.igloo.users.tux = { };
        expr = rec3 den;
        expected = {
          shell = "zsh";
          userName = "tux-reg";
          groups = [
            "base"
            "wheel"
          ];
        };
      }
    );
    # Plain on both sides, disagreeing: refused, never a silent pick.
    test-plain-both-refuses = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux = regWith "zsh";
        den.hosts.x86_64-linux.igloo.users.tux.shell = "bash";
        expr = (tuxOf den).shell;
        expectedError = refuses;
      }
    );
    # The refusal is the field's: a sibling field of the same user still reads.
    test-plain-both-sibling-reads = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux = regWith "zsh";
        den.hosts.x86_64-linux.igloo.users.tux.shell = "bash";
        expr = (tuxOf den).groups;
        expected = [
          "base"
          "wheel"
        ];
      }
    );
    test-default-both-refuses = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux = regWith (lib.mkDefault "zsh");
        den.hosts.x86_64-linux.igloo.users.tux.shell = lib.mkDefault "bash";
        expr = (tuxOf den).shell;
        expectedError = refuses;
      }
    );
    # `mkForce` on the registry pins the value against a host's plain one.
    test-registry-force-beats-host-plain = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux = regWith (lib.mkForce "zsh");
        den.hosts.x86_64-linux.igloo.users.tux.shell = "bash";
        expr = rec3 den;
        expected = {
          shell = "zsh";
          userName = "tux-reg";
          groups = [
            "base"
            "wheel"
          ];
        };
      }
    );
    # Priorities compare by number: the lower wins, whichever side states it.
    test-host-force-beats-registry-override-75 = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux.shell = lib.mkOverride 75 "zsh";
        den.hosts.x86_64-linux.igloo.users.tux.shell = lib.mkForce "bash";
        expr = (tuxOf den).shell;
        expected = "bash";
      }
    );
    test-registry-override-200-beats-host-900 = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux.shell = lib.mkOverride 200 "zsh";
        den.hosts.x86_64-linux.igloo.users.tux.shell = lib.mkOverride 900 "bash";
        expr = (tuxOf den).shell;
        expected = "zsh";
      }
    );
    # Same origin, same priority, disagreeing: refused as between any two definitions.
    test-same-origin-registry-refuses = denTest (
      { den, ... }:
      {
        imports = [
          groupsOpt
          { den.users.tux.shell = "zsh"; }
        ];
        den.users.tux.shell = "fish";
        den.hosts.x86_64-linux.igloo.users.tux = { };
        expr = (tuxOf den).shell;
        expectedError = refuses;
      }
    );
    test-same-origin-host-refuses = denTest (
      { den, ... }:
      {
        imports = [
          groupsOpt
          { den.hosts.x86_64-linux.igloo.users.tux.shell = "zsh"; }
        ];
        den.hosts.x86_64-linux.igloo.users.tux.shell = "fish";
        expr = (tuxOf den).shell;
        expectedError = refuses;
      }
    );
    # A function-valued host entry is an ordinary definition too.
    test-function-host-entry-plain-wins = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux.shell = lib.mkDefault "zsh";
        den.hosts.x86_64-linux.igloo.users.tux = _: { shell = "bash"; };
        expr = (tuxOf den).shell;
        expected = "bash";
      }
    );
    test-function-host-entry-plain-both-refuses = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux.shell = "zsh";
        den.hosts.x86_64-linux.igloo.users.tux = _: { shell = "bash"; };
        expr = (tuxOf den).shell;
        expectedError = refuses;
      }
    );
    # A host's value stays on that host.
    test-no-write-back-between-hosts = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux.shell = lib.mkDefault "zsh";
        den.hosts.x86_64-linux.igloo.users.tux.shell = "bash";
        den.hosts.x86_64-linux.iceberg.users.tux = { };
        expr = {
          igloo = (tuxOf den).shell;
          iceberg = den.hosts.x86_64-linux.iceberg.users.tux.shell;
        };
        expected = {
          igloo = "bash";
          iceberg = "zsh";
        };
      }
    );

    # An undeclared (freeform) field follows the same rules.
    test-freeform-registry-default-host-plain-wins = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux = {
          editor = lib.mkDefault "vim";
          groups = [ "wheel" ];
        };
        den.hosts.x86_64-linux.igloo.users.tux.editor = "nano";
        expr = {
          inherit ((tuxOf den)) editor groups;
        };
        expected = {
          editor = "nano";
          groups = [
            "base"
            "wheel"
          ];
        };
      }
    );
    test-freeform-plain-both-refuses = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux.editor = "vim";
        den.hosts.x86_64-linux.igloo.users.tux.editor = "nano";
        expr = (tuxOf den).editor;
        expectedError = refuses;
      }
    );
    test-freeform-registry-force-beats-host-plain = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux.editor = lib.mkForce "vim";
        den.hosts.x86_64-linux.igloo.users.tux.editor = "nano";
        expr = (tuxOf den).editor;
        expected = "vim";
      }
    );

    # The same through a host schema that re-declares `users` with a stock submodule.
    test-joined-registry-default-host-plain-wins = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.schema.host.imports = [ joinedDecl ];
        den.users.tux = regWith (lib.mkDefault "zsh");
        den.hosts.x86_64-linux.igloo.users.tux.shell = "bash";
        expr = rec3 den;
        expected = {
          shell = "bash";
          userName = "tux-reg";
          groups = [
            "base"
            "joined"
            "wheel"
          ];
        };
      }
    );
    test-joined-plain-both-refuses = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.schema.host.imports = [ joinedDecl ];
        den.users.tux = regWith "zsh";
        den.hosts.x86_64-linux.igloo.users.tux.shell = "bash";
        expr = (tuxOf den).shell;
        expectedError = refuses;
      }
    );
    test-joined-registry-force-beats-host-plain = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.schema.host.imports = [ joinedDecl ];
        den.users.tux = regWith (lib.mkForce "zsh");
        den.hosts.x86_64-linux.igloo.users.tux.shell = "bash";
        expr = rec3 den;
        expected = {
          shell = "zsh";
          userName = "tux-reg";
          groups = [
            "base"
            "joined"
            "wheel"
          ];
        };
      }
    );
    test-joined-freeform-registry-default-host-plain-wins = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.schema.host.imports = [ joinedDecl ];
        den.users.tux = {
          editor = lib.mkDefault "vim";
          groups = [ "wheel" ];
        };
        den.hosts.x86_64-linux.igloo.users.tux.editor = "nano";
        expr = {
          inherit ((tuxOf den)) editor groups;
        };
        expected = {
          editor = "nano";
          groups = [
            "base"
            "joined"
            "wheel"
          ];
        };
      }
    );
    test-joined-freeform-plain-both-refuses = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.schema.host.imports = [ joinedDecl ];
        den.users.tux.editor = "vim";
        den.hosts.x86_64-linux.igloo.users.tux.editor = "nano";
        expr = (tuxOf den).editor;
        expectedError = refuses;
      }
    );

    # Lists still join beside an overridden scalar.
    test-list-join-beside-registry-default = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.tux = regWith (lib.mkDefault "zsh");
        den.hosts.x86_64-linux.igloo.users.tux = {
          shell = "bash";
          groups = [ "video" ];
        };
        expr = rec3 den;
        expected = {
          shell = "bash";
          userName = "tux-reg";
          groups = [
            "base"
            "video"
            "wheel"
          ];
        };
      }
    );
    test-joined-list-join-beside-registry-default = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.schema.host.imports = [ joinedDecl ];
        den.users.tux = regWith (lib.mkDefault "zsh");
        den.hosts.x86_64-linux.igloo.users.tux = {
          shell = "bash";
          groups = [ "video" ];
        };
        expr = rec3 den;
        expected = {
          shell = "bash";
          userName = "tux-reg";
          groups = [
            "base"
            "joined"
            "video"
            "wheel"
          ];
        };
      }
    );
  }
  // (
    # Reads of `den.users` itself: each field resolved among the registry's own definitions.
    let
      onIgloo = {
        den.hosts.x86_64-linux.igloo.users.tux = { };
      };
      two = a: b: [
        { den.users.tux = a; }
        { den.users.tux = b; }
      ];
      mkif9 = {
        den.users.tux = {
          groups = [ "w" ];
          shell = lib.mkIf false "zsh";
          prefs.theme = lib.mkIf false "x";
          prefs.font = "y";
        };
      };
      reg = den: den.users.tux;
      # Both reads succeed with equal values, or both refuse.
      sameAsHost = den: f: builtins.tryEval (f (reg den)) == builtins.tryEval (f (tuxOf den));
      reusedF = x: "f${toString x}";
      reusedFunctor = {
        __functor = _self: x: "fun${toString x}";
        tag = "t";
      };
    in
    {
      # A host's plain value stays on that host; the shared read keeps the registry's.
      test-read-no-write-back = denTest (
        { den, ... }:
        {
          imports = [ groupsOpt ];
          den.users.tux.shell = lib.mkDefault "zsh";
          den.hosts.x86_64-linux.igloo.users.tux.shell = "bash";
          den.hosts.x86_64-linux.iceberg.users.tux = { };
          expr = {
            igloo = (tuxOf den).shell;
            iceberg = den.hosts.x86_64-linux.iceberg.users.tux.shell;
            registry = (reg den).shell;
          };
          expected = {
            igloo = "bash";
            iceberg = "zsh";
            registry = "zsh";
          };
        }
      );
      test-read-priority = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
          ]
          ++ two { shell = lib.mkDefault "zsh"; } { shell = lib.mkForce "fish"; };
          expr = {
            registry = (reg den).shell;
            igloo = (tuxOf den).shell;
          };
          expected = {
            registry = "fish";
            igloo = "fish";
          };
        }
      );
      test-read-same-priority-refuses = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
          ]
          ++ two { shell = lib.mkDefault "zsh"; } { shell = lib.mkDefault "fish"; };
          expr = (reg den).shell;
          expectedError = refuses;
        }
      );
      test-read-plain-refuses = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
          ]
          ++ two { shell = "zsh"; } { shell = "fish"; };
          expr = (reg den).shell;
          expectedError = refuses;
        }
      );
      test-read-equal-agree = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
          ]
          ++ two { shell = "zsh"; } { shell = "zsh"; };
          expr = (reg den).shell;
          expected = "zsh";
        }
      );
      test-read-omitted-absent = denTest (
        { den, ... }:
        {
          imports = [ groupsOpt ];
          den.users.tux.groups = [ "wheel" ];
          den.hosts.x86_64-linux.igloo.users.tux.shell = "bash";
          expr = {
            has = (reg den) ? shell;
            v = (reg den).shell or "absent";
          };
          expected = {
            has = false;
            v = "absent";
          };
        }
      );
      # A throwing field, nested field or unrelated user's field is not forced by a read.
      test-read-lazy = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
          ];
          den.users.tux = {
            shell = lib.mkDefault "zsh";
            editor = throw "t";
            extra = {
              a = 1;
              b = throw "t";
            };
          };
          den.users.bob.groups = throw "t";
          expr = {
            shell = (reg den).shell;
            a = (reg den).extra.a;
          };
          expected = {
            shell = "zsh";
            a = 1;
          };
        }
      );
      # A whole entry that throws fails every den.users read (the registry's `apply` forces each entry).
      test-read-entry-spine-forced = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
          ];
          den.users.bob = throw "t";
          den.users.tux.groups = [ "w" ];
          expr = (reg den).groups;
          expectedError = {
            type = "ThrownError";
            msg = "t";
          };
        }
      );
      test-read-freeform-nested = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
            { den.users.tux.prefs.theme = lib.mkDefault "dark"; }
            { den.users.tux.prefs.theme = "light"; }
            { den.users.tux.prefs = lib.mkIf true { font = "x"; }; }
          ];
          expr = {
            inherit ((reg den).prefs) theme font;
          };
          expected = {
            theme = "light";
            font = "x";
          };
        }
      );
      test-read-list-native-order = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
          ]
          ++ two { groups = [ "a" ]; } { groups = [ "b" ]; };
          expr = {
            same = (reg den).groups == lib.remove "base" (tuxOf den).groups;
            inherit ((reg den)) groups;
          };
          expected = {
            same = true;
            groups = [
              "b"
              "a"
            ];
          };
        }
      );
      # mkBefore / mkAfter order a list as natively; the result is not sorted.
      test-read-list-order-wrappers = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
            { den.users.tux.groups = [ "a" ]; }
            { den.users.tux.groups = lib.mkBefore [ "b" ]; }
            { den.users.tux.groups = lib.mkAfter [ "c" ]; }
          ];
          expr = (reg den).groups;
          expected = [
            "b"
            "a"
            "c"
          ];
        }
      );
      test-read-list-priority = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
          ]
          ++ two { groups = [ "wheel" ]; } { groups = lib.mkForce [ "x" ]; };
          expr = (reg den).groups;
          expected = [ "x" ];
        }
      );
      # A list at a weaker priority is dropped.
      test-read-list-default-dropped = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
            { den.users.tux.groups = [ "wheel" ]; }
            { den.users.tux.groups = [ "video" ]; }
            { den.users.tux.groups = lib.mkDefault [ "x" ]; }
          ];
          expr = {
            hasX = builtins.elem "x" (reg den).groups;
            n = builtins.length (reg den).groups;
          };
          expected = {
            hasX = false;
            n = 2;
          };
        }
      );
      # A wrapper inside a list element is left as is in the shared read (the host discharges it).
      test-read-list-element-wrapper-opaque = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
          ]
          ++ two { groups = [ (lib.mkForce "x") ]; } { groups = [ "y" ]; };
          expr =
            let
              g = (reg den).groups;
            in
            {
              n = builtins.length g;
              hasY = builtins.elem "y" g;
              wrapped = builtins.any (e: (e._type or null) == "override") g;
            };
          expected = {
            n = 2;
            hasY = true;
            wrapped = true;
          };
        }
      );
      # A field under mkIf false is listed in the shared read...
      test-read-mkif-false-enumerate = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
            mkif9
          ];
          expr = {
            has = (reg den) ? shell;
            names = builtins.attrNames (builtins.removeAttrs (reg den) [ "_module" ]);
            nestedHas = (reg den).prefs ? theme;
            font = (reg den).prefs.font;
          };
          expected = {
            has = true;
            names = [
              "groups"
              "prefs"
              "shell"
            ];
            nestedHas = true;
            font = "y";
          };
        }
      );
      # ...and reading it fails; it is not absent.
      test-read-mkif-false-access = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
            mkif9
          ];
          expr = (reg den).shell;
          expectedError = {
            type = "ThrownError";
            msg = "den.users.tux.shell' was accessed but has no value defined";
          };
        }
      );
      test-read-mkif-false-or = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
            mkif9
          ];
          expr = (reg den).shell or "absent";
          expectedError = {
            type = "ThrownError";
            msg = "den.users.tux.shell' was accessed but has no value defined";
          };
        }
      );
      test-read-mkif-false-nested-access = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
            mkif9
          ];
          expr = (reg den).prefs.theme;
          expectedError = {
            type = "ThrownError";
            msg = "den.users.tux.prefs.theme' was accessed but has no value defined";
          };
        }
      );
      test-read-function-form = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
          ];
          den.users.tux =
            { name, host, ... }:
            {
              shell = lib.mkDefault "zsh";
              tag = name;
              groups = [ host.name ];
            };
          expr = {
            inherit ((reg den)) shell tag;
          };
          expected = {
            shell = "zsh";
            tag = "tux";
          };
        }
      );
      # A weaker whole-entry definition is dropped; its fields are absent.
      test-read-entry-priority = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
            { den.users.tux = lib.mkDefault { shell = "zsh"; }; }
            { den.users.tux.groups = [ "wheel" ]; }
          ];
          expr = {
            has = (reg den) ? shell;
            inherit ((reg den)) groups;
          };
          expected = {
            has = false;
            groups = [ "wheel" ];
          };
        }
      );
      test-read-fn-once = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
            { den.users.tux.hook = reusedF; }
          ];
          expr = (reg den).hook 1;
          expected = "f1";
        }
      );
      # The same callable defined twice at one priority: refused or accepted as the host's own merge is on this evaluator.
      test-read-fn-twice-identical = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
          ]
          ++ two { hook = reusedF; } { hook = reusedF; };
          expr = sameAsHost den (u: u.hook 1);
          expected = true;
        }
      );
      # Distinct functions at one priority refuse.
      test-read-fn-twice-distinct = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
          ]
          ++ two { hook = _: "a"; } { hook = _: "b"; };
          expr = (reg den).hook 1;
          expectedError = refuses;
        }
      );
      test-read-fn-priority = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
          ]
          ++ two { hook = _: "plain"; } { hook = lib.mkForce (_: "force"); };
          expr = (reg den).hook 1;
          expected = "force";
        }
      );
      test-read-functor-once = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
            { den.users.tux.hook = reusedFunctor; }
          ];
          expr = (reg den).hook 1;
          expected = "fun1";
        }
      );
      test-read-functor-twice-identical = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
          ]
          ++ two { hook = reusedFunctor; } { hook = reusedFunctor; };
          expr = sameAsHost den (u: u.hook 1);
          expected = true;
        }
      );
      # Incompatible shapes refuse.
      test-read-shape-mismatch = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
          ]
          ++ two { prefs.a = 1; } { prefs = [ "x" ]; };
          expr = (reg den).prefs;
          expectedError = refuses;
        }
      );
      test-read-shape-mismatch-fn-attrs = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
          ]
          ++ two { hook = _: "a"; } { hook.a = 1; };
          expr = builtins.isFunction (reg den).hook;
          expectedError = refuses;
        }
      );
      test-read-shape-mismatch-str-list = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
          ]
          ++ two { editor = "vim"; } { editor = [ "vim" ]; };
          expr = (reg den).editor;
          expectedError = refuses;
        }
      );
      test-read-attrs-merge = denTest (
        { den, ... }:
        {
          imports = [
            groupsOpt
            onIgloo
          ]
          ++ two { prefs.a = 1; } {
            prefs = {
              a = 1;
              b = 2;
            };
          };
          expr = (reg den).prefs;
          expected = {
            a = 1;
            b = 2;
          };
        }
      );
      # The Shared users guide's example, as written.
      test-guide-example = denTest (
        { den, ... }:
        {
          imports = [ groupsOpt ];
          den.users.tux = {
            shell = lib.mkDefault "zsh";
            editor = lib.mkDefault "vim";
            groups = [ "wheel" ];
          };
          den.hosts.x86_64-linux.igloo.users.tux = {
            shell = "fish";
            editor = "nano";
          };
          den.hosts.x86_64-linux.iceberg.users.tux = { };
          expr =
            let
              on = h: {
                inherit (den.hosts.x86_64-linux.${h}.users.tux) shell editor;
                wheel = builtins.elem "wheel" den.hosts.x86_64-linux.${h}.users.tux.groups;
              };
            in
            {
              igloo = on "igloo";
              iceberg = on "iceberg";
            };
          expected = {
            igloo = {
              shell = "fish";
              editor = "nano";
              wheel = true;
            };
            iceberg = {
              shell = "zsh";
              editor = "vim";
              wheel = true;
            };
          };
        }
      );
      # The guide's per-host fix for plain values on both sides: `lib.mkForce` on the one host.
      test-guide-host-force-fix = denTest (
        { den, ... }:
        {
          imports = [ groupsOpt ];
          den.users.tux.shell = "zsh";
          den.hosts.x86_64-linux.igloo.users.tux.shell = lib.mkForce "fish";
          den.hosts.x86_64-linux.iceberg.users.tux = { };
          expr = {
            igloo = (tuxOf den).shell;
            iceberg = den.hosts.x86_64-linux.iceberg.users.tux.shell;
          };
          expected = {
            igloo = "fish";
            iceberg = "zsh";
          };
        }
      );
    }
  );

  # A missing function argument is an EvalError, which tryEval can't catch, so
  # `just ci` can't judge this cell; the `-nix-unit` suffix keeps it out of
  # ci.bash and in `just ci-deep`.
  flake.tests.user-registry-delivery-nix-unit = {
    # A field that needs `host` exists only on a host.
    test-read-function-form-host-arg = denTest (
      { den, ... }:
      {
        imports = [
          groupsOpt
          { den.hosts.x86_64-linux.igloo.users.tux = { }; }
        ];
        den.users.tux =
          { name, host, ... }:
          {
            shell = lib.mkDefault "zsh";
            tag = name;
            groups = [ host.name ];
          };
        expr = den.users.tux.groups;
        expectedError = {
          type = "EvalError";
          msg = "host";
        };
      }
    );
  };
}
