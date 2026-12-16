# Entity-facing wiring lives in modules/context/has-aspect.nix.
{ lib, den, ... }:
let
  inherit (den.lib.aspects.fx) identity;
  inherit (identity) aspectPath pathKey;

  refKey =
    ref:
    if (ref ? name) && (ref ? meta) then
      pathKey (aspectPath ref)
    else if ref ? __aspectChain then
      # Nested aspect from freeform traversal — content merger sets __aspectChain
      # but not name/meta. Derive path key from the provider chain.
      pathKey ref.__aspectChain
    else
      throw "hasAspect: ref must have `name`+`meta` or `__aspectChain` (got ${builtins.typeOf ref}).";

  # Resolve tree via fx pipeline, returning the full result state. One run
  # yields both the pathSet (membership, for hasAspect) and resolvedNodes
  # (for .aspects), so callers share a single resolution per class.
  # Inlines the same root normalization as fxResolveTree (default.nix)
  # to handle raw lambdas and functor attrsets.
  resolveClassState =
    { tree, class }:
    let
      normalized = den.lib.aspects.normalizeRoot tree;
      result = den.lib.aspects.fx.pipeline.fxFullResolve {
        inherit class;
        ctx = den.lib.aspects.fx.aspect.ctxFromHandlers (
          normalized.__scopeHandlers or tree.__scopeHandlers or { }
        );
        self = normalized;
      };
    in
    result.state;

  collectPathSet =
    { tree, class }:
    identity.flattenPathSetByScope (
      ((resolveClassState { inherit tree class; }).pathSetByScope or (_: { })) null
    );

  hasAspectIn =
    {
      tree,
      class,
      ref,
    }:
    (collectPathSet { inherit tree class; }) ? ${refKey ref};

  # Projected hasAspect: pure lookup over an already-computed per-scope path
  # set (byproduct of the owning entity's production run), keyed by entity
  # identity (`id_hash`). No pipeline. `pathSetByScope`/`key` are read lazily —
  # forced only when the result boolean is scrutinised (e.g. at a class-module
  # `mkIf`, post-run).
  mkProjectedHasAspect =
    { pathSetByScope, key }:
    let
      check = ref: key != null && (pathSetByScope.${key} or { }) ? ${refKey ref};
    in
    {
      __functor = _: check;
      forClass = _class: check; # structural set is class-invariant (matches mkEntityHasAspect)
      forAnyClass = check;
    };

  # The aspects behind landed class locations (`<class>@<aspect>`) in `classes`,
  # each with every aspect on the include chain it was emitted under, so a role
  # counts through what it includes. `chains`: scope → location → chain.
  # `landed` holds `{ scope; loc; chainLoc?; }` pairs: a location's chain is
  # read only at the scope its landed copy came from, since another scope's
  # location of the same name says nothing about this entity.
  landedIds =
    {
      landed,
      classes,
      chains,
    }:
    let
      inherit (identity) stripCtxSuffix stripDefIndex;
      classOf = loc: lib.head (lib.splitString "@" loc);
      own = builtins.filter (p: lib.hasInfix "@" p.loc && builtins.elem (classOf p.loc) classes) landed;
      idOf =
        p: stripDefIndex (stripCtxSuffix (lib.concatStringsSep "@" (lib.tail (lib.splitString "@" p.loc))));
      chainsOf = p: chains.${p.scope}.${p.chainLoc or p.loc} or [ ];
    in
    lib.genAttrs (lib.unique (map idOf own ++ lib.concatMap chainsOf own)) (_: true);

  # Factored out so the empty-delivery fallback is testable without a fixture.
  __mainModuleImports =
    {
      gated,
      delivered,
      rooted,
    }:
    if gated && delivered != null then delivered else rooted;

  # The finalized (late) hasAspect over the fleet landing index: is ref's
  # content, or that of an aspect it includes, in the entity's own evaluation
  # in that class. `landing` is the entity's index entry: a root entity's
  # (`forClass`), or one below a root (`landed` in its `classes`).
  __mkLateHasAspect =
    {
      landing,
      chains,
      classes,
    }:
    let
      landedFor = c: if landing ? forClass then landing.forClass c else landing.landed;
      idsFor = lib.genAttrs classes (
        c:
        landedIds {
          landed = landedFor c;
          classes = [ c ];
          inherit chains;
        }
      );
      # A quirk contribution has no class of its own; it lands in the entity
      # whose scope collects it, so it counts under each of the entity's classes.
      quirkNames = builtins.attrNames (den.attributes or { });
      quirkIds = landedIds {
        landed =
          if landing ? ownForClass then lib.concatMap landing.ownForClass quirkNames else landing.landed;
        classes = quirkNames;
        inherit chains;
      };
      check =
        c: ref: builtins.elem c classes && (idsFor.${c} ? ${refKey ref} || quirkIds ? ${refKey ref});
    in
    {
      __functor = _: check (lib.head classes);
      forClass = check;
      forAnyClass = ref: lib.any (c: check c ref) classes;
    };

  # Augment a resolved node with its identity accessors for .aspects callers.
  # Shallow: every node already appears as its own flat entry, so children
  # reached via `.includes` are also present (augmented) at top level.
  augment =
    node:
    let
      baseId = identity.baseKey node;
    in
    node
    // {
      # Base FQN, ctx-stripped — pretty + stable (e.g. "roles/workstation").
      identity = baseId;
      # Full unique key incl {ctxId} — distinguishes anonymous instances.
      identityKey = identity.key node;
      # Named only if neither the node's own name nor any provider-chain segment
      # is an anonymous/synthetic sentinel. isMeaningfulName catches an exact
      # "<anon>"/"<function body>"/"[definition …]" name; the infix guards catch
      # nested anonymous instances like "roles/dev/<anon>:3" (whose name
      # "<anon>:3" slips past isMeaningfulName), so consumers can filter on it.
      isNamed =
        den.lib.aspects.isMeaningfulName (node.name or "<anon>")
        && !(lib.hasInfix "<anon>" baseId)
        && !(lib.hasInfix "<function body>" baseId);
    };

  mkEntityHasAspect =
    {
      tree,
      primaryClass,
      classes,
    }:
    let
      # One resolution per unique class, shared between membership (pathSet)
      # and the node list (resolvedNodes).
      stateFor = builtins.listToAttrs (
        map (c: {
          name = c;
          value = resolveClassState {
            inherit tree;
            class = c;
          };
        }) (lib.unique ([ primaryClass ] ++ classes))
      );
      pathSetFor =
        c: identity.flattenPathSetByScope (((stateFor.${c} or { }).pathSetByScope or (_: { })) null);
      nodesFor =
        c: map augment (lib.attrValues (((stateFor.${c} or { }).resolvedNodes or (_: { })) null));
      check = class: ref: (pathSetFor class) ? ${refKey ref};
    in
    {
      __functor = _: check primaryClass;
      forClass = check;
      forAnyClass = ref: lib.any (c: check c ref) classes;

      # Flat list of all resolved aspect nodes (every depth) for the primary
      # class, each augmented with .identity / .identityKey / .isNamed.
      aspects = nodesFor primaryClass;
      aspectsForClass = nodesFor;
      # Union across classes, deduped by full identity key.
      allAspects = lib.attrValues (
        builtins.listToAttrs (map (n: lib.nameValuePair n.identityKey n) (lib.concatMap nodesFor classes))
      );
    };

in
{
  inherit
    hasAspectIn
    collectPathSet
    mkEntityHasAspect
    mkProjectedHasAspect
    __mkLateHasAspect
    __mainModuleImports
    ;
}
