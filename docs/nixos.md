# The author's NixOS setup

This is the configuration pinentry-immurok was built and tested on, trimmed to
the parts that matter here:

- a single-user laptop on NixOS unstable, with flakes and Hyprland
- home-manager running as a NixOS module
- `pass`, filled into Firefox by passff
- the GPG private key kept in [sops-nix](https://github.com/Mic92/sops-nix)

Key IDs and keygrips are placeholders.

## Flake inputs

```nix
# flake.nix
inputs = {
  nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  home-manager = {
    url = "github:nix-community/home-manager";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  immurok-nix = {
    url = "github:jbSdev/immurok-nix";
    inputs.nixpkgs.follows = "nixpkgs";
    inputs.home-manager.follows = "home-manager";
  };
  pinentry-immurok = {
    url = "github:jbSdev/pinentry-immurok";
    inputs.nixpkgs.follows = "nixpkgs";
    inputs.home-manager.follows = "home-manager";
  };
  # sops-nix, firefox-addons, …
};
```

The home-manager modules get `inputs` through `extraSpecialArgs`:

```nix
home-manager.extraSpecialArgs = { inherit inputs; };
```

## System: the immurok app

The daemon, PAM and the session agent come from
[immurok-nix](https://github.com/jbSdev/immurok-nix):

```nix
{ inputs, ... }: {
  imports = [ inputs.immurok-nix.nixosModules.default ];
  services.immurok = {
    enable = true;               # daemon, sudo + polkit by touch, SSH agent
    screenUnlock.enable = true;
  };
}
```

## User: immurok tools

```nix
{ inputs, ... }: {
  imports = [ inputs.immurok-nix.homeModules.default ];
  programs.immurok = {
    enable = true;                       # imk, immurok-cli, immurok-gui
    sshAgent.hosts = [ "github.com" ];
  };
}
```

`programs.immurok.package` is also what pinentry-immurok uses for `imk`, so
there's nothing to wire up by hand.

## User: GPG, pass and pinentry-immurok

```nix
{ config, pkgs, inputs, ... }: {
  imports = [ inputs.pinentry-immurok.homeModules.default ];

  programs.gpg = {
    enable = true;
    settings.default-key = "<KEY-ID>";
  };

  services.gpg-agent = {
    enable = true;
    enableSshSupport = true;
  };

  programs.pinentry-immurok = {
    enable = true;
    # Both keys share one passphrase, stored on the device as "gpg".
    keys = {
      "<PRIMARY-KEYGRIP>" = "imk://api/gpg";
      "<ENCRYPTION-SUBKEY-KEYGRIP>" = "imk://api/gpg";
    };
    # fallback = pkgs.pinentry-gnome3;   (the default)
  };

  programs.password-store = {
    enable = true;
    settings = {
      PASSWORD_STORE_DIR = "${config.home.homeDirectory}/.password-store";
      PASSWORD_STORE_KEY = "<KEY-ID>";
    };
  };
}
```

The module sets gpg-agent's `pinentry-program`, so `pinentry.package` isn't
set anywhere else.

## Firefox

passff and its native messaging host. The add-on comes from
[rycee's firefox-addons](https://gitlab.com/rycee/nur-expressions):

```nix
{ pkgs, firefox-addons, ... }: {
  programs.firefox = {
    enable = true;
    nativeMessagingHosts = [ pkgs.passff-host ];
    profiles.default.extensions.packages = [ firefox-addons.passff ];
  };
}
```

## The GPG key in sops-nix

The private key, armoured and still protected by its passphrase, is a sops
secret. It is imported on every activation, so a fresh install has the key
without copying `~/.gnupg` around:

```nix
{ config, pkgs, ... }: {
  sops.secrets."gpg/private_key".mode = "0600";

  home.activation.importGpgKey = config.lib.dag.entryAfter [ "writeBoundary" ] ''
    if [ -f ${config.sops.secrets."gpg/private_key".path} ]; then
      $DRY_RUN_CMD ${pkgs.gnupg}/bin/gpg --import \
        ${config.sops.secrets."gpg/private_key".path} || true
    fi
  '';
}
```

## First run

1. `immurok-cli key add api`: name it `gpg`, and paste the passphrase as the
   value.
2. `gpg -K --with-keygrip`: put the keygrips into `keys`.
3. Rebuild, then `gpgconf --kill gpg-agent`.
4. `pass show <entry>`: touch when the dialog appears.

## Changing the passphrase

The passphrase exists in three places: the key in `~/.gnupg`, the copy in
`secrets.yaml`, and the device. Change it in this order:

1. **The key:**
   ```sh
   gpg --change-passphrase <KEY-ID>
   ```
   gpg asks for the current passphrase (touch, or Cancel and type it), then
   the new one in the normal dialog. It may ask once per subkey; use the same
   new passphrase each time.
2. **The sops copy.** The key comes straight from gpg into sops and never
   touches the disk. `sops set` expects a JSON value, hence `jq -Rs .`:
   ```sh
   gpg --export-secret-keys --armor <KEY-ID> \
     | jq -Rs . \
     | sops set --value-stdin secrets.yaml '["gpg"]["private_key"]'
   ```
   If gpg asks for the passphrase here, press Cancel on the immurok dialog,
   because the device still has the old one, and type the new one.
   Check it without printing the key:
   ```sh
   sops -d --extract '["gpg"]["private_key"]' secrets.yaml | head -1
   # -----BEGIN PGP PRIVATE KEY BLOCK-----
   ```
3. **The device:**
   ```sh
   immurok-cli key list api           # find the index of "gpg"
   immurok-cli key delete api <index>
   immurok-cli key add api            # name: gpg, value: the new passphrase
   ```
4. `gpgconf --kill gpg-agent`, then `pass show <entry>` to confirm a touch is
   enough again.
