// Gives every running process of the software factory an owner. Pure: it reads
// what `factory_machine.mjs` gathered.

/** Processes that only building and testing start. */
const buildTool = /(?:^|\/)(?:flutter_tester|dartvm|dartaotruntime|dart|xcodebuild|swift-frontend|SWBBuildService|ld)(?:\s|$)|frontend_server|flutter_tools|\bnode\s+(?:--\S+\s+)*\S*(?:\.test\.mjs|timed_test_run)|deploy\.rb/;

/** What the daemon starts for a deploy or a local run, as opposed to itself. */
const daemonJob = /deploy\.rb|flutter_tools\S*\s+(?:run|build)\b|\bflutter\s+(?:run|build)\b|xcodebuild/;

const copyFolder = /\.feedback_copies\/copy_([0-9a-f]{8})/;

/**
 * Each owner with its processes, heaviest first. `stoppable` owners are ended by
 * `stop`; `service` ones only by `stop --all`; the rest never.
 */
export function ownersOf({ processes, sessions, services, appPid, cwdByPid, activeRoot }) {
  const children = Map.groupBy(processes, ({ ppid }) => ppid);
  const byPid = new Map(processes.map((process) => [process.pid, process]));
  const taken = new Set();

  const treeOf = (pid) => {
    const process = byPid.get(pid);
    if (!process || taken.has(pid)) return [];
    taken.add(pid);
    return [process, ...(children.get(pid) ?? []).flatMap((child) => treeOf(child.pid))];
  };

  const owners = [];
  const add = (owner, processesOfOwner) => {
    if (processesOfOwner.length > 0) owners.push({ ...owner, processes: processesOfOwner });
  };

  // Interactive sessions first, so nothing under one is ever stopped.
  for (const session of sessions.filter(({ kind }) => kind !== 'background')) {
    add({ id: `session:${session.sessionId}`, kind: 'interactive', name: session.name, stoppable: false }, treeOf(session.pid));
  }
  for (const session of sessions.filter(({ kind }) => kind === 'background')) {
    add({ id: `session:${session.id}`, kind: 'session', name: session.name, stoppable: true, claudeId: session.id }, treeOf(session.pid));
  }

  const daemonTree = services.daemon ? treeOf(services.daemon) : [];
  const jobPids = new Set();
  const markJob = (pid) => {
    jobPids.add(pid);
    for (const child of children.get(pid) ?? []) markJob(child.pid);
  };
  for (const process of daemonTree) {
    if (process.pid !== services.daemon && daemonJob.test(process.command)) markJob(process.pid);
  }
  add({ id: 'jobs', kind: 'jobs', name: 'Deploys and local runs', stoppable: true }, daemonTree.filter(({ pid }) => jobPids.has(pid)));
  add({ id: 'service:daemon', kind: 'service', name: 'Workbench daemon', stoppable: false }, daemonTree.filter(({ pid }) => !jobPids.has(pid)));
  if (services.launcher) add({ id: 'service:launcher', kind: 'service', name: 'Feedback launcher', stoppable: false }, treeOf(services.launcher));
  if (appPid) add({ id: 'service:app', kind: 'service', name: 'Workbench app', stoppable: false }, treeOf(appPid));

  // What is left of a session or job that has gone: a build tool running from Active/.
  const unowned = Map.groupBy(
    processes.filter(({ pid, command }) => !taken.has(pid) && buildTool.test(command)
      && `${cwdByPid.get(pid) ?? ''} ${command}`.includes(activeRoot)),
    ({ pid, command }) => copyFolder.exec(`${cwdByPid.get(pid) ?? ''} ${command}`)?.[1] ?? '',
  );
  for (const [feedbackId, left] of unowned) {
    add({
      id: `unowned:${feedbackId}`,
      kind: 'unowned',
      name: feedbackId ? `Left behind by Feedback ${feedbackId}` : 'Unowned build processes',
      stoppable: true,
    }, left);
  }

  return owners
    .map(({ processes: owned, ...owner }) => ({
      ...owner,
      processCount: owned.length,
      pids: owned.map(({ pid }) => pid),
      cpuPercent: Math.round(owned.reduce((sum, { cpuPercent }) => sum + cpuPercent, 0)),
      memoryMB: Math.round(owned.reduce((sum, { rssKB }) => sum + rssKB, 0) / 1024),
    }))
    .sort((left, right) => right.cpuPercent - left.cpuPercent || right.memoryMB - left.memoryMB);
}
