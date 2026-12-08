{ config, pkgs, ... }:
{
  imports = [
    ../../modules/nixos/docker-services
  ];

  virtualisation.arion.projects."audiomuse-ai".settings = {
    services."audiomuse-redis".service = {
      image = "redis:7-alpine";
      restart = "unless-stopped";
      volumes = [
        "/data/audiomuse-ai/redis:/data"
      ];
    };

    services."audiomuse-postgres".service = {
      image = "postgres:15-alpine";
      restart = "unless-stopped";
      environment = {
        POSTGRES_USER = "audiomuse";
        POSTGRES_PASSWORD = "audiomuse";
        POSTGRES_DB = "audiomusedb";
      };
      volumes = [
        "/data/audiomuse-ai/postgres:/var/lib/postgresql/data"
      ];
      healthcheck = {
        test = ["CMD-SHELL" "pg_isready --dbname=audiomusedb --username=audiomuse"];
        start_period = "20s";
        interval = "30s";
      };
    };

    services."audiomuse-flask".service = {
      image = "ghcr.io/neptunehub/audiomuse-ai:3.1.1";
      restart = "unless-stopped";
      env_file = [ config.age.secrets."audiomuse-jellyfin-token".path ];
      environment = {
        SERVICE_TYPE = "flask";
        MEDIASERVER_TYPE = "jellyfin";
        JELLYFIN_URL = "http://host.docker.internal:8096";
        JELLYFIN_USER_ID = "2f4f189341894a5ea56edb6fe765a9b2";
        POSTGRES_HOST = "audiomuse-postgres";
        POSTGRES_USER = "audiomuse";
        POSTGRES_PASSWORD = "audiomuse";
        POSTGRES_DB = "audiomusedb";
        POSTGRES_PORT = "5432";
        REDIS_URL = "redis://audiomuse-redis:6379/0";
        AI_MODEL_PROVIDER = "NONE";
        TOP_N_CLUSTERING_PLAYLIST = "3";
        CLAP_ENABLED = "true";
        TZ = "UTC";
      };
      volumes = [
        "/data/audiomuse-ai/temp-audio-flask:/app/temp_audio"
        "/data/audiomuse-ai/plugins-flask:/app/plugin/installed"
      ];
      extra_hosts = ["host.docker.internal:host-gateway"];
      ports = ["127.0.0.1:8000:8000"];
      depends_on = ["audiomuse-redis" "audiomuse-postgres"];
    };

    services."audiomuse-worker".service = {
      image = "ghcr.io/neptunehub/audiomuse-ai:3.1.1";
      restart = "unless-stopped";
      env_file = [ config.age.secrets."audiomuse-jellyfin-token".path ];
      environment = {
        SERVICE_TYPE = "worker";
        MEDIASERVER_TYPE = "jellyfin";
        JELLYFIN_URL = "http://host.docker.internal:8096";
        JELLYFIN_USER_ID = "2f4f189341894a5ea56edb6fe765a9b2";
        POSTGRES_HOST = "audiomuse-postgres";
        POSTGRES_USER = "audiomuse";
        POSTGRES_PASSWORD = "audiomuse";
        POSTGRES_DB = "audiomusedb";
        POSTGRES_PORT = "5432";
        REDIS_URL = "redis://audiomuse-redis:6379/0";
        AI_MODEL_PROVIDER = "NONE";
        TOP_N_CLUSTERING_PLAYLIST = "3";
        CLAP_ENABLED = "true";
        TZ = "UTC";
      };
      volumes = [
        "/data/audiomuse-ai/temp-audio-worker:/app/temp_audio"
        "/data/audiomuse-ai/plugins-worker:/app/plugin/installed"
      ];
      extra_hosts = ["host.docker.internal:host-gateway"];
      depends_on = ["audiomuse-redis" "audiomuse-postgres"];
    };
  };

  # AudioMuse's own AI naming only picks one word to put next to the genre and
  # never sees the tracks, so name the playlists from outside instead.
  systemd.services.audiomuse-name-playlists = {
    description = "Name AudioMuse playlists with Claude";
    after = [ "network-online.target" "navidrome.service" "arion-audiomuse-ai.service" ];
    wants = [ "network-online.target" ];
    # Claude Code comes from cjen1's profile, with its login.
    path = [ config.virtualisation.docker.package pkgs.curl pkgs.jq "/home/cjen1/.nix-profile" ];
    serviceConfig = {
      Type = "oneshot";
      User = "cjen1";
      TimeoutStartSec = "10min";
      ExecStart = pkgs.lib.getExe (pkgs.writeShellApplication {
        name = "audiomuse-name-playlists";
        text = builtins.readFile ./audiomuse-name-playlists.sh;
      });
    };
    # AudioMuse's own schedule (in its database, see /cron in its UI) is daily:
    # analysis at 01:00 UTC, then clustering at 02:00 UTC.
    startAt = "04:00";
  };
}
