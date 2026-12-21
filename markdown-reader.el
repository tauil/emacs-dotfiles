;;; -*- lexical-binding: t -*-
;; markdown-reader: a GitHub-like reading view for markdown buffers.
;;
;; `markdown-reader-mode' is a buffer-local minor mode on top of
;; `markdown-mode' / `gfm-mode'.  Turning it on hides the markup, switches the
;; body text to a proportional reading font with scaled headings, centres the
;; text in a comfortable column and makes the buffer read-only.  Turning it off
;; puts every setting back the way it was, so you are straight back to editing
;; with the same buffer, undo history and point.
;;
;; C-c v      toggle reading view (in any markdown buffer)
;; While reading:
;;   q / e    back to editing
;;   SPC/DEL  scroll down / up
;;   n / p    next / previous heading
;;   f / b    next / previous heading at the same level
;;   u        up to the parent heading
;;   [ / ]    narrow / widen the text column
;;   + / -    larger / smaller text (0 resets)
;;   RET      follow the link at point (on a table row: one of its links)
;;   l        go back to where the last link was followed from
;;   M-n/M-p  next / previous link (from markdown-mode)
;;   TAB      fold / unfold the section at point (from markdown-mode)

(require 'markdown-mode)
(require 'face-remap)
(require 'seq)
(require 'cl-lib)
(require 'subr-x)
(require 'url-parse)
(require 'url-util)

(defgroup markdown-reader nil
  "GitHub-like reading view for markdown buffers."
  :group 'markdown)

(defcustom markdown-reader-font-families
  '("SF Pro Text" "Helvetica Neue" "Arial")
  "Candidate fonts for body text, in order of preference.
The first one installed is used; if none is, the `variable-pitch' face is.
For a serif look try \"Charter\", \"Iowan Old Style\" or \"Georgia\"."
  :type '(repeat string))

(defcustom markdown-reader-code-font-family nil
  "Font for code, tables and anything else that must stay monospaced.
nil means the family of the `default' face, i.e. your editing font."
  :type '(choice (const :tag "Same as the default face" nil) string))

(defcustom markdown-reader-text-height 1.15
  "Height of body text relative to the default face.
While reading, + and - change it for the current buffer, and 0 resets it."
  :type 'number)

(defcustom markdown-reader-top-margin 2.0
  "Blank space above the text, in lines of the default font.
It stays at the top of the window while scrolling.  nil means none."
  :type '(choice (const :tag "None" nil) number))

(defcustom markdown-reader-header-heights '(1.7 1.4 1.2 1.1 1.0 0.95)
  "Heights of headings 1 to 6, relative to the body text."
  :type '(repeat number))

(defcustom markdown-reader-text-width 110
  "Width of the text column, in columns of the default font.
Tables are fitted into it too, wrapping long cells, so every page
keeps the same margins.  While reading, [ and ] change it for the
current buffer."
  :type 'integer)

(defcustom markdown-reader-line-spacing 0.3
  "Extra space between lines while reading, as `line-spacing' takes it."
  :type '(choice integer float))

(defcustom markdown-reader-show-images t
  "Whether to display local inline images while reading."
  :type 'boolean)

(defcustom markdown-reader-render-tables t
  "Whether to draw tables with aligned columns while reading."
  :type 'boolean)

(defcustom markdown-reader-table-style 'minimal
  "How tables are drawn while reading.
`minimal': bold header, a rule under it and shaded alternate rows.
`boxed': full box-drawing borders.  Emacs puts the line spacing
between table rows too, so the vertical borders show gaps unless
`markdown-reader-line-spacing' is nil."
  :type '(choice (const :tag "Header rule and shaded rows" minimal)
                 (const :tag "Box-drawing borders" boxed)))

(defface markdown-reader-table-stripe
  '((t :inherit markdown-code-face :extend nil))
  "Face of the shaded alternate rows of `minimal' tables.
By default it takes its background from `markdown-code-face'.")

(defvar markdown-reader-mode-map (make-sparse-keymap)
  "Keymap for `markdown-reader-mode'.")

;; Bound outside the `defvar' so that reloading this file updates the keys
;; of an existing keymap too (a `defvar' keeps its first value).
(pcase-dolist (`(,key . ,command)
               '(("q" . markdown-reader-mode)
                 ("e" . markdown-reader-mode)
                 ("SPC" . scroll-up-command)
                 ("S-SPC" . scroll-down-command)
                 ("DEL" . scroll-down-command)
                 ("n" . markdown-outline-next)
                 ("p" . markdown-outline-previous)
                 ("f" . markdown-outline-next-same-level)
                 ("b" . markdown-outline-previous-same-level)
                 ("u" . markdown-outline-up)
                 ("<" . beginning-of-buffer)
                 (">" . end-of-buffer)
                 ("[" . markdown-reader-narrow)
                 ("]" . markdown-reader-widen)
                 ("RET" . markdown-reader-follow-link)
                 ("l" . markdown-reader-back)
                 ("+" . markdown-reader-text-larger)
                 ("=" . markdown-reader-text-larger)
                 ("-" . markdown-reader-text-smaller)
                 ("0" . markdown-reader-text-reset)))
  (define-key markdown-reader-mode-map (kbd key) command))

;;; Saving and restoring state

(defvar markdown-reader-mode)
(declare-function global-hl-line-unhighlight "hl-line")

(defvar-local markdown-reader--active nil
  "Non-nil while the reading view has changed this buffer's settings.")

(defvar-local markdown-reader--saved-vars nil
  "Entries (VAR LOCALP VALUE) to restore when reading stops.")

(defvar-local markdown-reader--saved-modes nil
  "Entries (MODE . WAS-ON) to restore when reading stops.")

(defvar-local markdown-reader--remaps nil
  "Face remapping cookies added for the reading view.")

(defvar-local markdown-reader--table-width 0
  "Width in characters of the widest table drawn in this buffer.")

(defvar-local markdown-reader--added-images nil
  "Non-nil if the reading view displayed the inline images.")

(defun markdown-reader--set (var value)
  "Set VAR buffer-locally to VALUE, remembering its previous state."
  (push (list var (local-variable-p var) (and (boundp var) (symbol-value var)))
        markdown-reader--saved-vars)
  (set (make-local-variable var) value))

(defun markdown-reader--mode (mode arg)
  "Call minor MODE with ARG, remembering whether it was on."
  (when (fboundp mode)
    (push (cons mode (and (boundp mode) (symbol-value mode)))
          markdown-reader--saved-modes)
    (funcall mode arg)))

(defun markdown-reader--remap (face &rest specs)
  "Remap FACE with SPECS in this buffer, remembering the cookie."
  (push (apply #'face-remap-add-relative face specs) markdown-reader--remaps))

;;; Fonts

(defun markdown-reader--body-family ()
  "Return the first installed family in `markdown-reader-font-families'."
  (let ((available (and (display-graphic-p) (font-family-list))))
    (seq-find (lambda (family) (member family available))
              markdown-reader-font-families)))

(defvar-local markdown-reader--height-cookie nil
  "Face remapping cookie that sets the reading text height.")

(defvar markdown-reader--layout-chars)

(defun markdown-reader--apply-fonts ()
  "Remap faces in this buffer for reading."
  (let ((body (markdown-reader--body-family))
        (code (or markdown-reader-code-font-family
                  (face-attribute 'default :family nil t))))
    (if body
        (markdown-reader--remap 'default :family body)
      (markdown-reader--remap 'default 'variable-pitch))
    (markdown-reader--remap 'default :height markdown-reader-text-height)
    (setq markdown-reader--height-cookie (car markdown-reader--remaps))
    ;; Code and tables stay monospaced: tables only line up in a fixed font,
    ;; and fenced blocks get `markdown-code-face' on top of their own faces.
    (dolist (face '(markdown-code-face markdown-inline-code-face
                    markdown-pre-face markdown-table-face))
      (markdown-reader--remap face :family code))
    (seq-do-indexed
     (lambda (height i)
       (markdown-reader--remap (intern (format "markdown-header-face-%d" (1+ i)))
                               :height height))
     (seq-take markdown-reader-header-heights 6))))

(defun markdown-reader--set-text-height (height)
  "Set the reading text height of this buffer to HEIGHT and redraw."
  ;; Rounded so that repeated steps do not drift (1.0999999...).
  (setq-local markdown-reader-text-height
              (max 0.5 (/ (round (* height 100)) 100.0)))
  (when markdown-reader-mode
    (when markdown-reader--height-cookie
      (face-remap-remove-relative markdown-reader--height-cookie)
      (setq markdown-reader--remaps
            (delq markdown-reader--height-cookie markdown-reader--remaps)))
    (markdown-reader--remap 'default :height markdown-reader-text-height)
    (setq markdown-reader--height-cookie (car markdown-reader--remaps)
          ;; Table layout depends on the character width: draw it again.
          markdown-reader--layout-chars nil)
    (markdown-reader--update-all-windows))
  (message "Text size %d%%" (round (* 100 markdown-reader-text-height))))

(defun markdown-reader-text-larger (&optional steps)
  "Make the reading text larger by STEPS (default 1) steps of 5%."
  (interactive "p")
  (markdown-reader--set-text-height
   (+ markdown-reader-text-height (* 0.05 (or steps 1)))))

(defun markdown-reader-text-smaller (&optional steps)
  "Make the reading text smaller by STEPS (default 1) steps of 5%."
  (interactive "p")
  (markdown-reader-text-larger (- (or steps 1))))

(defun markdown-reader-text-reset ()
  "Reset the reading text to `markdown-reader-text-height'."
  (interactive)
  (markdown-reader--set-text-height (default-value 'markdown-reader-text-height)))

(defun markdown-reader--apply-top-margin ()
  "Show `markdown-reader-top-margin' as a blank header line."
  (when markdown-reader-top-margin
    (markdown-reader--set
     'header-line-format
     (propertize " " 'display
                 `(space :width 1
                         :height (,(round (* markdown-reader-top-margin
                                             (frame-char-height)))))))
    ;; Blank: the page background, without the header line's own styling.
    (let ((background (face-background 'default nil t)))
      (markdown-reader--remap 'header-line
                              :background background :foreground background
                              :box nil :underline nil :overline nil))))

;;; Tables
;;
;; Each table line is covered by an overlay whose `display' string is the
;; formatted row, built from the visible text of the cells (markup already
;; hidden), so columns line up however the source is spaced.  The overlays
;; only change what is shown; the buffer text is untouched.

(defconst markdown-reader--hline-regexp
  "^[ \t]*|?\\([ \t]*:?-+:?[ \t]*|\\)*[ \t]*:?-+:?[ \t]*|?[ \t]*$"
  "Regexp matching the delimiter row of a table, such as |---|:--:|.")

(defconst markdown-reader--border-face '(shadow markdown-table-face)
  "Face of table borders.")

(defun markdown-reader--cell-bounds ()
  "Return a (BEG . END) pair for each cell of the table line at point.
Pipes that are escaped or inside inline code do not separate cells,
and the leading and trailing pipes are optional, as on GitHub."
  (let* ((bol (line-beginning-position))
         (eol (line-end-position))
         (first (save-excursion (goto-char bol) (skip-chars-forward " \t") (point)))
         (last (save-excursion (goto-char eol) (skip-chars-backward " \t") (point)))
         (pipes nil))
    (save-excursion
      (goto-char bol)
      (while (search-forward "|" eol t)
        (let ((pos (1- (point))))
          (unless (or (eq (char-before pos) ?\\)
                      (markdown-inline-code-at-pos-p pos))
            (push pos pipes)))))
    (setq pipes (nreverse pipes))
    ;; Add a virtual pipe where a leading or trailing one is missing.
    (let ((bounds (append (unless (and pipes (= (car pipes) first))
                            (list (1- first)))
                          pipes
                          (unless (and pipes (= (car (last pipes)) (1- last)))
                            (list last)))))
      (cl-loop for (a b) on bounds while b collect (cons (1+ a) b)))))

(defun markdown-reader--cell-text (beg end)
  "Return the visible text between BEG and END, trimmed, with its faces."
  (let ((text (string-trim (if (fboundp 'markdown--filter-visible)
                               (markdown--filter-visible beg end)
                             (buffer-substring beg end)))))
    (remove-list-of-text-properties
     0 (length text) '(display invisible composition mouse-face keymap) text)
    text))

(defun markdown-reader--alignment (beg end)
  "Return the column alignment given by the delimiter cell between BEG and END."
  (let ((spec (string-trim (buffer-substring-no-properties beg end))))
    (cond ((and (string-prefix-p ":" spec) (string-suffix-p ":" spec)) 'center)
          ((string-suffix-p ":" spec) 'right)
          (t 'left))))

(defvar-local markdown-reader--tables nil
  "Tables parsed when reading started, each (LINES ALIGNS HEADER-ROWS WIDTHS).
LINES holds (BOL EOL CELLS) per table line, CELLS being nil for the
delimiter row; WIDTHS are the natural widths of the columns.")

(defvar-local markdown-reader--layout-chars nil
  "Width in characters the tables were last drawn for.")

(defconst markdown-reader--min-column-width 12
  "Narrowest a column is squeezed to before its cells wrap.")

(defun markdown-reader--pad (cell width align)
  "Pad CELL to WIDTH columns according to ALIGN."
  (let* ((gap (max 0 (- width (string-width cell))))
         (left (pcase align ('right gap) ('center (/ gap 2)) (_ 0))))
    (concat (make-string left ?\s) cell (make-string (- gap left) ?\s))))

(defun markdown-reader--wrap (text width)
  "Split TEXT into lines of at most WIDTH columns, keeping its faces.
Lines break at spaces.  A line with no space breaks after a / or -,
so that paths wrap cleanly, and failing that the word is cut."
  (let ((lines nil) (start 0) (len (length text)))
    (while (< start len)
      (let ((end start) (used 0) (space nil) (punct nil) (break nil))
        (while (and (< end len)
                    (<= (+ used (char-width (aref text end))) width))
          (pcase (aref text end)
            (?\s (setq space end))
            ((or ?/ ?-) (setq punct (1+ end))))
          (setq used (+ used (char-width (aref text end)))
                end (1+ end)))
        (setq break
              (cond ((= end len) len)
                    ((eq (aref text end) ?\s) end)
                    ((and space (> space start)) space)
                    ((and punct (> punct start)) punct)
                    (t (max end (1+ start)))))
        (push (string-trim-right (substring text start break)) lines)
        (setq start break)
        (while (and (< start len) (eq (aref text start) ?\s))
          (setq start (1+ start)))))
    (or (nreverse lines) (list ""))))

(defun markdown-reader--border (widths left middle right)
  "Return a horizontal border for columns of WIDTHS.
LEFT, MIDDLE and RIGHT are the corner and junction characters."
  (propertize (concat left
                      (mapconcat (lambda (w) (make-string (+ w 2) ?─))
                                 widths middle)
                      right)
              'face markdown-reader--border-face))

(defun markdown-reader--rule (widths)
  "Return the rule drawn under the header of a `minimal' table."
  (propertize (make-string (markdown-reader--table-chars widths) ?─)
              'face markdown-reader--border-face))

(defun markdown-reader--table-chars (widths)
  "Return the drawn width of a table whose columns have WIDTHS.
Each column shows its text, a space either side and a separator."
  (+ 1 (apply #'+ (mapcar (lambda (w) (+ w 3)) widths))))

(defun markdown-reader--row (cells widths aligns header &optional stripe)
  "Return the display string for a row of CELLS, wrapped to fit.
WIDTHS and ALIGNS give each column's width and alignment; HEADER
non-nil makes the cells bold, and STRIPE non-nil shades the row.
A cell longer than its column continues on extra lines."
  (let* ((bar (if (eq markdown-reader-table-style 'boxed)
                  (propertize "│" 'face markdown-reader--border-face)
                " "))
         (columns (number-sequence 0 (1- (length widths))))
         (wrapped (mapcar (lambda (i)
                            (let ((cell (copy-sequence (or (nth i cells) ""))))
                              (when header
                                (add-face-text-property 0 (length cell) 'bold nil cell))
                              (markdown-reader--wrap cell (nth i widths))))
                          columns))
         (height (apply #'max 1 (mapcar #'length wrapped)))
         (row (mapconcat
               (lambda (line)
                 (concat bar
                         (mapconcat
                          (lambda (i)
                            (concat " "
                                    (markdown-reader--pad (or (nth line (nth i wrapped)) "")
                                                          (nth i widths) (nth i aligns))
                                    " "))
                          columns bar)
                         bar))
               (number-sequence 0 (1- height))
               "\n")))
    ;; Padding and anything unfaced must use the monospaced table font too.
    (add-face-text-property 0 (length row) 'markdown-table-face t row)
    (when stripe
      (add-face-text-property 0 (length row) 'markdown-reader-table-stripe t row))
    row))

(defun markdown-reader--fit-widths (natural available)
  "Return column widths from NATURAL that fit in AVAILABLE characters.
The widest column gives up a character at a time, down to
`markdown-reader--min-column-width'; its cells then wrap."
  (let ((widths (copy-sequence natural))
        (floors (mapcar (lambda (w) (min w markdown-reader--min-column-width)) natural)))
    (catch 'done
      (while (> (markdown-reader--table-chars widths) available)
        (let ((widest nil))
          (cl-loop for w in widths for f in floors for i from 0
                   when (and (> w f) (or (null widest) (> w (nth widest widths))))
                   do (setq widest i))
          (if widest
              (cl-decf (nth widest widths))
            (throw 'done nil)))))
    widths))

(defun markdown-reader--parse-table (beg end)
  "Return the table between BEG and END as (LINES ALIGNS HEADER-ROWS WIDTHS)."
  (let (lines aligns (header-rows 0))
    (save-excursion
      (goto-char beg)
      (while (< (point) end)
        (let ((bol (line-beginning-position)) (eol (line-end-position)))
          (if (looking-at-p markdown-reader--hline-regexp)
              (progn
                (unless aligns
                  (setq header-rows (length lines)
                        aligns (mapcar (lambda (b) (markdown-reader--alignment (car b) (cdr b)))
                                       (markdown-reader--cell-bounds))))
                (push (list bol eol nil) lines))
            (push (list bol eol (mapcar (lambda (b) (markdown-reader--cell-text (car b) (cdr b)))
                                        (markdown-reader--cell-bounds)))
                  lines)))
        (forward-line 1)))
    (setq lines (nreverse lines))
    (let* ((rows (delq nil (mapcar (lambda (line) (nth 2 line)) lines)))
           (ncols (apply #'max (length aligns) (mapcar #'length rows)))
           (widths (mapcar (lambda (i)
                             (apply #'max 1 (mapcar (lambda (r) (string-width (or (nth i r) "")))
                                                    rows)))
                           (number-sequence 0 (1- ncols)))))
      (list lines
            (append aligns (make-list (max 0 (- ncols (length aligns))) 'left))
            header-rows
            widths))))

(defun markdown-reader--draw-table (table available)
  "Cover TABLE's lines with overlays drawing it in AVAILABLE characters."
  (pcase-let* ((`(,lines ,aligns ,header-rows ,natural) table)
               (widths (markdown-reader--fit-widths natural available))
               (boxed (eq markdown-reader-table-style 'boxed))
               (count (length lines))
               (body-row 0))
    (setq markdown-reader--table-width
          (max markdown-reader--table-width (markdown-reader--table-chars widths)))
    (cl-loop
     for (bol eol cells) in lines
     for index from 0
     for header = (< index header-rows)
     do (let ((display
               (cond ((null cells)
                      (if boxed
                          (markdown-reader--border widths "├" "┼" "┤")
                        (markdown-reader--rule widths)))
                     (t
                      (prog1 (markdown-reader--row
                              cells widths aligns header
                              (and (not boxed) (not header) (cl-oddp body-row)))
                        (unless header (cl-incf body-row))))))
              (overlay (make-overlay bol eol nil t nil)))
          (when (and boxed (= index 0))
            (setq display (concat (markdown-reader--border widths "┌" "┬" "┐") "\n" display)))
          (when (and boxed (= index (1- count)))
            (setq display (concat display "\n" (markdown-reader--border widths "└" "┴" "┘"))))
          (overlay-put overlay 'markdown-reader-table t)
          (overlay-put overlay 'display display)))))

(defun markdown-reader--gfm-table-end ()
  "Return the end of a GitHub-style table starting at point, or nil.
That is a line with a pipe followed by a delimiter row, then every
following line that has a pipe.  markdown-mode misses some of these,
such as tables without a leading pipe whose delimiter row has spaces."
  (save-excursion
    (beginning-of-line)
    (when (and (string-match-p "|" (buffer-substring (point) (line-end-position)))
               (zerop (forward-line 1))
               (looking-at-p markdown-reader--hline-regexp)
               (string-match-p "|" (buffer-substring (point) (line-end-position))))
      (while (and (zerop (forward-line 1))
                  (not (eobp))
                  (string-match-p "|" (buffer-substring (point) (line-end-position)))))
      (point))))

(defun markdown-reader--parse-tables ()
  "Return every table in the buffer.  Needs the buffer to be fontified."
  (let (tables)
    (save-excursion
      (goto-char (point-min))
      (while (not (eobp))
        ;; markdown-mode's own GFM table test does not exclude code blocks.
        (if-let* (((not (markdown-code-block-at-point-p)))
                  (end (or (markdown-reader--gfm-table-end)
                           (and (markdown-table-at-point-p) (markdown-table-end)))))
            (let ((beg (line-beginning-position)))
              (push (markdown-reader--parse-table beg end) tables)
              (if (> end (point)) (goto-char end) (forward-line 1)))
          (forward-line 1))))
    (nreverse tables)))

(defun markdown-reader--remove-tables ()
  "Remove the table overlays."
  (remove-overlays (point-min) (point-max) 'markdown-reader-table t))

;;; Links

(defvar markdown-reader--history nil
  "Markers for the places links were followed from, most recent first.")

(defun markdown-reader--table-line-p ()
  "Return non-nil if the current line is drawn as part of a table."
  (seq-some (lambda (o) (overlay-get o 'markdown-reader-table))
            (overlays-in (line-beginning-position) (line-end-position))))

(defun markdown-reader--line-links ()
  "Return (TEXT . URL) for each link on the current line, in order."
  (let ((links nil) (starts nil) (eol (line-end-position)))
    (save-excursion
      (beginning-of-line)
      (while (< (point) eol)
        (if-let* (((markdown-link-p))
                  (info (markdown-link-at-pos (point)))
                  (url (markdown-link-url)))
            (progn
              ;; The position just after a link still counts as on it.
              (unless (member (nth 0 info) starts)
                (push (nth 0 info) starts)
                (push (cons (or (nth 2 info) url) url) links))
              (goto-char (max (1+ (point)) (or (nth 1 info) 0))))
          (forward-char 1))))
    (nreverse links)))

(defun markdown-reader--choose-link (links)
  "Return the URL of one of LINKS, a list of (TEXT . URL), asking if several."
  (pcase links
    ('nil nil)
    (`(,link) (cdr link))
    (_ (let* ((choices (mapcar (lambda (link)
                                 (cons (format "%s  (%s)" (car link) (cdr link))
                                       (cdr link)))
                               links))
              (choice (completing-read "Follow link: " choices nil t)))
         (cdr (assoc choice choices))))))

(defun markdown-reader--slug (heading)
  "Return the anchor GitHub gives HEADING."
  (let ((text heading))
    ;; Links and images count by their text; HTML tags not at all.
    (setq text (replace-regexp-in-string "!?\\[\\([^]]*\\)\\]([^)]*)" "\\1" text))
    (setq text (replace-regexp-in-string "<[^>]+>" "" text))
    (setq text (replace-regexp-in-string "[^[:alnum:] _-]" "" (downcase text)))
    (replace-regexp-in-string " " "-" text)))

(defun markdown-reader--goto-anchor (anchor)
  "Move to the target of ANCHOR, the part of a link after #.
In markdown that is the heading with that GitHub anchor, numbered
-1, -2... for repeated headings, or an HTML element with that id or
name.  In other files, a GitHub line anchor such as L42 goes to the
line.  Return non-nil if the target was found."
  (let ((target (downcase anchor))
        (counts (make-hash-table :test 'equal))
        (found nil))
    (if (and (not (derived-mode-p 'markdown-mode))
             (string-match "\\`L\\([0-9]+\\)" anchor))
        (setq found (save-excursion
                      (goto-char (point-min))
                      (forward-line (1- (string-to-number (match-string 1 anchor))))
                      (point)))
      (save-excursion
        (goto-char (point-min))
        (while (and (not found)
                    (re-search-forward markdown-regex-header-atx nil t))
          (unless (markdown-code-block-at-point-p (match-beginning 0))
            (let* ((slug (markdown-reader--slug (match-string-no-properties 2)))
                   (seen (gethash slug counts 0))
                   (id (if (zerop seen) slug (format "%s-%d" slug seen))))
              (puthash slug (1+ seen) counts)
              (when (string= id target)
                (setq found (match-beginning 0))))))
        (unless found
          (goto-char (point-min))
          (when (re-search-forward
                 (format "\\(id\\|name\\)=[\"']%s[\"']" (regexp-quote anchor)) nil t)
            (setq found (line-beginning-position))))))
    (when found
      (goto-char found)
      (when (eq (window-buffer) (current-buffer))
        (recenter 0))
      t)))

(defun markdown-reader--link-file (path)
  "Return the file a local link PATH points to.
Relative paths are relative to this file; a leading / means the
root of the repository, as on GitHub."
  (let ((path (funcall markdown-translate-filename-function path))
        (here (file-name-directory (or buffer-file-name
                                       (expand-file-name default-directory)))))
    (if (string-prefix-p "/" path)
        (expand-file-name (substring path 1)
                          (or (locate-dominating-file here ".git") "/"))
      (expand-file-name path here))))

(defun markdown-reader--visit (url)
  "Visit URL the way GitHub would from this file."
  (let ((parsed (url-generic-parse-url url)))
    (if (and (url-type parsed) (> (length (url-type parsed)) 1))
        ;; A scheme (https:, mailto:...); one letter would be a drive.
        (browse-url url)
      (let* ((hash (string-search "#" url))
             (path (car (split-string (substring url 0 hash) "?")))
             (anchor (and hash (url-unhex-string (substring url (1+ hash)))))
             (reading markdown-reader-mode)
             (origin (point-marker)))
        (unless (string-empty-p path)
          (let ((file (markdown-reader--link-file (url-unhex-string path))))
            (unless (file-exists-p file)
              (user-error "Link target does not exist: %s" file))
            (find-file file)
            ;; Like a browser, open at the top unless an anchor says where.
            (unless anchor
              (goto-char (point-min)))
            (when (and reading (derived-mode-p 'markdown-mode)
                       (not markdown-reader-mode))
              (markdown-reader-mode 1))))
        (push origin markdown-reader--history)
        (when (and anchor (not (string-empty-p anchor))
                   (not (markdown-reader--goto-anchor anchor)))
          (message "No heading for #%s" anchor))))))

(defun markdown-reader-follow-link ()
  "Follow the link at point.
Web links open in the browser.  Links to files open them, markdown
files in the reading view, and #anchors jump to their heading.  On a
table row, follow the row's link, asking which one if there are
several.  \\[markdown-reader-back] comes back."
  (interactive)
  (let ((url (cond ((markdown-reader--table-line-p)
                    (markdown-reader--choose-link (markdown-reader--line-links)))
                   ((markdown-link-p) (markdown-link-url)))))
    (unless url
      (user-error "No link at point"))
    (markdown-reader--visit url)))

(defun markdown-reader-back ()
  "Go back to where the last link was followed from."
  (interactive)
  (let ((marker (pop markdown-reader--history)))
    (while (and marker (not (buffer-live-p (marker-buffer marker))))
      (setq marker (pop markdown-reader--history)))
    (unless marker
      (user-error "No earlier place to go back to"))
    (switch-to-buffer (marker-buffer marker))
    (goto-char marker)
    (set-marker marker nil)))

;;; Sizing, in pixels
;;
;; Table text is in the code font at the reading height, which is wider
;; than the frame's columns, so widths are measured rather than assumed.

(defun markdown-reader--char-px ()
  "Return the pixel width of a character in the table font, in this buffer."
  (max 1 (condition-case nil
             (string-pixel-width (propertize "0" 'face 'markdown-table-face)
                                 (current-buffer))
           (error (frame-char-width)))))

(defun markdown-reader--available-chars ()
  "Return how many table characters fit in the text column.
That is `markdown-reader-text-width', or less in the narrowest window
showing this buffer if that is narrower.  Two characters are kept
free so that a full line does not wrap."
  (let ((px (or (seq-min (mapcar (lambda (w)
                                   (let ((column (frame-char-width (window-frame w))))
                                     (* column (min (window-total-width w)
                                                    markdown-reader-text-width))))
                                 (or (get-buffer-window-list nil nil t)
                                     (list (selected-window)))))
                0)))
    (max 20 (- (/ px (markdown-reader--char-px)) 2))))

(defun markdown-reader--redraw-tables ()
  "Draw the tables for the current window width, unless already drawn for it."
  (let ((available (markdown-reader--available-chars)))
    (unless (eql available markdown-reader--layout-chars)
      (setq markdown-reader--layout-chars available
            markdown-reader--table-width 0)
      (markdown-reader--remove-tables)
      (dolist (table markdown-reader--tables)
        (markdown-reader--draw-table table available)))))

;;; Centred text column

(defun markdown-reader--column-width (&optional window)
  "Return the width of the text column in WINDOW, in its columns.
That is `markdown-reader-text-width', unless a table with many columns
cannot be squeezed into it."
  (let ((column-px (frame-char-width (window-frame window))))
    (max markdown-reader-text-width
         (ceiling (* (+ markdown-reader--table-width 2) (markdown-reader--char-px))
                  column-px))))

(defun markdown-reader--update-window (window)
  "Redraw tables if needed and centre the text column of WINDOW."
  (when (window-live-p window)
    (with-current-buffer (window-buffer window)
      (if markdown-reader-mode
          (progn
            (markdown-reader--redraw-tables)
            (let ((margin (max 0 (/ (- (window-total-width window)
                                       (markdown-reader--column-width window))
                                    2))))
              (set-window-margins window margin margin)))
        (set-window-margins window left-margin-width right-margin-width)))))

(defun markdown-reader-widen (&optional columns)
  "Widen the text column by COLUMNS (default 10) in this buffer."
  (interactive "p")
  (setq-local markdown-reader-text-width
              (max 20 (+ markdown-reader-text-width
                         (* 10 (or columns 1)))))
  (markdown-reader--update-all-windows)
  (message "Text width %d columns (column shown: %d)"
           markdown-reader-text-width (markdown-reader--column-width)))

(defun markdown-reader-narrow (&optional columns)
  "Narrow the text column by COLUMNS (default 10) in this buffer."
  (interactive "p")
  (markdown-reader-widen (- (or columns 1))))

(defun markdown-reader--update-all-windows ()
  "Update the margins of every window showing this buffer."
  (dolist (window (get-buffer-window-list nil nil t))
    (markdown-reader--update-window window)))

;;; Turning the view on and off

(defun markdown-reader--enable ()
  "Switch this buffer to the reading view."
  (unless markdown-reader--active
    (setq markdown-reader--active t
          markdown-reader--saved-vars nil
          markdown-reader--saved-modes nil
          markdown-reader--remaps nil)
    ;; Rendering: hide markup and URLs, highlight code blocks in their language.
    (markdown-reader--set 'markdown-hide-markup t)
    (markdown-reader--set 'markdown-hide-urls t)
    (markdown-reader--set 'markdown-fontify-code-blocks-natively t)
    (markdown-reader--set 'buffer-invisibility-spec buffer-invisibility-spec)
    (add-to-invisibility-spec 'markdown-markup)
    ;; Copying text while reading copies what you see, without markup.
    (when (fboundp 'markdown--filter-visible)
      (markdown-reader--set 'filter-buffer-substring-function
                            #'markdown--filter-visible))
    ;; Editor chrome off, soft wrapping on.
    (markdown-reader--mode 'display-line-numbers-mode -1)
    (markdown-reader--mode 'whitespace-mode -1)
    (markdown-reader--mode 'hl-line-mode -1)
    (markdown-reader--mode 'visual-line-mode 1)
    (when (boundp 'global-hl-line-mode)
      (markdown-reader--set 'global-hl-line-mode nil)
      (global-hl-line-unhighlight))
    (markdown-reader--set 'line-spacing markdown-reader-line-spacing)
    (markdown-reader--apply-fonts)
    (markdown-reader--apply-top-margin)
    (markdown-reader--set 'buffer-read-only t)
    (when (and markdown-reader-show-images
               (display-images-p)
               (null markdown-inline-image-overlays))
      (markdown-display-inline-images)
      (setq markdown-reader--added-images t))
    (add-hook 'window-size-change-functions #'markdown-reader--update-window nil t)
    (add-hook 'window-buffer-change-functions #'markdown-reader--update-window nil t)
    (add-hook 'change-major-mode-hook #'markdown-reader--disable nil t)
    ;; Refontify now with markup hidden: drawing tables needs the result.
    (font-lock-flush)
    (font-lock-ensure)
    (setq markdown-reader--tables (and markdown-reader-render-tables
                                       (markdown-reader--parse-tables))
          markdown-reader--layout-chars nil
          markdown-reader--table-width 0)
    ;; Draws the tables for the window width, then sizes the margins.
    (markdown-reader--redraw-tables)
    (markdown-reader--update-all-windows)))

(defun markdown-reader--disable ()
  "Put this buffer back the way it was before the reading view."
  (when markdown-reader--active
    (setq markdown-reader--active nil
          markdown-reader-mode nil)
    (remove-hook 'window-size-change-functions #'markdown-reader--update-window t)
    (remove-hook 'window-buffer-change-functions #'markdown-reader--update-window t)
    (remove-hook 'change-major-mode-hook #'markdown-reader--disable t)
    (markdown-reader--remove-tables)
    (setq markdown-reader--tables nil
          markdown-reader--layout-chars nil)
    (when markdown-reader--added-images
      (markdown-remove-inline-images)
      (setq markdown-reader--added-images nil))
    (mapc #'face-remap-remove-relative markdown-reader--remaps)
    ;; Entries were pushed, so the most recent change is undone first.
    (pcase-dolist (`(,mode . ,was-on) markdown-reader--saved-modes)
      (funcall mode (if was-on 1 -1)))
    (pcase-dolist (`(,var ,localp ,value) markdown-reader--saved-vars)
      (if localp
          (set (make-local-variable var) value)
        (kill-local-variable var)))
    (setq markdown-reader--remaps nil
          markdown-reader--height-cookie nil
          markdown-reader--saved-modes nil
          markdown-reader--saved-vars nil)
    (markdown-reader--update-all-windows)
    (font-lock-flush)))

;;;###autoload
(define-minor-mode markdown-reader-mode
  "Read a markdown buffer the way GitHub shows it, then go back to editing.

Hides markup and link URLs, uses a reading font with scaled headings,
keeps code and tables monospaced, centres the text, shows local
images and makes the buffer read-only.  Turning the mode off restores
every setting it changed.

\\{markdown-reader-mode-map}"
  :lighter " Reader"
  :keymap markdown-reader-mode-map
  (cond
   ((not (derived-mode-p 'markdown-mode))
    (setq markdown-reader-mode nil)
    (user-error "markdown-reader-mode only works in markdown buffers"))
   (markdown-reader-mode (markdown-reader--enable))
   (t (markdown-reader--disable))))

(define-key markdown-mode-map (kbd "C-c v") #'markdown-reader-mode)

(provide 'markdown-reader)
