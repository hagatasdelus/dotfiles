import { describe, expect, test } from 'bun:test';
import { join } from 'node:path';

const FILTERS = join(import.meta.dir, '..', 'agent-transcript');

function render(filter: string, input: unknown): string {
  return run(filter, JSON.stringify(input));
}

function run(filter: string, stdin: string): string {
  const result = Bun.spawnSync(['jq', '-r', '-f', join(FILTERS, filter)], {
    stdin: new TextEncoder().encode(stdin),
  });
  if (result.exitCode !== 0) {
    throw new Error(result.stderr.toString());
  }
  return result.stdout.toString();
}

function renderLines(filter: string, entries: unknown[]): string {
  return run(filter, entries.map((entry) => JSON.stringify(entry)).join('\n'));
}

describe('opencode.jq', () => {
  test('renders a user message and an assistant reply', () => {
    const output = render('opencode.jq', {
      messages: [
        { type: 'user', text: 'hello' },
        { type: 'assistant', content: [{ type: 'text', text: 'hi' }] },
      ],
    });

    expect(output).toBe('### user\nhello\n\n### assistant\nhi\n');
  });

  test('leaves out reasoning and shows a tool with its output', () => {
    const output = render('opencode.jq', {
      messages: [
        {
          type: 'assistant',
          content: [
            { type: 'reasoning', text: 'thinking' },
            {
              type: 'tool',
              name: 'shell',
              state: {
                status: 'completed',
                input: { command: 'ls' },
                content: [{ type: 'text', text: 'a.txt\n' }],
              },
            },
            { type: 'text', text: 'done' },
          ],
        },
      ],
    });

    expect(output).toBe('### assistant\n[tool shell] ls\na.txt\n\ndone\n');
  });

  test('keeps a failed tool call and its error', () => {
    const output = render('opencode.jq', {
      messages: [
        {
          type: 'assistant',
          content: [
            {
              type: 'tool',
              name: 'edit',
              state: { status: 'error', input: { path: 'a.lua' }, error: 'no such file' },
            },
          ],
        },
      ],
    });

    expect(output).toBe('### assistant\n[tool edit] a.lua\nno such file\n');
  });

  test('keeps the summary of an earlier, compacted conversation', () => {
    const output = render('opencode.jq', {
      messages: [{ type: 'compaction', summary: 'we did things' }],
    });

    expect(output).toBe('### earlier conversation, compacted\nwe did things\n');
  });

  test('skips messages that carry no text', () => {
    const output = render('opencode.jq', {
      messages: [{ type: 'idle' }, { type: 'user', text: 'only this' }],
    });

    expect(output).toBe('### user\nonly this\n');
  });
});

describe('pi.jq', () => {
  test('renders a user message, a tool call, its result, and the reply', () => {
    const output = renderLines('pi.jq', [
      { type: 'message', message: { role: 'user', content: [{ type: 'text', text: 'list files' }] } },
      {
        type: 'message',
        message: {
          role: 'assistant',
          content: [
            { type: 'text', text: 'checking' },
            { type: 'toolCall', name: 'bash', arguments: { command: 'ls' } },
          ],
        },
      },
      { type: 'message', message: { role: 'toolResult', content: [{ type: 'text', text: 'a.txt' }] } },
    ]);

    expect(output).toBe(
      '### user\nlist files\n' +
        '### assistant\nchecking\n[tool bash] ls\n' +
        '### tool result\na.txt\n',
    );
  });

  test('ignores records that are not messages', () => {
    const output = renderLines('pi.jq', [
      { type: 'session', id: 'abc' },
      { type: 'model_change', modelId: 'x' },
      { type: 'message', message: { role: 'user', content: [{ type: 'text', text: 'only this' }] } },
    ]);

    expect(output).toBe('### user\nonly this\n');
  });
});

describe('antigravity.jq', () => {
  test('unwraps the user request and drops its metadata', () => {
    const output = renderLines('antigravity.jq', [
      {
        type: 'USER_INPUT',
        source: 'USER_EXPLICIT',
        content: '<USER_REQUEST>\nsummarize the paper\n</USER_REQUEST>\n<ADDITIONAL_METADATA>\nnow',
      },
    ]);

    expect(output).toBe('### user\nsummarize the paper\n');
  });

  test('renders an assistant reply, its tool calls, and the result', () => {
    const output = renderLines('antigravity.jq', [
      {
        type: 'PLANNER_RESPONSE',
        source: 'MODEL',
        content: 'Created At: 2026-11-19T08:09:56+09:00\nLet me look.\n',
        tool_calls: [{ name: 'run_command', args: { CommandLine: '"ls -la"' } }],
      },
      {
        type: 'GENERIC',
        source: 'MODEL',
        content: 'Created At: 2026-11-19T08:09:56+09:00\nCommand exited with code 0.\n\na.txt',
      },
    ]);

    expect(output).toBe(
      '### assistant\nLet me look.\n[tool run_command] ls -la\n' +
        '### tool result\nCommand exited with code 0.\n\na.txt\n',
    );
  });

  test('skips system reminders and empty planner steps', () => {
    const output = renderLines('antigravity.jq', [
      { type: 'SYSTEM_MESSAGE', source: 'SYSTEM', content: 'ignore me' },
      { type: 'CONVERSATION_HISTORY', source: 'SYSTEM', content: 'ignore me' },
      { type: 'PLANNER_RESPONSE', source: 'MODEL', content: null, tool_calls: [] },
    ]);

    expect(output).toBe('');
  });
});

describe('agent-transcript.sh', () => {
  test('fails for a pane that runs no known agent', () => {
    const sleeper = Bun.spawn(['sleep', '5']);
    try {
      const result = Bun.spawnSync([
        join(import.meta.dir, '..', 'agent-transcript.sh'),
        '--pid',
        String(sleeper.pid),
      ]);
      expect(result.exitCode).not.toBe(0);
      expect(result.stdout.toString()).toBe('');
    } finally {
      sleeper.kill();
    }
  });
});
