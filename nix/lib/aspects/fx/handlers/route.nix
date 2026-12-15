# Effect handler: register-route
# Registers route specs with scope-aware dedup.
{
  lib,
  den ? { },
  ...
}:
let
  inherit (import ./state-util.nix) scopedAppend;

  # Canonical route dedup identity. Shared with the spawn-node merge of
  # parent-pipeline routes — both sides must key routes identically or
  # dedup silently diverges.
  routeKey =
    fallbackScope: r:
    "${r.fromClass or "?"}>${r.intoClass or "?"}@${r.sourceScopeId or fallbackScope}/${
      lib.concatStringsSep "/" (r.path or [ ])
    }"
    # mutual-provider registers one route per provider at a scope (#694).
    + lib.optionalString ((r.__fromProvenance or null) != null) "#${r.__fromProvenance}";

  registerRouteHandler = {
    "register-route" =
      { param, state }:
      let
        scope = state.currentScope;
        route = param // {
          sourceScopeId = param.sourceScopeId or scope;
        };
        # A route moves class content; a quirk's values never travel that way.
        quirk = lib.findFirst (c: (den.attributes or { }) ? ${c}) null [
          (route.fromClass or "")
          (route.intoClass or "")
        ];
        key =
          if quirk != null then
            throw ''
              den: the route from `${route.fromClass or "?"}` to `${route.intoClass or "?"}` names den.attributes.${quirk}. Routes move class content only; they can't move Den attribute values.
              To send a user's `${quirk}` values to its host, expose them from the user: `pipe.from "${quirk}" [ pipe.expose ]`. Or read `${quirk}` in the user's own host-class module, which reaches the host under user-aspects.
            ''
          else
            routeKey scope route;
        registeredRoutes = (state.registeredRouteKeys or (_: { })) null;
        alreadyRegistered = registeredRoutes ? ${key};
      in
      {
        resume = null;
        state =
          # Stood down because a transition default already carries its
          # content (#694): never delivered, only read by the migration
          # warning (provenance.nix locsOf).
          if route.__standDown or false then
            scopedAppend state "scopedStandDowns" scope route
          else if alreadyRegistered then
            state
          else
            scopedAppend state "scopedRoutes" scope route
            // {
              registeredRouteKeys = _: registeredRoutes // { ${key} = true; };
            };
      };
  };
in
{
  inherit registerRouteHandler routeKey;
}
