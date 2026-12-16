# The class modules that read the attributes. Each gets an attribute's values
# as a module argument named after it. Den checks every value against the
# attribute's type as it's evaluated and fills in the type's defaults, so these
# modules use the fields without fallbacks. servicePorts entries arrive wrapped
# by pipe.withProvenance (see fleet.nix), with their fields under entry.value.
{ lib, ... }:
{
  # Each host opens the ports of the services it runs.
  den.aspects.firewall.nixos =
    { host, servicePorts, ... }:
    let
      own = map (entry: entry.value) (
        lib.filter (entry: entry.source.host.name == host.name) servicePorts
      );
      portsFor = protocol: lib.unique (map (s: s.port) (lib.filter (s: s.protocol == protocol) own));
    in
    {
      networking.firewall.allowedTCPPorts = portsFor "tcp";
      networking.firewall.allowedUDPPorts = portsFor "udp";
    };

  # Persisted paths become tmpfiles rules under /persist.
  den.aspects.persistence.nixos =
    { persist, ... }:
    let
      under = entry: path: if entry.user == null then path else "/home/${entry.user}/${path}";
      owner = entry: if entry.user == null then "root root" else "${entry.user} users";
      rules =
        entry:
        map (d: "d /persist${under entry d} 0755 ${owner entry} -") entry.directories
        ++ map (f: "f /persist${under entry f} 0600 ${owner entry} -") entry.files;
    in
    {
      systemd.tmpfiles.rules = lib.concatMap rules persist;
    };

  # Every backup target becomes a restic job. The targets are merged with //,
  # so if two values use the same name, the last one wins.
  den.aspects.backups.nixos =
    { backupTargets, ... }:
    {
      services.restic.backups = lib.mapAttrs (name: target: {
        paths = target.paths;
        repository = "/var/backup/${name}";
        passwordFile = "/etc/restic/password";
        initialize = true;
        pruneOpts = [ "--keep-daily ${toString target.keepDaily}" ];
      }) (lib.foldl' (acc: targets: acc // targets) { } backupTargets);
    };

  # Every host lists every service in the fleet, with the host that runs it.
  den.aspects.service-directory.nixos =
    { servicePorts, ... }:
    {
      environment.etc."services.json".text = builtins.toJSON (
        map (entry: entry.value // { host = entry.source.host.name; }) servicePorts
      );
    };
}
