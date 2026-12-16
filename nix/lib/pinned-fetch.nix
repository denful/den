# A github lock node's source through `builtins.path`, so the tree is registered in the store: upstream
# Nix leaves a bare `fetchTarball` result unregistered, and after `tarball-ttl` re-checks its URL on
# every eval (#808). Once registered, the hash-pinned fetch returns the store path without the network.
locked:
builtins.path {
  name = "source";
  sha256 = locked.narHash;
  path = builtins.fetchTarball {
    url = "https://github.com/${locked.owner}/${locked.repo}/archive/${locked.rev}.tar.gz";
    sha256 = locked.narHash;
  };
}
