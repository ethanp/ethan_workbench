#!/usr/bin/env node
// Stdio MCP server for Claude Code: works through the feedback that apps sent to
// server.mjs. Runs wherever Claude Code does.
// Takes the settings listed in feedback_client.mjs.
import { execFile } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { basename, join } from 'node:path';
import { promisify } from 'node:util';
import { unreadFollowUps } from './conversation.mjs';
import { designCount } from './design_first.mjs';
import { feedbackClient, requireEnv } from './feedback_client.mjs';
import { shipIt } from './feedback_status.mjs';
import { runStdioMcpServer } from '../../ethan_sync/scripts/stdio_mcp.mjs';

const request = feedbackClient({
  urls: requireEnv('FEEDBACK_URLS'),
  password: requireEnv('FEEDBACK_PASSWORD'),
});

const textBlock = (text) => ({ type: 'text', text });

const localTime = (time) => new Date(time).toLocaleString();

function statusLine({ status, startedAt, blockedOn, takenBackAt, resolvedAt, resolution }) {
  switch (status) {
    case 'waiting': return 'Waiting for a session';
    case 'blocked': return `Waiting behind ${blockedOn.id}`;
    case 'working': return `In progress since ${localTime(startedAt)}`;
    case 'stopped': return takenBackAt ? 'The user took it back before a session read it' : 'Its session stopped without finishing it';
    case 'review': return 'Waiting for the user to answer a review';
    case 'resolved': return `Resolved ${localTime(resolvedAt)}: ${resolution}`;
  }
}

function describe(feedback) {
  return [
    `${feedback.id}`,
    `${feedback.app} on ${feedback.platform}, sent ${localTime(feedback.sentAt)}` +
      (feedback.hasScreenshot ? ', with a screenshot' : '') +
      (feedback.pictures ? `, with ${feedback.pictures.length} ${feedback.pictures.length === 1 ? 'picture' : 'pictures'}` : ''),
    feedback.message || '(no message)',
    ...(feedback.designFirstStep && feedback.status !== 'resolved' ? [`Design first, at the step: ${feedback.designFirstStep}`] : []),
    statusLine(feedback),
  ].join('\n');
}

const nowDo = {
  design: `Make ${designCount} different designs and call review_designs. Change no app code yet.`,
  pick: 'It waits for the user to pick a design. Nothing to do.',
  build: "Build what the user's last answer asks for, without committing or deploying, then call review_build.",
  review: 'It waits for the user to review what was built. Nothing to do.',
  ship: 'The user approved the build. Commit it as it is and call ship_feedback. ' +
    'If the user has asked for a change since, make it and call review_build again instead.',
};

/** Rejects when the feedback's copy of the code holds changes the factory would not see. */
async function requireCommitted(id) {
  if (!process.env.FEEDBACK_COPY_COMMAND) return;
  await promisify(execFile)(process.env.FEEDBACK_COPY_COMMAND, ['check-committed', id]).catch((error) => {
    throw new Error(error.stderr?.trim() || error.message);
  });
}

/** What `feedback` is worked as one with, either way round. */
async function jointBlocks({ id, joint }) {
  if (joint) {
    return [textBlock(`Worked as one with ${joint.withId}${joint.reason ? ` (${joint.reason})` : ''}: its session does this one too.`)];
  }
  const { feedback } = await (await request('GET', '/feedback?status=open')).json();
  const joined = feedback.filter((other) => other.joint?.withId === id);
  if (joined.length === 0) return [];
  return [textBlock('Worked as one with this, so yours to do too. Ship or resolve each before this one, or split_feedback it off:\n' +
    joined.map((other) => `  ${other.id}: ${other.summary ?? other.message.slice(0, 200)}`).join('\n'))];
}

