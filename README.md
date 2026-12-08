## About

Those are my dotfiles for emacs. Feel free to copy and use! Every `.el` file starts with a `lexical-binding` line.[^lexical]

### Symlink to load it

Clone to `~/Projects/personal/emacs-dotfiles` (the path `ravioli.el` loads from), then:

```
.emacs -> Projects/personal/emacs-dotfiles/ravioli.el
```

### Dependencies (fresh Mac)

```sh
xcode-select --install                # git, clang, linker
brew install gcc libgccjit ripgrep    # native compilation, deadgrep
brew install fnm && fnm install 20    # Node 18+ for tide, prettier, copilot
fnm default 20                        # Emacs uses fnm's default version
npm i -g @mermaid-js/mermaid-cli      # mmdc for ob-mermaid
```

Then, once inside Emacs:

```
M-x package-install-selected-packages
M-x copilot-install-server
M-x copilot-login
```

---

[^lexical]: **Why every file starts with `;;; -*- lexical-binding: t -*-`.**
    It makes Emacs evaluate the file with *lexical* scoping instead of the old
    *dynamic* scoping. With dynamic scoping (the historical default), a function
    can see the local variables of whoever called it, which is surprising and
    causes subtle bugs. Lexical scoping works like most modern languages: a
    variable is visible only in the code where it is defined. It also makes
    closures work properly and lets the byte-compiler warn about unused variables
    and produce faster code. Recent Emacs versions warn about files that lack this
    line, and lexical scoping is set to become the default. It must be on the
    file's first line to take effect.
