{
  pkgs,
  lib,
  config,
  self,
  host,
  ...
}:
let
  max_kbits = 1500;
  max_kbits_rate = "${builtins.toString max_kbits} Kbits";
  max_kbits_burst = "${builtins.toString (max_kbits * 2)} Kbits";
in
{
  imports = [
    "${self}/secrets/tor_relay.nix"
  ];

  services.tor = {
    enable = true;
    openFirewall = true;

    relay = {
      enable = true;
      role = "relay";
    };

    # https://2019.www.torproject.org/docs/tor-manual.html.en
    # https://2019.www.torproject.org/docs/documentation
    # https://community.torproject.org/relay/
    # https://tb-manual.torproject.org/
    # https://github.com/torproject/manual
    # http://dsbqrprgkqqifztta6h3w7i2htjhnq7d3qkh3c7gvc35e66rrcv66did.onion/
    settings = {
      BandwidthRate = max_kbits_rate;
      BandwidthBurst = max_kbits_burst;
      RelayBandwidthRate = max_kbits_rate;
      RelayBandwidthBurst = max_kbits_burst;

      ExitRelay = false;
      #Sandbox = true;

      ORPort = [ 9001 ]; # Onion routing port, peer to peer
      ControlPort = 0;
      ControlSocket = null;
      #DirPort = [ 9030 ]; # optional, nodes directory querying.
      ConnLimit = 200;

      HeartbeatPeriod = "2 hours"; # log message interval, default: 6 hours
      EntryStatistics = true;
      #ExtraInfoStatistics = true;
      ConnDirectionStatistics = true;
      MainloopStats = true;

      NoExec = 1;
    }
    // lib.optionalAttrs host.debug {
      Log = "info stdout";
    };
  };

  environment.shellAliases = {
    tor-status =
      let
        systemctl = "${lib.getBin pkgs.systemd}/bin/systemctl";
        curl = "${lib.getBin pkgs.curl}/bin/curl";
        port = builtins.toString config.services.tor.client.socksListenAddress.port;
      in
      ''
        ${systemctl} status tor.service --no-pager
        ${curl} --socks5-hostname 127.0.0.1:${port} https://check.torproject.org/api/ip
      '';
    #cat /var/lib/tor/fingerprint
    #cat /var/lib/tor/stats
  };

  # workaround for delayed DHCP lease, causing tor.service to fail during boot
  systemd.services.tor = {
    requires = [ "network-online.target" ];
    after = [ "network-online.target" ];
    serviceConfig = {
      Restart = lib.mkForce "always";
      RestartSec = 30;
      #CPUQuota = "5%";
    };
  };
}
