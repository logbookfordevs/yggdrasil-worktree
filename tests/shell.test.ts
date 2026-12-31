import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { resolveShell } from '../src/lib/shell.js';

describe('sub-shell selection', () => {
    let bin: string;

    beforeEach(() => {
        bin = mkdtempSync(join(tmpdir(), 'yggtree-shell-test-'));
        vi.stubEnv('PATH', bin);
    });

    afterEach(() => {
        vi.unstubAllEnvs();
        rmSync(bin, { recursive: true, force: true });
    });

    function install(...names: string[]) {
        for (const name of names) {
            writeFileSync(join(bin, name), '#!/bin/sh\n', { mode: 0o755 });
        }
    }

    it('uses the configured shell when it exists', async () => {
        install('fish', 'bash', 'sh');
        expect(await resolveShell(join(bin, 'fish'), 'linux')).toBe(join(bin, 'fish'));
    });

    it('falls back to bash on Linux when SHELL is unset', async () => {
        install('zsh', 'bash', 'sh');
        expect(await resolveShell(undefined, 'linux')).toBe('bash');
    });

    it('falls back to sh when bash is missing', async () => {
        install('sh');
        expect(await resolveShell(undefined, 'linux')).toBe('sh');
    });

    it('ignores a configured shell that is not installed', async () => {
        install('bash');
        expect(await resolveShell('/missing/zsh', 'linux')).toBe('bash');
    });

    it('prefers zsh on macOS when SHELL is unset', async () => {
        install('zsh', 'bash');
        expect(await resolveShell(undefined, 'darwin')).toBe('zsh');
    });

    it('reports when no shell is available', async () => {
        expect(await resolveShell(undefined, 'linux')).toBeUndefined();
    });
});
