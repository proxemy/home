{
  pkgs,
  lib,
  config,
  self,
  host,
  secrets,
  ...
}:
let
  keepassxc = rec {
    secrets = import "${self}/secrets/keepassxc.nix";
    pkg = pkgs.keepassxc;
    bin = "${lib.getBin pkg}/bin/keepassxc";
  };

  user = secrets.username;
  group = "keepassxc";
  unit = "keepassxc-run0";
  xdg = config.home-manager.users.${user}.xdg;
  home = config.users.users.${user}.home;

  cmd = rec {
    kp = ''
      ${keepassxc.bin} \
        --keyfile=${keepassxc.secrets.token_filename} \
        ${keepassxc.secrets.vault_filename}
    ''
    + lib.optionalString host.debug " --debug-info ";

    sudo = ''
      ${lib.getBin config.security.sudo.package}/bin/sudo \
        --group ${group} \
        ${kp}
    '';

    run0 = ''
      ${lib.getBin config.systemd.package}/bin/run0 \
        --user="${user}" \
        --group="${group}" \
        --unit="${unit}" \
        --description="keepassxc-run0 command wrapper" \
        --setenv=DISPLAY="$DISPLAY" \
        --setenv=XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" \
        ${kp}
    '';
  };
in
{
  home-manager.users.${user}.home = {
    packages = [ keepassxc.pkg ];
    shellAliases.keepassxc = cmd.kp;
  };

  # TODO:
  # * S/GUID(?) for keepassxc exec with own 'keepassxc' owner/group
  # * above file ownership for vault, token, cache, tmp(?)
  # * check service for vault, token, cache, tmp(?)
  # * make the *.so rm permissions more dependency selective

  security.apparmor.policies.keepassxc =
    assert config.security.apparmor.enable;
    {
      state = "enforce";

      profile = ''
        profile ${keepassxc.bin} {
          ${home}/${keepassxc.secrets.vault_filename} rw,
          ${home}/${keepassxc.secrets.vault_filename}.* rwl,
          ${home}/${keepassxc.secrets.token_filename} r,

          ${xdg.configHome}/keepassxc/keepassxc.ini rw,
          ${xdg.cacheHome}/keepassxc/** rwkl,
          ${xdg.stateHome}/keepassxc/ rwkl,
          ${xdg.stateHome}/keepassxc/** rwkl,
          ${xdg.configHome}/fontconfig/conf.d/ r,
          ${xdg.cacheHome}/fontconfig/** r,
          ${xdg.dataHome}/** r,
          ${home}/.Xauthority r,
          ${home}/#[0-9]* rw,
          /run/user/1000/ICEauthority r,
          /tmp/keepassxc-${user}.lock rwk,

          ${keepassxc.bin} r,
          ${keepassxc.pkg}/bin/.keepassxc-wrapped ix,

          /nix/store/**.so* rm,
          /nix/store/** r,

          deny network,
          deny dbus,
          deny signal,
          deny ptrace,

          ${lib.optionalString (!host.debug) builtins.foldl'
            (
              acc: path:
              acc
              + ''
                deny ${path}/ rwklmx,
                deny ${path}/** rwklmx,
              ''
            )
            ''
              # silence verbose logging
            ''
            [
              "/proc"
              "/dev"
              "/sys"
              "/tmp"
            ]
          }
        }
      '';
    };
  /*
    systemd.user.services.keepassxc = {
      serviceConfig = {
        ExecStart = "${keepassxc}";
        Group = group;
      };
    };

    security.polkit.extraConfig =
      assert config.security.polkit.enable;
      ''
        # Allow ${user} to run keepassxc without password prompt
        polkit.addRule(function(action, subject) {
          if (subject.user === "${user}") {
            polkit.log(action.toString());
            polkit.log(subject.toString());
            #return polkit.Result.YES;
          }
        })
      '';

    users.groups.${group} = {
      name = group;
      members = [ ];
    };
  */
}
#${pkgs.libc}/lib/libc.so* rm,
#${pkgs.qrencode.out}/lib/*.so* rm,
#${pkgs.qt5.qtsvg}/lib/*.so* rm,
#${pkgs.qt5.qtbase.out}/lib/libQt5*.so* rm,
#${pkgs.qt5.qtx11extras}/lib/libQt5X11Extras.so* rm,
#${pkgs.pcsclite.lib}/lib/libpcsclite.so* rm,
#${pkgs.libargon2}/lib/libargon2.so* rm,
#${pkgs.botan3.out}/lib/libbotan-3.so* rm,
#${pkgs.zlib}/lib/libz.so* rm,
#${pkgs.minizip}/lib/libminizip.so* rm,
#${pkgs.libusb1}/lib/libusb-1.0.so* rm,
#${pkgs.libx11}/lib/libX11.so* rm,
#${pkgs.gccForLibs.lib}/lib/libstdc++.so* rm,
#${pkgs.glibc}/lib/libm.so* rm,
#${pkgs.libgcc}/lib/libgcc_s.so* rm,
#${pkgs.libglvnd}/lib/libGL.so* rm,
