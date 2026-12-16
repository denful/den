# Backs docs/src/content/docs/tutorials/fleet-demo.mdx. Evaluates the template's
# real Den modules and the page's printed modules on den's real defaults
# (plain evalModules, no denTest, no flake-parts).
{ inputs, lib, ... }:
let
  templateDir = ../../../fleet-demo/modules;
  templateModules = [
    (templateDir + "/den.nix")
    (templateDir + "/environments.nix")
    (templateDir + "/users.nix")
    (templateDir + "/policies/fleet.nix")
    (templateDir + "/policies/pipes.nix")
    (templateDir + "/aspects/features/haproxy.nix")
    (templateDir + "/aspects/features/hostfile.nix")
    (templateDir + "/aspects/features/nginx.nix")
    (templateDir + "/aspects/hosts/lb-prod.nix")
    (templateDir + "/aspects/hosts/web-prod-1.nix")
    (templateDir + "/aspects/hosts/web-prod-2.nix")
    (templateDir + "/aspects/hosts/web-staging.nix")
    (templateDir + "/aspects/users/ssh-keys.nix")
  ];

  evaluate =
    modules:
    (lib.evalModules {
      specialArgs.inputs = { inherit (inputs) den nixpkgs home-manager; };
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;

  evalTemplate = extra: evaluate (templateModules ++ extra);
  os = cfg: name: cfg.flake.nixosConfigurations.${name}.config;

  # Verbatim printed modules from the "Cross-host quirks and pipes" section.
  printedPipes =
    { den, lib, ... }:
    let
      inherit (den.lib.policy) pipe;
    in
    {
      den.attributes.http-backends.description = "HTTP backend addresses for load balancer aggregation";
      den.attributes.host-addrs.description = "Host address entries for /etc/hosts generation";

      den.policies.collect-backends =
        { host, ... }:
        [
          (pipe.from "http-backends" [
            (pipe.collect ({ host, ... }: true))
          ])
        ];

      den.policies.collect-host-addrs =
        { host, ... }:
        [
          (pipe.from "host-addrs" [
            (pipe.collect ({ host, ... }: true))
          ])
        ];

      den.schema.host.includes = [
        den.policies.collect-backends
        den.policies.collect-host-addrs
      ];
    };

  printedNginx =
    { ... }:
    {
      den.aspects.nginx = {
        nixos =
          { ... }:
          {
            services.nginx.enable = true;
            services.nginx.virtualHosts.default = {
              default = true;
              root = "/var/www";
            };
          };

        http-backends =
          { host, ... }:
          {
            inherit (host) addr;
            port = host.httpPort;
          };
      };
    };

  printedHaproxy =
    { lib, ... }:
    {
      den.aspects.haproxy = {
        nixos =
          { http-backends, lib, ... }:
          let
            backendLines = lib.imap1 (
              i: b: "  server backend${toString i} ${b.addr}:${toString b.port} check"
            ) http-backends;
          in
          {
            services.haproxy.enable = true;
            services.haproxy.config = lib.concatStringsSep "\n" (
              [
                "frontend http-in"
                "  bind *:80"
                "  default_backend webservers"
                ""
                "backend webservers"
                "  balance roundrobin"
              ]
              ++ backendLines
            );
          };
      };
    };

  cfg = evalTemplate [ ];
in
{
  flake.tests.docs-fleet-demo = {
    test-haproxy-prod-isolation = {
      expr = (os cfg "lb-prod").services.haproxy.config;
      expected = lib.concatStringsSep "\n" [
        "frontend http-in"
        "  bind *:80"
        "  default_backend webservers"
        ""
        "backend webservers"
        "  balance roundrobin"
        "  server backend1 10.0.1.10:80 check"
        "  server backend2 10.0.1.11:80 check"
      ];
    };

    test-extra-hosts-per-environment = {
      expr = {
        prod = (os cfg "web-prod-1").networking.extraHosts;
        staging = (os cfg "web-staging").networking.extraHosts;
      };
      expected = {
        prod = lib.concatStringsSep "\n" [
          "10.0.1.10 web-prod-1"
          "10.0.1.1 lb-prod"
          "10.0.1.11 web-prod-2"
        ];
        staging = "10.0.2.10 web-staging";
      };
    };

    test-registry-users-and-ssh-keys = {
      expr = {
        lbProdHasAlice = (os cfg "lb-prod").users.users ? alice;
        lbProdHasBob = (os cfg "lb-prod").users.users ? bob;
        lbProdAliceKeys = (os cfg "lb-prod").users.users.alice.openssh.authorizedKeys.keys;
        stagingHasAlice = (os cfg "web-staging").users.users ? alice;
        stagingHasBob = (os cfg "web-staging").users.users ? bob;
        stagingBobKeys = (os cfg "web-staging").users.users.bob.openssh.authorizedKeys.keys;
      };
      expected = {
        lbProdHasAlice = true;
        lbProdHasBob = false;
        lbProdAliceKeys = [
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIExampleKeyAlice alice@workstation"
        ];
        stagingHasAlice = true;
        stagingHasBob = true;
        stagingBobKeys = [
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIExampleKeyBob bob@laptop"
        ];
      };
    };

    test-missing-os-exclude-breaks-isolation = {
      expr =
        let
          unexcluded = evalTemplate [
            (
              { den, lib, ... }:
              {
                den.schema.flake-system.excludes = lib.mkForce [ den.policies.system-to-hm-outputs ];
              }
            )
          ];
        in
        {
          lbHasStagingBackend = lib.hasInfix "10.0.2.10:80" (os unexcluded "lb-prod").services.haproxy.config;
          prodHasStagingHost = lib.hasInfix "10.0.2.10 web-staging" (os unexcluded "web-prod-1")
          .networking.extraHosts;
        };
      expected = {
        lbHasStagingBackend = true;
        prodHasStagingHost = true;
      };
    };

    test-printed-quirk-modules-standalone = {
      expr =
        let
          standalone = evaluate [
            printedPipes
            printedNginx
            printedHaproxy
            (
              { den, lib, ... }:
              {
                den.default.nixos.system.stateVersion = "25.11";
                den.schema.host.imports = [
                  {
                    options.addr = lib.mkOption {
                      type = lib.types.str;
                      default = "127.0.0.1";
                    };
                    options.httpPort = lib.mkOption {
                      type = lib.types.port;
                      default = 80;
                    };
                  }
                ];
                den.hosts.x86_64-linux = {
                  lb.addr = "10.0.1.1";
                  web.addr = "10.0.1.10";
                };
                den.aspects.lb.includes = [ den.aspects.haproxy ];
                den.aspects.web.includes = [ den.aspects.nginx ];
              }
            )
          ];
        in
        (os standalone "lb").services.haproxy.config;
      expected = lib.concatStringsSep "\n" [
        "frontend http-in"
        "  bind *:80"
        "  default_backend webservers"
        ""
        "backend webservers"
        "  balance roundrobin"
        "  server backend1 10.0.1.10:80 check"
      ];
    };
  };
}
