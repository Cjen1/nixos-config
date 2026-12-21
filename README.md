# Nix configurations

Each machine owns an independent flake and lock file under `hosts/`. Shared NixOS and Home Manager modules live under `modules/` and are imported explicitly by each host.

| Host | Configuration | CI build |
| --- | --- | --- |
| `graphite` | NixOS with embedded Home Manager | Yes |
| `mercury` | NixOS with embedded Home Manager | Yes |
| `hematite` | NixOS with embedded Home Manager | No |
| `jasper` | NixOS with embedded Home Manager | No |
| `shale` | NixOS with embedded Home Manager | No |
| `msft` | Standalone Home Manager | No |

## Build and activate

For a NixOS host:

```sh
nix build ./hosts/mercury#nixosConfigurations.mercury.config.system.build.toplevel
sudo nixos-rebuild switch --flake ./hosts/mercury#mercury
```

For MSFT Home Manager:

```sh
nix build ./hosts/msft#homeConfigurations.cjen1-msft.activationPackage
home-manager switch --flake ./hosts/msft
```

MSFT Home Manager installs `/explain-code` for guided explanations and
`/explain-code-view` for opening and using the viewer. The viewer and VS Code
extensions (`semantic-views`, `review-staging`) share one locked Review Runes
Git input. The launcher installs npm dependencies on first use under
`$XDG_STATE_HOME/review-runes` (default `~/.local/state/review-runes`).
New viewer processes use the pinned `cjen1-msft/difftastic` affine-gap fork
without changing global Git settings.

Each host needs read
access to `cjen1-msft/review-runes`. Bump with
`nix flake update review-runes --flake ./hosts/msft`, switch locally, then
publish the lock change and run `msft-fleet-update`. If VS Code Server isn't
installed yet, connect once and run `install-review-runes` on that host.

## Shared Lean packages

MSFT Home Manager installs Lean 4.35.0 and roots one mathlib 4.35.0 package,
including its transitive dependencies, under `~/.local/share/lean-shared`.
Nix substitutes the compressed mathlib archive from `cache.nixos.org` when
available and materializes it once per store; otherwise it builds it once.
Projects do not need their own Nix flake.

The shared TUI profile installs Lean and Lake, with elan as a lower-priority
fallback. MSFT shells use the same pinned Lean as the shared mathlib packages;
new Bash and Fish shells on cs1/cs2 resolve the Home Manager toolchain first.

```sh
lean-share /path/to/lean-project
lean-share --replace /path/to/existing-project
```

The command checks `lean-toolchain` and every shared dependency's exact revision
in `lake-manifest.json`. It symlinks `.lake/packages/<name>` to the immutable
Nix package and `.lake/package-overrides.json` to the shared Lake overrides.
Unrelated dependencies, project source edits and local `.lake/build` outputs
are preserved. Existing custom overrides or incompatible versions are errors.
Use the installed Nix `lean` and `lake`; these take precedence over elan's
switcher commands. Other toolchains remain available explicitly through elan.

`--replace` reclaims existing clean matching Git dependency checkouts, after
checking that no running build uses the project or old dependency directories.
It refuses local dependency edits. Interrupted replacements can be rerun with
the same arguments. `--dry-run` performs all preflight checks without changing
files. Already-shared directories remain shared; their old clean dependency
copies are replaced only once.

Do not run `lake update` or `lake exe cache get` on linked projects: they can
repopulate the old caches. Keep manifests pinned. When changing the shared
version, update the `lean-nixpkgs` lock and mathlib Git revision/version guard
in `modules/home-manager/lean.nix`, then run
`scripts/check-lean-nixpkgs-cache.sh`. Sharing never upgrades project pins.

Run the migration safety checks with
`nix build --impure --file tests/test-lean-share.nix --no-link`.
The real import check is
`python3 tests/test-lean-share-live.py --shared ~/.local/share/lean-shared --lake "$(command -v lake)"`.

## MSFT remote fleet

Declare named remote hosts in `hosts/msft/fleet-registry.nix`. The registry starts
empty. Each entry must contain exactly one connection method:

```nix
{
  cs1 = { codespace = "magical-unicorn-workspace"; };
  server1 = { ssh = "root@example-host"; };
}
```

