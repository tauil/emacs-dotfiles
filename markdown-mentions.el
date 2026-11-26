;; markdown-mentions.el - Minor mode for @mention highlighting in markdown

;; Define a custom face for @mentions
;; Inherits from markdown-inline-code-face to match backtick styling
(defface markdown-mention-face
  '((t (:inherit markdown-inline-code-face)))
  "Face for @mentions in markdown mode."
  :group 'markdown-mentions)

;; Font-lock keyword pattern for @mentions
;; Matches @ followed by any non-whitespace characters
(defconst markdown-mentions-font-lock-keywords
  '(("@\\S-+" . 'markdown-mention-face))
  "Font-lock keywords for highlighting @mentions.")

;;;###autoload
(define-minor-mode markdown-mentions-mode
  "Minor mode for highlighting @mentions in markdown."
  :lighter " @"
  :group 'markdown-mentions
  (if markdown-mentions-mode
      (font-lock-add-keywords nil markdown-mentions-font-lock-keywords)
    (font-lock-remove-keywords nil markdown-mentions-font-lock-keywords))
  ;; Refresh font-lock
  (when font-lock-mode
    (font-lock-flush)
    (font-lock-ensure)))

;; Automatically enable in markdown-mode
(add-hook 'markdown-mode-hook #'markdown-mentions-mode)

(provide 'markdown-mentions)
