# stack-ollama

[Ollama](https://ollama.com) and [Open WebUI](https://openwebui.com), as a
stack for [homelab-ngx](https://github.com/homelab-ngx/homelab-ngx).

Both services come from nixpkgs. Open WebUI connects to Ollama at
`http://127.0.0.1:11434` and keeps its chats, users and settings in SQLite
under `/var/lib/private/open-webui`. Ollama stores downloaded model weights in
`MODELS_DIR` (`/pool/ollama` inside the stack).

Models run on the CPU (`ollama-cpu`), with no GPU acceleration in this stack.
Web search (such as SearXNG) is not included; you can point Open WebUI at an
external search service in its Admin Panel.

## Getting started

1. Add the stack: `homelab stacks add github:homelab-ngx/stack-ollama`, or
   Add stack on the dashboard's Stacks page.
2. Set `MODELS_DIR` to a folder on your storage pool for downloaded models.
3. To sign in through your OIDC provider, set its three variables now (see
   below).
4. Approve the grants and start the stack.
5. Open `https://chat.<your domain>` and create the first account, which
   becomes the admin.

Pull models from Open WebUI under Admin Panel > Settings > Models, or from the
host with `ollama pull`:

```bash
systemd-run -M ollama --wait --pipe -E HOME=/root -- /run/current-system/sw/bin/ollama pull llama3.2:1b
```

## The Ollama API route

The `ollama.<your domain>` route exposes Ollama's HTTP API on port 11434 over
HTTPS to your private network. Ollama has no authentication, so anyone who can
reach that route can run, pull or delete models.

If only Open WebUI needs Ollama, decline the `ollama` route grant at approval
or later on the stack's page. Open WebUI still reaches Ollama over loopback.
Other stacks can reach Ollama at `http://ollama:11434` through a link while
the route grant is approved.

## Sign in through your OIDC provider

Any provider that serves `/.well-known/openid-configuration` works.

1. In your provider, add a confidential client with a secret and redirect URL
   `https://chat.<your domain>/oauth/oidc/callback`.
2. Set `OIDC_ISSUER_URL` to the issuer URL from its discovery document, such
   as `https://auth.example.com`.
3. Set `OIDC_CLIENT_ID` and `OIDC_CLIENT_SECRET` on the stack's page, or with
   `homelab stacks var set ollama <NAME> --value-stdin`.
4. Restart `open-webui.service` on the stack's page, or run
   `homelab services restart ollama-open-webui`.

Pass `--secret` when setting `OIDC_CLIENT_SECRET` from the CLI. All three
variables must be set, or Open WebUI starts without OIDC. Removing any of the
three and restarting turns OIDC off again.

Open WebUI asks for the scopes `openid email profile`. It takes the display
name from the `name` claim (falling back to `email`) and the account address
from `email`, reading the userinfo endpoint when either claim is missing from
the ID token.

The first account to sign in becomes the admin. Every account your provider
lets through after that is created with the `pending` role and cannot use Open
WebUI until an admin activates it under Admin Panel > Users, or changes the
default role. Restrict who may use the client in your provider as well.

A provider served by the same host, or on the internet, needs no grant. One
elsewhere on your network needs an egress grant:
`homelab stacks egress add ollama <address> 443/tcp`.

## Backup and restore

`open-webui-dump.service` copies every SQLite database under Open WebUI's data
folder (`webui.db` and any ChromaDB `chroma.sqlite3`) into
`/var/backup/open-webui/current` using SQLite's backup command. The live
databases, caches and downloaded Hugging Face models are excluded from
`/var/lib/private/open-webui`, while `.webui_secret_key` and uploaded files
stay included.

`MODELS_DIR` is not in the recommended backup folders because model weights
are large blobs that Ollama can download again.

To restore:

1. Stop `open-webui.service` on the stack's page, or run
   `homelab services stop ollama-open-webui`.
2. Restore `/var/lib/private/open-webui` and `/var/backup/open-webui` from
   your backup.
3. Copy the files from `/var/backup/open-webui/current` into
   `/var/lib/private/open-webui/data`, keeping the folder's owner.
4. Remove any leftover `*.db-wal`, `*.db-shm`, `*.sqlite3-wal` and
   `*.sqlite3-shm` files in `data`, then start `open-webui.service`.

<!-- manifest:start -->
<!-- Made from homelab-stack.json. Change the manifest, not these lines. -->

Ollama local model runner and Open WebUI chat interface.

## Services

- [Open WebUI](https://openwebui.com) (`open-webui.service`): User-friendly AI interface supporting Ollama and OpenAI-compatible APIs.
- [Ollama](https://ollama.com) (`ollama.service`): Get up and running with DeepSeek, Qwen, Gemma and other models locally.

## Grants

You approve each of these before the stack starts.

- Route: `chat.<your domain>` to port 8080 in the stack, with requests up to 100MB. Open WebUI web interface and file uploads.
- Route: `ollama.<your domain>` to port 11434 in the stack. Ollama HTTP API for clients on your private network (no authentication).
- Storage: the folder in `MODELS_DIR`, at `/pool/ollama` in the stack, read-write.

## Variables

| Name | Kind | Required | Default | Description |
| --- | --- | --- | --- | --- |
| `MODELS_DIR` | path | yes |  | Downloaded Ollama model weights. The stack's ollama user and group take its owner and group. |
| `OIDC_ISSUER_URL` | env | no |  | Your OIDC provider's issuer URL, such as https://auth.example.com. Set it with the two below to sign in to Open WebUI through the provider. |
| `OIDC_CLIENT_ID` | env | no |  | The client ID the provider gave Open WebUI. |
| `OIDC_CLIENT_SECRET` | secret | no |  | The client secret the provider gave Open WebUI. |

## Backup

The stack recommends these folders. None is backed up until you add it to a backup.

- Database copies: `/var/backup/open-webui` in the stack.
- Open WebUI data: `/var/lib/private/open-webui` in the stack.
  - Without `/data/*.db*`. The live database. The database copies cover it.
  - Without `/data/**/*.sqlite3*`. The live SQLite databases. The database copies cover them.
  - Without `/data/cache/**`. Temporary cache files.
  - Without `/static/**`. Static web assets, copied from the package at every start.
  - Without `/hf_home/**`. Downloaded Hugging Face models. Open WebUI downloads them again.
  - Without `/transformers_home/**`. Cached sentence-transformer models. Open WebUI downloads them again.

A backup run starts `open-webui-dump.service` in the stack and waits for it before it copies.

## Health

An update is kept when all of this holds, and rolled back when it does not.

- `open-webui.service` is active.
- `ollama.service` is active.
- Port 8080 answers at `/health`.

Manifest version 1.1, built with nixpkgs `nixos-unstable`. Runs on [homelab-ngx](https://github.com/homelab-ngx/homelab-ngx).

<!-- manifest:end -->

## License

MIT, see [LICENSE](LICENSE).
