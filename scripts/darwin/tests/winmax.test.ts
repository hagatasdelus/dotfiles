import { describe, expect, test } from 'bun:test';
import {
    chmodSync,
    existsSync,
    mkdirSync,
    mkdtempSync,
    readFileSync,
    readdirSync,
    writeFileSync,
} from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const SCRIPT = join(import.meta.dir, '..', 'winmax.swift');
const HARNESS_DIR = mkdtempSync(join(tmpdir(), 'winmax-harness-'));
const HARNESS = join(HARNESS_DIR, 'winmax-test');

const compile = Bun.spawnSync(['swiftc', '-D', 'WINMAX_TEST', SCRIPT, '-o', HARNESS], {
    stdout: 'pipe',
    stderr: 'pipe',
});
if (compile.exitCode !== 0) {
    throw new Error(`failed to compile winmax harness:\n${compile.stderr.toString()}`);
}

type Rect = [number, number, number, number];

interface FixtureWindow {
    window_id?: number;
    title: string;
    minimized?: boolean;
    frame: Rect;
    maximizable_frame: Rect;
}

interface FixtureApplication {
    name: string;
    bundle_id?: string;
    executable_name?: string;
    pid: number;
    frontmost?: boolean;
    focused_window_index?: number | null;
    windows: FixtureWindow[];
}

interface Action {
    action: string;
    pid: number;
    window_id: number;
    window_index: number;
    title: string;
    frame: Rect;
}

interface RunResult {
    status: number;
    stdout: string;
    stderr: string;
    actions: Action[];
}

interface WindowJSON {
    window_id: number;
    app: string;
    bundle_id?: string;
    pid: number;
    window_index: number;
    title: string;
    minimized: boolean;
}

interface CandidateJSON {
    kind: string;
    name: string;
    bundle_id?: string;
    pid: number;
    window_id?: number;
    window_index?: number;
    title?: string;
    minimized?: boolean;
}

interface TestCase {
    root: string;
    fixture: string;
    actions: string;
    storage: string;
}

interface ErrorJSON {
    ok: false;
    command: string;
    error: {
        code: string;
        message: string;
        candidates?: CandidateJSON[];
    };
}

function createCase(applications: FixtureApplication[]): TestCase {
    const root = mkdtempSync(join(tmpdir(), 'winmax-case-'));
    const fixture = join(root, 'fixture.json');
    const actions = join(root, 'actions.jsonl');
    const storage = join(root, 'storage');
    mkdirSync(storage);
    writeFileSync(fixture, JSON.stringify({ applications }));
    return { root, fixture, actions, storage };
}

function runWinmax(
    testCase: TestCase,
    args: string[],
    env: Record<string, string> = {},
    timeout?: number,
): RunResult {
    const result = Bun.spawnSync([HARNESS, ...args], {
        env: {
            ...process.env,
            WINMAX_TEST_FIXTURE: testCase.fixture,
            WINMAX_TEST_ACTIONS: testCase.actions,
            WINMAX_TEST_STORAGE: testCase.storage,
            ...env,
        },
        stdout: 'pipe',
        stderr: 'pipe',
        ...(timeout === undefined ? {} : { timeout }),
    });
    const actions: Action[] = existsSync(testCase.actions)
        ? readFileSync(testCase.actions, 'utf8')
            .split('\n')
            .filter((line) => line.length > 0)
            .map((line) => JSON.parse(line))
        : [];
    return {
        status: result.exitCode,
        stdout: result.stdout.toString(),
        stderr: result.stderr.toString(),
        actions,
    };
}

const maximizable: Rect = [0, 25, 1440, 875];

function window(
    windowID: number,
    title: string,
    frame: Rect = [10, 20, 400, 300],
    overrides: Partial<FixtureWindow> = {},
): FixtureWindow {
    return {
        window_id: windowID,
        title,
        frame,
        maximizable_frame: maximizable,
        ...overrides,
    };
}

