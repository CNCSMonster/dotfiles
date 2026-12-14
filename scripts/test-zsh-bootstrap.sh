#!/usr/bin/env bash
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_ALLOW_PROTOCOL=file
unset ZDOTDIR ZSH_CONFIG_HOME XDG_CONFIG_HOME
mkdir -p "$tmp/scripts" "$tmp/shells/zsh"
cp "$root/scripts/install-zsh-plugins.py" "$tmp/scripts/"
cp "$root/scripts/github-mirror-urls.sh" "$tmp/scripts/"
export GITHUB_MIRRORS=''
cd "$tmp"
git init -q fixture
echo true >fixture/zcomet.zsh
git -C fixture add zcomet.zsh
git -C fixture -c user.name=Test -c user.email=test@example.invalid commit -qm fixture
pin=$(git -C fixture rev-parse HEAD)
git config --global url."file://$tmp/fixture".insteadOf https://github.com/agkozak/zcomet.git
git config --global --add url."file://$tmp/fixture".insteadOf https://github.com/test/plugin.git
printf 'local pin=%s\n_dotfiles_zcomet_plugin load test/plugin@%s\n' "$pin" "$pin" >shells/zsh/config.zsh
python3 scripts/install-zsh-plugins.py
mv fixture unavailable
python3 scripts/install-zsh-plugins.py
echo preserve >.zcomet/repos/test/plugin/zcomet.zsh
if python3 scripts/install-zsh-plugins.py 2>/dev/null; then exit 1; fi
grep -qx preserve .zcomet/repos/test/plugin/zcomet.zsh
echo 'PASS: offline bootstrap, rerun and drift protection'
