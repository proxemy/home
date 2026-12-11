{
  pkgs,
  lib,
  modulesPath,
  host,
  secrets,
  ...
}:
{
  security = {
    auditd.enable = host.debug;
    apparmor.enable = true;
    polkit.enable = true;

    sudo.enable = false;
    run0 = {
      enable = true;
      enableSudoAlias = true;
    };
  };

  security.wrappers = {
    chsh.enable = false;
    fusermount.enable = false;
    fusermount3.enable = false;
    newgidmap.setuid = false;
    newgrp.setuid = lib.mkForce false;
    newuidmap.setuid = false;
    pkexec.setuid = false;
    sg.enable = false;
    su.enable = false;
    sudoedit.enable = false;
  };

  security.polkit = {
    enablePkexecWrapper = false;
    extraArgs = lib.optionals host.debug [
      "--debug"
      "--log-level=debug"
    ];
    #adminIdentities = [ ];
  };

  networking.firewall = {
    logRefusedConnections = true;
    logRefusedPackets = true;
    logReversePathDrops = true;
  };

  nix.settings.allowed-users = [ secrets.username ];

  # breaks alot of desktop apps
  # nix apparently has a double free caught by graphene-hardened, while auto-updating
  # fallback to libc
  #environment.memoryAllocator.provider = lib.mkDefault "graphene-hardened";

  # TODO: load kernel modules required by iptables that are disallowed by 'modules_disabled'
  boot.kernel.sysctl = {
    #"kernel.modules_disabled" = 1; # add + vm-test conditional virtio_gpu
    "kernel.kptr_restrict" = 2; # hides kernel pointers in /proc, 2 for even root (may break things)
    "kernel.yama.ptrace_scope" = 1;
    "kernel.unprivileged_bpf_disabled" = 1;
    #"kernel.unprivileged_userns_clone" = 0;

    "net.core.bpf_jit_harden" = 2;
    #"user.max_user_namespaces" = 0; # disable user namespaces
    "kernel.kexec_load_disabled" = 1;

    "kernel.dmesg_restrict" = 1;
    "kernel.randomize_va_space" = 2; # full ASLR
    "fs.suid_dumpable" = 0; # no core dumps of suid bins
    "fs.protected_hardlinks" = 1;
    "fs.protected_symlinks" = 1;
    "fs.protected_fifos" = 2;
    "fs.protected_regular" = 2;

    "kernel.printk" = if host.debug then 6 else 4;
  }
  //
    # ignore/forbid route redirects + source routing, log spoofed packets
    builtins.listToAttrs (
      let
        settings = {
          "accept_redirects" = 0;
          "send_redirects" = 0;
          "accept_source_route" = 0;
          "log_martians" = 1;
        };

        interfaces = [
          "net.ipv4.conf.all"
          "net.ipv4.conf.default"
          "net.ipv6.conf.all"
          "net.ipv6.conf.default"
        ];
      in
      builtins.concatMap (
        interface:
        builtins.map (key: {
          name = "${interface}.${key}";
          value = settings.${key};
        }) (builtins.attrNames settings)
      ) interfaces
    );

  boot.kernelParams = [
    "hardened_usercopy=1"
    "slab_nomerge"
    # TODO: put those two in a new paranoid.nix profile.
    #"init_on_alloc=1" # zero out on alloc/free
    #"init_on_free=1"
    "pti=on"
    "vsyscall=none"
    "page_alloc.shuffle=1"
  ];

  boot.kernelPackages = lib.mkDefault pkgs.linuxPackages_latest;

  boot.tmp.cleanOnBoot = true;

  system.etc.overlay.mutable = false;
}
