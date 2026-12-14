"""Populate missing pinned checkouts during setup, never during shell startup."""
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

scripts = Path(__file__).resolve().parent
config = (scripts.parent / 'shells/zsh/config.zsh').read_text(encoding='utf-8')
home = Path.home()
manager = Path(os.getenv('ZSH_CONFIG_HOME') or
               Path(os.getenv('XDG_CONFIG_HOME') or home / '.config') / 'shells/zsh')
repos = Path(os.getenv('ZDOTDIR') or home) / '.zcomet/repos'
os.environ['GIT_TERMINAL_PROMPT'] = '0'


def git(directory, *args):
    return subprocess.check_output(['git', '-C', str(directory), *args],
                                   stderr=subprocess.DEVNULL, timeout=45, text=True).strip()


def install(repo, pin, target):
    url = 'https://github.com/' + repo
    if target.exists() or target.is_symlink():
        return ((target / '.git').is_dir() and git(target, 'rev-parse', 'HEAD') == pin
                and not git(target, 'status', '--porcelain', '--untracked-files=no')
                and git(target, 'config', '--get', 'remote.origin.url') in
                (url, url + '.git', 'git@github.com:' + repo + '.git'))
    target.parent.mkdir(parents=True, exist_ok=True)
    sources = subprocess.check_output([str(scripts / 'github-mirror-urls.sh'), url + '.git'],
                                      text=True).splitlines()
    for source in sources:
        with tempfile.TemporaryDirectory(dir=target.parent) as tmp:
            git(tmp, 'init', '-q')
            git(tmp, 'remote', 'add', 'origin', url + '.git')
            try:
                git(tmp, 'fetch', '--depth=1', '--no-tags', source, pin)
                git(tmp, 'checkout', '--detach', pin)
            except subprocess.SubprocessError:
                continue
            if target.exists() or target.is_symlink():
                return False
            Path(tmp).rename(target)
            return True
    return False


pin = re.search(r'^\s*local pin=([0-9a-f]{40})$', config, re.M)
plugins = re.findall(r'^_dotfiles_zcomet_plugin (?:load|fpath) ([\w.-]+/[\w.-]+)@([0-9a-f]{40})(?=\s|$)', config, re.M)
if not pin or not plugins or len(plugins) != config.count('\n_dotfiles_zcomet_plugin '):
    sys.exit('Invalid Zsh pins')
entries = [('agkozak/zcomet', pin[1], manager / '.zcomet')]
entries.extend((repo, sha, repos / repo) for repo, sha in plugins)
failed = []
for repo, sha, target in entries:
    try:
        if install(repo, sha, target):
            continue
    except (OSError, subprocess.SubprocessError):
        pass
    failed.append(repo)
if failed:
    sys.exit('Zsh: check existing checkout or retry ./setup.sh --post: ' + ', '.join(failed))
print('Zsh checkouts verified:', len(entries))