/** Rejects when the feedback's copy of the code holds work that has not shipped. */
async function requireLanded(id) {
  if (!process.env.FEEDBACK_COPY_COMMAND) return;
  await promisify(execFile)(process.env.FEEDBACK_COPY_COMMAND, ['check', id]).catch((error) => {
    throw new Error(error.stderr?.trim() || error.message);
  });
}

/**
 * The combined diff of the code the feedback put on main, for the user to read
 * in the app. Undefined when no copy of the code landed any.
 */
async function landedChanges(id) {
  if (!process.env.FEEDBACK_COPY_COMMAND) return undefined;
  const served = `/feedback/${encodeURIComponent(id)}`;
  const { startedAt, changes } = await (await request('GET', served)).json();
  if (!startedAt) return undefined;
  const earlier = changes ? (await (await request('GET', `${served}/changes`)).json()).commits : [];
  const { stdout } = await promisify(execFile)(
    process.env.FEEDBACK_COPY_COMMAND, ['changes', id, startedAt, JSON.stringify(earlier)], { maxBuffer: 64 * 1024 * 1024 },
  );
  return JSON.parse(stdout) ?? undefined;
}

const base64Of = async (file) => file && (await readFile(file)).toString('base64');

/**
 * Claude Code drops the server's connection, and with it every tool, when one
 * reply passes 16 MB. This is how much of a reply may be pictures, in base64.
 */
const inlinePictureLimit = 12 * 1024 * 1024;

/**
 * Keeps the screenshot and then the newest pictures in the reply, as many as fit,
 * and saves each of the others to a file the reply names in its place.
 */
async function savePicturesOverTheLimit(content, feedbackId) {
  const pictures = content.filter(({ type }) => type === 'image');
  const isScreenshot = ({ route }) => route.endsWith('screenshot');
  let room = inlinePictureLimit;
  const kept = new Set();
  for (const picture of [...pictures.filter(isScreenshot), ...pictures.filter((each) => !isScreenshot(each)).reverse()]) {
    if (picture.data.length > room) continue;
    room -= picture.data.length;
    kept.add(picture);
  }
  return Promise.all(content.map(async (block) => {
    if (block.type !== 'image') return block;
    const { route, ...picture } = block;
    if (kept.has(block)) return picture;
    const folder = join(tmpdir(), 'feedback_pictures', basename(feedbackId));
    const file = join(folder, `${basename(route)}.${picture.mimeType.split('/')[1]}`);
    await mkdir(folder, { recursive: true });
    await writeFile(file, Buffer.from(picture.data, 'base64'));
    return textBlock(`(Picture too large to send with the rest. Read it: ${file})`);
  }));
}

/** What the user asked to see first, what they answered, and what to do now. */
async function designFirstBlocks(feedback, imageBlock) {
  const { designReview, buildReview, designFirstStep: step } = feedback;
  const blocks = [textBlock(`DESIGN FIRST. The user wants to approve a design before it is built, and the build before it ships.\nNow: ${nowDo[step]}`)];
  if (designReview?.answeredAt) {
    const { options, pictures, answer } = designReview;
    const picked = options.find(({ label }) => label === answer);
    blocks.push(textBlock(
      picked
        ? `The user picked the design "${picked.label}": ${picked.description}`
        : `The user picked none as it is, and wrote: ${answer}\nThey see the designs numbered as below. If that settles the design, build it. If it asks for ` +
            `other ideas, call review_designs again. The designs were:\n` +
            options.map(({ label, description }, index) => `${index + 1}. ${label}: ${description}`).join('\n'),
    ));
    for (const { option, file } of pictures.filter(({ option }) => !picked || option === picked.label)) {
      blocks.push(textBlock(`Design "${option}":`), await imageBlock(`pictures/${file}`));
    }
  }
  if (buildReview?.answeredAt) {
    blocks.push(textBlock(`About what was built (${buildReview.context}) the user answered: ${buildReview.answer}`));
  }
  return blocks;
}

