{ denTest, lib, ... }:
{
  flake.tests.alias-scope-provenance.test-two-carriers-with-distinct-scope-inputs = denTest (
    { den, igloo, ... }:
    {
      den.hosts.x86_64-linux.igloo.users = {
        tux = { };
        pingu = { };
      };
      den.schema.host.includes = [ den.batteries.mutual-provider ];
      den.quirks.reviewItems.description = "Scope-local review items";
      den.aspects.tux.reviewItems = [ "tux" ];
      den.aspects.pingu.reviewItems = [ "pingu" ];

      den.aspects.source.nixos = { reviewItems, ... }: {
        boot.kernelParams = map (item: "alias-scope-${item}") reviewItems;
      };
      den.aspects.left.copy.nixos = den.aspects.source.nixos;
      den.aspects.right.copy.nixos = den.aspects.source.nixos;
      den.aspects.leftRelay.provides.to-hosts.includes = [ den.aspects.left.copy ];
      den.aspects.rightRelay.provides.to-hosts.includes = [ den.aspects.right.copy ];
      den.aspects.tux.includes = [ den.aspects.leftRelay ];
      den.aspects.pingu.includes = [ den.aspects.rightRelay ];

      expr = lib.sort lib.lessThan (
        builtins.filter (lib.hasPrefix "alias-scope-") igloo.boot.kernelParams
      );
      expected = [
        "alias-scope-pingu"
        "alias-scope-tux"
      ];
    }
  );
}
