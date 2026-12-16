{ den, lib, ... }:
let
  inherit (den.lib) acceptance;

  description = ''
    A host takes its users' Den attribute values. Each user's values are exposed up to
    the host (pipe.expose), so the host's own pipe decides their shape: with
    pipe.withProvenance there, each carries the user it came from. Declared on
    the host side only. Both arguments are optional: left out, every attribute and
    every user; `[ ]`, none. `users` names Den users
    (`den.hosts.<sys>.<host>.users.<name>`, read as `user.name`), not OS login
    names.

       den.aspects.igloo.includes = [ (den.batteries.user-attributes { attributes = [ "preserveHome" ]; }) ];
       den.aspects.igloo.includes = [
         (den.batteries.user-attributes { attributes = [ "preserveHome" ]; users = [ "tux" ]; })
       ];
       den.aspects.igloo.includes = [ den.batteries.user-attributes ];   # every attribute, every user
  '';

  # Like user-aspects, the battery reads the host's admits itself: denied, the
  # host takes nothing; under `default = "deny"` it must be allowed.
  gate =
    host: publish:
    let
      kind = builtins.head (lib.splitString ":" host.id_hash);
      layers = [
        ((den.schema.${kind} or { }).admits or { })
        ((host.aspect or { }).admits or { })
      ];
      has =
        l: builtins.any (layer: builtins.elem den.batteries.user-attributes (layer.${l} or [ ])) layers;
      defaultDeny = builtins.any (layer: (layer.default or null) == "deny") layers;
    in
    if has "deny" then
      [ ]
    else if defaultDeny && !(has "allow") then
      throw "den: ${host.name} includes den.batteries.user-attributes but admits.default = \"deny\" and it is not in admits.allow; add it to admits.allow"
    else
      publish;

  checkArgs =
    args:
    let
      unknownArgs = builtins.attrNames (
        removeAttrs args [
          "attributes"
          "users"
        ]
      );
      unregistered = builtins.filter (q: !((den.attributes or { }) ? ${q})) (args.attributes or [ ]);
    in
    if unknownArgs != [ ] then
      throw "den: den.batteries.user-attributes takes `attributes` and `users`, not `${lib.concatStringsSep "`, `" unknownArgs}`"
    else if unregistered != [ ] then
      throw "den: den.batteries.user-attributes: `${lib.head unregistered}` isn't a registered Den attribute (den.attributes)"
    else
      args;

  # Host scope only, so including it on a user publishes nothing: a user
  # can't push its data into a host.
  publishFor = args: {
    __isPolicy = true;
    name = "user-attributes-accept(${builtins.toJSON args})";
    fn =
      { host, ... }@ctx:
      lib.optionals (!(ctx ? user) && host ? id_hash) (
        gate host [
          (den.lib.policy.resolve { ${acceptance.userAttributesKey host args} = checkArgs args; })
        ]
      );
  };

  battery = args: {
    name = "user-attributes(${builtins.toJSON args})";
    meta.aspect-chain = [
      "den"
      "batteries"
    ];
    inherit description;
    includes = [ (publishFor args) ];
  };

  # In every user scope: exposes the attributes the user's host published for it.
  exposeAccepted = {
    __isPolicy = true;
    name = "user-attributes";
    fn =
      { host, user, ... }@ctx:
      let
        records = map (k: ctx.${k}) (
          builtins.filter (lib.hasPrefix (acceptance.userAttributesPrefix host)) (builtins.attrNames ctx)
        );
        forUser = builtins.filter (r: !(r ? users) || builtins.elem user.name r.users) records;
        names = lib.unique (
          lib.concatMap (r: r.attributes or (builtins.attrNames (den.attributes or { }))) forUser
        );
      in
      lib.optionals (host ? id_hash && !(ctx ? home)) (
        map (q: den.lib.policy.pipe.from q [ den.lib.policy.pipe.expose ]) names
      );
  };
in
{
  den.batteries.user-attributes = battery { } // {
    __functor = _: args: battery args;
  };

  den.schema.user.includes = [ exposeAccepted ];
}