/** The pictures the user attached to what they sent or said. */
async function attachedPictureBlocks(pictures, imageBlock) {
  const blocks = [];
  for (const { label, file, markedFile, markup } of pictures) {
    blocks.push(textBlock(`${label} from the user${markup ? `, marked up in pixels of it: ${JSON.stringify(markup)}` : ''}`));
    blocks.push(await imageBlock(`pictures/${file}`));
    if (markedFile) blocks.push(textBlock('The same with the numbered marks drawn on it:'), await imageBlock(`pictures/${markedFile}`));
  }
  return blocks;
}

/** What was said since it was sent, with the pictures the user added. */
async function conversationBlocks({ conversation = [], status }, imageBlock) {
  if (conversation.length === 0) return [];
  const wasReopened = status !== 'resolved' && conversation.some(({ kind }) => kind === 'result');
  const isFollowedUp = conversation.findLastIndex(({ kind }) => kind === 'followUp')
    > conversation.findLastIndex(({ kind }) => kind === 'result');
  const whyReopened = isFollowedUp
    ? 'the user reopened it with a follow-up: do what that asks.'
    : 'a question asked about it reopened it: do what the answer says, then resolve it again.';
  const blocks = [textBlock(
    `WHAT WAS SAID SINCE, oldest first.${wasReopened ? ` It was resolved before, and ${whyReopened}` : ''}`,
  )];
  for (const { from, kind, at, text, pictures = [] } of conversation) {
    const speaker = from === 'user' ? 'The user' : kind === 'result' ? 'Claude, resolving it' : 'Claude';
    blocks.push(textBlock(`${speaker}, ${localTime(at)}: ${text}`));
    if (kind === 'followUp') blocks.push(...(await attachedPictureBlocks(pictures, imageBlock)));
  }
  return blocks;
}

const handedOver =
  'The user has it now, in Workbench. End your turn: when they answer, you are woken to go on, or a new ' +
  'session does if that takes long. Leave the code as it is.';

const idProperty = { type: 'string', description: 'Id from list_feedback.' };

