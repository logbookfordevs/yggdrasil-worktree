import path from 'path';
import fs from 'fs-extra';
import { constants as fsConstants } from 'fs';

export async function commandExists(command: string): Promise<boolean> {
    if (!command) return false;

    const isWindows = process.platform === 'win32';
    const pathEntries = (process.env.PATH || '')
        .split(path.delimiter)
        .filter(Boolean);

    const extensions = isWindows
        ? (process.env.PATHEXT || '.EXE;.CMD;.BAT')
            .split(';')
            .map(ext => ext.toLowerCase())
        : [''];

    const hasPathSeparator = command.includes('/') || command.includes('\\');
    const candidates = hasPathSeparator
        ? [command]
        : pathEntries.flatMap(dir => extensions.map(ext => path.join(dir, `${command}${ext}`)));

    const mode = isWindows ? fsConstants.F_OK : fsConstants.X_OK;

    for (const candidate of candidates) {
        try {
            await fs.access(candidate, mode);
            return true;
        } catch {
            // Continue scanning
        }
    }

    return false;
}

export async function resolveShell(
    configuredShell: string | undefined,
    platform: NodeJS.Platform = process.platform,
): Promise<string | undefined> {
    const fallbacks = platform === 'darwin' ? ['zsh', 'bash', 'sh'] : ['bash', 'sh'];

    for (const shell of [configuredShell, ...fallbacks]) {
        if (shell && await commandExists(shell)) return shell;
    }

    return undefined;
}
