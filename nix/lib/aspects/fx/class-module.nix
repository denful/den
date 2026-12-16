{
  lib,
  den,
  ...
}:
let
  # Resolve collision policy from three levels: aspect meta → entity → global.
  # Shared by wrapClassModule (specialArgs collisions) and mkCollisionDetector
  # (_module.args collisions).
  # Build a collision-check validator module from a policy resolver and
  # the list of den arg names to check. Returns a module function that
  # probes the _module.args option for each name and emits warnings/errors.
  mkCollisionValidator =
    policy: denArgNames: moduleArgs:
    let
      collisionChecks = lib.concatMap (
        name:
        let
          # The option, not config._module.args: under a freeformType, config
          # may depend on diagnostics from this validator.
          mArgs = moduleArgs.options._module.args.value or { };
          hasReal =
            (builtins.tryEval (builtins.seq (mArgs.${name} or null) (mArgs ? ${name}))).value or false;
          p = policy name;
        in
        if !hasReal then
          [ ]
        else if p == "error" then
          throw "den: class module arg '${name}' collides with module-system arg — set collisionPolicy to resolve"
        else if p == "class-wins" then
          [
            "den: class module arg '${name}' collision — class-wins, den value dropped"
          ]
        else
          [
            "den: class module arg '${name}' collision — den-wins, module-system value shadowed"
          ]
      ) denArgNames;
      hasWarnings = moduleArgs.options ? warnings;
    in
    {
      config =
        lib.optionalAttrs hasWarnings {
          warnings = lib.mkIf (collisionChecks != [ ]) collisionChecks;
        }
        // {
          # Force the fallback while checking a target that has no warnings
          # option, without contributing a definition to the target config.
          _module.check = lib.mkIf (!hasWarnings && lib.foldr lib.warn false collisionChecks) true;
        };
    };

  resolveCollisionPolicy =
    {
      ctx,
      aspectPolicy,
      globalPolicy,
    }:
    name:
    if aspectPolicy != null then
      aspectPolicy
    else if
      builtins.isAttrs (ctx.${name} or null)
      && (ctx.${name} ? collisionPolicy)
      && ctx.${name}.collisionPolicy != null
    then
      ctx.${name}.collisionPolicy
    else
      # Check __collisionPolicies — pre-computed from schema entries during
      # resolveEntity to avoid circular eval through module system configs.
      let
        policies = ctx.__collisionPolicies or { };
      in
      if policies ? ${name} then policies.${name} else globalPolicy;

  # Class modules (after aspectContentType unwrapping or from deferred
  # imports) may be { imports = [...]; } attrsets. The original function
  # is nested inside.  We recursively descend into imports to find and
  # wrap any functions that request den context args.
  wrapDeferredImports =
    args: imports:
    let
      go =
        imp:
        if builtins.isFunction imp then
          let
            result = wrapClassModule (args // { module = imp; });
          in
          {
            inherit (result) wrapped;
            value = result.module;
          }
        else if builtins.isAttrs imp && imp ? imports then
          let
            inner = map go imp.imports;
            anyWrapped = builtins.any (r: r.wrapped) inner;
          in
          {
            wrapped = anyWrapped;
            value = imp // {
              imports = map (r: r.value) inner;
            };
          }
        else
          {
            wrapped = false;
            value = imp;
          };
      results = map go imports;
      anyWrapped = builtins.any (r: r.wrapped) results;
    in
    {
      wrapped = anyWrapped;
      imports = map (r: r.value) results;
    };

  # Wrap a function module with den context args (partial application + collision handling).
  wrapFunctionModule =
    {
      module,
      ctx,
      aspectPolicy,
      globalPolicy,
      class ? null,
    }:
    let
      allArgs = builtins.functionArgs module;
      argNames = builtins.attrNames allArgs;
      denArgNames = builtins.filter (k: ctx ? ${k}) argNames;
      schemaKinds = den.lib.schemaUtil.schemaArgKinds;
      missingDenArgNames = builtins.filter (k: builtins.elem k schemaKinds && !(allArgs.${k} or false)) (
        builtins.filter (k: !(ctx ? ${k})) argNames
      );
      # An optional context arg with no context here takes its default; it is
      # den's to supply, so it is never advertised to the module system, which
      # would look it up in `_module.args`.
      absentOptionalDenArgNames = builtins.filter (
        k: builtins.elem k schemaKinds && allArgs.${k} && !(ctx ? ${k})
      ) argNames;
      warnedModule = builtins.foldl' (
        mod: k: lib.warn "den: class module requests '${k}' but no ${k} context is available" mod
      ) module missingDenArgNames;
    in
    if missingDenArgNames != [ ] then
      {
        module = warnedModule;
        wrapped = false;
        unsatisfied = true;
        missingArgs = missingDenArgNames;
      }
    else if denArgNames == [ ] then
      {
        module = warnedModule;
        wrapped = false;
      }
    else
      let
        denArgs = lib.genAttrs denArgNames (k: ctx.${k});
        remainingArgs = removeAttrs allArgs (denArgNames ++ absentOptionalDenArgNames);

        # Detect pipe args containing config thunk markers (__configThunk).
        # These are resolved inside the module wrapper using the evalModules
        # fixpoint config, breaking the circular dependency with assemblePipes.
        pipeThunks = ctx.__pipeConfigThunks or { };
        denArgsWithThunks = builtins.filter (k: pipeThunks ? ${k}) denArgNames;
        hasConfigThunks = denArgsWithThunks != [ ];

        # The consuming scope's own user/home name — a producer marker for the
        # same member resolves against `config` directly (standalone-safe).
        consumerName = ctx.user.name or ctx.home.name or null;
        # A standalone home also carries its user in context, while its values
        # are named after the home: a value from a home is matched by that exact
        # home; anything else by member name, as before. A home's value read by a
        # module without a home (an embedded user) still falls back to the
        # member-name match, so a plain home and an embedded user of the same
        # name aren't told apart there.
        consumerHome = ctx.home.name or null;
        sameMember =
          m:
          if (m.__producerHome or null) != null && consumerHome != null then
            m.__producerHome == consumerHome
          else
            (m.__producerName or null) == consumerName;

        # A class's parentPath/parentArg (registered by its battery) describe how
        # its members nest into the enclosing config-owner — null for root
        # classes (nixos, darwin, …). parentPath is the single "does this nest"
        # signal; parentArg is the module arg by which a member reaches the owner.
        classParentPath = c: if c != null && den.classes ? ${c} then den.classes.${c}.parentPath else null;
        classParentArg = c: if c != null && den.classes ? ${c} then den.classes.${c}.parentArg else null;
        consumerNested = (classParentPath class) != null;
        consumerParentArg = classParentArg class;

        # Each deferred thunk is handed `config` (its PRODUCER class config) and,
        # for a nested producer, the OWNER config under the producer class's
        # parentArg. A nested consumer fetches the owner config from the module
        # system via its own parentArg — requested only when a marker needs it (a
        # root-class producer, a different member, or a thunk reading its
        # parentArg) — never for a pure same-member thunk, so standalone members
        # (no owner arg) keep working.
        # The thunk markers inside a value: a group marker (a pipe stage deferred
        # over a list holding markers) contributes its members' markers, and a
        # provenance-tagged value its inner marker.
        markersOf =
          v:
          if v ? __group then
            lib.concatMap markersOf v.__group
          else if v ? __configThunk then
            [ v ]
          else if v ? __pv then
            markersOf v.__pv
          else
            [ ];
        allMarkers = lib.concatMap markersOf (lib.concatMap (k: ctx.${k} or [ ]) denArgsWithThunks);
        markerNeedsOwner =
          m:
          let
            pa = classParentArg (m.__producerClass or null);
          in
          (classParentPath (m.__producerClass or null)) == null
          || !(sameMember m)
          || (pa != null && (builtins.functionArgs (m.__fn or (_: { }))) ? ${pa});
        needsOwner = consumerNested && hasConfigThunks && builtins.any markerNeedsOwner allMarkers;

        # An emitted value's optional entity-kind args its emitter didn't bind take
        # their defaults: they're Den's to supply, never the reading module
        # system's (as for class modules, absentOptionalDenArgNames above).
        absentOptionalOf =
          m:
          let
            fa = builtins.functionArgs (m.__fn or (_: { }));
          in
          lib.optionals (m ? __boundArgs) (
            builtins.filter (
              k: builtins.elem k den.lib.schemaUtil.schemaArgKinds && fa.${k} && !(m.__boundArgs ? ${k})
            ) (builtins.attrNames fa)
          );

        # Extract arguments requested by config thunks that cannot be fulfilled from context.
        thunkArgs = lib.foldl' (
          acc: m:
          let
            args = builtins.functionArgs (m.__fn or (_: { }));
            pcls = m.__producerClass or null;
            pArg = classParentArg pcls;
            # Optional: a name the module system lacks then reaches the check in
            # resolveOne instead of failing as a bare module argument.
            filteredArgs = lib.mapAttrs (_: _: true) (
              removeAttrs args (
                [ "config" ]
                ++ builtins.attrNames (m.__boundArgs or { })
                ++ absentOptionalOf m
                ++ lib.optional (pArg != null) pArg
                ++ builtins.filter (k: ctx ? ${k}) (builtins.attrNames args)
              )
            );
          in
          acc // filteredArgs
        ) { } allMarkers;

        # If any den args have config thunks, we need `config` (and possibly the
        # owner config, via the consumer's parentArg) from the module system to
        # resolve them — force the wrapper path even if no other remaining args.
        # We also need any specialArgs requested by the thunks themselves.
        effectiveRemainingArgs =
          if hasConfigThunks then
            remainingArgs
            // {
              config = true;
            }
            // lib.optionalAttrs (needsOwner && consumerParentArg != null) { ${consumerParentArg} = true; }
            // thunkArgs
          else
            remainingArgs;

        # Resolve config thunk markers against the PRODUCING class+scope's config
        # (not the consuming module's): a root-class producer → the owner config
        # (the consumer's `config` for a root class, else the fetched owner); a
        # nested producer → its config at the registered parentPath of the owner.
        resolveMarkers =
          moduleArgs: config: owner: values:
          let
            ownerCfg = if consumerNested then owner else config;
          in
          let
            # A group marker resolves its members, then runs its deferred stage
            # over them; a provenance-tagged marker resolves inside its tag.
            resolveOne =
              v:
              if v ? __group then
                v.__post (resolveList v.__group)
              else if v ? __pv && v.__pv ? __configThunk then
                map (r: v // { __pv = r; }) (resolveOne v.__pv)
              else if v ? __configThunk then
                let
                  thunkArgs = builtins.functionArgs v.__fn;
                  # An emitted value's Den args come from where it was emitted
                  # (__boundArgs), never from the scope reading it.
                  emitted = v ? __boundArgs;
                  ctxArgs = lib.optionalAttrs (!emitted) (
                    lib.genAttrs (builtins.filter (k: ctx ? ${k}) (builtins.attrNames thunkArgs)) (k: ctx.${k})
                  );
                  source = v.__source or "a Den attribute value";
                  required = builtins.filter (k: !thunkArgs.${k}) (builtins.attrNames thunkArgs);
                  quirkArg = lib.findFirst (k: (den.attributes or { }) ? ${k}) null (builtins.attrNames thunkArgs);
                  unbound = builtins.filter (k: ctx ? ${k} && !((v.__boundArgs or { }) ? ${k})) required;
                  checked =
                    if emitted && quirkArg != null && !(v.__boundArgs ? ${quirkArg}) then
                      throw "den: ${source} takes den.attributes.${quirkArg} as an argument. A Den attribute value can't read another Den attribute. Read both where they're consumed."
                    else if emitted && unbound != [ ] then
                      throw "den: ${source} needs '${builtins.head unbound}', which isn't bound where it was emitted."
                    else
                      true;
                  pcls = v.__producerClass or null;
                  pPath = classParentPath pcls;
                  pArg = classParentArg pcls;
                  producerConfig =
                    if pcls == null then
                      config
                    else if pPath == null then
                      ownerCfg
                    else if consumerNested && pcls == class && sameMember v then
                      config
                    else
                      lib.attrByPath (pPath v.__producerName) { } ownerCfg;
                  # Defer evaluation if cross-host config is required but not yet available.
                  # Only defer if the consuming module system exposes its own identity
                  # (`config.identity`) AND it differs from the producer — i.e. the producer
                  # config lives on another host and cannot be resolved here. Otherwise
                  # (single-host, e.g. Nixidy) evaluate eagerly.
                  #
                  # NOTE: no consumer wires `config.identity` yet, so this guard is currently
                  # INERT (the eager branch always runs). It is the forward hook for the
                  # cross-host case; wiring + a covering fixture is a follow-up. See PR #625.
                in
                if
                  v.__producerName != null
                  && (ownerCfg.identity or null) != null
                  && v.__producerName != ownerCfg.identity
                then
                  [ v ]
                else
                  let
                    result = builtins.seq checked (
                      builtins.addErrorContext "while resolving ${source}" (
                        v.__fn (
                          ctxArgs
                          // removeAttrs moduleArgs (absentOptionalOf v)
                          // {
                            config = producerConfig;
                          }
                          // lib.optionalAttrs (pArg != null) { ${pArg} = ownerCfg; }
                          // {
                            inherit lib;
                          }
                          // (v.__boundArgs or { })
                          # Emitted at a scope with no config: reading `config` (or
                          # a parent config) fails here, lazily, naming the scope.
                          // lib.optionalAttrs (v ? __noConfigAt) (
                            lib.genAttrs
                              (builtins.filter (k: thunkArgs ? ${k}) (
                                [ "config" ]
                                ++ lib.filter (a: a != null) (map (c: c.parentArg or null) (lib.attrValues (den.classes or { })))
                              ))
                              (
                                k:
                                throw "den: ${source} reads `${k}`, but a ${builtins.head (lib.splitString "=" (lib.last (lib.splitString "," v.__noConfigAt)))} scope has no config of its own and sits under none; only instantiated entities, such as hosts and homes, have one."
                              )
                          )
                        )
                      )
                    );
                  in
                  map (v.__check or (x: x)) (if builtins.isList result then result else [ result ])
              else
                [ v ];
            # An exposed config-dependent value carries its origin. It's expanded
            # once, and each element is keyed by its position BEFORE any route's
            # filter, so two routes selecting overlapping elements of one list
            # each deliver theirs, and an element either selects arrives once.
            hasOrigin = v: v ? __dedupOrigin || (v ? __pv && builtins.isAttrs v.__pv && v.__pv ? __dedupOrigin);
            # Each element: its pre-filter ordinal and what it delivers (empty
            # when the route's filter drops it).
            elementsOf =
              v:
              if v ? __pv && builtins.isAttrs v.__pv && v.__pv ? __dedupOrigin then
                map (e: e // { out = map (r: v // { __pv = r; }) e.out; }) (elementsOf v.__pv)
              # A group expands its members element by element, so a filter
              # hop over an earlier filter hop keeps the positions from before
              # the first filter; dropped elements stay as empty slots.
              else if v ? __group then
                lib.imap0 (i: e: {
                  inherit i;
                  out = if e.out == [ ] then [ ] else v.__post e.out;
                }) (builtins.concatMap elementsOf v.__group)
              else
                lib.imap0 (i: x: {
                  inherit i;
                  out = [ x ];
                }) (resolveOne v);
            originOf = v: if v ? __dedupOrigin then v.__dedupOrigin else v.__pv.__dedupOrigin;
            resolveList =
              vs:
              (builtins.foldl'
                (
                  acc: v:
                  if !(hasOrigin v) then
                    acc // { out = acc.out ++ resolveOne v; }
                  else
                    builtins.foldl' (
                      acc': e:
                      let
                        k = "${originOf v}#${toString e.i}";
                      in
                      if e.out == [ ] || acc'.seen ? ${k} then
                        acc'
                      else
                        {
                          seen = acc'.seen // {
                            ${k} = true;
                          };
                          out = acc'.out ++ e.out;
                        }
                    ) acc (elementsOf v)
                )
                {
                  seen = { };
                  out = [ ];
                }
                vs
              ).out;
          in
          resolveList values;
      in
      if effectiveRemainingArgs == { } then
        {
          module = warnedModule denArgs;
          wrapped = true;
        }
      else
        let
          policy = resolveCollisionPolicy { inherit ctx aspectPolicy globalPolicy; };
          classWinsNames = builtins.filter (name: policy name == "class-wins") denArgNames;
          classWinsDen = lib.genAttrs classWinsNames (k: denArgs.${k});
          denWinsDen = removeAttrs denArgs classWinsNames;
          wrapper =
            moduleArgs:
            let
              # A nested consumer fetches the owner config from the module system
              # via its registered parentArg (e.g. home-manager's osConfig).
              ownerCfg =
                if consumerNested && consumerParentArg != null then
                  (moduleArgs.${consumerParentArg} or { })
                else
                  (moduleArgs.config or { });
              resolvedDen =
                if hasConfigThunks then
                  lib.mapAttrs (
                    k: v:
                    if builtins.elem k denArgsWithThunks && builtins.isList v then
                      resolveMarkers moduleArgs (moduleArgs.config or { }) ownerCfg v
                    else
                      v
                  ) denWinsDen
                else
                  denWinsDen;
            in
            warnedModule (classWinsDen // moduleArgs // resolvedDen);
          validatorAdvertisedArgs = effectiveRemainingArgs // {
            options = true;
          };
          validator = mkCollisionValidator policy denArgNames;
          advertisedArgs = effectiveRemainingArgs // lib.genAttrs classWinsNames (_: true);
        in
        {
          module = lib.setFunctionArgs wrapper advertisedArgs;
          inherit validator validatorAdvertisedArgs advertisedArgs;
          wrapped = true;
        };

  # Wrap an attrset-with-imports module (recurses into imports for function wrapping).
  wrapImportsModule =
    {
      module,
      ctx,
      aspectPolicy,
      globalPolicy,
      class ? null,
    }:
    let
      result = wrapDeferredImports {
        inherit
          ctx
          aspectPolicy
          globalPolicy
          class
          ;
      } module.imports;
      policy = resolveCollisionPolicy { inherit ctx aspectPolicy globalPolicy; };
      denArgNames = builtins.attrNames ctx;
      validator = mkCollisionValidator policy denArgNames;
    in
    {
      module = module // {
        inherit (result) imports;
      };
      inherit (result) wrapped;
    }
    // lib.optionalAttrs (result.wrapped && ctx != { }) {
      inherit validator;
      validatorAdvertisedArgs.options = true;
      advertisedArgs = lib.genAttrs denArgNames (_: true);
    };

  wrapClassModule =
    args:
    if builtins.isAttrs args.module && args.module ? imports then
      wrapImportsModule args
    else if !builtins.isFunction args.module then
      {
        inherit (args) module;
        wrapped = false;
      }
    else
      wrapFunctionModule args;
in
{
  inherit wrapClassModule;
}
