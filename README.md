<p align="center">
  <a href="https://den.denful.dev"><img width="140" alt="Den logo" src="docs/public/den-logo.png" /></a>
</p>

<h1 align="center">Den</h1>

<p align="center"><b>Organize your Nix setup by feature.</b></p>

<p align="center">
  <a href="https://github.com/denful/den/releases"><img src="https://img.shields.io/github/v/release/denful/den?style=plastic&logo=github&color=purple" alt="Latest release"/></a>
  <a href="https://github.com/denful/den/actions"><img src="https://github.com/denful/den/actions/workflows/test.yml/badge.svg" alt="CI status"/></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/denful/den" alt="License"/></a>
</p>

<p align="center">
  <a href="https://den.denful.dev"><b>Read the docs →</b></a>&nbsp;&nbsp;&nbsp;&nbsp;
  <a href="https://matrix.to/#/#den-lib:matrix.org"><b>Matrix →</b></a>&nbsp;&nbsp;&nbsp;&nbsp;
  <a href="https://github.com/denful/den/discussions"><b>Discussions →</b></a>&nbsp;&nbsp;&nbsp;&nbsp;
  <a href="https://denful.dev/sponsor"><b>Sponsor →</b></a>
</p>

In most Nix setups, one feature is spread across several files: a line in each
machine's system config and another in each user's home config. Den keeps
everything a feature needs in one place, called an **aspect**. You choose which
machines, users and standalone homes get it, with or without flakes, and each
one receives the part that fits its **context**. That's what we mean by
**aspect-oriented, context-driven** Nix.

```nix
{ den, ... }:
{
  # One feature: the machine part and the user part, together.
  den.aspects.bluetooth = {
    nixos.hardware.bluetooth.enable = true;
    user = { pkgs, ... }: {
      packages = [ pkgs.blueman ];
    };
  };

  # Choose who gets it.
  den.aspects.igloo.includes = [ den.aspects.bluetooth ];  # a host
  den.aspects.tux.includes   = [ den.aspects.bluetooth ];  # a user
}
```

