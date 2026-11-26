;;; yaml-indent-fold.el --- Indentation folding for YAML -*- lexical-binding: t; -*-

(require 'outline)

(defgroup yaml-indent-fold nil
  "Fold YAML by indentation using outline."
  :group 'tools)

(defcustom yaml-indent-fold-indent-offset nil
  "Indentation step used to compute outline levels for YAML.
When nil, fall back to `yaml-indent-offset' if available, otherwise 2."
  :type '(choice (const :tag "Use yaml-indent-offset or 2" nil)
                 (integer :tag "Indentation step"))
  :group 'yaml-indent-fold)

(defconst yaml-indent-fold--outline-regexp "^[[:space:]]*\\S-"
  "Regexp that marks any non-blank line as a foldable entry.")

(defvar-local yaml-indent-fold--prev-outline-regexp nil)
(defvar-local yaml-indent-fold--prev-outline-level nil)
(defvar-local yaml-indent-fold--outline-was-active nil)

(defun yaml-indent-fold--indent-offset ()
  "Return the indentation step to use for outline levels."
  (cond
   ((and (integerp yaml-indent-fold-indent-offset)
         (> yaml-indent-fold-indent-offset 0))
    yaml-indent-fold-indent-offset)
   ((boundp 'yaml-indent-offset)
    (max 1 yaml-indent-offset))
   (t 2)))

(defun yaml-indent-fold--outline-level ()
  "Compute outline level from indentation."
  (let* ((indent (current-indentation))
         (offset (yaml-indent-fold--indent-offset)))
    (1+ (/ indent offset))))

(defun yaml-indent-fold--subtree-hidden-p ()
  "Return non-nil when the current subtree is hidden."
  (save-excursion
    (outline-back-to-heading t)
    (outline-invisible-p (min (point-max) (1+ (line-end-position))))))

(defun yaml-indent-fold-toggle ()
  "Toggle folding of the subtree at point."
  (interactive)
  (outline-back-to-heading t)
  (if (yaml-indent-fold--subtree-hidden-p)
      (outline-show-subtree)
    (outline-hide-subtree)))

(defun yaml-indent-fold-hide-all ()
  "Hide all subtrees beyond the top level."
  (interactive)
  (outline-hide-sublevels 1))

(defun yaml-indent-fold-show-all ()
  "Show all folded content."
  (interactive)
  (outline-show-all))

(defvar yaml-indent-fold-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "<backtab>") #'yaml-indent-fold-toggle)
    (define-key map (kbd "C-c C-f") #'yaml-indent-fold-toggle)
    (define-key map (kbd "C-c C-h") #'yaml-indent-fold-hide-all)
    (define-key map (kbd "C-c C-a") #'yaml-indent-fold-show-all)
    map)
  "Keymap for `yaml-indent-fold-mode'.")

(define-minor-mode yaml-indent-fold-mode
  "Minor mode to fold YAML by indentation."
  :lighter " YFold"
  :keymap yaml-indent-fold-mode-map
  (if yaml-indent-fold-mode
      (progn
        (setq yaml-indent-fold--outline-was-active outline-minor-mode)
        (setq yaml-indent-fold--prev-outline-regexp
              (and (local-variable-p 'outline-regexp) outline-regexp))
        (setq yaml-indent-fold--prev-outline-level
              (and (local-variable-p 'outline-level) outline-level))
        (setq-local outline-regexp yaml-indent-fold--outline-regexp)
        (setq-local outline-level #'yaml-indent-fold--outline-level)
        (outline-minor-mode 1))
    (when (and (not yaml-indent-fold--outline-was-active) outline-minor-mode)
      (outline-minor-mode -1))
    (if yaml-indent-fold--prev-outline-regexp
        (setq-local outline-regexp yaml-indent-fold--prev-outline-regexp)
      (kill-local-variable 'outline-regexp))
    (if yaml-indent-fold--prev-outline-level
        (setq-local outline-level yaml-indent-fold--prev-outline-level)
      (kill-local-variable 'outline-level))))

(with-eval-after-load 'yaml-mode
  (add-hook 'yaml-mode-hook #'yaml-indent-fold-mode))

(provide 'yaml-indent-fold)
