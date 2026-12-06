{
  lib,
  den,
  ...
}:
let
  inherit (den.lib.aspects.fx) identity;
  inherit (den.lib.aspects) isMeaningfulName isSyntheticName;
  provenance = import ./provenance.nix { inherit lib; };
in
{
  checkDedupHandler = {
    "check-dedup" =
      { param, state }:
      let
        child = param;
        originalName = child.name or "<anon>";
        rawDedupKey =
          if isMeaningfulName originalName && !(isSyntheticName originalName) then
            identity.key child
          else
            null;
        scope = state.currentScope or "__unscoped";
        dedupKey = if rawDedupKey != null then "${scope}/${rawDedupKey}" else null;
        seen = (state.includeSeen or (_: { })) null;
        # The declaration that claims this identity: the source position of an
        # authored `name` binding, carried by every alias of the declaration
        # (types.nix stamps meta.__defPos; a nested key keeps its authored
        # definitions in __contentValues). A name from an attribute key has no
        # position, and one key path holds one declaration; two claims without a
        # position are never told apart and stay one aspect, as before.
        namedDefs = builtins.filter (cv: builtins.isAttrs cv.value && cv.value ? name) (
          child.__contentValues or [ ]
        );
        # The definition whose `name` wins by priority, as wrapperToAspect picks it.
        winningDef = lib.last (
          lib.filterOverrides (
            map (
              cv:
              cv
              // {
                value = cv.value.name;
                authored = cv.value;
              }
            ) namedDefs
          )
        );
        namePos =
          let
            p = if namedDefs == [ ] then null else builtins.unsafeGetAttrPos "name" winningDef.authored;
          in
          child.meta.__defPos
            or (if p == null then null else "${toString p.file}:${toString p.line}:${toString p.column}");
        claim = {
          pos = namePos;
          where =
            if namePos != null then
              "the `name` at ${namePos}"
            else
              "the attribute ${identity.baseKey child} (no explicit name)";
        };
        prior = seen.${dedupKey};
        # shortcut: one position written as a factory body is one claim, so two
        # factory calls stay first-wins; telling them apart needs their bodies.
        isRepeat = dedupKey != null && seen ? ${dedupKey};
        isDuplicate = isRepeat && (prior.held or false || prior.pos == claim.pos);
        # A different declaration is reported, not dropped. The gate throws it
        # only once the constraint check lets this aspect through, so an
        # excluded claimant neither registers nor throws, in either order.
        conflict =
          if isRepeat && !isDuplicate then
            "den: two different aspects claim the identity `${rawDedupKey}` in scope ${scope}: ${prior.where}, and ${claim.where}. Give one of them a different `name`."
          else
            null;
        # A repeat under a cross-provider include is not walked again, which
        # would apply its effects twice; it is recorded so the delivery reads
        # what its first walk emitted (handlers/provenance.nix).
        token = if isDuplicate then provenance.stackTokenOf state scope else null;
        allDeduped = (state.scopedProvenanceAspects or (_: { })) null;
        recordDeduped =
          s:
          if token == null then
            s
          else
            let
              updated = allDeduped // {
                ${scope} = (allDeduped.${scope} or { }) // {
                  ${token} = ((allDeduped.${scope} or { }).${token} or [ ]) ++ [ rawDedupKey ];
                };
              };
            in
            s // { scopedProvenanceAspects = builtins.seq (builtins.attrNames updated) (_: updated); };
      in
      {
        resume = {
          inherit isDuplicate conflict;
          # A conflicting claim is not registered, so there is nothing to unregister.
          dedupKey = if isRepeat then null else dedupKey;
        };
        state =
          if isDuplicate then
            recordDeduped state
          else if dedupKey == null || isRepeat then
            state
          else
            state
            // {
              includeSeen = _: seen // { ${dedupKey} = claim; };
            };
      };
  };
}
