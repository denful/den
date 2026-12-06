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
            # Options a config declares under `den.users`, read from the option tree; never part of the user inventory.
            # The submodule type serves its own `_module` and `_freeformOptions` there too; neither is a declaration.
            declared = builtins.attrNames (
              removeAttrs (options.users.type.getSubOptions [ ]) [
                "_module"
                "_freeformOptions"
              ]
            );
            flatDefs = lib.concatMap (
              d:
              map (a: {
                inherit (d) file;
                value = removeAttrs a declared;
              }) (pushDown d.value)
            ) options.users.definitionsWithLocations;
            flat = map (d: d.value) flatDefs;
            defs = lib.genAttrs (lib.unique (lib.concatMap builtins.attrNames flat)) (
              n: lib.concatMap (a: lib.optional (a ? ${n}) a.${n}) flat
            );
          in
          {
            inherit defs declared;
            present = n: builtins.any active (defs.${n} or [ ]);
            # The users merged as entries on their own, so a read keeps the registry's native definition order.
            users = entriesType.merge options.users.loc flatDefs;
            # The declared options with den main's definition order. Each module evaluation reverses the order of
            # same-priority definitions, and the `den.users` submodule is one layer more than main had, so its own
            # value lists them backwards (`a`, `b` reads `b`, `a`). Merging the definitions reversed cancels that
            # layer; priorities, `mkIf` and `mkBefore`/`mkAfter` are still the merge's own, as is type checking.
            declaredConfig =
              (lib.modules.mergeDefinitions options.users.loc options.users.type (
                lib.reverseList options.users.definitionsWithLocations
              )).mergedValue;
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

  # Lazy, so naming a user forces no other user's definitions.
  entriesType = lib.types.lazyAttrsOf (
    lib.types.submodule { freeformType = lib.types.lazyAttrsOf registryField; }
  );

  collision =
    n:
    throw "den.users.${n} is a declared option, not a user, but a host lists a user named `${n}`; rename the user or the option.";

  usersOption = lib.mkOption {
    description = "den user registry: one entry per user, delivered to every host that lists the user.";
    default = { };
    defaultText = lib.literalExpression "{ }";
    # A submodule, so a config can still declare options under `den.users`; users are its lazy freeform part.
    type = lib.types.submodule { freeformType = entriesType; };
    # Declarations only: an entry whose definitions are all inactive is absent, and a user only a host lists
    # is the host's, not a key here. No host is read, so a host's user names may be computed from `den.users`.
    # Declared options keep their own values beside the users; both are rebuilt from the definitions.
    apply =
      _:
      let
        inherit (den.__userRegistry) present declared users;
      in
      lib.filterAttrs (n: _: present n) users // lib.getAttrs declared den.__userRegistry.declaredConfig;
  };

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
      # A listed name that is a declared `den.users` option is refused, keyed by the declarations (right of `//`).
      config.users =
        builtins.mapAttrs (n: defs: lib.mkIf (builtins.elem n listed) (lib.mkMerge defs)) regDefs
        // lib.genAttrs den.__userRegistry.declared (n: lib.mkIf (builtins.elem n listed) (collision n));
    };
in
{
  inherit usersOption registryModule hostModule;
}
