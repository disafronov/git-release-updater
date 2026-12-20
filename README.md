# git-release-updater

A minimal Git release updater for systemd-managed deployments.

`git-release-update` moves a dedicated deployment checkout to the newest
stable SemVer tag advertised by its Git remote and restarts the associated
systemd unit only when the deployed revision actually changes. It is plain
Bash on top of Git, standard Linux utilities and systemd: no GitHub API, no
curl/jq, no daemon, no Docker integration and no credential storage.

Initial consumers are `opencode-worker` and `openclaw-assistant`, each on its
own Linux host, but nothing in the updater is application-specific.

## Requirements

- Linux with systemd (system units; the updater service runs as root)
- Bash 4.4 or newer
- Git
- util-linux (`flock`, `runuser`), coreutils and `getent`

The updater has no network dependencies of its own; Git uses the checkout
owner's existing remote configuration and credentials.

## Installation

```sh
sudo make install
```

`make install` puts the script in `/usr/local/bin`, the templated units in
`/etc/systemd/system` and creates `/etc/git-release-update`. Override
`PREFIX`, `BINDIR`, `UNITDIR`, `CONFIGDIR` or `DESTDIR` if needed; if you change
`PREFIX`, update `ExecStart=` in the service unit accordingly.

Then install one configuration file per consumer:

```sh
sudo install -m 0600 examples/opencode-worker.env.example \
  /etc/git-release-update/opencode-worker.env
sudo editor /etc/git-release-update/opencode-worker.env
sudo systemctl daemon-reload
sudo systemctl enable --now git-release-update@opencode-worker.timer
```

Run the first update manually and watch the journal:

```sh
sudo systemctl start git-release-update@opencode-worker.service
journalctl -u git-release-update@opencode-worker.service
```

The timer fires hourly with a persistent calendar schedule and a modest
randomized delay, so a missed run is caught up after downtime.

### Consumer setup examples

The user names, paths and unit names below are placeholders. The checkout must
be owned by `GRU_GIT_USER`, and that user needs working Git credentials (SSH
key or HTTPS credential helper) plus populated SSH `known_hosts`.

`opencode-worker`:

```sh
sudo useradd --create-home --shell /bin/bash opencode      # if it does not exist
sudo -u opencode git clone git@github.com:example/opencode-worker.git /srv/opencode-worker/app
sudo -u opencode ssh -T git@github.com                     # verify credentials once
sudo install -m 0600 examples/opencode-worker.env.example \
  /etc/git-release-update/opencode-worker.env
sudo editor /etc/git-release-update/opencode-worker.env
sudo systemctl daemon-reload
sudo systemctl enable --now git-release-update@opencode-worker.timer
sudo systemctl start git-release-update@opencode-worker.service
```

`openclaw-assistant`:

```sh
sudo useradd --create-home --shell /bin/bash openclaw      # if it does not exist
sudo -u openclaw git clone git@github.com:example/openclaw-assistant.git /srv/openclaw-assistant/app
sudo -u openclaw ssh -T git@github.com                     # verify credentials once
sudo install -m 0600 examples/openclaw-assistant.env.example \
  /etc/git-release-update/openclaw-assistant.env
sudo editor /etc/git-release-update/openclaw-assistant.env
sudo systemctl daemon-reload
sudo systemctl enable --now git-release-update@openclaw-assistant.timer
sudo systemctl start git-release-update@openclaw-assistant.service
```

## Configuration

Each instance reads `/etc/git-release-update/<instance>.env`, a systemd
`EnvironmentFile` (not a shell script - it is never sourced):

| Variable | Required | Meaning |
| --- | --- | --- |
| `GRU_CHECKOUT` | yes | Absolute path of the dedicated deployment checkout. |
| `GRU_REMOTE` | no | Git remote name or URL. Default: `origin`. |
| `GRU_GIT_USER` | yes | User owning the checkout; Git runs as this user. |
| `GRU_SYSTEMD_UNIT` | yes | systemd unit restarted after a revision change. |
| `GRU_SSH_IDENTITY_FILE` | no | Absolute path to an SSH identity readable by the checkout owner. Overrides SSH command settings when set. |
| `GRU_INITIALIZE` | no | Set to `1` for a one-time non-fast-forward switch. |

Examples for both consumers live in `examples/`. Replace paths, users and unit
names with the real ones; the examples deliberately use placeholders.

## Trust boundaries

- `/etc/git-release-update` and the per-instance EnvironmentFile are trusted
  deployment configuration. systemd reads the file as root *before* the
  updater starts, so the updater cannot validate it in time: keep the
  directory and every parent path root-owned and not writable by group or
  others, and the file root-owned with mode 0600. Anything that can write the
  file can execute code as root through variables such as `BASH_ENV`.
- The checkout is *not* trusted. Git always runs as `GRU_GIT_USER` with that
  user's `HOME`, so repository hooks, filters and configuration can only run
  with the checkout owner's privileges, never as root.
