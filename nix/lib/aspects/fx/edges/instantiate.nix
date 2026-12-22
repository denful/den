# instantiate.nix — the flake-output T-arm edge constructor (spec §2: T = a
# flake-output path). An instantiate spec delivers a host/home's collected class
# content to a flake-output attrpath (nixosConfigurations.<name>, etc.). Unlike
# the entity-root T-arm (default fold / routes / provides), the flake-output arm
# carries its OWN edge-construction rules — notably @system disambiguation for
# colliding output names — which are T-arm-LOCAL, never general materializer
# steps (spec §2 "the flake-output arm carries its own edge-construction rules").
#
# Both the read-only oracle (edge-trace.nix) and production (resolve.nix
# applyInstantiates) source their flake-output descriptors from HERE, so they can
# never disagree on the @system rule (spec §3a convergence). Production maps the
# disambiguated descriptors to lazy instantiate thunks; the oracle maps them to
# edge records. Neither path touches spec.instantiate — only path + system
# metadata — so the descriptor build is laziness-safe (the thunk tree the
# materializer builds, resolve.nix:instantiateConfigs, is what forces instantiate
# on output ACCESS).
{ lib, ... }:
let
  # spec → output descriptor { path; system; spec }, or [] when the spec has no
  # output (intoAttr empty). path = [ "flake" ] ++ intoAttr.
  specDescriptor =
    spec:
    let
      hasOutput = (spec.intoAttr or [ ]) != [ ];
    in
    if !hasOutput then
      [ ]
    else
      [
        {
          path = [ "flake" ] ++ spec.intoAttr;
          system = spec.system or null;
          inherit spec;
        }
      ];

  # All output descriptors for a flat instantiate-spec list.
  specDescriptors = specs: lib.concatMap specDescriptor specs;

  # @system disambiguation (the T-arm-local rule). Entries colliding on the same
  # output path are resolved:
  #   - DIFFERENT systems  → qualify each output name with @system so both are
  #     accessible (e.g. homeConfigurations."ben@x86_64-linux"). Without this,
  #     lib.recursiveUpdate would deep-merge two independent module-system
  #     evaluations and corrupt both.
  #   - SAME entity via multiple policy paths (e.g. fleet + direct) → dedup,
  #     keeping the last (lib.warn on collision). The kept modules are compatible.
  #   - After @system qualification, two DISTINCT entities on one system still
  #     share name@system: refused, since merging them grafts one evaluation onto
  #     the other. A repeat of the same entity is kept once.
  #
  # Returns the disambiguated descriptor list (path possibly @system-qualified).
  # Inspects path + system metadata ONLY — never spec.instantiate (laziness-safe).
  disambiguate =
    descriptors:
    let
      pathStr = builtins.concatStringsSep ".";
      groupByPath = builtins.foldl' (
        acc: entry:
        let
          key = pathStr entry.path;
        in
        acc // { ${key} = (acc.${key} or [ ]) ++ [ entry ]; }
      ) { };
      grouped = groupByPath descriptors;
      # Entity identity, read only when entries collide.
      identity = e: e.spec.id_hash or e.spec.name or null;
      kindOf =
        entries:
        let
          prefixes = lib.unique (map (e: lib.head (lib.splitString ":" (e.spec.id_hash or ""))) entries);
        in
        if prefixes == [ "host" ] then
          "hosts"
        else if prefixes == [ "home" ] then
          "homes"
        else
          "entities";
      keepOneEntity =
        key: entries:
        if builtins.length (lib.unique (map identity entries)) <= 1 then
          [ (lib.last entries) ]
        else
          let
            nameList = builtins.sort (a: b: a < b) (lib.unique (map (e: e.spec.name or "<unnamed>") entries));
            quoted = map (n: "`${n}`") nameList;
          in
          throw "den: ${kindOf entries} ${lib.concatStringsSep " and " quoted} both publish ${key}, so one configuration would be merged into the other; give all but one of them their own intoAttr";
      resolveGroup =
        _: entries:
        if builtins.length entries <= 1 then
          entries
        else
          let
            systems = map (e: e.system or null) entries;
            uniqueSystems = lib.unique systems;
            isMultiSystem = builtins.length uniqueSystems > 1;
          in
          if isMultiSystem then
            let
              qualified = map (
                e:
                let
                  basePath = lib.init e.path;
                  baseName = lib.last e.path;
                in
                e // { path = basePath ++ [ "${baseName}@${e.system}" ]; }
              ) entries;
            in
            lib.concatLists (lib.mapAttrsToList keepOneEntity (groupByPath qualified))
          else
            let
              entry = lib.last entries;
            in
            lib.warnIf (builtins.length entries > 1)
              "den: multiple instantiate specs target ${builtins.concatStringsSep "." entry.path} on ${
                if entry.system != null then entry.system else "unknown"
              }; keeping last"
              [ entry ];
    in
    lib.concatLists (lib.mapAttrsToList resolveGroup grouped);
in
{
  inherit specDescriptors disambiguate;
}
