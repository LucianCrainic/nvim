#!/bin/sh
set -eu

mode=${1:-all}
case "$mode" in
  all|plugins|parsers|tools) ;;
  *) printf 'Usage: %s [all|plugins|parsers|tools]\n' "$0" >&2; exit 2 ;;
esac

config=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)
active=$(nvim --clean --headless -i NONE '+lua io.write(vim.fn.stdpath("config"))' '+qa!')
if ! [ "$active" -ef "$config" ]; then
  printf 'The active Neovim config is %s. Set XDG_CONFIG_HOME and NVIM_APPNAME to select %s.\n' "$active" "$config" >&2
  exit 1
fi

export NVIM_IDE_BOOTSTRAP_MODE=$mode
export NVIM_IDE_BOOTSTRAP_SCRIPT="$config/scripts/bootstrap.lua"
if [ "$mode" = all ] || [ "$mode" = plugins ]; then
  nvim --headless -i NONE '+Lazy! restore' '+qa!'
fi
nvim --headless -i NONE '+lua dofile(vim.env.NVIM_IDE_BOOTSTRAP_SCRIPT)' '+qa!'
