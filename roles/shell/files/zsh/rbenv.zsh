# brew.zsh's `brew shellenv` puts /opt/homebrew/bin ahead of rbenv's shims, and
# `rbenv init` won't re-prepend shims already on PATH, so Homebrew's ruby wins over
# .ruby-version. Force the shims first (loads after brew.zsh, alphabetically).
path=("$HOME/.rbenv/shims" ${path:#$HOME/.rbenv/shims})
