# A configuration.nix as the NixOS installer writes it, trimmed. The
# from-zero-to-den cells import it unchanged.
{ pkgs, ... }:
{
  imports = [ ./hardware-configuration.nix ];

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  networking.hostName = "igloo";

  users.users.tux = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
  };

  environment.systemPackages = [ pkgs.vim ];

  system.stateVersion = "25.11";
}
