# issue-pilot

Assign yourself a Linear issue and an AI agent picks it up in its own git worktree, asks you questions on Telegram, writes an ADR, implements the change, and opens a PR. Then it keeps addressing your PR review comments until you merge.

```
Linear issue assigned to you
   │  (polled every 2 min)
   ▼
herdr worktree named after the issue (e.g. ENG-123) ──► Hermes agent (--yolo)
   Linear ──► In Progress
 ┌ planning, on plan_model (stronger, e.g. kimi-k3.1-pro)
   A. analyze, look for gaps ── wrong repo? ──► `issue-pilot move` ──► fresh agent in the right repo, with handoff notes
              ── decision needed? ──► Telegram "❓ DECISION NEEDED" ──► you reply "[ENG-123] 1A, 2B" ──► back to the agent
   B. write ADR (existing ADR folder, else docs/adrs) + implementation plan
 └ `issue-pilot plan-done` ──► same agent switched to agent_model, context kept
 ┌ implementation, on agent_model (cheap and fast, e.g. deepseek-v4.1-flash)
   C. implement + test, signed commits
   C2. independent review ──► separate reviewer agent in a side pane (review_model, stronger, e.g. kimi-k3.1-pro)
       checks code quality + the ticket's acceptance criteria ──► one numbered fix list ──► main agent applies it
   D. push, open PR ──► Telegram "✅ PR opened", Linear ──► In Review
   E. you comment on the PR ──► comments forwarded to the agent ──► back to C
   PR merged ──► Linear ──► Done, agent stopped, worktree + herdr workspace + local branch removed
```

It is a single Python script (stdlib only) that glues together:

