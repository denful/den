# Post-pipeline phase: assemble pipe data from scopedClassImports
# and inject into scope contexts for delivery via wrapClassModule.
{
  lib,
  den,
  ...
}:
let
  pipeRegistry = den.attributes or { };
  pipeNames = builtins.attrNames pipeRegistry;

  # Extract raw quirk value from a pipe entry.
  # Pipe entries are raw emit-class params with __isPipeEntry = true.
  # The actual quirk value is in the `module` field.
  extractValue = entry: entry.module or entry;

  # Auto-flatten list-valued quirk entries.
  # If a quirk value is a list, each element becomes a separate entry.
  flattenAndExtract =
    entries:
    builtins.concatMap (
      entry:
      let
        val = extractValue entry;
      in
      if builtins.isList val then val else [ val ]
    ) entries;

  # Den context args are the entity kinds. A value naming one that its
  # emitting scope doesn't bind would otherwise reach a consumer that has no
  # such arg either, and fail there without saying where it came from.
  denArgNames = builtins.attrNames (den.schema or { });
  checkDenArgs =
    allowQuirks: pipeName: scopeId: scopeCtx: entry: val:
    let
      fa = if builtins.isFunction val then builtins.functionArgs val else { };
      missing = builtins.filter (k: !fa.${k} && builtins.elem k denArgNames && !(scopeCtx ? ${k})) (
        builtins.attrNames fa
      );
      # Checked here, where every path (local, exposed, collected, broadcast)
      # starts: a quirk value reading another quirk would get some other
      # scope's view of it.
      quirkArg =
        if allowQuirks then null else lib.findFirst (k: pipeRegistry ? ${k}) null (builtins.attrNames fa);
      loc = entry.__loc or "?";
      from = lib.last (lib.splitString "@" loc);
      # A deferred marker, not an eager throw: a host-scope value can still be
      # projected to its users (host-aspects), which bind the arg; only a
      # consumer that actually reads it here fails.
      failing = msg: {
        __configThunk = true;
        __producerClass = null;
        __producerName = null;
        __fn = _: throw msg;
      };
    in
    if quirkArg != null then
      failing "den: den.attributes.${pipeName} (emitted by ${from} at ${scopeId}) takes den.attributes.${quirkArg} as an argument. A Den attribute value can't read another Den attribute. Read both where they're consumed."
    else if missing == [ ] then
      val
    else
      failing "den: den.attributes.${pipeName} (emitted by ${from} at ${scopeId}) needs '${builtins.head missing}', which isn't bound there";

  # A quirk's declared value type, null when it has none.
  typeOf = pipeName: (pipeRegistry.${pipeName} or { }).type or null;

  # Check a concrete emitted value against its quirk's type and return it typed
  # (defaults filled). Each top-level attribute is forced once, so a missing
  # submodule option fails here, at the source, not where a reader touches it.
  # Functions and deferred (config-dependent) values are checked once resolved.
  checkValue =
    pipeName: where: v:
    let
      t = typeOf pipeName;
    in
    if
      t == null || builtins.isFunction v || (builtins.isAttrs v && (v ? __configThunk || v ? __pv))
    then
      v
    else
      builtins.addErrorContext "while checking den.attributes.${pipeName} value from ${where}" (
        let
          loc = [
            "den"
            "attributes"
            pipeName
            where
          ];
          gm = den.lib.schema.__gen.merge;
          # The source is part of the option path, so every type error, a
          # missing field's included, names where the value came from. A gen
          # type folds through gen-merge over a one-option tree; a nixpkgs type
          # keeps nixpkgs' own fold, which costs less and keeps its messages.
          isGenType = t ? __typeSelf || t ? typeMergeRel;
          merged =
            if isGenType then
              let
                cfg =
                  (gm.evalModuleTree { } [
                    (lib.setAttrByPath ([ "options" ] ++ loc) (gm.mkOption { type = t; }))
                    {
                      _file = where;
                      config = lib.setAttrByPath loc v;
                    }
                  ]).config;
              in
              # A missing result is an evaluator fault, never a valid `null`.
              if lib.hasAttrByPath loc cfg then
                lib.getAttrFromPath loc cfg
              else
                throw "den: gen-merge returned no value at ${lib.showOption loc}"
            else
              (lib.mergeDefinitions loc t [
                {
                  file = where;
                  value = v;
                }
              ]).mergedValue;
        in
        if builtins.isAttrs merged then
          lib.foldl' (acc: k: builtins.seq merged.${k} acc) merged (builtins.attrNames merged)
        else
          merged
      );

  # A value `pipe.as` delivers into a typed attribute is checked against the
  # target's type. A deferred value is checked where the reader resolves it:
  # the check rides on the group's `__post` or the thunk's `__check`.
  checkAs =
    target: where: v:
    let
      check = checkValue target where;
    in
    if typeOf target == null then
      v
    else if builtins.isAttrs v && v ? __group then
      v // { __post = vals: map check (v.__post vals); }
    else if builtins.isAttrs v && v ? __configThunk then
      v // { __check = x: check ((v.__check or (y: y)) x); }
    else
      check v;

  # Emitted values with their Den args checked against the emitting scope.
  extractChecked =
    pipeName: scopeId: scopeCtx: entries:
    builtins.concatMap (
      e: map (checkDenArgs false pipeName scopeId scopeCtx e) (flattenAndExtract [ e ])
    ) entries;

  # Emitted values resolved at their own scope and type-checked there, each
  # named by the aspect that emitted it.
  extractResolvedWith =
    allowQuirks: pipeName: scopeId: scopeCtx: entries:
    builtins.concatMap (
      e:
      map (checkValue pipeName "${lib.last (lib.splitString "@" (e.__loc or "?"))} at ${scopeId}") (
        builtins.concatMap (resolveLocalParametric scopeCtx) (
          map (checkDenArgs allowQuirks pipeName scopeId scopeCtx e) (flattenAndExtract [ e ])
        )
      )
    ) entries;
  extractResolved = extractResolvedWith false;

  # Quirks the values emitted for a pipe take as arguments, read from their
  # argument sets without calling them.
  quirkArgsOf =
    entries:
    lib.unique (
      lib.concatMap (
        v:
        lib.optionals (builtins.isFunction v) (
          builtins.filter (k: pipeRegistry ? ${k}) (builtins.attrNames (builtins.functionArgs v))
        )
      ) (flattenAndExtract entries)
    );

  # Values crossing to another scope (collect, broadcast), resolved at their
  # source and type-checked per entry, so each keeps the aspect that emitted it.
  crossResolved =
    finalSpawn: hostConfigs: producerConfigFor: scopeContexts: pipeName: sid: entries:
    builtins.concatMap (
      e:
      let
        source = "${lib.last (lib.splitString "@" (e.__loc or "?"))} at ${sid}";
        # A spawned node's own pass has no host configs, so a value that reads
        # `config` crosses unresolved and can't be checked with its producer's
        # config. For a typed quirk that's refused, lazily: only a reader that
        # demands it fails. Den's peer-config prepass doesn't set finalSpawn.
        check =
          v:
          if finalSpawn && typeOf pipeName != null && builtins.isFunction v then
            throw "den: den.attributes.${pipeName} has a type, but a value that reads `config` collected from ${source} into a spawned node can't be resolved with its producer's config, so it can't be checked."
          else
            checkValue pipeName source v;
        values = extractChecked pipeName sid (scopeContexts.${sid} or { }) [ e ];
        # From a scope that owns no config, a value that reads `config` stays
        # deferred, flagged, for its reader: the reader supplies module args as
        # usual, and only reading `config` fails, naming the source.
        configless = hostConfigs != null && !(producerConfigFor sid).owned;
        defer =
          v:
          # Only a value that takes `config` or a parent config: one taking Den
          # args alone (`{ cluster, environment, ... }`) resolves as before.
          if
            configless
            && builtins.isFunction v
            && (
              let
                fa = builtins.functionArgs v;
              in
              fa ? config || readsParentArg fa
            )
          then
            {
              __configThunk = true;
              __fn = v;
              __boundArgs = scopeArgsOf (scopeContexts.${sid} or { }) v;
              __source = "den.attributes.${pipeName} (emitted by ${source})";
              __noConfigAt = sid;
              __producerClass = null;
              __producerName = null;
            }
            // lib.optionalAttrs (typeOf pipeName != null) { __check = checkValue pipeName source; }
          else
            v;
      in
      builtins.concatMap (
        v:
        let
          d = defer v;
        in
        if builtins.isAttrs d && d ? __noConfigAt then
          [ d ]
        else
          map check (resolveThunks hostConfigs producerConfigFor scopeContexts sid [ v ])
      ) values
    ) entries;

  # The Den args a deferred value names, taken from the scope that emitted it;
  # the consumer supplies only module args (config and the like).
  scopeArgsOf =
    scopeCtx: fn:
    lib.genAttrs (builtins.filter (k: k != "lib" && scopeCtx ? ${k}) (
      builtins.attrNames (builtins.functionArgs fn)
    )) (k: scopeCtx.${k});

  # Parent-config arg names registered by nested classes (home-manager exposes
  # the owner config as `osConfig`). A thunk reading `config` or any of these
  # binds to the evalModules fixpoint.
  parentArgNames = builtins.filter (a: a != null) (
    map (c: c.parentArg or null) (builtins.attrValues (den.classes or { }))
  );
  readsParentArg = a: builtins.any (k: a ? ${k}) parentArgNames;

  # Detect config-dependent thunks: functions taking arguments not provided by the
  # current evaluation scope context (e.g., config, pkgs, inputs, system). These
  # are deferred to the NixOS/Home-Manager module system via __configThunk.
  isConfigDependent =
    scopeCtx: val:
    builtins.isFunction val
    && (
      let
        a = builtins.functionArgs val;
        allowedKeys = [ "lib" ] ++ builtins.attrNames scopeCtx;
      in
      builtins.any (k: !(builtins.elem k allowedKeys)) (builtins.attrNames a)
    );

  # Pipeline-parametric values require pipeline context args (host, user, etc.)
  # but neither config nor a parent-config arg. Resolved eagerly via scope context.
  isPipelineParametric = scopeCtx: val: builtins.isFunction val && !(isConfigDependent scopeCtx val);

  # Resolve a local pipeline-parametric value eagerly using scope context.
  # These are quirk values like `{ host, ... }: { addr = host.addr; }` that
  # require pipeline context (host, user, etc.) but not NixOS config.
  # Without this, the raw function would be passed to consumers as-is.
  # If required args (non-optional, not `lib`) are missing from scope context,
  # the value is passed through unresolved — the consumer is responsible for
  # providing the missing args (e.g., perSystem CRD build pipeline provides pkgs).
  resolveLocalParametric =
    scopeCtx: val:
    if isPipelineParametric scopeCtx val then
      let
        thunkArgs = builtins.functionArgs val;
        requiredArgs = builtins.filter (k: !(thunkArgs.${k} or false) && k != "lib") (
          builtins.attrNames thunkArgs
        );
        allSatisfied = builtins.all (k: scopeCtx ? ${k}) requiredArgs;
      in
      if !allSatisfied then
        [ val ]
      else
        let
          ctxArgs = lib.genAttrs (builtins.filter (k: scopeCtx ? ${k}) (builtins.attrNames thunkArgs)) (
            k: scopeCtx.${k}
          );
          result = val (ctxArgs // { inherit lib; });
        in
        if builtins.isList result then result else [ result ]
    else
      [ val ];

  # Mark a config-dependent value for deferred resolution inside evalModules.
  # `producer` tags the marker with the PRODUCING scope's class and name so the
  # module wrapper resolves it against the producing class + scope's config —
  # not the consuming module's. Already-marked values (re-mark on an exposed/
  # inherited path) pass through unchanged, keeping their original producer tag.
  markConfigThunks =
    pipeName: where: scopeCtx: producer: values:
    markConfigThunksAt null pipeName where scopeCtx producer values;
  markConfigThunksAt =
    noConfigAt: pipeName: where: scopeCtx: producer: values:
    builtins.map (
      v:
      if isConfigDependent scopeCtx v then
        {
          __configThunk = true;
          __fn = v;
          __boundArgs = scopeArgsOf scopeCtx v;
          __source = where;
          __producerClass = producer.class or null;
          __producerName = producer.name or null;
          __producerScope = producer.sid or null;
        }
        // lib.optionalAttrs ((producer.home or null) != null) { __producerHome = producer.home; }
        // lib.optionalAttrs (noConfigAt != null) { __noConfigAt = noConfigAt; }
        // lib.optionalAttrs (typeOf pipeName != null) {
          __check = checkValue pipeName where;
        }
      else
        v
    ) values;

  # A deferred value can be resolved where it was emitted only if every arg it
  # requires is there: its bound Den args, `config`, `lib` or a parent-config
  # arg. One that needs a module arg only a reader supplies (`inputs'`, `pkgs`)
  # stays deferred for that reader.
  resolvableAtSource =
    m:
    if m ? __group then
      builtins.all resolvableAtSource m.__group
    else if m ? __configThunk then
      let
        fa = builtins.functionArgs m.__fn;
        available = [
          "config"
          "lib"
        ]
        ++ parentArgNames
        ++ builtins.attrNames (m.__boundArgs or { });
      in
      builtins.all (k: fa.${k} || builtins.elem k available) (builtins.attrNames fa)
    else
      true;

  # Resolve a deferred value (a config-thunk marker, or a stage group over such
  # markers) with the config of the scope that emitted it: the marker's own
  # producer scope, else `sid`. A group combined at a relaying scope can hold
  # values from several producers, so each member resolves with its own.
  resolveDeferredAt =
    producerConfigFor: sid: m:
    if m ? __group then
      m.__post (builtins.concatMap (resolveDeferredAt producerConfigFor sid) m.__group)
    else if m ? __configThunk then
      let
        pc = producerConfigFor (m.__producerScope or sid);
        r = m.__fn (
          (m.__boundArgs or { })
          // {
            config = pc.config;
          }
          // lib.optionalAttrs (pc.parentArg != null) { ${pc.parentArg} = pc.owner; }
          // {
            inherit lib;
          }
        );
      in
      map (m.__check or (x: x)) (if builtins.isList r then r else [ r ])
    else
      [ m ];

  # Bind a deferred value's `config` (and a parent config) to its producer's,
  # lazily, keeping it deferred: the reader still supplies the module arguments
  # only it has (`pkgs`, `inputs'`), but `config` can't become the reader's.
  bindProducerConfig =
    producerConfigFor: sid: m:
    if m ? __group then
      m // { __group = map (bindProducerConfig producerConfigFor sid) m.__group; }
    else if m ? __configThunk then
      let
        pc = producerConfigFor (m.__producerScope or sid);
        fa = builtins.functionArgs m.__fn;
        producerArgs = {
          config = pc.config;
        }
        // lib.optionalAttrs (pc.parentArg != null) { ${pc.parentArg} = pc.owner; };
      in
      # Bound args are applied last wherever a marker is resolved, so these win
      # over the reader's own `config`.
      m // { __boundArgs = (m.__boundArgs or { }) // builtins.intersectAttrs fa producerArgs; }
    else
      m;

  # Producer tag (class + name) for a scope, read from pipeline state. The class
  # selects the producer's config-resolution route via den.classes.<class>.parentPath.
  producerOf =
    scopeEntityClass: scopeContexts: sid:
    let
      ctx = scopeContexts.${sid} or { };
    in
    {
      inherit sid;
      class = scopeEntityClass.${sid} or null;
      name = ctx.user.name or ctx.home.name or null;
      # The standalone home a value was emitted in, matched exactly by that
      # home's own modules (see class-module.nix).
      home = ctx.home.name or null;
    };

  # The PRODUCER's `config` (class config), the enclosing config-`owner` config,
  # and the class's `parentArg` name, used to resolve cross-scope config-
  # dependent emits at their SOURCE (not the consumer). A scope that owns a
  # config directly (a hostConfigs key — e.g. a host) has config == owner and a
  # null parentArg. A nested scope (e.g. a home) reads its config from the
  # owner config at its class's registered `den.classes.<class>.parentPath` —
  # the same route its content is delivered to — and reaches the owner via
  # `parentArg`. This matches the "producing class + scope" rule. Cross-host
  # can't reach a remote real fixpoint, so it leans on the precomputed hostConfigs.
  producerConfigs =
    {
      hostConfigs,
      scopeContexts,
      scopeParent ? { },
      scopeEntityClass ? { },
      # Scopes that own a config (see resolve.nix ownedScopes); null: unknown,
      # fall back to the entity configs' keys.
      ownedScopes ? null,
    }:
    scopeId:
    let
      cls = scopeEntityClass.${scopeId} or null;
      classDef = if cls != null && den.classes ? ${cls} then den.classes.${cls} else { };
      parentArg = classDef.parentArg or null;
    in
    if hostConfigs == null then
      {
        config = { };
        owner = { };
        owned = true;
        inherit parentArg;
      }
    else if hostConfigs ? ${scopeId} then
      {
        config = hostConfigs.${scopeId};
        owner = hostConfigs.${scopeId};
        owned = true;
        inherit parentArg;
      }
    else
      let
        # Nearest enclosing scope that owns a config.
        findOwner =
          sid:
          if sid == null then
            null
          else if hostConfigs ? ${sid} then
            sid
          else
            findOwner (scopeParent.${sid} or null);
        ownerScope = findOwner (scopeParent.${scopeId} or null);
        ownerCfg = if ownerScope == null then { } else hostConfigs.${ownerScope};
        # The producer's class parentPath locates its config within the owner
        # config — the same route its content is delivered to. No path → it owns
        # its config (but isn't a hostConfigs key here, so resolves to empty).
        pathFn = classDef.parentPath or null;
        ctx = scopeContexts.${scopeId} or { };
        name = ctx.user.name or ctx.home.name or null;
        # Owned: under an entity config, or (when known) under any scope
        # instantiated with an output, a policy-instantiated kind included.
        ownsUp = sid: sid != null && (builtins.elem sid ownedScopes || ownsUp (scopeParent.${sid} or null));
        owned = if ownedScopes == null then ownerScope != null else ownsUp scopeId;
        kind = builtins.head (lib.splitString "=" (lib.last (lib.splitString "," scopeId)));
        noConfig = throw "den: a Den attribute value emitted at ${scopeId} reads `config`, but a ${kind} scope has no config of its own and sits under none; only instantiated entities, such as hosts and homes, have one.";
      in
      {
        config =
          if !owned then
            noConfig
          else if pathFn != null && name != null then
            lib.attrByPath (pathFn name) { } ownerCfg
          else
            { };
        owner = if owned then ownerCfg else noConfig;
        inherit owned parentArg;
      };

  # Resolve a config-dependent thunk against the producer's class config.
  # Used for COLLECTED / BROADCAST entries (cross-scope) where the SOURCE
  # scope's config is needed. Provides scope context args (host, user, etc.)
  # alongside `config` (producer class) and, for a nested producer, the owner
  # config under the class's parentArg. Returns a list (auto-flattens lists).
  resolveEntry =
    hostConfigs: producerConfigFor: scopeContexts: sourceScopeId: entry:
    let
      scopeCtx = scopeContexts.${sourceScopeId} or { };
    in
    if isConfigDependent scopeCtx entry then
      if hostConfigs == null then
        # No host configs on this crossing path: defer the config-dependent emit.
        # The local evalModules fixpoint resolves it (via __configThunk). Collected
        # config-dependent entries are never marked, so this is a clean pass-through.
        [ entry ]
      else
        let
          thunkArgs = builtins.functionArgs entry;
          scopeCtx = scopeContexts.${sourceScopeId} or { };
          ctxArgs = lib.genAttrs (builtins.filter (k: scopeCtx ? ${k}) (builtins.attrNames thunkArgs)) (
            k: scopeCtx.${k}
          );
          pc = producerConfigFor sourceScopeId;
          result = entry (
            ctxArgs
            // {
              config = pc.config;
            }
            // lib.optionalAttrs (pc.parentArg != null) { ${pc.parentArg} = pc.owner; }
            // {
              inherit lib;
            }
          );
        in
        if builtins.isList result then result else [ result ]
    else if isPipelineParametric scopeCtx entry then
      let
        thunkArgs = builtins.functionArgs entry;
        scopeCtx = scopeContexts.${sourceScopeId} or { };
        ctxArgs = lib.genAttrs (builtins.filter (k: scopeCtx ? ${k}) (builtins.attrNames thunkArgs)) (
          k: scopeCtx.${k}
        );
        result = entry (ctxArgs // { inherit lib; });
      in
      if builtins.isList result then result else [ result ]
    else
      [ entry ];

  # Resolve pipeline-parametric emits eagerly on every crossing path so the
  # value crosses as data, not a function. Config-dependent emits stay deferred
  # (resolved in the evalModules fixpoint via __configThunk) when no hostConfigs.
  resolveThunks =
    hostConfigs: producerConfigFor: scopeContexts: scopeId: values:
    builtins.concatMap (resolveEntry hostConfigs producerConfigFor scopeContexts scopeId) values;

  # Value functor: lets ONE stage interpreter run over either bare values (the
  # plain path) or provenance-tagged values ({ __pv = value; __ps = scopeId; }).
  # Each functor supplies:
  #   unwrap     wrapped -> raw           (read the underlying value)
  #   rewrap     wrapped -> raw -> wrapped (replace value, keep tag — transform)
  #   seed       scopeId -> raw -> wrapped (tag a fresh value at a given scope —
  #                                         fold/append/for re-tag, collect tags
  #                                         each value with its SOURCE scope)
  # A value exposed up from a child carries the scope that exposed it, so a
  # receiver with withProvenance reports that scope; any other reader gets the
  # bare value. Internal, so user data shaped { value; source; } is never taken
  # for one.
  isExposed = v: builtins.isAttrs v && v ? __exposedFrom;
  unwrapExposed = v: if isExposed v then v.__exposedValue else v;
  # An exposed value no stage changed is delivered once per origin, however
  # many exposes carry it; a transformed result has no origin and always delivers.
  dedupByOrigin =
    values:
    (builtins.foldl'
      (
        acc: v:
        let
          o =
            if builtins.isAttrs v && !(isDeferred (unwrapExposed v)) then v.__exposedOrigin or null else null;
        in
        if o != null && acc.seen ? ${o} then
          acc
        else
          {
            seen = if o == null then acc.seen else acc.seen // { ${o} = true; };
            out = acc.out ++ [ v ];
          }
      )
      {
        seen = { };
        out = [ ];
      }
      values
    ).out;
  idFunctor = {
    unwrap = v: v;
    rewrap = _old: raw: raw;
    seed = _scope: unwrapExposed;
  };
  pvFunctor = {
    unwrap = v: v.__pv;
    rewrap = old: raw: old // { __pv = raw; };
    seed =
      scope: raw:
      if isExposed raw then
        {
          __pv = raw.__exposedValue;
          __ps = raw.__exposedFrom;
        }
      else
        {
          __pv = raw;
          __ps = scope;
        };
  };

  # A config thunk marker (bare or provenance-tagged) is a value that does not
  # exist until evalModules resolves it, so no stage can read it here.
  isDeferred = v: v ? __configThunk || (v ? __pv && v.__pv ? __configThunk);

  # Run a list stage now, or — when any value is still deferred — defer the
  # whole stage: the values travel as one group marker whose `__post` is the
  # stage, applied by the class-module wrapper to the resolved list. Every
  # value stage goes through here, so a deferred value sees exactly the stages
  # a plain one does, in order (filter, transform, fold, append, for,
  # withProvenance).
  deferredStage =
    f: values:
    if builtins.any isDeferred values then
      [
        {
          __configThunk = true;
          __group = values;
          __post = f;
        }
      ]
    else
      f values;

  # Apply a single filter/transform/fold/append/for stage to a value list,
  # interpreted through `functor`. `currentScopeId` is the scope new values
  # (fold/append/for results) are re-tagged to.
  applyStageWith =
    functor: currentScopeId: values: stage:
    let
      t = stage.__pipeStage or "";
      inherit (functor) unwrap rewrap;
      seed = functor.seed currentScopeId;
    in
    deferredStage (
      values:
      if t == "filter" then
        builtins.filter (v: stage.fn (unwrap v)) values
      else if t == "transform" then
        map (v: rewrap v (stage.fn (unwrap v))) values
      else if t == "fold" then
        [ (seed (builtins.foldl' (acc: v: stage.fn acc (unwrap v)) stage.init values)) ]
      else if t == "append" then
        values ++ [ (seed stage.value) ]
      else if t == "for" then
        map seed (stage.fn (map unwrap values))
      else
        values
    ) values;

  # Plain-path single-stage application (identity functor, no provenance tag).
  applyStage = applyStageWith idFunctor null;

  # Apply all transform stages from a pipe effect.
  transformStageNames = [
    "filter"
    "transform"
    "fold"
    "append"
    "for"
  ];
  applyTransformStages =
    values: stages:
    let
      transformStages = builtins.filter (
        s: builtins.elem (s.__pipeStage or "") transformStageNames
      ) stages;
    in
    builtins.foldl' applyStage (map unwrapExposed values) transformStages;

  # Find sibling scopes matching a predicate.
  # Siblings = scopes sharing the same parent in scopeParent.
  # Entity kind filtering: reject scopes whose entity kinds don't match the predicate.
  findMatchingSiblings =
    {
      scopeContexts,
      scopeParent,
      scopeEntityKind ? { },
      currentScopeId,
    }:
    predicate:
    let
      entityKinds = den.lib.schemaUtil.schemaEntityKinds;
      parent = scopeParent.${currentScopeId} or null;
      allScopeIds = builtins.attrNames scopeContexts;
      siblings = builtins.filter (
        sid: sid != currentScopeId && (scopeParent.${sid} or null) == parent
      ) allScopeIds;
      predArgs = builtins.functionArgs predicate;
      requiredArgs = builtins.filter (k: !predArgs.${k}) (builtins.attrNames predArgs);
      predicateMatches =
        sid:
        let
          ctx = scopeContexts.${sid};
          hasRequired = builtins.all (k: ctx ? ${k}) requiredArgs;
          # Use the scope's own entity kind (what it was created for), not all
          # entity kinds inherited from parent context.  A host scope under an
          # environment has { environment, host } in context but its own entity
          # kind is just "host".  This prevents parent grouping entities from
          # causing false rejections in the depth filter.
          ownKind = scopeEntityKind.${sid} or null;
          scopeOwnEntityKinds =
            if ownKind != null then [ ownKind ] else builtins.filter (k: ctx ? ${k}) entityKinds;
          # The scope's own kind must be one the predicate requires: any kind,
          # an entity's (`host`) or not (`fleet`).
          extraEntityKinds = builtins.filter (k: !builtins.elem k requiredArgs) scopeOwnEntityKinds;
        in
        hasRequired && extraEntityKinds == [ ] && predicate ctx;
    in
    builtins.filter predicateMatches siblings;

  # Find all scopes matching a predicate, regardless of parent.
  findMatchingAll =
    {
      scopeContexts,
      scopeEntityKind ? { },
      currentScopeId,
    }:
    predicate:
    let
      entityKinds = den.lib.schemaUtil.schemaEntityKinds;
      allScopeIds = builtins.attrNames scopeContexts;
      candidates = builtins.filter (sid: sid != currentScopeId) allScopeIds;
      predArgs = builtins.functionArgs predicate;
      requiredArgs = builtins.filter (k: !predArgs.${k}) (builtins.attrNames predArgs);
      predicateMatches =
        sid:
        let
          ctx = scopeContexts.${sid};
          hasRequired = builtins.all (k: ctx ? ${k}) requiredArgs;
          ownKind = scopeEntityKind.${sid} or null;
          scopeOwnEntityKinds =
            if ownKind != null then [ ownKind ] else builtins.filter (k: ctx ? ${k}) entityKinds;
          # The scope's own kind must be one the predicate requires: any kind,
          # an entity's (`host`) or not (`fleet`).
          extraEntityKinds = builtins.filter (k: !builtins.elem k requiredArgs) scopeOwnEntityKinds;
        in
        hasRequired && extraEntityKinds == [ ] && predicate ctx;
    in
    builtins.filter predicateMatches candidates;

  # Process stages sequentially, including collect and withProvenance stages.
  # When withProvenance is present, values are internally tagged with source
  # scope IDs: { __pv = value; __ps = scopeId; }. The withProvenance stage
  # converts these to user-visible { value; source; } format.
  #
  # One interpreter, lifted over a value functor (idFunctor for the plain path,
  # pvFunctor when withProvenance is present). filter/transform/fold/append/for
  # go through applyStageWith; collect/collectAll resolve matching scopes and
  # tag each collected value with its SOURCE scope (seed sid), which is the
  # identity for the plain path and the provenance tag for the provenance path.
  processStagesWithCollect =
    {
      scopeContexts,
      scopeParent,
      scopeEntityKind ? { },
      scopedClassImports,
      allExposed ? { },
      scopeEntityClass ? { },
      currentScopeId,
      pipeName,
      hostConfigs ? null,
      finalSpawn ? false,
      ownedScopes ? null,
    }:
    initialValues: stages:
    let
      hasProvenance = builtins.any (s: (s.__pipeStage or "") == "withProvenance") stages;
      functor = if hasProvenance then pvFunctor else idFunctor;
      relevantStages = builtins.filter (
        s:
        builtins.elem (s.__pipeStage or "") [
          "filter"
          "transform"
          "fold"
          "append"
          "for"
          "collect"
          "collectAll"
          "withProvenance"
        ]
      ) stages;
      # Tag initial values at the current scope (identity for the plain path).
      taggedInitial = map (functor.seed currentScopeId) initialValues;
      producerConfigFor = producerConfigs {
        inherit
          hostConfigs
          scopeContexts
          scopeParent
          scopeEntityClass
          ownedScopes
          ;
      };
      # Resolve a list of matching scopes into collected values, each tagged with
      # its SOURCE scope id (not currentScopeId).
      collectTagged =
        matchingScopes:
        lib.concatMap (
          sid:
          let
            entries = (scopedClassImports.${sid} or { }).${pipeName} or [ ];
            resolved =
              crossResolved finalSpawn hostConfigs producerConfigFor scopeContexts pipeName sid
                entries;
            # Also collect data that sid's children exposed UP into sid (pipe.expose).
            # collectAllExposed already resolved these at the exposing node, so they
            # cross as concrete data — a peer's collect sees a host's exposed-up
            # user data, not just its raw host-scope emits.
            exposedRaw = (allExposed.${sid} or { }).${pipeName} or [ ];
            # A deferred value a child exposed crosses to another scope here, so
            # resolve it now, with the config of the scope that emitted it,
            # rather than leave it to a reader with some other config (#884).
            exposed =
              if hostConfigs == null then
                exposedRaw
              else
                lib.concatMap (
                  v:
                  if isExposed v && isDeferred v.__exposedValue && resolvableAtSource v.__exposedValue then
                    map (r: v // { __exposedValue = r; }) (
                      resolveDeferredAt producerConfigFor v.__exposedFrom v.__exposedValue
                    )
                  else
                    [ v ]
                ) exposedRaw;
          in
          map (functor.seed sid) (resolved ++ exposed)
        ) matchingScopes;
    in
    builtins.foldl' (
      values: stage:
      let
        t = stage.__pipeStage or "";
      in
      if t == "collect" then
        values
        ++ collectTagged (
          findMatchingSiblings {
            inherit
              scopeContexts
              scopeParent
              scopeEntityKind
              currentScopeId
              ;
          } stage.fn
        )
      else if t == "collectAll" then
        values
        ++ collectTagged (
          findMatchingAll {
            inherit
              scopeContexts
              scopeEntityKind
              currentScopeId
              ;
          } stage.fn
        )
      else if t == "withProvenance" then
        deferredStage (map (v: {
          value = v.__pv;
          source = scopeContexts.${v.__ps};
        })) values
      else
        applyStageWith functor currentScopeId values stage
    ) taggedInitial relevantStages;

  # Check whether a pipe effect has a pipe.to routing stage.
  hasToStage = e: builtins.any (s: (s.__pipeStage or "") == "to") (e.stages or [ ]);

  # Extract target aspect identity keys from a pipe.to stage.
  # Uses full identity pathkey (e.g., "provider/postgres") not just leaf name.
  getToTargets =
    effect:
    let
      toStage = lib.findFirst (s: (s.__pipeStage or "") == "to") null (effect.stages or [ ]);
    in
    map (a: den.lib.aspects.fx.identity.key a) toStage.aspects;

  # Check whether a pipe effect has a pipe.as renaming stage.
  hasAsStage = e: builtins.any (s: (s.__pipeStage or "") == "as") (e.stages or [ ]);

  # Extract target pipe name from a pipe.as stage.
  getAsTarget =
    e:
    let
      asStage = lib.findFirst (s: (s.__pipeStage or "") == "as") null (e.stages or [ ]);
    in
    if asStage == null then null else asStage.targetPipeName;

  # Filter out pipe.as stage from a stage list (it's a routing directive, not a transform).
  stripAsStage = stages: builtins.filter (s: (s.__pipeStage or "") != "as") stages;

  # Validate pipe.as does not target its own source pipe (would silently drop data).
  assertNoSelfAs =
    effect:
    let
      target = getAsTarget effect;
    in
    if target != null && target == effect.pipeName then
      throw "den: pipe.as targets its own pipe '${effect.pipeName}' — this is a no-op that silently drops data. Remove the pipe.as stage or target a different pipe."
    else
      true;

  # Choose the right stage processor for an effect's stages.
  # Uses processStagesWithCollect when collect or withProvenance stages are present.
  applyEffectStages =
    {
      scopeContexts,
      scopeParent,
      scopeEntityKind ? { },
      scopedClassImports,
      allExposed ? { },
      scopeEntityClass ? { },
      currentScopeId,
      pipeName,
      hostConfigs ? null,
      finalSpawn ? false,
      ownedScopes ? null,
    }:
    baseValues: stages:
    if
      builtins.any (
        s:
        builtins.elem (s.__pipeStage or "") [
          "collect"
          "collectAll"
          "withProvenance"
        ]
      ) stages
    then
      processStagesWithCollect {
        inherit
          scopeContexts
          scopeParent
          scopeEntityKind
          scopedClassImports
          allExposed
          scopeEntityClass
          currentScopeId
          pipeName
          hostConfigs
          finalSpawn
          ownedScopes
          ;
      } baseValues stages
    else
      applyTransformStages baseValues stages;

  # Apply pipe effects from policies to a pipe's base values.
  # Returns only the untargeted (scope-wide) result.
  applyPipeEffects =
    {
      scopeContexts,
      scopeParent,
      scopeEntityKind ? { },
      scopedClassImports,
      allExposed ? { },
      scopeEntityClass ? { },
      hostConfigs ? null,
      finalSpawn ? false,
      ownedScopes ? null,
    }:
    pipeName: scopeId: baseValues: effects:
    let
      # Check pipe.for singularity — at most one per pipe per scope.
      forEffects = builtins.filter (
        e: builtins.any (s: (s.__pipeStage or "") == "for") (e.stages or [ ])
      ) effects;
      forCount = builtins.length forEffects;
      _ =
        if forCount > 1 then
          throw "den: multiple pipe.for on '${pipeName}' in scope '${scopeId}' from policies: ${
            lib.concatMapStringsSep ", " (e: e.__pipePolicyName or "<anon>") forEffects
          }"
        else
          null;
      applyStages = applyEffectStages {
        inherit
          scopeContexts
          scopeParent
          scopeEntityKind
          scopedClassImports
          allExposed
          scopeEntityClass
          hostConfigs
          finalSpawn
          ownedScopes
          ;
        currentScopeId = scopeId;
        inherit pipeName;
      };
    in
    builtins.seq _ (
      if forCount == 1 then
        applyStages baseValues ((builtins.head forEffects).stages or [ ])
      else
        # Each effect runs independently on the base pool, results concatenated.
        lib.concatLists (map (e: applyStages baseValues (e.stages or [ ])) effects)
    );

  # Build per-aspect targeted pipe data from targeted effects.
  # Returns: { aspectName → transformedValues }
  buildTargetedData =
    {
      scopeContexts,
      scopeParent,
      scopeEntityKind ? { },
      scopedClassImports,
      allExposed ? { },
      scopeEntityClass ? { },
      currentScopeId,
      hostConfigs ? null,
      finalSpawn ? false,
      ownedScopes ? null,
    }:
    baseValues: effects:
    let
      # Collect (aspectName, values) pairs from all targeted effects.
      pairs = lib.concatMap (
        effect:
        let
          targets = getToTargets effect;
          transformed = applyEffectStages {
            inherit
              scopeContexts
              scopeParent
              scopedClassImports
              allExposed
              scopeEntityClass
              currentScopeId
              hostConfigs
              finalSpawn
              ownedScopes
              ;
            pipeName = effect.pipeName;
          } baseValues (effect.stages or [ ]);
        in
        map (name: {
          inherit name;
          values = transformed;
        }) targets
      ) effects;
    in
    # Group by aspect name, concatenating values for same aspect.
    builtins.foldl' (
      acc: entry:
      acc
      // {
        ${entry.name} =
          (acc.${entry.name} or [ ])
          ++ (if builtins.isList entry.values then entry.values else [ entry.values ]);
      }
    ) { } pairs;

  # Check whether a pipe effect has a pipe.expose routing stage.
  hasExposeStage = e: builtins.any (s: (s.__pipeStage or "") == "expose") (e.stages or [ ]);

  # Check whether a pipe effect has a pipe.broadcast routing stage.
  hasBroadcastStage = e: builtins.any (s: (s.__pipeStage or "") == "broadcast") (e.stages or [ ]);

  # Extract the receiver predicate from a pipe.broadcast stage.
  getBroadcastPred =
    e:
    let
      bStage = lib.findFirst (s: (s.__pipeStage or "") == "broadcast") null (e.stages or [ ]);
    in
    if bStage == null then null else bStage.fn;

  # Dedup pipe effects by the firing that emitted them and their place in its
  # output: (pipeName, policyName, scope, entity kind, index). A scope dispatches
  # once per entity kind, so a policy firing there under two kinds is two
  # firings and keeps both outputs; only the same firing registered again
  # collapses. No such replay of one firing is known in den, so this guard
  # currently removes nothing. Used by the expose (collectAllExposed) and
  # broadcast (collectAllBroadcast) passes, which both fan a scope's routing
  # effects out once.
  dedupEffectsByPolicy =
    let
      go =
        seen: effs:
        if effs == [ ] then
          [ ]
        else
          let
            e = builtins.head effs;
            rest = builtins.tail effs;
            # A tuple, so no name can spell another key.
            key = builtins.toJSON [
              e.pipeName
              (e.__pipePolicyName or null)
              (e.sourceScopeId or null)
              (e.__pipeFiring or null)
              (e.__pipeIndex or null)
            ];
          in
          if seen ? ${key} then go seen rest else [ e ] ++ go (seen // { ${key} = true; }) rest;
    in
    go { };

  # Collect exposed data bottom-up from child scopes.
  # Returns: { parentScopeId → { pipeName → [values] } }
  collectAllExposed =
    {
      scopeContexts,
      scopedClassImports,
      scopedPipeEffects,
      scopeParent,
      scopeEntityClass ? { },
    }:
    let
      allScopeIds = builtins.attrNames scopeContexts;

      # Find children of a given parent scope.
      childrenOf =
        parentId:
        builtins.filter (sid: sid != parentId && (scopeParent.${sid} or null) == parentId) allScopeIds;

      # Recursive bottom-up: process children first, accumulate exposed data.
      processTree =
        exposedPool: scopeId:
        let
          children = childrenOf scopeId;
          # Process all children first.
          afterChildren = builtins.foldl' processTree exposedPool children;
          # Now compute what this scope exposes to its parent.
          parentId = scopeParent.${scopeId} or null;
          isRoot = parentId == null || parentId == scopeId;
          scopeEffects = scopedPipeEffects.${scopeId} or [ ];
          rawExposeEffects = builtins.filter hasExposeStage scopeEffects;
          exposeEffects = dedupEffectsByPolicy rawExposeEffects;
        in
        if isRoot || exposeEffects == [ ] then
          afterChildren
        else
          let
            scopeImports = scopedClassImports.${scopeId} or { };
            # Also include data already exposed to this scope from its children.
            exposedForScope = afterChildren.${scopeId} or { };
            scopeCtx = scopeContexts.${scopeId} or { };
            newExposed = lib.foldl' (
              acc: effect:
              let
                inherit (effect) pipeName;
                rawEntries = scopeImports.${pipeName} or [ ];
                # Resolve pipeline-parametric local emits at the exposing node so the
                # value crosses the P edge upward as data; mark config-dependent emits
                # so they carry __configThunk as they cross (consumers re-mark
                # idempotently via mkCombinedBase, but marking at the source keeps
                # multi-level expose chains correct without relying on every consumer
                # to re-mark). Mirrors mkCombinedBase on the local path.
                resolvedBase =
                  markConfigThunks pipeName "den.attributes.${pipeName} (emitted at ${scopeId})" scopeCtx
                    (producerOf scopeEntityClass scopeContexts scopeId)
                    (extractResolved pipeName scopeId scopeCtx rawEntries);
                # Child-exposed data is already concrete — each child resolved its
                # own at its own node — so include it as-is for transform stages.
                exposedValues = exposedForScope.${pipeName} or [ ];
                stages = effect.stages or [ ];
                stageNames = map (s: s.__pipeStage or "") stages;
                refused = builtins.filter (t: builtins.elem t stageNames) [
                  "collect"
                  "collectAll"
                ];
                transformed =
                  if refused != [ ] then
                    throw "den: `pipe.${lib.head refused}` in a pipe that exposes (`${pipeName}`): an exposing pipe sends its own values up to its parent and pulls from no other scope. Collect in the receiving scope instead, e.g. from a host `pipe.collectAll` with a predicate naming its users."
                  # Only filters: each value keeps the identity of its origin, the
                  # emitting aspect in its full emitting context, so exposes that
                  # carry it up unchanged deliver it once (see dedupByOrigin).
                  else if
                    builtins.all (
                      t:
                      builtins.elem t [
                        "filter"
                        "expose"
                        "withProvenance"
                      ]
                    ) stageNames
                  then
                    let
                      filters = builtins.filter (st: (st.__pipeStage or "") == "filter") stages;
                      keep = v: builtins.all (f: f.fn v) filters;
                      producer = producerOf scopeEntityClass scopeContexts scopeId;
                      # An entry whose location doesn't name one emission (none, or
                      # an anonymous identity) gets no origin, so it's never merged
                      # with another; dedup only ever drops a proven repeat.
                      identifies =
                        e:
                        e ? __loc
                        && !(den.lib.aspects.fx.identity.isAnonIdentity (
                          lib.concatStringsSep "@" (lib.tail (lib.splitString "@" e.__loc))
                        ));
                      own = lib.concatMap (
                        e:
                        lib.imap0
                          (
                            i: v:
                            {
                              __exposedFrom = scopeId;
                              __exposedValue = v;
                            }
                            // lib.optionalAttrs (identifies e) {
                              __exposedOrigin = "${scopeId}|${e.__loc}|${toString i}";
                            }
                          )
                          (
                            markConfigThunks pipeName "den.attributes.${pipeName} (emitted at ${scopeId})" scopeCtx producer (
                              extractResolved pipeName scopeId scopeCtx [ e ]
                            )
                          )
                      ) rawEntries;
                      # A config-dependent value can't be filtered before `config`
                      # exists: its filter waits with it, the value keeps its tag.
                      filterTagged =
                        v:
                        let
                          inner = unwrapExposed v;
                        in
                        if filters == [ ] then
                          [ v ]
                        else if isDeferred inner then
                          [ (v // { __exposedValue = builtins.head (deferredStage (builtins.filter keep) [ inner ]); }) ]
                        else
                          lib.optional (keep inner) v;
                      # A config-dependent value is resolved where it's consumed, so its
                      # origin rides on its marker and the resolver dedupes it there,
                      # after any filter has run.
                      markOrigin =
                        v:
                        if isDeferred (unwrapExposed v) && v ? __exposedOrigin then
                          v
                          // {
                            __exposedValue = v.__exposedValue // {
                              __dedupOrigin = v.__exposedOrigin;
                            };
                          }
                        else
                          v;
                    in
                    map markOrigin (lib.concatMap filterTagged (own ++ exposedValues))
                  # A config-dependent value is resolved only at the consumer, so its
                  # stages run on bare values. Filter and transform keep each relayed
                  # value's own source, as the provenance path does; a stage that
                  # combines the pool (fold, append, for) makes it this scope's.
                  else if builtins.any (v: isDeferred (unwrapExposed v)) (resolvedBase ++ exposedValues) then
                    let
                      tagWith =
                        from:
                        map (v: {
                          __exposedFrom = from;
                          __exposedValue = v;
                        });
                      combines = builtins.any (t: builtins.elem t stageNames) [
                        "fold"
                        "append"
                        "for"
                      ];
                    in
                    if combines then
                      tagWith scopeId (applyTransformStages (resolvedBase ++ exposedValues) stages)
                    else
                      tagWith scopeId (applyTransformStages resolvedBase stages)
                      ++ lib.concatMap (
                        v:
                        if isExposed v then
                          tagWith v.__exposedFrom (applyTransformStages [ v.__exposedValue ] stages)
                        else
                          tagWith scopeId (applyTransformStages [ v ] stages)
                      ) exposedValues
                  else
                    # Tagged with the exposing scope; one relayed from deeper keeps its own.
                    map
                      (
                        v:
                        if builtins.isAttrs v && v ? __pv && v ? __ps then
                          {
                            __exposedFrom = v.__ps;
                            __exposedValue = v.__pv;
                          }
                        else
                          v
                      )
                      (
                        builtins.foldl' (applyStageWith pvFunctor scopeId) (map (pvFunctor.seed scopeId) (
                          resolvedBase ++ exposedValues
                        )) (builtins.filter (s: builtins.elem (s.__pipeStage or "") transformStageNames) stages)
                      );
              in
              acc
              // {
                ${pipeName} = dedupByOrigin ((acc.${pipeName} or [ ]) ++ transformed);
              }
            ) { } exposeEffects;
          in
          afterChildren
          // {
            ${parentId} =
              (removeAttrs (afterChildren.${parentId} or { }) (builtins.attrNames newExposed))
              // lib.mapAttrs (pipeName: vals: (afterChildren.${parentId}.${pipeName} or [ ]) ++ vals) newExposed;
          };

      # Find root scopes to start traversal.
      rootScopes = builtins.filter (
        sid:
        let
          parent = scopeParent.${sid} or null;
        in
        parent == null || parent == sid
      ) allScopeIds;
    in
    builtins.foldl' processTree { } rootScopes;

  # Distribute broadcast data laterally: each broadcaster S pushes its
  # (source-transformed) pipe value to every OTHER scope whose context matches
  # the broadcast predicate. The push dual of pipe.expose (which routes to the
  # parent); mechanically a fan-out gather, so it reuses findMatchingAll's
  # entity-kind filtering and resolveThunks' cross-host config resolution.
  # Source values are the broadcaster's RAW emits — not the post-expose
  # assembled value. The marquee source is a user scope (a leaf with no children
  # to expose); a HOST broadcaster therefore does NOT fold in its users'
  # exposed-up data, an intentional asymmetry with collect's raw+exposed read.
  # Returns: { receiverScopeId → { pipeName → [values] } }
  collectAllBroadcast =
    {
      scopeContexts,
      scopedClassImports,
      scopedPipeEffects,
      scopeParent ? { },
      scopeEntityKind ? { },
      scopeEntityClass ? { },
      hostConfigs ? null,
      finalSpawn ? false,
      ownedScopes ? null,
    }:
    let
      allScopeIds = builtins.attrNames scopeContexts;
      producerConfigFor = producerConfigs {
        inherit
          hostConfigs
          scopeContexts
          scopeParent
          scopeEntityClass
          ownedScopes
          ;
      };
      perBroadcaster =
        sourceId:
        let
          scopeEffects = scopedPipeEffects.${sourceId} or [ ];
          broadcastEffects = dedupEffectsByPolicy (builtins.filter hasBroadcastStage scopeEffects);
          scopeImports = scopedClassImports.${sourceId} or { };
        in
        lib.concatMap (
          effect:
          let
            inherit (effect) pipeName;
            rawEntries = scopeImports.${pipeName} or [ ];
            # Resolve the source value to data as it crosses to the receiver:
            # pipeline-parametric eagerly, config-dependent against the SOURCE's
            # PRODUCER class config (host→nixos, user/home→home-manager) — NOT
            # deferred, since the receiver may be on another host. Then apply the
            # source-side transform stages (the broadcast routing stage is
            # ignored by applyTransformStages).
            resolvedBase =
              crossResolved finalSpawn hostConfigs producerConfigFor scopeContexts pipeName sourceId
                rawEntries;
            transformed = applyTransformStages resolvedBase (effect.stages or [ ]);
            receivers = findMatchingAll {
              inherit scopeContexts scopeEntityKind;
              currentScopeId = sourceId;
            } (getBroadcastPred effect);
          in
          map (receiverId: {
            inherit receiverId pipeName;
            values = transformed;
          }) receivers
        ) broadcastEffects;
      allEntries = builtins.concatMap perBroadcaster allScopeIds;
    in
    builtins.foldl' (
      acc: entry:
      let
        existing = acc.${entry.receiverId} or { };
      in
      acc
      // {
        ${entry.receiverId} = existing // {
          ${entry.pipeName} = (existing.${entry.pipeName} or [ ]) ++ entry.values;
        };
      }
    ) { } allEntries;

  assemblePipes =
    {
      scopeContexts,
      scopedClassImports,
      # Scopes that own a config (instantiated with an output); null skips the
      # check below (a pass that doesn't know them).
      ownedScopes ? null,
      scopedPipeEffects ? { },
      scopeParent ? { },
      scopeEntityKind ? { },
      scopeEntityClass ? { },
      hostConfigs ? null,
      finalSpawn ? false,
    }:
    let
      # A scope that owns no config, and sits under none (a fleet, an
      # environment), has nothing for `config` to be. A value deferred there is
      # tagged; reading its `config` then fails lazily where it's resolved,
      # naming the quirk and the scope, instead of silently reading the config of
      # whatever scope it lands in.
      ownsConfig =
        sid: sid != null && (builtins.elem sid ownedScopes || ownsConfig (scopeParent.${sid} or null));
      producerConfigFor = producerConfigs {
        inherit
          hostConfigs
          scopeContexts
          scopeParent
          scopeEntityClass
          ownedScopes
          ;
      };
      # A scope with no config can't resolve what its children exposed to it, and
      # whatever reads its pool (a descendant inheriting it, another entity) has
      # a different config. So a deferred value exposed into such a scope is
      # resolved here, with its producer's config, as a collected one is; one
      # that also needs an argument only its reader has stays deferred with its
      # producer's config bound.
      resolveExposedAtSource =
        v:
        if isExposed v && isDeferred v.__exposedValue then
          if resolvableAtSource v.__exposedValue then
            map (r: v // { __exposedValue = r; }) (
              resolveDeferredAt producerConfigFor v.__exposedFrom v.__exposedValue
            )
          else
            [
              (v // { __exposedValue = bindProducerConfig producerConfigFor v.__exposedFrom v.__exposedValue; })
            ]
        else
          [ v ];
      # Inherit parent scope contexts recursively
      enrichedScopeContexts = lib.genAttrs (builtins.attrNames scopeContexts) (
        scopeId:
        let
          ownCtx = scopeContexts.${scopeId} or { };
          pid = scopeParent.${scopeId} or null;
        in
        if pid == null || pid == scopeId then
          ownCtx
        else
          let
            parentCtx = enrichedScopeContexts.${pid} or { };
            inherited = lib.filterAttrs (k: _: !(ownCtx ? ${k})) parentCtx;
          in
          ownCtx // inherited
      );
    in
    if pipeNames == [ ] then
      enrichedScopeContexts
    else
      let
        # Pass 1: Collect all exposed data bottom-up.
        allExposed = collectAllExposed {
          scopeContexts = enrichedScopeContexts;
          inherit
            scopedClassImports
            scopedPipeEffects
            scopeParent
            scopeEntityClass
            ;
        };

        # Pass 1b: Distribute broadcast data laterally (push, fleet-wide).
        allBroadcast = collectAllBroadcast {
          scopeContexts = enrichedScopeContexts;
          inherit
            scopedClassImports
            scopedPipeEffects
            scopeParent
            scopeEntityKind
            scopeEntityClass
            hostConfigs
            finalSpawn
            ownedScopes
            ;
        };

        # A scope binds pipe `pn` locally when it emits it, receives it via
        # pipe.expose, receives a pipe.broadcast targeting it, or runs a pipe
        # policy effect for it. A pure-consumer scope binds nothing and inherits
        # `pn` from the nearest ancestor whose policy bound it — see pipeData
        # below. The broadcast clause keeps a pure-receiver scope (no local emit
        # or effect) from falling through to ancestor inheritance.
        bindsPipeLocally =
          sid: pn:
          ((scopedClassImports.${sid} or { }).${pn} or [ ]) != [ ]
          || ((allExposed.${sid} or { }).${pn} or [ ]) != [ ]
          || ((allBroadcast.${sid} or { }).${pn} or [ ]) != [ ]
          || builtins.any (e: e.pipeName == pn) (scopedPipeEffects.${sid} or [ ]);

        # Nearest ancestor (walking scopeParent) whose pipe policy bound `pn`.
        # That scope's assembled value is the source the consumer inherits.
        policyBoundAncestor =
          sid: pn:
          let
            parent = scopeParent.${sid} or null;
          in
          if parent == null || parent == sid then
            null
          else if builtins.any (e: e.pipeName == pn) (scopedPipeEffects.${parent} or [ ]) then
            parent
          else
            policyBoundAncestor parent pn;
      in
      # Pass 2: Build final contexts with exposed data merged in.
      let
        assembled = lib.mapAttrs (
          scopeId: scopeCtx:
          let
            scopeImports = scopedClassImports.${scopeId} or { };
            scopeEffects = scopedPipeEffects.${scopeId} or [ ];
            exposedForScope =
              if hostConfigs == null || ownedScopes == null || ownsConfig scopeId then
                allExposed.${scopeId} or { }
              else
                lib.mapAttrs (_: builtins.concatMap resolveExposedAtSource) (allExposed.${scopeId} or { });

            # A value emitted here may read other quirks: it gets this scope's own
            # piped view of them (localPipeData), bound where it's emitted like
            # any other Den argument. Only on this local path; a value exposed,
            # collected or broadcast is still refused one.
            viewCtx = scopeCtx // localPipeData;
            quirkEdges = lib.genAttrs pipeNames (pn: quirkArgsOf (scopeImports.${pn} or [ ]));
            # The cycle through `start`, found from argument names alone, so it's
            # named before anything is forced (Nix would only say "infinite
            # recursion encountered").
            cycleThrough =
              start:
              let
                go =
                  path: node:
                  if builtins.elem node path then
                    if node == start then path ++ [ node ] else null
                  else
                    lib.findFirst (p: p != null) null (map (go (path ++ [ node ])) quirkEdges.${node});
              in
              go [ ] start;

            # Resolve and mark a pipe's base values (imports + exposed), used by pipe.as routing.
            # Where a value made by `pipe.as` came from, for its target's type errors.
            asSource = e: "pipe.as from ${e.pipeName} at ${scopeId}";
            mkCombinedBase =
              pn:
              let
                rawEntries = scopeImports.${pn} or [ ];
                cycle = cycleThrough pn;
                # Own emits are produced at THIS scope; exposed values keep the
                # producer tag set at their exposing node (re-mark is a no-op).
                producer = producerOf scopeEntityClass enrichedScopeContexts scopeId;
                # Marked per entry, so a deferred value's source names its aspect.
                markedBase =
                  if cycle != null then
                    throw "den: Den attribute values at ${scopeId} read each other in a cycle: ${lib.concatStringsSep " → " cycle}"
                  else
                    builtins.concatMap (
                      e:
                      markConfigThunksAt (if ownedScopes != null && !(ownsConfig scopeId) then scopeId else null) pn
                        "den.attributes.${pn} (emitted by ${lib.last (lib.splitString "@" (e.__loc or "?"))} at ${scopeId})"
                        viewCtx
                        producer
                        (extractResolvedWith true pn scopeId viewCtx [ e ])
                    ) rawEntries;
                exposedValues = exposedForScope.${pn} or [ ];
                markedExposed =
                  markConfigThunks pn "den.attributes.${pn} (emitted at ${scopeId})" scopeCtx producer
                    exposedValues;
              in
              markedBase ++ markedExposed;

            # For each pipe, separate untargeted and targeted effects.
            localPipeData = lib.genAttrs pipeNames (
              pipeName:
              let
                combinedBase = mkCombinedBase pipeName;
                exposedValues = exposedForScope.${pipeName} or [ ];
                relevantEffects = builtins.filter (e: e.pipeName == pipeName) scopeEffects;
                # Validate no pipe.as self-targeting in this scope.
                _asCheck = builtins.deepSeq (map (
                  e:
                  assert assertNoSelfAs e;
                  null
                ) (builtins.filter hasAsStage relevantEffects)) null;
                # Exclude expose, targeted, and pipe.as effects from untargeted processing.
                untargetedEffects = builtins.seq _asCheck (
                  builtins.filter (e: !hasToStage e && !hasExposeStage e && !hasAsStage e) relevantEffects
                );

                # Find pipe.as effects from OTHER pipes that target this pipeName (untargeted only).
                # Exclude pipe.expose effects — they route upward, not laterally.
                asInbound = builtins.filter (
                  e:
                  hasAsStage e
                  && !hasToStage e
                  && !hasExposeStage e
                  && getAsTarget e == pipeName
                  && e.pipeName != pipeName
                ) scopeEffects;

                # Process each inbound pipe.as effect against its SOURCE pipe's base
                # values. Its output becomes values of this attribute, so it is
                # checked against this attribute's type.
                asResults = lib.concatMap (
                  e:
                  let
                    combinedSrc = mkCombinedBase e.pipeName;
                  in
                  map (checkAs pipeName (asSource e)) (
                    applyEffectStages {
                      inherit
                        scopeContexts
                        scopeParent
                        scopeEntityKind
                        scopedClassImports
                        allExposed
                        scopeEntityClass
                        hostConfigs
                        finalSpawn
                        ownedScopes
                        ;
                      currentScopeId = scopeId;
                      pipeName = e.pipeName;
                    } combinedSrc (stripAsStage (e.stages or [ ]))
                  )
                ) asInbound;

                normalResult =
                  if untargetedEffects == [ ] && relevantEffects == [ ] && exposedValues == [ ] then
                    combinedBase
                  else if untargetedEffects == [ ] then
                    # All effects are targeted, expose, or pipe.as — scope-wide data is base values unchanged.
                    map unwrapExposed combinedBase
                  else
                    applyPipeEffects {
                      inherit
                        scopeContexts
                        scopeParent
                        scopeEntityKind
                        scopedClassImports
                        allExposed
                        scopeEntityClass
                        hostConfigs
                        finalSpawn
                        ownedScopes
                        ;
                    } pipeName scopeId combinedBase untargetedEffects;

                # Values pushed to this scope by peers' pipe.broadcast (S≠R).
                # The source already applied its transform stages, so these are
                # concrete data — appended alongside the scope's own base.
                broadcastReceived = (allBroadcast.${scopeId} or { }).${pipeName} or [ ];
              in
              normalResult ++ asResults ++ broadcastReceived
            );

            # Pure-consumer scopes inherit a pipe's assembled value from the
            # nearest ancestor whose policy bound it. A user/home scope thus reads
            # the host scope's fleet-collected data rather than an empty or
            # self-only local value. Scopes that bind the pipe locally keep theirs.
            pipeData = lib.mapAttrs (
              pipeName: localVal:
              if bindsPipeLocally scopeId pipeName then
                localVal
              else
                let
                  anc = policyBoundAncestor scopeId pipeName;
                in
                if anc != null then assembled.${anc}.${pipeName} or localVal else localVal
            ) localPipeData;

            # Build __pipeTargeted: { aspectName → { pipeName → values } }
            pipeTargeted =
              let
                perPipe = lib.genAttrs pipeNames (
                  pipeName:
                  let
                    combinedBase = mkCombinedBase pipeName;
                    relevantEffects = builtins.filter (e: e.pipeName == pipeName) scopeEffects;
                    # Targeted effects on this pipe WITHOUT pipe.as (they stay under this pipeName).
                    targetedEffects = builtins.filter (e: hasToStage e && !hasAsStage e) relevantEffects;

                    # Targeted pipe.as effects from OTHER pipes that rename to this pipeName.
                    # Exclude pipe.expose effects — they route upward, not laterally.
                    asTargetedInbound = builtins.filter (
                      e:
                      hasAsStage e
                      && hasToStage e
                      && !hasExposeStage e
                      && getAsTarget e == pipeName
                      && e.pipeName != pipeName
                    ) scopeEffects;

                    # Build targeted data from native targeted effects.
                    nativeTargeted =
                      if targetedEffects == [ ] then
                        { }
                      else
                        buildTargetedData {
                          inherit
                            scopeContexts
                            scopeParent
                            scopeEntityKind
                            scopedClassImports
                            allExposed
                            scopeEntityClass
                            hostConfigs
                            finalSpawn
                            ownedScopes
                            ;
                          currentScopeId = scopeId;
                        } combinedBase targetedEffects;

                    # Build targeted data from inbound pipe.as effects (using source pipe's base).
                    asTargetedResults = lib.foldl' (
                      acc: e:
                      let
                        combinedSrc = mkCombinedBase e.pipeName;
                        result = buildTargetedData {
                          inherit
                            scopeContexts
                            scopeParent
                            scopeEntityKind
                            scopedClassImports
                            allExposed
                            scopeEntityClass
                            hostConfigs
                            finalSpawn
                            ownedScopes
                            ;
                          currentScopeId = scopeId;
                        } combinedSrc [ (e // { stages = stripAsStage (e.stages or [ ]); }) ];
                        checked = lib.mapAttrs (_: map (checkAs pipeName (asSource e))) result;
                      in
                      # Merge: concatenate values per aspect name.
                      lib.foldl' (
                        a: aspectName: a // { ${aspectName} = (a.${aspectName} or [ ]) ++ checked.${aspectName}; }
                      ) acc (builtins.attrNames checked)
                    ) { } asTargetedInbound;

                  in
                  # Merge native targeted + inbound pipe.as targeted.
                  lib.foldl' (
                    acc: aspectName:
                    acc // { ${aspectName} = (acc.${aspectName} or [ ]) ++ (asTargetedResults.${aspectName} or [ ]); }
                  ) nativeTargeted (builtins.attrNames asTargetedResults)
                );
                # Invert: { pipeName → { aspectName → vals } } → { aspectName → { pipeName → vals } }
                allAspectNames = lib.unique (
                  lib.concatMap (pipeName: builtins.attrNames (perPipe.${pipeName})) pipeNames
                );
              in
              lib.genAttrs allAspectNames (
                aspectName:
                lib.genAttrs (builtins.filter (pn: perPipe.${pn} ? ${aspectName}) pipeNames) (
                  pipeName: perPipe.${pipeName}.${aspectName}
                )
              );

            hasTargeted = pipeTargeted != { };

            # Flag pipes that contain config thunk markers for resolution
            # inside evalModules (see class-module.nix wrapFunctionModule).
            pipeConfigThunks = lib.genAttrs (builtins.filter (
              pipeName: builtins.any (v: v ? __configThunk) (pipeData.${pipeName})
            ) pipeNames) (_: true);
            hasConfigThunks = pipeConfigThunks != { };
          in
          scopeCtx
          // pipeData
          # Always present, so the context's key set never forces a pipe value.
          // {
            __pipeTargeted = pipeTargeted;
            __pipeConfigThunks = pipeConfigThunks;
          }
        ) enrichedScopeContexts;
      in
      assembled;
in
{
  inherit assemblePipes;
}
