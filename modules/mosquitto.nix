{ ... }:

{
  # MQTT broker for LAN IoT devices (the rs-smarthome-nodes sensor fleet).
  # Home Assistant's `mqtt` integration is only a client; it needs a broker to
  # talk to. This provides one.
  services.mosquitto = {
    enable = true;
    listeners = [
      {
        # IoT devices join over Wi-Fi on the LAN, not Tailscale, so bind on all
        # interfaces and gate access with authentication (below) + the firewall.
        address = "0.0.0.0";
        port = 1883;
        settings.allow_anonymous = false;

        users.birdscale = {
          # Cleartext password read from a file kept OUT of the repo; mosquitto
          # hashes it on load. Create it on the server (matching the firmware's
          # MQTT_PASSWORD in the rs-bird-scale .env):
          #   umask 077
          #   printf '%s' 'your-chosen-password' \
          #     > /var/lib/secrets/mosquitto-birdscale-password
          passwordFile = "/var/lib/secrets/mosquitto-birdscale-password";
          # Restrict the fleet to the topic subtrees it actually uses, rather
          # than the blanket `readwrite #` Home Assistant needs: a node that is
          # ever compromised still cannot reach anything else on the broker.
          #
          # Note that a denial is invisible to the publisher -- mosquitto ACKs a
          # denied QoS-1 publish rather than leaking ACL state -- so a node that
          # is missing a subtree here logs perfectly healthy publishes while the
          # broker discards them. That is exactly how the smarthome/ and
          # homeassistant/ entries below came to be missing until 2026-08-19.
          acl = [
            "readwrite birds/#" # legacy bird-scale topics (hand-declared entities)
            "readwrite smarthome/#" # per-node state + provisioning
            "readwrite homeassistant/#" # MQTT auto-discovery configs
          ];
        };

        # The history archiver (server.smarthomeTimeseries) is a third client,
        # and the only one that never writes. Its own user rather than the
        # fleet's: a subscriber that cannot publish cannot corrupt what it is
        # archiving, and `read` is the whole permission it needs. Create its
        # secret the same way as the others:
        #   umask 077
        #   printf '%s' 'your-chosen-password' \
        #     > /var/lib/secrets/mosquitto-archiver-password
        users.archiver = {
          passwordFile = "/var/lib/secrets/mosquitto-archiver-password";
          acl = [
            "read smarthome/#" # the readings themselves, and node availability
            "read homeassistant/#" # discovery configs, for units and names
          ];
        };

        # LED dimmers (jrhahn/pico_pi_dimmer v3/v4): one light each, announced
        # by MQTT discovery, commanded on smarthome/<NODE_ID>/set, updated over
        # smarthome/<NODE_ID>/ota. Their own user, not the sensor fleet's, so
        # neither holds the other's password. Same secret recipe:
        #   umask 077
        #   printf '%s' 'your-chosen-password' \
        #     > /var/lib/secrets/mosquitto-dimmer-password
        users.dimmer = {
          passwordFile = "/var/lib/secrets/mosquitto-dimmer-password";
          # ponytail: smarthome/# is the whole fleet's subtree, not just the
          # dimmers'; mosquitto ACLs cannot match a topic prefix like
          # smarthome/pflanzenlicht-*. List the node ids if that ever matters.
          acl = [
            "readwrite smarthome/#" # state, set, status, ota
            "readwrite homeassistant/light/#" # discovery: lights only
          ];
        };

        # Home Assistant connects as a full client (subscribe to everything it
        # is configured for). Create its secret the same way.
        users.homeassistant = {
          passwordFile = "/var/lib/secrets/mosquitto-homeassistant-password";
          acl = [ "readwrite #" ];
        };
      }
    ];
  };

  # The sensor nodes reach the broker over the LAN, so open 1883 there.
  # (Unlike AdGuard, this is intentionally not scoped to tailscale0.)
  networking.firewall.allowedTCPPorts = [ 1883 ];
}
