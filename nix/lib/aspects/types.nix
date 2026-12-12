{ lib, den, ... }:
let
  inherit (den.lib) canTake;
  inherit (import ./policy-type.nix { inherit lib; }) policyRegistryType;

  isSubmoduleFn = canTake.upTo {
    lib = true;
    config = true;
    options = true;
  };

  # Aspects are submodules with freeform class keys (nixos, homeManager, etc.)
  # plus structural options (name, meta, includes, provides).
  #
  # Functions with named args (like { host, ... }: { nixos = ...; }) are
  # coerced to { includes = [fn]; } so the fx pipeline resolves them via
  # bind.fn effects. NixOS module functions (taking lib/config/options) are
  # NOT coerced — they're handled by wrapChild's normalizeModuleFn.

  # Duck-typing: any attrset with __fn + __args is treated as a parametric
  # wrapper. The __ prefix convention makes false positives unlikely but
  # not impossible. If explicit tagging is ever needed, add _type = "den:parametric".
  isParametricWrapper = v: builtins.isAttrs v && v ? __fn && v ? __args;

  # A __contentValues entry holding a parametric function — a function with named
  # args that is not a NixOS module function. Both sites that pull functions out
  # of a content wrapper (providerType.merge here, wrapChild in normalize.nix for
  # includes elements, which listOf hands over unprocessed) must agree on this.
  # lib.functionArgs, not builtins: lib.isFunction admits functor-carrying
  # attrsets, and every merged aspect carries __functor, so the builtin would
  # throw on any aspect reaching here by alias.
  isParametricContent =
    cv:
    lib.isFunction cv.value
    && (
      let
        args = lib.functionArgs cv.value;
      in
      args != { } && !(args ? config) && !(args ? options)
    );

  # A loc can hold non-string segments (module-system placeholders); render those
  # as "<anon>", the same spelling isMeaningfulName rejects.
  locName = loc: lib.concatStringsSep "." (map (x: if builtins.isString x then x else "<anon>") loc);

  isMeaningfulName =
    name: name != "<anon>" && name != "<function body>" && !(lib.hasPrefix "[definition " name);

  # Two __functor definitions at one path cannot be mechanically composed.
  # Returns the sole functor, or null when there is none.
  soleFunctor =
    loc: defs:
    let
      withFunctor = builtins.filter (
        d: builtins.isAttrs (d.value or null) && (d.value or { }) ? __functor
      ) defs;
    in
    if builtins.length withFunctor > 1 then
      throw "den: multiple __functor definitions at ${locName loc} — merge is ambiguous. Use lib.mkForce to override."
    else if withFunctor != [ ] then
      (lib.head withFunctor).value.__functor
    else
      null;

  # Constructor-stamped names like "<when>" repeat across instances; the
  # child walk indexes them and the gate never keys dedup on them. Both
  # sites must share this predicate or naming and dedup silently desync.
  isSyntheticName = name: lib.hasPrefix "<" name && lib.hasSuffix ">" name;

  # The `_` write that foldAt folds into `provides` at the two sites that
  # build their own provides view outside the module system. Root's alias
  # (mkAliasOptionModule, in aspectSubmodule's imports) does that job there.
  #
  # A `_` read back off another wrapper carries __functor (the read
  # shorthand, not a write, e.g. `bar._ = otherAspect._;`) and must stay
  # out of provides, matching aspectSubmodule's module-system alias, which
  # only ever sees genuine definitions.
  underscoreWrite =
    attrs:
    let
      u = if builtins.isAttrs attrs then attrs._ or null else null;
    in
    if builtins.isAttrs u && !(u ? __functor) then u else null;

  # Registries are ambient — populated by battery modules and aspect-schema.nix,
  # and identical at every site that builds a synthetic `_`. Not parameters.
  classReg = den.classes or { };
  pipeReg = den.quirks or { };
  inherit (den.lib.aspects.fx.keyClassification) isStructuralKey;

  # A key names a candidate child aspect when it is neither structural (which
  # covers `__`-prefixed internals by rule), class, nor pipe. Provides children
  # are reached through `provides`/`_`, which are structural, so this alone
  # decides child-key membership — a key held both as a provides child and as a
  # direct key is still a child key, included via its direct value (see
  # mkUnderscore).
  isChildKey = k: !(isStructuralKey k) && !(classReg ? ${k}) && !(pipeReg ? ${k});

  # The synthetic `_`/`provides` aspect, built once for all three shapes an
  # aspect construction can take (declared submodule, functor-carrying
  # battery, nested freeform key). `own` is the aspect's own attrset — it
  # supplies both the child-key domain (`attrNames own`) and the provides
  # source (`own.provides or { }`). `path` is the aspect's dotted position
  # (`chain ++ [ localName ]`), naming the synthetic aspect "<path>._".
  #
  # `_` is a total alias for `provides`: a key held both as a provides child
  # and a direct key is included via its direct value, never excluded for
  # being shadowed — excluding it would make `_` a filtered view of
  # `provides` rather than another spelling of it.
  mkUnderscore =
    own: path:
    let
      # A provides child's NAME lives in a different namespace than the
      # aspect's own top-level keys, so `.provides`/`._` reach every child
      # untouched whatever it is called. Two keys ARE genuine machinery even
      # there: `__`-prefixed (pipeline internals) and `_` — a multi-def
      # nested key merges into a content wrapper carrying
      # `__contentValues`/`__aspectChain`/`_` beside its real children
      # (aspectContentType below), and `_` is the one of those three not
      # already caught by the `__`-prefix rule. `_module` is real NixOS
      # module-system machinery but never reaches `own.provides`'s attrNames
      # (the module system consumes it before freeform merge), so it needs no
      # reservation here.
      providesChildren = lib.filterAttrs (k: _: !(lib.hasPrefix "__" k) && k != "_") (
        own.provides or { }
      );
      # Forwarding a child onto the aspect's own top level is a different
      # question from reaching it through `._`, and it is the one that
      # depends on the construction site. Where the aspect is a declared
      # submodule (mergeWithAspectMeta) every aspect option already has a
      # default, so `merged` wins the `providesChildren // merged` shadow for
      # those names on its own. The two RAW sites — providerType.merge's
      # functor-carrying battery attrset and aspectContentType's nested
      # freeform key — have no submodule and therefore no defaults to win it,
      # so an unreserved child named `name`/`includes`/`meta`/… would land in
      # the aspect's own option position and be read structurally from there.
      # `forwardable` is what those two sites fold, making one user-written
      # shape behave the same at all three: the aspect's own value keeps the
      # top level, the child stays reachable at `._.<name>`.
      #
      # Reserved by the structural registry rather than by the declared-option
      # list, because that registry is what decides own-key dispatch in the
      # first place. It is a superset by two inert names: `into` (declared
      # only on the deprecated den.ctx shim) and anything in user
      # `den.reservedKeys` — both reachable through `._` exactly as the
      # declared options are.
      forwardable = lib.filterAttrs (k: _: !(isStructuralKey k)) providesChildren;
      # A name held both as a provides child and as a direct key keeps its
      # direct value and stays classified — it is the aspect's own content, and
      # masking it would emit neither. `own ? k` alone cannot decide that: a
      # re-merge (an alias, a nested-key alias, an `<angle/bracket>` include)
      # sees the FORWARD an earlier merge wrote onto the top level and reads it
      # as a direct definition, clearing the marker and classifying the child
      # (#683). The earlier merge named its own forwards, so ask it.
      priorForwards = lib.genAttrs (own.__providesForwarded or [ ]) (_: true);
      isShadowed = k: (own ? ${k}) && !(priorForwards ? ${k});
      childKeys = builtins.filter isChildKey (builtins.attrNames own);
      functor = {
        __functor = _self: _args: {
          name = "${lib.concatStringsSep "." path}._";
          includes = map (k: own.${k}) childKeys;
        };
      };
    in
    {
      inherit
        providesChildren
        forwardable
        functor
        isShadowed
        ;
      syntheticProvides = providesChildren // functor;
    };

  # Flatten: if a def value is already wrapped, expand its __contentValues
  # instead of nesting another layer.
  #
  # Except once wrapperToAspect has converted it: that keeps the wrapper
  # whole and moves the parametric definitions into includes, so
  # __contentValues no longer lists every definition. Expanding such a
  # value would discard the aspect and the includes with it, leaving only
  # the static half. The conversion marks what it converts; a raw wrapper's
  # keys are its definitions' own, so a `name` among them says nothing.
  # Each def's `_` is folded into provides, at every nested aspect too.
  flatten =
    path: defs:
    map (d: d // { value = foldAt path d.file d.value; }) (
      lib.concatMap (
        d:
        if
          builtins.isAttrs d.value && d.value ? __contentValues && !(d.value.__convertedWrapper or false)
        then
          d.value.__contentValues
        else
          [ { inherit (d) value file; } ]
      ) defs
    );
  # `_` and `provides` in one def merge like two defs, as root's alias does, so neither child is dropped.
  foldAt =
    path: file: attrs:
    let
      u = underscoreWrite attrs;
    in
    if u == null then
      attrs
    else
      (builtins.removeAttrs attrs [ "_" ])
      // {
        provides =
          if attrs ? provides then
            mergeByKey path [
              {
                inherit file;
                value = u;
              }
              {
                inherit file;
                value = attrs.provides;
              }
            ]
          else
            u;
      };
  # Merge attrset definition values per-key.  Single-def keys are
  # forwarded directly; multi-def attrset keys get a __contentValues
  # wrapper so downstream consumers (emit-classes) collect all
  # definitions.  List-valued keys are concatenated.
  # Shaping never reads the class or pipe registry: den.classes reads every root
  # aspect, so an alias to a nested aspect would recurse. Class content and a
  # nested aspect are therefore merged by one rule, decided by structure alone.
  mergeByKey =
    prefix: defs:
    let
      attrVals = builtins.filter builtins.isAttrs (map (d: d.value) defs);
    in
    # Fast path: single attrset def — forward directly, skip per-key merge.
    if builtins.length attrVals <= 1 then
      if attrVals == [ ] then { } else builtins.head attrVals
    else
      let
        allKeys = lib.unique (lib.concatMap builtins.attrNames attrVals);
      in
      lib.genAttrs allKeys (
        k:
        let
          allDefsForKey = lib.concatMap (
            cv:
            if builtins.isAttrs cv.value && cv.value ? ${k} then
              [
                {
                  inherit (cv) file;
                  value = cv.value.${k};
                }
              ]
            else
              [ ]
          ) defs;
          lastDef = (lib.last allDefsForKey).value;
          sameKind =
            a: b: (builtins.isAttrs a && builtins.isAttrs b) || (builtins.isList a && builtins.isList b);
          # Navigation reads as main's deepMerge view did: a change of kind (a scalar or list after another kind) drops the defs before it.
          defsForKey =
            if
              builtins.length allDefsForKey > 1
              && !(builtins.isAttrs lastDef || lib.isFunction lastDef)
              && !(builtins.all (d: builtins.isList d.value) allDefsForKey)
            then
              builtins.foldl' (
                run: d: if run != [ ] && sameKind (lib.last run).value d.value then run ++ [ d ] else [ d ]
              ) [ ] allDefsForKey
            else
              allDefsForKey;
          allList = builtins.all (d: builtins.isList d.value) defsForKey;
          # Priorities resolve first, as the declared option type does at depth 1.
          metaDefs = lib.filterOverrides allDefsForKey;
        in
        # An aspect's scalar metadata: the highest priority wins, then the last definition.
        # Unlike depth 1, two different values at one priority keep the last: without the
        # registry an aspect's own `name` cannot be told from a class option of that name.
        if
          builtins.length allDefsForKey > 1
          && builtins.elem k [
            "name"
            "description"
            "policyEnforcement"
          ]
          && !(builtins.any (
            d: builtins.isAttrs d.value || builtins.isList d.value || lib.isFunction d.value
          ) metaDefs)
        then
          (lib.last metaDefs).value
        else if builtins.length defsForKey == 1 then
          (builtins.head defsForKey).value
        else if allList then
          lib.concatLists (map (d: d.value) defsForKey)
        else
          let
            # Forward sub-keys from attrset defs so deeper nested access
            # works (e.g., den.aspects.root.sub1.sub2.a where sub2 has
            # multi-def). Non-structural keys and provides recurse through
            # mergeByKey; other keys deep-merge so sub-keys contributed by
            # several files all survive for navigation — a shallow `//` drops all
            # but the last when multiple files each add a different child
            # under the same nested namespace (e.g. cilium.nix,
            # hubble-ui.nix and cilium-bgp-resources.nix all defining
            # children of services.network.cilium). __contentValues
            # remains the canonical source for emit/forward collection,
            # so this only affects read-navigation (no double-collection).
            # A nested aspect's defs get the same cleanup as this level's.
            # Structural test only, as at depth 1: den.classes reads every root aspect, so an alias to a nested aspect would recurse.
            childDefs = if !(isStructuralKey k) then flatten provBase defsForKey else defsForKey;
            subAttrDefs = builtins.filter (d: builtins.isAttrs d.value) childDefs;
            # Navigation view for structural keys other than provides:
            # colliding attrsets recurse and colliding lists concatenate,
            # so children contributed by multiple files all survive.
            # Scalars keep last-def-wins — genuinely-conflicting scalars
            # are resolved by the real module merge via __contentValues
            # (which errors without mkForce), so this navigation view
            # stays total.
            deepMerge =
              a: b:
              a
              // builtins.mapAttrs (
                bk: bv:
                if !(a ? ${bk}) then
                  bv
                else if builtins.isAttrs a.${bk} && builtins.isAttrs bv then
                  deepMerge a.${bk} bv
                else if builtins.isList a.${bk} && builtins.isList bv then
                  a.${bk} ++ bv
                else
                  bv
              ) b;
            provBase = prefix ++ [ k ];
            # A provides child is named under its aspect, as depth 1 names it.
            childBase = if k == "provides" then prefix else provBase;
            # Emission reads a child aspect's keys (provides children too), so they need wrappers at every depth (#806).
            subForwarded =
              if !(isStructuralKey k) || k == "provides" then
                mergeByKey childBase subAttrDefs
              else
                builtins.foldl' deepMerge { } (map (d: d.value) subAttrDefs);
            annotatedSub = annotateChildren childBase subForwarded;
          in
          # Only a non-structural key is shaped as an aspect; provides keeps the bare wrapper.
          (
            if !(isStructuralKey k) then
              finishAt provBase annotatedSub
            else
              annotatedSub
              // {
                __aspectChain = provBase;
                _ = (mkUnderscore annotatedSub provBase).functor;
              }
          )
          // {
            __contentValues = childDefs;
          }
      );
  # A nested aspect's meta.name and meta.aspect-chain, from its path, as a
  # top-level aspect has them (meta.name is the key, whatever `name` says); the
  # identity code derives the same from `__aspectChain`. The author's own meta
  # wins, and one that isn't an attrset is left alone. No top-level `name`: the collision and alias checks read a
  # nested `name` as explicitly written.
  # A `name` the author wrote on this value, as opposed to one an alias (a
  # declared or nested aspect from another key) or a factory brings with it.
  writtenName =
    v:
    builtins.isAttrs v
    && v ? name
    && !(v ? __functor)
    && !(v.__isPolicy or false)
    && !(v ? __aspectChain)
    && !(builtins.isAttrs (v.meta or null) && v.meta ? loc);

  keyNameError =
    where: written:
    "den: aspect `${where}` sets name = \"${written}\", but an aspect in a registry is named by its attribute. Rename the attribute instead, or drop `name`; for a label, use `description`.";

  pathIdentity =
    path: own:
    let
      ownMeta = own.meta or { };
      key = lib.last path;
    in
    # An alias (a whole aspect from another key) keeps its own `name` untouched,
    # position included, so it stays the aspect it aliases.
    lib.optionalAttrs (own ? name && writtenName own) {
      name =
        if own.name != key then
          throw (keyNameError "den.aspects.${lib.concatStringsSep "." path}" own.name)
        else
          own.name;
    }
    // lib.optionalAttrs (builtins.isAttrs ownMeta) {
      meta = {
        aspect-chain = lib.init path;
      }
      // ownMeta
      // {
        name = key;
      };
    };

  # The top-level aspect shape (forwarded provides children, `provides`/`_` as one value), at every depth.
  finishAt =
    path: own:
    let
      u = mkUnderscore own path;
    in
    u.forwardable
    // own
    // pathIdentity path own
    // {
      __aspectChain = path;
      __providesForwarded = builtins.filter (k: !(u.isShadowed k)) (builtins.attrNames u.forwardable);
      provides = u.syntheticProvides;
      _ = u.syntheticProvides;
    };
  # Annotate nested attrset children with __aspectChain so deeply nested
  # aspects carry provenance for hasAspect resolution, and give each
  # one its own ._ so the shorthand holds at every depth rather than
  # only at this wrapper. Without the recursion, navigation through a
  # nested key also yields raw children that get anon-renamed per
  # inclusion path and double-emit class content.
  # Structural test only, as at depth 1: den.classes reads every root aspect, so an alias to a nested aspect would recurse.
  annotateChildren =
    provPath: attrs:
    lib.mapAttrs (
      k: v:
      let
        childPath = provPath ++ [ k ];
        # A single-def child skips mergeByKey, so its `_` write is folded here.
        sub = annotateChildren childPath (foldAt childPath (lib.showOption childPath) v);
      in
      # A single-def provides namespace's children are aspects too, named under the aspect.
      if k == "provides" && builtins.isAttrs v && !(v ? __functor) && !(v ? __contentValues) then
        annotateChildren provPath v
      else if
        !(isStructuralKey k) && builtins.isAttrs v && !(v ? __aspectChain) && !(v ? __contentValues)
      then
        finishAt childPath sub
        // {
          # Emission and classifyKeys read the raw definition, so class content never carries `_`.
          __contentValues = [
            {
              file = lib.showOption childPath;
              value = v;
            }
          ];
        }
      # A parametric child (a function) carries its path too, as one at depth
      # two does; bare, two siblings share one anonymous identity (#881).
      else if !(isStructuralKey k) && builtins.isFunction v then
        {
          __contentValues = [
            {
              file = lib.showOption childPath;
              value = v;
            }
          ];
          __aspectChain = childPath;
          __functor = _: v;
        }
        // pathIdentity childPath { }
      else
        v
    ) attrs;

  aspectType =
    typeCfg:
    let
      sub = aspectSubmodule typeCfg;
    in
    sub // { merge = mergeWithAspectMeta typeCfg sub; };

  # Resolve parametric includes in an aspect with the given args.
  # Used by __functor so aspects are callable: (aspect { host = ...; }).
  # Directly resolvable includes (__fn/__args wrappers) are called;
  # the result is tagged with __scopeHandlers so the pipeline
  # can resolve remaining parametric children.
  resolveAspectWith =
    self: args:
    let
      inherit (den.lib.aspects.fx.handlers) constantHandler;
      resolveInc =
        inc:
        if isParametricWrapper inc then
          let
            fn = inc.__fn;
            fnArgs = inc.__args;
            required = builtins.attrNames (lib.filterAttrs (_: v: !v) fnArgs);
            canResolve = builtins.all (k: args ? ${k}) required;
          in
          if canResolve then fn args else inc
        else
          inc;
      resolvedIncludes = map resolveInc (self.includes or [ ]);
    in
    builtins.removeAttrs self [ "_module" ]
    // {
      includes = resolvedIncludes;
      __scopeHandlers = constantHandler args;
    };

  mergeWithAspectMeta =
    typeCfg: sub: loc: defs:
    let
      # Rescue explicit __functor from defs before the submodule merge
      # destroys it (freeform keys become deferred modules).
      # Providers like den.batteries.forward define their own __functor.
      originalFunctor = soleFunctor loc defs;
      merged = sub.merge loc (
        defs
        ++ [
          {
            file = (lib.last defs).file;
            value = aspectMeta typeCfg loc defs;
          }
        ]
      );
      # Forward provides children onto the merged aspect so
      # aspect.docker resolves to aspect.provides.docker.
      # provides-first so direct freeform keys on merged take priority.
      # __providesForwarded tells the pipeline to skip these during
      # classification — but only for names the aspect does not define
      # itself. A name held by both loses the forwarded value to the direct
      # key above, so masking it would classify neither: an aspect declaring
      # provides.user alongside user-class content would silently emit no
      # user class at all.
      aspectName = merged.name or (locName loc);

      # __functor hides the synthetic aspect from attrValues while keeping _
      # usable in an includes list: wrapChild sees a zero-arg functor and calls
      # it, so the aspect below is built only when _ is actually included.
      underscore = mkUnderscore merged ((typeCfg.chain or typeCfg.origin) ++ [ aspectName ]);
      inherit (underscore) providesChildren isShadowed;
      unshadowedProvides = builtins.filter (k: !(isShadowed k)) (builtins.attrNames providesChildren);
    in
    # __functor makes merged aspects callable (aspect { host = ...; }).
    # Explicit functors (e.g. den.batteries.forward) take priority.
    providesChildren
    // merged
    // {
      __functor = if originalFunctor != null then originalFunctor else resolveAspectWith;
      __providesForwarded = unshadowedProvides;
      provides = underscore.syntheticProvides;
      _ = underscore.syntheticProvides;
    };

  aspectMeta =
    typeCfg: loc: defs:
    { config, ... }:
    {
      meta.name = lib.mkForce (locName config.meta.loc);
      meta.file = lib.mkForce (lib.last defs).file;
      meta.loc = lib.mkForce loc;
      # A registry entry is named by its key. A name written on it that differs
      # throws; an alias (a whole aspect from another key) keeps its declaring
      # name, and a battery or factory value (__functor) keeps its own.
      # Includes elements (chain = null) aren't registry entries. Set through
      # the option, so the merged `name` keeps no source position: declaration
      # positions are read from the author's binding, not from here.
      name =
        let
          isRegistry =
            !(typeCfg ? chain && typeCfg.chain == null)
            &&
              (typeCfg.origin or [ ]) != [
                "den"
                "batteries"
              ]
            && builtins.isString (lib.last loc);
          bad = builtins.filter (d: writtenName d.value && d.value.name != lib.last loc) defs;
        in
        lib.mkIf (isRegistry && bad != [ ]) (
          lib.mkForce (throw (keyNameError (locName loc) (builtins.head bad).value.name))
        );
      # mkDefault, not mkForce: a declared aspect (root, or one re-typed by
      # providerType.merge's wrapperToAspect) sets its own chain at NORMAL
      # priority, and that must win here so the chain travels with the
      # aspect through re-inclusion the way meta.loc does not — nixpkgs
      # drops a mkDefault def entirely once any normal-priority def exists,
      # so this only ever supplies the value when nothing else does.
      # typeCfg.origin is the container's fixed seed; typeCfg.chain is the
      # threaded definition chain, explicitly nulled for includes elements
      # (aspectSubmodule). `or` only falls back on a MISSING key, so a
      # present-but-null chain bypasses it and this yields null there —
      # absence, not root.
      meta.aspect-chain = lib.mkDefault (typeCfg.chain or typeCfg.origin);
    };

  # A parametric function reaching aspectSubmodule.merge is evaluated as a NixOS
  # module and fails on its own context argument, so def lists handed to the base
  # type pass through here first.
  #
  # The predicate is a parameter because the two callers have different domains.
  # mergeMixed's caller has already split on lib.isFunction, so a functor-carrying
  # attrset is on the function side by construction and must stay coerced. The
  # parametric branch has made no such split: every merged aspect carries
  # __functor, so lib.isFunction there would demote ordinary aspect-valued defs
  # to includes. Only a bare lambda can reach the module system as a module.
  # A parametric definition coerced into an include is still the aspect's own
  # body: its `excludes` belong to the aspect, not to an anonymous child of it.
  # The marker tells constraint registration to use the owning aspect's chain.
  ownBody =
    f:
    if builtins.isAttrs f then
      f // { __ownBody = true; }
    else
      {
        __functor = _: f;
        __ownBody = true;
      };

  coerceFnDefsWith =
    isFn:
    map (
      d:
      if isFn d.value && !isSubmoduleFn d.value then
        d
        // {
          value = {
            includes = [ (ownBody d.value) ];
          };
        }
      else
        d
    );
  coerceFnDefs = coerceFnDefsWith lib.isFunction;
  coerceBareFnDefs = coerceFnDefsWith builtins.isFunction;

  # Merge branch: mixed function + attrset defs — coerce parametric fns to includes.
  mergeMixed =
    baseType: loc: defs:
    baseType.merge loc (coerceFnDefs defs);

  # Merge branch: all-function defs — submodule fns merge through aspectType,
  # bare parametric fns: single-def returns raw wrapper, multi-def coerces to includes.
  mergeFunctions =
    baseType: typeCfg: loc: defs:
    let
      subFns = builtins.filter (d: isSubmoduleFn d.value) defs;
      paramFns = builtins.filter (d: !isSubmoduleFn d.value) defs;
    in
    if subFns != [ ] then
      baseType.merge loc subFns
    else if builtins.length paramFns == 1 then
      # Single bare parametric fn: return raw wrapper.
      # Avoid baseType.merge here — it triggers a full aspectSubmodule evaluation
      # (module system fixed-point + den.schema.aspect import) which is expensive
      # and causes OOM when applied to every single-def provides child in the tree.
      # The pipeline handles raw wrappers identically via wrapChild normalization.
      let
        fn = (builtins.head paramFns).value;
      in
      if builtins.isAttrs fn then
        # Attrset with __functor (e.g. batteries like import-tree, forward).
        # Forward provides children and add _ alias so aspect._.child and
        # aspect.child both work, matching mergeWithAspectMeta behavior.
        let
          aspectName = fn.name or (lib.last loc);
          chain = typeCfg.chain or typeCfg.origin;
          path = (if chain == null then [ ] else chain) ++ [ aspectName ];
          normalizedFn = foldAt path (builtins.head paramFns).file fn;
          underscore = mkUnderscore normalizedFn path;
          inherit (underscore) forwardable isShadowed;
          unshadowedProvides = builtins.filter (k: !(isShadowed k)) (builtins.attrNames forwardable);
        in
        forwardable
        // normalizedFn
        // {
          __providesForwarded = unshadowedProvides;
          provides = underscore.syntheticProvides;
          _ = underscore.syntheticProvides;
        }
      else
        let
          args = lib.functionArgs fn;
          nameFromLoc = lib.last loc;
        in
        {
          name = nameFromLoc;
          meta = {
            aspect-chain = typeCfg.chain or typeCfg.origin;
          };
          __fn = fn;
          __args = args;
          __functor = self: self.__fn;
        }
    else
      # Multiple bare parametric fns: coerce each to { includes = [fn]; }, merge
      # through aspectType. paramFns is all-function by construction, so the
      # mixed branch's coercion is the same operation here.
      mergeMixed baseType loc paramFns;

  providerType =
    typeCfg:
    let
      baseType = aspectType typeCfg;
    in
    lib.types.mkOptionType {
      name = "provider";
      description = "aspect or function returning aspect";
      check =
        v:
        builtins.isAttrs v
        || lib.isFunction v
        || (builtins.isList v && builtins.all (i: builtins.isAttrs i && i.__isPolicy or false) v);
      # Content wrappers are expanded into their constituent defs first, so the
      # dispatch below sees one def per definition rather than one per key.
      # Merge dispatch:
      #   policy list → pass through as-is
      #   parametric wrappers (__fn/__args) → sole wrapper with no other defs:
      #     preserve wrapper; otherwise coerce every fn to { includes = [fn]; }
      #   mixed fns + attrsets → coerce parametric fns to { includes = [fn]; }
      #   all fns, has submodule fns → merge through aspectType
      #   all fns, bare parametric only → single: raw wrapper; multi: coerce to includes
      #   multiple __functor defs → error (ambiguous)
      #   all attrsets → merge through aspectType
      merge =
        loc: defs:
        let
          # Normalize __contentValues wrappers (from aspectContentType) that
          # contain parametric functions.  Without this, the wrapper merges
          # through aspectSubmodule and the function is buried as a freeform
          # key.  Extract the function so existing dispatch handles it.
          # Definition position of the value as the author wrote it, read from
          # the ORIGINAL defs: wrapperToAspect below rewrites `name`, and a
          # position read after that points at types.nix rather than the
          # author's file. Two inclusion sites of one let-bound value report
          # ONE position; two separately-written inline literals report two.
          defPosOf =
            v:
            let
              p = if v ? name then builtins.unsafeGetAttrPos "name" v else null;
            in
            if p == null then null else "${toString p.file}:${toString p.line}:${toString p.column}";
          stampDefPos =
            d:
            let
              pos = defPosOf d.value;
            in
            # A value that already carries its declaration's position (an alias of
            # a declared aspect) keeps it: this site only re-includes it. A nested
            # aspect's `name` is set by Den from its path; its authored position
            # is read from __contentValues instead.
            if
              builtins.isAttrs d.value
              && !(d.value.__isPolicy or false)
              && !(d.value ? __fn)
              && !(d.value ? __aspectChain)
              && pos != null
              && !(builtins.isAttrs (d.value.meta or null) && d.value.meta ? __defPos)
            then
              d
              // {
                value = d.value // {
                  meta = (d.value.meta or { }) // {
                    __defPos = pos;
                    # The value exactly as the author wrote it, captured before
                    # wrapperToAspect rewrites anything. A position is a token,
                    # not a value: one position carries as many distinct values
                    # as a factory is called times. This is what lets the
                    # registry tell those apart from one value seen twice.
                    __defValue = d.value;
                  };
                };
              }
            else
              d;
          isContentWrapper =
            d:
            builtins.isAttrs d.value
            && (d.value ? __contentValues || d.value ? __aspectChain)
            && !(d.value ? __fn);
          nameFromProvider =
            v:
            let
              prov = v.__aspectChain or [ ];
            in
            if prov != [ ] then lib.last prov else null;
          # A content wrapper holds every definition of its key. Taking one value
          # out of it drops the rest with no diagnostic, so keep the wrapper as a
          # single def and move its parametric definitions into includes, where
          # the pipeline resolves them — the same shape wrapChild produces for an
          # includes element, which listOf hands over without reaching this merge.
          #
          # One def rather than one per definition: the wrapper is the only
          # carrier of __aspectChain, so splitting it leaves the parametric defs
          # nameless. They then resolve to an anonymous per-inclusion identity,
          # which defeats gate dedup and duplicates their content once per path.
          wrapperToAspect =
            d:
            let
              parts = builtins.partition isParametricContent (d.value.__contentValues or [ ]);
              provName = nameFromProvider d.value;
              # The raw definitions' highest-priority last name, read only with the value below.
              namedDefs = builtins.filter (cv: builtins.isAttrs cv.value && cv.value ? name) (
                d.value.__contentValues or [ ]
              );
              ownName =
                if namedDefs != [ ] then
                  (lib.last (lib.filterOverrides (map (cv: cv // { value = cv.value.name; }) namedDefs))).value
                else
                  d.value.name;
            in
            d
            // {
              value =
                # A wrapper publishes `_` as a read view of its own `provides`.
                # The submodule's `_` alias would take it as a second `provides`
                # definition and double every provides leaf.
                (if (d.value._ or { }) ? __functor then builtins.removeAttrs d.value [ "_" ] else d.value)
                # Only narrow what exists: an invented empty __contentValues re-flattens the wrapper to nothing instead of failing loudly.
                // lib.optionalAttrs (d.value ? __contentValues) { __contentValues = parts.wrong; }
                // {
                  __convertedWrapper = true;
                }
                // lib.optionalAttrs (parts.right != [ ]) {
                  includes = (d.value.includes or [ ]) ++ map (cv: cv.value) parts.right;
                }
                # Preserve identity: inject name and provider chain from
                # __aspectChain so aspectSubmodule.merge produces a meaningful
                # identity instead of an anonymous include index. Fill only
                # what the value does not already carry — an aliased aspect
                # (den.aspects.group.key = den.aspects.other;) owns a
                # meaningful name and chain of its own, and an author's name
                # outranks its position here.
                # The key is always set and only its value decides, so collecting den.classes, which
                # reads this key set, never forces the name.
                // lib.optionalAttrs (provName != null) (
                  {
                    name = if !(d.value ? name) || !(isMeaningfulName ownName) then provName else d.value.name;
                  }
                  // lib.optionalAttrs ((d.value.meta.aspect-chain or null) == null) {
                    meta = (d.value.meta or { }) // {
                      aspect-chain = lib.init d.value.__aspectChain;
                    };
                  }
                );
            };
          defs' = map (d: if isContentWrapper d then wrapperToAspect d else d) (map stampDefPos defs);
          listDefs = builtins.filter (d: builtins.isList d.value) defs';
          policyDefs = builtins.filter (d: builtins.isAttrs d.value && d.value.__isPolicy or false) defs';
        in
        # Policy list (from policy.when/policy.for with list input) — pass through as-is.
        if listDefs != [ ] then
          (builtins.head listDefs).value
        else if policyDefs != [ ] then
          let
            p = (builtins.head policyDefs).value;
          in
          # Only a name it lacks: re-stamping one it has would move `name`'s
          # position, which tells den's renames from an author's (#694).
          if p ? name then p else p // { name = lib.last loc; }
        else
          let
            parametrics = builtins.filter (d: isParametricWrapper d.value) defs';
          in
          if parametrics != [ ] then
            let
              nonParametrics = builtins.filter (d: !isParametricWrapper d.value) defs';
            in
            # Single wrapper with no other defs: return wrapper directly.
            # Avoid baseType.merge here — it triggers a full aspectSubmodule evaluation
            # (module system fixed-point + den.schema.aspect import) which is expensive
            # and causes OOM when applied to every single-def provides child in the tree.
            # The pipeline handles raw wrappers identically via wrapChild normalization.
            # Multiple wrappers or mixed: coerce __fn to includes, merge through aspectType.
            if builtins.length parametrics == 1 && nonParametrics == [ ] then
              let
                wrapper = (builtins.head parametrics).value;
                nameFromLoc = lib.last loc;
              in
              wrapper // lib.optionalAttrs (!(wrapper ? name) || wrapper.name == "<anon>") { name = nameFromLoc; }
            else
              baseType.merge loc (
                map (
                  d:
                  d
                  // {
                    value = {
                      includes = [ (ownBody d.value.__fn) ];
                    };
                  }
                ) parametrics
                ++ coerceBareFnDefs nonParametrics
              )
          else
            let
              nonParametrics = builtins.filter (d: !isParametricWrapper d.value) defs';
              # Must fire here as well as in mergeWithAspectMeta: the mixed branch
              # coerces a functor-bearing attrset to { includes = [fn]; }, erasing
              # __functor before the submodule merge could ever see the conflict.
              _functorCheck = soleFunctor loc nonParametrics;
              hasFns = builtins.seq _functorCheck (builtins.any (d: lib.isFunction d.value) nonParametrics);
              hasNonFns = builtins.any (d: !lib.isFunction d.value) nonParametrics;
            in
            if hasFns && hasNonFns then
              mergeMixed baseType loc nonParametrics
            else if hasFns then
              mergeFunctions baseType typeCfg loc nonParametrics
            else
              baseType.merge loc nonParametrics;
    };

  # Generic content wrapper for aspect freeform keys.
  # Wraps any value (class module, quirk data, function) with provenance metadata.
  # Multi-site definitions are preserved as a list with file attribution.
  # Already-wrapped values (from cross-submodule propagation) are flattened
  # to prevent double-wrapping.
  #
  # Attrset definition values are shallow-merged onto the wrapper so that
  # nested attribute access works (e.g. `gloom.apps.polybar.razermon`).
  # Pipeline consumers use __contentValues for processing; the forwarded
  # attributes are a convenience for direct config access and includes.
  aspectContentType =
    typeCfg:
    lib.types.mkOptionType {
      name = "aspectContent";
      description = "class module, quirk emission, or nested aspect";
      check = _: true;
      merge =
        loc: defs:
        let
          keyName = lib.last loc;
          flatDefs = flatten provider defs;
          merged = mergeByKey provider flatDefs;
          # Single-function content wrappers need __functor so the wrapper is
          # callable (e.g. `den.aspects.wm.gnome-autologin "benjamin"`).
          # Without provides, aspectContentType handles the merge, but the
          # wrapper must still be invocable like the providerType path.
          singleFn = builtins.length flatDefs == 1 && lib.isFunction (builtins.head flatDefs).value;
          # Synthetic ._ for nested aspects — same semantics as root aspects.
          # Forward provides children onto the wrapper so
          # aspect.child.monitoring resolves to aspect.child.provides.monitoring,
          # matching mergeWithAspectMeta behavior for root aspects — including
          # the rule that a name the wrapper defines itself keeps its own value
          # and stays classified.
          # `_` is the write alias for `provides`. aspectSubmodule wires it with
          # mkAliasOptionModule, but a nested key never reaches that submodule —
          # `_` is structural, so an alias write would otherwise arrive here as
          # a plain key of its own. foldAt already folded
          # every `_` write into `provides` on flatDefs above, so `merged` never
          # carries a `_` key for genuine writes and `merged.provides` alone is
          # the complete source, at every depth.
          provider = (typeCfg.chain or typeCfg.origin) ++ [ keyName ];
          annotatedMerged = annotateChildren provider merged;
          # Root aspects publish `provides` and `_` as one value — provides-
          # children plus the all-children functor (mergeWithAspectMeta's
          # syntheticProvides). finishAt matches that so the two spellings are
          # interchangeable for reading as well as writing, at any depth.
          # An alias (a declared or nested aspect assigned here) is flattened into
          # its own definitions above, so its name reads as written here; it keeps
          # the aliased aspect's name instead of being checked against this key.
          isAlias = builtins.any (
            d: builtins.isAttrs d.value && (d.value ? __aspectChain || d.value ? __functor)
          ) defs;
        in
        finishAt provider annotatedMerged
        // lib.optionalAttrs isAlias { name = merged.name or keyName; }
        // {
          __contentValues = flatDefs;
        }
        // lib.optionalAttrs singleFn {
          __functor = _self: (builtins.head flatDefs).value;
        };
    };

  # Unified freeform type for aspect submodules.
  # Dispatches per-key: registered class keys get aspectContentType
  # (provenance wrapper), everything else also gets aspectContentType for now.
  # After provides removal, the else branch switches to providerType so that
  # nested aspects at the freeform level get proper aspect shapes.
  # Registry lookup uses `den.classes or {}` which is populated by battery
  # modules and aspect-schema.nix — no circular dependency because declared
  # option access doesn't trigger freeform merge.
  aspectKeyType =
    typeCfg:
    let
      contentType = aspectContentType typeCfg;
      inherit (den.lib.aspects.fx.keyClassification) isStructuralKey;
    in
    lib.types.mkOptionType {
      name = "aspectKey";
      description = "class module or nested aspect (dispatch by registry)";
      check = _: true;
      # Reserved/structural keys are metadata, not aspect content: pass their
      # value through untouched (last def wins) so consumers read it back as
      # declared. Without this, the content wrapper mangles the value into a
      # __contentValues/__aspectChain shape even though the pipeline ignores the
      # key for dispatch. Everything else gets the provenance/content wrapper.
      merge =
        loc: defs:
        if isStructuralKey (lib.last loc) then (lib.last defs).value else contentType.merge loc defs;
    };

  # A strict aspect still takes the keys the pipeline routes: structural keys,
  # registered classes and quirks, and refuses anything else. The registries are
  # read at merge time: they are derived from aspect values, so reading them
  # while declaring options would be a cycle.
  strictAspectKeyType =
    keyType:
    keyType
    // {
      merge =
        loc: defs:
        let
          key = lib.last loc;
        in
        if isStructuralKey key || (den.classes or { }) ? ${key} || (den.quirks or { }) ? ${key} then
          keyType.merge loc defs
        else
          throw (
            "STRICT MODE: \"${key}\" is not declared on aspect (instance at ${lib.showOption (lib.init loc)}, defined in ${
              lib.concatMapStringsSep ", " (d: d.file) defs
            })."
            + "\nFix: register it in den.classes or den.quirks, or declare den.schema.aspect.options.${key} = mkOption { ... };"
          );
    };

  # Aspect meta submodule type: handleWith, provider, collisionPolicy.
  metaType =
    typeCfg: config:
    lib.types.submodule {
      freeformType = lib.types.lazyAttrsOf lib.types.unspecified;
      config.self = config;
      options.handleWith = lib.mkOption {
        description = "Resolution handlers for this aspect's subtree";
        type = lib.types.nullOr (
          lib.types.mkOptionType {
            name = "handlerValue";
            description = "handler record or list of handler records";
            check = v: builtins.isAttrs v || builtins.isList v;
            merge = _: defs: (lib.last defs).value;
          }
        );
        default = null;
      };
      options.aspect-chain = lib.mkOption {
        internal = true;
        visible = false;
        description = "Provider path tracking aspect provenance";
        # NOT listOf: that type accumulates, and a node has exactly one
        # position. Two files defining one aspect path each inject the same
        # chain (providerType.merge, wrapperToAspect), and concatenating them
        # yields ["a" "a"] — a chain every descendant then inherits. Agreeing
        # definitions collapse; genuinely different ones are an ambiguity den
        # cannot resolve, so it says so rather than picking one.
        #
        # null means "no chain set" — distinct from [ ] ("root, chain is
        # empty"). Without this distinction a root aspect and an inline
        # literal both defaulted to [ ] and were indistinguishable. There is
        # no default here: a declared aspect must set its own chain
        # (aspectMeta's mkDefault) rather than inherit one, so the value
        # travels with the aspect through re-inclusion instead of being
        # re-derived at whatever site last merged it.
        type = lib.types.mkOptionType {
          name = "aspectChain";
          description = "aspect provenance chain";
          check = v: v == null || (builtins.isList v && builtins.all builtins.isString v);
          merge =
            loc: defs:
            let
              distinct = lib.unique (map (d: d.value) defs);
              render = c: if c == null then "null" else "[${lib.concatStringsSep " " c}]";
            in
            if distinct == [ ] then
              null
            else if builtins.length distinct == 1 then
              builtins.head distinct
            else
              throw "den: conflicting provenance for ${locName loc}: ${
                lib.concatMapStringsSep " vs " render distinct
              }";
        };
        default = null;
      };
      options.collisionPolicy = lib.mkOption {
        description = "Collision policy for flat-form class module arg/module-system arg overlap.";
        type = lib.types.nullOr (
          lib.types.enum [
            "error"
            "class-wins"
            "den-wins"
          ]
        );
        default = null;
      };
    };

  aspectSubmodule =
    typeCfg:
    lib.types.submodule (
      { name, config, ... }:
      let
        # The chain this aspect's children hang off. `meta.aspect-chain` defaults to
        # `typeCfg.chain or typeCfg.origin`, but providerType.merge overrides it when it
        # re-types an included nested aspect (wrapperToAspect injects the chain
        # from __aspectChain). Reading the static typeCfg there truncates the chain
        # to the aspect's own name, so `alpha/tools` and `beta/tools` both hand
        # their children the prefix ["tools"] and the children collide.
        #
        # meta.aspect-chain can be null here (an inline includes literal that
        # never had its own chain filled in). Naming this aspect's own
        # descendants is a separate, computational concern from the chain
        # value itself, so null falls back to [ ] purely for that purpose —
        # this is not a place that reads absence as root.
        ownChain = if config.meta.aspect-chain == null then [ ] else config.meta.aspect-chain;
        childProviderPrefix = ownChain ++ [ config.name ];
        strict = den ? schema && den.schema ? aspect && den.schema.aspect.isStrict;
        keyType = aspectKeyType (
          typeCfg
          // {
            chain = childProviderPrefix;
          }
        );
      in
      {
        freeformType = lib.types.lazyAttrsOf (if strict then strictAspectKeyType keyType else keyType);
        imports = [
          (lib.mkAliasOptionModule [ "_" ] [ "provides" ])
          (den.schema.aspect or { })
        ]
        ++ den.lib.schema.strictCompatModules strict;
        options = {
          name = lib.mkOption {
            description = "Aspect name";
            default = name;
            type = lib.types.str;
          };
          description = lib.mkOption {
            description = "Aspect description";
            default = "Aspect ${name}";
            type = lib.types.str;
          };
          meta = lib.mkOption {
            description = "Aspect attached meta data";
            type = metaType typeCfg config;
            default = { };
          };
          policies = lib.mkOption {
            description = "Named policy functions — activated by placing in includes.";
            type = policyRegistryType;
            default = { };
          };
          includes = lib.mkOption {
            description = "Providers to ask aspects from";
            # chain explicitly null (not omitted): `or origin` only falls
            # back on a genuinely MISSING key, so a present-but-null chain
            # still yields null through aspectMeta's default. That is what
            # makes an inline includes literal's chain read as "unknown"
            # rather than silently defaulting to the container's origin.
            type = lib.types.listOf (providerType (typeCfg // { chain = null; }));
            default = [ ];
          };
          excludes = lib.mkOption {
            description = "Aspects or policies to exclude from this subtree; on a host's own aspect, from all of the host's content";
            type = lib.types.listOf (providerType (typeCfg // { chain = null; }));
            default = [ ];
          };
          admits = lib.mkOption {
            description = "What this entity admits as a receiver: deliveries from the denied origins are withheld; under `default = \"deny\"` only den's channels and the allowed origins land (#694).";
            type = lib.types.submodule {
              options = {
                default = lib.mkOption {
                  type = lib.types.nullOr (
                    lib.types.enum [
                      "allow"
                      "deny"
                    ]
                  );
                  default = null;
                };
                allow = lib.mkOption {
                  type = lib.types.listOf lib.types.raw;
                  default = [ ];
                };
                deny = lib.mkOption {
                  type = lib.types.listOf lib.types.raw;
                  default = [ ];
                };
              };
            };
            default = { };
          };
          policyEnforcement = lib.mkOption {
            description = "Who may exclude the policies this entity registers (#694): \"strict\" (only their registrants), \"per-policy\" (each policy's own setting), or \"lenient\" (any relatum).";
            type = lib.types.nullOr (
              lib.types.enum [
                "strict"
                "per-policy"
                "lenient"
              ]
            );
            default = null;
          };
          provides = lib.mkOption {
            description = "Providers of aspect for other aspects";
            default = { };
            type = lib.types.submodule {
              freeformType = lib.types.lazyAttrsOf (
                providerType (
                  typeCfg
                  // {
                    chain = childProviderPrefix;
                  }
                )
              );
            };
          };
          classes = lib.mkOption {
            description = "Class schemas declared by this aspect, merged into den.classes.";
            type = lib.types.lazyAttrsOf lib.types.raw;
            default = { };
          };
        };
      }
    );

  # Coerce non-module functions to { includes = [fn]; } at the aspects level.
  # This is how { host, ... }: { nixos = ...; } becomes a proper aspect
  # with the function as a parametric include for the fx pipeline.
  coercedProviderType =
    typeCfg:
    let
      pt = providerType typeCfg;
    in
    lib.types.coercedTo (lib.types.addCheck lib.types.raw (
      v: builtins.isFunction v && !isSubmoduleFn v && lib.functionArgs v != { }
    )) (fn: { includes = [ (ownBody fn) ]; }) pt;

  aspectsType =
    typeCfg:
    lib.types.submodule { freeformType = lib.types.lazyAttrsOf (coercedProviderType typeCfg); };

in
{
  inherit
    aspectsType
    aspectType
    aspectContentType
    aspectKeyType
    providerType
    isParametricWrapper
    isParametricContent
    isSubmoduleFn
    isMeaningfulName
    isSyntheticName
    ;
}
