(require 'package)
(setq package-enable-at-startup nil)
(setq package-archives '(("gnu" . "https://elpa.gnu.org/packages/")
                         ("org" . "https://orgmode.org/elpa/")
                         ("melpa" . "https://melpa.org/packages/")))
(package-initialize)

(unless (package-installed-p 'use-package)
  (package-refresh-contents)
  (package-install 'use-package))

;; (use-package night-owl-theme
;;   :ensure t
;;   :init (progn
;;           (load "night-owl-theme")))

(use-package catppuccin-theme
  :ensure t
  :init (progn
          (load "catppuccin-theme")))

(use-package find-file-in-project
  :ensure t
  :init (progn
          (require 'find-file-in-project)
          (setq ffip-prune-patterns `("*/cypress" ,@ffip-prune-patterns))
          (setq ffip-prune-patterns `("*/coverage-*" ,@ffip-prune-patterns))
          (setq ffip-prune-patterns `("*/dist" ,@ffip-prune-patterns))
          (setq ffip-prune-patterns `("*/coverage" ,@ffip-prune-patterns))
          (setq ffip-prune-patterns `("*/android" ,@ffip-prune-patterns))
          (setq ffip-prune-patterns `("*/ios" ,@ffip-prune-patterns))
          (setq ffip-prefer-ido-mode t)
          (global-set-key (kbd "M-t") 'find-file-in-project)))

(use-package magit
  :ensure t
  :init (progn
          (global-set-key (kbd "C-x g") 'magit-status)
          (global-set-key (kbd "C-x v") 'magit-log-buffer-file))
  :config
  ;; Commit message template support
  ;; Default template: "feat: " with branch name appended
  ;; Customize per-repo via .dir-locals.el:
  ;;   ((nil . ((magit-commit-template . "fix: %b"))))
  ;; Template placeholders:
  ;;   %b = branch name
  ;;   %c = cursor position (if not specified, cursor goes after the prefix)
  (defvar magit-commit-template "feat: %c %b"
    "Template for commit messages.
%b = current branch name
%c = cursor position (optional, defaults to end of prefix)")

  (defun magit-insert-commit-template ()
    "Insert commit message template with branch name."
    (when (and (bound-and-true-p magit-commit-template)
               (= (buffer-size) 0)  ; Only insert if buffer is empty
               (not (magit-anything-staged-p))  ; Not for amend
               (save-excursion
                 (goto-char (point-min))
                 (not (looking-at-p "^\\(pick\\|reword\\|edit\\|squash\\|fixup\\)"))))  ; Not during rebase
      (let* ((branch (or (magit-get-current-branch) ""))
             (template magit-commit-template)
             (has-cursor-marker (string-match-p "%c" template))
             (text (replace-regexp-in-string "%b" branch template)))
        (if has-cursor-marker
            (let ((cursor-pos (string-match "%c" text)))
              (setq text (replace-regexp-in-string "%c" "" text))
              (insert text)
              (goto-char (+ (point-min) cursor-pos)))
          (insert text)
          (goto-char (point-min))
          (end-of-line)))))

  (add-hook 'git-commit-setup-hook #'magit-insert-commit-template))

;; Dev

(use-package rjsx-mode
  :ensure t)

(use-package web-mode
  :ensure t)

(use-package yaml-mode
  :ensure t)

(use-package rainbow-mode
  :ensure t)

(use-package expand-region
  :bind ("C-=" . er/expand-region))

(use-package sql-indent
  :ensure t)

(use-package yaml-mode
  :mode "\\.ya?ml\\'"
  :hook (yaml-mode . highlight-indent-guides-mode))

(use-package highlight-indent-guides
  :hook (yaml-mode . highlight-indent-guides-mode)
  :config
  (setq highlight-indent-guides-method 'character))

(custom-set-faces
 '(highlight-indent-guides-character-face ((t (:foreground "#5e4f70" :slant normal)))))

;; #B899DE
;; #5e4f70

(use-package ob-mermaid
  :ensure t
  :config
  (setq ob-mermaid-cli-path "~/.nvm/versions/node/v20.18.0/bin/mmdc"))  ;; Adjust path as needed

(use-package ob-mermaid
  :ensure t
  :config
  (setq ob-mermaid-cli-path "~/.nvm/versions/node/v20.18.0/bin/mmdc")
  (setq org-babel-default-header-args:mermaid
        '((:results . "file")
          (:exports . "results")
          (:file-ext . "png")
          (:cmdline . "--backgroundColor transparent -t dark"))))

(setq org-confirm-babel-evaluate
      (lambda (lang body)
        (not (member lang '("mermaid" "plantuml" "dot")))))

(add-hook 'org-babel-after-execute-hook #'org-redisplay-inline-images)


(org-babel-do-load-languages
 'org-babel-load-languages
 '((mermaid . t)))
