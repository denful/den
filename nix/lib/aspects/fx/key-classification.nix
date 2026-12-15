{
  lib,
  den,
  ...
}:
let
  # Structural keys are always handled by the pipeline itself — not
  # dispatched as class or nested aspect keys. Only the names that carry no
  # marker prefix are listed; the `__` half is a rule below.
  builtinStructuralKeys = [
    "name"
    "description"
    "meta"
    "includes"
    "excludes"
    "admits"
    "policyEnforcement"
    "provides"
    "policies"
    "into"
    "classes"
    "_module"
    "_"
  ];

  # User-extensible reserved keys via den.reservedKeys option.
  listedStructuralKeys = lib.genAttrs (builtinStructuralKeys ++ (den.reservedKeys or [ ])) (_: true);

  # A `__`-prefixed key is a pipeline internal by convention, so the registry
  # closes by RULE rather than by enumeration: every marker (__walkStamped,
  # __aspectChain, __ctxId, __contentValues, …) is structural the moment it
  # exists, not the moment someone remembers to add it here. Listing them was
  # a standing silent-drop hazard — a forgotten marker got dispatched as class
  # or nested-aspect content instead of being handled by the pipeline.
  # builtins.substring, not lib.hasPrefix: this runs for every key of every
  # aspect, and lib.hasPrefix goes through a deprecation check per call.
  isStructuralKey = k: builtins.substring 0 2 k == "__" || listedStructuralKeys ? ${k};

  # Schema registry for key classification.
  # Top-level den.classes lives outside den.schema, breaking
  # the evaluation cycle that existed when it lived inside den.schema.
  classRegistry = den.classes or { };

  # Pipe registry — pipe keys flow through emit-class but are not
  # wrapped as class modules by wrapCollectedClasses.
  pipeRegistry = den.attributes or { };

  # Check whether a value looks like class content (a module or config attrset)
  # rather than plain data.  Rejects flat-scalar attrsets like { name = "…"; }
  # that happen to sit under a key matching a registered class name.
  looksLikeClassContent =
    v:
    lib.isFunction v
    || (builtins.isAttrs v && v ? __contentValues)
    || (
      builtins.isAttrs v
      && builtins.any (k: builtins.isAttrs v.${k} || lib.isFunction v.${k}) (builtins.attrNames v)
    );

  # A nested aspect carries aspect *structure*: a registered class key (with
  # class-like content), a pipe key, or a structural aspect key
  # (includes/provides/meta/…).  Detection inspects attr NAMES only and forces
  # a sub-value solely when its name matches a registered class — never under
  # arbitrary content keys.  Forcing content here would evaluate user values
  # mid-pipeline; a value reading the flake's own `self.outputs` would then
  # re-enter the flake `self` fixpoint → infinite recursion (#580).
  #
  # Depth-1 suffices: sub-aspects are never auto-walked (see compile-static) —
  # they activate via explicit `includes`, so every nested aspect exposes a
  # recognized key at its own top level (a class key or `includes`).
  isNestedKey =
    aspect: k:
    let
      val = den.lib.aspects.fx.contentUtil.unwrapContentValuesForClassification aspect.${k};
    in
    builtins.isAttrs val
    && builtins.any (
      sk:
      isStructuralKey sk
      || pipeRegistry ? ${sk}
      || (classRegistry ? ${sk} && looksLikeClassContent val.${sk})
    ) (builtins.attrNames val);

  classifyKeys =
    targetClass: aspect:
    let
      forwardedSet = lib.genAttrs (aspect.__providesForwarded or [ ]) (_: true);
      allKeys = builtins.filter (k: !(isStructuralKey k) && !(forwardedSet ? ${k})) (
        builtins.attrNames aspect
      );
    in
    if classRegistry == { } && pipeRegistry == { } then
      {
        classKeys = allKeys;
        nestedKeys = [ ];
        unregisteredClassKeys = [ ];
        pipeKeys = [ ];
      }
    else
      let
        isPipeKey = k: pipeRegistry ? ${k};
        isClassKey = k: classRegistry ? ${k} || (targetClass != null && k == targetClass);
        pipeKeys = builtins.filter isPipeKey allKeys;
        nonPipeKeys = builtins.filter (k: !isPipeKey k) allKeys;
        classKeys = builtins.filter isClassKey nonPipeKeys;
        nonClassKeys = builtins.filter (k: !isClassKey k) nonPipeKeys;
        classified = lib.partition (isNestedKey aspect) nonClassKeys;
      in
      {
        inherit classKeys pipeKeys;
        nestedKeys = classified.right;
        unregisteredClassKeys = classified.wrong;
      };
in
{
  inherit isStructuralKey classifyKeys pipeRegistry;

  # Removed, and it cannot be aliased faithfully: `isStructuralKey` derives the
  # `__`-prefixed half BY RULE over an infinite domain, so no attrset can
  # answer `?` for it, and Nix offers no way to intercept `?`. Re-exporting the
  # listed half alone would answer false for every `__` key, which is precisely
  # the silent-drop hazard closing the registry by rule removed.
  #
  # So this throws by name instead. It is a thunk, so `inherit`ing it stays
  # quiet and the message lands at first use, which is where the caller is.
  structuralKeysSet = throw ''
    den: `keyClassification.structuralKeysSet` was removed.

    The structural-key registry is now closed by RULE, not by a listed set: any `__`-prefixed key is structural the moment it exists. A set cannot express that.

    Replace a membership test with the predicate:

      structuralKeysSet ? k   ->   isStructuralKey k

      inherit (den.lib.aspects.fx.keyClassification) isStructuralKey;
  '';
}
