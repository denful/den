{
  lib,
  den,
  ...
}:
let
  # meta.aspect-chain is null for an aspect that hasn't set its own chain yet
  # (e.g. an inline includes literal — see aspectMeta in types.nix). Callers
  # here build ON TOP of the chain (this aspect's own identity, or a child's
  # prefix); that is a computation, not a check for root, so null and root
  # both contribute the empty chain.
  ownChain =
    a:
    let
      c = a.meta.aspect-chain or null;
    in
    if c == null then [ ] else c;

  aspectPath =
    a: ownChain a ++ [ (a.name or "<anon>") ] ++ lib.optional (a ? __ctxId) "{${a.__ctxId}}";

  pathKey = path: lib.concatStringsSep "/" path;

  # Composed: aspectPath → pathKey in one call.
  key = a: pathKey (aspectPath a);

  # Base identity without the {ctxId} instance suffix: provider chain + name.
  # The pretty, stable fully-qualified name (e.g. "roles/workstation").
  baseKey = a: pathKey (ownChain a ++ [ (a.name or "<anon>") ]);

  # True when an identity string refers to an anonymous/unresolved node.
  isAnonIdentity =
    id:
    !(den.lib.aspects.isMeaningfulName id) || lib.hasPrefix "<root>/" id || lib.hasInfix "/<anon>:" id;

  # Strip the {ctxId} suffix from an identity, yielding the base identity.
  stripCtxSuffix = id: lib.head (lib.splitString "/{" id);

  # Strip a definition index (`X[2]`, one module of a class key defined more
  # than once) from a base identity, yielding the aspect's own.
  stripDefIndex =
    id:
    let
      # `[<+>n]`: a carried module's index (handlers/emit-classes.nix).
      m = builtins.match "(.*)\\[(<\\+>)?[0-9]+]" id;
    in
    if m == null then id else builtins.head m;

  # The entity bindings a ctx-qualified identity carries, as { kind = name; }.
  # handlers/bind.nix fans a descendant-arg aspect by appending `@<kind>=<name>`
  # per bound child and emits EVERY instance at the same scope, so the {ctxId}
  # suffix is the only record of which entity an instance belongs to. Identities
  # with no suffix (unfanned content) bind nothing and yield { }. Every `{…}`
  # group is read: content naming an entity kind appends its own
  # `/{<kind>=<name>,…}` (emit-classes.nix entityIdSuffix) after the fan's.
  # Where two groups bind one kind, the later (innermost) one wins: an aspect
  # applied to another user inside one user's fan branch belongs to that user.
  ctxBindings =
    id:
    let
      group = part: lib.head (lib.splitString "}" part);
      pairs =
        g:
        let
          at = lib.splitString "@" g;
        in
        if builtins.length at > 1 then builtins.tail at else lib.splitString "," g;
    in
    # listToAttrs keeps the first of a repeated name, so reverse for last-wins.
    builtins.listToAttrs (
      lib.reverseList (
        builtins.concatMap (
          pair:
          let
            kv = lib.splitString "=" pair;
          in
          lib.optional (builtins.length kv == 2) {
            name = builtins.head kv;
            value = lib.elemAt kv 1;
          }
        ) (builtins.concatMap (part: pairs (group part)) (builtins.tail (lib.splitString "/{" id)))
      )
    );

  # A position as one opaque string: its JSON, so `a1.c.k` and `a1."c/k"`
  # stay apart, with `{` escaped, so no name in it reads as the start of a
  # ctx part ("/{") that stripCtxSuffix would cut. Injective: `{` written
  # as JSON's own escape for it.
  positionKey = path: builtins.replaceStrings [ "{" ] [ "\\u007b" ] (builtins.toJSON path);

  tombstone = resolved: extra: {
    name = "~${resolved.name or "<anon>"}";
    meta =
      (resolved.meta or { })
      // {
        excluded = true;
        originalName = resolved.name or "<anon>";
      }
      // extra;
    includes = [ ];
  };

  # The flat, scope-agnostic membership set: union of every per-scope bucket.
  # `pathSetByScope` is the single source of truth; consumers that don't care
  # about scope (structural hasAspect, capture) derive the flat view from it
  # instead of a separately-maintained flat field.
  flattenPathSetByScope = pbs: lib.foldl' (a: b: a // b) { } (builtins.attrValues pbs);

  collectPathsHandler = {
    "resolve-complete" =
      { param, state }:
      let
        isExcluded = param.meta.excluded or false;
        # The entity root (host/user/home) carries __entityKind. It is indexed
        # in pathSetByScope but excluded from resolvedNodes — an entity is not
        # one of its own aspects.
        isEntityRoot = param ? __entityKind;
        path = aspectPath param;
        nodeKey = pathKey path;
        # Also store base path (without ctxId) so hasAspect can match
        # without needing to know the specific context instance.
        nodeBaseKey = baseKey param;
      in
      {
        resume = param;
        state =
          state
          // lib.optionalAttrs (!isExcluded) {
            # The per-scope path set is the SINGLE membership record. Each node is
            # indexed under its currentScope by BOTH the ctx-qualified nodeKey and
            # the base key (without {ctxId}). The flat, scope-agnostic set some
            # consumers need is just the union of these buckets
            # (flattenPathSetByScope) — no separate flat field. Conditional guards
            # read a scope-restricted union (currentScope + ancestors, #613); the
            # entity-surface projected hasAspect reads one bucket by id_hash and
            # only the base key (the extra nodeKey entry is inert there).
            pathSetByScope =
              _:
              let
                prev = (state.pathSetByScope or (_: { })) null;
                scope = state.currentScope;
                scopeSet = prev.${scope} or { };
              in
              prev
              // {
                ${scope} =
                  scopeSet
                  // {
                    ${nodeKey} = true;
                  }
                  // lib.optionalAttrs (nodeBaseKey != nodeKey) {
                    ${nodeBaseKey} = true;
                  };
              };
          }
          // lib.optionalAttrs (!isExcluded && !isEntityRoot) {
            # Full resolved nodes keyed by unique (ctx-qualified) identity, for
            # host.aspects. Stored behind the state thunk so a deepSeq of state
            # never forces the node's class-content bodies (the lambda is WHNF);
            # only reading host.aspects materializes name/meta/identity.
            resolvedNodes =
              _:
              (state.resolvedNodes or (_: { })) null
              // {
                ${nodeKey} = param;
              };
          };
      };
  };

in
{
  inherit
    ownChain
    aspectPath
    pathKey
    key
    baseKey
    isAnonIdentity
    stripCtxSuffix
    stripDefIndex
    ctxBindings
    positionKey
    tombstone
    flattenPathSetByScope
    collectPathsHandler
    ;
}
