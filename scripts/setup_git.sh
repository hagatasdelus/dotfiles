#!/bin/bash -xe

git config --global user.name HaGaTa_
git config --global user.email hagatasdelus@gmail.com
git config --global push.default current
git config --global pull.ff only
git config --global init.defaultBranch main
git config --global core.ignorecase false
git config --global color.ui true
git config --global init.defaultRefFormat reftable

GIT_WT_SCRIPT="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/git-wt.sh"
if [[ -x "$GIT_WT_SCRIPT" ]]; then
    bash $GIT_WT_SCRIPT
fi
