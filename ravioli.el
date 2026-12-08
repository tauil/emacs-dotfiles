;;; -*- lexical-binding: t -*-
;; Homebrew GCC passes an invalid -mmacosx-version-min (18.0) to clang on recent
;; macOS, which breaks native compilation ("error invoking gcc driver").
;; Passing an explicit, valid version stops the driver from adding its own.
(when (and (eq system-type 'darwin) (featurep 'native-compile))
  (setq native-comp-driver-options '("-Wl,-w" "-mmacosx-version-min=15.0")))

(add-to-list 'load-path "~/Projects/personal/emacs-dotfiles/")

(load "defaults")
(load "keybindings")
(load "visuals")
(load "custom")
(load "auto-mode-list")
(load "packages")
(load "tsx-setup")

(custom-set-variables
 ;; custom-set-variables was added by Custom.
 ;; If you edit it by hand, you could mess it up, so be careful.
 ;; Your init file should contain only one such instance.
 ;; If there is more than one, they won't work right.
 '(custom-safe-themes
   '("79d50c17bfc14337cf30c1e5efde31c3dc68d65aa1e33b77b05444c176e4c33d"
     "75fb82e748f32de807b3f9e8c72de801fdaeeb73c791f405d8f73711d0710856" default))
 '(package-selected-packages
   '(astro-ts-mode catppuccin-theme chatgpt-shell company-quickhelp copilot copilot-chat dap-mode deadgrep expand-region
                   fill-column-indicator find-file-in-project go-mode graphql-mode hideshow-org highlight-indent-guides
                   json-navigator kotlin-mode llm lsp-mode magit magit-circleci markdown-mode mermaid-mode
                   night-owl-theme ob-mermaid php-mode plz plz-media-type prettier prettier-js rainbow-delimiters
                   rainbow-mode restclient rjsx-mode rust-mode sql-indent swift-mode terraform-mode tide toml-mode try
                   use-package vue-mode web-mode yaml-mode)))

(custom-set-faces
 ;; custom-set-faces was added by Custom.
 ;; If you edit it by hand, you could mess it up, so be careful.
 ;; Your init file should contain only one such instance.
 ;; If there is more than one, they won't work right.
 )
