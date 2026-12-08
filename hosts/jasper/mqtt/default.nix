{ config, ... }:
{
  services.mosquitto = {
    enable = true;
    listeners = [
      {
        port = 1883;
        users.mqtt = {
          acl = [ "readwrite #" ];
          passwordFile = config.age.secrets."mqtt-password".path;
        };
      }
    ];
  };

  # Tailnet and LAN only; nothing is forwarded from the internet.
  networking.firewall.interfaces = {
    tailscale0.allowedTCPPorts = [ 1883 ];
    enp2s0.allowedTCPPorts = [ 1883 ];
    wlp3s0.allowedTCPPorts = [ 1883 ];
  };
}
