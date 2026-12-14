"""Check dev entry points without launching interactive tools or installing anything."""
from pathlib import Path
import os
import re
import shutil
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root / 'vendor/tool-installer'))
from tool_installer.vendor import tomli

tools = tomli.loads((root / 'tools.toml').read_text(encoding='utf-8'))
commands = {
    'system-packages': 'git python3 curl fzf tree zsh', 'fonts': '',
    'rustup-install': 'rustup', 'rust': 'rustc cargo', 'wild-linker': 'wild',
    'fd-find': 'fd', 'gen-mdbook-summary': 'gms', 'tree-sitter-cli': 'tree-sitter',
    'parallel-disk-usage': 'pdu', 'ripgrep': 'rg', 'neovim': 'nvim', 'helix': 'hx',
    'mise-install': 'go node npm pnpm yazi ya zig gopls cf',
    'typescript-lsp': 'typescript-language-server', 'pyright': 'pyright-langserver',
    'yaml-lsp': 'yaml-language-server', 'bash-lsp': 'bash-language-server',
    'lua-lsp': 'lua-language-server', 'pi-coding-agent': 'pi', 'qwen-code': 'qwen',
    'xdotter': 'xd',
}
probes = {name: '--version' for name in 'git python3 rustc cargo mise node hx gh lua-language-server marksman zls zola typst'.split()}
probes.update(go='version', zig='version', btop='--version')


def problem(name, key):
    if not shutil.which(name):
        return 'not on PATH'
    if name in probes:
        try:
            result = subprocess.run([name, probes[name]], timeout=15, check=True,
                           stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                           stderr=subprocess.DEVNULL)
            if name == 'btop':
                manifest = tomli.loads((root / 'manifest.toml').read_text(encoding='utf-8'))
                match = re.match(manifest['btop']['linux']['version_probe']['regex'],
                                 result.stdout.decode(errors='replace'))
                if not match or 'v' + match['version'] != key.split('@')[1]:
                    return 'expected ' + key
        except (OSError, subprocess.SubprocessError):
            return 'version probe failed'


failed = warned = checked = 0
for group in tools['dev']['depends']:
    for key, spec in tools[group].items():
        tool = key.split('@')[0]
        if tool == 'depends':
            continue
        optional = isinstance(spec, dict) and spec.get('allow_fail')
        for name in commands.get(tool, tool).split():
            checked += 1
            reason = problem(name, key)
            if not reason:
                continue
            if optional and os.getenv('TOOL_INSTALLER_STRICT') != '1':
                warned += 1
                print('WARN', name, reason)
            else:
                failed += 1
                print('FAIL', name, reason)
print(f'checked={checked} failed={failed} warnings={warned}')
sys.exit(int(bool(failed)))
