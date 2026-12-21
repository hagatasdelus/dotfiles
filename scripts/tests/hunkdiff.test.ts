import { afterEach, beforeEach, describe, expect, test } from 'bun:test';
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const SCRIPT = join(import.meta.dir, '..', 'hunkdiff.sh');

let root: string;
let bin: string;
let log: string;

function installFake(name: string, body: string): void {
    const path = join(bin, name);
    writeFileSync(path, `#!/bin/sh\n${body}\n`);
    chmodSync(path, 0o755);
}

beforeEach(() => {
    root = mkdtempSync(join(tmpdir(), 'hunkdiff-test-'));
    bin = join(root, 'bin');
    log = join(root, 'log');
    mkdirSync(bin);
    mkdirSync(log);
    installFake(
        'bunx',
        [
            'printf "%s\\n" "$*" >> "$TEST_LOG/bunx.log"',
            'printf "%s\\n" "${HUNK_BIN_PATH:-}" >> "$TEST_LOG/bunx.env"',
        ].join('\n'),
    );
    installFake(
        'fzf',
        [
            'printf "%s\\n" "$@" > "$TEST_LOG/fzf.args"',
            'cat > "$TEST_LOG/fzf.stdin"',
            'if [ "${FAKE_FZF_STATUS:-0}" -ne 0 ]; then exit "$FAKE_FZF_STATUS"; fi',
            'printf "%s\\n" "${FAKE_FZF_OUTPUT:-}"',
        ].join('\n'),
    );
    installFake(
        'delta',
        [
            'printf "%s\\n" "$*" > "$TEST_LOG/delta.args"',
            'cat > "$TEST_LOG/delta.stdin"',
            'printf "DELTA_OUTPUT\\n"',
        ].join('\n'),
    );
});

afterEach(() => {
    rmSync(root, { recursive: true, force: true });
});

function runWrapper(args: string[], env: Record<string, string> = {}) {
    const merged: Record<string, string> = {
        ...(process.env as Record<string, string>),
        PATH: `${bin}:${process.env.PATH ?? ''}`,
        TEST_LOG: log,
        ...env,
    };
    if (!('HUNK_BIN_PATH' in env)) {
        delete merged.HUNK_BIN_PATH;
    }
    return Bun.spawnSync([SCRIPT, ...args], {
        cwd: root,
        env: merged,
        stdout: 'pipe',
        stderr: 'pipe',
    });
}

function readLog(name: string): string {
    try {
        return readFileSync(join(log, name), 'utf8').trim();
    } catch {
        return '';
    }
}

function git(args: string[]): string {
    const result = Bun.spawnSync(
        ['git', '-c', 'user.name=Test', '-c', 'user.email=test@example.com', ...args],
        { cwd: root, stdout: 'pipe', stderr: 'pipe' },
    );
    if (result.exitCode !== 0) {
        throw new Error(result.stderr.toString());
    }
    return result.stdout.toString().trim();
}

function initRepo(): void {
    git(['init', '-q']);
}

function commit(message: string, content: string): string {
    writeFileSync(join(root, 'a.txt'), content);
    git(['add', 'a.txt']);
    git(['commit', '-qm', message]);
    return git(['rev-parse', '--short', 'HEAD']);
}

describe('hunkdiff.sh as HUNK_BIN_PATH', () => {
    test('delegates non-show commands to bunx hunkdiff unchanged', () => {
        const result = runWrapper(['diff', '--staged']);

        expect(result.exitCode).toBe(0);
        expect(readLog('bunx.log')).toBe('hunkdiff diff --staged');
        expect(readLog('fzf.args')).toBe('');
    });

    test('delegates show without -p unchanged', () => {
        const result = runWrapper(['show', 'HEAD', '--mode', 'unified']);

        expect(result.exitCode).toBe(0);
        expect(readLog('bunx.log')).toBe('hunkdiff show HEAD --mode unified');
        expect(readLog('fzf.args')).toBe('');
    });

    test('does not treat -p after -- as the picker flag', () => {
        const result = runWrapper(['show', '--', '-p']);

        expect(result.exitCode).toBe(0);
        expect(readLog('bunx.log')).toBe('hunkdiff show -- -p');
        expect(readLog('fzf.args')).toBe('');
    });

    test('clears HUNK_BIN_PATH before delegating to avoid recursion', () => {
        const result = runWrapper(['show', 'HEAD'], { HUNK_BIN_PATH: SCRIPT });

        expect(result.exitCode).toBe(0);
        expect(readLog('bunx.log')).toBe('hunkdiff show HEAD');
        expect(readLog('bunx.env')).toBe('');
    });
});

