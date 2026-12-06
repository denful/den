# Effect handler: emit-classes
# Iterates class keys and sends emit-class per module element.
{
  lib,
  den,
  ...
}:
let
  inherit (den.lib) fx;
  inherit (den.lib.aspects.fx) argClass identity;
  inherit (den.lib.aspects.fx.contentUtil)
    splitListDefs
    unwrapContentValuesList
    unwrapContentValuesAll
    ;
  inherit (den.lib.schemaUtil) schemaEntityKindsSet;

  inherit (den.lib.aspects.fx.aspect) ctxFromHandlers;

  # Content is per-instance when the aspect is a fan instance itself, or when
  # its function took an entity a fan instance above it bound (a `{ user }:`
  # child of a fanned `{ user }:` parent): every instance emits at the same
  # scope, and only the {ctxId} suffix keeps them apart. An arg the instance
  # did not bind (`host` under a user fan) is the same for every instance, so
  # that content still collapses to one.
  isContextDep =
    aspect: _ctx:
    let
      resolvedArgs = aspect.__parametricResolvedArgs or [ ];
      bound = den.lib.aspects.fx.identity.ctxBindings "/{${aspect.__ctxId or ""}}";
    in
    builtins.any (ak: bound ? ${ak}) resolvedArgs || (aspect.meta.contextDependent or false);

  # Entity kinds a class-content module NAMES as function args AND that are
  # present in the emitting scope's context. Such content is per-instance of
  # those entities: key its identity by them so it neither over-collapses nor
  # over-fans.
  #   - `nixos = { user, ... }:`  → keyed {user=<u>}  → fans per user (the bug
  #     this fixes: a static user-scoped aspect's host-class content used to
  #     collapse N users → 1 at the shared host merge).
  #   - `nixos = { host, ... }:`  → keyed {host=<h>}  → dedups across every scope
  #     the aspect is delivered from (host scope + the user scopes it reaches via
  #     home content), so host-targeted content stays one module.
  #   - `nixos = { persist, ... }:` / `_:` (no entity kind) → no suffix → singular
  #     (shared infra aspects like impermanence keep deduping; no double option
  #     declaration).
  # Relies on the emit ctx being the authoritative scope context (see handler) —
  # otherwise `ctx ? <kind>` is unreliable and the keying is path-dependent.
  namedEntityArgs =
    ctx: module:
    if builtins.isFunction module then
      builtins.filter (a: (schemaEntityKindsSet ? ${a}) && (ctx ? ${a})) (
        builtins.attrNames (builtins.functionArgs module)
      )
    else
      [ ];

  # Per-instance identity suffix for the named entity kinds, e.g.
  # "/{host=cortex,user=sini}". Empty when the content names no entity kind.
  # attrNames is already sorted, so the suffix is deterministic.
  entityIdSuffix =
    ctx: args:
    if args == [ ] then
      ""
    else
      "/{" + lib.concatStringsSep "," (map (a: "${a}=${ctx.${a}.name or "?"}") args) + "}";

  schema = den.schema or { };

  # The contexts a class module emits under at a scope. A module requiring an
  # entity kind that is a strict DESCENDANT of the scope's kind, and absent from
  # ctx (a host-scope `nixos = { user, ... }:`), emits once per instance of that
  # kind, bound in ctx; with no instance it emits nothing. Only that module
  # fans: the aspect's other content stays at the scope (#629). Kinds fan
  # shallowest first, so a transitive descendant enumerates off its bound
  # parent; one whose parent is not reachable stays missing, and the module
  # stays unsatisfied, as before. `fan` lists the kinds bound for this context.
  fanKinds =
    { ctx, scopeKind }:
    module:
    let
      args = if builtins.isFunction module then builtins.functionArgs module else { };
    in
    builtins.filter (
      a:
      !args.${a}
      && schemaEntityKindsSet ? ${a}
      && !(ctx ? ${a})
      && argClass.isDescendantOf schema scopeKind a
    ) (builtins.attrNames args);

  fanContexts =
    { ctx, scopeKind }:
    module:
    let
      missing = fanKinds { inherit ctx scopeKind; } module;
      expand =
        acc: kinds:
        let
          fanable = builtins.filter (k: acc.ctx ? ${argClass.parentKindOf schema scopeKind k}) kinds;
          k = builtins.head fanable;
          parent = acc.ctx.${argClass.parentKindOf schema scopeKind k};
        in
        if fanable == [ ] then
          [ acc ]
        else
          builtins.concatMap (
            child:
            expand {
              ctx = acc.ctx // {
                ${k} = child;
              };
              fan = acc.fan ++ [ { inherit k child; } ];
            } (builtins.filter (x: x != k) kinds)
          ) (argClass.childrenOf parent k);
    in
    if missing == [ ] then
      [
        {
          inherit ctx;
          fan = [ ];
        }
      ]
    else
      expand {
        inherit ctx;
        fan = [ ];
      } missing;

  emitClassEntry =
    {
      class,
      identity,
      module,
      ctx,
      aspectPolicy,
      globalPolicy,
      isContextDependent,
      sharedFanOutFor ? null,
      defPos ? null,
      contentIdentity ? null,
      contentClass ? class,
      contentNode ? null,
      contentTail ? null,
      contentBase ? null,
      nodeKey ? null,
      nodePath ? null,
      slotted ? false,
    }:
    fx.send "emit-class" (
      {
        inherit
          class
          identity
          module
          ctx
          aspectPolicy
          globalPolicy
          isContextDependent
          ;
        __rawEntry = true;
      }
      // lib.optionalAttrs (sharedFanOutFor != null) { inherit sharedFanOutFor; }
      // lib.optionalAttrs (defPos != null) { inherit defPos; }
      // lib.optionalAttrs (contentIdentity != null) {
        inherit
          contentIdentity
          contentClass
          contentTail
          contentBase
          ;
      }
      // lib.optionalAttrs (contentNode != null) { inherit contentNode contentTail; }
      # Which node emitted this, read only to settle carried content's keys.
      // {
        inherit nodeKey nodePath slotted;
      }
    );

  # A class key's definitions, split by the position each was first merged at
  # (types.nix `__origin`). A definition an alias carries from another position
  # is that position's content, so its group is keyed as the original keys it
  # and the module system applies it once however many positions reach it
  # (#814). The node itself, its location and the definitions written at it
  # stay positional. Only a node at its own position splits: one that carries
  # another's identity (a root alias) already emits under that identity.
  originGroups =
    aspect: nodeIdentity: k:
    let
      raw = aspect.${k};
      nodeChain = aspect.__aspectChain or null;
      own = nodeChain ++ [ k ];
      isWrapper = v: builtins.isAttrs v && v ? __contentValues;
      # A bare value (a class function) has no definition list of its own, and
      # re-merging the node as an include wraps it under the node's position.
      # The one node definition holding it still records where it was written.
      holders = builtins.filter (cv: builtins.isAttrs cv.value && cv.value ? ${k}) (
        aspect.__contentValues or [ ]
      );
      holder = builtins.head holders;
      # List definitions of a nested key are concatenated into one bare list
      # (types.nix mergeByKey), which keeps no definitions of its own: each is
      # still the one node definition holding it.
      listDefs =
        builtins.length holders > 1
        && builtins.all (h: h ? __origin && builtins.isList h.value.${k}) holders;
      cvs =
        if listDefs then
          map (
            h:
            {
              value = h.value.${k};
              __origin = h.__origin ++ [ k ];
            }
            // builtins.intersectAttrs {
              __originNs = null;
              __originOrd = null;
            } h
          ) holders
        else if builtins.length holders == 1 && holder ? __origin && !(isWrapper holder.value.${k}) then
          [
            {
              value = raw;
              __origin = holder.__origin ++ [ k ];
              __originNs = holder.__originNs or [ ];
              __originOrd = holder.__originOrd or null;
            }
          ]
        else if isWrapper raw then
          raw.__contentValues
        else
          [ ];
      originOf = cv: cv.__origin or own;
      # Definitions are grouped by the position they were first merged at, as
      # the node at that position groups them, whichever container wrote them.
      groupOf = cv: { origin = originOf cv; };
      # Each definition's slots among the modules the node emits without carried
      # content when it emits one per definition: its index in the definition
      # list, empty definitions dropped and list definitions spread, as there.
      slotted =
        (lib.foldl'
          (
            acc: cv:
            let
              v = cv.value;
              n =
                if builtins.isList v then
                  builtins.length v
                else if builtins.isAttrs v && v == { } then
                  0
                else
                  1;
            in
            {
              at = acc.at + n;
              cvs = acc.cvs ++ [ (cv // { __slots = lib.genList (i: acc.at + i) n; }) ];
            }
          )
          {
            at = 0;
            cvs = [ ];
          }
          cvs
        ).cvs;
      # One definition reached twice through the same alias is one definition.
      defOf = cv: {
        origin = originOf cv;
        ns = cv.__originNs or [ ];
        ord = cv.__originOrd or null;
      };
      distinct =
        lib.foldl'
          (
            acc: cv:
            if (cv.__originOrd or null) != null && builtins.elem (defOf cv) acc.seen then
              acc
            else
              {
                seen = acc.seen ++ [ (defOf cv) ];
                cvs = acc.cvs ++ [ cv ];
              }
          )
          {
            seen = [ ];
            cvs = [ ];
          }
          slotted;
      base = identity.baseKey aspect;
      native = [
        {
          value = raw;
          contentBase = null;
          contentNode = null;
          contentClass = k;
        }
      ];
    in
    if
      nodeChain == null
      || identity.pathKey nodeChain != base
      || !(lib.hasPrefix base nodeIdentity)
      || !(builtins.any (cv: originOf cv != own) cvs)
    then
      native
    else
      map (
        g:
        let
          inherit (g) origin;
          ofOrigin = builtins.filter (cv: groupOf cv == g) distinct.cvs;
          # A namespace's positions repeat local ones, and its nodes and the
          # local ones at one path share an identity. Carried content that
          # could take the key of the other kind of node is qualified so it
          # takes neither: content written in a namespace, by the namespace;
          # a group mixing containers, by a mark no node takes; local content
          # at a path a namespace also has, by a mark of its own. Such content
          # then never dedups against its original either and applies twice:
          # the safe side.
          nss = lib.unique (map (cv: cv.__originNs or [ ]) ofOrigin);
          qualifier =
            if builtins.length nss > 1 then
              "<*>/"
            else if builtins.head nss != [ ] then
              # Encoded as the position is: a namespace's name is authored too.
              "<${identity.positionKey (builtins.head nss)}>/"
            else if (den.ful or { }) ? ${builtins.head origin} then
              "<>/"
            else
              "";
        in
        {
          value =
            if listDefs then
              lib.concatMap (cv: cv.value) ofOrigin
            else if builtins.length ofOrigin < builtins.length cvs then
              raw // { __contentValues = ofOrigin; }
            else
              raw;
          # A carried group is keyed as its origin's node keys it: that node's
          # identity under the class key it was written at. The node's own
          # group is keyed by position, which is how it keys itself.
          contentBase = if origin == own then null else qualifier + identity.positionKey (lib.init origin);
          # Unqualified, the key is settled once the walk is done: the key the
          # original node emits under if it was reached, a key of its own if it
          # was not or another node emits under the same key (wrap-classes.nix).
          contentNode = if origin == own || qualifier != "" then null else lib.init origin;
          contentClass = lib.last origin;
          slots = lib.concatMap (cv: cv.__slots) ofOrigin;
        }
      ) (lib.unique (map groupOf distinct.cvs));

  emitClassKey =
    aspect: ctx: fanCtx: aspectPolicy: globalPolicy: contextDep: nodeIdentity: k:
    let
      # Several definitions of a key are merged into one module, which would
      # hide a definition naming a kind an ancestor scope fans: it could not
      # fan here, and its per-instance copies would share one key. When one
      # does, each emits on its own, at the fanning scope and at the kind's own
      # scope alike, so a fanned copy and the descendant's own copy are keyed
      # alike.
      hasParentKind = kind: builtins.length (argClass.ancestorChain schema kind) > 1;
      namesEntity =
        m:
        builtins.any hasParentKind (namedEntityArgs ctx m)
        ||
          fanKinds {
            inherit ctx;
            inherit (fanCtx) scopeKind;
          } m != [ ];
      modulesOf =
        raw:
        let
          # A bare list is already its modules; only a wrapper's definitions are
          # split, so a list is flattened exactly once.
          defs = if builtins.isList raw then raw else splitListDefs (unwrapContentValuesAll raw);
        in
        if builtins.length defs > 1 && builtins.any namesEntity defs then
          defs
        else
          unwrapContentValuesList raw;
      # Each group emits as its origin would. A module's key must equal another's
      # only for the same definition, so the node's own modules take the index
      # (or none) their origin would give them, and carried modules take
      # positions after those: an index the node's own content never uses.
      # Where the node emits one module per definition, its own definitions do
      # too, each in the slot it has there, so a split adds no key and moves
      # none.
      groups = map (
        g:
        g
        // {
          modules =
            if g.contentBase == null && g ? slots && perDefinition then
              (if builtins.isList g.value then g.value else splitListDefs (unwrapContentValuesAll g.value))
            else
              modulesOf g.value;
        }
      ) (originGroups aspect nodeIdentity k);
      ordinal = j: n: if n > 1 then "[${toString j}]" else "";
      # Whether the node, without carried content, emits one module per
      # definition (`N[i]` for every i) or one module (`N`): the node's own
      # modules take only keys from that set, so a split never makes a key
      # the node would not have had, which an authored name could also make.
      perDefinition =
        let
          raw = aspect.${k};
          defs = if builtins.isList raw then raw else splitListDefs (unwrapContentValuesAll raw);
        in
        builtins.length defs > 1 && builtins.any namesEntity defs;
      # Carried modules are indexed in a form of their own (`[<+>i]`), which
      # stripDefIndex reads as an index of their node but an index of the
      # node's own (`[i]`), or an authored name like `k[1]`, never takes.
      carriedAt = i: "[<+>${toString i}]";
      # A carried content key places its index before the node's ctx part
      # ("/{…}") on a module that is not context-dependent: that part is
      # stripped from its key, and an index after it would go with it. A
      # context-dependent module keeps the ctx part, and its index where a node
      # puts it, so carried and original copies still meet.
      base = identity.baseKey aspect;
      ctxPart = lib.removePrefix base nodeIdentity;
      # Only reached at a split node, whose identity is its base plus ctx part.
      place =
        ctxDep: path: index:
        if ctxDep then path + ctxPart + index else path + index + ctxPart;
      entries =
        (lib.foldl'
          (
            acc: g:
            let
              n = builtins.length g.modules;
            in
            {
              carried = acc.carried + (if g.contentBase == null then 0 else n);
              list =
                acc.list
                ++ lib.imap0 (j: module: {
                  inherit module;
                  position =
                    if g.contentBase != null then
                      null
                    else if g ? slots && perDefinition then
                      "[${toString (builtins.elemAt g.slots j)}]"
                    else
                      ordinal j n;
                  carriedIndex = acc.carried + j;
                  slotted = g.contentBase == null && g ? slots && perDefinition;
                  inherit (g) contentBase contentNode;
                  contentOrdinal = ordinal j n;
                  inherit (g) contentClass;
                }) g.modules;
            }
          )
          {
            carried = 0;
            list = [ ];
          }
          groups
        ).list;
      isMulti = builtins.length entries > 1;
      mkEntry =
        idx:
        {
          module,
          position,
          carriedIndex,
          slotted,
          contentBase,
          contentNode,
          contentOrdinal,
          contentClass,
        }:
        let
          mkFanEntry =
            fc:
            let
              entityArgs = namedEntityArgs fc.ctx module;
              ctxDep = contextDep || entityArgs != [ ];
              # The collector strips the ctx part ("/{…}") from a module that
              # is not context-dependent, so its index goes before that part:
              # after it, every index would be stripped to one key and all but
              # the first module dropped.
              nodeBase = identity.stripCtxSuffix nodeIdentity;
              baseIdFor =
                if !isMulti then
                  nodeIdentity
                else if ctxDep then
                  nodeIdentity + indexOf
                else
                  nodeBase + indexOf + lib.removePrefix nodeBase nodeIdentity;
              indexOf = if position == null then carriedAt carriedIndex else position;
              suffix = entityIdSuffix fc.ctx entityArgs;
            in
            emitClassEntry {
              class = k;
              identity = baseIdFor + suffix;
              contentIdentity =
                if contentBase == null then null else place ctxDep contentBase contentOrdinal + suffix;
              inherit contentBase;
              inherit contentNode;
              contentTail = place ctxDep "" contentOrdinal + suffix;
              nodeKey = base;
              inherit slotted;
              nodePath = aspect.__aspectChain or (identity.ownChain aspect ++ [ (aspect.name or "<anon>") ]);
              inherit contentClass;
              inherit
                module
                aspectPolicy
                globalPolicy
                ;
              inherit (fc) ctx;
              # Content naming an entity kind is per-instance ⇒ keep the {…} suffix
              # through identity computation (wrap-classes.nix finalIdentity).
              isContextDependent = ctxDep;
              # Not marked as a shared fan-out when it fans per user here: it
              # carries the same key as the user's own copy, so the module system
              # applies the two once, and the R6 drop (#694 §11a), which matches
              # by key, would remove both.
              sharedFanOutFor = aspect.meta.__sharedFanOutFor or null;
              # An anonymous aspect's definition position, a stable key the
              # transition warning reads (#694 F2); its walk identity is not.
              defPos = if aspect.__walkStamped or false then builtins.unsafeGetAttrPos k aspect else null;
            };
        in
        fx.seq (
          map mkFanEntry (
            fanContexts {
              inherit ctx;
              inherit (fanCtx) scopeKind;
            } module
          )
        );
    in
    fx.seq (lib.imap0 mkEntry entries);

  # One entry per definition: quirk values accumulate at assembly, so several
  # definitions of the same pipe key on one aspect must stay separate.
  emitPipeKey =
    aspect: ctx: contextDep: nodeIdentity: k:
    let
      modules = unwrapContentValuesAll aspect.${k};
      isMulti = builtins.length modules > 1;
      mkEntry =
        idx: module:
        fx.send "emit-class" {
          class = k;
          identity = if isMulti then "${nodeIdentity}[${toString idx}]" else nodeIdentity;
          inherit module ctx;
          aspectPolicy = null;
          globalPolicy = null;
          isContextDependent = contextDep;
          __rawEntry = true;
          __isPipeEntry = true;
        };
    in
    fx.seq (lib.imap0 mkEntry modules);
in
{
  emitClassesHandler = {
    "emit-classes" =
      { param, state }:
      let
        aspect = param.aspect;
        classKeys = param.classKeys;
        pipeKeys = param.pipeKeys or [ ];
        nodeIdentity = param.identity;
        # Authoritative emit context: the scope's own context from pipeline state
        # (host + any descendant entity bindings), the SAME source bind.nix reads
        # — not the per-aspect `__scopeHandlers`, which is only populated for
        # parametric aspects / propagated includes and is ABSENT for a static
        # aspect on a static include chain (→ empty ctx → path-dependent identity
        # and the N→1 host-class collapse). The aspect's own handlers (fan-out
        # child bindings) layer on top so they still win. Child scopes only; the
        # root scope keeps the historic handler-only path (byte-stable).
        currentScope = state.currentScope or null;
        rootScopeId = state.rootScopeId or null;
        isChildScope = currentScope != null && rootScopeId != null && currentScope != rootScopeId;
        scopeCtx =
          if isChildScope then
            let
              ctxs = (state.scopeContexts or (_: { })) null;
              entityCls = ((state.scopeEntityClass or (_: { })) null).${currentScope} or null;
            in
            (ctxs.${currentScope} or { }) // lib.optionalAttrs (entityCls != null) { class = entityCls; }
          else
            { };
        ctx = scopeCtx // ctxFromHandlers (aspect.__scopeHandlers or { });
        aspectPolicy = aspect.meta.collisionPolicy or null;
        globalPolicy = den.config.classModuleCollisionPolicy or "error";
        contextDep = isContextDep aspect ctx;
        # What fanContexts needs from the scope: its entity kind.
        fanCtx = {
          scopeKind =
            if currentScope == null then
              null
            else
              ((state.scopeEntityKind or (_: { })) null).${currentScope} or null;
        };
      in
      {
        resume = fx.seq (
          (map (emitClassKey aspect ctx fanCtx aspectPolicy globalPolicy contextDep nodeIdentity) classKeys)
          ++ (map (emitPipeKey aspect ctx contextDep nodeIdentity) pipeKeys)
        );
        inherit state;
      };
  };
}
