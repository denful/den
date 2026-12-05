# Effect handler: compile-forward
# Extracts forward spec from aspect payload, classifies tier, registers route.
# Resumes [] — forwards bypass dedup + constraints.
{ lib, ... }:
let
  inherit (import ./state-util.nix) scopedAppend;
in
{
  compileForwardHandler = {
    "compile-forward" =
      { param, state }:
      let
        spec = param.aspect.meta.__forward;
        scope = state.currentScope;

        # Tier 1 classification: simple forwards with source modules already
        # in the current pipeline's scopedClassImports can become routes.
        isSimpleSpec = spec.canDirectImport && !spec.needsAdapter && !(spec.evalConfig or false);
        sourceScopeHandlers = spec.sourceAspect.__scopeHandlers or { };
        sourceIsLocal = sourceScopeHandlers == { };
        scopeClasses = (state.scopedClassImports null).${scope} or { };
        sourceAlreadyCollected = scopeClasses ? ${spec.fromClass};
        isTier1 = isSimpleSpec && sourceIsLocal && sourceAlreadyCollected;

        # Tier 1: simple route shape (backward compatible).
        simpleRoute = {
          inherit (spec) fromClass intoClass;
          path = spec.staticIntoPath;
          guard = null;
          adaptArgs = null;
          sourceScopeId = scope;
        }
        // lib.optionalAttrs (spec ? receiver) { inherit (spec) receiver; };

        # Complex: full forward spec as route with __complexForward marker.
        complexRoute = spec // {
          sourceScopeId = scope;
          __complexForward = true;
          # A source with no identity is keyed by the forward's declaration:
          # the walk names it from the declaring aspect and its includes
          # index, so two declarations stay apart while one declaration
          # reached twice keeps one key and dedupes. A fanned copy's name also
          # carries its ctxId; that is dropped so the copy keys as the same
          # declaration does at the entity's own scope, which shadows it.
          adapterKey = if spec.anonSource then "${spec.adapterKey}<@${declaration}" else spec.adapterKey;
        };
        declaration =
          let
            name = param.aspect.name or "<anon>";
            c = param.aspect.__ctxId or null;
          in
          if c == null then name else lib.replaceStrings [ "/{${c}}" "/${c}" ] [ "" "" ] name;

        route = if isTier1 then simpleRoute else complexRoute;
      in
      {
        resume = [ ];
        state = scopedAppend state "scopedRoutes" scope route;
      };
  };
}
