{ den, lib, ... }:
let
  forwardItem =
    {
      item,
      guard ? null,
      adaptArgs ? null,
      adapterModule ? null,
      evalConfig ? false,
      ...
    }@fwd:
    let
      fromClass = fwd.fromClass item;
      classForwardTo = (den.classes.${fromClass} or { }).forwardTo or null;
      intoClass =
        if fwd ? intoClass then
          fwd.intoClass item
        else if classForwardTo != null then
          classForwardTo.class
        else
          throw "forward: no intoClass for fromClass=${fromClass}";
      intoPath =
        if fwd ? intoPath then
          fwd.intoPath item
        else if classForwardTo != null then
          classForwardTo.path or [ ]
        else
          [ ];
      mapModule = (fwd.mapModule or (_: lib.id)) item;

      intoPathArgs = if lib.isFunction intoPath then lib.functionArgs intoPath else { };
      intoPathFn = if lib.isFunction intoPath then intoPath else _: intoPath;
      staticIntoPath = if lib.isFunction intoPath then [ ] else intoPath;

      rawAspect = if fwd ? fromAspect then fwd.fromAspect item else item.resolved or item;
      sourceAspect =
        if fwd ? fromCtx && builtins.isAttrs rawAspect && !(builtins.isFunction rawAspect) then
          let
            ctx = fwd.fromCtx item;
            inherit (den.lib.aspects.fx.handlers) constantHandler;
          in
          rawAspect
          // {
            __scopeHandlers = (rawAspect.__scopeHandlers or { }) // constantHandler ctx;
          }
        else
          rawAspect;

      freeformMod = {
        config._module.freeformType = lib.types.lazyAttrsOf lib.types.unspecified;
      };

      adapterMods = [
        freeformMod
        (
          if lib.isFunction adapterModule then
            adapterModule item
          else if builtins.isAttrs adapterModule then
            adapterModule
          else
            { }
        )
      ];

      # The source aspect is part of a forward's identity: routes dedupe and the
      # guarded adapter declares `den.fwd.<adapterKey>` on this key, so two
      # forwards differing only in `fromAspect` must not share it. A source
      # with no identity of its own (an inline attrset, a bare function) is
      # keyed by the forward's declaration instead, in compile-forward.
      sourceKey = den.lib.aspects.fx.identity.baseKey rawAspect;
      anonSource = fwd ? fromAspect && den.lib.aspects.fx.identity.isAnonIdentity sourceKey;
      adapterKey =
        lib.concatStringsSep "/" (
          [
            fromClass
            intoClass
          ]
          ++ staticIntoPath
        )
        + lib.optionalString (fwd ? fromAspect && !anonSource) "<${sourceKey}";

      guardArgs = if guard == null then { } else lib.functionArgs guard;
      guardFn =
        if guard == null then
          _: lib.id
        else
          args:
          let
            res = guard args;
          in
          if lib.isFunction res then
            res item
          else
            assert builtins.isBool res;
            lib.optionalAttrs res;

      adaptArgsFn =
        args:
        if adaptArgs == null then
          args
        else
          let
            res = adaptArgs args;
          in
          if lib.isFunction res then res item else res;
      adaptArgv = if adaptArgs == null then { } else lib.functionArgs adaptArgs;

      extraArgsFor = args: builtins.removeAttrs (adaptArgsFn args) (builtins.attrNames args);
      canDirectImport = adapterModule == null;

      needsAdapter =
        guard != null || adaptArgs != null || adapterModule != null || builtins.isFunction intoPath;
      needsTopLevelAdapter = needsAdapter && intoPath == [ ];
    in
    {
      includes = [ ];
      meta.__forward = {
        inherit
          fromClass
          intoClass
          evalConfig
          freeformMod
          sourceAspect
          mapModule
          staticIntoPath
          needsAdapter
          needsTopLevelAdapter
          adapterKey
          anonSource
          guardFn
          guardArgs
          intoPathArgs
          intoPathFn
          adaptArgsFn
          adaptArgv
          adapterMods
          extraArgsFor
          canDirectImport
          ;
      }
      // lib.optionalAttrs (fwd ? receiver) { inherit (fwd) receiver; };
    };

  forwardEach = fwd: {
    includes = map (item: forwardItem (fwd // { inherit item; })) fwd.each;
  };

in
{
  inherit forwardEach forwardItem;
}
