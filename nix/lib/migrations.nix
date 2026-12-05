# Migration windows (#694). Each ends on its removal date: a scheduled release
# then removes the migration and leaves its flag as a throwing stub for one
# release. One date, read by every message and the docs.
{ config, ... }:
let
  removalDate = "2027-01-01";
in
{
  inherit removalDate;

  # Every resolved entity passes through this, so a config that still sets an
  # ended migration's flag is stopped with what to do.
  # `or`: den used as a library evaluates without these options.
  checkEnded =
    value:
    if (config.den.migrations.user-host-content.acknowledged or null) != null then
      throw "den: den.migrations.user-host-content.acknowledged: the #694 migration ended on ${removalDate}; remove this setting"
    else
      value;
}