function dia(overrides: Partial<FixtureApplication> = {}): FixtureApplication {
    return {
        name: 'Dia',
        bundle_id: 'company.thebrowser.Browser',
        executable_name: 'Dia',
        pid: 101,
        frontmost: true,
        focused_window_index: 0,
        windows: [window(1001, 'GitHub'), window(1002, 'Settings', [50, 60, 500, 400])],
        ...overrides,
    };
}

function ghostty(): FixtureApplication {
    return {
        name: 'Ghostty',
        bundle_id: 'com.mitchellh.ghostty',
        executable_name: 'ghostty',
        pid: 202,
        focused_window_index: 0,
        windows: [window(2001, '~', [20, 30, 600, 400])],
    };
}

function parseError(result: RunResult): ErrorJSON {
    expect(result.stderr).toBe('');
    return JSON.parse(result.stdout) as ErrorJSON;
}

function clearActions(testCase: TestCase) {
    writeFileSync(testCase.actions, '');
}

function installFzf(testCase: TestCase, script: string): Record<string, string> {
    const binDir = join(testCase.root, 'bin');
    mkdirSync(binDir);
    const fzf = join(binDir, 'fzf');
    writeFileSync(fzf, script);
    chmodSync(fzf, 0o755);
    return { PATH: `${binDir}:${process.env.PATH ?? ''}` };
}

describe('list-windows', () => {
    test('returns a JSON envelope with stable window ids in AX order', () => {
        const testCase = createCase([ghostty(), dia()]);
        const result = runWinmax(testCase, ['list-windows']);

        expect(result.status).toBe(0);
        expect(result.actions).toEqual([]);
        expect(JSON.parse(result.stdout)).toEqual({
            ok: true,
            command: 'list-windows',
            windows: [
                {
                    window_id: 1001,
                    app: 'Dia',
                    bundle_id: 'company.thebrowser.Browser',
                    pid: 101,
                    window_index: 0,
                    title: 'GitHub',
                    minimized: false,
                },
                {
                    window_id: 1002,
                    app: 'Dia',
                    bundle_id: 'company.thebrowser.Browser',
                    pid: 101,
                    window_index: 1,
                    title: 'Settings',
                    minimized: false,
                },
                {
                    window_id: 2001,
                    app: 'Ghostty',
                    bundle_id: 'com.mitchellh.ghostty',
                    pid: 202,
                    window_index: 0,
                    title: '~',
                    minimized: false,
                },
            ],
        });
    });
});

describe('application selectors', () => {
    test('--app accepts a name, bundle id, or pid, and --app-pid accepts a pid', () => {
        const testCase = createCase([dia()]);
        for (const args of [
            ['--app', 'Dia'],
            ['--app', 'company.thebrowser.Browser'],
            ['--app', '101'],
            ['--app-pid', '101'],
        ]) {
            clearActions(testCase);
            const result = runWinmax(testCase, ['maximize', ...args, '--dry-run', '--json']);
            expect(result.status).toBe(0);
            const response = JSON.parse(result.stdout);
            expect(response.results[0].window.window_id).toBe(1001);
            expect(result.actions).toEqual([]);
        }
    });

    test('rejects positional application names', () => {
        const testCase = createCase([dia()]);
        const result = runWinmax(testCase, ['maximize', 'Dia']);

        expect(result.status).toBe(64);
        expect(result.stderr).toContain('unexpected argument: Dia');
        expect(result.stderr).toContain('--app');
    });

    test('ambiguous application names return structured candidates', () => {
        const testCase = createCase([
            dia({ name: 'Dia Beta', pid: 102, windows: [window(1101, 'Beta')] }),
            dia({ name: 'Dia Alpha', pid: 101 }),
        ]);
        const result = runWinmax(testCase, ['maximize', '--app', 'Dia', '--json']);

        expect(result.status).not.toBe(0);
        const response = parseError(result);
        expect(response).toEqual({
            ok: false,
            command: 'maximize',
            error: {
                code: 'ambiguous_application',
                message: 'multiple applications match "Dia"',
                candidates: [
                    {
                        kind: 'application',
                        name: 'Dia Alpha',
                        bundle_id: 'company.thebrowser.Browser',
                        pid: 101,
                    },
                    {
                        kind: 'application',
                        name: 'Dia Beta',
                        bundle_id: 'company.thebrowser.Browser',
                        pid: 102,
                    },
                ],
            },
        });
        expect(result.actions).toEqual([]);
    });
});