Apply the laptop's Home Manager configuration after changing the registry.
It generates SSH aliases, so `ssh cs1` connects through GitHub CLI and
`ssh server1` uses ordinary SSH. Codespace aliases use `root`, matching CCF's
SSH devcontainer. The activation adds a top-level include to `~/.ssh/config`
without replacing its existing host definitions. If another configuration
manager owns that file through a symlink, add `Include ~/.ssh/msft-fleet.conf`
at the top through that manager instead.

`MSFT_FLEET_FILE` points to the generated JSON registry. Entries are tagged
variants: `{"kind":"codespace","data":{"name":"..."}}` or
`{"kind":"ssh","data":{"destination":"root@example-host"}}`, with no unused
transport fields. The Nix registry keeps the shorthand shown above.
Authenticate GitHub CLI
on the laptop with `gh auth login --scopes codespace`. The services use
those saved credentials, not variables sourced by an interactive shell.

After registering a new CCF SSH Codespace and applying Home Manager, run:

```sh
msft-fleet-bootstrap cs1
```

The command uses the registered SSH alias, which also starts stopped Codespaces.
It requires root login and preinstalled Git and curl. It installs Nix only when
absent, without an init service, and clones `Cjen1/nixos-config` branch `main`
into `/root/nixos-config`. It builds and activates the remote Home Manager
configuration, including Copilot's assisted permission default.

Remote activation also links the managed Copilot instructions and skills into
`/workspaces/.copilotd/state/copilot-home/` for copilotd.
It leaves the daemon's runtime home, sessions, and authentication unchanged,
and fails rather than replacing an unexpected file or symlink at that path.
After activation, start a fresh copilotd session to load the instructions and skills.

Remote activation also patches the local
`/workspaces/CCF/.devcontainer/azurelinux4-copilotd/start_copilotd.sh`, when present,
to source a Home Manager-managed Nix environment before starting the daemon.
It also patches the legacy `/root/.local/state/copilotd-restart/start.sh` launcher when present.
Both launchers register using the fleet alias (`cs1`, `cs2`, `cs3`), resolved from `fleet-registry.nix` at daemon startup.
The real `CODESPACE_NAME` and environment identity are unchanged; unregistered Codespaces retain their original names.
The patch is repeatable and leaves a local modification in the CCF checkout;
it does not change the shared devcontainer configuration or restart running sessions.
It takes effect at the next daemon startup. If the launcher is replaced, rerun
bootstrap or update to reapply the patch. Non-Nix hosts are unaffected.

Bootstrap and update copy the laptop's `~/.env`, if present, to `/root/.env`
after activation. The copy atomically replaces the remote file with mode `0600`;
new remote shells load its variables, including any PAT. A missing local file
leaves the remote file untouched. Copy failures fail that host's operation.
Credentials travel over SSH and are never stored in the Nix store.

Rerunning bootstrap fast-forwards a clean `main` checkout to `origin/main`.
It refuses dirty checkouts (including untracked files), local-only commits,
other branches, unexpected repository origins, and non-checkout directories.
SSH failures and installation, build, or activation failures return nonzero
with error context; correct the reported problem and rerun. Generic SSH entries
use the same command but must also provide a root Azure Linux environment.

Codespace rebuilds can erase `/root` and `/nix`; rerun bootstrap after a rebuild.
This does not restore interrupted Copilot sessions.

Home Manager installs `msft-fleet-bootstrap`, `msft-fleet-update`, and
`msft-fleet-keepalive` in the laptop's `PATH`. Update all registered hosts, or
select aliases:

```sh
msft-fleet-update
msft-fleet-update cs1 server1
```

For a full rollout from a clean, published checkout on WSL, run
`bash hosts/msft/deploy-and-restart.sh`. A dedicated tmux session switches
WSL Home Manager, updates the fleet, then restarts and checks each `copilotd`,
WSL last. Active turns may be interrupted. Desktop must be running to relaunch
the WSL daemon. The worker survives the daemon restart, not a WSL shutdown.
Follow `~/.local/state/msft-deploy/deploy.log` through `deploy exit=0`.

