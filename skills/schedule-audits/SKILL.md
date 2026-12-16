---
name: schedule-audits
description: Sets up recurring audits by filling a GitHub Actions workflow, crontab entry, or Claude cloud schedule that runs audit-all headless with an optional Slack brief, writing the file only after approval. Use when the user asks to schedule audits, run audits weekly or nightly, automate recurring audits, or set up a cron or CI audit job, or schedule the monthly cost re-run that keeps the savings ledger. Do not use to run an audit now (use audit-all), to run a cost review now (use audit-cost), or to set up credentials (use connect).
---

# Schedule Recurring Audits

> Status: experimental in this release. The crontab path has an end-to-end
> live validation behind it; GitHub Actions and the Claude cloud schedule
> path do not yet. Whichever runner you pick, validate the first scheduled
> run manually before trusting the cadence — this skill's own steps walk
> you through that proof.

Turns your audits into a recurring job. This skill asks what you want, fills the matching template, and writes the scheduling file after you approve it. It runs no audit itself and needs no integration credentials; the scheduled runner needs them at run time.

Prerequisites: `~/.scoutflo/toolkit.yaml` filled in (`/scoutflo:connect`) and at least one successful manual run of `/scoutflo:audit-all`. Never schedule a job you have not seen succeed by hand once.

## Phase 1: Three questions

Ask, with defaults:

1. **Which audits?** Default: everything configured, via `/scoutflo:audit-all`. A single stack instead: swap in that skill, for example `/scoutflo:audit-lgtm --slack`.
2. **What cadence?** Default weekly. Examples, tune to your environment:

   | Cadence | Cron expression |
   | --- | --- |
   | Weekly, Monday 06:00 | `0 6 * * 1` |
   | Daily, 06:00 | `0 6 * * *` |
   | Twice weekly, Mon and Thu | `0 6 * * 1,4` |

3. **Delivery?** Slack brief on or off (needs `slack.webhook_env` in the config), and for GitHub Actions whether to upload `./scoutflo-audits/` as a build artifact and for how many days.

## Phase 2: Choose a runner

| Runner | Choose when | Main caveat |
| --- | --- | --- |
| GitHub Actions | Targets reachable from a hosted runner; you want run history and team visibility | VPN-only or in-cluster targets need a self-hosted runner |
| Local crontab | An always-on machine can reach every target | Machine asleep at the scheduled time means a missed run; cron does not catch up |
| Claude cloud schedule | Every target is a SaaS endpoint on the public internet (managed Grafana, sentry.io) | Your credentials must be stored with the cloud environment; see below |

The cloud path has no fill-in walk-through here yet: set the schedule up in the Claude web/app scheduling UI with the audit prompt from Phase 3, then do the same first-run validation as any runner. The GitHub Actions and crontab paths below are the ones this skill walks end to end.

**Cloud schedule caveat.** Claude's own scheduled runs need no runner of yours, but the run executes outside your network: it can only reach public SaaS endpoints, and every token it uses must be stored with the cloud environment. Use dedicated read-only tokens you are comfortable holding there, and never use this path for private-network targets. When in doubt, prefer the two self-hosted paths below, where secrets stay in your CI store or on your machine.

**Cost note for every path.** Each scheduled run is a headless Claude session; usage scales with the number of configured audits and the size of your stack. Start weekly, check actual usage after the first runs, then tighten the cadence if the reports earn it.

## Phase 3a: GitHub Actions path

1. Fill the template at `templates/github-actions-audit.yml` (in this plugin) with the chosen cron expression, one `env` line per `*_env` name in the user's `toolkit.yaml`, and the artifact retention choice. Show the completed file and wait for approval, then write it to `.github/workflows/scoutflo-audit.yml` in their repo.
2. Create the secrets. `gh secret set` reads the value interactively or from stdin, so nothing lands in shell history:

