# User-side assignment options for `den.users.<n>.hosts`.
{ lib, ... }:
{
  options.den.predicates = lib.mkOption {
    description = ''
      Named predicates for `den.users.<n>.hosts` entries (`den.lib.cond.predicate "<name>"`):
      `{ host, user, ... }: <bool>`, where `host` is the host and `user` the registry user.
      A predicate should read only their declared fields.
    '';
    type = lib.types.attrsOf (lib.types.uniq lib.types.raw);
    default = { };
  };

  options.den.migrations.anonymous-predicates.suppressWarnings = lib.mkOption {
    description = "Silence the warning for an inline function in `den.users.<n>.hosts`. Never silences an error.";
    type = lib.types.bool;
    default = false;
  };
}
