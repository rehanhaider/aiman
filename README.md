# aiman

Central store for my AI tooling: the skill library, the agent instruction files I run
globally, the analysis behind them, and the helper scripts.

Skills install two ways: copied into a project's agent directories with the `aiman` CLI,
or from the **Claude Code plugin marketplace** this repo publishes, when a project
wants a pinned version.

## Layout

| Path | What lives there |
| --- | --- |
| `skills/` | The skill library — one directory per skill, each with a `SKILL.md`. See [skills/README.md](skills/README.md) for the catalog and conventions. |
| `.claude-plugin/marketplace.json` | The registry: one entry per skill, with its version. Generated from `skills/` by `aiman registry` — don't hand-edit names, sources, or descriptions. |
| `global.json` | The global skills, linked into `~/.claude/skills` and `~/.agents/skills` on every device, and the devices `aiman sync` updates. See [Global skills](#global-skills). |
| `scripts/` | `skills.ts` — the `aiman` CLI — and `ai-status`, which shows Claude, Codex and Cursor usage on one screen. See [ai-status](#ai-status). |
| `snapshots/` | The instruction files as deployed — `snapshots/claude/CLAUDE.md` (`~/.claude/CLAUDE.md`) and `snapshots/codex/AGENTS.md` (`~/.codex/AGENTS.md`). `snapshots/claude/settings.json` holds the keys this repo owns in `~/.claude/settings.json`, today only `hooks`. Edit them here, then run `aiman deploy`. |
| `analysis/` | Working notes the instruction files came out of, e.g. the per-model failure analyses in `analysis/AGENTS/`. |

## ai-status

One screen for the rate limits of all three agents, refreshed every five minutes
(`ai-status --once` prints it once and exits). Symlink it onto your PATH:

```bash
ln -s ~/Projects/aiman/scripts/ai-status ~/.local/bin/ai-status
```

It runs on Linux and macOS with bash 3.2 or later. Each section needs its tool
installed and logged in. A section whose CLI is missing prints a note instead:

- **Claude** — `claude -p /usage`.
- **Codex** — `codex app-server`, asked for `account/rateLimits/read` over JSON-RPC.
- **Cursor** — `cursor-agent` must be logged in. The script reads its saved token
  (from the macOS Keychain, or `~/.config/cursor/auth.json` on Linux) and asks
  Cursor's usage service directly, the same one the `/usage` panel reads.

Also needs `curl` and `jq`.

## Install the CLI once

From this repo:

```bash
npm link
```

That puts `aiman` on your PATH. The library always lives here; `check` / `registry` /
`release` operate on this repo. `link` / `unlink` always target the directory you
are standing in.

## Install skills into a project

`cd` into any project, then:

```bash
aiman link                 # all skills → .claude/skills and .agents/skills
aiman link forge hallmark  # just these
aiman unlink forge         # remove
```

Claude Code reads `.claude/skills`; Codex and Cursor read `.agents/skills`. Both
get a real copy (not a symlink). Re-run `aiman link` after editing a skill here
so project copies refresh.

A leftover symlink is replaced with a copy. A directory this command previously
installed is refreshed. Any other real directory is never overwritten; it is
reported and skipped. `aiman unlink` only removes copies (or leftover symlinks)
this library installed.

## Install as a Claude Code plugin instead

Use this when a project should pin a version rather than track the working copy.
Add the marketplace once per machine, then install what you want:

```bash
claude plugin marketplace add rehanhaider/aiman
claude plugin install hallmark@aiman                   # global, all projects
claude plugin install hallmark@aiman --scope project   # this repo only
```

A project-scope install writes `extraKnownMarketplaces` and `enabledPlugins` into that
repo's `.claude/settings.json`, so the repo records which skills it expects. Plugin skills
are namespaced: `hallmark` is invoked as `/hallmark:hallmark`.

Each installed skill costs roughly 30 tokens of always-on context, so installing all
fifteen is cheap; the skill body is only loaded when it fires.

### Turn updates on

Third-party marketplaces ship with auto-update **off**. Enable it once:

`/plugin` → **Marketplaces** → **aiman** → **Enable auto-update**

After that Claude Code refreshes the catalog and updates installed skills in the background
shortly after each session starts, then prompts for `/reload-plugins`. Without it, update on
demand with `claude plugin marketplace update aiman` and `claude plugin update <skill>@aiman`.

Codex and Cursor have no plugin equivalent — `aiman link` is their only path.
Claude Code does not read `.agents/skills`, which is why the installer writes both.

## Global skills

`global.json` declares the skills every agent on every device gets, and the devices
that share them:

```json
{ "skills": ["forge", "svg-animations", "unslop"], "devices": ["PC", "thinkbox"] }
```

To change the global set, edit `skills`, commit, and run:

```bash
aiman sync     # push this repo, then apply on every device
aiman apply    # this device only
```

`apply` symlinks each listed skill into `~/.claude/skills` and `~/.agents/skills`,
removes any other symlink there that points into this library, and runs `aiman deploy`.
It never touches real directories or links to anything else, so tool-managed skills
(Claude's `synced`, Omarchy's) stay put. Global installs are symlinks, so edits here
are live at once; project installs from `aiman link` stay copies.

`sync` refuses to run with uncommitted changes, pushes any unpushed commits, then for
each device: runs `apply` here if the name matches this machine's hostname (ignoring
any domain, so `macbook` matches `macbook.local`), otherwise SSHes in, pulls, and runs
`apply` from the same path under `~`. It prints one line per
device and exits non-zero if any failed. Devices need passwordless SSH, a clone of this
repo at the same path, and Node >= 22.6 on a login shell's PATH.

## Working on the library

```bash
aiman check                      # validate skills, registry, and catalog
aiman registry                   # refresh the registry after adding or renaming a skill
aiman release <skill> [patch|minor|major]
aiman link / unlink              # from any project directory
aiman deploy                     # copy snapshots/ to ~/.claude and ~/.codex
```

`aiman deploy` prints a diff for each instruction file that changed, then overwrites
the live copy. Files that already match are left alone. New Claude Code and Codex
sessions pick up the change.

On a device with TanStack Source, `src agent setup` adds its own marked block to both
instruction files and its own hooks to `~/.claude/settings.json`. Deploy keeps them.

`~/.claude/settings.json` is not overwritten, because Claude Code writes to it too
(`/config`, `/plugin`). Each top-level key in `snapshots/claude/settings.json`
replaces the same key in the live file, and every other key stays. The repo owns the
whole `hooks` key, so a hook added by hand on a device is removed at the next deploy.
Add hooks to the snapshot instead. Only TanStack Source's hooks stay.

`aiman check` runs the library rules (frontmatter, description limit, link and path
resolution), verifies the registry and the README catalog match `skills/`, and then runs
`claude plugin validate --strict`. Run it before committing.

Releasing is just a version bump in the registry: installed copies pick the new version up
on the next marketplace refresh, because Claude Code only ships an update when the `version`
string changes. Skills are versioned individually.

Requires Node >= 22.6 — `scripts/skills.ts` runs directly, no build step and no
dependencies. `npm link` is the only install step.