- **[Linear](https://linear.app)**: the trigger (issues assigned to you)
- **[herdr](https://herdr.dev)**: one workspace per project, one worktree tab per issue, so you can watch every agent
- **[Hermes Agent](https://github.com/NousResearch/hermes-agent)**: the coding agent in each worktree, plus the Telegram bot (`hermes gateway`) you talk to
- **[GitHub CLI](https://cli.github.com)**: PR state and review comments

It is project-agnostic: projects are a few lines in a config file, and it can serve several repos at once.

## Requirements

- Linux with systemd (user services), Python ≥ 3.11, git
- `herdr` ([install](https://herdr.dev/docs/installation/))
- `hermes` with a working model provider and the Telegram gateway set up (`hermes gateway setup`, then `hermes gateway install`). Its `TELEGRAM_ALLOWED_USERS` should contain only you.
- `gh`, logged in (`gh auth login`, then `gh auth setup-git`)
- A Linear personal API key in `~/.hermes/.env` as `LINEAR_API_KEY=lin_api_…`
- git `user.name` / `user.email` set. If your repos require signed commits, set up commit signing (see below).

## Install

```sh
git clone https://github.com/AleksanderSkubala/issue-pilot ~/code/issue-pilot
cd ~/code/issue-pilot
./install.sh --chat-id <your Telegram user id> --name "<your first name>"
```

`install.sh` is idempotent and never overwrites your config (except `agent-brief.md` with `--refresh-brief`, which keeps a backup). Re-run it after `git pull`. It:

1. links `~/.local/bin/issue-pilot` to the repo, so `git pull` upgrades it
2. creates `~/.config/issue-pilot/{settings.toml,projects.toml,agent-brief.md}` from `templates/`
3. writes the bot's instructions into a marked section of `~/.hermes/SOUL.md` (replaced on re-run) and allowlists `issue-pilot reply` / `status` / `peek` in Hermes
4. installs herdr's Hermes integration and enables the `issue-pilot.timer` systemd user timer (every 2 minutes)

Your Telegram user ID: message [@userinfobot](https://t.me/userinfobot).

## Manage projects

```sh
issue-pilot add --repo acme/web-app --base main --team ENG
# narrower matching:  --linear-project "Web"  --label agent   (all given must match)
# optional:           --path ~/src/web  --adr-dir docs/decisions  --name web
```

`--team` accepts the team key (`ENG`) or the name shown in Linear (`Engineering`). Team, project and label values are checked against Linear when you save them; a typo is refused and the valid options are listed (`--force` saves anyway). `add` clones the repo (default `~/code/<repo>`). Then start `herdr` and assign yourself an issue.

```sh
issue-pilot projects [--validate]          # list projects; --validate re-checks match values against Linear
issue-pilot check ENG-123                  # which project would this issue go to, and why not the others
issue-pilot edit web --team ENG --no-label # change only what you pass; --no-team/--no-linear-project/--no-label drop a key
issue-pilot edit web --base develop --rename web-app
issue-pilot remove web                     # forget the project (clone and worktrees stay on disk)
```

Edits apply on the next poll, with no restart needed. An issue that was already skipped won't be picked up again automatically. After fixing the project, run `issue-pilot start ENG-123`.

Issues that were already assigned to you when issue-pilot first ran are ignored. Assigned issues that match no project get a one-time Telegram note telling you how to check and fix the match.

## What you get on Telegram

The bot stays quiet unless you need to act or something changed state:

- **❓ DECISION NEEDED**: the only kind of message an agent can send. The format is enforced: a short **Context** list (1–5 bullets) and numbered **Decisions** (1–4), each with lettered options, the *implication* of each option, and usually a recommendation:
  ```
  [ENG-123] ❓ DECISION NEEDED

  Context:
  • Ticket asks for a new 'source_campaign' field
  • The model is built in the data repo; this repo only reads it

  Decisions:
  1. Where should the change live?
     A) data repo — single source of truth, needs a dbt PR + deploy
     B) this repo — faster, but duplicates logic
     👉 Recommend A: keeps one definition

  Reply: [ENG-123] 1A (or any text)
  ```
  Answer with the tag and your choices, e.g. `[ENG-123] 1A` or free text.
- **System notices**: 🚀 started, ↪️ moved to another repo, ✅ PR opened, ⚠️ PR closed without merge or a worktree kept during cleanup, ⚠️ herdr or the Hermes gateway is down, ❌ an agent couldn't start or move, or an issue matched no project.

Progress is never pushed to you. Ask the bot ("status", "what's ENG-123 doing?") and it summarizes from `issue-pilot status` / `issue-pilot peek`.

## Issues that belong to another repo

Each agent's brief lists all configured repos. If the ticket belongs elsewhere (common with microservices), the agent writes handoff notes and runs `issue-pilot move ENG-123 --project <name>` (or `--repo owner/name` for an unconfigured repo, which is added as a target-only project that never auto-matches). On the next poll the old agent is stopped, its pane and worktree are kept, and a new agent starts in the target repo with the notes. If the right repo is ambiguous, the agent asks instead.

## Models: plan strong, implement cheap, review strong

Each issue uses two models in three phases:

| Phase | Steps | Model | Setting |
|---|---|---|---|
| Planning | A analyze, find gaps, ask you; B ADR + implementation plan | stronger | `plan_model` (e.g. `kimi-k3.1-pro`) |
| Implementation | C code + tests, D PR, E review comments | cheap and fast | `agent_model` (e.g. `deepseek-v4.1-flash`) |
| Review | C2 independent review | stronger | `review_model` (e.g. `kimi-k3.1-pro`) |

Planning and implementation are the **same agent**. When the ADR is committed and the plan written, the agent runs `issue-pilot plan-done <ID>` and ends its turn. On the next poll it's switched to `agent_model` with Hermes' `/model … --session`, so it keeps the whole conversation (your answers, the plan) and doesn't touch your global Hermes config. If an agent skips `plan-done`, it's switched anyway before the review or PR comments reach it. Set `plan_model = ""` to use `agent_model` throughout.

## Independent review (step C2)

The agent doing the work is on the cheap model at this point. Before opening the PR, it commits and runs `issue-pilot review <ID>`. On the next poll, a **separate** Hermes agent opens in a pane next to it, in the same worktree, on a stronger model (`review_model`, default `kimi-k3.1-pro`). The reviewer gets only the ticket and the diff, not the implementer's reasoning, so it isn't anchored on it. It doesn't change any code. It:

1. checks every acceptance criterion in the ticket (Met / Partially met / Not met, with evidence),
2. reviews the code: correctness, tests (it runs them), fit with the repo's conventions, security, readability,
3. writes a single **Required fixes** list (plus a criteria table and optional suggestions) to a review file, and runs `issue-pilot review-done <ID>`.

The poller then closes the reviewer pane and hands the file to the main agent, which applies the fixes and opens the PR. Settings: `review` (on/off), `review_rounds` (default 1), `review_timeout_min` (a stuck reviewer is stopped and the agent continues), `model_provider`. The reviewer's instructions are in `~/.config/issue-pilot/review-brief.md`.

Per-agent models work with `agent_kind = "hermes"`. Any model your provider offers can be used (for OpenCode Go: `curl -s https://opencode.ai/zen/go/v1/models -H "Authorization: Bearer $KEY"`).

## Linear status and cleanup

- **Linear status:** agent started → **In Progress**, PR opened → **In Review**, PR merged → **Done**. Issues only move forward, never back, so one already set to Done by Linear's GitHub integration is left alone. State names are configurable per install (`linear_states` in settings.toml). Turn this off with `linear_status = false`.
- **Cleanup:** when a PR is merged or closed, the agent is stopped and its worktree and herdr workspace are removed. After a merge, the local branch is deleted too. A moved issue's old worktree is removed if it has no commits of its own. A worktree with uncommitted or untracked files, or with commits that aren't in the PR, is **kept**, and you get one Telegram notice. Turn this off with `cleanup = false`.
- A PR closed without merging leaves the Linear status as is and sends you a notice.

## Using it

| You want to… | Do |
|---|---|
| Answer an agent's question | Reply to the bot on Telegram starting with the tag: `[ENG-123] 1A, 2B` |
| Request changes | Comment on the PR (inline or conversation). Comments are forwarded within ~2 min. |
| See what's going on | Ask the bot "what's ENG-123 doing?", or `issue-pilot status` / `issue-pilot peek ENG-123`, or look at herdr |
| Move an issue to another repo | `issue-pilot move ENG-123 --project api` (agents do this themselves) |
| Start an issue manually | `issue-pilot start ENG-123 [--project web]` |
| Restart a dead agent | `issue-pilot resume ENG-123` (reopens its worktree, the agent picks up where it left off) |
| See why an issue was ignored | `issue-pilot check ENG-123` |
| Run a poll now | `issue-pilot tick` |
| Read the log | `~/.local/state/issue-pilot/issue-pilot.log`, `journalctl --user -u issue-pilot` |

herdr must be running for new issues and review comments to be processed. If it isn't, issue-pilot holds the work and reminds you on Telegram at most once an hour.

## Configuration

- `~/.config/issue-pilot/settings.toml`: notification target, your name, herdr session, agent kind and arguments (default `hermes --yolo`), worktree location, models, independent review, Linear status mapping, and cleanup. `ISSUE_PILOT_CONF_DIR` / `ISSUE_PILOT_STATE_DIR` override the config and state folders.
- `~/.config/issue-pilot/agent-brief.md`: the agent's instructions, i.e. the A–E workflow and the hard rules. `review-brief.md` is the reviewer's. Edit freely. Placeholders: `{{id}} {{title}} {{url}} {{description}} {{repo}} {{base}} {{branch}} {{worktree}} {{project_name}} {{known_projects}} {{adr_dir}} {{team}} {{project}} {{user_name}}`. After upgrading, `./install.sh --refresh-brief` picks up the new default brief.
- **Per repo:** commit a `.issue-pilot.md` (or `AGENTS.md`) with repo-specific instructions such as test commands or conventions. The agent reads it during analysis.

Agents mark their own PR comments with a leading 🤖 so they aren't re-forwarded as review feedback.

## Signed commits

If branch protection requires signed commits, use an SSH signing key on the machine running the agents:

```sh
ssh-keygen -t ed25519 -N '' -f ~/.ssh/id_ed25519_signing -C "git-signing $(hostname)"
git config --global gpg.format ssh
git config --global user.signingkey ~/.ssh/id_ed25519_signing.pub
git config --global commit.gpgsign true
gh auth refresh -h github.com -s admin:ssh_signing_key
gh ssh-key add ~/.ssh/id_ed25519_signing.pub --type signing --title "git-signing $(hostname)"
```

Your `user.email` must be a verified email on your GitHub account. The `<id>+<login>@users.noreply.github.com` address works.

## Safety

The agent runs with `--yolo`: it executes commands without asking. The brief restricts it to pushing only its own issue branch, with no force-pushes, no merging, and no changes outside its worktree. These are instructions, not a sandbox, so run it on a machine and account you're comfortable giving an autonomous agent. Keep `TELEGRAM_ALLOWED_USERS` limited to yourself, because anyone who can message the bot can steer the agents.

## Uninstall

```sh
systemctl --user disable --now issue-pilot.timer
rm ~/.config/systemd/user/issue-pilot.{service,timer} ~/.local/bin/issue-pilot
# optional: rm -r ~/.config/issue-pilot ~/.local/state/issue-pilot, and remove the
# "issue-pilot routing" section from ~/.hermes/SOUL.md and the allowlist entries from ~/.hermes/config.yaml
```

## License

MIT
