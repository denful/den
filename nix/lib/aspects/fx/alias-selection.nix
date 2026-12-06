{ lib }:
let
  position =
    e:
    builtins.toJSON [
      e.scope
      e.path
      e.class
      e.location
    ];

  bucketKey =
    m:
    let
      key = m.key or null;
    in
    if key == null then
      null
    else
      builtins.toJSON [
        ((m.__denAlias.carried or null) != null)
        key
      ];

  release =
    modules:
    let
      records = builtins.filter (x: builtins.isAttrs x && x ? __denAlias) modules;
      native = builtins.listToAttrs (
        map (m: {
          name = position m.__denAlias;
          value = true;
        }) (builtins.filter (m: m.__denAlias.carried == null) records)
      );
      step =
        state: m:
        if !(builtins.isAttrs m && m ? __denAlias) then
          state // { modules = state.modules ++ [ m ]; }
        else
          let
            info = m.__denAlias;
            payload = builtins.removeAttrs m ([ "__denAlias" ] ++ lib.optional (info.carried != null) "key");
            carried = info.carried;
            repeated =
              carried != null
              && ((carried.meetsNative && native ? ${position carried}) || state.seen ? ${position carried});
          in
          if repeated then
            state
          else
            {
              modules = state.modules ++ [ payload ];
              seen = state.seen // lib.optionalAttrs (carried != null) { ${position carried} = true; };
            };
    in
    if modules == null || records == [ ] then
      modules
    else
      (lib.foldl' step {
        modules = [ ];
        seen = { };
      } modules).modules;
in
{
  inherit release bucketKey;
}
