# Typed attributes

A two-host fleet whose services, hosts and users share three typed Den
attributes (`den.attributes`): the ports each service listens on, the paths
that must survive a reboot, and the backup jobs to run. Den checks every value
against its attribute's type where it's emitted and fills in the type's
defaults.

- Read the walkthrough: https://den.denful.dev/tutorials/typed-attributes/
- Read the guide: https://den.denful.dev/guides/typed-attributes/

```console
nix flake update den
nix eval .#nixosConfigurations.igloo.config.networking.firewall.allowedTCPPorts
```

To see a type error, set `typedAttributesDemo.showTypeError = true;` in a
module (see [modules/show-type-error.nix](modules/show-type-error.nix)) and
evaluate `iceberg`.
