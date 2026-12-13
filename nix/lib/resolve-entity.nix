{
  lib,
  den,
  ...
}:
let
  inherit (den.lib.aspects.fx.handlers) constantHandler;

  # Entity kinds that carry .aspect on their schema entry.
  # These get a parametric self-provide wrapper so the root aspect
  # is resolved once the entity's scope handlers are established.
  inherit (den.lib.schemaUtil) schemaEntityKinds;
  # Filter "default" — handled specially at line 23.
  aspectKinds = builtins.filter (k: k != "default") schemaEntityKinds;
  aspectKindSet = lib.genAttrs aspectKinds (_: true);

  # An entity's `aspect` option takes its value as is, so a function nested
  # under another aspect's key arrives still inside its definition wrapper.
  # Convert it as an include would be, so the function is called; a static
  # root, nested or not, passes through unchanged.
  inherit (import ./aspects/fx/aspect/normalize.nix { inherit lib den; }) wrapChild;
  rootAspect =
    a:
    if
      builtins.isAttrs a
      && a ? __contentValues
      && !(a ? name)
      && builtins.any den.lib.aspects.isParametricContent a.__contentValues
    then
      wrapChild a
    else
      a;

  resolveEntity =
    name: ctx:
    let
      schemaEntry = (den.schema or { }).${name} or { };
      schemaIncludes = schemaEntry.includes or [ ];
      schemaExcludes = schemaEntry.excludes or [ ];
      # Capture schema-level collisionPolicy eagerly — avoids circular eval
      # when read during post-pipeline wrapping (wrapClassModule).
      collisionPolicy = schemaEntry.collisionPolicy or null;
      # For entity kinds that carry related entity bindings on their schema
      # entry (e.g. home.host, home.user), include those bindings in the
      # context.  This mirrors config.resolved in options.nix which reads
      # _module.args for entity-kind keys.
      entity = ctx.${name} or null;
      # The instance's own collections (`den.hosts.<sys>.<n>.includes`, and the
      # same key on any other entity kind). Read here rather than per entity
      # kind so every kind declaring `isEntity` honours the key at once, and
      # read at all because the instance type is built with `strict = false`:
      # its freeform type absorbed the key instead of raising "option does not
      # exist", so it was accepted and dropped in silence (#663). `includes` is
      # the activation key at the aspect, schema and default tiers, which is
      # what makes the instance spelling the natural guess.
      #
      # Last in the include order, after the schema tier: an instance is the
      # most specific site an entity's content can be written at, so its
      # definitions merge over what its kind's schema supplies.
      instanceCollection =
        key: if entity == null || !builtins.isAttrs entity then [ ] else entity.${key} or [ ];
      entityDerivedBindings =
        if entity == null || !builtins.isAttrs entity then
          { }
        else
          lib.filterAttrs (
            k: v:
            k != name && builtins.elem k schemaEntityKinds && v != null && builtins.isAttrs v && !(ctx ? ${k})
          ) (lib.intersectAttrs (lib.genAttrs schemaEntityKinds (_: null)) entity);
      augmentedCtx =
        ctx
        // entityDerivedBindings
        // lib.optionalAttrs (collisionPolicy != null) {
          __collisionPolicies = (ctx.__collisionPolicies or { }) // {
            ${name} = collisionPolicy;
          };
        };
      scopeHandlers = constantHandler augmentedCtx;
      # #694's transition defaults reach host, user and home through
      # den.default; any other kind whose entity carries a class (a guest that
      # is its own host) gets them here, so nothing changes for it either
      # until den.lib.migrations.removalDate.
      transitionDefaults =
        lib.optionals
          (
            den.lib.migrations.transitionActive
            && !(builtins.elem name [
              "host"
              "user"
              "home"
            ])
            && builtins.isAttrs entity
            && entity ? class
          )
          (
            map (b: b.__transitionDefaultPolicy) [
              den.batteries.user-aspects
              den.batteries.mutual-provider
            ]
          );
      # A parametric definition of the host's aspect is walked as its own
      # body, one level down (types.nix ownBody); it is still the host's own.
      markOwnBodies =
        a:
        if builtins.isAttrs a && a ? includes && builtins.isList a.includes then
          a
          // {
            includes = map (
              i: if builtins.isAttrs i && i.__ownBody or false then i // { __excludesAtEntity = true; } else i
            ) a.includes;
          }
        else
          a;
      selfProvide =
        if name == "default" && den ? default then
          [ den.default ]
        else if aspectKindSet ? ${name} then
          [
            {
              __fn = c: (if name == "host" then markOwnBodies else lib.id) (rootAspect (c.${name}.aspect or { }));
              __args = {
                ${name} = false;
              };
              name = "<self:${name}>";
              # The host's own aspect is the host: its excludes reach as far as
              # the host's own (children.nix ownerChainOverride).
              __excludesAtEntity = name == "host";
              meta = { };
              includes = [ ];
            }
          ]
        else
          [ ];
    in
    {
      inherit name;
      meta = {
        handleWith = null;
        aspect-chain = [ ];
      };
      excludes = schemaExcludes ++ instanceCollection "excludes";
      includes = selfProvide ++ schemaIncludes ++ transitionDefaults ++ instanceCollection "includes";
      __entityKind = name;
      __scopeHandlers = scopeHandlers;
    };
in
resolveEntity