describe('window selectors', () => {
    test('--window-id selects a stable id across reordering and title changes', () => {
        const testCase = createCase([dia()]);
        const first = runWinmax(testCase, ['maximize', '--window-id', '1002']);
        expect(first.status).toBe(0);
        expect(first.actions).toEqual([
            {
                action: 'set_frame',
                pid: 101,
                window_id: 1002,
                window_index: 1,
                title: 'Settings',
                frame: maximizable,
            },
        ]);

        writeFileSync(
            testCase.fixture,
            JSON.stringify({
                applications: [
                    dia({
                        windows: [
                            window(1002, 'Renamed Settings', maximizable),
                            window(1001, 'GitHub', [10, 20, 400, 300]),
                        ],
                    }),
                ],
            }),
        );
        clearActions(testCase);

        const second = runWinmax(testCase, ['maximize', '--window-id', '1002']);
        expect(second.status).toBe(0);
        expect(second.actions).toEqual([
            {
                action: 'set_frame',
                pid: 101,
                window_id: 1002,
                window_index: 0,
                title: 'Renamed Settings',
                frame: maximizable,
            },
        ]);
    });

    test('re-maximizing keeps the original frame for restore', () => {
        const testCase = createCase([dia()]);

        expect(runWinmax(testCase, ['maximize', '--window-id', '1001']).status).toBe(0);
        writeFileSync(
            testCase.fixture,
            JSON.stringify({
                applications: [
                    dia({
                        windows: [
                            window(1001, 'GitHub', maximizable),
                            window(1002, 'Settings', [50, 60, 500, 400]),
                        ],
                    }),
                ],
            }),
        );
        clearActions(testCase);

        expect(runWinmax(testCase, ['maximize', '--window-id', '1001']).status).toBe(0);
        clearActions(testCase);

        const restore = runWinmax(testCase, ['restore', '--window-id', '1001']);
        expect(restore.status).toBe(0);
        expect(restore.actions[0].frame).toEqual([10, 20, 400, 300]);
    });

    test('--window-title selects a unique matching window', () => {
        const testCase = createCase([dia()]);
        const result = runWinmax(testCase, [
            'maximize',
            '--app',
            'Dia',
            '--window-title',
            'Settings',
        ]);

        expect(result.status).toBe(0);
        expect(result.actions).toEqual([
            {
                action: 'set_frame',
                pid: 101,
                window_id: 1002,
                window_index: 1,
                title: 'Settings',
                frame: maximizable,
            },
        ]);
    });

    test('--window-title prefers an exact title over substrings', () => {
        const testCase = createCase([
            dia({
                windows: [window(1001, 'Docs'), window(1002, 'Docs - Preview')],
            }),
        ]);
        const result = runWinmax(testCase, [
            'maximize',
            '--app',
            'Dia',
            '--window-title',
            'docs',
        ]);

        expect(result.status).toBe(0);
        expect(result.actions.map((action) => action.title)).toEqual(['Docs']);
    });

    test('--window-title searches all applications when --app is omitted', () => {
        const testCase = createCase([
            dia({ windows: [window(1001, 'Shared')] }),
            ghostty(),
            {
                name: 'Notes',
                bundle_id: 'com.apple.Notes',
                executable_name: 'Notes',
                pid: 303,
                windows: [window(3001, 'Shared')],
            },
        ]);
        const result = runWinmax(testCase, ['maximize', '--window-title', 'Shared', '--json']);

        expect(result.status).not.toBe(0);
        const response = parseError(result);
        expect(response.error.code).toBe('ambiguous_window');
        expect(response.error.candidates?.map((candidate) => candidate.window_id)).toEqual([
            1001,
            3001,
        ]);
    });

    test('ambiguous window titles return stable ids for reselection', () => {
        const testCase = createCase([
            dia({ windows: [window(1001, 'Docs - One'), window(1002, 'Docs - Two')] }),
        ]);
        const result = runWinmax(testCase, [
            'maximize',
            '--app',
            'Dia',
            '--window-title',
            'Docs',
            '--json',
        ]);

        expect(result.status).not.toBe(0);
        const response = parseError(result);
        expect(response).toEqual({
            ok: false,
            command: 'maximize',
            error: {
                code: 'ambiguous_window',
                message: 'multiple windows match "Docs" in Dia',
                candidates: [
                    {
                        kind: 'window',
                        name: 'Dia',
                        bundle_id: 'company.thebrowser.Browser',
                        pid: 101,
                        window_id: 1001,
                        window_index: 0,
                        title: 'Docs - One',
                        minimized: false,
                    },
                    {
                        kind: 'window',
                        name: 'Dia',
                        bundle_id: 'company.thebrowser.Browser',
                        pid: 101,
                        window_id: 1002,
                        window_index: 1,
                        title: 'Docs - Two',
                        minimized: false,
                    },
                ],
            },
        });
        expect(result.actions).toEqual([]);
    });

    test('--window-index selects by current AX window order', () => {
        const testCase = createCase([dia()]);
        const result = runWinmax(testCase, [
            'maximize',
            '--app',
            'Dia',
            '--window-index',
            '1',
        ]);

        expect(result.status).toBe(0);
        expect(result.actions).toEqual([
            {
                action: 'set_frame',
                pid: 101,
                window_id: 1002,
                window_index: 1,
                title: 'Settings',
                frame: maximizable,
            },
        ]);
    });

    test('restore by --window-id survives title and index changes', () => {
        const testCase = createCase([dia()]);
        const originalFrame: Rect = [10, 20, 400, 300];

        const maximize = runWinmax(testCase, ['maximize', '--window-id', '1001']);
        expect(maximize.status).toBe(0);

        writeFileSync(
            testCase.fixture,
            JSON.stringify({
                applications: [
                    dia({
                        windows: [
                            window(1002, 'Settings', [50, 60, 500, 400]),
                            window(1001, 'Renamed Window', maximizable),
                        ],
                    }),
                ],
            }),
        );
        clearActions(testCase);

        const restore = runWinmax(testCase, ['restore', '--window-id', '1001']);
        expect(restore.status).toBe(0);
        expect(restore.actions).toEqual([
            {
                action: 'set_frame',
                pid: 101,
                window_id: 1001,
                window_index: 1,
                title: 'Renamed Window',
                frame: originalFrame,
            },
        ]);
    });
});