```bash
set -eu
REPO="your-org/your-repo"        # the repo that will run the schedule
gh secret set ANTHROPIC_API_KEY --repo "$REPO"
gh secret set SCOUTFLO_TOOLKIT_YAML --repo "$REPO" < "$HOME/.scoutflo/toolkit.yaml"
gh secret set GRAFANA_TOKEN --repo "$REPO"          # repeat for every *_env name in toolkit.yaml
gh secret set SCOUTFLO_SLACK_WEBHOOK --repo "$REPO" # only if the brief is on
```

Expected output: a "Set Actions secret" confirmation per call. The whole `toolkit.yaml` goes in as a secret so hostnames never enter the repo.

3. Verify: after the user commits and pushes the workflow, trigger it once by hand and watch it:

```bash
set -eu
REPO="your-org/your-repo"        # same repo as above
gh workflow run scoutflo-audit.yml --repo "$REPO"
RUN_ID=$(gh run list --repo "$REPO" --workflow scoutflo-audit.yml --limit 1 --json databaseId --jq '.[0].databaseId')
gh run watch "$RUN_ID" --repo "$REPO" --exit-status; echo "watch_exit=$?"
```

Expect: watch_exit=0 (the scheduled workflow completed successfully). A missing-secret failure names the variable; add it and re-run.

## Phase 3b: Crontab path

