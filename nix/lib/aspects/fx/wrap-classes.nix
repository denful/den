{
  lib,
  den,
}:
let
  # A class module's entity bindings answer `hasAspect` from the fleet landing
  # index (what lands in each entity's own evaluation), as den.lib.__hasLandedAspect
  # does. Class module bodies run after the walk; the walk's own scope contexts
  # (policies, parametric includes, guards) keep their current answer, since
  # only this wrap sees the late view. An entity the fleet doesn't instantiate,
  # or reach below one it does, keeps its current answer too.
  schemaKindSet = lib.genAttrs (den.schema._kindNames or [ ]) (_: true);
  lateCtx =
    sctx:
    let
      kinds = builtins.filter (k: schemaKindSet ? ${k}) (builtins.attrNames sctx);
      lateFor =
        k: v:
        v
        // {
          # Looked up only when read, so binding an entity forces nothing.
          hasAspect =
            let
              landing = den.lib.__landingOf sctx v;
            in
            if landing == null then
              v.hasAspect
            else
              den.lib.aspects.__mkLateHasAspect {
                inherit landing;
                inherit (den.__fleet.fleet) chains;
                classes = v.classes or (lib.optional (v ? class) v.class);
              };
        };
    in
    sctx
    // lib.genAttrs kinds (
      k:
      let
        v = sctx.${k};
      in
      if builtins.isAttrs v && v ? hasAspect && v ? id_hash then lateFor k v else v
    );

  # Merge enrichment-only keys into the entry's emit-time ctx.
  # Only keys NOT already in entry.ctx are added — this avoids
  # overwriting entity bindings (host, user) from a different
  # scope while providing enrichment args (isNixos, isDarwin).
  mergeEnrichment =
    enrichedCtx: entryCtx:
    let
      enrichmentKeys = lib.filterAttrs (k: _: !(entryCtx ? ${k})) enrichedCtx;
    in
    {
      inherit enrichmentKeys;
      ctx = lateCtx (entryCtx // enrichmentKeys);
    };

  # Strip enrichment-only args from the module's advertised functionArgs.
  # Without this, NixOS probes _module.args.${name} for every advertised
  # arg and crashes when the key doesn't exist.
  # Wrapped modules: strip enrichment-only keys (injected by den).
  # Unwrapped modules: strip args with defaults not in ctx.
  stripEnrichmentArgs =
    {
      module,
      wrapped,
      enrichmentOnlyKeys,
      ctx,
    }:
    let
      isWrappedAttrset = builtins.isAttrs module && module ? __functionArgs;
      rawFuncArgs =
        if isWrappedAttrset then
          module.__functionArgs
        else if builtins.isFunction module then
          builtins.functionArgs module
        else
          { };
      argsToStrip =
        if wrapped then
          enrichmentOnlyKeys
        else
          # For unwrapped modules, strip args with defaults that aren't
          # in ctx (they're unknown to both den and NixOS).
          builtins.filter (k: rawFuncArgs.${k} or false && !(ctx ? ${k})) (builtins.attrNames rawFuncArgs);
      isFunction = builtins.isFunction module;
    in
    if argsToStrip == [ ] || (!isWrappedAttrset && !isFunction) then
      module
    else if isWrappedAttrset then
      module // { __functionArgs = removeAttrs rawFuncArgs argsToStrip; }
    else
      lib.setFunctionArgs module (removeAttrs rawFuncArgs argsToStrip);

  # Determine identity string and whether the node is anonymous.
  computeModuleIdentity =
    {
      entry,
      isContextDependent,
      owners,
      pipeTargeted,
    }:
    let
      nodeIdentity = entry.identity or "<anon>";
      isAnon = den.lib.aspects.fx.identity.isAnonIdentity nodeIdentity;
      final = id: if isContextDependent then id else den.lib.aspects.fx.identity.stripCtxSuffix id;
      finalIdentity = final nodeIdentity;
      # A carried copy evaluated with bindings of its own position (pipe
      # values targeted at its node, its node's collision policy) is not its
      # original's evaluation, nor another position's: it is keyed by its
      # position too. Only which nodes are targeted is read, never a value.
      bound =
        pipeTargeted ? ${baseIdentityFromEntry nodeIdentity} || (entry.aspectPolicy or null) != null;
      boundTag = lib.optionalString bound "<@${positionKey entry.nodePath}>";
    in
    {
      inherit nodeIdentity isAnon finalIdentity;
      # The identity the position a definition was first merged at keys it by (#814).
      contentIdentity =
        if entry ? contentNode then
          final (contentNodeKey owners pipeTargeted bound entry.contentNode + boundTag + entry.contentTail)
        else if entry ? contentIdentity then
          final (entry.contentBase + boundTag + entry.contentTail)
        else
          finalIdentity;
    };

  # Which keys the nodes this walk emitted from take, by node position and by
  # key. Read lazily: only carried content asks, and only nodes the walk
  # reached are in it, so no other node is evaluated to answer.
  inherit (den.lib.aspects.fx.identity) positionKey;
  ownersOf =
    scopedClassImportsRaw:
    let
      emittedIn =
        scopeClasses:
        builtins.filter (e: e.__rawEntry or false && (e.nodePath or null) != null) (
          lib.concatMap lib.id (builtins.attrValues scopeClasses)
        );
      emitted = lib.concatMap emittedIn (builtins.attrValues scopedClassImportsRaw);
      groupOver =
        es: keyOf: valOf:
        builtins.mapAttrs (_: g: lib.unique (map valOf g)) (builtins.groupBy keyOf es);
      group = groupOver emitted;
    in
    {
      # Bindings such as pipe targeting are scope-local, so a carried copy
      # meets only an original emitted in its own scope (`scope`, set by the
      # caller); across scopes it keeps a key of its own, as main does.
      keysByPathByScope = builtins.mapAttrs (
        _: scopeClasses: groupOver (emittedIn scopeClasses) (e: positionKey e.nodePath) (e: e.nodeKey)
      ) scopedClassImportsRaw;
      # Nodes that carried content and emit one module per definition: their
      # own modules sit in the slots they have among all their definitions,
      # which a carried copy of them cannot know.
      slotted = builtins.listToAttrs (
        map (e: {
          name = positionKey e.nodePath;
          value = true;
        }) (builtins.filter (e: e.slotted or false) emitted)
      );
      pathsByKey = group (e: e.nodeKey) (e: positionKey e.nodePath);
      policiesByPath = group (e: positionKey e.nodePath) (e: e.aspectPolicy or null);
    };

  # Carried content meets its original under the key the original node was
  # emitted under, an authored `name` included, when the walk reached it
  # and no other node it reached emits under that key. Otherwise it takes a
  # key of its own, shared by every copy carried from that node, and applies
  # beside the original: the safe side.
  contentNodeKey =
    owners: pipeTargeted: bound: node:
    let
      at = positionKey node;
      keys =
        if owners == null then [ ] else (owners.keysByPathByScope.${owners.scope} or { }).${at} or [ ];
      key = builtins.head keys;
    in
    if
      !bound
      && builtins.length keys == 1
      && owners.pathsByKey.${key} == [ at ]
      && !(owners.slotted ? ${at})
      # The original evaluates with its own bindings when it has any.
      && !(pipeTargeted ? ${key})
      && owners.policiesByPath.${at} == [ null ]
    then
      key
    else
      "<?>/" + at;

  # Apply location and key-based dedup wrapping to a module.
  wrapModule =
    {
      class,
      finalModule,
      isAnon,
      finalIdentity,
      contentIdentity,
      contentClass,
    }:
    let
      finalLoc = "${class}@${finalIdentity}";
      contentLoc = "${contentClass}@${contentIdentity}";
    in
    if isAnon then
      lib.setDefaultModuleLocation finalLoc finalModule
    else
      {
        # Delivery reads this key as the module's location, so it stays positional.
        key = finalLoc;
        _file = finalLoc;
        # Content an alias carries from another position is keyed, one level
        # in, as that position keys it, so the module system applies it once.
        imports = [ (if contentLoc == finalLoc then finalModule else withKey contentLoc finalModule) ];
      };

  # The module itself carrying `key`, at its own depth: the module system
  # orders definitions by import depth, so a wrapper level would move them.
  withKey =
    key: m:
    if lib.isFunction m then
      lib.setFunctionArgs (args: withKey key (m args)) (lib.functionArgs m)
    else if builtins.isAttrs m && !(m ? key) && (m._type or "module") == "module" then
      m // { inherit key; }
    else
      {
        inherit key;
        imports = [ m ];
      };

  # A validator's location: its module's, with this suffix.
  validatorSuffix = "/<collision-validator>";

  # Construct the collision validator module.
  buildValidatorModule =
    {
      class,
      nodeIdentity,
      result,
    }:
    let
      validatorLoc = "${class}@${nodeIdentity}${validatorSuffix}";
      validatorModule = lib.setFunctionArgs result.validator (
        result.validatorAdvertisedArgs or result.advertisedArgs or { }
      );
    in
    lib.setDefaultModuleLocation validatorLoc validatorModule;

  # Extract the base identity key from an entry identity.
  # Strips context suffix (/{ctxId}) but preserves full provider path.
  # "postgres" → "postgres", "provider/postgres" → "provider/postgres"
  # "postgres/{host=igloo}" → "postgres"
  baseIdentityFromEntry =
    id: den.lib.aspects.fx.identity.stripDefIndex (den.lib.aspects.fx.identity.stripCtxSuffix id);

  # Apply per-aspect pipe overrides from __pipeTargeted.
  # Matches on full identity pathkey, not just leaf name.
  applyPipeTargeting =
    ctx: entry:
    let
      pipeTargeted = ctx.__pipeTargeted or { };
      entryId = entry.identity or "<anon>";
      baseId = baseIdentityFromEntry entryId;
      overrides = pipeTargeted.${baseId} or { };
    in
    if pipeTargeted == { } || overrides == { } then ctx else ctx // overrides;

  # Process a single raw class entry through the wrapping pipeline.
  processEntry =
    owners: enrichedCtx: class: entry:
    let
      enrichment = mergeEnrichment (applyPipeTargeting enrichedCtx entry) entry.ctx;
      inherit (enrichment) enrichmentKeys ctx;
      result = den.lib.aspects.fx.aspect.wrapClassModule {
        inherit ctx class;
        inherit (entry) module aspectPolicy globalPolicy;
      };
      # Don't strip den arg keys that the wrapper intentionally advertises
      # for collision detection — NixOS needs to see them to pass _module.args.
      wrapperAdvertised = result.advertisedArgs or { };
      effectiveEnrichmentKeys = builtins.filter (k: !(wrapperAdvertised ? ${k})) (
        builtins.attrNames enrichmentKeys
      );
      finalModule = stripEnrichmentArgs {
        inherit (result) module wrapped;
        enrichmentOnlyKeys = effectiveEnrichmentKeys;
        inherit ctx;
      };
      isContextDependent = result.wrapped || (entry.isContextDependent or false);
      inherit
        (computeModuleIdentity {
          inherit entry isContextDependent owners;
          pipeTargeted = enrichedCtx.__pipeTargeted or { };
        })
        nodeIdentity
        isAnon
        finalIdentity
        contentIdentity
        ;
      wrappedMod = wrapModule {
        inherit
          class
          finalModule
          isAnon
          finalIdentity
          contentIdentity
          ;
        # The class key the definition was written under, which may not be this one.
        contentClass = entry.contentClass or class;
      };
      validatorMod = buildValidatorModule { inherit class nodeIdentity result; };
    in
    if result.unsatisfied or false then
      [ ]
    else
      [ wrappedMod ] ++ lib.optional (result ? validator) validatorMod;

  # Post-pipeline wrapping pass: wrap raw class entries using wrapClassModule
  # with the full enriched context. Non-raw entries pass through unchanged.
  # `owners`: ownersOf over every scope of the walk, or null, which gives
  # carried content keys of its own.
  wrapCollectedClassesWith =
    owners: enrichedCtx: classImports:
    lib.mapAttrs (
      class: entries:
      lib.concatMap (
        entry:
        if entry.__isPipeEntry or false then
          [ entry ]
        else if !(entry.__rawEntry or false) then
          [ entry ]
        else
          processEntry owners enrichedCtx class entry
      ) entries
    ) classImports;
  wrapCollectedClasses = wrapCollectedClassesWith null;
in
{
  inherit
    wrapCollectedClasses
    wrapCollectedClassesWith
    ownersOf
    validatorSuffix
    ;
}