describe('--all-windows', () => {
    test('maximizes every window of the named application', () => {
        const testCase = createCase([ghostty(), dia()]);
        const result = runWinmax(testCase, ['maximize', '--app', 'Dia', '-a']);

        expect(result.status).toBe(0);
        expect(result.actions.map((action) => [action.pid, action.window_id])).toEqual([
            [101, 1001],
            [101, 1002],
        ]);
    });

    test('defaults to every window of the frontmost application', () => {
        const testCase = createCase([ghostty(), dia()]);
        const result = runWinmax(testCase, ['maximize', '--all-windows']);

        expect(result.status).toBe(0);
        expect(result.actions.map((action) => [action.pid, action.window_id])).toEqual([
            [101, 1001],
            [101, 1002],
        ]);
    });

    test('restores every window of the named application', () => {
        const testCase = createCase([dia()]);
        expect(runWinmax(testCase, ['maximize', '--app', 'Dia', '--all-windows']).status).toBe(0);
        clearActions(testCase);

        const result = runWinmax(testCase, ['restore', '--app', 'Dia', '-a']);
        expect(result.status).toBe(0);
        expect(result.actions.map((action) => action.frame)).toEqual([
            [10, 20, 400, 300],
            [50, 60, 500, 400],
        ]);
    });

    test('toggles every window independently', () => {
        const testCase = createCase([dia()]);
        expect(runWinmax(testCase, ['maximize', '--app', 'Dia', '-a']).status).toBe(0);

        writeFileSync(
            testCase.fixture,
            JSON.stringify({
                applications: [
                    dia({
                        windows: [
                            window(1001, 'GitHub', maximizable),
                            window(1002, 'Settings', [50, 60, 500, 400]),
                        ],
                    }),
                ],
            }),
        );
        clearActions(testCase);

        const result = runWinmax(testCase, ['toggle', '--app', 'Dia', '--all-windows']);
        expect(result.status).toBe(0);
        expect(result.actions).toEqual([
            {
                action: 'set_frame',
                pid: 101,
                window_id: 1001,
                window_index: 0,
                title: 'GitHub',
                frame: [10, 20, 400, 300],
            },
            {
                action: 'set_frame',
                pid: 101,
                window_id: 1002,
                window_index: 1,
                title: 'Settings',
                frame: maximizable,
            },
        ]);
    });

    test('operates on all matching windows when combined with --window-title', () => {
        const testCase = createCase([
            dia({
                windows: [
                    window(1001, 'Docs - One'),
                    window(1002, 'Docs - Two'),
                    window(1003, 'Other'),
                ],
            }),
        ]);
        const result = runWinmax(testCase, [
            'maximize',
            '--app',
            'Dia',
            '-a',
            '--window-title',
            'Docs',
        ]);

        expect(result.status).toBe(0);
        expect(result.actions.map((action) => action.window_id)).toEqual([1001, 1002]);
    });
});

