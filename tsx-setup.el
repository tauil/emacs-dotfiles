;;; -*- lexical-binding: t -*-
(use-package flycheck
  :ensure t
  :config
  (add-hook 'typescript-mode-hook 'flycheck-mode))

;; ;; Point to the eslint in node_modules
;; (defun my/use-eslint-from-node-modules ()
;;   (let* ((root (locate-dominating-file
;;                 (or (buffer-file-name) default-directory)
;;                 "node_modules"))
;;          (eslint (and root
;;                       (expand-file-name "node_modules/.bin/eslint"
;;                                         root))))
;;     (when (and eslint (file-executable-p eslint))
;;       (setq-local flycheck-javascript-eslint-executable eslint))))

;; (add-hook 'flycheck-mode-hook #'my/use-eslint-from-node-modules)

(defun setup-tide-mode ()
  (interactive)
  (tide-setup)
  (flycheck-mode +1)
  (setq flycheck-check-syntax-automatically '(save mode-enabled))
  (eldoc-mode +1)
  (tide-hl-identifier-mode +1)
  (company-mode +1))

(use-package company
  :ensure t
  :config
  ;; invert the navigation direction if the the completion popup-isearch-match
  ;; is displayed on top (happens near the bottom of windows)
  (setq company-tooltip-flip-when-above t
        ;;company-show-numbers t
        company-tooltip-align-annotations t
        company-minimun-prefix-lengh 1
        company-idel-delay 0.0)
  (global-company-mode))

(use-package company-quickhelp
  :ensure t
  :init
  (company-quickhelp-mode 1)
  (use-package pos-tip
    :ensure t))

(use-package web-mode
  :ensure t
  :mode (("\\.html?\\'" . web-mode)
         ("\\.tsx\\'" . web-mode)
         ("\\.jsx\\'" . web-mode))
  :config
  (setq web-mode-markup-indent-offset 2
        web-mode-css-indent-offset 2
        web-mode-code-indent-offset 2
        web-mode-block-padding 2
        web-mode-comment-style 2

        web-mode-enable-css-colorization t
        web-mode-enable-auto-pairing t
        web-mode-enable-comment-keywords t
        web-mode-enable-current-element-highlight t
        web-mode-enable-auto-indentation nil
        )
  (add-hook 'web-mode-hook
            (lambda ()
              (when (string-equal "tsx" (file-name-extension buffer-file-name))
                (hs-minor-mode 1)
                (setup-tide-mode))))
  )
  ;; enable typescript-tslint checker
  ;; Testing out to check the speed:
  ;; (flycheck-add-mode 'typescript-tslint 'web-mode))

(use-package typescript-mode
  :ensure t
  :config
  (setq typescript-indent-level 2)
  (add-hook 'typescript-mode (lambda ()
                               (hs-minor-mode 1)
                               (subword-mode 1))))

(use-package tide
  :init
  :ensure t
  :after (typescript-mode company flycheck)
  :hook ((typescript-mode . tide-setup)
         (typescript-mode . tide-hl-identifier-mode)))

(use-package css-mode
  :config
(setq css-indent-offset 2))

;; Find node: fnm's default version first, then nvm, then Homebrew.
;; Emacs.app started from the Dock doesn't inherit the shell PATH, so the
;; directory must be added to both `exec-path' (Emacs) and PATH (subprocesses).
(defun get-node-bin-dir ()
  "Return the directory containing the node executable, or nil."
  (let ((nvm-sh (expand-file-name "~/.nvm/nvm.sh")))
    (seq-find
     (lambda (dir) (and dir (file-executable-p (expand-file-name "node" dir))))
     (list
      (expand-file-name "~/.local/share/fnm/aliases/default/bin")
      (expand-file-name "~/Library/Application Support/fnm/aliases/default/bin")
      (expand-file-name "~/.fnm/aliases/default/bin")
      (when (file-exists-p nvm-sh)
        (expand-file-name
         (format "~/.nvm/versions/node/%s/bin"
                 (string-trim
                  (shell-command-to-string
                   (format "bash -c 'source %s && nvm current'" nvm-sh))))))
      "/opt/homebrew/bin"
      "/usr/local/bin"))))

(defun get-node-path ()
  "Return the node executable path, or nil if node isn't installed."
  (let ((dir (get-node-bin-dir)))
    (when dir (expand-file-name "node" dir))))

(let ((node-bin (get-node-bin-dir)))
  (if (not node-bin)
      (display-warning 'node "node not found: install it with fnm (see README)")
    (setq tide-node-executable (expand-file-name "node" node-bin))
    ;; Prepend so this node wins over any other install (e.g. for git hooks in magit)
    (add-to-list 'exec-path node-bin)
    (setenv "PATH" (concat node-bin ":" (getenv "PATH")))))

;; mmdc (mermaid-cli) is installed globally into the active node's bin dir
(let ((mmdc (executable-find "mmdc")))
  (when mmdc (setq ob-mermaid-cli-path mmdc)))

(use-package prettier
  :ensure t
  :hook ((rjsx-mode . prettier-mode)
         (typescript-mode . prettier-mode)
         (web-mode . prettier-mode)))

(use-package lsp-mode
  :ensure t
  :commands (lsp lsp-deferred)
  :init (setq lsp-keymap-prefix "C-c l")
  :config (lsp-enable-which-key-integration t))

;; Loads copilot
(let ((node (get-node-path)))
  (when node (setq copilot-node-executable node)))
(load "copilot")