runStdioMcpServer({
  serverName: 'feedback',
  version: '1.0.0',
  instructions:
    'Feedback the user sent from inside their own apps while using them. Call list_feedback when ' +
    'asked about feedback, then get_feedback to see the screenshot before changing anything. ' +
    'Call send_feedback only when the user asks to file some. ' +
    'Call start_feedback when you begin on an item: it then reads as in progress, so the user and other ' +
    'sessions can see it is taken. ' +
    'The user can add a follow-up at any time, also to an item that was resolved, which reopens it. ' +
    'Resolve an item only once its fix is made and checked, or the user says to drop it.',
  tools: [
    {
      name: 'list_feedback',
      description: 'List feedback sent from the apps, oldest first. Screenshots come from get_feedback.',
      inputSchema: {
        type: 'object',
        properties: {
          app: { type: 'string', description: 'Only this app, by the name in the listing.' },
          status: { type: 'string', enum: ['open', 'resolved', 'all'], description: 'Default open: waiting or in progress.' },
        },
        additionalProperties: false,
      },
      annotations: { readOnlyHint: true },
      async run({ app, status = 'open' }) {
        const query = new URLSearchParams({ status, ...(app ? { app } : {}) });
        const { feedback } = await (await request('GET', `/feedback?${query}`)).json();
        if (feedback.length === 0) return { content: [textBlock('No feedback.')] };
        return { content: [textBlock(feedback.map(describe).join('\n\n'))] };
      },
    },
    {
      name: 'send_feedback',
      description:
        'File new feedback, as an app does, when the user asks for it. It gets a session of its own, which fixes, ' +
        'ships and resolves it without the user. That session sees only what is sent here, so write the message ' +
        'to stand alone. One call files one item.',
      inputSchema: {
        type: 'object',
        properties: {
          app: { type: 'string', description: 'The app it is about, by the name in the listing, such as "workouts".' },
          message: { type: 'string', description: "What is wrong or wanted, in the user's words where they gave them." },
          picturePaths: {
            type: 'array',
            maxItems: 6,
            items: { type: 'string' },
            description: 'PNG files to attach. Never capture an app the user forbids capturing.',
          },
          designFirst: { type: 'boolean', description: 'True only when the user wants to pick a design before anything is built.' },
        },
        required: ['app', 'message'],
        additionalProperties: false,
      },
      async run({ app, message, picturePaths = [], designFirst }) {
        const path = `/feedback/${randomUUID()}`;
        await request('PUT', path, {
          // Apps send their name lowercased.
          app: app.trim().toLowerCase(),
          message,
          sentAt: new Date().toISOString(),
          platform: 'MCP',
          ownSession: true,
          designFirst,
          pictures: await Promise.all(picturePaths.map(async (file) => ({ pngBase64: await base64Of(file) }))),
        });
        return { content: [textBlock(describe(await (await request('GET', path)).json()))] };
      },
    },
    {
      name: 'get_feedback',
      description:
        'One piece of feedback with its screenshot and what was said about it since. Marks it and the follow-ups it shows as read.',
      inputSchema: {
        type: 'object', properties: { id: idProperty }, required: ['id'], additionalProperties: false,
      },
      annotations: { readOnlyHint: true },
      async run({ id }) {
        const path = `/feedback/${encodeURIComponent(id)}`;
        const feedback = await (await request('GET', path)).json();
        const content = [textBlock(describe(feedback))];
        if (feedback.takenBackAt) {
          // A session may have been told of it just before the user took it back.
          content.push(textBlock('If you were given this while at work on something else, it is no longer yours: do nothing for it, and go on with the rest.'));
        }
        const imageBlock = async (route) => {
          const picture = await request('GET', `${path}/${route}`);
          return {
            type: 'image',
            data: Buffer.from(await picture.arrayBuffer()).toString('base64'),
            mimeType: picture.headers.get('content-type'),
            route,
          };
        };
        if (feedback.screenshotMarkup) {
          content.push(textBlock(
            'The user marked up the screenshot. Coordinates are pixels of the first image; ' +
              'croppedFrom places that image on the full screen.\n' +
              JSON.stringify(feedback.screenshotMarkup),
          ));
        }
        if (feedback.hasScreenshot) content.push(await imageBlock('screenshot'));
        if (feedback.hasMarkedScreenshot) {
          content.push(textBlock('The same image with the numbered marks drawn on it:'));
          content.push(await imageBlock('marked-screenshot'));
        }
        content.push(...(await attachedPictureBlocks(feedback.pictures ?? [], imageBlock)));
        if (feedback.designFirst && feedback.status !== 'resolved') content.push(...(await designFirstBlocks(feedback, imageBlock)));
        content.push(...(await conversationBlocks(feedback, imageBlock)));
        content.push(...(await jointBlocks(feedback)));
        const messageIds = unreadFollowUps(feedback).map((message) => message.id);
        const hasUnheardMessage = feedback.conversation?.some(({ isAwaitingPickUp }) => isAwaitingPickUp);
        if (messageIds.length > 0 || hasUnheardMessage || feedback.isNewToSession || feedback.joint?.isUnread) await request('POST', `${path}/read`, { messageIds });
        return { content: await savePicturesOverTheLimit(content, id) };
      },
    },
    {
      name: 'hand_back_feedback',
      description:
        'Give back feedback you were handed while at work on something else, because it does not fit this session: it is ' +
        'a large job of its own, or has nothing to do with the code you are in. Another session then takes it. Call it ' +
        'before changing anything for it.',
      inputSchema: {
        type: 'object', properties: { id: idProperty }, required: ['id'], additionalProperties: false,
      },
      async run({ id }) {
        await request('POST', `/feedback/${encodeURIComponent(id)}/hand-back`);
        return { content: [textBlock('Handed back. Another session takes it; do nothing more for it.')] };
      },
    },
    {
      name: 'join_feedback',
      description:
        'Record that one item is now worked on as one with another, when its work moves into that session: handed ' +
        'over, or taken on. The item then reads as in progress under the other, takes no session, and is resolved ' +
        'before the other is. First move what its copy of the code holds into the copy of the other: nothing of it may ' +
        'be left that is not on main.',
      inputSchema: {
        type: 'object',
        properties: {
          id: idProperty,
          into: { ...idProperty, description: 'Id of the item whose session does the work from now on.' },
          reason: { type: 'string', maxLength: 200, description: 'Why, in a sentence the user reads.' },
        },
        required: ['id', 'into'],
        additionalProperties: false,
      },
      async run({ id, into, reason }) {
        await requireLanded(id);
        await request('POST', `/feedback/${encodeURIComponent(id)}/join`, { withId: into, reason });
        // So that resolving it checks the copy its work is now in.
        const unshared = process.env.FEEDBACK_COPY_COMMAND
          ? await promisify(execFile)(process.env.FEEDBACK_COPY_COMMAND, ['join', id, into])
            .then(() => '', (error) => ` Its copy stays its own: ${error.stderr?.trim() || error.message}`)
          : '';
        return { content: [textBlock(`Recorded: ${id} is worked as one with ${into}.${unshared}`)] };
      },
    },
    {
      name: 'split_feedback',
      description:
        'Take an item out of the work it was joined to, when that will not deliver it: it gets a session of its own. ' +
        'Leave nothing of it in what you ship.',
      inputSchema: {
        type: 'object', properties: { id: idProperty }, required: ['id'], additionalProperties: false,
      },
      async run({ id }) {
        await request('POST', `/feedback/${encodeURIComponent(id)}/split`, {});
        return { content: [textBlock('Split off. It waits for a session of its own.')] };
      },
    },
    {
      name: 'start_feedback',
      description:
        'Mark feedback as in progress, before working on it. If it already says in progress, another ' +
        'session may be on it: ask the user before taking it over.',
      inputSchema: {
        type: 'object', properties: { id: idProperty }, required: ['id'], additionalProperties: false,
      },
      async run({ id }) {
        const path = `/feedback/${encodeURIComponent(id)}/start`;
        return { content: [textBlock(describe(await (await request('POST', path)).json()))] };
      },
    },
    {
      name: 'report_plan',
      description:
        'Show the user your own plan for this feedback: they watch it in Workbench while they wait. Call it once ' +
        'you know what the job takes, with steps and summary, then each time you finish a step, with done alone ' +
        'unless the plan or summary changed. Send it in the same turn as your next tool call, not on its own. ' +
        'resolve_feedback ticks whatever is left, so make no call just to finish the plan. ' +
        'The summary names the feedback in their list, so keep it accurate as you learn more.',
      inputSchema: {
        type: 'object',
        properties: {
          id: idProperty,
          summary: {
            type: 'string',
            maxLength: 140,
            description:
              'One eloquent, succinct sentence on what the feedback is about, in your words, such as ' +
              '"Waiting items should start within a minute or show an error." Not what you are doing now.',
          },
          steps: {
            type: 'array',
            minItems: 1,
            maxItems: 12,
            items: {
              anyOf: [
                { type: 'string', maxLength: 120 },
                {
                  type: 'object',
                  properties: { title: { type: 'string', maxLength: 120 }, item: idProperty },
                  required: ['title', 'item'],
                  additionalProperties: false,
                },
              ],
            },
            description: 'The steps of this job in order, each a few plain words, such as "Time it against a local server". '
              + 'When items are worked as one, report one plan on the main one, and give each step that serves a '
              + 'particular item as { title, item: that id }. Left out, the ones sent before stay.',
          },
          done: { type: 'integer', minimum: 0, description: 'How many are finished, counted from the first. The next is what you are on.' },
        },
        required: ['id', 'done'],
        additionalProperties: false,
      },
      async run({ id, summary, steps, done }) {
        await request('POST', `/feedback/${encodeURIComponent(id)}/plan`, { summary, steps, done });
        return { content: [textBlock('The user sees this plan.')] };
      },
    },
    {
      name: 'review_designs',
      description:
        `For DESIGN FIRST feedback: ask the user to pick one of ${designCount} designs, before any app code changes. ` +
        'Make them really different answers to the same need, not variations of one layout: different places, ' +
        'different interactions, different things put first. Each is one picture of the screen as it would look, in ' +
        "the app's own style and size, with made-up data.",
      inputSchema: {
        type: 'object',
        properties: {
          id: idProperty,
          need: {
            type: 'string',
            description: "The use case and why it matters, tied to what the app is for in the user's own words. Every design has to serve it.",
          },
          designs: {
            type: 'array',
            minItems: designCount,
            maxItems: designCount,
            items: {
              type: 'object',
              properties: {
                name: { type: 'string', description: 'Two to four words that set it apart.' },
                idea: { type: 'string', description: 'In two short sentences: how it serves the need, and what it gives up.' },
                imagePath: { type: 'string', description: 'PNG or JPEG file.' },
              },
              required: ['name', 'idea', 'imagePath'],
              additionalProperties: false,
            },
          },
        },
        required: ['id', 'need', 'designs'],
        additionalProperties: false,
      },
      async run({ id, need, designs }) {
        await request('POST', `/feedback/${encodeURIComponent(id)}/review`, {
          kind: 'design',
          question: 'Which design should be built?',
          context: need,
          options: designs.map(({ name, idea }) => ({ label: name, description: idea })),
          pictures: await Promise.all(
            designs.map(async ({ name, imagePath }) => ({ label: name, option: name, data: await base64Of(imagePath) })),
          ),
        });
        return { content: [textBlock(handedOver)] };
      },
    },
    {
      name: 'review_build',
      description:
        'For DESIGN FIRST feedback whose design was picked: show the user what was built and checked, before it is ' +
        'committed or deployed. Call it again after changing what they asked to change.',
      inputSchema: {
        type: 'object',
        properties: {
          id: idProperty,
          summary: { type: 'string', description: 'What was built, and anything that differs from the picked design.' },
          screenshots: {
            type: 'array',
            description:
              'The finished screens: each size and state worth judging. Leave empty only for an app the user forbids ' +
              'capturing, and then describe the screens in the summary.',
            items: {
              type: 'object',
              properties: {
                label: { type: 'string', description: 'Such as "iPhone" or "Mac, empty".' },
                imagePath: { type: 'string', description: 'PNG or JPEG file.' },
              },
              required: ['label', 'imagePath'],
              additionalProperties: false,
            },
          },
        },
        required: ['id', 'summary', 'screenshots'],
        additionalProperties: false,
      },
      async run({ id, summary, screenshots }) {
        await request('POST', `/feedback/${encodeURIComponent(id)}/review`, {
          kind: 'build',
          question: 'Is this ready to ship?',
          context: summary,
          options: [{ label: shipIt, description: 'Commit, push and deploy it. To change something first, write it below.' }],
          pictures: await Promise.all(
            screenshots.map(async ({ label, imagePath }) => ({ label, data: await base64Of(imagePath) })),
          ),
        });
        return { content: [textBlock(handedOver)] };
      },
    },
    {
      name: 'ship_feedback',
      description: 'Hand a finished change to the factory, once it is committed in your copy, and end your turn: the factory lands it, '
        + 'installs it and resolves the feedback with what you give here. Call it once for each item. Only feedback the factory cannot '
        + 'finish comes back, to a new session. Ask the user what you have to ask first.',
      inputSchema: {
        type: 'object',
        properties: {
          id: idProperty,
          apps: {
            type: 'array',
            items: { type: 'string' },
            description: 'Project ids to install even if only a shared package changed under them: the app that sent the feedback.',
          },
          resolution: { type: 'string', description: 'What was done about it, in a sentence. The user reads it in the app.' },
          changeSummary: { type: 'string', maxLength: 90, description: 'What changed, as one short plain sentence of at most 90 characters.' },
          beforeScreenshotPath: { type: 'string', description: 'PNG file of what was wrong, when the fix shows on screen and the feedback\'s screenshot does not show it.' },
          afterScreenshotPath: { type: 'string', description: 'PNG file of the same view once fixed.' },
          preApprovalQuote: { type: 'string', description: 'For DESIGN FIRST feedback the user told you to ship without reviewing: their words, copied exactly.' },
        },
        required: ['id', 'apps', 'resolution', 'changeSummary'],
        additionalProperties: false,
      },
      async run({ id, apps, resolution, changeSummary, preApprovalQuote, beforeScreenshotPath, afterScreenshotPath }) {
        await requireCommitted(id);
        const body = {
          apps,
          resolution,
          changeSummary,
          preApprovalQuote,
          beforeScreenshotPngBase64: await base64Of(beforeScreenshotPath),
          afterScreenshotPngBase64: await base64Of(afterScreenshotPath),
        };
        await request('POST', `/feedback/${encodeURIComponent(id)}/ship`, body);
        return { content: [textBlock('The factory has it. End your turn: it lands, installs and resolves it, and starts a new session only if that fails.')] };
      },
    },
    {
      name: 'resolve_feedback',
      description: 'Close feedback once it is dealt with, so later sessions no longer see it as open. Ask the user what you have to ask '
        + 'first: a question you ask afterwards reopens it, and you resolve it again once you have done what the answer says.',
      inputSchema: {
        type: 'object',
        properties: {
          id: idProperty,
          resolution: { type: 'string', description: 'What was done about it, in a sentence. The user reads it in the app.' },
          changeSummary: {
            type: 'string',
            maxLength: 90,
            description:
              'What changed, as one short plain sentence of at most 90 characters, such as "Moved the rest ' +
              'timer under the set list." The app shows it in place of the message in its list.',
          },
          beforeScreenshotPath: {
            type: 'string',
            description:
              'PNG file of what was wrong, when the fix shows on screen. Leave out if the screenshot ' +
              'sent with the feedback already shows it. Never capture an app the user forbids capturing.',
          },
          isDropped: { type: 'boolean', description: 'True only when the user said to drop it instead of having it done.' },
          preApprovalQuote: {
            type: 'string',
            description:
              'For DESIGN FIRST feedback the user told you, in a follow-up, to ship without reviewing: their words ' +
              'saying so, copied exactly. It then resolves without review_designs or review_build.',
          },
          afterScreenshotPath: {
            type: 'string',
            description: 'PNG file of the same view once fixed, such as one taken while checking it. Shown beside the before.',
          },
        },
        required: ['id', 'resolution', 'changeSummary'],
        additionalProperties: false,
      },
      async run({ id, resolution, changeSummary, isDropped, preApprovalQuote, beforeScreenshotPath, afterScreenshotPath }) {
        if (!isDropped) await requireLanded(id);
        const path = `/feedback/${encodeURIComponent(id)}/resolve`;
        // Its diff is worth less than the resolution, which goes through without it.
        let changesLost = '';
        const changes = await landedChanges(id).catch((error) => {
          changesLost = `\nIts diff was not kept: ${error.stderr?.trim() || error.message}`;
        });
        const body = {
          changes,
          resolution,
          changeSummary,
          isDropped,
          preApprovalQuote,
          beforeScreenshotPngBase64: await base64Of(beforeScreenshotPath),
          afterScreenshotPngBase64: await base64Of(afterScreenshotPath),
        };
        return { content: [textBlock(describe(await (await request('POST', path, body)).json()) + changesLost)] };
      },
    },
  ],
});