describe('--json and --dry-run', () => {
    test('--dry-run --json reports planned changes without side effects', () => {
        const testCase = createCase([dia()]);
        const result = runWinmax(testCase, [
            'maximize',
            '--app',
            'Dia',
            '--window-title',
            'Settings',
            '--dry-run',
            '--json',
        ]);

        expect(result.status).toBe(0);
        expect(result.actions).toEqual([]);
        expect(readdirSync(testCase.storage)).toEqual([]);
        expect(JSON.parse(result.stdout)).toEqual({
            ok: true,
            command: 'maximize',
            dry_run: true,
            results: [
                {
                    window: {
                        window_id: 1002,
                        app: 'Dia',
                        bundle_id: 'company.thebrowser.Browser',
                        pid: 101,
                        window_index: 1,
                        title: 'Settings',
                        minimized: false,
                    },
                    action: 'maximize',
                    from: { x: 50, y: 60, width: 500, height: 400 },
                    to: { x: 0, y: 25, width: 1440, height: 875 },
                },
            ],
        });
    });

    test('--json reports applied changes', () => {
        const testCase = createCase([dia()]);
        const result = runWinmax(testCase, ['maximize', '--app', 'Dia', '--json']);

        expect(result.status).toBe(0);
        expect(result.actions).toHaveLength(1);
        expect(JSON.parse(result.stdout)).toMatchObject({
            ok: true,
            command: 'maximize',
            dry_run: false,
            results: [{ action: 'maximize', window: { window_id: 1001 } }],
        });
    });

    test('--dry-run reports skipped windows', () => {
        const testCase = createCase([
            dia({ windows: [window(1001, 'GitHub', maximizable)] }),
        ]);
        const result = runWinmax(testCase, ['maximize', '--app', 'Dia', '--dry-run', '--json']);

        expect(result.status).toBe(0);
        expect(JSON.parse(result.stdout).results[0]).toMatchObject({
            action: 'none',
            reason: 'already maximized',
        });
    });
});

