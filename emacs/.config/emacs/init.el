;;; -*- lexical-binding: t; -*-
(let ((modules-dir (expand-file-name "modules" user-emacs-directory)))
  (add-to-list 'load-path modules-dir)
  (let ((default-directory modules-dir))
    (normal-top-level-add-subdirs-to-load-path)))

(require 'core)
(defvar my/host-disabled-modules nil
  "Module symbols disabled by host.el for the current machine.")
(load (expand-file-name "host.el" user-emacs-directory) 'noerror 'nomessage)

(defun my/require-module (feat)
  "Require module FEAT unless disabled in `my/host-disabled-modules'."
  (let* ((name (symbol-name feat))
         (short (intern (string-remove-suffix "-mod" name))))
    (unless (or (memq feat my/host-disabled-modules)
                (memq short my/host-disabled-modules))
      (require feat))))

(dolist (mod '(packages-mod
               evil-mod
               ui-mod
               completion-mod
               lsp-mod
               project-mod
               git-mod
               terminal-mod
               org-mod
               markdown-mod
               latex-mod
               preview-mod
               bibliography-mod
               agent-mod
               jot-mod
               dired-mod
               tramp-mod
               chashitsu-mod
               mail-mod
               kanso-mod
               talos-mod))
  (my/require-module mod))

(provide 'init)
