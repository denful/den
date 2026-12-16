{ lib, den, ... }:
let
  inherit (den.lib.policy) pipe;
in
{
  den.attributes.login-users.description = "Users admitted to a host by the ACL";

  den.policies.expose-login-users = { user, ... }: [ (pipe.from "login-users" [ pipe.expose ]) ];

  den.schema.user.includes = [
    den.policies.expose-login-users
    (
      { host, user }:
      {
        name = "login-users/${user.userName}@${host.name}";
        login-users = {
          name = user.userName;
          inherit (user) groups;
        };
      }
    )
  ];

  den.aspects.wireshark.nixos =
    { login-users, lib, ... }:
    {
      programs.wireshark.enable = true;
      users.users = lib.genAttrs (map (u: u.name) login-users) (_: {
        extraGroups = [ "wireshark" ];
      });
    };
}
