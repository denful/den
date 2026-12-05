# The user registry, delivered as ordinary definitions into each listing host's `users.<n>`; no placement promise.
{
  lib,
  den,
  ...
}:
let
  # A definition's attrset pieces under its active conditions, wrappers dropped: for names only.
  pieces =
    v:
    let
      t = v._type or null;
    in
    if t == "merge" then
      lib.concatMap pieces v.contents
    else if t == "if" then
      lib.optionals v.condition (pieces v.content)
    else if t == "override" || t == "order" then
      pieces v.content
    else
      lib.optional (builtins.isAttrs v) v;

  # A definition as per-key attrsets with its wrappers pushed onto each key, so priorities survive.
  pushDown =
    v:
    let
      t = v._type or null;
    in
    if t == "merge" then
      lib.concatMap pushDown v.contents
    else if t == "if" then
      map (builtins.mapAttrs (_: lib.mkIf v.condition)) (pushDown v.content)
    else if t == "override" then
      map (builtins.mapAttrs (_: lib.mkOverride v.priority)) (pushDown v.content)
    else if t == "order" then
      map (builtins.mapAttrs (_: lib.mkOrder v.priority)) (pushDown v.content)
    else
      [ v ];

  # Whether one raw entry definition is active, reading only its conditions.
  active =
    v:
    let
      t = v._type or null;
    in
    if t == "merge" then
      builtins.any active v.contents
    else if t == "if" then
      v.condition && active v.content
    else if t == "override" || t == "order" then
      active v.content
    else
      true;

  # The keys a definition lists, a key under a false `mkIf` excluded.
  namesIn =
    v:
    lib.unique (
      lib.concatMap (p: builtins.filter (k: active p.${k}) (builtins.attrNames p)) (pieces v)
    );

  # Read from inside `den`: `den.users`' definitions as the option keeps them, each user's own wrappers intact.
  registryModule =
    { options, ... }:
    {
      options.__userRegistry = lib.mkOption {
        internal = true;
        visible = false;
        readOnly = true;
        type = lib.types.raw;
        default =
          let
            flat = lib.concatMap (d: pushDown d.value) options.users.definitionsWithLocations;
            defs = lib.genAttrs (lib.unique (lib.concatMap builtins.attrNames flat)) (
              n: lib.concatMap (a: lib.optional (a ? ${n}) a.${n}) flat
            );
            # One user's data from the registry's own data definitions, once per user, without
            # `den.users`' apply, which reads every host. Fields merge as in `den.users.<n>`, but
            # whole-entry priorities aren't filtered: a whole-entry `mkDefault` still contributes here.
            resolved = builtins.mapAttrs (
              n: ds:
              readView.merge [ "den" "users" n ] (
                map (value: {
                  file = "<den.users>";
                  inherit value;
                }) (map dataOnly ds)
              )
            ) defs;
            # The users that carry `hosts`, found once for every host; an entry that can't be
            # evaluated is a config error named after its user.
            assigned = lib.genAttrs (builtins.filter (
              n:
              builtins.addErrorContext "while finding user assignments: den.users.${n} could not be evaluated" (
                builtins.any (v: mayHost v && builtins.any (p: p ? hosts && active p.hosts) (pieces v)) (
                  map dataOnly defs.${n}
                )
              )
            ) (builtins.attrNames defs)) (n: resolved.${n});
          in
          {
            inherit defs assigned;
            present = n: builtins.any active (defs.${n} or [ ]);
          };
      };
    };

  # A registry field resolved among the registry's own definitions:
  # conditions and priorities discharged at every depth, attrsets per key, lists joined, else must agree.
  registryField = lib.mkOptionType {
    name = "registryField";
    description = "den user registry field";
    check = _: true;
    merge =
      loc: defs:
      let
        vs = map (d: d.value) defs;
      in
      if builtins.all (v: builtins.isAttrs v && !lib.isStringLike v) vs then
        (lib.types.lazyAttrsOf registryField).merge loc defs
      else if builtins.all builtins.isList vs then
        builtins.concatLists vs
      else
        lib.mergeEqualOption loc defs;
  };

  readView = lib.types.submodule { freeformType = lib.types.lazyAttrsOf registryField; };

  usersOption = lib.mkOption {
    description = "den user registry: one entry per user, delivered to every host that lists the user.";
    default = { };
    defaultText = lib.literalExpression "{ }";
    # Lazy, so naming a user forces no other user's definitions.
    type = lib.types.lazyAttrsOf readView;
    # Every host-listed user is registered; an entry whose definitions are all inactive is absent.
    apply =
      v:
      let
        listed = lib.concatMap (s: lib.concatMap (h: h.__listedUsers) (builtins.attrValues s)) (
          builtins.attrValues den.hosts
        );
      in
      lib.genAttrs listed (_: { }) // lib.filterAttrs (n: _: den.__userRegistry.present n) v;
  };

  # Whether a definition can carry `hosts` at all, read from its shape alone: no `mkIf` condition
  # is evaluated, so an entry whose condition reads a host's users doesn't recurse through assignment.
  mayHost =
    v:
    let
      t = v._type or null;
    in
    if t == "merge" then
      builtins.any mayHost v.contents
    else if t == "if" || t == "override" || t == "order" then
      mayHost v.content
    else
      builtins.isAttrs v && t == null && v ? hosts;

  # A registry entry without its function-form definitions, at any depth: a function can need
  # `host`, which a user-side read doesn't have.
  dataOnly =
    v:
    let
      t = v._type or null;
    in
    if builtins.isFunction v then
      emptied
    else if t == "merge" then
      v // { contents = map dataOnly v.contents; }
    else if t == "if" || t == "override" || t == "order" then
      v // { content = dataOnly v.content; }
    else
      v;

  # `hosts` is the registry's assignment metadata, not a field of the host's user. A function
  # definition is delivered as written: wrapping it would make the host read it as config.
  # A definition left empty loses its wrappers too: an emptied `mkForce` would still outrank the
  # user's other definitions.
  emptied = lib.mkMerge [ ];
  isEmptied = v: (v._type or null) == "merge" && v.contents == [ ];
  stripHosts =
    v:
    let
      t = v._type or null;
    in
    if t == "merge" then
      let
        cs = map stripHosts v.contents;
      in
      if builtins.all isEmptied cs then emptied else v // { contents = cs; }
    else if t == "if" || t == "override" || t == "order" then
      let
        c = stripHosts v.content;
      in
      if isEmptied c then emptied else v // { content = c; }
    else if builtins.isAttrs v && t == null then
      if v ? hosts && builtins.attrNames v == [ "hosts" ] then
        emptied
      else
        builtins.removeAttrs v [ "hosts" ]
    else
      v;

  # Only a module forging this exact file name can collide with it; den writes it nowhere else.
  registryFile = "<den.users registry delivery>";

  # Inside the host's evaluation, so function-valued and wrapped host entries are read as the host reads them.
  hostModule =
    { options, ... }:
    let
      listed = lib.unique (
        lib.concatMap (
          d: lib.optionals (d.file != registryFile) (namesIn d.value)
        ) options.users.definitionsWithLocations
      );
      regDefs = den.__userRegistry.defs;
    in
    {
      _file = registryFile;
      options.__listedUsers = lib.mkOption {
        internal = true;
        visible = false;
        readOnly = true;
        type = lib.types.raw;
        default = listed;
      };
      # Keyed by the registry, not by `listed`: the definition's names can't depend on the definitions.
      config.users = builtins.mapAttrs (
        n: defs: lib.mkIf (builtins.elem n listed) (lib.mkMerge (map stripHosts defs))
      ) regDefs;
    };

  assignFile = "<den.users hosts assignment>";

  # Declared host names by system, read without evaluating any host.
  systemsOf =
    name: builtins.filter (s: (den.hosts.${s} or { }) ? ${name}) (builtins.attrNames den.hosts);

  # One warning per user that writes a function entry, however many hosts read it.
  lambdaWarned = builtins.mapAttrs (
    n: _:
    lib.warn ''
      den: den.users.${n}.hosts has an inline function. Use a condition (`den.lib.cond.eq [ "host" "<field>" ] <value>`) or a named predicate (`den.lib.cond.predicate "<name>"` with `den.predicates.<name>`) instead; set `den.migrations.anonymous-predicates.suppressWarnings = true` to silence this.
    '' true
  ) den.__userRegistry.defs;

  checkPaths =
    n: ctx: t:
    map (
      p:
      if builtins.length p < 2 || !(ctx ? ${builtins.head p}) then
        throw "den: den.users.${n}.hosts reads `${lib.concatStringsSep "." p}`; a condition reads `host.<field>` or `user.<field>`."
      else if !(ctx.${builtins.head p} ? ${builtins.elemAt p 1}) then
        throw "den: den.users.${n}.hosts reads `${lib.concatStringsSep "." p}`, but ${builtins.head p} has no `${builtins.elemAt p 1}`: neither a declared option nor a defined field."
      else
        true
    ) (den.lib.cond.paths t);

  # Whether entry `e` of user `n`'s `hosts` assigns `n` to `host`; every entry is checked, so a bad
  # entry fails even beside one that matches.
  entryMatches =
    n: host: user: e:
    let
      inherit (den.lib) cond;
    in
    if builtins.isString e then
      let
        systems = systemsOf e;
      in
      if systems == [ ] then
        throw "den: den.users.${n}.hosts names host '${e}', but no host by that name is declared."
      else if builtins.length systems > 1 then
        throw "den: den.users.${n}.hosts names host '${e}', which is declared on ${
          lib.concatMapStringsSep ", " (s: "${s}.${e}") systems
        }; use a condition on `host.name` and `host.system` to pick one."
      else
        e == host.name && builtins.head systems == host.system
    else if cond.isPredicate e then
      let
        name = e.__denPredicate;
        p =
          den.predicates.${name}
            or (throw "den: den.users.${n}.hosts uses predicate '${name}', but den.predicates has no such predicate.");
        r = p { inherit host user; };
      in
      if builtins.isBool r then
        r
      else
        throw "den: den.predicates.${name} returned a ${builtins.typeOf r} for user '${n}', not a bool."
    else if cond.isRefusal e then
      throw "den: an entry of den.users.${n}.hosts is a condition den can't decide (${e.left.code}): ${
        builtins.toJSON (e.left.witness or { })
      }"
    else if cond.isCondition e then
      let
        ctx = { inherit host user; };
      in
      builtins.deepSeq (checkPaths n ctx e) (cond.decide "an entry of den.users.${n}.hosts" ctx e)
    else if builtins.isFunction e then
      let
        r = e { inherit host user; };
      in
      if !(builtins.isBool r) then
        throw "den: a function in den.users.${n}.hosts returned a ${builtins.typeOf r}, not a bool."
      else if den.migrations.anonymous-predicates.suppressWarnings then
        r
      else
        builtins.seq lambdaWarned.${n} r
    else
      throw "den: den.users.${n}.hosts has a ${builtins.typeOf e}; an entry is a host name, a `den.lib.cond` condition, `den.lib.cond.predicate \"<name>\"` or a function.";

  # User-side assignment: each registry user whose `hosts` matches this host is listed here, at the
  # lowest priority, so it's membership only. Read from the registry's own definitions, never
  # `den.users`, whose apply reads every host. Keyed by the registry, not by `config`.
  assignModule =
    { config, ... }:
    {
      _file = assignFile;
      config.users = builtins.mapAttrs (
        n: data:
        let
          user = data // {
            name = n;
            userName = n;
          };
          entries = user.hosts;
          # Reading these decides the host's users, so an entry that did would wait on itself.
          refused =
            f:
            throw "den: den.users.${n}.hosts reads `host.${f}`, which depends on the host's users and so on this assignment; read the host's own declared fields instead.";
          host =
            config
            // lib.genAttrs [
              "users"
              "aspect"
              "mainModule"
            ] refused;
          results =
            if builtins.isList entries then
              map (entryMatches n host user) entries
            else
              throw "den: den.users.${n}.hosts must be a list of host names, conditions or predicates; got a ${builtins.typeOf entries}.";
        in
        lib.mkIf (builtins.deepSeq results (builtins.elem true results)) (lib.mkOptionDefault { })
      ) den.__userRegistry.assigned;
    };
in
{
  inherit
    usersOption
    registryModule
    hostModule
    assignModule
    stripHosts
    registryFile
    ;
}
