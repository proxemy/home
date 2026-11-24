{
  pkgs,
  lib,
  config,
  self,
  secrets,
  ...
}:
let
  devices = import "${self}/secrets/raid_devices.nix" lib;

  # TODO test and refine this maybe
  mdadm_event_handler = pkgs.writeShellScript "mdadm_event_handler.sh" ''
    ${systemd.cat} --identifier=mdadm --priority=alert ${lib.getBin pkgs.coreutils-full}/bin/printf "$*"
  '';

  raid = {
    level = "raid1";
    num-devices = builtins.toString devices.count;
    auto = "no";
    metadata = "1.2";
    UUID = "00bac42a:49843f7f:2933c7e8:84ace931";
  };
  raid_config_str = builtins.toString (lib.mapAttrsToList (n: v: n + "=" + v) raid);

  mount = {
    source = "/dev/md0";
    target = "/mnt/raid";
    type = "ext4";
    options = [
      "rw"
      "noatime"
      "nosuid"
      "nodev"
      "noexec"
    ];
  };

  systemd =
    let
      systemd_bin = "${lib.getBin config.systemd.package}/bin";
    in
    {
      ctl = "${systemd_bin}/systemctl";
      cat = "${systemd_bin}/systemd-cat";
      ask-password = "${systemd_bin}/systemd-ask-password -n --keyname=raid --accept-cached";
    };

  mdadm =
    let
      mdadm = "${lib.getBin pkgs.mdadm}/bin/mdadm";
    in
    {
      detail = "${mdadm} --detail --test --prefer=by-uuid ${mount.source}";
      check = "${mdadm} --misc --action=check ${mount.source}";
      repair = "${mdadm} --verbose --wait --misc --action=repair ${mount.source}";
      # TODO: mdadm assemble with --scan? --no-degraded
      assemble = "${mdadm} --assemble --verbose ${mount.source} ${
        builtins.toString (builtins.map (dev_id: "/dev/mapper/${dev_id} ") devices.ids)
      }";
      stop = "${mdadm} --stop --verbose ${mount.source}";
    };

  cryptsetup = "${lib.getBin pkgs.cryptsetup}/bin/cryptsetup";
  umount = "${lib.getBin pkgs.util-linux}/bin/umount";

  /*
    systemd_service_names = {
      automount =
        builtins.replaceStrings [ "/" ] [ "-" ] (builtins.substring 1 99 mount.target) + ".automount";
      nfs-server = "nfs-server.service";
    };
    systemd_service_names_list = builtins.attrValues systemd_service_names;
  */

  #systemctl_stop = "${systemctl} stop ${builtins.toString systemd_service_names_list}";
  #systemctl_start = "${systemctl} start ${builtins.toString systemd_service_names_list}";

in
{
  boot = {
    swraid = {
      enable = true;
      mdadmConf = ''
        ARRAY <ignore> ${raid_config_str}
        PROGRAM ${mdadm_event_handler}
      '';
    };

    kernelModules = [
      "md_mod"
      "raid1"
      "dm_crypt"
      "dm_integrity"
      "dm_bufio"
    ];
  };

  systemd = {
    mounts = [
      {
        type = mount.type;
        what = mount.source;
        where = mount.target;
        mountConfig = {
          Options = mount.options;
          TimeoutSec = 5;
        };
      }
    ];

    automounts = [
      {
        wantedBy = [ "multi-user.target" ];
        where = mount.target;
      }
    ];

    services.raid = {
      description = "RAID unlock";

      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };

      script =
        builtins.toString (
          builtins.map (dev_id: ''
            TARGET="/dev/disk/by-id/${dev_id}"
            echo "Unlocking: $TARGET"
            ${systemd.ask-password} | ${cryptsetup} luksOpen --key-file=- "$TARGET" ${dev_id};
          '') devices.ids
        )
        + mdadm.assemble;

      preStop = ''
        ${cryptsetup} luksClose + ${builtins.toString devices.ids}
      '';
    };

    services.raid-repair = {
      description = "RAID repair";

      conflicts = [ config.systemd.services.nixos-upgrade.name ];

      path = [ pkgs.mdadm ];

      serviceConfig = {
        Type = "simple";
        Nice = 19;
        #IOSchedulingPriority = 7;
      };

      # TODO: umount raid and e2fsck
      script = mdadm.repair;
    };

    timers.raid-repair = {
      timerConfig = {
        OnUnitActiveSec = "2 weeks";
        Persistent = true;
      };
    };
  };

  environment = {
    systemPackages = with pkgs; [
      pkgs.cryptsetup # shadowed in let statement
      hdparm
      pciutils
      sdparm
      smartmontools
      usbutils
    ];

    shellAliases = {
      #dmsetup ls --tree -o blkdevname,uuid
      raid-status = ''
        lsblk -s ${mount.source} -o NAME,SIZE,FSTYPE,FSVER,LABEL,MOUNTPOINTS,MODEL,SERIAL
        sudo ${mdadm.detail}
        cat /proc/mdstat
      '';

      raid-check = "sudo ${mdadm.check}";

      raid-help = ''
        echo -e " \
        Format new device:
          cryptsetup luksFormat --debug --type luks2 --integrity hmac-sha256 /dev/sd_

        Create raid:
          mdadm --create --verbose --level 1 --raid-devices=3 /dev/md0 [ /dev/mapper/luks1 <mapped devices> ]

        Re-add missing drives:
          mdadm --re-add /dev/md0 /dev/mapper/luks1
          mdadm --manage /dev/md0 --re-add /dev/dm-3

        Start degraded/partial raid:
          # forcefully --run
          mdadm --assemble --run /dev/md0 [ /dev/mapper/luks1, ]
          # ignore bad block log, to force a stale assembly
          mdadm --assemble /dev/md0 --update=force-no-bbl [ /dev/mapper/luks1, ]

        Check/Repair (scrub):
          mdadm --misc --action=[check/repair/frozen] /dev/md0
          echo check | sudo tee /sys/block/md0/md/sync_action
          dmsetup staus / info <dm-device>

        Docs:
          https://docs.kernel.org/admin-guide/device-mapper/dm-raid.html
          https://www.man7.org/linux/man-pages/man8/mdadm.8.html
          https://www.man7.org/linux/man-pages/man4/md.4.html
        "
      '';
    };
  };
}