Update assumes bootstrap is complete: it never installs Nix or clones a missing
checkout. It fast-forwards and activates `origin/main` with the same checkout
protections as bootstrap. Stopped Codespaces start through the SSH proxy.
Updates run sequentially and continue after host failures, then return nonzero
with the failed aliases. Invalid aliases are rejected before any host is updated.
Empty fleets are a no-op. Connections use a 30-second connect timeout and detect
unresponsive peers through SSH keepalives; builds have no overall time limit.

Each Codespace gets a laptop-only user service named
`codespace-keepalive-<alias>.service`. It holds a GitHub CLI SSH command open so
the CLI sends activity heartbeats, automatically starts stopped Codespaces,
and retries failed connections after 60 seconds. Ordinary SSH entries get a
`fleet-report-tunnel-<alias>.service` instead. Home Manager starts added services and stops removed ones;
remove an entry and apply the configuration to end management.
The service runs `msft-fleet-keepalive <alias>`; there is no need to launch a
separate keepalive process manually.

The services require the laptop's Linux environment and user systemd manager
to remain running. GitHub's 12-hour runtime limit still applies. Reconnection
does not restore Copilot, tmux sessions, or other interrupted processes.
Inspect a service with:

```sh
systemctl --user status codespace-keepalive-cs1.service
journalctl --user -u codespace-keepalive-cs1.service
```

### SSH from cs2 through this host

cs2 has `reverseSocksPort = 1080` in the fleet registry. The laptop-only
`fleet-socks-cs2.service` maintains a separate reverse SSH SOCKS tunnel:
cs2's `127.0.0.1:1080` routes TCP connections through this host's network.
It reconnects after failures and does not depend on the report relay.
No inbound SSH server, copied private keys, or forwarded SSH agent is needed.
Only processes on cs2 can reach the proxy; this gives them access to networks
reachable from the laptop while the tunnel is running.

On cs2, use its own destination credentials and a SOCKS-capable netcat:

```sh
nix shell nixpkgs#netcat-openbsd --command \
  ssh -o 'ProxyCommand=nc -X 5 -x 127.0.0.1:1080 %h %p' user@destination
```

The laptop's Linux environment and user systemd manager must remain running.
Inspect or stop the tunnel with
`systemctl --user status fleet-socks-cs2.service` or
`systemctl --user stop fleet-socks-cs2.service`. Remove `reverseSocksPort`
and apply Home Manager to disable it persistently. Other nodes have no SOCKS
proxy unless explicitly configured.

Verify loopback binding and real traffic back to this host with
`python3 tests/check-fleet-socks.py cs2`.

### Remote HTML reports

With a nonempty fleet, Home Manager also runs `msft-report-relay.service`: an
unprivileged SSH server bound only to `127.0.0.1:2222`. Each managed fleet
connection forwards the node's `127.0.0.1:5588` back to that server. Interactive
SSH connections do not own or duplicate these tunnels. Both ports must be free
on their respective machines; forwarding failures are logged and retried.

On a bootstrapped remote, keep the HTTP server and forwarding helper in dedicated,
report-specific tmux sessions (or an equivalent service manager), not tool-owned
background processes that can be killed when an agent turn/session ends. Serve
only the report directory on loopback. The `html-report` skill includes a
repeatable tmux setup with separate HTTP, URL and tunnel logs. Its commands run:

```sh
python3 -m http.server 8765 --bind 127.0.0.1 --directory /path/to/reports
msft-report-forward 8765
```

The helper prints `http://localhost:<allocated-host-port>`. Append the report's
relative path and open the URL in the host's browser. One server can serve many
reports; multiple nodes or helpers get distinct host ports automatically.
Keep both processes running after the agent finishes and during follow-up edits;
stop only the report's sessions when the user explicitly asks. Edit the same
canonical HTML file in place (prefer an atomic file replacement), preserving the
served directory, app port, tunnel and browser URL. Reloading that URL should
show the updated report; content changes do not require restarting either
process. Reuse healthy sessions and do not overwrite another report's state or
kill its port owner. If a managed connection disconnects, the helper logs the
failure and retries every five seconds, reading the current relay credentials
on each attempt. Once the fleet connection returns, the helper reclaims its
original host port so the
same browser URL works again. If that port is occupied, it keeps retrying rather
than silently changing the URL. Retry and recovery messages go to stderr; stdout
contains only the initial URL. Initial connection failures are retried too.
Without a running host user manager, the relay is unavailable.

