let
  flake = builtins.getFlake (toString ../hosts/msft);
  pkgs = flake.inputs.nixpkgs.legacyPackages.x86_64-linux;
  lib = pkgs.lib;
  configuration =
    remote: fleet:
    (flake.inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs.isRemote = remote;
      modules = [
        ../hosts/msft/fleet.nix
        {
          home.username = "fixture";
          home.homeDirectory = "/home/fixture";
          home.stateVersion = "24.11";
          msft.fleet = fleet;
        }
      ];
    }).config;
  sample = {
    cs1.codespace = "magical-unicorn-workspace";
    cs2 = {
      codespace = "second-codespace";
      reverseSocksPort = 1080;
    };
    aci1.ssh = "root@example.invalid";
    server.ssh = "server.example.invalid";
  };
  local = configuration false sample;
  empty = configuration false { };
  remote = configuration true sample;
  invalid = fleet: !(builtins.tryEval (configuration false fleet).home.homeDirectory).success;
  sshConfig = pkgs.writeText "fleet-ssh-config" local.home.file.".ssh/msft-fleet.conf".text;
  keepAlive = lib.findFirst (
    package: package.name == "msft-fleet-keepalive"
  ) null local.home.packages;
  bootstrap = lib.findFirst (
    package: package.name == "msft-fleet-bootstrap"
  ) null local.home.packages;
  update = lib.findFirst (package: package.name == "msft-fleet-update") null local.home.packages;
  reportForward = lib.findFirst (
    package: package.name == "msft-report-forward"
  ) null remote.home.packages;
  fullConfiguration =
    isRemote:
    (flake.inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = {
        inherit isRemote;
        fleetAlias = if isRemote then "cs2" else null;
        leanNixpkgs = flake.inputs.lean-nixpkgs;
      };
      modules = [
        ../hosts/msft/home.nix
        { msft.fleet = sample; }
      ];
    }).config;
  fullLocal = fullConfiguration false;
  fullRemote = fullConfiguration true;
in
assert fullLocal.home.activationPackage.drvPath != "";
assert fullRemote.home.activationPackage.drvPath != "";
assert lib.all (dir:
  let path = "${dir}/machine-friendly-builds";
  in builtins.hasAttr path fullLocal.home.file && !(builtins.hasAttr path fullRemote.home.file)
) [ ".agents/skills" ".copilot/skills" ".config/opencode/skills" ];
assert lib.any (package: package.name == "msft-report-forward") fullRemote.home.packages;
assert lib.hasInfix "msft-report-forward" fullRemote.codingAgents.copilot.instructionsSlug;
assert lib.hasInfix "| Machine | cs2 |\n| Codespace | second-codespace |" fullRemote.codingAgents.copilot.instructionsSlug;
assert lib.hasInfix "| WSL distro | AzureLinux3.0 |" fullLocal.codingAgents.copilot.instructionsSlug;
assert lib.hasInfix "magical-unicorn-workspace) printf '%s\\n' cs1" fullRemote.xdg.configFile."msft/copilotd-env.sh".text;
assert lib.hasInfix "second-codespace) printf '%s\\n' cs2" fullRemote.xdg.configFile."msft/copilotd-env.sh".text;
assert !(remote.home.sessionVariables ? MSFT_FLEET_FILE);
assert !(remote.home.file ? ".ssh/msft-fleet.conf");
assert remote.systemd.user.services == { };
assert empty.home.file.".ssh/msft-fleet.conf".text == "";
assert empty.systemd.user.services == { };
assert
  builtins.attrNames local.systemd.user.services == [
    "codespace-keepalive-cs1"
    "codespace-keepalive-cs2"
    "fleet-report-tunnel-aci1"
    "fleet-report-tunnel-server"
    "fleet-socks-cs2"
    "msft-report-relay"
  ];
assert
  local.systemd.user.services.codespace-keepalive-cs1.Unit.Wants == [ "msft-report-relay.service" ];
assert local.systemd.user.services.fleet-report-tunnel-aci1.Service.Restart == "always";
assert !(local.systemd.user.services.fleet-report-tunnel-aci1.Service ? RuntimeMaxSec);
assert local.systemd.user.services.codespace-keepalive-cs1.Service.Restart == "always";
assert local.systemd.user.services.codespace-keepalive-cs1.Service.RestartSec == "60s";
assert local.systemd.user.services.codespace-keepalive-cs1.Unit.StartLimitIntervalSec == 0;
assert local.systemd.user.services.codespace-keepalive-cs1.Install.WantedBy == [ "default.target" ];
assert local.systemd.user.services.fleet-socks-cs2.Service.Restart == "always";
assert local.systemd.user.services.fleet-socks-cs2.Service.RestartSec == "60s";
assert local.systemd.user.services.fleet-socks-cs2.Service.UnsetEnvironment == [
  "GH_TOKEN"
  "GITHUB_TOKEN"
];
assert local.systemd.user.services.fleet-socks-cs2.Install.WantedBy == [ "default.target" ];
assert lib.hasSuffix " cs1" (
  builtins.head local.systemd.user.services.codespace-keepalive-cs1.Service.ExecStart
);
assert lib.hasSuffix " cs2" (
  builtins.head local.systemd.user.services.codespace-keepalive-cs2.Service.ExecStart
);
assert invalid { bad = { }; };
assert invalid {
  bad = {
    codespace = "one";
    ssh = "example.invalid";
  };
};
assert invalid { "bad alias".codespace = "one"; };
assert invalid { bad.codespace = "one;echo"; };
assert invalid { bad.ssh = "root@host extra"; };
pkgs.runCommand "test-msft-fleet"
  {
    nativeBuildInputs = [
      pkgs.python3
      pkgs.openssh
      pkgs.jq
      pkgs.git
      pkgs.shellcheck
      pkgs.tmux
      pkgs.util-linux
    ];
    inherit
      sshConfig
      keepAlive
      bootstrap
      update
      reportForward
      ;
    keepAliveSource = ../hosts/msft/codespace-keepalive.sh;
    relayScripts = ../hosts/msft/report-relay;
    setupRelaySource = ../hosts/msft/setup-report-relay.sh;
    relayConfig = lib.last (
      lib.splitString " " (builtins.head local.systemd.user.services.msft-report-relay.Service.ExecStart)
    );
    bootstrapSource = ../hosts/msft/bootstrap-remote.sh;
    updateSource = ../hosts/msft/update-remote.sh;
    deploySource = ../hosts/msft/deploy-and-restart.sh;
    syncEnvSource = ../hosts/msft/sync-remote-env.sh;
    remoteBootstrap = ../hosts/msft/bootstrap-nix-env.sh;
    startupPatcher = ../hosts/msft/patch-copilotd-startup.py;
    fleetFile = local.home.sessionVariables.MSFT_FLEET_FILE;
    socksCommand = builtins.head local.systemd.user.services.fleet-socks-cs2.Service.ExecStart;
    installSSHInclude = pkgs.writeShellApplication {
      name = "install-msft-fleet-ssh-test";
      runtimeInputs = [ pkgs.coreutils ];
      text = builtins.readFile ../hosts/msft/install-fleet-ssh.sh;
    };
  }
  ''
    shellcheck -e SC1091 ${../hosts/msft/bootstrap-nix-env.sh}
    shellcheck ${../hosts/msft/setup-report-relay.sh} ${../hosts/msft/codespace-keepalive.sh} "$deploySource"
    python3 ${./test-msft-fleet.py}
    python3 ${./test-msft-bootstrap.py}
    python3 ${./test-copilotd-startup.py}
    python3 ${./test-msft-report-relay.py} SessionTests
    touch "$out"
  ''