describe('option validation', () => {
    test('rejects conflicting selectors', () => {
        const testCase = createCase([dia()]);

        const selectors = runWinmax(testCase, [
            'maximize',
            '--app',
            'Dia',
            '--window-index',
            '0',
            '--window-title',
            'GitHub',
        ]);
        expect(selectors.status).toBe(64);
        expect(selectors.stderr).toContain('cannot combine');

        const allAndIndex = runWinmax(testCase, [
            'maximize',
            '--app',
            'Dia',
            '-a',
            '--window-index',
            '0',
        ]);
        expect(allAndIndex.status).toBe(64);

        const searchAndAll = runWinmax(testCase, ['maximize', '--search', '--all-windows']);
        expect(searchAndAll.status).toBe(64);

        const appAndPID = runWinmax(testCase, [
            'maximize',
            '--app',
            'Dia',
            '--app-pid',
            '101',
        ]);
        expect(appAndPID.status).toBe(64);
    });

    test('rejects invalid window indexes and ids', () => {
        const testCase = createCase([dia()]);

        const negative = runWinmax(testCase, [
            'maximize',
            '--app',
            'Dia',
            '--window-index',
            '-1',
        ]);
        expect(negative.status).toBe(64);
        expect(negative.stderr).toContain('non-negative integer');

        const nonNumeric = runWinmax(testCase, [
            'maximize',
            '--app',
            'Dia',
            '--window-index',
            'abc',
        ]);
        expect(nonNumeric.status).toBe(64);
        expect(nonNumeric.stderr).toContain('non-negative integer');

        const badWindowID = runWinmax(testCase, ['maximize', '--window-id', '0']);
        expect(badWindowID.status).toBe(64);
        expect(badWindowID.stderr).toContain('positive integer');
    });
});

describe('--search', () => {
    test('still selects a window through fzf', () => {
        const testCase = createCase([dia(), ghostty()]);
        const env = installFzf(testCase, '#!/bin/sh\nsed -n "2p"\n');

        const result = runWinmax(testCase, ['maximize', '--search'], env);

        expect(result.status).toBe(0);
        expect(result.actions).toEqual([
            {
                action: 'set_frame',
                pid: 101,
                window_id: 1002,
                window_index: 1,
                title: 'Settings',
                frame: maximizable,
            },
        ]);
    });

    test('runs fzf in the caller process group so it can use the terminal', () => {
        const testCase = createCase([dia(), ghostty()]);
        const pgidLog = join(testCase.root, 'pgid.txt');
        const env = installFzf(
            testCase,
            '#!/bin/sh\n' +
            'printf "%s %s\\n" "$(ps -o pgid= -p $$ | tr -d " ")" ' +
            '"$(ps -o pgid= -p $PPID | tr -d " ")" > "$WINMAX_TEST_FZF_PGID"\n' +
            'sed -n "2p"\n',
        );

        const result = runWinmax(testCase, ['maximize', '--search'], {
            ...env,
            WINMAX_TEST_FZF_PGID: pgidLog,
        });

        expect(result.status).toBe(0);
        const [childGroup, parentGroup] = readFileSync(pgidLog, 'utf8')
            .trim()
            .split(' ');
        expect(childGroup).toBe(parentGroup);
    });

    test('drains large fzf stderr without deadlocking', () => {
        const testCase = createCase([dia(), ghostty()]);
        const env = installFzf(
            testCase,
            '#!/bin/sh\nyes x | head -c 262144 >&2\nsed -n "2p"\n',
        );

        const result = runWinmax(testCase, ['maximize', '--search'], env, 10000);

        expect(result.status).toBe(0);
        expect(result.actions).toHaveLength(1);
    });

    test('handles fzf exiting before reading a large input list', () => {
        const windows = Array.from({ length: 2000 }, (_, index) =>
            window(1000 + index, `Window ${index} ${'x'.repeat(80)}`),
        );
        const testCase = createCase([dia({ windows })]);
        const env = installFzf(testCase, '#!/bin/sh\nexit 130\n');

        const result = runWinmax(testCase, ['maximize', '--search'], env, 10000);

        expect(result.status).toBe(0);
        expect(result.actions).toEqual([]);
    });
});

test('the production script type-checks without test flags', () => {
    const result = Bun.spawnSync(['swiftc', '-typecheck', SCRIPT], {
        stdout: 'pipe',
        stderr: 'pipe',
    });
    expect(result.stderr.toString()).toBe('');
    expect(result.exitCode).toBe(0);
});
