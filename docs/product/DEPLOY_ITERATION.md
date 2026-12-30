# Faster deploy iteration

**Status. Built; the two-build pilot has not run.** See [Local implementation and rollout](#local-implementation-and-rollout). Deploy iteration speed is a product outcome. The faster a change reaches a device, the sooner the owner can try it, give feedback and get value from the next change.

## What should happen

### A targeted deploy arrives during a fleet deploy

- **Today.** It normally waits behind the queued fleet targets.
- **Proposed.** It gets the next eligible turn after work already running. An existing queued job for that target can be promoted.

### Three agents merge changes for the same target before the build takes its input

- **Today.** A single job can ship the changes, but Feedback can still say In progress.
- **Proposed.** All three items follow the same job. Each shows Queued, Building, Installing or Installed for that target when supported by evidence.

### A fourth agent merges after the source snapshot

- **Today.** An active request for that target can return the running job.
- **Proposed.** The fourth change stays pending and gets one follow-up if requested. It never inherits the earlier install.

### Several apps can build independently

- **Today.** One deploy runner owns the whole pipeline.
- **Proposed.** A bounded build pool feeds installers that take turns only where they share a destination or device.

## 1. Measure and schedule for iteration

- Record request, eligibility, build claim, snapshot, build completion, install start and install confirmation per target. Separate agent holds, lock waits, queue waits, retries and stage time. Use durable batch and job IDs.
- Track p50 and p95 from request to verified install for targeted deploys, including when a fleet batch is running. Track eligible queue wait, fleet elapsed time, redundant builds and install success rate. Track merge to verified install separately where merge evidence exists so batching delays stay visible.
- Give individual requests the next eligible slot. Promote matching pending work without making a duplicate. Preserve explicit queue moves and holds, and use aging or a bounded priority burst so fleet jobs make progress. Skip temporarily locked work without losing its place or spinning. Show what is blocking a job in Deploys on the Mac and phone.
- First acceptance gate. A targeted deploy queued during a fleet batch starts at the next eligible boundary when no other priority work is ahead. Across repeated mixed workloads, compare p95 wait with the historical serial baseline and verify that fleet jobs still finish.

## 2. Share deploys and show the evidence in Feedback

- One build per app, platform and captured inputs. Several merges present in the local build inputs can ship together. Different targets have separate install results. A merge on the remote alone supplies no evidence that the local build includes it.
- Track each request's desired revision or input identity. Coalesce pending requests whose changes can ride the same build. Join an active job only when the captured inputs cover the request. Otherwise keep at most one pending follow-up per target, updating it as newer requests arrive. Preserve force and install-only intent explicitly.
- Persist the job and the build's provenance, including relevant app and dependency revisions and dirty input evidence where available. Use an immutable source snapshot where feasible. If a mutable input changes during a build and coverage is ambiguous, leave attribution unknown. Requester identity, commit ancestry alone and matching filenames are insufficient to prove that a change survived a revert or was built.
- Feedback shows deploy progress alongside agent progress. A relevant scheduled target can show Queued. Once inclusion is proven, every covered item follows the same job through Building, Installing and Installed. Show failed or cancelled outcomes per target and keep install retries linked. Older history with insufficient provenance stays unknown. The Mac and phone show the same evidence and link to the job.
- Acceptance example. Three feedback items with changes in one captured build share a job and advance together. A fourth change made after capture stays pending. A phone install failure leaves that target uninstalled even if the same changes successfully reached the Mac.

## 3. Overlap independent work

- Start with one build worker feeding a separate installer. Stage immutable artifacts and their provenance before releasing build ownership. Serialize installs per iPhone and per Mac bundle destination. Prevent a late retry from replacing a newer installed build unless the owner explicitly requests that version.
- Then pilot two build workers across independent projects. For the pilot, serialize same-project builds and coordinate with local run and rebuild claims. Audit shared generated inputs, dependency caches, Flutter SDK locks and Xcode output paths before widening concurrency. Route clean-and-rebuild recovery back through the build queue so it cannot race a local run.
- Replace single-active-job assumptions in checkpointing, cancellation, logs, status streams and both clients. Restart must reconcile each job and its staged artifact before retrying. Keep a one-worker setting for rollback and keep queued work intact during the change.
- Compare repeated cold and warm runs with the same targets and inputs. Check elapsed time, interactive wait, build failures and resource contention. Aim for roughly 10–12 minutes on comparable 18-minute batches as a pilot hypothesis. Enable two workers by default only if measurements show a repeatable gain while preserving install reliability and interactive latency.

## 4. Avoid rebuilding unchanged inputs

Keep the existing source and dependency checks. Measure which shared package changes actually invalidate each target and how much implicit dependency resolution costs. Reuse a staged build only with verified input, toolchain, flags, signing and target compatibility. Verify installed state before treating a skipped build as proof of delivery. Keep force deploy available. Test shared Dart code, native inputs, bundled assets, toolchain changes and missing or stale artifacts before expanding cache reuse.

## Implementation outline

### 1. Record job identity and stage times

**Code entry points**

`lib/deploy/deploy_job.dart`, `lib/deploy/deploy_session_persistence.dart`, `lib/sync/synced_deploy_ledger.dart`.

- Add optional batch identity and durable timestamps to the job and ledger.
- Read old rows and checkpoints with missing fields.
- Route fleet submissions through `lib/projects/project_deploy_flow.dart` and `lib/server/deploy_http_routes.dart` with one explicit batch ID.
- Verify a restart preserves queue position and timing.

### 2. Change scheduling with one runner

**Code entry points**

`lib/deploy/deploy_wait_queue.dart`, `lib/deploy/deploy_pipeline.dart`, `lib/build/build_locks.dart`.

- Select eligible jobs with priority and aging.
- Promote a compatible pending job in place and return its ID.
- Reserve its build claim at dispatch and wake the scheduler when a claim is released.
- Extend `test/deploy_wait_queue_test.dart` and `test/deploy_pipeline_queue_test.dart` for manual moves, held jobs, busy claims and starvation.

### 3. Link builds to Feedback

**Code entry points**

`deploy.rb`, `lib/deploy/active_deploy_slot.dart`, `lib/feedback/session_progress.dart`, `lib/feedback/feedback_work_panel.dart`.

- Emit a build input manifest tied to a job and record install confirmation separately.
- Store request-to-job links and derive target status from those links plus verified coverage.
- Read the same evidence on both clients.
- Preserve a follow-up for requests outside the active build's inputs.
- Verify three items share one install, a later fourth stays pending and a reverted change gets no install credit.

### 4. Separate build and install with one build worker

**Code entry points**

`deploy.rb`, `lib/deploy/ruby_deploy_executor.dart`, `lib/deploy/deploy_session_persistence.dart`.

- Stage the artifact and manifest before releasing the claim.
- Persist build and install attempts separately and key installation locks by destination.
- Record installation only after success.
- Extend `test/deploy_session_restore_test.dart` for restart before and after staging, and verify retry uses the same artifact unless it is stale.

### 5. Pilot concurrency and artifact reuse

**Code entry points**

`lib/deploy/deploy_pipeline.dart`, `lib/build/build_locks.dart`, `lib/run/local_run_slot.dart`, `deploy.rb`.

- Expose active jobs individually through status and log streams before enabling a second worker.
- Coordinate project-wide mutations with local runs, keep a one-worker setting, then measure contention.
- Pilot artifact reuse separately so its effect on build time and correctness is visible.

Add fields and readers before changing writers or enabling new scheduling.
Land the queue change independently of Feedback attribution. Require
durable staged artifacts and restart recovery before overlapping installs
with builds. Run the multi-worker pilot only after the one-worker version
passes these checks.

## Share responsive list layout in ethan_ui

This is a separate implementation track. Keep queue and Feedback improvements
independently shippable. The goal here is to make layout fixes reusable across
apps while preserving Workbench's existing screen behavior.

### What ethan_ui should own

- Measure columns at list scope using available width and text scale. Share
  the measured geometry across pinned headers, group headers and rows.
- Reserve space for changing values and controls so rows stay aligned when
  a status, age or stop button appears.
- Reflow before dropping detail. Let long names take their own line and
  support compact groups or stacked rows when the wide arrangement cannot
  fit. Let the caller specify which details can disappear and which controls
  must stay visible.

### What Workbench should supply

- The Source, Deploy and Run groups, device labels and order, per-column
  content, list-wide actions and rules for which projects appear.
- The reduction order, including keeping deploy progress and live run
  controls visible. Keep Workbench's rules for opening a run in a panel
  or route and showing deploy details on the Deploys tab.

### Implementation and acceptance

1. Check existing ethan_ui layout primitives, then extract the common geometry
   behind WorkbenchRowColumns, WorkbenchRowLayout and WorkbenchVerbColumns.
   Keep app state, navigation and domain types outside the shared API.
2. Adopt the shared implementation in Workbench. Compare behavior at narrow
   phone widths and wide Mac widths, including larger text, long names,
   pinned headers, optional cells and controls appearing during an active
   deploy or run. Verify the headers and rows stay aligned.
3. Adopt it in a second app with a real list that needs the same behavior.
   Verify that a layout fix in ethan_ui benefits both apps through the same
   code path. Use that second consumer to decide whether the API needs to
   grow.

## Observe implementation in Workbench

When a plan spans several local Codex sessions, the owner should be able to open
Workbench and see who owns each assignment, what is ready to start, what is
blocked, what passed review and what actually reached a device. Use this plan
as the first tracked workflow. Keep the UI reusable for future app plans.

### Mac and phone

- Start from the Agents view with a **Plans** entry. Each plan opens to its
  objective, tracks and next actionable assignment. On the Mac, show the
  assignment list and selected detail together when space allows. On the
  phone, open the same detail from the list.
- Show each assignment's owner, dependencies, latest evidence and any blocker.
  Separate work status from release status. A handoff can be accepted while
  its deploy is still queued or its iPhone install has failed.
- Link to relevant session activity, test results, local revision or patch,
  and deploy jobs. Show per-target install results from the same evidence as
  Feedback. Reuse existing status, detail and attention surfaces, including
  **Needs you** when the coordinator records a decision for the owner.

### Record the workflow before automating it

1. Give each plan and assignment a stable ID and keep structured workflow state
   in the Mac daemon. Link to the Markdown plan for rationale. Store ownership,
   prerequisites, checkout revision, handoffs and evidence as structured records.
2. Add coordinator and agent operations through the Workbench CLI or MCP for
   registering assignments, recording blockers, submitting handoffs and
   accepting or reopening them. Use explicit assignment IDs to associate local
   Codex sessions. Make event replay idempotent and reject conflicting updates.
   Check what local Codex evidence is available before automating capture.
3. Build the read view and show the same state on both devices. Derive readiness
   from accepted prerequisites. Label agent-reported tests as reported until
   verified. A disconnected device shows last-known state with its update time.
   A quiet or closed session supplies no evidence that a task finished.
4. Keep dispatch and live rollout with the coordinator in the first version.
   Start tracking A and G through structured handoffs as soon as the record is
   usable. Add automatic evidence capture as verified sources become available.

### Register this workflow

From the Workbench checkout, the coordinator runs
`scripts/workbench plans apply docs/product/DEPLOY_ITERATION_WORKFLOW.json`
against the updated daemon. This registers the plan and its dependency graph
as one event. It leaves all assignments pending until the coordinator records
actual work.

Run `scripts/workbench plans` for the current revision. To submit another
event, send a JSON object with `eventId`, `planId`, `expectedRevision`,
`assignmentId` and `action` through the same `plans apply` command. Each
action adds its own evidence fields.

- `register` takes `title`, `track` and optional `prerequisites`.
- `start` takes `owner`, `sessionId` and `revision`.
- `block` takes `note` and optional `needsOwner`.
- `submit` takes `revision`, `reportedTests` and optional `note`.
- `accept` takes `verifiedTests`. `reopen` takes `note`.
- `linkDeploy` takes `deployJobId` after the assignment is accepted.

Replay the same event ID and payload if the result is uncertain. If a new
event conflicts, read the plan again and reconcile it with the recorded
assignment before submitting another update.

### Acceptance example

A and G appear in progress under different sessions. B shows **Waiting for A**
until A's handoff is accepted, then becomes **Ready**. An integrated change
can appear **Installing** on iPhone while its Mac target already shows
**Installed**. The owner can open the test evidence and the install job from
the same assignment. Test this on Mac and phone, then restart the daemon and
replay a duplicate update to verify the recorded state survives unchanged.

## Local Codex execution

Run these assignments on the Mac from the Active workspace. The labels are
assignments for future Codex sessions. One session can take multiple
assignments. The coordinator checks the local Git state, assigns file ownership
and records each handoff with the checkout revision, changed files, test results
and any open issues. Use isolated worktrees for overlapping edits when local
Flutter path dependencies can be resolved there. Otherwise sequence those edits.
Keep related runtime and test changes together when handing them off.

| Codex assignment | Start after | Local work | Handoff check |
| --- | --- | --- | --- |
| A. Baseline and job records | Start | Inspect the local ledger and extend job persistence | Baseline recorded and old checkpoints readable |
| B. Queue priority | A | Implement scheduling and duplicate promotion in Workbench | Queue tests pass for priority, holds and fairness |
| C. Build provenance and Feedback | B | Link requests to captured inputs and show target status on both clients | Three covered items share status and a later change stays pending |
| D. Build and install separation | C | Stage artifacts and split attempt recovery with one builder | Restart and install-only retry tests pass |
| E. Two-worker pilot | D | Enable separately selectable workers and benchmark the Mac | Timings and reliability compared with one worker |
| F. Artifact reuse | D | Validate artifact compatibility and measure avoided builds | Cache misses rebuild and stale artifacts cannot install |
| G. Shared layout in ethan_ui | Start | Extract and test layout primitives in the shared package | Shared tests pass and boundary with Workbench is documented |
| H. Workbench layout adoption | G | Replace local geometry with the shared implementation | Compact and wide behavior verified |
| I. Second-app layout adoption | G | Use the same primitives in an app with a matching list | Both apps exercise the same layout code |
| J. Integration and docs | Relevant checks above | Review integrated changes and update docs for verified behavior | Test results, known gaps and rollout state recorded |
| K. Workflow record | Start | Persist assignments and add CLI or MCP operations | A and G handoffs survive restart |
| L. Workbench Plans view | K | Surface dependencies, evidence and handoffs on both devices | A completing makes B ready on Mac and phone |
| M. Link release evidence | C and L | Connect assignments to existing deploy and install records | Work status and target install status stay distinct |

A and G can proceed independently. H and I can proceed independently once G's
API is available. Run the E and F benchmarks separately so cache reuse does
not skew the worker comparison. A single coordinator handles live rollout
through Workbench after checking current jobs. Use fake builders and
installers for local tests before any live benchmark, and preserve other
sessions' working changes throughout.

## Verification and rollout

Use scheduler and pipeline tests with fake builders and installers before any real deployment. Cover priority and aging, duplicates before and after capture, holds, lock contention, concurrent unrelated builds, same-target exclusion, phone serialization, install-only retry, cancellation, daemon restart and stale completion. Exercise the shared Feedback scenario on the Mac and phone, including unknown history.

Publish queue and install metrics together. Review comparable workload results before increasing worker count and add regressions for any job that waits behind unrelated work or claims an install without evidence.

## Local implementation and rollout

The local checkout includes priority and lock-aware dispatch, timeline records,
shared Feedback install evidence, per-job worker checkpoints, the shared layout
in Workbench and Finances, and the Plans view. The staged runner and second
worker are opt-in.

### Rollout order

1. Apply `db/migrations/005_deploy_run_timeline.sql` through the normal database
   migration path before rolling out the daemon that writes those columns.
   Roll out the Feedback service with Workbench to collect byte-level landing
   evidence from new merges. Legacy Feedback items may have unknown coverage.
2. Wait for the active queue to drain before replacing the daemon. Start with
   one worker and the existing install path. Register the [workflow seed](DEPLOY_ITERATION_WORKFLOW.json)
   through Workbench CLI after the new daemon is up. Confirm that queue state,
   plan assignments and Feedback evidence appear on Mac and iPhone.
3. For the first pilot, give the daemon process `WORKBENCH_STAGED_DEPLOYS=1`
   while leaving `WORKBENCH_DEPLOY_WORKERS=1`. Check that a staged install can
   overlap a build for a different project. Verify an install-only retry still
   uses its original artifact. Then compare with `WORKBENCH_DEPLOY_WORKERS=2`.
   Run the same controlled targets and inputs under each setting. Revert to one
   worker by removing the worker override at the next safe restart.
4. Report request-to-dispatch and request-to-verified-install p50 and p95 with
   `python3 tool/deploy_iteration_metrics.py --days 7`. Use the same workload
   and separate comparison windows. The report accepts a read-only snapshot
   via `--database`. Fleet spans are observed completions and can exclude targets
   that are still waiting, so reconcile them with the plan's target list.
   Historical rows without the new timeline fields contribute stage durations
   and outcomes only.

A failed staged install retains its artifact for explicit retry. General
cross-job reuse stays disabled until the pilot measures avoidable builds and
validates toolchain, signing and dependency compatibility. Feedback credits
an install only when the captured input evidence covers the requested change.
Coverage-backed Queued and Building badges remain open where no proven source
snapshot exists. Neither the live pilot nor its performance target is verified
by the fake-build tests.

## Deploy iteration baseline

The local Workbench checkout at `efcc619` and its read-only PowerSync deploy ledger were inspected. Request timestamps were taken from job IDs. The historical batches below were identified by request time clustering. The Feedback status gap was reported by the owner. Its display path was not reproduced during this investigation.

| Batch | Targets | Build time | Install time | Elapsed |
| --- | ---: | ---: | ---: | ---: |
| Dec 9 | 15 | 14:34 | 3:04 | 17:44 |
| Dec 23 | 16 | 14:57 | 2:15 | 17:36 |
| Dec 30 | 11 | 29:22 | 1:19 | 32:06 |

The final Dec 23 target waited 16:35 to start. These 16 targets were unforced and their logs had no build-lock waits. The global runner in `lib/deploy/deploy_pipeline.dart` and the build claim inside `lib/deploy/active_deploy_slot.dart` explain the serialization. `deploy.rb` supplies the stage markers and existing source and dependency checks.

Replaying the first two workloads gave about 15:07–15:34 with one builder overlapping phone installs and 7:52–7:57 with two builders at historical compile speeds. Simulated 30–60% compilation slowdowns moved the two-worker estimate to 9:55–12:27. These are planning estimates. Concurrent compilation and resource contention have yet to be benchmarked.