1. Fill the template at `templates/crontab.example` with the project directory, the cron expression, and the absolute `claude` binary path from `command -v claude` (cron's `PATH` is minimal).
2. Have the user create `$HOME/.scoutflo/env` with `chmod 600`: one `export` line per `*_env` variable named in their `toolkit.yaml`, plus the Slack webhook variable if the brief is on. Values come from their secret manager; the file is never committed anywhere.
3. Show the finished entry and ask the user to paste it via `crontab -e`. Verify:

```bash
crontab -l 2>/dev/null | grep -q 'scoutflo:audit-all' && echo "cron_entry=present" || echo "cron_entry=missing"
```

Expect: cron_entry=present

4. Before running the full entry, confirm headless auth works at all — this is cheap and fails fast, versus discovering it only after a full audit run times out:

```bash
"$(command -v claude)" -p "say ok" --allowedTools "" 2>&1 | head -5
```

Expect: a short reply, not `Not logged in · Please run /login`. Confirmed live: a machine using interactive subscription login (no `ANTHROPIC_API_KEY` exported) fails headless invocation with exactly that message — the prerequisite list already says "authenticated (subscription login, or export `ANTHROPIC_API_KEY`)," but subscription login alone does not carry into a headless `-p` invocation the way it does an interactive session. If this check fails, export `ANTHROPIC_API_KEY` in `$HOME/.scoutflo/env` before going further; do not proceed to a full scheduled run on a machine that fails this check.

5. Prove the full entry works before trusting the schedule: run the entry's command once by hand, from the same directory, then count the reports it wrote in the last three hours (run from that directory; `-mmin` works in GNU and BSD `find`):

```bash
set -eu
[ ! -f "$HOME/.scoutflo/env" ] || . "$HOME/.scoutflo/env"   # the same SCOUTFLO_AUDIT_DIR cron uses
N=$(find "${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}" -name report.md -mmin -180 2>/dev/null | wc -l | tr -d ' ')
echo "fresh_reports=$N"
```

Expect: `fresh_reports=` followed by a number above 0. `0` means the run wrote nothing where your interactive runs look: read `$HOME/.scoutflo/audit-cron.log`. Check the same log after the first scheduled run.

## Monthly cost re-run and the savings ledger

**Why.** One cost review says what could be saved. A monthly re-run of
`/scoutflo:audit-cost` says what *was* saved: each run adds its recommendations
to the savings ledger, re-reads live the ones the owner says are done, and, once a
full month has passed, compares the bill before and after. The ledger is one file,
`savings-ledger.json`, kept between runs. Its rules are in the plugin's
`report-standard/savings-ledger.md` and the audit-cost reference `ledger.md`.

**Cadence.** Monthly, a few days into the month so last month's bill has settled
(Cost Explorer marks figures that are still estimated, and the measuring block says
so). Run it as its own job, separate from the weekly `audit-all` job: `audit-all`
does not run the cost audit.

**Where the ledger is kept.** One ledger file per cost target. With several
targets, one shared file would be refused for every target after the first, so
never point two targets at the same file. Two ways, both on storage you
choose (there is no default; a ledger in a temporary workspace is lost after the
run, and the next run starts again from nothing without an error):

| Runner | Where to keep it | Caveat |
| --- | --- | --- |
| GitHub Actions | `SCOUTFLO_LEDGER_FILE` set per target to a path committed in your own private repository: `cost-ledger/savings-ledger.json` for a single target, `cost-ledger/savings-ledger-<label>.json` for each of several | The job needs `contents: write` and a branch it may push to. The ledger names resources and dollar figures: keep the repository private |
| GitHub Actions cache | Not for a monthly job | GitHub removes cache entries not accessed in over 7 days and never overwrites an entry (https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching, read 2026-12-15), so a monthly ledger would be gone before the next run |
| Local crontab | Leave `SCOUTFLO_LEDGER_FILE` unset and export an absolute `SCOUTFLO_AUDIT_DIR` in a backed-up folder. Each target's ledger is then `cost/<label>/savings-ledger.json` (or `cost/savings-ledger.json` for a single target), the same file the user's interactive cost runs use | Export the same `SCOUTFLO_AUDIT_DIR` in the interactive shell profile, as for reports |

**What each run does.** Keeps a copy of the ledger as it was, runs the cost
audit (which syncs the ledger and writes `ledger-worklist.json`), reads every
worklist item live and records what it saw, measures verified entries (Cost
Explorer bills USD 0.01 per API request,
https://aws.amazon.com/aws-cost-management/aws-cost-explorer/pricing/, read 2026-12-16;
the measuring block makes two per entry),
then checks the new ledger against the copy with `check-ledger.sh --previous`
outside the headless session. The headless run can edit files, so this check is
what stops a rewritten promise, a changed event or a lost entry from being kept.
A ledger that fails is not committed; both files stay for the operator to read.
The ledger is append-only: a failure is investigated from its `LEDGER-FAIL` lines,
never fixed by deleting the ledger.

**What you see.** In the run's `report.md`, workbook and completion
message: promised against realised. Each recommendation with its promised monthly
figure (frozen from the run that proposed it), its status, the date a live read
verified it, the realised monthly figure and how it was measured; then the promised
total still open, the realised total by confidence (measured, attributed,
estimated), and the bill change over the same months beside it, never as the
savings. Items the owner marked done that the live read does not confirm stay
`applied` and are listed as such.

### GitHub Actions: a monthly ledger job

Write this as a second workflow, `.github/workflows/scoutflo-cost-ledger.yml`, in
your private repository after you approve it. The weekly
`scoutflo-audit.yml` stays as it is. Secrets are referenced by name only; add the
cloud read credentials the cost audit needs the same way the weekly job gets them,
under the profile names `toolkit.yaml` expects. List the cost target labels in the
matrix; for a single target keep the one empty entry.

```yaml
name: scoutflo-cost-ledger
on:
  schedule:
    - cron: "0 6 3 * *" # monthly, the 3rd at 06:00 UTC. Example, tune to your cadence.
  workflow_dispatch: {}
permissions:
  contents: write # to commit the ledger files only
  # id-token: write # add only if your cloud read-credential step uses OIDC; without it the
  # token cannot be requested (https://docs.github.com/en/actions/reference/security/oidc, read 2026-12-16)
concurrency:
  group: scoutflo-cost-ledger
  cancel-in-progress: false
jobs:
  cost:
    runs-on: ubuntu-latest
    timeout-minutes: 90 # example, tune to your estate size
    strategy:
      max-parallel: 1 # one target at a time, so the ledger commits never race
      fail-fast: false
      matrix:
        target: [""] # single target. Several: ["label-one", "label-two"], one ledger file each
    env:
      ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
      SCOUTFLO_TARGET: ${{ matrix.target }}
      SCOUTFLO_AUDIT_DIR: ${{ github.workspace }}/scoutflo-audits
      # Mirror every *_env name from your toolkit.yaml, as in the weekly job.
    steps:
      - uses: actions/checkout@v4
      - name: Install Claude Code and the plugin
        run: |
          npm install -g @anthropic-ai/claude-code
          claude plugin marketplace add Scoutflo/ai-readiness
          claude plugin install scoutflo@scoutflo
      - name: Write toolkit config and pick this target's ledger file
        env:
          SCOUTFLO_TOOLKIT_YAML: ${{ secrets.SCOUTFLO_TOOLKIT_YAML }}
        run: |
          mkdir -p "$HOME/.scoutflo" "$GITHUB_WORKSPACE/cost-ledger"
          printf '%s\n' "$SCOUTFLO_TOOLKIT_YAML" > "$HOME/.scoutflo/toolkit.yaml"
          echo "SCOUTFLO_LEDGER_FILE=$GITHUB_WORKSPACE/cost-ledger/savings-ledger${SCOUTFLO_TARGET:+-$SCOUTFLO_TARGET}.json" >> "$GITHUB_ENV"
          CHECK=$(find "$HOME/.claude/plugins" -path '*/report-standard/check-ledger.sh' -exec ls -t {} + 2>/dev/null | head -1)
          [ -n "$CHECK" ] || { echo "check-ledger.sh not found in the installed plugin"; exit 1; }
          echo "LEDGER_CHECK=$CHECK" >> "$GITHUB_ENV"
      # Add the cloud read-credential step here (for example your OIDC role step),
      # writing the profile names toolkit.yaml uses. Read-only credentials only.
      - name: Keep a copy of the ledger as it was
        run: |
          if [ -f "$SCOUTFLO_LEDGER_FILE" ]; then cp "$SCOUTFLO_LEDGER_FILE" "$RUNNER_TEMP/ledger-before.json"; fi
      - name: Run the cost audit and work the ledger
        run: |
          claude -p "/scoutflo:audit-cost Then work the savings-ledger worklist with read-only live reads, measure each verified entry as the ledger reference says, and run the Phase 4 block again." \
            --allowedTools "Skill,Read,Write,Edit,Glob,Grep,Bash"
      - name: Check the ledger against the copy (append-only, promises frozen)
        run: |
          test -f "$SCOUTFLO_LEDGER_FILE"
          if [ -f "$RUNNER_TEMP/ledger-before.json" ]; then
            sh "$LEDGER_CHECK" "$SCOUTFLO_LEDGER_FILE" --previous "$RUNNER_TEMP/ledger-before.json"
          else
            sh "$LEDGER_CHECK" "$SCOUTFLO_LEDGER_FILE" # first run: nothing to compare with
          fi
      - name: Commit the ledger
        run: |
          git config user.name "scoutflo-cost-ledger"
          git config user.email "${GITHUB_ACTOR}@users.noreply.github.com"
          git add "$SCOUTFLO_LEDGER_FILE"
          git diff --cached --quiet || git commit -m "cost ledger: monthly update ${SCOUTFLO_TARGET:-cost}"
          git pull --rebase
          git push
```

A failed check stops the job before the commit, so the committed ledger stays as
it was. The headless run cannot answer the scope question. It reuses the scope the
user approved by hand; a run that needs a new scope stays a draft, and the user
reviews it. Keep the first run manual (`workflow_dispatch`) and read its ledger
before trusting the schedule.

### Crontab: a monthly ledger entry

The crontab path runs a small wrapper, so the ledger is copied before the run and
checked after it, outside the headless session. Save it as
`$HOME/.scoutflo/cost-ledger-run.sh` (fill in the two paths), `chmod 700`:

```bash
#!/bin/sh
# Usage: cost-ledger-run.sh [target-label]   (no label for a single cost target)
set -eu
. "$HOME/.scoutflo/env"
TARGET_LABEL="${1:-}"
PROJECT_DIR="/path/to/your/project"   # where the interactive cost runs start
CLAUDE_BIN="/usr/local/bin/claude"    # from `command -v claude`
command -v jq >/dev/null 2>&1 || { echo "jq not found on this PATH: cron's PATH is minimal, export PATH in ~/.scoutflo/env"; exit 1; }
[ -x "$CLAUDE_BIN" ] || { echo "CLAUDE_BIN is not executable: set it from command -v claude"; exit 1; }
case "${SCOUTFLO_AUDIT_DIR:-}" in /*) ;; *) echo "export an absolute SCOUTFLO_AUDIT_DIR in ~/.scoutflo/env"; exit 1;; esac
case "$TARGET_LABEL" in .|..|*[!a-zA-Z0-9._-]*) echo "invalid target label"; exit 1;; esac
[ -z "${SCOUTFLO_LEDGER_FILE:-}" ] || { echo "leave SCOUTFLO_LEDGER_FILE unset here: one file for several targets is refused after the first"; exit 1; }
LEDGER="$SCOUTFLO_AUDIT_DIR/cost${TARGET_LABEL:+/$TARGET_LABEL}/savings-ledger.json"
CHECK=$(find "$HOME/.claude/plugins" -path '*/report-standard/check-ledger.sh' -exec ls -t {} + 2>/dev/null | head -1)
[ -n "$CHECK" ] || { echo "check-ledger.sh not found in the installed plugin"; exit 1; }
BEFORE="$LEDGER.before-$(date -u +%Y%m%dT%H%M%SZ)"
[ ! -f "$LEDGER" ] || cp "$LEDGER" "$BEFORE"
cd "$PROJECT_DIR"
RUN_RC=0  # a failed run can still have written the ledger: check it either way
SCOUTFLO_TARGET="$TARGET_LABEL" "$CLAUDE_BIN" -p "/scoutflo:audit-cost Then work the savings-ledger worklist with read-only live reads, measure each verified entry as the ledger reference says, and run the Phase 4 block again." --allowedTools "Skill,Read,Write,Edit,Glob,Grep,Bash" || RUN_RC=$?
if [ -f "$BEFORE" ]; then
  sh "$CHECK" "$LEDGER" --previous "$BEFORE" || { echo "LEDGER CHECK FAILED: the ledger before this run is kept at $BEFORE; read the LEDGER-FAIL lines above and never delete the ledger"; exit 1; }
elif [ -f "$LEDGER" ]; then
  sh "$CHECK" "$LEDGER" || { echo "LEDGER CHECK FAILED on the first ledger; read the LEDGER-FAIL lines above"; exit 1; }
fi
[ "$RUN_RC" -eq 0 ] || { echo "the cost run exited $RUN_RC; the ledger check above still ran"; exit "$RUN_RC"; }
```

Then one entry per cost target beside the weekly one (no label for a single
target):

```text
0 6 3 * *  sh "$HOME/.scoutflo/cost-ledger-run.sh" label-one >> "$HOME/.scoutflo/cost-ledger-cron.log" 2>&1
```

The `.before-<time>` copies are the record of each run's starting point; keep them
until the next check passes. Verify after the first run (set the label for one of
several targets; leave it empty for a single target):

```bash
set -eu
[ ! -f "$HOME/.scoutflo/env" ] || . "$HOME/.scoutflo/env"   # the same SCOUTFLO_AUDIT_DIR cron uses
TARGET_LABEL=""
LEDGER="${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/cost${TARGET_LABEL:+/$TARGET_LABEL}/savings-ledger.json"
if jq -e --arg m "$(date -u +%Y-%m)" '.updated_by_run | startswith($m)' "$LEDGER" >/dev/null 2>&1; then echo "ledger_check=current"; else echo "ledger_check=stale"; fi
jq -r '"ledger: \(.entries | length) entries, updated by run \(.updated_by_run); promised open \(.totals.promised_open_realistic) USD/month; realised measured \(.totals.realised_measured), attributed \(.totals.realised_attributed), estimated \(.totals.realised_estimated)"' "$LEDGER"
```

Expect: `ledger_check=current` and one summary line. `stale` (or a missing file)
means this month's run did not write the ledger: read `$HOME/.scoutflo/cost-ledger-cron.log`.

## Where scheduled reports go

Reports go to `SCOUTFLO_AUDIT_DIR` if the env file exports it, else `./scoutflo-audits` under the entry's `cd` directory (`audit-all` and every audit resolve exactly `${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}` — a fresh shell reads no config value, so `reports_dir` in `toolkit.yaml` is not a resolution tier here). **The scheduled run and the user's interactive runs must resolve to the same place, or their histories diverge and every scheduled run reports "first run, no delta".** The robust way: export `SCOUTFLO_AUDIT_DIR` (an absolute path) in `$HOME/.scoutflo/env` for the cron run, AND export the same `SCOUTFLO_AUDIT_DIR` in the interactive shell profile (`~/.zshrc`/`~/.bashrc`) so both resolve identically — setting `reports_dir` alone does NOT move where interactive runs write (it only makes `doctor`/`start` print the export line). Relying on the `cd` alone works only while that exact path never changes.

GitHub Actions runners start clean each run; the template restores the previous reports directory from the Actions cache so deltas work there too. GitHub removes a cache entry not accessed in over 7 days (link in the ledger section above), so a weekly run sits at that edge and a slower cadence loses the previous reports; for history you must keep, commit the reports directory to a private repository the way the ledger job does. The template also optionally uploads each run's reports as an artifact. Artifacts are visible to anyone with read access to the repo, and reports describe your infrastructure: keep the repo private or the retention short.

## Common Failure Modes

| Failure | Prevention |
| --- | --- |
| Cron fires but `claude` is not found | Write the absolute path from `command -v claude` into the entry; cron's `PATH` is minimal |
| Crontab entry runs but fails with `Not logged in · Please run /login` | Confirmed live: interactive subscription login does not carry into a headless `-p` invocation. Run the cheap headless-auth check (Phase 3b step 4) before trusting any schedule on that machine; export `ANTHROPIC_API_KEY` in the env file if it fails |
| CI run fails on a missing `*_env` secret | Mirror every `*_env` name from `toolkit.yaml` into the CI secret store before the first scheduled run |
| Hosted runner cannot reach in-cluster or VPN-only targets | Use a self-hosted runner or the crontab path for private-network targets |
| Slack brief works locally but not on the schedule | The webhook is an env var like any other; add it to the CI secrets or the cron env file |
| Every CI run reports "first run, no delta" | Keep the Actions cache step so the previous reports directory is restored. A cadence slower than weekly outlives the 7-day cache: commit the reports to a private repository instead |
| Scheduled cron run reports "first run" though interactive runs have history | The two resolve to different reports dirs. Export `SCOUTFLO_AUDIT_DIR` (absolute) in BOTH `$HOME/.scoutflo/env` (cron) and the interactive shell profile so they match; don't rely on the `cd` matching the interactive launch dir, and don't expect `reports_dir` alone to align them (it only prints the export line, doesn't move interactive writes) |
| The monthly cost run starts a new ledger every month | `SCOUTFLO_LEDGER_FILE` points at the runner's temporary workspace or an Actions cache (entries go after 7 days unused). Keep it in a committed path or a backed-up local folder you chose |
| A scheduled run drops or rewrites ledger history | The job copies the ledger before the run and runs `check-ledger.sh --previous` on it outside the headless session; a lost entry, a changed event or a changed promise stops the commit |
| Several targets share one ledger file | One file per target: `savings-ledger-<label>.json` per matrix entry in CI, or `cost/<label>/savings-ledger.json` with `SCOUTFLO_LEDGER_FILE` unset on cron |
| "The ledger check failed, delete the ledger and start fresh" | Never. The ledger is append-only; read the `LEDGER-FAIL` lines, compare with the copy kept before the run, and fix the cause |
| The report shows "done" items as saved | Owner or tracker "done" stays `applied` until a live read verifies it; the bill change is shown beside the realised total, never as it |
| Cost Explorer reads add up | About USD 0.01 per request, two per measured entry; measure only verified entries, monthly |
| The ledger push fails on a protected branch | Commit to a branch the job may push to, or open a pull request from the job |
| Usage costs surprise you | Start weekly, review usage after the first runs, then adjust cadence deliberately |
