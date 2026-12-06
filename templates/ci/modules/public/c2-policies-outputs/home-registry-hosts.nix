# `den.users.<n>.hosts` is the registry's assignment metadata: it reaches neither a host's user nor
# a standalone home's user, whatever the user schema.
{ denTest, lib, ... }:
let
  h = "x86_64-linux";
  userOf = den: name: den.homes.${h}.${name}.user;
in
{
  flake.tests.home-registry-hosts = {

    test-host-user-has-no-hosts = denTest (
      { den, ... }:
      {
        den.hosts.${h}.igloo = { };
        den.users.tux.hosts = [ "igloo" ];
        expr = den.hosts.${h}.igloo.users.tux ? hosts;
        expected = false;
      }
    );

    test-plain-home-user-has-no-hosts = denTest (
      { den, ... }:
      {
        den.hosts.${h}.igloo = { };
        den.users.tux = {
          hosts = [ "igloo" ];
          email = "tux@example.com";
        };
        den.homes.${h}.tux = { };
        expr = {
          hasHosts = (userOf den "tux") ? hosts;
          inherit (userOf den "tux") email;
        };
        expected = {
          hasHosts = false;
          email = "tux@example.com";
        };
      }
    );

    test-plain-home-strict-user = denTest (
      { den, ... }:
      {
        den.schema.user.isStrict = true;
        den.hosts.${h}.igloo = { };
        den.users.tux.hosts = [ "igloo" ];
        den.homes.${h}.tux = { };
        expr = {
          hasHosts = (userOf den "tux") ? hosts;
          inherit (userOf den "tux") userName;
        };
        expected = {
          hasHosts = false;
          userName = "tux";
        };
      }
    );

    test-plain-home-user-without-hosts = denTest (
      { den, ... }:
      {
        den.users.tux.email = "tux@example.com";
        den.homes.${h}.tux = { };
        expr = {
          hasHosts = (userOf den "tux") ? hosts;
          inherit (userOf den "tux") email userName;
        };
        expected = {
          hasHosts = false;
          email = "tux@example.com";
          userName = "tux";
        };
      }
    );
  };
}
