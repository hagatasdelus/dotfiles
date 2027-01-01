import { describe, expect, test } from 'bun:test';
import { mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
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

function renderOmp(entries: unknown[], btw: unknown[] = []): string {
    const result = Bun.spawnSync(
        ['jq', '-n', '-r', '--argjson', 'btw', JSON.stringify(btw), '-f', join(FILTERS, 'omp.jq')],
        { stdin: new TextEncoder().encode(entries.map((entry) => JSON.stringify(entry)).join('\n')) },
    );
    if (result.exitCode !== 0) {
        throw new Error(result.stderr.toString());
    }
    return result.stdout.toString();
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

describe('omp.jq', () => {
    test('renders a user message, a tool call, its result, and the reply', () => {
        const output = renderOmp([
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

    test('ignores records that are not user-facing messages', () => {
        const output = renderOmp([
            { type: 'title', title: 'a title' },
            { type: 'session', id: 'abc' },
            { type: 'model_change', model: 'x' },
            { type: 'message', message: { role: 'developer', content: [{ type: 'text', text: 'ignore me' }] } },
            { type: 'message', message: { role: 'user', content: [{ type: 'text', text: 'only this' }] } },
        ]);

        expect(output).toBe('### user\nonly this\n');
    });

    test('keeps the summary of an earlier, compacted conversation', () => {
        const output = renderOmp([{ type: 'compaction', summary: 'we did things' }]);

        expect(output).toBe('### earlier conversation, compacted\nwe did things\n');
    });

    test('shows /btw turns between the main messages by time', () => {
        const output = renderOmp(
            [
                {
                    type: 'message',
                    message: { timestamp: 1000, role: 'user', content: [{ type: 'text', text: 'main question' }] },
                },
                {
                    type: 'message',
                    message: { timestamp: 3000, role: 'assistant', content: [{ type: 'text', text: 'main answer' }] },
                },
            ],
            [
                { createdAt: 2500, question: 'later side question', answer: 'later answer', status: 'complete' },
                { createdAt: 2000, question: 'side question', answer: 'side answer', status: 'complete' },
            ],
        );

        expect(output).toBe(
            '### user\nmain question\n' +
            '### btw\nQ: side question\n\nA: side answer\n' +
            '### btw\nQ: later side question\n\nA: later answer\n' +
            '### assistant\nmain answer\n',
        );
    });

    test('shows a /btw turn asked after the last message', () => {
        const output = renderOmp(
            [
                {
                    type: 'message',
                    message: { timestamp: 1000, role: 'user', content: [{ type: 'text', text: 'main' }] },
                },
            ],
            [{ createdAt: 2000, question: 'after', answer: 'answer', status: 'complete' }],
        );

        expect(output).toBe('### user\nmain\n### btw\nQ: after\n\nA: answer\n');
    });

    test('shows the steering prompt of a /btw answer apart from its prose', () => {
        const output = renderOmp(
            [],
            [
                {
                    createdAt: 1,
                    question: '質問です',
                    answer: '理由はこれです。\n\n<inject>あれをして</inject>',
                    status: 'complete',
                },
            ],
        );

        expect(output).toBe('### btw\nQ: 質問です\n\nA: 理由はこれです。\n→ あれをして\n');
    });

    test('shows a /btw answer steered into the main conversation', () => {
        const output = renderOmp([
            {
                type: 'custom_message',
                customType: 'btw-inject',
                timestamp: '2026-01-01T00:00:00.000Z',
                content: 'do the thing',
            },
        ]);

        expect(output).toBe('### btw → main\ndo the thing\n');
    });
});

describe('omp.sh', () => {
    test('includes /btw history stored beside the session file', () => {
        const home = mkdtempSync(join(tmpdir(), 'omp-home-'));
        const project = realpathSync(mkdtempSync(join(tmpdir(), 'omp-project-')));
        const sessionDir = join(home, '.omp', 'agent', 'sessions', 'test-slug');
        const sessionStem = '2026-01-01T00-00-00-000Z_test';
        const btwDir = join(sessionDir, sessionStem, 'btw-history');
        mkdirSync(btwDir, { recursive: true });
        writeFileSync(
            join(sessionDir, `${sessionStem}.jsonl`),
            [
                { type: 'session', id: 'test', timestamp: '2026-01-01T00:00:00.000Z', cwd: project },
                {
                    type: 'message',
                    timestamp: '2026-01-01T00:00:01.000Z',
                    message: { timestamp: 1767225601000, role: 'user', content: [{ type: 'text', text: 'main question' }] },
                },
            ]
                .map((entry) => JSON.stringify(entry))
                .join('\n') + '\n',
        );
        writeFileSync(
            join(btwDir, 'entry-test.json'),
            JSON.stringify({
                id: 'test',
                leafId: null,
                question: 'side question',
                answer: 'side answer',
                status: 'complete',
                createdAt: 1767225601500,
                updatedAt: 1767225601600,
            }),
        );
        const sleeper = Bun.spawn(['sleep', '5']);
        try {
            const result = Bun.spawnSync(
                [join(FILTERS, 'omp.sh'), '--pid', String(sleeper.pid), '--dir', project],
                { env: { ...process.env, HOME: home } },
            );

            expect(result.exitCode).toBe(0);
            expect(result.stdout.toString()).toBe(
                `# omp ${sessionStem}.jsonl\n### user\nmain question\n### btw\nQ: side question\n\nA: side answer\n`,
            );
        } finally {
            sleeper.kill();
            rmSync(home, { recursive: true, force: true });
            rmSync(project, { recursive: true, force: true });
        }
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