Leave the helper running during an outage; do not wrap it in another retry loop.
Stop it with Ctrl-C or SIGTERM, which also stops its SSH child. Reconnection
cannot survive the remote process itself being stopped, for example by a
Codespace restart. Tmux does not survive a machine restart either. Restore only
missing processes, leaving healthy ones alone; if the helper was restarted,
verify and communicate its newly allocated URL.

Every managed connection generates a fresh Ed25519 client key and delivers it
and the pinned relay host key over the existing authenticated fleet SSH
connection. Remote credentials are installed with mode `0600` under
`~/.config/msft-report-relay`. The host deletes its temporary private key after
preparing the credential payload. Authorization checks the supervising process's
PID and Linux start time, so leftover keys are rejected after a crash or PID
reuse. Keys permit only loopback reverse forwarding: no shell, commands, local
forwarding, agent forwarding, or public listeners. No personal SSH keys are
copied or agents forwarded.

The stable relay host key lives in `~/.local/state/msft-report-relay`, not the
Nix store. Applying Home Manager does not rotate it. Removing a fleet entry
stops its managed connection and invalidates its session key. This is not a
security boundary against a compromised remote's own administrator, who can
read that node's live relay credential and use its permitted forwarding.
The host must provide a root-owned `/usr/bin/env`; OpenSSH uses it to launch
the pinned Nix authorization helper because it rejects command paths through
the group-writable Nix store.

Inspect the relay with `journalctl --user -u msft-report-relay.service`.
Run the registry, bootstrap/update, mocked keepalive, and ephemeral-key checks:

```sh
nix build --impure --file tests/test-msft-fleet.nix --no-link
```

Exercise real concurrent nested SSH forwarding and denied access on the host:

```sh
nix-shell tests/test-msft-fleet.nix --run 'python3 tests/test-msft-report-relay.py'
```

These live checks run outside the build sandbox because its `nixbld` account
has no login shell. They use temporary SSH servers and keys, not fleet nodes.

## Copilot permissions

The shared Copilot Nix module sets `defaultPermissionMode` to `assisted` during
Home Manager activation. Remote bootstrap already runs that activation, so it
needs no separate settings step. Copilot's settings command preserves other
user preferences.

This default applies to new interactive sessions, not resumed sessions.
Assisted approval reviews tool requests and may still ask for permission.
It does not grant unrestricted access.

Check settings preservation and repeat activation with
`python3 tests/test-copilot-settings.py`.

## Update dependencies

Update only one host's dependencies:

```sh
nix flake update --flake ./hosts/mercury
```

To update a packaged coding agent, run its `bump.sh` with a version or omit the
version for `latest`:

```sh
./modules/home-manager/github-copilot-cli/bump.sh
./modules/home-manager/codex-cli/bump.sh 0.151.0
./modules/home-manager/opencode-cli/bump.sh
./modules/home-manager/claude-code/bump.sh
```

The scripts update the npm manifests and Nix hash without building the package.
They use Mercury's pinned nixpkgs, reuse matching dependencies from the previous
Nix cache, and download only missing tarballs. If the previous cache is absent,
they fetch all dependencies. A lockfile that matches the cached copy retains its
hash without prefetching.

To also verify the full package build, add `--build`. The build reuses the
prefetched cache:

```sh
./modules/home-manager/github-copilot-cli/bump.sh --build
```

Run the offline bump-script checks with `python3 tests/test-bump-npm-package.py`.
Use `--integration` to compare a merged cache against the pinned prefetcher and
verify the full build. Use `--benchmark <baseline-revision>` to compare repeat
Codex bumps against an earlier Git revision. These two modes use temporary
package copies and download dependencies.

Jasper owns its Agenix declarations, recipients, and encrypted files under `hosts/jasper/secrets/`. Its flake also owns the restricted `custom-tooling` input, so evaluate it only where that Forgejo instance is reachable.

## Lean 4 in Neovim

The shared Neovim configuration, also available as `vim`, includes a pinned
[Lean 4 Tree-sitter grammar](https://github.com/Julian/tree-sitter-lean) for
highlighting and folding `.lean` files. The static grammar cannot fully parse
user-defined Lean syntax. This does not install a Lean language server.

After changing the grammar, run the integration check from the repository root:

```sh
nix build --impure --file tests/test-neovim-lean.nix --no-link
```