describe('hunkdiff.sh show -p', () => {
    test('selects a commit with fzf and opens it', () => {
        initRepo();
        const older = commit('first commit', 'one\n');
        const newer = commit('second commit', 'two\n');

        const result = runWrapper(['show', '-p'], { FAKE_FZF_OUTPUT: `${older} first commit` });

        expect(result.exitCode).toBe(0);
        const fzfArgs = readLog('fzf.args').split('\n');
        expect(fzfArgs).toContain('--ansi');
        expect(fzfArgs).toContain('--preview');
        expect(fzfArgs[fzfArgs.indexOf('--preview') + 1]).toBe(`${SCRIPT} --preview {1}`);
        expect(fzfArgs[fzfArgs.indexOf('--preview-window') + 1]).toBe('right,70%,wrap');
        expect(readLog('fzf.stdin')).toBe(`${newer} second commit\n${older} first commit`);
        expect(readLog('bunx.log')).toBe(`hunkdiff show ${older}`);
    });

    test('forwards show options and pathspec to the final invocation', () => {
        initRepo();
        const hash = commit('first commit', 'one\n');

        const result = runWrapper(['show', '--mode', 'unified', '--pick', '--', 'a.txt'], {
            FAKE_FZF_OUTPUT: `${hash} first commit`,
        });

        expect(result.exitCode).toBe(0);
        expect(readLog('bunx.log')).toBe(`hunkdiff show ${hash} --mode unified -- a.txt`);
    });

    test('supports --pick as a direct wrapper shorthand', () => {
        initRepo();
        const hash = commit('first commit', 'one\n');

        const result = runWrapper(['--pick'], { FAKE_FZF_OUTPUT: `${hash} first commit` });

        expect(result.exitCode).toBe(0);
        expect(readLog('bunx.log')).toBe(`hunkdiff show ${hash}`);
    });

    test('fails without opening fzf outside a git repository', () => {
        const result = runWrapper(['show', '-p'], { FAKE_FZF_OUTPUT: 'abc123 subject' });

        expect(result.exitCode).not.toBe(0);
        expect(readLog('fzf.args')).toBe('');
        expect(readLog('bunx.log')).toBe('');
    });

    test('returns the fzf status without opening a commit when selection is cancelled', () => {
        initRepo();
        commit('first commit', 'one\n');

        const result = runWrapper(['show', '-p'], { FAKE_FZF_STATUS: '130' });

        expect(result.exitCode).toBe(130);
        expect(readLog('bunx.log')).toBe('');
    });

    test('fails without opening a commit when fzf selects nothing', () => {
        initRepo();
        commit('first commit', 'one\n');

        const result = runWrapper(['show', '-p'], { FAKE_FZF_OUTPUT: '' });

        expect(result.exitCode).not.toBe(0);
        expect(readLog('bunx.log')).toBe('');
    });
});

describe('hunkdiff.sh --preview', () => {
    test('renders the colored commit header and stat, then pipes a colored patch to delta', () => {
        initRepo();
        commit('base commit', 'one\ntwo\n');
        const hash = commit('subject\n\nbody text\n', 'one\nthree\nfour\n');
        const fullHash = git(['rev-parse', 'HEAD']);
        const branch = git(['rev-parse', '--abbrev-ref', 'HEAD']);
        git(['update-ref', `refs/remotes/origin/${branch}`, 'HEAD']);

        const result = runWrapper(['--preview', hash]);

        expect(result.exitCode).toBe(0);
        const stdout = result.stdout.toString();
        const plain = stdout.replace(/\u001b\[[0-9;]*m/g, '');
        expect(plain).toContain(`commit ${fullHash} (HEAD -> ${branch}, origin/${branch})`);
        expect(plain).toMatch(/^Date: /m);
        expect(plain).toContain('    subject');
        expect(plain).toContain('    body text\n---');
        expect(plain).toContain(' a.txt | ');
        expect(plain).toContain('DELTA_OUTPUT');
        expect(stdout).toContain(`\u001b[33mcommit ${fullHash}\u001b[m`);
        expect(stdout).toContain('\u001b[1;36mHEAD\u001b[m');
        expect(stdout).toContain(`\u001b[1;32m${branch}\u001b[m`);
        expect(stdout).toContain(`\u001b[1;31morigin/${branch}\u001b[m`);
        expect(stdout).toMatch(/\u001b\[32m\+/);
        expect(stdout).toMatch(/\u001b\[31m-/);
        expect(readLog('delta.args')).toBe('--dark --paging=never');
        expect(readLog('delta.stdin')).toContain('diff --git');
        expect(readLog('delta.stdin')).toContain('\u001b[');
        expect(readLog('bunx.log')).toBe('');
    });
});
