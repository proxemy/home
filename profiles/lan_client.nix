{
  pkgs,
  lib,
  host,
  ...
}:
{
  networking.useNetworkd = true; # experimental feature in stateVersion 26.05!

  systemd.network.networks."10-dhcp" = {
    matchConfig.Name = "en* eth* wlan*";

    networkConfig.DHCP = "ipv4";

    dhcpV4Config.RequestAddress = host.ip;
  };

  #networking.enableIPv6 = false;

  # tame (partially) IPv6 privacy nightmare
  boot.kernel.sysctl = {

    # generate static(!) IPv6 addr from random seeds, no MAC derive
    "net.ipv6.conf.default.addr_gen_mode" = 3;
    "net.ipv6.conf.all.addr_gen_mode" = 3;

    # enable temporary IPv6 addresses
    "net.ipv6.conf.default.use_tempaddr" = lib.mkForce 2;
    "net.ipv6.conf.all.use_tempaddr" = lib.mkForce 2;

    # disable SLAAC
    "net.ipv6.conf.default.accept_ra" = 0; # drop ipv6 router advertisements
    "net.ipv6.conf.all.accept_ra" = 0;
    "net.ipv6.conf.default.autoconf" = 0;
    "net.ipv6.conf.all.autoconf" = 0;
  };

  systemd.services.lan-check = {
    description = "Check requested LAN-IPv4";
    after = [ "network-online.target" ];
    requires = [ "network-online.target" ];
    requiredBy = [ "multi-user.target" ];
    enableStrictShellChecks = true;
    serviceConfig.Type = "oneshot";

    path = with pkgs; [
      iproute2
      gnugrep
    ];

    # TODO: status check of tor relay and systemd logging
    script = ''
      ret=0

      ip=$(ip -brief -oneline -4 addr show to "${host.ip}" | xargs)

      if [[ ! "$ip" =~ ${host.ip} ]]; then
        echo "Expected ${host.ip} but found: $ip"
        ret=$((ret | 1))
      else
        echo "Found expected IP: $ip"
      fi

      exit $ret
    '';
  };
}
