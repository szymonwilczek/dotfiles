;;; UI styling, themes and typography -*- lexical-binding: t; -*-

(defvar my/host-font-family "Typus Mono 92"
  "Default frame font family (overridden by host.el).")
(defvar my/host-font-height 130
  "Default frame font height in 1/10 pt (overridden by host.el).")
(defvar my/host-font-weight 'light
  "Default frame font weight symbol (overridden by host.el).")
(defvar my/host-au-themes-dir "~/Dokumenty/GitHub/au-themes"
  "Directory containing local au-themes checkout (overridden by host.el).")
(defvar my/host-default-theme 'au-salina-night
  "Preferred theme symbol when available (overridden by host.el).")
(defvar my/host-fallback-theme 'modus-vivendi
  "Built-in fallback theme symbol when `my/host-default-theme' is missing.")
(defvar my/host-line-numbers-type 'relative
  "Initial `display-line-numbers-type': relative, t, or nil.")

;; Typography & Frames
(add-to-list 'default-frame-alist
             (cons 'font (format "%s-%d:weight=%s"
                                 my/host-font-family
                                 (/ my/host-font-height 10)
                                 (symbol-name my/host-font-weight))))

(defun my/set-font-faces (&optional frame)
  "Applies default font to given frame or current frame."
  (with-selected-frame (or frame (selected-frame))
    (set-face-attribute 'default nil
                        :family my/host-font-family
                        :height my/host-font-height
                        :weight my/host-font-weight
                        :slant 'normal)))

(my/set-font-faces)
(add-hook 'server-after-make-frame-hook #'my/set-font-faces)

;; Cursor & Line indicators
(setq-default cursor-type 'box
              cursor-in-non-selected-windows nil)
(blink-cursor-mode -1)

(if my/host-line-numbers-type
    (progn
      (setq-default display-line-numbers-type my/host-line-numbers-type)
      (global-display-line-numbers-mode 1))
  (global-display-line-numbers-mode -1))
(global-hl-line-mode 1)
(setq-default display-line-numbers-width 3)

(defun my/toggle-line-numbers-type ()
  "Toggle between absolute and relative line numbers."
  (interactive)
  (if (eq display-line-numbers-type 'relative)
      (progn
        (setq display-line-numbers-type t)
        (message "Line numbers: absolute"))
    (setq display-line-numbers-type 'relative)
    (message "Line numbers: relative"))
  (dolist (buf (buffer-list))
    (with-current-buffer buf
      (when display-line-numbers-mode
        (display-line-numbers-mode 1)))))

;; Disable line numbers in PDF, images, terminal, treemacs and agent windows
(defun my/disable-line-numbers ()
  "Disable line numbers in special and terminal buffers."
  (setq-local display-line-numbers nil)
  (display-line-numbers-mode -1))

(dolist (hook '(pdf-view-mode-hook
                image-mode-hook
                ghostel-mode-hook))
  (add-hook hook #'my/disable-line-numbers))

(add-hook 'display-line-numbers-mode-hook
          (lambda ()
            (when (my/agent-related-buffer-p)
              (setq display-line-numbers nil))))

;; Themes & Theme Persistence
(let ((themes-dir (expand-file-name my/host-au-themes-dir)))
  (when (file-directory-p themes-dir)
    (add-to-list 'load-path themes-dir)
    (add-to-list 'custom-theme-load-path themes-dir)
    (require 'au-themes nil t)))

(defvar my/theme-cache-file
  (expand-file-name ".theme-cache" user-emacs-directory))

(defun my/theme-available-p (theme)
  "Return non-nil if THEME is loaded or present on `custom-theme-load-path'."
  (and theme
       (or (custom-theme-p theme)
           (memq theme (custom-available-themes)))))

(defun my/get-cached-theme ()
  "Return saved theme symbol from `.theme-cache', or an available fallback."
  (let* ((cached (when (file-exists-p my/theme-cache-file)
                   (intern (with-temp-buffer
                             (insert-file-contents my/theme-cache-file)
                             (string-trim (buffer-string))))))
         (default (if (my/theme-available-p my/host-default-theme)
                      my/host-default-theme
                    my/host-fallback-theme)))
    (if (my/theme-available-p cached)
        cached
      default)))

(defun my/save-theme-to-cache (theme)
  "Persist THEME symbol to `.theme-cache'."
  (when (and theme (symbolp theme))
    (with-temp-file my/theme-cache-file
      (insert (symbol-name theme)))))

(defun my/apply-custom-face-overrides (&rest _)
  "Apply custom italic and weight overrides to active font-lock faces."
  (set-face-attribute 'font-lock-comment-face nil
                      :slant 'italic :weight 'thin)
  (set-face-attribute 'font-lock-comment-delimiter-face nil
                      :slant 'italic :weight 'thin)
  (set-face-attribute 'font-lock-keyword-face nil :weight 'demi-bold)
  (set-face-attribute 'font-lock-type-face nil :weight 'demi-bold)
  (set-face-attribute 'font-lock-preprocessor-face nil :weight 'demi-bold))

(defun my/bold-to-semi-bold (&rest _)
  "Turn every face with `bold' weight into `semi-bold'.
With a Light default, Typus SemiBold pairs with it the way JetBrains
Mono Bold pairs with Regular.  Runs after each theme and each loaded
file, since packages and theme hooks set bold faces at those points."
  (dolist (face (face-list))
    (when (eq (face-attribute face :weight nil) 'bold)
      (set-face-attribute face nil :weight 'semi-bold))))

(my/bold-to-semi-bold)
(add-hook 'enable-theme-functions #'my/bold-to-semi-bold 90)
(add-hook 'after-load-functions #'my/bold-to-semi-bold)

(defun my/load-theme-exclusively (orig-fun theme &optional no-confirm no-enable)
  "Make THEME the only enabled theme.
Around advice for `load-theme' (ORIG-FUN, NO-CONFIRM, NO-ENABLE)."
  (unless no-enable
    (mapc #'disable-theme custom-enabled-themes))
  (funcall orig-fun theme no-confirm no-enable))

(advice-add 'load-theme :around #'my/load-theme-exclusively)

(defun my/on-theme-enabled (theme)
  "Reapply face overrides and cache THEME after it is enabled.
Runs from `enable-theme-functions', so it also covers `consult-theme'
\(used by `au-themes-select'), which enables an already loaded theme
with `enable-theme'."
  (unless (eq theme 'user)
    (my/apply-custom-face-overrides)
    (my/save-theme-to-cache theme)))

(add-hook 'enable-theme-functions #'my/on-theme-enabled)

(defcustom my/theme-toggle-pair '(au-salina-night au-salina-day)
  "Two themes to switch between via `my/theme-toggle'."
  :type '(list symbol symbol)
  :group 'ui)

(defun my/theme-toggle ()
  "Toggle cleanly between dark and light au-themes."
  (interactive)
  (if (fboundp 'au-themes-toggle)
      (au-themes-toggle)
    (let* ((cur (or (car custom-enabled-themes) (my/get-cached-theme)))
           (next (if (eq cur (car my/theme-toggle-pair))
                     (cadr my/theme-toggle-pair)
                   (car my/theme-toggle-pair))))
      (load-theme next t)
      (message "Theme switched to %s" next))))


;; Daemon and per-frame theme application
(defun my/setup-frame-theme (&optional frame)
  "Ensure the cached theme is completely and cleanly applied to FRAME."
  (let ((f (or frame (selected-frame))))
    (when (display-graphic-p f)
      (with-selected-frame f
        (let ((theme (my/get-cached-theme)))
          ;; Strip stale GTK default-frame-alist background residue
          (setq default-frame-alist
                (assq-delete-all 'background-color default-frame-alist))
          (unless (memq theme custom-enabled-themes)
            (mapc #'disable-theme custom-enabled-themes)
            (load-theme theme t))
          (enable-theme theme)
          (my/apply-custom-face-overrides))))))

(add-hook 'after-make-frame-functions #'my/setup-frame-theme)
(add-hook 'server-after-make-frame-hook #'my/setup-frame-theme)

(unless (daemonp)
  (my/setup-frame-theme))

(use-package nerd-icons
  :ensure t
  :custom
  (nerd-icons-font-family "Typus Mono 92")
  :config
  (add-to-list 'nerd-icons-extension-icon-alist
               '("astro" nerd-icons-sucicon "nf-custom-astro" :face nerd-icons-orange))
  (add-to-list 'nerd-icons-mode-icon-alist
               '(astro-ts-mode nerd-icons-sucicon "nf-custom-astro" :face nerd-icons-orange)))

(use-package wakatime-mode
  :ensure t
  :init
  (setq wakatime-api-key nil
        wakatime-cli-path (expand-file-name "~/.wakatime/wakatime-cli"))
  :config
  (global-wakatime-mode 1))

(use-package olivetti
  :ensure t
  :custom
  (olivetti-body-width 74)
  (olivetti-minimum-body-width 60)
  (olivetti-recall-visual-line-mode-entry-state t))

(defvar-local my/zen--saved-line-numbers nil
  "Stores state of line numbers before entering zen mode.")

(defun my/zen-mode-toggle ()
  "Toggle distraction-free Zen mode with centered text and soft wrap."
  (interactive)
  (if (bound-and-true-p olivetti-mode)
      (progn
        (olivetti-mode -1)
        (when my/zen--saved-line-numbers
          (display-line-numbers-mode 1))
        (message "Zen Mode: OFF"))
    (setq my/zen--saved-line-numbers (bound-and-true-p display-line-numbers-mode))
    (display-line-numbers-mode -1)
    (visual-line-mode 1)
    (olivetti-mode 1)
    (message "🧘 ON (%d columns)" olivetti-body-width)))

(defalias 'my/writings-zen-toggle #'my/zen-mode-toggle)

;; Visual hex-only color preview and clickable integration
(defvar my/color-picker-click-map
  (let ((map (make-sparse-keymap)))
    (define-key map [mouse-1] #'my/color-picker-at-point)
    (define-key map [down-mouse-1] #'mouse-set-point)
    map)
  "Keymap for clickable hex color strings.")

(defun my/rainbow-colorize-clickable (orig-fn color &optional match)
  "Make highlighted hex colors clickable to open native Emacs color picker."
  (let ((m (or match 0)))
    (funcall orig-fn color m)
    (let ((beg (match-beginning m))
          (end (match-end m)))
      (when (and beg end)
        (put-text-property beg end 'keymap my/color-picker-click-map)
        (put-text-property beg end 'mouse-face 'highlight)
        (put-text-property beg end 'help-echo "mouse-1: Otwórz picker kolorów HSL/RGB")))))

(use-package rainbow-mode
  :ensure t
  :custom
  (rainbow-x-colors nil)
  (rainbow-html-colors nil)
  (rainbow-latex-colors nil)
  (rainbow-ansi-colors nil)
  (rainbow-r-colors nil)
  :config
  (advice-add 'rainbow-colorize-match :around #'my/rainbow-colorize-clickable)
  :hook ((prog-mode . rainbow-mode)
         (conf-mode . rainbow-mode)))

(require 'color-picker)
(require 'agents-modeline)
(require 'modeline)
(require 'ui-keys)

(provide 'ui-mod)
