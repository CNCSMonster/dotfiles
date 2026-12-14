#!/usr/bin/env python3
"""Build the pinned upstream release on macOS (no upstream Darwin binary)."""
import hashlib
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root / 'vendor/tool-installer'))
from tool_installer.vendor import tomli

tag = os.environ['TOOL_INSTALLER_VERSION']
if sys.platform != 'darwin' or not re.fullmatch(r'v\d+\.\d+\.\d+', tag):
    sys.exit('Expected macOS and a pinned btop release tag')
digest = '67e07c21b770a6d884c5e50ba1d2cfc90732ea57459367d8732ec7ecbeb3be5f'
manifest = tomli.loads((root / 'manifest.toml').read_text(encoding='utf-8'))
pattern = manifest['btop']['linux']['version_probe']['regex']


def version(path):
    output = subprocess.check_output([str(path), '--version'], timeout=15)
    match = re.match(pattern, output.decode(errors='replace'))
    if not match:
        sys.exit('Unrecognized btop executable; refusing to replace it')
    return 'v' + match['version']


target = Path.home() / '.local/bin/btop'
target.parent.mkdir(parents=True, exist_ok=True)
if target.is_symlink():
    sys.exit('Refusing to replace a btop symlink')
if target.exists() and version(target) == tag and os.getenv('TOOL_INSTALLER_FORCE') != 'true':
    sys.exit(0)
with tempfile.TemporaryDirectory(dir=target.parent) as tmp:
    archive = Path(tmp) / 'source.tar.gz'
    url = 'https://codeload.github.com/aristocratos/btop/tar.gz/refs/tags/' + tag
    subprocess.run(['curl', '-fsSL', '--retry', '1', '--connect-timeout', '15',
                    '--max-time', '120', '-o', archive, url], check=True)
    if hashlib.sha256(archive.read_bytes()).hexdigest() != digest:
        sys.exit('btop source SHA256 mismatch')
    subprocess.run(['tar', '-xzf', archive, '-C', tmp], check=True)
    source = Path(tmp) / ('btop-' + tag[1:])
    subprocess.run(['make', '-j4', 'CXX=clang++'], cwd=source, check=True)
    binary = source / 'bin/btop'
    if version(binary) != tag:
        sys.exit('Unexpected btop build version')
    binary.replace(target)
