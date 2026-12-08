{ lib, pkgs, ... }:

# Ollama (CPU) and Open WebUI from nixpkgs' modules.
#
# State layout:
#   /pool/ollama                 model weights (MODELS_DIR, owned by ollama:ollama)
#   /var/lib/private/open-webui  Open WebUI state (DynamicUser: .webui_secret_key,
#                                data/webui.db, data/uploads, data/vector_db)
#   /var/backup/open-webui       SQLite database copies made by open-webui-dump.service

let
  webuiDataDir = "/var/lib/private/open-webui";
  webuiDumpDir = "/var/backup/open-webui";
  webuiPort = 8080;
  ollamaPort = 11434;

  # A copy of every SQLite database under Open WebUI's data directory, made
  # with SQLite's backup API so a backup never catches a write halfway.
  dumpDb = pkgs.writeShellScript "open-webui-dump" ''
    set -eu
    install -d -m 0700 ${webuiDumpDir}
    if [ ! -d ${webuiDataDir}/data ]; then
      echo "no data yet"
      exit 0
    fi
    rm -rf ${webuiDumpDir}/new
    install -d -m 0700 ${webuiDumpDir}/new
    cd ${webuiDataDir}/data
    find . \( -name '*.db' -o -name '*.sqlite3' \) -type f | while read -r db; do
      install -d -m 0700 "${webuiDumpDir}/new/$(dirname "$db")"
      ${pkgs.sqlite}/bin/sqlite3 "$db" ".backup '${webuiDumpDir}/new/$db'"
    done
    rm -rf ${webuiDumpDir}/old
    if [ -d ${webuiDumpDir}/current ]; then mv ${webuiDumpDir}/current ${webuiDumpDir}/old; fi
    mv ${webuiDumpDir}/new ${webuiDumpDir}/current
    rm -rf ${webuiDumpDir}/old
  '';

  # Open WebUI's public URL, and sign-in through an OIDC provider when
  # OIDC_ISSUER_URL, OIDC_CLIENT_ID and OIDC_CLIENT_SECRET are set. Runs as
  # root ("+"), since /run/secrets is root's; systemd loads the env file
  # before Open WebUI starts.
  startEnv = pkgs.writeShellScript "open-webui-env" ''
    set -eu
    value() { if [ -s "/run/secrets/$1" ]; then cat "/run/secrets/$1"; fi; }
    quote() { printf '"%s"' "$(printf '%s' "$1" | ${pkgs.gnused}/bin/sed 's/[\\"`$]/\\&/g')"; }
    env=/run/open-webui/start.env
    rm -f "$env"
    umask 077
    domain=$(value HOMELAB_DOMAIN)
    issuer=$(value OIDC_ISSUER_URL)
    client=$(value OIDC_CLIENT_ID)
    secret=$(value OIDC_CLIENT_SECRET)
    {
      if [ -n "$domain" ]; then
        echo "WEBUI_URL=$(quote "https://chat.$domain")"
      fi
      if [ -n "$issuer" ] && [ -n "$client" ] && [ -n "$secret" ]; then
        discovery="''${issuer%/}"
        case "$discovery" in
          */.well-known/openid-configuration) ;;
          *) discovery="$discovery/.well-known/openid-configuration" ;;
        esac
        echo "OPENID_PROVIDER_URL=$(quote "$discovery")"
        echo "OAUTH_CLIENT_ID=$(quote "$client")"
        echo "OAUTH_CLIENT_SECRET=$(quote "$secret")"
        if [ -n "$domain" ]; then
          echo "OPENID_REDIRECT_URI=$(quote "https://chat.$domain/oauth/oidc/callback")"
        fi
        echo "ENABLE_OAUTH_SIGNUP=true"
      fi
    } > "$env"
  '';
in
{
  # nixpkgs marks Open WebUI's custom BSD-3-Clause license with branding
  # requirements as unfree.
  nixpkgs.config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) [ "open-webui" ];

  services.ollama = {
    enable = true;
    package = pkgs.ollama-cpu;
    user = "ollama";
    group = "ollama";
    host = "0.0.0.0";
    port = ollamaPort;
    modelsDir = "/pool/ollama";
  };

  # nixpkgs' ollama module sets DynamicUser and PrivateUsers even with a static
  # user. Clear both so ollama runs as the static user whose uid/gid the host
  # module takes from MODELS_DIR.
  systemd.services.ollama.serviceConfig = {
    DynamicUser = lib.mkForce false;
    PrivateUsers = lib.mkForce false;
  };

  services.open-webui = {
    enable = true;
    host = "0.0.0.0";
    port = webuiPort;
    environment = {
      OLLAMA_BASE_URL = "http://127.0.0.1:${toString ollamaPort}";
      SCARF_NO_ANALYTICS = "True";
      DO_NOT_TRACK = "True";
      ANONYMIZED_TELEMETRY = "False";
      ENABLE_VERSION_UPDATE_CHECK = "False";
    };
  };

  systemd.services.open-webui = {
    after = [ "ollama.service" ];
    wants = [ "ollama.service" ];
    serviceConfig = {
      ExecStartPre = lib.mkBefore [ "+${startEnv}" ];
      EnvironmentFile = [ "-/run/open-webui/start.env" ];
    };
  };

  systemd.services.open-webui-dump = {
    description = "Copy Open WebUI's databases for a backup";
    path = [ pkgs.coreutils pkgs.findutils ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = dumpDb;
    };
  };

  environment.systemPackages = [ pkgs.sqlite ];
}
