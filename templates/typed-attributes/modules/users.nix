# Each user keeps a few paths in their home and backs up their projects.
# The values are parametric: Den passes the user, so `user.userName` is the
# login name.
{
  den.aspects.tux = {
    persist =
      { user, ... }:
      {
        user = user.userName;
        directories = [
          ".ssh"
          "projects"
        ];
        files = [ ".bash_history" ];
      };
    backupTargets =
      { user, ... }:
      {
        "${user.userName}-projects".paths = [ "/home/${user.userName}/projects" ];
      };
  };

  den.aspects.alice.persist =
    { user, ... }:
    {
      user = user.userName;
      directories = [ ".ssh" ];
    };
}
