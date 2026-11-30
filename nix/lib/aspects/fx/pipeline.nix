{
  lib,
  den,
  ...
}:
let
  inherit (den.lib) fx;
  inherit (den.lib.aspects.fx) handlers identity;
  # Compose two handler sets: b's resume wins, a's state wins.
  # Used for tracing: tracingHandler (b) controls resume,
  # defaultHandlers (a) accumulates paths/imports.
  composeHandlers =
    a: b:
    let
      shared = builtins.intersectAttrs a b;
      sharedComposed = builtins.mapAttrs (
        name: _:
        { param, state }:
        let
          rb = b.${name} { inherit param state; };
          ra = a.${name} {
            inherit param;
            inherit (rb) state;
          };
        in
        {
          inherit (rb) resume;
          inherit (ra) state;
        }
      ) shared;
    in
    a // b // sharedComposed;

  defaultHandlers =
    { class, ctx }:
    handlers.constantHandler (
      {
        inherit class;
        "aspect-chain" = [ ];
      }
      // ctx
    )
    // handlers.classCollectorHandler
    // handlers.constraintRegistryHandler
    // handlers.chainHandler
    // handlers.includeHandler
    // handlers.checkDedupHandler
    // handlers.ctxSeenHandler
    // identity.collectPathsHandler
    // handlers.registerAspectPolicyHandler
    // handlers.registerRouteHandler
    // handlers.registerInstantiateHandler
    // handlers.provideHandler
    // handlers.registerPipeEffectHandler
    // handlers.registerSpawnHandler
    // resolveEntityHandler
    // handlers.pushScopeHandler
    // handlers.restoreScopeHandler
    // handlers.propagateRoutesHandler
    // handlers.recordFiredHandler
    // handlers.widenContextHandler
    // handlers.resolveSchemaEntityHandler
    // handlers.gateHandler
    // handlers.resolveHandler
    // handlers.compileHandler
    // handlers.compileForwardHandler
    // handlers.compileConditionalHandler
    // handlers.deferConditionalHandler
    // handlers.drainConditionalsHandler
    // handlers.compileParametricHandler
    // handlers.compileStaticHandler
    // handlers.bindHandler
    // handlers.deferHandler
    // handlers.recordInertHandler
    // handlers.drainHandler
    // handlers.scopeWidenHandler
    // handlers.classifyHandler
    // handlers.emitClassesHandler
    // handlers.resolveChildrenHandler
    // handlers.dispatchPoliciesHandler
    // handlers.emitPolicyEffectsHandler
    // fx.effects.state.handler;

  # resolve-entity resolves an entity by kind using resolveEntity.
  resolveEntityHandler = {
    "resolve-entity" =
      { param, state }:
      let
        inherit (param) kind;
        scope = state.currentScope;
        currentCtx = if scope == null then { } else (state.scopeContexts null).${scope} or { };
        entity = den.lib.resolveEntity kind currentCtx;
      in
      {
        resume = entity;
        inherit state;
      };
  };

  # IMPLEMENTATION DETAIL: Fields wrapped as thunks (`_: value`) survive
  # builtins.deepSeq — the trampoline deepSeqs state at each step, but
  # deepSeq on a function forces the closure, not its application. This
  # prevents re-materializing large attrsets (pathSet, seen, etc.) at
  # every trampoline step. Unwrap with `state.field null`.
  #
  # Plain fields (class, currentScope, etc.) are small and safe to
  # deepSeq directly.

  # mkScopeId: injective scope identity from a context attrset.
  # Produces a canonical comma-separated "key=value" string, sorted by key.
  #
  # An entity's `name` is NOT always injective across entities of one kind: a
  # home's `name` is force-set to the bare user name
  # (nix/lib/entities/home.nix), so two standalone homes `user@hostA` /
  # `user@hostB` both rendered `home=user` and collapsed onto ONE scope — their
  # collected class content merged and each flake output yielded the other's
  # configuration. Entities therefore expose `__scopeName`, their registry key
  # (see nix/lib/entities/_types.nix), which is unique per kind per system.
  # It defaults to `name`, so only kinds that rewrite `name` differ here.
  # Synthetic context values (e.g. a bare `{ name = ...; }` host) carry no
  # `__scopeName` and fall back to `name`.
  # A ctx value that cannot be NAMED carries no identity: it can only render as
  # its own type (`den=<set:den>`), which distinguishes nothing and splits one
  # logical scope across two ids depending on which module args happened to be
  # bound on the path. Such keys are dropped from the IDENTITY; they stay in the
  # context itself, where binding still reads them.
  nameScopeValue =
    k: v:
    if builtins.isAttrs v && v ? __scopeName then
      v.__scopeName
    else if builtins.isAttrs v && v ? name then
      v.name
    else if builtins.isString v then
      v
    else if builtins.isInt v || builtins.isFloat v then
      toString v
    else
      null;

  mkScopeId =
    ctx:
    lib.concatStringsSep "," (
      lib.sort (a: b: a < b) (
        builtins.filter (s: s != null) (
          map (
            k:
            let
              named = nameScopeValue k ctx.${k};
            in
            if named == null then null else "${k}=${named}"
          ) (builtins.attrNames ctx)
        )
      )
    );

  defaultState = {
    # --- Flat state (global by design, not scoped) ---
    seen = _: { };
    # Per-scope path set: scopeId → { pathKey → true } (both the ctx-qualified
    # nodeKey and the base key). Byproduct of the structural walk, bucketed by
    # the scope that owns each node — the SINGLE membership record. Powers the
    # projected (in-context) hasAspect and the scope-restricted guard membership
    # check (#613); the flat scope-agnostic view is its union
    # (identity.flattenPathSetByScope). Thunked to survive per-step deepSeq.
    pathSetByScope = _: { };
    # Full resolved nodes keyed by unique identity, for entity.aspects.
    resolvedNodes = _: { };
    # Definition-position → list of { chain; value; } claims for the
    # inline-chain fill (compile-static.nix). A list, not a single entry: one
    # position can hold several distinct raw values (a factory called twice,
    # or `base // { ... }` specialised twice), and each distinct value needs
    # its own claim rather than losing to whichever sighting arrived first.
    # Flat by design: a shared value's identity must not depend on which scope
    # happened to walk it first.
    chainByDefPos = _: { };
    # Policy identity claims: bare name → registration scope → list of
    # { scope; value; identity; } claims, consulted by children.nix's registerPolicy to tell a shared
    # den.policies.<name> (one registration, included twice into the same
    # scope) apart from two distinct same-named policies registering into
    # that same scope (which must each keep their own, chain-qualified,
    # identity). Bucketed by name rather than definition position: a
    # position-keyed bucket puts two aspects' own same-named
    # `.policies.<name>` in separate buckets (each merges at a different
    # option path) even though both still land in one scope's
    # scopedAspectPolicies, which is exactly where they'd collide.
    policyClaimsByName = _: { };
    # Wrapped record name → claims of den combinators wrapping it (claim.nix).
    policyClaimsByWrapped = _: { };

    # --- Scope-partitioned output state (handlers write here) ---
    scopedClassImports = _: { };
    scopedAspectPolicies = _: { };
    scopedDeferredIncludes = _: { };
    scopedInertAspects = _: { };
    scopedDeferredConditionals = _: { };
    scopedIncludesChain = _: { };
    scopedIncludesChainSegments = _: { };
    scopedConstraintRegistry = _: { };
    # Flat filter list only (excludes/substitutes are entity-scoped via
    # scopedConstraintRegistry; filters have no scoped registry).
    flatConstraintFilters = [ ];
    scopedRoutes = _: { };
    scopedInstantiates = _: { };
    scopedProvides = _: { };
    scopedPipeEffects = _: { };
    scopedSpawns = _: { };
    scopedEmittedLocs = _: { };
    # scope → cross-provider → [ emitted loc ] (handlers/class-collector.nix).
    scopedProvenanceLocs = _: { };
    scopedProvenanceAspects = _: { };
    scopedLocChains = _: { };
    # scope → [ { token; regChain; } ] (handlers/chain.nix provenance-push).
    scopedProvenanceStack = _: { };

    # --- Scope-prefixed bookkeeping (future: scope-prefixed keys) ---
    includeSeen = _: { };

    # --- Scope tree tracking ---
    # Sentinel scope for bare handler use (tests that bypass mkPipeline).
    # mkPipeline overrides this with the real rootScopeId.
    rootScopeId = "__unscoped";
    currentScope = "__unscoped";
    scopeContexts = _: { };
    scopeParent = _: { };
    # Spec→scope link (the entity scope is recorded, never name-infix matched):
    # when resolve.to creates an entity scope (push-scope with entityKind set), record
    # the scope it created keyed by (parentScope, entity id_hash). An instantiate
    # spec — registered at the SAME parent scope, carrying the same entity record
    # (hence id_hash) — looks its entity scope up directly. Key combines parent +
    # id_hash because id_hash is context-free (NOT ancestry): two same-name hosts on
    # different systems share an id_hash (a home's also covers its system) but have
    # distinct parent (system=…) scopes. See resolve.nix entityScopeFor.
    scopeByEntity = _: { };
    boundEntityIndex = _: { };

    # --- Policy dispatch tracking ---
    firedPolicyNames = _: { };
    dispatchedPolicies = _: { };
    registeredRouteKeys = _: { };
    inLateDispatch = false;
  };

  mkPipeline =
    {
      extraHandlers ? { },
      extraState ? { },
      class,
    }:
    {
      self,
      ctx,
    }:
    let
      bootstrapAndResolve = fx.send "resolve" {
        aspect = self;
        identity = identity.key self;
        ctx = ctx;
        gated = true;
      };

      rootHandlers = defaultHandlers {
        inherit class;
        ctx = ctx // {
          "aspect-chain" = [ self ];
        };
      };
      rootScopeId = mkScopeId ctx;
      # Without the root's kind, policies registered on the root entity find no registrant.
      rootKind = self.__entityKind or null;
      rootIsEntity =
        rootKind != null
        && (den.schema.${rootKind}.isEntity or false)
        && builtins.isAttrs (ctx.${rootKind} or null);
    in
    fx.handle {
      handlers = composeHandlers rootHandlers extraHandlers;
      state =
        defaultState
        // extraState
        // {
          inherit rootScopeId;
          currentScope = rootScopeId;
          scopeContexts = _: { ${rootScopeId} = ctx; };
          scopeEntityKind = _: lib.optionalAttrs rootIsEntity { ${rootScopeId} = rootKind; };
        };
    } bootstrapAndResolve;

  # Returns raw fx.handle result with { value, state }.
  fxFullResolve =
    {
      class,
      self,
      ctx,
      extraState ? { },
    }:
    mkPipeline { inherit class extraState; } { inherit self ctx; };

  resolveModule = import ./resolve.nix { inherit lib den; };
  inherit (resolveModule) wrapCollectedClasses;
  fxResolve = resolveModule.fxResolve mkPipeline;
  fxResolveWithPaths = resolveModule.fxResolveWithPaths mkPipeline;
  fxResolveImports = resolveModule.fxResolveImports mkPipeline;
in
{
  inherit
    composeHandlers
    defaultHandlers
    defaultState
    mkPipeline
    mkScopeId
    fxFullResolve
    fxResolve
    fxResolveWithPaths
    fxResolveImports
    wrapCollectedClasses
    ;
}
