;; Custom stuff

(require 'project)

(defun rename-this-buffer-and-file ()
  "Renames current buffer and file it is visiting."
  (interactive)
  (let ((name (buffer-name))
        (filename (buffer-file-name)))
    (if (not (and filename (file-exists-p filename)))
        (error "Buffer '%s' is not visiting a file!" name)
      (let ((new-name (read-file-name "New name: " filename)))
        (cond ((get-buffer new-name)
               (error "A buffer named '%s' already exists!" new-name))
              (t
               (rename-file filename new-name 1)
               (rename-buffer new-name)
               (set-visited-file-name new-name)
               (set-buffer-modified-p nil)
               (message "File '%s' successfully renamed to '%s'" name (file-name-nondirectory new-name))))))))

(global-set-key (kbd "C-c r") 'rename-this-buffer-and-file)

(defun delete-this-buffer-and-file ()
  "Removes file connected to current buffer and kills buffer."
  (interactive)
  (let ((filename (buffer-file-name))
        (buffer (current-buffer))
        (name (buffer-name)))
    (if (not (and filename (file-exists-p filename)))
        (error "Buffer '%s' is not visiting a file!" name)
      (when (yes-or-no-p "Are you sure you want to remove this file? ")
        (delete-file filename)
        (kill-buffer buffer)
        (message "File '%s' successfully removed" filename)))))

(global-set-key (kbd "C-c k") 'delete-this-buffer-and-file)

;; (defun ravioli--project-root-at-path (path)
;;   "Return the project root for PATH.
;; Falls back to a Git root when available, otherwise returns PATH."
;;   (let* ((expanded-path (expand-file-name path))
;;          (project (ignore-errors (project-current nil expanded-path))))
;;     (cond
;;      (project
;;       (file-truename (project-root project)))
;;      ((locate-dominating-file expanded-path ".git")
;;       (file-truename (locate-dominating-file expanded-path ".git")))
;;      (t
;;       (file-name-as-directory (file-truename expanded-path))))))

;; (defun ravioli--project-root-for-buffer (buffer)
;;   "Return the project root for BUFFER, or nil when it is not project-backed."
;;   (with-current-buffer buffer
;;     (let ((path (or buffer-file-name
;;                     (and (derived-mode-p 'dired-mode) default-directory))))
;;       (when path
;;         (ignore-errors (ravioli--project-root-at-path path))))))

;; (defun ravioli--open-project-roots ()
;;   "Return a sorted list of known/open project roots."
;;   (delete-dups
;;    (sort
;;     (delq nil
;;           (append
;;            (and (fboundp 'project-known-project-roots)
;;                 (mapcar #'ravioli--project-root-at-path
;;                         (project-known-project-roots)))
;;            (mapcar #'ravioli--project-root-for-buffer (buffer-list))))
;;     #'string-lessp)))

;; (defun close-project-buffers (project-path)
;;   "Kill all buffers visiting files inside PROJECT-PATH.
;; Prompt for a known project root, usually backed by a `.git` directory."
;;   (interactive
;;    (let* ((project-roots (ravioli--open-project-roots))
;;           (default-project (or (ravioli--project-root-for-buffer (current-buffer))
;;                                default-directory))
;;           (project-path
;;            (if project-roots
;;                (completing-read "Close buffers for project: "
;;                                 project-roots
;;                                 nil
;;                                 nil
;;                                 nil
;;                                 nil
;;                                 default-project)
;;              (read-directory-name "Close buffers for project: "
;;                                   default-project
;;                                   nil
;;                                   t))))
;;      (list project-path)))
;;   (let* ((project-root (ravioli--project-root-at-path project-path))
;;          (buffers-to-kill
;;           (delq nil
;;                 (mapcar
;;                  (lambda (buffer)
;;                    (with-current-buffer buffer
;;                      (let ((path (or buffer-file-name
;;                                      (and (derived-mode-p 'dired-mode)
;;                                           default-directory))))
;;                        (when (and path
;;                                   (file-in-directory-p
;;                                    (file-truename path)
;;                                    project-root))
;;                          buffer))))
;;                  (buffer-list))))
;;          (killed-count 0))
;;     (dolist (buffer buffers-to-kill)
;;       (when (buffer-live-p buffer)
;;         (kill-buffer buffer)
;;         (unless (buffer-live-p buffer)
;;           (setq killed-count (1+ killed-count)))))
;; (    (message "Closed %d buffer(s) for %s" killed-count project-root)))

(defun open-commit (commit)
  (interactive "sCommit:")
  (org-link-open-from-string (concat "https://github.com/unfoldrtech/portal-web/commit/" commit)))
