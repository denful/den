{
  den,
  lib,
  inputs,
  ...
}:
{
  den.lib.nvf.package =
    pkgs: vimAspect: ctx:
    (inputs.nvf.lib.neovimConfiguration {
      inherit pkgs;
      modules = [ (den.lib.nvf.module vimAspect ctx) ];
    }).neovim;

  den.lib.nvf.module =
    vimAspect: ctx:
    let
      # a custom `vim` class that forwards to `nvf.vim`
      vimClass =
        { class, aspect-chain }:
        den.batteries.forward {
          each = lib.singleton true;
          fromClass = _: "vim";
          intoClass = _: "nvf";
          intoPath = _: [ "vim" ];
          fromAspect = _: lib.head aspect-chain;
          adaptArgs = lib.id;
        };

    in
    den.lib.aspects.fx.pipeline.fxResolve {
      class = "nvf";
      inherit ctx;
      self.includes = [
        vimClass
        vimAspect
      ];
    };
}