`igloo` gets Bluetooth and `tux` gets the applet.
The [docs homepage](https://den.denful.dev) builds it with you in four steps.

## Give it a spin

```console
# a NixOS VM in a QEMU window (x86_64 Linux)
nix run github:denful/den

# a MicroVM (x86_64 Linux with KVM)
nix run 'github:denful/den?dir=templates/microvm#runnable-microvm'

# a standalone Neovim (Linux or macOS)
nix run 'github:denful/den?dir=templates/nvf-standalone#my-neovim'
```

## What Den makes possible

- **One feature, one place.** Keep a feature's `nixos`, `darwin`, `homeManager`, `hjem` and `maid` (nix-maid) settings together instead of in separate files.
- **Reuse across hosts, users and projects.** Share aspects between machines, between people, and between flake and non-flake setups.
- **Context instead of conditionals.** An aspect that asks for `{ host, user }` only runs where there's a user, so many `mkIf` and `enable` switches go away.
- **Your own classes and pipelines.** Custom Nix classes, fleets, MicroVM guests, Terranix, a standalone Neovim: if it's built from Nix modules, Den can configure it.

## Principles

Four ideas, one job each:

- **Entity:** _what exists_, a host, user or home.
- **Aspect:** _what it does_, a feature that spans Nix classes.
- **Policy:** _how entities relate_, and where content goes.
- **Quirk:** _data that aspects share_, without depending on each other.

**Feature-first, not host-first.** Traditional setups start from hosts and push
modules down. Den [flips that](https://den.denful.dev/explanation/core-principles/):
features come first, and hosts pick them.

**Den works with your Nix.** You write ordinary options for NixOS, nix-darwin,
Home Manager, hjem or nix-maid, and build with the commands you already use.
Flakes and flake-parts are optional, you pick which home manager to use, if
any, and Den has no inputs of its own.

<table>
<tr>
<td valign="top">

### [Documentation](https://den.denful.dev)

**Start here**

- [What is Den?](https://den.denful.dev/overview/)
- [Installation](https://den.denful.dev/tutorials/minimal/)
- [From configuration.nix](https://den.denful.dev/guides/from-zero-to-den/)
- [From a flake](https://den.denful.dev/guides/from-flake-to-den/)
- [How Den works](https://den.denful.dev/explanation/core-principles/)

**Go further**

- [Policies](https://den.denful.dev/explanation/policies/)
- [Quirks and pipes](https://den.denful.dev/explanation/quirks-and-pipes/)
- [Custom classes](https://den.denful.dev/guides/custom-classes/)
- [User homes](https://den.denful.dev/guides/home-manager/)
- [Batteries](https://den.denful.dev/reference/batteries/)
- [Namespaces](https://den.denful.dev/guides/namespaces/)

**Project**

- [Motivation](https://den.denful.dev/motivation/)
- [What's changed](https://den.denful.dev/whats-changed/)
- [Contributing](https://den.denful.dev/contributing/)

</td>
<td valign="top">

### [Templates](https://den.denful.dev/tutorials/overview/)

- [minimal](https://den.denful.dev/tutorials/minimal/): flakes, nothing else
- [default](https://den.denful.dev/tutorials/default/): flake-parts and Home Manager
- [noflake](https://den.denful.dev/tutorials/noflake/): npins, no flakes
- [example](https://den.denful.dev/tutorials/example/): NixOS and macOS
- [microvm](https://den.denful.dev/tutorials/microvm/): a VM and its guests
- [nvf-standalone](https://den.denful.dev/tutorials/nvf-standalone/): Neovim on its own
- [flake-parts-modules](https://den.denful.dev/tutorials/flake-parts-modules/): perSystem classes

### [In the wild](https://den.denful.dev/community/)

- [`@vic`](https://github.com/vic/vix): a shared fleet, from Den's author
- [`@quasigod`](https://tangled.org/quasigod.xyz/nixconfig): namespaces and angle brackets
- [`@Gwenodai`](https://github.com/Gwenodai/nixos): naming conventions, custom classes
- [`@adda`](https://codeberg.org/Adda/nixos-config): flake-parts and Home Manager

[Search GitHub](https://github.com/search?q=den.aspects+language%3ANix&type=code)
for more.

</td>
</tr>
</table>

## What people are saying

> I'm super impressed with den so far, I'm excited to try out some new patterns that Unify couldn't easily do.\
> `@quasigod`, author of [Unify](https://codeberg.org/quasigod/unify)

> Thanks for the awesome library and the support for non-flakes... it's positively brilliant! I really hope this gets wider adoption.\
> `@vczf`, in [`#den-lib:matrix.org`](https://matrix.to/#/#den-lib:matrix.org)

> Den is a playground for some very advanced concepts... some of its ideas will play a role in future Nix areas. There are some raw diamonds in Den.\
> `@Doc-Steve`, author of the [Dendritic Design Guide](https://github.com/Doc-Steve/dendritic-design-with-flake-parts)

> Massive work you did here!\
> `@drupol`, author of ["Flipping the Configuration Matrix"](https://not-a-number.io/2025/refactoring-my-infrastructure-as-code-configurations/#flipping-the-configuration-matrix)

## Community

Den was created by [`@vic`](https://github.com/vic) and is developed by its
community. Ask questions in [Discussions](https://github.com/denful/den/discussions)
or the [Matrix room](https://matrix.to/#/#den-lib:matrix.org), and see
[Contributing](https://den.denful.dev/contributing/) to send a change. If Den or
other [denful libraries](https://github.com/denful) help you, consider
[sponsoring](https://denful.dev/sponsor).

<a href="https://github.com/denful/den/graphs/contributors">
  <img src="https://contrib.rocks/image?repo=denful/den" alt="Den's contributors on GitHub" />
</a>

---

<p align="center">
  <a href="https://den.denful.dev"><b>Read the docs →</b></a>&nbsp;&nbsp;&nbsp;&nbsp;
  <a href="https://matrix.to/#/#den-lib:matrix.org"><b>Matrix →</b></a>&nbsp;&nbsp;&nbsp;&nbsp;
  <a href="https://github.com/denful/den/discussions"><b>Discussions →</b></a>&nbsp;&nbsp;&nbsp;&nbsp;
  <a href="https://denful.dev/sponsor"><b>Sponsor →</b></a>&nbsp;&nbsp;&nbsp;&nbsp;
  <a href="LICENSE"><b>Apache-2.0 →</b></a>
</p>
