;;; -*- lexical-binding: t; -*-

;; Redirect custom-set-variables to separate file
(setq custom-file (expand-file-name "custom.el" user-emacs-directory))
(when (file-exists-p custom-file)
  (load custom-file 'noerror 'nomessage))

;; Package Management
(require 'package)
(setq package-archives '(("melpa" . "https://melpa.org/packages/")
                         ("elpa"  . "https://elpa.gnu.org/packages/")))
(package-initialize)

(require 'use-package)
(setq use-package-always-ensure t
      use-package-compute-statistics t)

;; `package-autoremove' deletes every package missing from
;; `package-selected-packages', and a package lands there only when
;; installed by `package-install' itself: one installed as a dependency
;; first, or from a checkout, does not.
;; So every package declared with :ensure or :vc is added to it once
;; the config has loaded.
(defvar my/declared-packages nil
  "Packages declared with :ensure or :vc in `use-package'.")

(define-advice use-package-ensure-elpa (:after (name args &rest _) my/declare)
  (dolist (ensure args)
    (let ((package (or (and (eq ensure t) (use-package-as-symbol name))
                       ensure)))
      (when (consp package) (setq package (car package)))
      (when package (push package my/declared-packages)))))

(define-advice use-package-vc-install (:after (arg &rest _) my/declare)
  (push (car arg) my/declared-packages))

(defun my/select-declared-packages ()
  "Add the installed declared packages to `package-selected-packages'."
  (when-let* ((missing (seq-remove
                        (lambda (package)
                          (or (memq package package-selected-packages)
                              (not (package-installed-p package))))
                        (delete-dups my/declared-packages))))
    (package--save-selected-packages
     (append missing package-selected-packages))))

(add-hook 'after-init-hook #'my/select-declared-packages)

;; Encoding
(set-charset-priority 'unicode)
(setq locale-coding-system 'utf-8)
(set-terminal-coding-system 'utf-8)
(set-keyboard-coding-system 'utf-8)
(set-selection-coding-system 'utf-8)
(prefer-coding-system 'utf-8)
(set-default-coding-systems 'utf-8)

;; Clean working directory baseline for daemon
(setq-default default-directory (expand-file-name "~/"))
(unless after-init-time
  (setq default-directory (expand-file-name "~/")))

;; Environment PATH and Exec-Path for LSP binaries
(let ((user-paths (list (expand-file-name "~/.local/bin")
                        (expand-file-name "~/.npm-global/bin")
                        (expand-file-name "~/go/bin")
                        (expand-file-name "~/.cargo/bin"))))
  (dolist (p user-paths)
    (when (file-directory-p p)
      (add-to-list 'exec-path p)
      (setenv "PATH" (concat p ":" (getenv "PATH"))))))

;; Disable server frame instructions message
(setq server-client-instructions nil)

;; Disable visual/audio bells
(setq ring-bell-function 'ignore)

;; Scratch buffer settings and clean buffer management
(setq inhibit-startup-screen t
      initial-scratch-message nil
      initial-major-mode 'fundamental-mode)

;; Short confirmations
(setq use-short-answers t)

(setq read-extended-command-predicate nil)

;; Jump directly without prompt
(setq xref-prompt-for-identifier nil)

;; Keep echo area stable
(setq eldoc-echo-area-use-multiline-p nil
      eldoc-echo-area-prefer-doc-buffer t)

;; Disable OS-level window tooltips
(tooltip-mode -1)

;; Disable GUI shift-selection
(setq shift-select-mode nil)

;; Disable automatic hard-wrapping
(auto-fill-mode -1)
(setq-default auto-fill-function nil)

;; Indentation
(setq-default indent-tabs-mode nil
              tab-width 8)
(setq sentence-end-double-space nil)

;; Auto pair parentheses, brackets and quotes
(electric-pair-mode 1)
(setq electric-pair-preserve-balance t)

;; Auto refresh buffers when files change on disk
(global-auto-revert-mode 1)
(setq auto-revert-avoid-polling t
      auto-revert-interval 3
      auto-revert-check-vc-info nil)

;; Process read buffer for LSP (3MB)
(setq read-process-output-max (* 3 1024 1024))

;; Collect only during idle moments
(run-with-idle-timer 15.0 t #'garbage-collect)

;; Disable bidirectional text scanning in code buffers
(setq-default bidi-display-reordering 'left-to-right
              bidi-paragraph-direction 'left-to-right
              bidi-inhibit-bpa t)

;; Only query Git for VC operations
(setq vc-handled-backends '(Git))

;; Rendering and scrolling performance
(setq inhibit-compacting-font-caches t
      highlight-nonselected-windows nil)

(setq-default scroll-conservatively 101
              scroll-margin 5
              scroll-preserve-screen-position 'always
              auto-window-vscroll nil)

(defun my/mwheel-scroll-up (&optional arg)
  "Scroll up (viewport moves down towards buffer end)."
  (interactive "^P")
  (let ((amt (or arg 1)))
    (if (pos-visible-in-window-p (point-max))
        (forward-line amt)
      (scroll-up amt)
      (let* ((pt-row (cdr (posn-col-row (posn-at-point)))))
        (when (and pt-row (< pt-row scroll-margin))
          (forward-line (- scroll-margin pt-row)))))))

(defun my/mwheel-scroll-down (&optional arg)
  "Scroll down (viewport moves up towards buffer start)."
  (interactive "^P")
  (let ((amt (or arg 1)))
    (if (<= (window-start) (point-min))
        (forward-line (- amt))
      (scroll-down amt)
      (let* ((h (window-body-height))
             (max-row (- h scroll-margin 1))
             (pt-row (cdr (posn-col-row (posn-at-point)))))
        (when (and pt-row (> pt-row max-row))
          (forward-line (- max-row pt-row)))))))

(put 'my/mwheel-scroll-up 'scroll-command t)
(put 'my/mwheel-scroll-down 'scroll-command t)

(setq mwheel-scroll-up-function #'my/mwheel-scroll-up
      mwheel-scroll-down-function #'my/mwheel-scroll-down
      mouse-wheel-scroll-amount '(1 ((shift) . 1))
      mouse-wheel-progressive-speed nil)

;; Smarter paren pairing
(setq show-paren-not-in-comments-or-strings t)

;; Automatically delete trailing whitespace on save
(defun my/enable-delete-trailing-whitespace ()
  "Turn on `delete-trailing-whitespace-mode' outside markdown buffers."
  (unless (derived-mode-p 'markdown-mode)
    (delete-trailing-whitespace-mode 1)))

(dolist (hook '(prog-mode-hook text-mode-hook conf-mode-hook))
  (add-hook hook #'my/enable-delete-trailing-whitespace))

(add-hook 'server-after-make-frame-hook
          (lambda ()
            (when (get-buffer "*Warnings*")
              (let ((win (get-buffer-window "*Warnings*")))
                (when win (delete-window win))))))

;; Protect against UI freezes on minified/large files
(global-so-long-mode 1)

;; EditorConfig
(when (fboundp 'editorconfig-mode)
  (editorconfig-mode 1))

(which-key-mode 1)
(setq which-key-idle-delay 0.3
      which-key-idle-secondary-delay 0.05
      which-key-add-column-padding 1)

;; AI agent buffers
(defvar-local my/agent-buffer-p nil
  "Non-nil when current buffer is an AI agent terminal.")

(defun my/agent-related-buffer-p (&optional buffer)
  "Return non-nil if BUFFER belongs to an AI agent.
That is an agent terminal, an `agent-shell' buffer, or any buffer named
*agent-..., which includes the *agent-prompt* draft buffer.  BUFFER
defaults to the current buffer."
  (let ((buf (or buffer (current-buffer))))
    (and (buffer-live-p buf)
         (or (buffer-local-value 'my/agent-buffer-p buf)
             (string-match-p "\\*agent-" (buffer-name buf))
             (with-current-buffer buf
               (derived-mode-p 'agent-shell-mode
                               'agent-shell-viewport-view-mode
                               'agent-shell-viewport-edit-mode
                               'agent-shell-diff-mode))))))

;; Universal Project Root detection
(defun my/project-root--detect (dir)
  "Return the project root containing DIR, or nil if there is none.
Checks project.el, then the nearest .git."
  (when-let* ((root (or (when (fboundp 'project-current)
                          (when-let* ((pr (project-current nil dir)))
                            (project-root pr)))
                        (locate-dominating-file dir ".git"))))
    (file-name-as-directory (expand-file-name root))))

(defun my/project-root-dwim (&optional dir)
  "Return the project root for DIR, or DIR itself outside a project.
DIR defaults to `default-directory'.  Unlike `my/project-root', this
ignores the current perspective."
  (let ((dir (or dir default-directory)))
    (or (my/project-root--detect dir)
        (file-name-as-directory (expand-file-name dir)))))

(defconst my/wl-clipboard-text-types
  '("text/plain;charset=utf-8" "UTF8_STRING" "text/plain")
  "Clipboard text types to ask wl-paste for, best first.
Bare text/plain comes last: GTK programs such as zathura convert it to
ASCII and turn every non-ASCII byte into an escape like \\C3\\B3.")

(defun my/wl-clipboard-text ()
  "Return the text on the Wayland clipboard, or nil if it holds none.
Waits at most 2 s per type, so a stuck source cannot hang Emacs."
  (let ((coding-system-for-read 'utf-8))
    (with-temp-buffer
      (seq-some (lambda (type)
                  (erase-buffer)
                  (when (eql 0 (call-process "timeout" nil t nil "2"
                                             "wl-paste" "--no-newline"
                                             "--type" type))
                    (buffer-string)))
                my/wl-clipboard-text-types))))

;; Protect PGTK against accidental X11 / Xwayland frame requests
(when (featurep 'pgtk)
  (setq select-enable-primary nil
        select-enable-clipboard t
        mouse-drag-copy-region nil)

  ;; One system clipboard, read and written through wl-clipboard
  ;; wl-copy/wl-paste talk to the compositor directly (data-control)
  ;; and always see the current one
  (defvar my/wl-clipboard-last nil
    "Text last exchanged with the Wayland clipboard.")

  (defun my/wl-clipboard-cut (text)
    "Put TEXT on the Wayland clipboard with wl-copy."
    (setq my/wl-clipboard-last (substring-no-properties text))
    (let ((proc (make-process :name "wl-copy"
                              :command '("wl-copy" "--type" "text/plain;charset=utf-8")
                              :connection-type 'pipe
                              :coding 'utf-8
                              :noquery t)))
      (process-send-string proc my/wl-clipboard-last)
      (process-send-eof proc)))

  (defun my/wl-clipboard-paste ()
    "Return the Wayland clipboard text, or nil if Emacs already has it."
    (let ((text (my/wl-clipboard-text)))
      (unless (or (null text) (string-empty-p text)
                  (equal text my/wl-clipboard-last))
        (setq my/wl-clipboard-last text))))

  (when (and (executable-find "wl-copy") (executable-find "wl-paste"))
    (setq interprogram-cut-function #'my/wl-clipboard-cut
          interprogram-paste-function #'my/wl-clipboard-paste))

  (defun my/pgtk-normalize-display (orig-fn display &rest args)
    "Ensure PGTK frames never attempt to open an X11 display like :0."
    (let ((clean-display (if (and (stringp display)
                                  (or (string-prefix-p ":" display)
                                      (string-prefix-p "unix:" display)))
                             (or (getenv "WAYLAND_DISPLAY") "wayland-1" "wayland-0")
                           display)))
      (apply orig-fn clean-display args)))
  (advice-add 'make-frame-on-display :around #'my/pgtk-normalize-display)
  (advice-add 'server-select-display :around #'my/pgtk-normalize-display))

(defun my/reload-config ()
  "Reload the entire Emacs configuration from disk without restarting."
  (interactive)
  (let* ((modules-dir (expand-file-name "modules" user-emacs-directory))
         (module-files (directory-files-recursively modules-dir "\\.el\\'")))
    (let ((default-directory modules-dir))
      (normal-top-level-add-subdirs-to-load-path))
    (dolist (file module-files)
      (let ((feat (intern (file-name-base file))))
        (setq features (delq feat features))))
    (load user-init-file nil nil t)
    (message "Emacs configuration reloaded successfully!")))

(provide 'core)
