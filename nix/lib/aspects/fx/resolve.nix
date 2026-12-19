# Post-pipeline assembly: provides → routes → instantiates → output.
# Transforms raw pipeline state into final { imports = [...]; }.
{
  lib,
  den,
  ...
}:
let
  inherit (import ./wrap-classes.nix { inherit lib den; }) wrapCollectedClasses;
  inherit (import ./assemble-pipes.nix { inherit lib den; }) assemblePipes;
  inherit (import ./spawn-node.nix { inherit lib den; }) mkSpawnNode;
  inherit (import ./edge-trace.nix { inherit lib den; })
    extractTopLevelEdges
    sortEdges
    ;
  inherit (import ./scope-walk.nix { inherit lib; }) subtreeScopes dedupByKey ownEntityMap;

  # The resolved root's own entity: the record its kind names in the ctx.
  rootIdHashOf =
    self: ctx:
    let
      kind = self.__entityKind or null;
    in
    if kind == null then null else (ctx.${kind} or { }).id_hash or null;
  inherit (import ./edges/pi.nix { inherit lib; }) mkStaticPi;
  inherit (import ./edges/instantiate-edges.nix { inherit lib den; }) mkInstantiateEdges;
  inherit (import ./edges/edge.nix { inherit lib; }) scopeName edgeSortKey;
  inherit (import ./edges/materialize-unified.nix { inherit lib den; }) materializeUnified;
  instantiateEdges = import ./edges/instantiate.nix { inherit lib; };
  handlers = den.lib.aspects.fx.handlers;

  # Check if `ancestor` is an ancestor of `descendant` in the scopeParent tree.
  isAncestorOf =
    scopeParent: ancestor: descendant:
    let
      parent = scopeParent.${descendant} or null;
    in
    if parent == null || parent == descendant then
      false
    else
      parent == ancestor || isAncestorOf scopeParent ancestor parent;

  # The user-host-content migration (#694), until den.lib.migrations
  # removalDate. While the transition defaults are on, a host warns once,
  # listing the host-class content that reaches it only through them: what its
  # nested entities' aspects write, which the end state leaves with them. Past
  # the acknowledgement, or with the defaults off, that content is inert by
  # design and nothing is reported.
  checkLost =
    hostName: class: lost0: modules:
    let
      # An import-tree root's identity keeps its store hash; readers don't.
      lost = map (
        e:
        e // lib.optionalAttrs (e.aspect != null) { aspect = den.lib.argsName.withoutStoreHash e.aspect; }
      ) lost0;
    in
    if !den.lib.migrations.transitionActive || lost == [ ] then
      modules
    else
      lib.warn
        (
          "den: ${hostName} receives ${class} content only through den's transition default, which ends ${den.lib.migrations.removalDate}:\n"
          + lib.concatMapStringsSep "\n" (
            e:
            "  - from ${e.entity} (${
                if e.aspect == null then "unidentified content, scope ${e.scope}" else e.aspect
              })"
          ) lost
          + "\nIf the host should have it, include the aspect on the host or add the battery explicitly: `den.schema.host.includes = [ den.batteries.user-aspects ];` for a user's own content, `den.schema.host.includes = [ den.batteries.mutual-provider ];` for `provides.to-hosts`. If it's meant to stay with the user, set `den.migrations.user-host-content.acknowledged = true;` to adopt the new behaviour now. See https://github.com/denful/den/discussions/750."
        )
        # The same list, readable from the host's config (`_module.args`), so a
        # cell can pin what the warning lists; it sets no option.
        (modules ++ [ { _module.args.denTransitionDefaultLost = lost; } ]);

  # Phase 1: Wrap collected class imports per-scope.
  # Deduplicates modules with identical keys across scopes: when a shared
  # aspect is included by both host and user, it emits class modules in
  # both scopes.  The NixOS module system would eventually dedup by key,
  # but keeping duplicates wastes evaluation and can amplify lib.warn noise.
  wrapPerScope =
    ctx: scopeContexts: scopedClassImportsRaw:
    let
      wrappedPerScope = lib.mapAttrs (
        scopeId: scopeClasses: wrapCollectedClasses (scopeContexts.${scopeId} or ctx) scopeClasses
      ) scopedClassImportsRaw;
      # Per class, concatenate every scope's modules (scope attr-name order)
      # and dedup by key first-occurrence-wins. Equivalent to the old per-class
      # cross-scope seenKeys fold; null-keyed (anon) modules are never deduped.
      scopeData = builtins.attrValues wrappedPerScope;
      allClasses = lib.unique (builtins.concatMap builtins.attrNames scopeData);
      merged = lib.genAttrs allClasses (
        cls: dedupByKey (m: m.key or null) (builtins.concatMap (sd: sd.${cls} or [ ]) scopeData)
      );
    in
    {
      classImports = merged;
      perScope = wrappedPerScope;
    };

  # Materialize the deferred node spawns (policy.spawn) ONCE over RAW parent
  # state — shared by both the pre-assembly quirk surfacing (importsForPipes,
  # below) and mkDrained's class-content fold. `spawnNode` reads only
  # `parentState` (raw contexts/imports/parent/kind/effects/routes) and runs its
  # internal assembly with hostConfigs=null, so this binding never touches the
  # augmented/hostConfigs maps and is invariant across mkDrained's
  # `augmentedContexts` param. Per requesting scope it carries the resolved
  # `classes` and the per-class spawn return ({ imports; edges; quirkEmits }).
  # Shared by the full resolve and the static fxResolveImports (#742).
  materializeSpawns =
    {
      allHomeNodes,
      scopeContexts,
      scopeEntityKind,
      scopeParent,
      scopedClassImportsRaw,
      spawnNode,
    }:
    let
      homeNodeSpawns = builtins.foldl' (
        acc: scopeId:
        let
          sctx = scopeContexts.${scopeId} or { };
          ownKind = scopeEntityKind.${scopeId} or null;
          ownRecord = if ownKind == null then null else sctx.${ownKind} or null;
          from = scopeParent.${scopeId} or null;
          parentKind = if from == null then null else scopeEntityKind.${from} or null;
          parentRecord =
            if parentKind == null then null else (scopeContexts.${from} or { }).${parentKind} or null;
          specs = allHomeNodes.${scopeId};
          defaultClasses = if ownRecord == null then [ ] else ownRecord.classes or [ ];
          classes = lib.unique (
            lib.concatMap (s: if s.classes != null then s.classes else defaultClasses) specs
          );
        in
        if parentRecord == null || ownRecord == null then
          acc
        else
          acc
          // {
            ${scopeId} = {
              inherit classes;
              spawned = lib.genAttrs classes (
                cls:
                spawnNode {
                  inherit from;
                  class = cls;
                  aspect = parentRecord.aspect;
                  bindings = {
                    ${ownKind} = ownRecord;
                  };
                  # The requesting scope's OWN raw imports — spawnNode surfaces its
                  # quirk emits DOWN into the projected consumer (dual of the
                  # `quirkEmits` surfacing UP into importsForPipes below), so a
                  # user's directly-included quirk reaches its host-aspects-projected
                  # homeManager consumer.
                  requestingImports = scopedClassImportsRaw.${scopeId} or { };
                }
              );
            };
          }
      ) { } (builtins.attrNames allHomeNodes);

      # THE FIX: a projected aspect is processed in BOTH the requesting scope and
      # its spawned node, so its non-host-bound quirk emits must also materialize at
      # the requesting scope — else a pipe policy there (broadcast/collect/expose/
      # local) reads `[]`, because every pipe reader takes the source straight from
      # the imports map and pipe assembly (assemblePipes) runs PRE-drain while the
      # spawn materializes post-drain. Surface the spawn roots' `quirkEmits` into a
      # SEPARATE map layered over the raw imports. It must NOT mutate
      # `scopedClassImportsRaw` itself: `parentState` reads that raw map, so folding
      # the quirk there would make the spawn's own internal assembly re-read it (a
      # cycle + internal double-count). The spawn root is absent from the pre-drain
      # scope universe, so the quirk lands EXACTLY ONCE at the requesting scope —
      # as if that scope had included the aspect directly.
      importsForPipes = builtins.foldl' (
        acc: scopeId:
        let
          inherit (homeNodeSpawns.${scopeId}) classes spawned;
          quirkNames = lib.unique (
            lib.concatMap (cls: lib.attrNames (spawned.${cls}.quirkEmits or { })) classes
          );
          base = acc.${scopeId} or { };
          # A quirk key is classified class-agnostically, so EVERY class's spawn
          # walk yields the identical emit set — surface it from the FIRST class
          # that carries it, NOT concatMap'd across classes (which would land the
          # same emit once per spawned class, a multi-class double-count).
          quirkEmitFor =
            qn:
            let
              firstCls = lib.findFirst (
                cls: ((spawned.${cls}.quirkEmits or { }).${qn} or [ ]) != [ ]
              ) null classes;
            in
            lib.optionals (firstCls != null) ((spawned.${firstCls}.quirkEmits or { }).${qn} or [ ]);
        in
        if quirkNames == [ ] then
          acc
        else
          acc
          // {
            ${scopeId} = base // lib.genAttrs quirkNames (qn: (base.${qn} or [ ]) ++ quirkEmitFor qn);
          }
      ) scopedClassImportsRaw (builtins.attrNames homeNodeSpawns);
    in
    {
      inherit homeNodeSpawns importsForPipes;
    };

  # The spawned class imports folded into each requesting scope's buckets.
  withSpawnImports =
    homeNodeSpawns: classImports:
    builtins.foldl' (
      acc: scopeId:
      let
        inherit (homeNodeSpawns.${scopeId}) classes spawned;
      in
      acc
      // {
        ${scopeId} =
          (acc.${scopeId} or { })
          // lib.genAttrs classes (cls: ((acc.${scopeId} or { }).${cls} or [ ]) ++ spawned.${cls}.imports);
      }
    ) classImports (builtins.attrNames homeNodeSpawns);

  # Phase 2 (policy.provide) and phase 3 (routes) are both edge constructors now,
  # interleaved by ONE ordered-dispatch fold (edges/materialize-unified.nix
  # materializeUnified) — there is no standalone phase2/phase3 fold in this file.

  # Phase 4: Apply entity instantiation.
  # Resolve the entity scope an instantiate spec targets.
  #
  # register-instantiate records sourceScopeId = currentScope (the parent, e.g.
  # flake-system); the entity's OWN scope is a CHILD created by resolve.to during
  # the same policy fire (push-scope, see modules/policies/flake.nix). push-scope
  # records that child scope keyed by (parentScope, id_hash) in scopeByEntity.
  # Since the resolve.to and the instantiate effect share the same parent scope
  # and carry the same entity record (hence id_hash), the spec looks its scope up
  # DIRECTLY — no name-infix reconstruction. The (parent, id_hash) key handles
  # multi-system same-name entities: a host's id_hash is context-free (kind+name),
  # so two `ben` hosts on different systems share an id_hash but have distinct
  # parent (system=…) scopes, keeping their links distinct.
  #
  # T rule (single-child fallback, spec §3d): a spec WITHOUT a recorded entity
  # scope (no id_hash, or no link — e.g. a non-entity collect-perSystem spec)
  # targets its source scope's root. The caller falls through to sourceScopeId.
  entityScopeFor =
    scopeByEntity: spec:
    let
      sid = spec.sourceScopeId or null;
      idHash = spec.id_hash or null;
    in
    if spec ? walkedScopeId then
      spec.walkedScopeId
    else if sid != null && idHash != null then
      scopeByEntity."${sid}\n${idHash}" or null
    else
      null;

  # The per-host subtree extraction that produced the complete module set for a
  # host (host-scope + user-scope + route-delivered modules, key-deduped) now
  # routes through the edge materializer's merge mode (edges/materialize.nix
  # assembleSubtree) — the default-fold port. See mkInstantiateArgs.

  # The per-host PROJECTION: from the instantiate-arg bundle + a spec, derive the
  # host subtree's scope universe, isolation-aware contexts, the per-host phase
  # fold (phase3 carries perScope + classImports), and the subtree provides/routes.
  # Factored out so BOTH mkInstantiateArgs (module assembly, unchanged behavior)
  # AND the unifiedEdges edge collector (mkInstantiateEdges projection inputs)
  # consume the SAME projection — they can never diverge on the host subtree.
  # Returns null when the spec has no resolvable host scope (T-rule single-child
  # fallback / non-entity spec).
  perHostProjection =
    {
      augmentedScopeContexts,
      scopedClassImportsRaw,
      scopedProvides,
      scopedRoutes,
      scopeParent,
      scopeByEntity ? { },
      scopeEntityClass ? (_: { }),
      scopeIsolated ? { },
      spawnNodeFn,
      ctx,
    }:
    spec:
    let
      allScopeIds = builtins.attrNames augmentedScopeContexts;
      hostClass = spec.class or "nixos";
      rawHostScopeId = entityScopeFor scopeByEntity spec;
      hostScopeId = if rawHostScopeId != null then rawHostScopeId else spec.sourceScopeId;
      # (a′) An instantiate with no entity on its source's ancestor-or-self
      # chain (a flake-level aggregate over entities below it) collects across
      # them, as flake routes do; any other is bounded at its own entity.
      entityScopes = lib.genAttrs (builtins.attrValues scopeByEntity) (_: true);
      chainHasEntity =
        sid:
        sid != null
        && (
          entityScopes ? ${sid}
          || (
            let
              p = scopeParent.${sid} or null;
            in
            p != null && p != sid && chainHasEntity p
          )
        );
      unbounded = rawHostScopeId == null && !(chainHasEntity spec.sourceScopeId);
    in
    if hostScopeId == null then
      null
    else
      let
        # Isolation-BLIND collect: the per-host re-walk collects
        # sub-phases over the blind set, then extractSubtreeModules extracts
        # over the isolation-AWARE set below. Pass `isolated = {}` explicitly
        # — defaulting it would collapse this deliberate blind/aware split.
        subtreeScopeIds = subtreeScopes {
          inherit scopeParent allScopeIds;
          isolated = { };
          root = hostScopeId;
        };
        subtreeSet = lib.genAttrs subtreeScopeIds (_: true);
        isInSubtree = sid: subtreeSet ? ${sid};
        isAncestor =
          sid:
          let
            parent = scopeParent.${hostScopeId} or null;
          in
          sid == parent || (parent != null && parent != hostScopeId && isAncestorOf scopeParent sid parent);
        isRelevant = sid: isInSubtree sid || isAncestor sid;
        relevantScopeIds = builtins.filter isRelevant allScopeIds;
        scopeEntityClassMap = scopeEntityClass null;
        subtreeContexts = lib.genAttrs subtreeScopeIds (
          sid:
          let
            base = augmentedScopeContexts.${sid};
            entityCls = scopeEntityClassMap.${sid} or null;
          in
          if !(base ? class) && entityCls != null then
            base // { class = entityCls; }
          else if !(base ? class) then
            base // { class = hostClass; }
          else
            base
        );
        subtreeClassImports = lib.genAttrs subtreeScopeIds (sid: scopedClassImportsRaw.${sid} or { });
        subtreeProvides = lib.filterAttrs (sid: _: isRelevant sid) scopedProvides;
        subtreeRoutes = lib.filterAttrs (sid: _: isRelevant sid) scopedRoutes;
        relevantContexts = lib.genAttrs relevantScopeIds (sid: augmentedScopeContexts.${sid});
        subtreePhase1 = wrapPerScope ctx subtreeContexts subtreeClassImports;
      in
      {
        inherit
          hostScopeId
          hostClass
          unbounded
          subtreeScopeIds
          subtreeContexts
          subtreeProvides
          subtreeRoutes
          relevantContexts
          ;
        # The materializeUnified SEED (phase-1 wrap). Both consumers
        # (mkInstantiateArgs module assembly + perHostEdgesFor edge collection)
        # fold it through materializeUnified — module delivery AND the edge
        # collector's content source now flow through the SAME engine, so there is
        # no separate phase2∘phase3 fold to diverge from.
        seed = subtreePhase1;
      };

  # The per-host delivery: the host subtree's projection folded through
  # materializeUnified, as nixosConfigurations is built from it. null when the
  # spec has no resolvable host scope. Shared by the module assembly and the
  # fleet landing index, which read one thunk per host.
  perHostMaterialized =
    argBundle@{
      scopeEntityKind ? { },
      ownEntityOf,
      provenanceLocs,
      spawnNodeFn,
      ctx,
      scopeParent,
      scopeIsolated ? { },
      ...
    }:
    spec:
    let
      projBundle = builtins.removeAttrs argBundle [
        "scopeEntityKind"
        "ownEntityOf"
        "provenanceLocs"
        "materializedFor"
      ];
      proj = perHostProjection projBundle spec;
    in
    if proj == null then
      null
    else
      let
        inherit (proj)
          hostScopeId
          subtreeProvides
          subtreeRoutes
          relevantContexts
          seed
          ;
        # The Π's scopeContexts MUST be relevantContexts (NOT subtreeContexts):
        # materializeUnified's complex-forward path reads pi.scopeContexts for
        # source resolution.
        pi =
          (mkStaticPi {
            rootScopeId = hostScopeId;
            scopeContexts = relevantContexts;
            inherit scopeParent scopeIsolated;
            isolationMode = "aware";
          })
          // {
            inherit scopeEntityKind ownEntityOf provenanceLocs;
          }
          // lib.optionalAttrs proj.unbounded { unboundedCollect = true; };
      in
      {
        inherit proj;
        # A host checks its own typed attribute values when its delivery is read,
        # whether or not anything reads them; listing their keys forces each check.
        materialized =
          builtins.seq
            (lib.foldl' (
              acc: sid:
              builtins.seq (builtins.attrNames (proj.subtreeContexts.${sid}.__pipeConfigThunks or { })) acc
            ) null proj.subtreeScopeIds)
            materializeUnified
            {
              inherit pi ctx;
              seed = seed;
              scopedProvides = subtreeProvides;
              scopedRoutes = subtreeRoutes;
              spawnNode = spawnNodeFn;
              inherit (handlers) buildForwardAspect;
            }
            { doFinalMerge = true; };
      };

  # Shared by the instantiation and the fleet delivery index so the two can't drift.
  deliveredModulesOf =
    spec: pm:
    if pm == null then
      null
    else
      let
        inherit (pm) proj materialized;
        inherit (proj) hostScopeId hostClass;
        hostModules =
          if proj.unbounded then
            materialized.${hostClass} or [ ]
          else
            checkLost (spec.name or hostScopeId) hostClass (materialized.__lostAt hostClass) (
              materialized.${hostClass} or [ ]
            );
      in
      if hostModules == [ ] then null else hostModules;

  # Build instantiateArgs for a spec without calling spec.instantiate.
  # Factored out so both applyInstantiates and hostConfigs can reuse it.
  mkInstantiateArgs =
    argBundle@{
      materializedFor ? null,
      ...
    }:
    spec:
    let
      pm = if materializedFor != null then materializedFor spec else perHostMaterialized argBundle spec;
      preWalkedModules = deliveredModulesOf spec pm;
      # Not the public mainModule: under an ancestor kind it reads this delivery.
      modules =
        if preWalkedModules != null then
          preWalkedModules
        else if spec ? __rootedModule then
          [ spec.__rootedModule ]
        else
          lib.optional (spec ? mainModule) spec.mainModule;
    in
    if spec ? pkgs then
      {
        inherit (spec) pkgs;
        inherit modules;
      }
    else
      {
        inherit modules;
      }
      // lib.optionalAttrs (spec ? system) {
        modules = modules ++ [
          { nixpkgs.hostPlatform = lib.mkDefault spec.system; }
        ];
      };

  # Phase 4: Apply entity instantiation.
  # When hosts were walked in the flake pipeline (via resolve.to "host"),
  # re-run assembly phases per host subtree with the host as rootScopeId.
  # This produces correct routing (identical to per-host fxResolve) while
  # reusing the walk's scope data — including sibling visibility for pipe.collect.
  #
  # Lazy: spec.instantiate is NOT called eagerly. Each output leaf is a thunk
  # that calls spec.instantiate only when accessed (e.g., when someone reads
  # config.flake.nixosConfigurations.cortex). This avoids evaluating all hosts
  # when only one is needed.
  applyInstantiates =
    {
      scopedInstantiates,
      augmentedScopeContexts,
      scopedClassImportsRaw,
      scopedProvides,
      scopedRoutes,
      scopeParent,
      scopeByEntity ? { },
      scopeEntityClass ? (_: { }),
      scopeEntityKind ? { },
      scopeIsolated ? { },
      ownEntityOf,
      provenanceLocs,
      spawnNodeFn,
      ctx,
      materializedFor ? null,
    }:
    classImports:
    let
      mkArgs = mkInstantiateArgs {
        inherit
          materializedFor
          augmentedScopeContexts
          scopedClassImportsRaw
          scopedProvides
          scopedRoutes
          scopeParent
          scopeByEntity
          scopeEntityClass
          scopeEntityKind
          scopeIsolated
          ownEntityOf
          provenanceLocs
          spawnNodeFn
          ctx
          ;
      };

      allInstantiates = lib.concatLists (lib.attrValues scopedInstantiates);

      # Flake-output T-arm edge construction (spec §2: T = a flake-output path).
      # The descriptors + @system disambiguation are the T-arm-LOCAL rules, shared
      # with the read-only oracle (edge-trace.nix) via edges/instantiate.nix so
      # production and oracle agree on the @system rule (spec §3a). Both touch
      # path + system metadata only — never spec.instantiate (laziness-safe).
      disambiguated = instantiateEdges.disambiguate (instantiateEdges.specDescriptors allInstantiates);

      # Build lazy output tree.  Each leaf calls spec.instantiate on first access.
      instantiateConfigs = map (
        entry: lib.setAttrByPath entry.path (entry.spec.instantiate (mkArgs entry.spec))
      ) disambiguated;
    in
    classImports
    // {
      flake =
        (classImports.flake or [ ])
        ++ lib.optional (instantiateConfigs != [ ]) {
          config = builtins.foldl' lib.recursiveUpdate { } instantiateConfigs;
        };
    };

  # Full resolution: run pipeline, then assemble output through all phases.
  # Shared body — returns both `imports` and the per-scope path set so a single
  # fx.handle backs `resolve` and `resolveWithPaths` (no second pipeline run).
  fxResolveFull =
    mkPipeline:
    {
      class,
      self,
      ctx,
    }:
    let
      result = mkPipeline { inherit class; } { inherit self ctx; };
      scopeContexts = result.state.scopeContexts null;

      scopedClassImportsRaw = result.state.scopedClassImports null;
      scopeParent = result.state.scopeParent null;
      scopedProvides = result.state.scopedProvides null;
      scopedRoutes = result.state.scopedRoutes null;
      # Kind-level isolation marks {scopeId→true}; route collection and subtree
      # extraction skip isolated descendants (the collection root is exempt).
      scopeIsolated = (result.state.scopeIsolated or (_: { })) null;
      # Spec→scope link recorded at scope creation (push-scope), keyed by
      # (parentScope, id_hash). The instantiate spec's scope is resolved through
      # it directly (no name-infix reconstruction); both instantiate call sites
      # (phase4 + the B′ hostConfigs build) use the link.
      scopeByEntity = (result.state.scopeByEntity or (_: { })) null;
      ownEntityOf = ownEntityMap {
        inherit scopeByEntity;
        rootScopeId = result.state.rootScopeId;
        rootIdHash = rootIdHashOf self ctx;
      };
      provenanceLocs = (import ./handlers/provenance.nix { inherit lib; }).locsOf result.state;

      # Scan raw pipe values for config-dependent thunks. If none exist, hostConfigs
      # stays null and assemblePipes skips cross-host instantiation entirely.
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
      hasAnyConfigThunk =
        let
          # Values may be lists of entries, raw functions, or pipe entry
          # records ({ __isPipeEntry; module = <fn>; ... }).
          checkVal =
            v:
            if builtins.isList v then
              builtins.any checkVal v
            else if builtins.isAttrs v && v ? module then
              isConfigDependent (v.ctx or { }) v.module
            else
              # Bare-function fallback (no ctx): treats any non-`lib` arg as
              # config-dependent. Only gates whether hostConfigs is built (a
              # conservative over-trigger is perf-only, never a correctness change).
              isConfigDependent { } v;
        in
        builtins.any (scopeImports: builtins.any checkVal (lib.attrValues scopeImports)) (
          lib.attrValues scopedClassImportsRaw
        );

      # Pipe-data-free configs for cross-scope config-dependent thunk
      # resolution. Despite the name, this is every instantiated entity with an
      # output (NixOS or darwin host, standalone home, any custom kind), keyed by
      # its scope id; a nested scope reads its config at its class's parentPath
      # under the nearest one (assemble-pipes producerConfigs).
      # Only computed when config-dependent thunks actually exist
      # in the pipe data.  When null, resolveThunks still resolves
      # pipeline-parametric emits, but config-dependent collected emits are
      # deferred (resolveEntry returns them unchanged).
      # Scopes that own a config: those instantiated with an output, by an entity
      # or by a policy's `instantiate` (e.g. a cluster). Their descendants read
      # theirs; every other scope has no config for a quirk value to read.
      ownedScopes = lib.concatLists (
        lib.mapAttrsToList (
          emitSid: specs:
          lib.concatMap (
            spec:
            let
              hasOutput = (spec.intoAttr or [ ]) != [ ];
              entitySid = entityScopeFor scopeByEntity spec;
            in
            # An entity's own scope; a policy's instantiate that names no
            # entity (e.g. a cluster's nixidy env) owns the scope that emitted it.
            lib.optional hasOutput (if entitySid != null then entitySid else emitSid)
          ) specs
        ) (result.state.scopedInstantiates null)
      );

      hostConfigs =
        if !hasAnyConfigThunk then
          null
        else
          let
            allInstantiates = lib.concatLists (lib.attrValues (result.state.scopedInstantiates null));
            specsByHost = builtins.listToAttrs (
              lib.concatMap (
                spec:
                let
                  hasOutput = (spec.intoAttr or [ ]) != [ ];
                  hostScopeId = if hasOutput then entityScopeFor scopeByEntity spec else null;
                in
                if hostScopeId == null then
                  [ ]
                else
                  [
                    {
                      name = hostScopeId;
                      value = spec;
                    }
                  ]
              ) allInstantiates
            );
            mkArgs = mkInstantiateArgs {
              # §A #8/#2/#7 fix (option b): B′ builds peer configs over the
              # hostConfigs-NULL ASSEMBLED contexts (pipe values resolved), not
              # raw scopeContexts. B′'s raw-context use was cycle-forced
              # (assemblePipes-with-hostConfigs needs hostConfigs);
              # but the hostConfigs-NULL pass is cycle-free and resolves every
              # pipeline-parametric pipe value. A pipe-CONSUMING peer aspect (one
              # that reads a quirk value via context, e.g. `{ feat, ... }`) thus
              # gets its pipe value injected — pre-fix the raw context left `feat`
              # unbound and the peer config threw `feat missing` instead of
              # matching its real instantiate output (variant B). Witnessed by
              # deadbugs/bprime-basedrain-crosshost.
              augmentedScopeContexts = augmentedScopeContextsNoCfg;
              # …and over the matching DRAINED import map (deferred includes whose
              # pipeline-parametric pipe-args are now resolved). Pre-fix this was
              # raw scopedClassImportsRaw — the §A #2/#7 baseDrain carry-over.
              scopedClassImportsRaw = drainedForHostConfigs;
              inherit
                scopedProvides
                scopedRoutes
                scopeParent
                scopeByEntity
                ;
              scopeEntityClass = result.state.scopeEntityClass or (_: { });
              inherit
                scopeIsolated
                scopeEntityKind
                ownEntityOf
                provenanceLocs
                ;
              # Without entity configs: building them must not read them (a
              # host's config holds its spawned nodes, which would read the
              # others' configs, and back).
              spawnNodeFn = spawnNodeNoCfg;
              inherit ctx;
            };
          in
          lib.mapAttrs (_: spec: (spec.instantiate (mkArgs spec)).config) specsByHost;

      # Assemble pipe data into scope contexts before wrapping.
      # Local config thunks are marked for deferred resolution inside evalModules.
      # Cross-host config thunks (from pipe.collect) are resolved using hostConfigs.
      # A directly resolved entity root is never pushed as a scope, so its kind
      # comes from the root (as the static resolve seeds it).
      scopeEntityKind =
        lib.optionalAttrs (self ? __entityKind) { ${result.state.rootScopeId} = self.__entityKind; }
        // (result.state.scopeEntityKind or (_: { })) null;
      scopeEntityClassMap = (result.state.scopeEntityClass or (_: { })) null;
      tempAugmentedNoCfg = assemblePipes {
        inherit scopeContexts scopeEntityKind;
        scopeEntityClass = scopeEntityClassMap;
        hostConfigs = null;
        scopedClassImports = importsForPipes;
        scopedPipeEffects = result.state.scopedPipeEffects null;
        inherit scopeParent;
      };

      # Over spawns built WITHOUT entity configs: these imports build the entity
      # configs, so a spawn here must not read them (a spawned node's content
      # can depend on collected values resolved with those configs: a cycle).
      drainedForHostConfigs = (mkDrainedWith homeNodeSpawnsNoCfg tempAugmentedNoCfg).classImports;

      # §A #8/#2/#7 B′ raw-context ACCIDENT fix (option b: augmented-context build).
      #
      # hostConfigs (re-entry B′) builds each peer host's full config for cross-
      # host config-dependent pipe-thunk resolution. Pre-fix it built those from
      # RAW (undrained) imports, so a peer whose config depends on a DEFERRED
      # include (one that deferred on a pipe-name / enrichment arg) diverged from
      # the peer's real instantiate output (variant B) — throwing `feat missing`
      # instead of resolving. Witnessed by deadbugs/bprime-basedrain-crosshost.
      #
      # The fix: B′ consumes a DRAINED import map. The cycle that forced raw —
      # baseDrain → augmentedScopeContexts → hostConfigs → (B′ would read the
      # drained map) — is broken by draining over a hostConfigs-NULL augmented
      # contexts here. assemblePipes with hostConfigs=null resolves every
      # PIPELINE-PARAMETRIC pipe value (host/user-derived, no config dependency)
      # and leaves config-dependent pipe thunks deferred (__configThunk), so:
      #   - pipe-arg-deferred includes whose pipe is pipeline-parametric (the
      #     common case, incl. the witness `feat`) DRAIN correctly for B′;
      #   - the rarer deferred-include-on-a-CONFIG-dependent-pipe sub-case stays
      #     deferred under B′ (its pipe value genuinely needs a peer's config,
      #     which is the cross-host thunk B′ is mid-resolving — a real recursion
      #     no pass can break; it remains a documented limitation).
      # No cycle: augmentedScopeContextsNoCfg / drainedForHostConfigs / spawnNode /
      # parentState all read RAW scopeContexts + scopedClassImports only, never
      # hostConfigs or augmentedScopeContexts.
      augmentedScopeContextsNoCfg = assemblePipes {
        inherit scopeContexts scopeEntityKind;
        scopeEntityClass = scopeEntityClassMap;
        hostConfigs = null;
        scopedClassImports = drainedForHostConfigs;
        scopedPipeEffects = result.state.scopedPipeEffects null;
        inherit scopeParent;
      };

      tempAugmented = assemblePipes {
        inherit
          scopeContexts
          hostConfigs
          scopeEntityKind
          ownedScopes
          ;
        scopeEntityClass = scopeEntityClassMap;
        scopedClassImports = importsForPipes;
        scopedPipeEffects = result.state.scopedPipeEffects null;
        inherit scopeParent;
      };

      drained = mkDrainedWith homeNodeSpawns tempAugmented;
      drainedClassImportsRaw = drained.classImports;

      augmentedScopeContexts = assemblePipes {
        inherit
          scopeContexts
          hostConfigs
          scopeEntityKind
          ownedScopes
          ;
        scopeEntityClass = scopeEntityClassMap;
        scopedClassImports = drainedClassImportsRaw;
        scopedPipeEffects = result.state.scopedPipeEffects null;
        inherit scopeParent;
      };

      # Parent-state bundle for node spawns. Uses the RAW scopeContexts and
      # scopedClassImports (not the augmented/drained maps): the spawned node
      # re-derives pipes via its OWN assemblePipes over the merged state, so
      # threading the augmented map would double-apply and feeding the drained
      # map (which depends on this bundle) would cycle. scopeEntityKind is the
      # already-unwrapped binding above. scopedClassImports here covers host +
      # all siblings, which collectAll needs to find fleet peers.
      parentState = {
        inherit
          scopeContexts
          scopeParent
          scopeIsolated
          ctx
          scopeEntityKind
          ownEntityOf
          ;
        scopedClassImports = scopedClassImportsRaw;
        scopedPipeEffects = result.state.scopedPipeEffects null;
        scopedRoutes = result.state.scopedRoutes null;
        # Each parent scope's entity class, so a spawned node resolves a value
        # from it with its producer's config route (#884).
        scopeEntityClass = result.state.scopeEntityClass or (_: { });
        inherit ownedScopes;
      };
      # Recursive: a nested complex forward inside a spawned node resolves its
      # source via this SAME threaded primitive (not an isolated pipeline), so
      # nested forwards stay fleet-visible and the resolver contract matches
      # resolveSourceFallback's { from, class, aspect, bindings } call. Nix lets
      # are lazy, so the self-reference is fine — selfRef is only invoked at
      # runtime when a resolved aspect carries a complex non-collected forward,
      # and a finite forward nesting terminates.
      spawnNode = mkSpawnNode {
        inherit wrapPerScope hostConfigs;
        inherit (den.lib.aspects) normalizeRoot;
        inherit (den.lib.aspects.fx.aspect) ctxFromHandlers;
        selfRef = spawnNode;
      } mkPipeline parentState;
      spawnNodeNoCfg = mkSpawnNode {
        inherit wrapPerScope;
        inherit (den.lib.aspects) normalizeRoot;
        inherit (den.lib.aspects.fx.aspect) ctxFromHandlers;
        selfRef = spawnNodeNoCfg;
      } mkPipeline parentState;

      inherit
        (materializeSpawns {
          allHomeNodes = (result.state.scopedSpawns or (_: { })) null;
          inherit
            scopeContexts
            scopeEntityKind
            scopeParent
            scopedClassImportsRaw
            spawnNode
            ;
        })
        homeNodeSpawns
        importsForPipes
        ;
      homeNodeSpawnsNoCfg =
        (materializeSpawns {
          allHomeNodes = (result.state.scopedSpawns or (_: { })) null;
          inherit
            scopeContexts
            scopeEntityKind
            scopeParent
            scopedClassImportsRaw
            ;
          spawnNode = spawnNodeNoCfg;
        }).homeNodeSpawns;

      # Post-assembly drain: resolve deferred includes. Parameterized by the
      # augmented contexts the deferred-include resolution reads, so the SAME
      # drain logic produces two maps with different cycle constraints:
      #   - drainedClassImportsRaw       — over the hostConfigs-augmented contexts
      #     (the host's OWN phase1–4 path; hostConfigs already resolved by then).
      #   - drainedForHostConfigs        — over the hostConfigs-NULL augmented
      #     contexts (the cross-host B′ peer-config build, §A #2/#7 ACCIDENT fix).
      # Two categories of deferred includes are drained:
      # 1. Pipe-arg deferred: required args are pipe names, now available
      #    from assemblePipes.
      # 2. Enrichment-deferred: required args (e.g., isNixos) were provided
      #    by a parent scope's policy enrichment but weren't available when
      #    the child scope was walked. The drain inherits parent scope context
      #    to resolve these.
      mkDrainedWith =
        homeNodeSpawns: augmentedContexts:
        let
          allDeferred = (result.state.scopedDeferredIncludes or (_: { })) null;
          # Build enriched context for a scope by inheriting parent enrichment.
          # Walks up scopeParent to find enrichment keys not present in the
          # scope's own context.
          # Walk up scopeParent to inherit enrichment from all ancestors.
          enrichedScopeCtx =
            scopeId:
            let
              ownCtx = augmentedContexts.${scopeId} or { };
              inherit' =
                sid:
                let
                  pid = scopeParent.${sid} or null;
                in
                if pid == null || pid == sid then
                  { }
                else
                  let
                    parentCtx = augmentedContexts.${pid} or { };
                    grandparentCtx = inherit' pid;
                  in
                  grandparentCtx // parentCtx;
              ancestorCtx = inherit' scopeId;
              # Only inherit keys not already in the scope's own context.
              inherited = lib.filterAttrs (k: _: !(ownCtx ? ${k})) ancestorCtx;
            in
            ownCtx // inherited;

          baseDrain = lib.foldl' (
            accImports: scopeId:
            let
              deferred = allDeferred.${scopeId} or [ ];
              scopeCtx = enrichedScopeCtx scopeId;
              # Drain all deferred includes whose args are now satisfied,
              # not just pipe-arg deferred ones.
              drainable = builtins.filter (d: builtins.all (k: scopeCtx ? ${k}) (d.requiredArgs or [ ])) deferred;
            in
            if drainable == [ ] then
              accImports
            else
              let
                # Re-enter the pipeline for each drainable child, mirroring
                # scope-widen.nix's in-pipeline drain. A flat key-lift off
                # `d.child` cannot work here: every drainable entry is a
                # parametric aspect (compile.nix routes __fn/__args-bearing
                # aspects to compile-parametric, the only sender of "bind",
                # the only sender of "defer"), so its content lives inside
                # `__fn` and its own top-level keys are all structural.
                walkedBuckets = lib.concatMap (
                  d:
                  let
                    walked = mkPipeline { inherit class; } {
                      self = d.child;
                      ctx = scopeCtx;
                    };
                    # This walk never runs policy dispatch: installPolicies
                    # (resolve-children.nix) skips any aspect without
                    # __entityKind, and nothing on a deferred child's walk
                    # ever attaches one (resolve-entity.nix is the only
                    # site that does, reached only via the resolve-entity
                    # effect). Since push-scope fires only from inside
                    # policy dispatch, that also means this walk can never
                    # fan into more than one scope — scope-forking and
                    # policy dispatch share one gate (D1 F1, measured: 51
                    # walk firings across the D1 suites, all n=1).
                    #
                    # What DOES happen on this path: a policy effect
                    # (route/instantiate/provide/aspect-policy) or a
                    # still-deferred nested include gets REGISTERED by the
                    # walk's compile step without ever being DISPATCHED, and
                    # that content was silently lost (D1 F1 — a pipe-arg-
                    # deferred child carrying both direct class content and
                    # a `resolve.to` policy delivered the direct half and
                    # dropped the policy half with no diagnostic). Guard on
                    # that residue instead: throw loud when one of the six
                    # scoped-effect maps listed at `residueKinds` below holds
                    # something for this walk, rather than deliver
                    # `scopedClassImports` alone and lose the rest quietly.
                    #
                    # Six of the fourteen scope-partitioned maps
                    # (pipeline.nix), not all of them. `scopedClassImports` is
                    # the one delivered rather than guarded, and the
                    # includes-chain, constraint-registry and emitted-loc maps
                    # are bookkeeping rather than deliverable content. Three
                    # maps that DO carry deliverable content are left out
                    # because they cannot be reached on this walk — DERIVED by
                    # reading their senders and consumers, not measured, and
                    # that derivation is the guard's whole warrant:
                    #   - scopedPipeEffects, scopedSpawns — written only by
                    #     policy effect emission (policy/apply.nix), and this
                    #     walk never dispatches policies;
                    #   - scopedDeferredConditionals — cleared in-walk:
                    #     resolve-children fires drain-conditionals at the
                    #     sub-pipeline's own root and compile-conditional
                    #     empties the scope's bucket.
                    # A fourth policy-independent sender, or a push-scope path
                    # that skips policy dispatch, re-opens exactly the class
                    # this guard closes. Add the map to the list below.
                    #
                    # A deferred child whose own `includes` fans over an entity
                    # arg is covered by the same guard: this walk has no entity
                    # kind, so every entity arg there is misplaced and bind
                    # rules the aspect inert. That verdict left no trace in any
                    # effect map (`includeSeen` set, `scopedClassImports` simply
                    # absent), which is indistinguishable from an aspect that
                    # legitimately emits nothing — so bind records the verdict
                    # itself into scopedInertAspects (handlers/inert.nix) and it
                    # reads as residue below (D1 F1 arm C).
                    # Per-scope values are lists for five of these
                    # (scopedAppend) but scopedAspectPolicies is a merged
                    # attrset keyed by policy name (scopedMerge, policy.nix)
                    # — normalise both to a list before concatenating.
                    residueOf =
                      key:
                      builtins.concatLists (
                        map (v: if builtins.isList v then v else lib.attrValues v) (
                          lib.attrValues ((walked.state.${key} or (_: { })) null)
                        )
                      );
                    residueKinds = builtins.filter (k: residueOf k != [ ]) [
                      "scopedAspectPolicies"
                      "scopedRoutes"
                      "scopedInstantiates"
                      "scopedProvides"
                      "scopedDeferredIncludes"
                      "scopedInertAspects"
                    ];
                  in
                  if residueKinds != [ ] then
                    throw "den: pipe-arg-deferred include '${d.child.name or "<deferred>"}' left undeliverable content (${lib.concatStringsSep ", " residueKinds}) while draining at scope '${scopeId}' — this drain walk does not dispatch policies, so registered effects are silently dropped rather than delivered"
                  else
                    lib.attrValues (walked.state.scopedClassImports null)
                ) drainable;
              in
              builtins.foldl' (
                acc: byClass:
                acc
                // {
                  ${scopeId} = builtins.foldl' (
                    a: cls:
                    a
                    // {
                      ${cls} = (a.${cls} or [ ]) ++ byClass.${cls};
                    }
                  ) (acc.${scopeId} or { }) (builtins.attrNames byClass);
                }
              ) accImports walkedBuckets
          ) importsForPipes (builtins.attrNames allDeferred);

          # Materialize deferred node spawn markers (policy.spawn) over the
          # parent scope-tree state, kind-generically. Each marker lives at some
          # spawned-FOR scope (the OWN entity, of kind `ownKind`); the spawned
          # class is re-walked from the projected ASPECT carried on the PARENT
          # scope's own entity record, with the own entity bound under its kind.
          # The walk is threaded with parent + sibling state so fleet-collected
          # pipes resolve to data and collectAll sees every peer. The result is
          # folded into the own scope's class buckets so BOTH phase1 and the
          # phase4 per-host re-walk (over drainedClassImportsRaw) deliver it.
          #
          # The aspect is read from the PARENT scope's own ctx (record under
          # parentKind) — the same record the old code reached via the child
          # scope's ancestor-bound `host`. Default classes fall back to the own
          # record's `classes` (e.g. user type defaults `["homeManager"]`); in
          # practice batteries pass `spec.classes` explicitly so this is unused.
        in
        # Fold the (hoisted) `homeNodeSpawns` into the drain: each spawn's
        # `.imports` adds to the requesting scope's class buckets (so BOTH phase1
        # and the phase4 per-host re-walk deliver the projected class content) and
        # `.edges` is collected for unifiedEdges (the host-own invocation feeds it;
        # the B′ invocation discards it). The materialization is computed ONCE in
        # `homeNodeSpawns` over raw state (invariant of `augmentedContexts`); the
        # non-host-bound quirk emits it also carries are surfaced at the requesting
        # scope by `importsForPipes` (pre-assembly), not here.
        {
          classImports = withSpawnImports homeNodeSpawns baseDrain;
          spawnEdges = lib.concatMap (
            scopeId:
            let
              inherit (homeNodeSpawns.${scopeId}) classes spawned;
            in
            lib.concatMap (cls: spawned.${cls}.edges) classes
          ) (builtins.attrNames homeNodeSpawns);
        };

      # Phase 1 of the host's OWN drain: wrap the drained class imports per scope.
      # `drained`/`drainedClassImportsRaw` are computed above (lines ~538-539), ahead
      # of `augmentedScopeContexts`, to keep that build cycle-free.
      phase1 = wrapPerScope ctx augmentedScopeContexts drainedClassImportsRaw;
      # Production delivery (Task 17): one ordered-dispatch fold over the unified
      # provides+routes edge set, replacing the phase2 (provides) ∘ phase3 (routes)
      # sequence. doFinalMerge = false → returns the raw { classImports; perScope }
      # accumulator (the non-flake output reads the flat classImports, as before).
      pi =
        (mkStaticPi {
          rootScopeId = result.state.rootScopeId;
          scopeContexts = augmentedScopeContexts;
          inherit scopeParent scopeIsolated;
          isolationMode = "aware";
        })
        // {
          inherit scopeEntityKind ownEntityOf provenanceLocs;
        };
      materialized =
        materializeUnified
          {
            inherit
              pi
              ctx
              scopedProvides
              scopedRoutes
              spawnNode
              ;
            seed = phase1;
            inherit (handlers) buildForwardAspect;
          }
          {
            doFinalMerge = false;
            # Task 18.2: CAPTURE the top-level provides+routes edges the production
            # fold dispatched (materialized.edges), so edgeTrace renders the captured
            # set rather than re-deriving it via extractTopLevelEdges' provides/route
            # arms. The return is acc // { edges; } — classImports reads stay byte-
            # unchanged.
            exposeEdges = true;
          };
      instantiateBundle = {
        scopeEntityClass = result.state.scopeEntityClass or (_: { });
        inherit
          scopeIsolated
          scopeEntityKind
          ownEntityOf
          provenanceLocs
          ;
        inherit
          augmentedScopeContexts
          scopedProvides
          scopedRoutes
          scopeParent
          scopeByEntity
          ctx
          ;
        # Pass drained class imports so pipe-arg deferred aspects are
        # included in per-host subtree assembly.
        scopedClassImportsRaw = drainedClassImportsRaw;
        spawnNodeFn = spawnNode;
      };
      # One per-host delivery thunk per instantiated entity scope and class, read
      # by both its module assembly and the fleet landing index.
      hostKeyOf =
        spec:
        let
          sid = entityScopeFor scopeByEntity spec;
        in
        if sid == null then null else "${sid}\n${spec.class or "nixos"}";
      specByKey = builtins.listToAttrs (
        lib.concatMap (
          spec:
          let
            k = hostKeyOf spec;
          in
          lib.optional (k != null) {
            name = k;
            value = spec;
          }
        ) allInstantiateSpecs
      );
      perHostByKey = builtins.listToAttrs (
        lib.concatMap (
          spec:
          let
            k = hostKeyOf spec;
          in
          lib.optional (k != null) {
            name = k;
            value = perHostMaterialized instantiateBundle spec;
          }
        ) allInstantiateSpecs
      );
      materializedFor =
        spec:
        let
          k = hostKeyOf spec;
        in
        if k != null && perHostByKey ? ${k} then
          perHostByKey.${k}
        else
          perHostMaterialized instantiateBundle spec;
      phase4 = applyInstantiates (
        instantiateBundle
        // {
          scopedInstantiates = result.state.scopedInstantiates null;
          inherit materializedFor;
        }
      ) materialized.classImports;

      # The landing of one root scope: the drained content of each scope its merge
      # walked, less the fan-out copies it dropped, plus the routes into its
      # class (a nest into another entity's place belongs to that entity) whose
      # target bucket that merge walked, per class; and each entity scope below
      # it, in that entity's own classes, plus the routes into them. A route
      # appends to its target scope, so one from a user the host doesn't accept
      # stays in that user (#906).
      # Every landed location is a `{ scope; loc; }` pair naming the scope its
      # copy came from, so hasAspect reads that copy's include chain and no
      # other scope's chain for a location of the same name. A routed location
      # also keeps `chainLoc`, its name at the source, where its chain is kept.
      landingOf =
        {
          rootScopeId,
          materialized,
          subtree,
        }:
        let
          pairsOf =
            sid: class:
            map (loc: {
              scope = sid;
              inherit loc;
            }) (locsOf (drainedClassImportsRaw.${sid}.${class} or [ ]));
          ownFor =
            class:
            builtins.filter (p: !(materialized.__landedFrom.dropped ? ${p.loc})) (
              lib.concatMap (sid: pairsOf sid class) materialized.__landedFrom.scopes
            );
          walked = lib.genAttrs materialized.__landedFrom.scopes (_: true);
          # What routes delivered into `class` of the entity at `entityScope`,
          # whose content is in the scopes `isTarget` accepts.
          routedInto =
            entityScope: isTarget: class:
            lib.concatMap (
              r:
              let
                kind = scopeEntityKind.${r.source} or null;
                anotherEntity = r.source != entityScope && kind != null;
              in
              lib.optionals
                (r.cls == class && (r.path == [ ] || !anotherEntity) && r.target != null && isTarget r.target)
                (
                  map (l: {
                    scope = r.source;
                    loc = "${class}@${lib.concatStringsSep "@" (lib.tail (lib.splitString "@" l))}";
                    chainLoc = l;
                  }) r.locs
                )
            ) materialized.__landed;
        in
        {
          # Without routes in: a quirk counts only where it is emitted.
          ownForClass = class: lib.unique (ownFor class);
          forClass = class: lib.unique (ownFor class ++ routedInto rootScopeId (sid: walked ? ${sid}) class);
          below = lib.foldl' (
            acc: sid:
            let
              kind = scopeEntityKind.${sid} or null;
              e = if kind == null then null else (scopeContexts.${sid} or { }).${kind} or null;
              classes = if e == null then [ ] else e.classes or (lib.optional (e ? class) e.class);
            in
            if sid == rootScopeId || e == null || !(e ? id_hash) then
              acc
            else
              acc
              // {
                ${e.id_hash} = {
                  landed =
                    ((acc.${e.id_hash} or { }).landed or [ ])
                    # Quirk contributions too: they land in the entity that emits them.
                    ++ lib.concatMap (pairsOf sid) (classes ++ builtins.attrNames (den.attributes or { }))
                    ++ lib.concatMap (routedInto sid (t: t == sid)) classes;
                  inherit classes;
                };
              }
          ) { } subtree;
        };

      # Deliveries by the root they build. id_hash names the root but leaves out
      # what a kind doesn't hash (a host's system and class), so deliveries sharing
      # an id split by the system and class they were instantiated with. Those are
      # compared and never put in a key or a message: a custom kind's may be of
      # any type. `keyOf` finds a record's delivery by id_hash, then requires it be
      # that root's declaration; where roots share the id it needs exactly one
      # match and refuses otherwise.
      rootFields = s: {
        system = s.system or null;
        class = s.class or null;
      };
      indexByRoot =
        ds:
        let
          fieldsOf = rootFields;
          byId = builtins.groupBy (d: d.spec.id_hash) ds;
          groupsOf =
            id: idDs:
            lib.imap0 (
              i: f:
              f
              // {
                key = "${id}\n${toString i}";
                ds = builtins.filter (d: fieldsOf d.spec == f) idDs;
              }
            ) (lib.unique (map (d: fieldsOf d.spec) idDs));
          groups = builtins.mapAttrs groupsOf byId;
        in
        {
          byKey = builtins.listToAttrs (
            map (g: lib.nameValuePair g.key g.ds) (lib.concatLists (builtins.attrValues groups))
          );
          keyOf =
            e:
            let
              id = e.id_hash or "";
              gs = groups.${id} or [ ];
              # A host or home declaration carries den's read-only `__declKey`, its
              # registry system and name. Where the record or a root has one, only an
              # equal key proves the record is that root; a host-kind id never
              # proves anything without it. Any other record must match the root's
              # system, compared only as strings.
              declared =
                g:
                if lib.hasPrefix "host:" id || e ? __declKey || builtins.any (d: d.spec ? __declKey) g.ds then
                  e ? __declKey && builtins.any (d: same (d.spec.__declKey or null) e.__declKey) g.ds
                else
                  sameStr g.system (e.system or null);
              sameStr = a: b: (a == null && b == null) || (builtins.isString a && builtins.isString b && a == b);
              # Compared inside a set: a bare function equals itself on Lix only.
              same = a: b: { v = a; } == { v = b; };
              # Class only tells apart roots that share the id.
              classed =
                g: builtins.length gs == 1 || builtins.any (same g.class) (e.classes or [ (e.class or null) ]);
              own = builtins.filter (g: declared g && classed g) gs;
            in
            if gs == [ ] then
              null
            else if builtins.length own == 1 then
              (builtins.head own).key
            else if own == [ ] && builtins.length gs == 1 then
              null
            else
              throw "den: a record matches ${toString (builtins.length own)} of the ${toString (builtins.length gs)} instantiated roots sharing its id_hash by system and class, so the fleet landing index cannot tell which one it is";
        };
      # Each instantiated root entity's deliveries.
      rootList = (
        lib.concatMap (
          k:
          let
            pm = perHostByKey.${k};
            spec = specByKey.${k};
          in
          lib.optional (pm != null && spec ? id_hash) { inherit pm spec; }
        ) (builtins.attrNames perHostByKey)
      );
      rootDeliveries = indexByRoot rootList;
      # A key two scopes deliver throws, naming both, only when it is read.
      onlyDelivery =
        ds:
        let
          d = builtins.head ds;
        in
        if builtins.length ds > 1 then
          throw "den: two scopes deliver ${d.spec.name or "?"} to the fleet landing index: ${
            lib.concatMapStringsSep " and " (x: x.pm.proj.hostScopeId) ds
          }"
        else
          d;
      fleetLanding = builtins.mapAttrs (
        _: ds:
        let
          d = onlyDelivery ds;
        in
        landingOf {
          rootScopeId = d.pm.proj.hostScopeId;
          inherit (d.pm) materialized;
          subtree = d.pm.proj.subtreeScopeIds;
        }
      ) rootDeliveries.byKey;
      # Hosts walked under the parent kind but not placed: mainModule's only, not the landing index's.
      hostParentKind = den.schema.host.parent or null;
      resolveOnlyList = (
        lib.concatMap
          (
            sid:
            let
              parent = scopeParent.${sid} or null;
              h = (scopeContexts.${sid} or { }).host or null;
              # The record's own declaration key, so the walked host is found only by it.
              spec = {
                walkedScopeId = sid;
                sourceScopeId = parent;
                inherit (h) id_hash name system;
                class = h.class or "nixos";
              }
              // lib.optionalAttrs (h ? __declKey) { inherit (h) __declKey; };
            in
            lib.optional
              (
                (scopeEntityKind.${sid} or null) == "host"
                && parent != null
                && (scopeEntityKind.${parent} or null) == hostParentKind
                && builtins.isAttrs h
                && h ? id_hash
              )
              {
                inherit spec;
                pm = perHostMaterialized instantiateBundle spec;
              }
          )
          (
            # Every walked host scope; scopeByEntity keeps only the last per (parent, id_hash).
            lib.optionals (hostParentKind != null) (
              lib.concatMap builtins.attrNames (
                builtins.attrValues (((result.state.boundEntityIndex or (_: { })) null).host or { })
              )
            )
          )
      );
      # An instantiated entry wins its system and class; modules null where it fell
      # back to the host-rooted resolve.
      allDeliveries = indexByRoot (
        rootList
        ++ builtins.filter (
          w:
          !builtins.any (
            r: r.spec.id_hash == w.spec.id_hash && rootFields r.spec == rootFields w.spec
          ) rootList
        ) resolveOnlyList
      );
      fleetDeliveryOf =
        e:
        let
          k = allDeliveries.keyOf e;
          d = onlyDelivery allDeliveries.byKey.${k};
        in
        if k == null then
          null
        else
          {
            modules = deliveredModulesOf d.spec d.pm;
          };

      # TODO(#694): remove with the `isolated` alias. Every entity scope now
      # bounds its ancestors' merge, so the flag only matters for a scope of an
      # isolated kind that has no own entity.
      isolatedKinds = lib.unique (
        builtins.filter (k: k != null) (
          map (sid: scopeEntityKind.${sid} or null) (builtins.attrNames scopeIsolated)
        )
      );
      isolatedKindWarnings =
        lib.optional (isolatedKinds != [ ])
          "den: `den.schema.<kind>.isolated` is deprecated (${lib.concatStringsSep ", " isolatedKinds}): an entity's content no longer merges into its ancestors, so the flag is no longer needed. A delivery out of the entity names its receiver (`receiver = <record>`).";

      # ===== unifiedEdges component construction =========================
      # The TOP-LEVEL mechanism edge components (default fold + provides + routes +
      # instantiate), built by the SAME constructors the read-only oracle uses, over
      # the SAME end-state — but WITHOUT the oracle's `spawnEdges` rewalk arm (which
      # undercounts each spawn as one edge). The real spawn edges come from
      # drained.spawnEdges (surfaced by the drain-fold), and the per-host / B′
      # instantiate edges come from mkInstantiateEdges below.
      topLevelEdgeParts = extractTopLevelEdges {
        inherit
          scopeContexts
          scopeParent
          scopeIsolated
          scopeEntityKind
          scopedProvides
          scopedRoutes
          ;
        scopedClassImports = scopedClassImportsRaw;
        scopedSpawns = (result.state.scopedSpawns or (_: { })) null;
        scopedInstantiates = (result.state.scopedInstantiates or (_: { })) null;
        rootScopeId = result.state.rootScopeId;
      };

      # The per-host / B′ instantiate edge projections, built from mkInstantiateEdges
      # over the SAME perHostProjection the module assembly uses. `name` normalizes
      # entity scopes to "<kind>:<id_hash>" (matching the oracle/unified set).
      edgeName = scopeName { inherit scopeEntityKind scopeContexts; };
      allInstantiateSpecs = lib.concatLists (lib.attrValues (result.state.scopedInstantiates null));

      # Build the per-host edge set for a spec under the given projection-arg
      # bundle. Returns [] when the spec has no resolvable host scope.
      perHostEdgesFor =
        argBundle: spec:
        let
          proj = perHostProjection argBundle spec;
        in
        if proj == null then
          [ ]
        else
          let
            # The edge collector's content source (the post-provides+routes per-scope
            # presence map) comes from the SAME materializeUnified the module assembly
            # folds — exposeAcc surfaces its accumulator so there is no separate
            # phase2∘phase3 fold (which the old proj.phase3.perScope read).
            pi =
              (mkStaticPi {
                rootScopeId = proj.hostScopeId;
                scopeContexts = proj.relevantContexts;
                inherit scopeParent scopeIsolated;
                isolationMode = "aware";
              })
              // {
                inherit scopeEntityKind ownEntityOf provenanceLocs;
              };
            materialized =
              materializeUnified
                {
                  inherit pi ctx;
                  seed = proj.seed;
                  scopedProvides = proj.subtreeProvides;
                  scopedRoutes = proj.subtreeRoutes;
                  spawnNode = argBundle.spawnNodeFn;
                  inherit (handlers) buildForwardAspect;
                }
                {
                  doFinalMerge = true;
                  exposeAcc = true;
                  # Task 18.2: CAPTURE the provides+routes edges the per-host fold
                  # dispatched, so mkInstantiateEdges renders the captured set
                  # rather than re-deriving it.
                  exposeEdges = true;
                };
          in
          mkInstantiateEdges {
            name = edgeName;
            inherit scopeParent scopeIsolated;
            inherit (proj)
              hostScopeId
              subtreeScopeIds
              ;
            perScope = materialized.acc.perScope;
            capturedEdges = materialized.edges;
          };

      # Host-own per-host edges: the projection-arg bundle that phase4 uses (the
      # hostConfigs-augmented contexts + drained class imports).
      perHostArgBundle = {
        inherit
          augmentedScopeContexts
          scopeParent
          scopeByEntity
          scopeIsolated
          ctx
          ;
        scopedClassImportsRaw = drainedClassImportsRaw;
        inherit scopedProvides scopedRoutes;
        scopeEntityClass = result.state.scopeEntityClass or (_: { });
        spawnNodeFn = spawnNode;
      };
      perHostEdges = lib.concatMap (perHostEdgesFor perHostArgBundle) allInstantiateSpecs;

      # B′ per-host edges: the cross-host peer-config projection bundle (the
      # hostConfigs-NULL augmented contexts + the matching drained map), mirroring
      # the B′ mkInstantiateArgs bundle. Only meaningful when config-dependent pipe
      # thunks forced the B′ pass; otherwise the projection is over the same scopes
      # the host-own pass covers (the union dedups by sort key, so overlap is inert).
      bprimeArgBundle = {
        augmentedScopeContexts = augmentedScopeContextsNoCfg;
        scopedClassImportsRaw = drainedForHostConfigs;
        inherit
          scopedProvides
          scopedRoutes
          scopeParent
          scopeByEntity
          scopeIsolated
          ctx
          ;
        scopeEntityClass = result.state.scopeEntityClass or (_: { });
        spawnNodeFn = spawnNode;
      };
      # The B′ pass re-runs the FULL per-host projection, so when its scopes overlap
      # the host-own pass it re-emits identical edges. `sortEdges` only sorts (it does
      # NOT dedup), so that overlap would double the host-own folds. Keep only the B′
      # edges the host-own pass did NOT already produce (its cross-host delta); the
      # overlap is inert, as intended.
      perHostEdgeKeys = lib.genAttrs (map edgeSortKey perHostEdges) (_: true);
      bprimeEdges = lib.optionals (hostConfigs != null) (
        lib.filter (e: !(perHostEdgeKeys ? ${edgeSortKey e})) (
          lib.concatMap (perHostEdgesFor bprimeArgBundle) allInstantiateSpecs
        )
      );

      # The PRODUCTION delivery-edge object (Task 18.2). The fold-ordered
      # provides+routes portion is the CAPTURE from the production materializeUnified
      # folds (top-level `materialized.edges`, the surfaced spawn `.edges` in
      # drained.spawnEdges, the per-host `.edges` in perHostEdges/bprimeEdges) — NOT
      # a re-derivation, so it is drift-proof. The default-fold (merge) +
      # instantiate (flake-output) edges stay constructor-built: they are the SAME
      # deterministic structural edges production invokes via assembleSubtree /
      # applyInstantiates (no drift surface). This corrects the legacy oracle's
      # spawn rewalk UNDERCOUNT. A lazy thunk — forced only by inspection / the
      # delivery-edges suite, never by normal resolve consumers.
      productionEdgeTrace = sortEdges (
        materialized.edges
        ++ topLevelEdgeParts.defaultFold
        ++ topLevelEdgeParts.instantiateEdgeList
        ++ drained.spawnEdges
        ++ perHostEdges
        ++ bprimeEdges
      );
      # The loss check covers host-class content only (spec §6): a custom class
      # resolved at a host root is bounded too, but not checked.
      rootIsHost = (self.__entityKind or null) == "host" && class == (ctx.host.class or null);
      flatImports =
        if rootIsHost then
          checkLost (ctx.host.name or result.state.rootScopeId) class (materialized.__lostAt class) (
            phase4.${class} or [ ]
          )
        else
          phase4.${class} or [ ];
    in
    {
      # Terminal position for the unmatched-raw-ref-exclude diagnostic: both
      # the constraint registry and policyClaimsByName are complete on
      # result.state here, and nothing per-scope can decide the question (see
      # unmatchedRawRefExcludes in handlers/constraint.nix). Attached to
      # `imports` so it surfaces exactly when the resolved module set is
      # consumed, not when a path-set or edge-trace reader touches the bundle.
      imports = lib.foldl' (v: msg: lib.warn msg v) flatImports (
        handlers.unmatchedRawRefExcludes result.state ++ isolatedKindWarnings
      );
      # Surfaced from the SAME result.state — this is thunked onto state.
      pathSetByScope = result.state.pathSetByScope null;
      # Per-scope ctx + entity-kind, so the entity surface can re-key the path
      # set from scope-string to entity identity (id_hash) for projected
      # hasAspect (see entities/_types.nix:pathSetByScopeOption).
      inherit scopeContexts scopeEntityKind;
      # In-context hasAspect's landing for every entity this resolve
      # instantiates, with the include chains its locations map through.
      fleet = {
        landing = fleetLanding;
        inherit (rootDeliveries) keyOf;
        deliveryOf = fleetDeliveryOf;
        chains = (result.state.scopedLocChains or (_: { })) null;
      };
      # The production edge object (see productionEdgeTrace above).
      edgeTrace = productionEdgeTrace;
    };

  # The location each collected class module was emitted under
  # (handlers/class-collector.nix).
  locsOf =
    mods: builtins.filter (l: l != "") (map (m: toString (m.__loc or m.key or m._file or "")) mods);

  # Back-compatible projection: imports only. Protects deferredModule consumers
  # that assert resolve's output is exactly { imports = …; }.
  fxResolve = mkPipeline: args: { inherit (fxResolveFull mkPipeline args) imports; };

  # imports + per-scope path set, from the SAME fx.handle as fxResolve.
  fxResolveWithPaths = fxResolveFull;

  # Like fxResolve but skips instantiation (phase 4).
  # Returns only class imports from phases 1-3 (wrap, provides, routes).
  # Use for nested resolution where entity instantiation is unwanted
  # (e.g., extracting homeManager modules from a host's aspect tree).
  fxResolveImports =
    mkPipeline:
    {
      class,
      self,
      ctx,
    }:
    let
      result = mkPipeline { inherit class; } { inherit self ctx; };
      scopeContexts = result.state.scopeContexts null;
      scopedClassImportsRaw = result.state.scopedClassImports null;
      scopeParent = result.state.scopeParent null;
      scopeIsolated = (result.state.scopeIsolated or (_: { })) null;
      scopeEntityKind = (result.state.scopeEntityKind or (_: { })) null;
      ownEntityOf = ownEntityMap {
        scopeByEntity = (result.state.scopeByEntity or (_: { })) null;
        rootScopeId = result.state.rootScopeId;
        rootIdHash = rootIdHashOf self ctx;
      };
      provenanceLocs = (import ./handlers/provenance.nix { inherit lib; }).locsOf result.state;

      # policy.spawn requests (host-aspects) materialize here too, or a static
      # resolve silently drops every projection (#742). A directly resolved
      # entity root is never pushed as a scope, so its kind comes from the root.
      # A root whose context carries its schema parent's record (a user resolved
      # with its host) also gets that parent as a scope, keyed as a full resolve
      # keys it, so a spawn the root requests has a parent aspect to project.
      rootScopeId = result.state.rootScopeId;
      rootKind = self.__entityKind or null;
      parentKind = if rootKind == null then null else den.schema.${rootKind}.parent or null;
      parentRecord = if parentKind == null then null else ctx.${parentKind} or null;
      rootParentId = den.lib.aspects.fx.pipeline.mkScopeId { ${parentKind} = parentRecord; };
      seedParent = parentRecord != null && !(scopeParent ? ${rootScopeId});
      inherit
        (materializeSpawns {
          allHomeNodes = (result.state.scopedSpawns or (_: { })) null;
          scopeContexts =
            scopeContexts
            // lib.optionalAttrs seedParent {
              ${rootParentId} = {
                ${parentKind} = parentRecord;
              };
            };
          scopeParent = scopeParent // lib.optionalAttrs seedParent { ${rootScopeId} = rootParentId; };
          scopeEntityKind =
            lib.optionalAttrs (rootKind != null) { ${rootScopeId} = rootKind; }
            // lib.optionalAttrs seedParent { ${rootParentId} = parentKind; }
            // scopeEntityKind;
          inherit
            scopedClassImportsRaw
            spawnNode
            ;
        })
        homeNodeSpawns
        importsForPipes
        ;

      augmentedScopeContexts = assemblePipes {
        inherit scopeContexts;
        scopeEntityClass = (result.state.scopeEntityClass or (_: { })) null;
        scopedClassImports = importsForPipes;
        scopedPipeEffects = result.state.scopedPipeEffects null;
        inherit scopeParent;
      };

      # Analogous parent-state bundle so a nested complex-route forward inside
      # this (non-instantiating) resolution still resolves its source via a
      # threaded spawned node rather than an isolated pipeline. No drain/phase4
      # here, so this only matters for nested node resolution.
      parentState = {
        inherit
          scopeContexts
          scopeParent
          scopeIsolated
          ctx
          ;
        inherit scopeEntityKind ownEntityOf;
        scopedClassImports = scopedClassImportsRaw;
        scopedPipeEffects = result.state.scopedPipeEffects null;
        scopedRoutes = result.state.scopedRoutes null;
      };
      # Recursive: see fxResolve above. selfRef is the threaded primitive itself
      # so a nested complex forward inside a spawned node resolves its source via
      # the same fleet-visible spawn (matching resolveSourceFallback's contract).
      spawnNode = mkSpawnNode {
        inherit wrapPerScope;
        inherit (den.lib.aspects) normalizeRoot;
        inherit (den.lib.aspects.fx.aspect) ctxFromHandlers;
        selfRef = spawnNode;
      } mkPipeline parentState;

      phase1 = wrapPerScope ctx augmentedScopeContexts (
        withSpawnImports homeNodeSpawns scopedClassImportsRaw
      );
      # Production delivery (Task 17): one ordered-dispatch fold over the unified
      # provides+routes edge set, replacing the phase2 (provides) ∘ phase3 (routes)
      # sequence. doFinalMerge = false → returns the raw { classImports; perScope }
      # accumulator; this non-instantiating path reads the flat classImports, as
      # before (no drain / phase4 / assembleSubtree here).
      pi =
        (mkStaticPi {
          rootScopeId = result.state.rootScopeId;
          scopeContexts = augmentedScopeContexts;
          inherit scopeParent scopeIsolated;
          isolationMode = "aware";
        })
        // {
          inherit scopeEntityKind ownEntityOf provenanceLocs;
        };
      materialized = materializeUnified {
        inherit pi ctx spawnNode;
        seed = phase1;
        scopedProvides = result.state.scopedProvides null;
        scopedRoutes = result.state.scopedRoutes null;
        inherit (handlers) buildForwardAspect;
      } { doFinalMerge = false; };
    in
    {
      imports = materialized.classImports.${class} or [ ];
    };
in
{
  inherit
    fxResolve
    fxResolveWithPaths
    fxResolveImports
    wrapCollectedClasses
    ;
}
