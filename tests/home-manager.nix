# Evaluate the home-manager module and check the generated files.
{
  self,
  pkgs,
  home-manager,
  ...
}:
let
  inherit (pkgs) lib;

  grip = "FEDCBA9876543210FEDCBA9876543210FEDCBA98";
  fakeImk = pkgs.writeShellScriptBin "imk" "exit 1";

  evalHome =
    settings:
    (home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      modules = [
        self.homeModules.default
        {
          home = {
            username = "alice";
            homeDirectory = "/home/alice";
            stateVersion = "26.05";
          };
          services.gpg-agent.enable = true;
          programs.pinentry-immurok = {
            enable = true;
          }
          // settings;
        }
      ];
    }).config;

  full = evalHome {
    keys.${grip} = "imk://api/gpg";
    imkPackage = fakeImk;
  };
  noImk = evalHome { keys.${grip} = "imk://api/gpg"; };
  # home-manager throws on a failed assertion as soon as the config is read.
  badGripRejected =
    !(builtins.tryEval (evalHome { keys."not-a-keygrip" = "imk://api/gpg"; }).home.username).success;

  configOf = cfg: pkgs.writeText "config" cfg.xdg.configFile."pinentry-immurok/config".text;
  agentConf =
    pkgs.writeText "gpg-agent.conf"
      full.home.file."${full.programs.gpg.homedir}/gpg-agent.conf".text;
in
assert badGripRejected;
pkgs.runCommand "pinentry-immurok-home-manager-check" { } ''
  set -eu
  grep -qx 'key ${grip} imk://api/gpg' ${configOf full}
  grep -qx 'fallback ${lib.getExe pkgs.pinentry-gnome3}' ${configOf full}
  grep -qx 'imk ${fakeImk}/bin/imk' ${configOf full}
  grep -qx 'pinentry-program ${lib.getExe full.programs.pinentry-immurok.package}' ${agentConf}

  # Without an immurok module, imk comes from PATH at runtime.
  ! grep -q '^imk ' ${configOf noImk}
  grep -qx 'key ${grip} imk://api/gpg' ${configOf noImk}
  touch $out
''