- Credentials are never copied or stored by the updater. Git uses the owner's
  existing SSH keys, agent or HTTPS credential helper. `GIT_TERMINAL_PROMPT=0`
  is set and a noninteractive SSH default (`BatchMode=yes`) is supplied only
  when neither `GIT_SSH_COMMAND`, `GIT_SSH` nor `core.sshCommand` is configured;
  an operator's SSH command, such as a per-repository deploy key, is preserved
  unless `GRU_SSH_IDENTITY_FILE` is explicitly set. That option selects the
  identity with `BatchMode=yes`, `IdentitiesOnly=yes` and `IdentityAgent=none`,
  without relying on an agent. The path must be absolute and cannot contain
  newline, carriage return, percent or dollar characters. Missing or unreadable
  files fail with configuration error 1 before remote access.
  SSH host key verification is never disabled. Unknown host keys fail the run;
  populate `known_hosts` for the checkout owner beforehand. Prefer SSH keys or
  a credential helper over credentials embedded in the remote URL.
- `systemctl` runs as root from the updater service, so the configured unit
  name is trusted input.
- The updater makes no application health guarantees and performs no data
  rollback: it only switches code revisions.

## Onboarding from a branch or untagged HEAD

A first run from a branch or untagged HEAD is allowed when the target tag is a
descendant of HEAD (a pure fast-forward: no commits are lost). Otherwise - and
whenever a recorded state does not match the checkout - the run fails closed.
After verifying the checkout, an operator can allow exactly one switch with
`GRU_INITIALIZE=1`, then remove it from the configuration file.

The updater never downgrades: if the newest advertised tag is older than the
deployed revision, it logs the situation and changes nothing.

## Tag selection

- Only strict stable SemVer is considered: optional `v` prefix,
  `MAJOR.MINOR.PATCH`, numeric components without leading zeros, no
  pre-release or build metadata.
- Versions are ordered numerically (`1.10.0` is newer than `1.9.0`).
- If both `1.2.3` and `v1.2.3` exist, the run is refused as ambiguous.
- The chosen tag is fetched into a private ref - local tags are never touched -
  and the fetched object must match the advertised one before it is peeled to
  a commit. Annotated and lightweight tags are both supported.
- A stable tag that moved to another commit is refused. Local tags are only
  trusted when the remote advertises the same object; otherwise they are
  ignored (or the run is refused if they disagree).

## Checkout safety

- The checkout must be the top level of its Git work tree and owned by
  `GRU_GIT_USER`.
- Tracked staged or unstaged changes abort the run.
- The updater never runs `git clean`, `git reset --hard` or `git stash`.
- The switch uses `git switch --detach --no-overwrite-ignore`, so untracked
  and ignored files (for example a local `.env`) are preserved; if the target
  revision would overwrite one, the run fails instead.
- Use a dedicated deployment checkout, not somebody's working copy.

## Restart, rollback and interruption

- The unit is restarted only after a verified checkout switch, and never when
  the target commit is already deployed.
- An intentionally stopped unit (`inactive`) is not started. The checkout is
  still updated, and the next service start uses the new revision.
- If the restart fails, the updater records a pending rollback, switches back
  to the previous commit, restarts the previous revision, and still exits
  non-zero. The rollback is marked applied only after that restart succeeds:
  an interruption or another restart failure is retried by the next
  invocation. A unit that was running before the update is restarted even if
  the failed restart left it inactive; an intentionally stopped unit is not
  started.
- Before switching, the updater records a `pending` state. If the run is
  interrupted between the switch and the restart, the next invocation verifies
  that the checkout is clean and at the recorded revision, then restarts the
  already checked-out revision instead of mistaking it for success. If the
  checkout is still at the previous commit, the pending state is discarded
  because no restart is owed.
- The lock and state files are per canonical checkout:
  `/run/lock/git-release-update/` and `/var/lib/git-release-update/` when run
  as root, a per-user runtime directory otherwise.

## Concurrency

A `flock` lock keyed by the canonical checkout path serializes runs. Symlinks
and aliases of the same checkout share the lock; a second concurrent run exits
with status 2 instead of touching the checkout.

## Exit codes

| Code | Meaning |
| --- | --- |
| 0 | Updated, already up to date, no eligible tag, or refused downgrade. |
| 1 | Usage or configuration error. |
| 2 | Another instance is running for the same checkout. |
| 3 | Remote listing or fetch error. |
| 4 | Unsafe or ambiguous checkout state; nothing was changed (or it was restored). |
| 5 | Restart or rollback failure; inspect the journal. |

All diagnostics go to stderr, which systemd forwards to the journal. The
updater never prints the configured remote URL (it shows a remote name or
`<remote-url>`) and never prints credentials. Git's own diagnostics are passed
through unchanged and may echo the remote URL or local paths; do not embed
credentials in remote URLs.

## Testing

```sh
make test          # regression tests: local bare remotes + fake systemctl
make shellcheck    # if shellcheck is installed
make all           # both
```

The tests need no root, network, credentials or running services. They cover
numerical ordering, pre-release exclusion, annotated/lightweight tags,
ambiguous and moved tags, no-op and no-downgrade runs, dirty checkouts,
untracked/ignored collisions, remote/fetch/checkout failures, restart failure
and rollback, interrupted update and rollback recovery, SSH command precedence
and concurrent runs. CI runs the same tests plus ShellCheck and
`systemd-analyze verify`.

## Limitations

- The initial clone and the application service itself are managed outside
  this tool.
- No health check of the restarted application and no data rollback.
- Ancestry checks assume a non-shallow deployment checkout.
- The updater does not update itself or deploy hosts.

## Release process

Releases are published from `main` by the shared semantic-release workflow
(`.github/workflows/semantic.yml`). Use conventional commit messages.
