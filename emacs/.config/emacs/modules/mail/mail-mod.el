;;; mu4e mail client and message sending -*- lexical-binding: t; -*-

;; Account definitions live outside my dotfiles repo.
;; ~/.config/mail/accounts.el sets `my/mail-accounts', a list of plists
;; with :name, :address and :fullname for each configured mailbox.

(defvar my/mail-accounts nil
  "Mail accounts loaded from ~/.config/mail/accounts.el.
Each entry is a plist (:name NAME :address EMAIL :fullname DISPLAY).")

(let ((accts (expand-file-name "~/.config/mail/accounts.el")))
  (when (file-readable-p accts)
    (load accts nil 'nomessage)))

(use-package message
  :ensure nil
  :custom
  (mail-user-agent 'mu4e-user-agent)
  (message-send-mail-function #'message-send-mail-with-sendmail)
  (send-mail-function #'sendmail-send-it)
  (mail-specify-envelope-from t)
  (mail-envelope-from 'header)
  (sendmail-program (executable-find "msmtp"))
  (message-sendmail-envelope-from 'header)
  (message-sendmail-f-is-evil t)
  (message-kill-buffer-on-exit t)
  (message-sendmail-extra-arguments '("--read-envelope-from")))

(defun my/mail--build-contexts ()
  "Build `mu4e-context' list from `my/mail-accounts'."
  (mapcar
   (lambda (acct)
     (let ((name    (plist-get acct :name))
           (address (plist-get acct :address))
           (full    (plist-get acct :fullname)))
       (make-mu4e-context
        :name name
        :match-func
        (lambda (msg)
          (when msg
            (string-prefix-p (concat "/" name)
                             (mu4e-message-field msg :maildir))))
        :vars `((user-mail-address  . ,address)
                (user-full-name     . ,full)
                (mu4e-sent-folder   . ,(concat "/" name "/Sent"))
                (mu4e-drafts-folder . ,(concat "/" name "/Drafts"))
                (mu4e-trash-folder  . ,(concat "/" name "/Trash"))
                (mu4e-refile-folder . ,(concat "/" name "/INBOX"))))))
   my/mail-accounts))

(defun my/mail--sync-command ()
  "Build resilient per-account mbsync command string from `my/mail-accounts'.
Each of my account runs with a 60s timeout so one stalled or failing
server cannot hang or abort syncing the remaining accounts."
  (if my/mail-accounts
      (concat
       "for acc in "
       (mapconcat (lambda (a) (shell-quote-argument (plist-get a :name)))
                  my/mail-accounts " ")
       "; do timeout 60 mbsync \"$acc\" || "
       "echo \"[mail-sync] $acc failed (exit $?)\" >&2; done")
    "true"))

(use-package mu4e
  :ensure nil
  :load-path "/usr/share/emacs/site-lisp/mu4e"
  :commands (mu4e mu4e-compose-new mu4e-update-mail-and-index)
  :custom

  ;; Paths
  (mu4e-maildir (expand-file-name "~/.local/share/mail"))
  (mu4e-attachment-dir (expand-file-name "~/Pobrane"))

  ;; Display
  (mu4e-headers-date-format "%d/%m/%y")
  (mu4e-headers-time-format "%H:%M")
  (mu4e-headers-fields '((:flags      .  5)
                         (:human-date . 10)
                         (:from-or-to . 24)
                         (:subject    . nil)))
  (mu4e-headers-precise-alignment t)
  (mu4e-use-fancy-chars t)
  (mu4e-modeline-show-global nil)

  ;; Threads
  (mu4e-search-threads t)
  (mu4e-thread-fold-unread t)

  ;; Reading view
  (mu4e-view-scroll-to-next nil)
  (gnus-inhibit-images t)
  (shr-use-colors nil)
  (shr-max-image-proportion 0.7)

  ;; Compose
  (mu4e-compose-dont-reply-to-self t)
  (mu4e-compose-format-flowed nil)

  ;; Behaviour
  (mu4e-confirm-quit nil)
  (mu4e-change-filenames-when-moving t)

  ;; Sync
  (mu4e-update-interval 300)
  (mu4e-index-update-in-background t)
  (mu4e-index-update-error-warning nil)
  (mu4e-hide-index-messages t)

  ;; Bookmarks
  (mu4e-bookmarks
   '((:name "All Inboxes"  :query "maildir:/.*INBOX/ AND NOT flag:trashed"
            :key ?i)
     (:name "Unread"       :query "flag:unread AND NOT flag:trashed"
            :key ?u :favorite t)
     (:name "Today"        :query "date:today..now AND NOT flag:trashed"
            :key ?t)
     (:name "Last 7 days"  :query "date:7d..now AND NOT flag:trashed"
            :key ?w)
     (:name "Flagged"      :query "flag:flagged"
            :key ?f)))

  :config
  (setq mu4e-get-mail-command (my/mail--sync-command))
  (setq mu4e-contexts (my/mail--build-contexts))
  (setq mu4e-context-policy 'pick-first
        mu4e-compose-context-policy 'ask-if-none)
  (add-hook 'mu4e-thread-mode-hook #'mu4e-thread-fold-all)
  (advice-add 'mu4e--main-redraw :override #'my/mail--main-redraw))

;; Account avatar
(require 'color)

(defconst my/mail--avatar-palette
  '("#5B7CFA" "#38A169" "#E56B4E" "#D99B26"
    "#7C5CFC" "#2B9EB3" "#E05D97" "#6C7A89")
  "High-contrast palette ordered so adjacent accounts stay distinct.")

(defun my/mail--account-color (idx)
  "Return a deterministic hex color for account at 0-based IDX.
Uses `my/mail--avatar-palette' for the first 8 accounts and golden-angle
HSL spacing beyond that so neighboring accounts never share similar hues."
  (if (< idx (length my/mail--avatar-palette))
      (nth idx my/mail--avatar-palette)
    (let* ((hue (/ (mod (* idx 137.508) 360.0) 360.0))
           (rgb (color-hsl-to-rgb hue 0.62 0.50)))
      (apply #'color-rgb-to-hex (append rgb '(2))))))

(defun my/mail--account-initials (name)
  "Compute 1-2 uppercase initials from account NAME."
  (let* ((clean (string-trim (or name "")))
         (parts (and (not (string-empty-p clean))
                     (split-string clean "[^[:alnum:]]+" t))))
    (cond
     ((>= (length parts) 2)
      (upcase (concat (substring (car parts) 0 1)
                      (substring (car (last parts)) 0 1))))
     ((= (length parts) 1)
      (upcase (substring (car parts) 0 (min 2 (length (car parts))))))
     (t "?"))))

(defun my/mail--account-avatar-image (name idx)
  "Build a 1-line circular SVG image for account NAME at index IDX, or nil."
  (when (and (display-graphic-p) (image-type-available-p 'svg))
    (let* ((sz (max 16 (frame-char-height)))
           (r (- (/ sz 2.0) 0.5))
           (c (/ sz 2.0))
           (custom-img (cl-some
                        (lambda (ext)
                          (let ((p (expand-file-name
                                    (format "~/.config/mail/avatars/%s.%s" name ext))))
                            (and (file-readable-p p) p)))
                        '("png" "jpg" "jpeg" "webp")))
           (svg
            (if custom-img
                (format
                 "<svg xmlns='http://www.w3.org/2000/svg' width='%d' height='%d' viewBox='0 0 %d %d'><defs><clipPath id='c'><circle cx='%.1f' cy='%.1f' r='%.1f'/></clipPath></defs><image href='file://%s' width='%d' height='%d' preserveAspectRatio='xMidYMid slice' clip-path='url(#c)'/></svg>"
                 sz sz sz sz c c r custom-img sz sz)
              (let* ((initials (my/mail--account-initials name))
                     (bg (my/mail--account-color idx))
                     (font-sz (max 8 (round (* sz 0.44)))))
                (format
                 "<svg xmlns='http://www.w3.org/2000/svg' width='%d' height='%d' viewBox='0 0 %d %d'><circle cx='%.1f' cy='%.1f' r='%.1f' fill='%s'/><text x='50%%' y='54%%' dominant-baseline='middle' text-anchor='middle' fill='#ffffff' font-family='sans-serif' font-size='%d' font-weight='600'>%s</text></svg>"
                 sz sz sz sz c c r bg font-sz initials)))))
      (create-image svg 'svg t :ascent 'center :scale 1))))

;; Visual polish
(use-package mu4e-column-faces
  :after mu4e
  :config
  (mu4e-column-faces-mode 1))

(use-package mu4e-marker-icons
  :after (mu4e nerd-icons)
  :custom
  (mu4e-marker-icons-use-nerd-icons t)
  :config
  (mu4e-marker-icons-mode 1))

;; Vim navigation
(defun my/mail--active-context-name ()
  "Return the active `mu4e-context' name, falling back to the first."
  (when-let* ((ctx (or (mu4e-context-current) (car mu4e-contexts))))
    (mu4e-context-name ctx)))

(defun my/mail--search-context (suffix &optional extra)
  "Search maildir matching active context + SUFFIX, with optional EXTRA query."
  (if-let* ((name (my/mail--active-context-name)))
      (mu4e-search (concat "maildir:/" name "/" suffix "/"
                           (if extra (concat " AND " extra) "")))
    (mu4e-error "No active mail context")))

(defun my/mail-goto-inbox ()
  "Open Inbox of the active account."
  (interactive)
  (my/mail--search-context "INBOX" "NOT flag:trashed"))

(defun my/mail-goto-unread ()
  "Open Unread messages of the active account."
  (interactive)
  (if-let* ((name (my/mail--active-context-name)))
      (mu4e-search (concat "maildir:/" name "/.*/ AND flag:unread AND NOT flag:trashed"))
    (mu4e-error "No active mail context")))

(defun my/mail-goto-sent ()
  "Open Sent folder of the active account."
  (interactive)
  (my/mail--search-context "Sent"))

(defun my/mail-goto-drafts ()
  "Open Drafts folder of the active account."
  (interactive)
  (my/mail--search-context "Drafts"))

(defun my/mail-goto-trash ()
  "Open Trash folder of the active account."
  (interactive)
  (my/mail--search-context "Trash"))

(defun my/mail-goto-all-inboxes ()
  "Open unified Inbox across all accounts."
  (interactive)
  (mu4e-search "maildir:/.*INBOX/ AND NOT flag:trashed"))

(defun my/mail-switch-account ()
  "Switch active mail account and refresh dashboard if open."
  (interactive)
  (call-interactively #'mu4e-context-switch)
  (when-let* ((buf (get-buffer mu4e-main-buffer-name)))
    (when (buffer-live-p buf)
      (with-current-buffer buf (my/mail--main-redraw)))))

;; Dashboard
(defun my/mail--main-redraw ()
  "Render a minimalist, context-aware dashboard in `*mu4e-main*'."
  (mu4e-main-mode)
  (let* ((inhibit-read-only t)
         (ctx (or (mu4e-context-current) (car mu4e-contexts)))
         (ctx-name (if ctx (mu4e-context-name ctx) "none"))
         (acct (seq-find (lambda (a) (equal (plist-get a :name) ctx-name))
                         my/mail-accounts))
         (addr (or (plist-get acct :address) ""))
         (idx (or (cl-position ctx-name my/mail-accounts
                               :key (lambda (a) (plist-get a :name))
                               :test #'equal)
                  0))
         (avatar (my/mail--account-avatar-image ctx-name idx))
         (avatar-prefix (if avatar
                            (concat (propertize " " 'display avatar) " ")
                          ""))
         (accounts-line
          (mapconcat
           (lambda (a)
             (let ((n (plist-get a :name)))
               (if (equal n ctx-name)
                   (propertize (concat "[" n "]") 'face 'bold)
                 (propertize n 'face 'shadow))))
           my/mail-accounts "  ")))
    (erase-buffer)
    (insert "\n")
    (insert "  " (propertize "MAIL" 'face '(:weight bold :height 1.15))
            "   " accounts-line "\n")
    (insert "  " avatar-prefix
            (propertize (if (string-empty-p addr)
                            ctx-name
                          (concat ctx-name "  <" addr ">"))
                        'face 'shadow)
            "\n")
    (insert "\n")
    (dolist (row '(("gi" "Inbox"       "Active account")
                   ("gu" "Unread"      "Active account")
                   ("gs" "Sent"        "Active account")
                   ("gd" "Drafts"      "Active account")
                   ("gt" "Trash"       "Active account")
                   ("ga" "All Inboxes" "Unified")))
      (insert (format "  %-4s  %-13s  %s\n"
                      (propertize (nth 0 row) 'face 'font-lock-keyword-face)
                      (nth 1 row)
                      (propertize (nth 2 row) 'face 'shadow))))
    (insert "\n")
    (dolist (row '((";"  "Switch account")
                   ("C"  "Compose")
                   ("s"  "Search")
                   ("u"  "Sync & index")
                   ("q"  "Quit")))
      (insert (format "  %-4s  %s\n"
                      (propertize (nth 0 row) 'face 'font-lock-constant-face)
                      (nth 1 row))))
    (goto-char (point-min))))

;; Evil + which-key bindings
(defun my/mail--setup-keys ()
  "Bind context-aware Vim shortcuts in mu4e normal-state maps."
  (dolist (map (list mu4e-main-mode-map mu4e-headers-mode-map mu4e-view-mode-map))
    (evil-define-key* 'normal map
      (kbd "gi") #'my/mail-goto-inbox
      (kbd "gu") #'my/mail-goto-unread
      (kbd "gs") #'my/mail-goto-sent
      (kbd "gd") #'my/mail-goto-drafts
      (kbd "gt") #'my/mail-goto-trash
      (kbd "ga") #'my/mail-goto-all-inboxes
      (kbd "gc") #'my/mail-switch-account
      (kbd ";")  #'my/mail-switch-account))
  (evil-define-key* 'normal mu4e-thread-mode-map
    (kbd "TAB")       #'mu4e-thread-fold-toggle
    (kbd "<tab>")     #'mu4e-thread-fold-toggle
    (kbd "<backtab>") #'mu4e-thread-fold-toggle-all)
  (with-eval-after-load 'which-key
    (dolist (mode '(mu4e-main-mode mu4e-headers-mode mu4e-view-mode))
      (which-key-add-major-mode-key-based-replacements mode
        "g"  '("Go to" . "Go to")
        "gi" '("Inbox (account)" . my/mail-goto-inbox)
        "gu" '("Unread (account)" . my/mail-goto-unread)
        "gs" '("Sent (account)" . my/mail-goto-sent)
        "gd" '("Drafts (account)" . my/mail-goto-drafts)
        "gt" '("Trash (account)" . my/mail-goto-trash)
        "ga" '("All Inboxes" . my/mail-goto-all-inboxes)
        "gc" '("Switch account" . my/mail-switch-account))))
  (when (derived-mode-p 'mu4e-main-mode 'mu4e-headers-mode 'mu4e-view-mode)
    (evil-normalize-keymaps)))

(with-eval-after-load 'evil-collection-mu4e
  (my/mail--setup-keys))

(with-eval-after-load 'mu4e
  (dolist (hook '(mu4e-main-mode-hook mu4e-headers-mode-hook mu4e-view-mode-hook))
    (add-hook hook #'my/mail--setup-keys)))

(defun my/mail-open-inbox ()
  "Open unified INBOX for all configured mailboxes in mu4e."
  (interactive)
  (require 'mu4e)
  (unless (and mu4e--initialized mu4e-error-func)
    (mu4e--init-handlers))
  (let ((query "maildir:/.*INBOX/ AND NOT flag:trashed"))
    (if (and (fboundp 'mu4e-running-p) (mu4e-running-p) mu4e--started)
        (mu4e-search query)
      (mu4e--start (lambda () (mu4e-search query))))))

(when (daemonp)
  (run-with-timer
   10 nil
   (lambda ()
     (require 'mu4e)
     (unless (and (fboundp 'mu4e-running-p) (mu4e-running-p))
       (mu4e t)))))

(provide 'mail-mod)
