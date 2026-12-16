# A github lock node's source. The copy through `builtins.path` registers the tree in the store: upstream
# Nix leaves a bare `fetchTarball` result unregistered, and after `tarball-ttl` re-checks its URL on
# every eval (#808). Once registered, the hash-pinned fetch returns the store path without the network.
locked:
let
  tarball = builtins.fetchTarball {
    url = "https://github.com/${locked.owner}/${locked.repo}/archive/${locked.rev}.tar.gz";
    sha256 = locked.narHash;
  };
in
# The fetch result, not the copy: under Determinate's lazy trees a read-only eval can't read the copy.
builtins.seq (builtins.path {
  name = "source";
  sha256 = locked.narHash;
  path = tarball;
}) tarball
