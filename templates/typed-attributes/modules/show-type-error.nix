# A deliberately wrong value, off by default. Set
#   typedAttributesDemo.showTypeError = true;
# in any module (or flip the default below) and evaluate a host to see how Den
# reports a value that doesn't fit its attribute's type.
{ config, lib, ... }:
{
  options.typedAttributesDemo.showTypeError = lib.mkEnableOption "a servicePorts value with the wrong type";

  config = {
    # The port is a string, but servicePorts' type says `port`, a number.
    den.aspects.dns-over-tls.servicePorts = {
      service = "dns-over-tls";
      port = "853";
    };
    den.aspects.iceberg.includes = lib.mkIf config.typedAttributesDemo.showTypeError [
      config.den.aspects.dns-over-tls
    ];
  };
}
