{...}:
let
  version = "3.4.1";
in
{
  imports = [
    ../../modules/nixos/docker-services
  ];

  virtualisation.arion.projects."immich".settings = {
    services."immich-server".service = {
      image = "ghcr.io/immich-app/immich-server:v${version}";
      restart = "unless-stopped";
      volumes = [
        "/data/media/immich/upload:/usr/src/app/upload"
        "/etc/localtime:/etc/localtime:ro"
      ];
      environment = {
        # Preserve the media paths already stored in the database.
        IMMICH_MEDIA_LOCATION = "/usr/src/app/upload";
        DB_HOSTNAME = "immich-postgres";
        DB_USERNAME = "postgres";
        DB_PASSWORD = "postgres";
        DB_DATABASE_NAME = "immich";
        REDIS_HOSTNAME = "immich-redis";
      };
      ports = ["127.0.0.1:2283:2283"];
      depends_on = ["immich-redis" "immich-postgres"];
    };

    services."immich-machine-learning".service = {
      image = "ghcr.io/immich-app/immich-machine-learning:v${version}";
      environment.MACHINE_LEARNING_MODEL_REVISION = "v2";
      restart = "unless-stopped";
      volumes = [
        "/data/media/immich/model-cache:/cache"
      ];
    };

    services."immich-redis".service = {
      image = "docker.io/valkey/valkey:8-alpine";
      restart = "unless-stopped";
      healthcheck = {
        test = ["CMD" "valkey-cli" "ping"];
        start_period = "20s";
        interval = "30s";
      };
    };

    services."immich-postgres".out.service.shm_size = "128mb";
    services."immich-postgres".service = {
      image = "ghcr.io/immich-app/postgres:14-vectorchord0.4.3-pgvectors0.3.0";
      restart = "unless-stopped";
      environment = {
        POSTGRES_PASSWORD = "postgres";
        POSTGRES_USER = "postgres";
        POSTGRES_DB = "immich";
        POSTGRES_INITDB_ARGS = "--data-checksums";
      };
      volumes = [
        "/data/media/immich/postgres:/var/lib/postgresql/data"
      ];
      healthcheck = {
        test = ["CMD-SHELL" "pg_isready --dbname=immich --username=postgres"];
        start_period = "20s";
        interval = "30s";
      };
    };
  };

}
