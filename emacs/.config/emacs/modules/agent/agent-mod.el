;;; AI Agents integration -*- lexical-binding: t; -*-

(require 'cl-lib)

(defvar my/agent-split-ratio 0.60
  "Ratio of the main (left) window width when opening an AI agent split.")

(defvar my/agent-active-name "Antigravity"
  "Name of the last activated AI agent.")

(defun my/agent-window-p (window)
  "Return non-nil if WINDOW shows an AI agent terminal."
  (my/agent-related-buffer-p (window-buffer window)))

(defun my/agent-keep-companion (window frame-too)
  "Return nil if deleting WINDOW would leave only agent windows behind.
FRAME-TOO non-nil means WINDOW goes with its whole frame, which is fine.
This runs on `window-deletable-functions'."
  (or frame-too
      (my/agent-window-p window)
      (seq-some (lambda (other)
                  (and (not (eq other window))
                       (not (my/agent-window-p other))))
                (window-list (window-frame window) 'nomini))))

(add-hook 'window-deletable-functions #'my/agent-keep-companion)

(defun my/agent-get-or-create-window ()
  "Get or create a dedicated right-hand split window.
`delete-other-windows' leaves a new one in place."
  (let ((agent-win (cl-find-if #'my/agent-window-p (window-list))))
    (or agent-win
        (let* ((root (frame-root-window))
               (target-width (max 20 (floor (* (window-total-width root) my/agent-split-ratio))))
               (new-win (split-window root target-width 'right)))
          (set-window-parameter new-win 'no-delete-other-windows t)
          new-win))))

(defun my/agent--show (window buffer)
  "Show BUFFER in the agent WINDOW and dedicate WINDOW to it."
  (set-window-dedicated-p window nil)
  (set-window-buffer window buffer)
  (set-window-dedicated-p window t)
  (set-window-prev-buffers window nil)
  (set-window-next-buffers window nil))

(defun my/agent-skip-buffer-p (_window buffer _bury-or-kill)
  "Non-nil for an agent BUFFER, which lives only in its own split.
The `switch-to-prev-buffer-skip' function: a window whose buffer goes
away never falls back to an agent."
  (string-prefix-p "*agent-" (buffer-name buffer)))

(setq switch-to-prev-buffer-skip #'my/agent-skip-buffer-p)

(defun my/agent-window-selected-p (&rest _)
  "Non-nil when the selected window is an agent split.
A `display-buffer-alist' condition."
  (my/agent-window-p (selected-window)))

;; What is opened from the agent split goes to the window beside it
(add-to-list 'display-buffer-alist
             '(my/agent-window-selected-p
               (display-buffer-reuse-window display-buffer-use-some-window)
               (inhibit-same-window . t)))

(defun my/agent--ghostel-buffer-name-fn (title)
  "Prevent ghostel from renaming agent buffers (*agent-*) on terminal TITLE updates."
  (if (my/agent-related-buffer-p)
      nil
    (and (fboundp 'ghostel-buffer-name-by-title)
         (ghostel-buffer-name-by-title title))))

(with-eval-after-load 'ghostel
  (setq ghostel-buffer-name-function #'my/agent--ghostel-buffer-name-fn))

(defun my/agent-buffer-name (name)
  "Return the buffer name of agent NAME for the current perspective.
Each perspective gets its own agent; without `persp-mode' there is one."
  (let ((base (downcase (replace-regexp-in-string "[^a-zA-Z0-9]" "-" name))))
    (if (bound-and-true-p persp-mode)
        (format "*agent-%s<%s>*" base (persp-current-name))
      (format "*agent-%s*" base))))

(defvar-local my/agent-type nil
  "Lowercase name of the AI agent in this buffer, e.g. \"claude\".")

(defun my/agent-open (name command-name &optional args)
  "Open or switch to an agent buffer with NAME running COMMAND-NAME with ARGS.
Working directory is automatically set to the project root of the current buffer."
  (require 'ghostel)
  (setq my/agent-active-name name)
  (let* ((target-dir (my/project-root-dwim default-directory))
         (buf-name (my/agent-buffer-name name))
         (cmd (or (executable-find command-name)
                  (executable-find (expand-file-name command-name "~/.local/bin"))
                  (executable-find (expand-file-name command-name "~/.npm-global/bin"))
                  command-name))
         (existing (get-buffer buf-name))
         (right-win (my/agent-get-or-create-window)))
    (select-window right-win)
    (if (and existing
             (buffer-live-p existing)
             (or (get-buffer-process existing)
                 (with-current-buffer existing
                   (and (boundp 'ghostel--process) (process-live-p ghostel--process)))))
        (my/agent--show right-win existing)
      (let ((buf (get-buffer-create buf-name)))
        (my/agent--show right-win buf)
        (with-current-buffer buf
          (setq default-directory target-dir)
          (setq-local ghostel-buffer-name-function nil)
          (setq-local my/agent-buffer-p t)
          (setq-local my/agent-type (downcase name))
          (setq-local display-line-numbers nil)
          (display-line-numbers-mode -1))
        (let ((process-environment (append '("TERM=xterm-256color") process-environment))
              (exec-path (append (list (expand-file-name "~/.local/bin")
                                       (expand-file-name "~/.npm-global/bin"))
                                 exec-path)))
          (ghostel-exec buf cmd args))
        (with-current-buffer buf
          (setq-local ghostel-buffer-name-function nil)
          (setq-local my/agent-buffer-p t)
          (setq-local my/agent-type (downcase name))
          (setq-local display-line-numbers nil)
          (display-line-numbers-mode -1)
          (unless (string= (buffer-name) buf-name)
            (rename-buffer buf-name t)))))
    (my/agent-update-usage-async)))

;; Auto-close split window on agent exit
(defun my/agent-cleanup-on-exit (buf _event)
  "Close the agent split window when process exits.
This runs before ghostel kills BUF, which then shows another buffer in
any window left showing it."
  (when (and buf (buffer-live-p buf))
    (when (my/agent-related-buffer-p buf)
      (dolist (win (get-buffer-window-list buf nil t))
        (when (eq (window-deletable-p win) t)
          (delete-window win))))))

(with-eval-after-load 'ghostel
  (add-hook 'ghostel-exit-functions #'my/agent-cleanup-on-exit))

(defun my/agent-shell-gemini ()
  "Start or switch to Antigravity in right split."
  (interactive)
  (my/agent-open "Antigravity" "agy"))

(defun my/agent-shell-claude ()
  (interactive)
  (my/agent-open "Claude" "claude" '("--settings" "{\"tui\":\"default\"}")))

(defun my/agent-shell-select ()
  "Interactively choose from the AI agents and open in right split."
  (interactive)
  (let* ((choices '("Antigravity" "Claude Code"))
         (choice (completing-read "Select AI Agent: " choices nil t)))
    (pcase choice
      ("Antigravity" (my/agent-shell-gemini))
      ("Claude Code" (my/agent-shell-claude)))))

(defun my/agent-shell-toggle ()
  "Toggle visibility of active agent split."
  (interactive)
  (let* ((all-wins (window-list))
         (agent-win (cl-find-if #'my/agent-window-p all-wins)))
    (if agent-win
        (delete-window agent-win)
      (pcase my/agent-active-name
        ("Claude"          (my/agent-shell-claude))
        ("Claude-ACP"      (my/agent-acp-claude))
        ("Antigravity-ACP" (my/agent-acp-antigravity))
        (_                 (my/agent-shell-gemini))))))

(defface my/agent-prompt-header
  '((t :inherit (bold font-lock-function-name-face header-line)))
  "Face for the header line of the *agent-prompt* buffer.")

(defun my/agent-edit-prompt ()
  "Draft a prompt in a dedicated bottom split under the agent chat window.
Leaves the chat history visible above. Resizable via mouse / window splits.
Press C-c C-c to submit to the agent, or C-c C-k to cancel."
  (interactive)
  (let* ((orig-buf (current-buffer))
         (agent-win (selected-window)))
    (unless (my/agent-related-buffer-p orig-buf)
      (user-error "Current buffer is not an AI agent terminal"))
    ;; if prompt window is already open -> focus it
    (let* ((existing-buf (get-buffer "*agent-prompt*"))
           (existing-win (and existing-buf (get-buffer-window existing-buf t))))
      (if (and existing-win (window-live-p existing-win))
          (select-window existing-win)
        (let* ((split-height (max 7 (floor (* (window-total-height agent-win) 0.35))))
               (prompt-win (split-window agent-win (- split-height) 'below))
               (prompt-buf (get-buffer-create "*agent-prompt*")))
          (with-current-buffer prompt-buf
            (erase-buffer)
            (text-mode)
            (setq-local header-line-format
                        (propertize " [Prompt] C-c C-c: Submit | C-c C-k: Cancel | Drag border to resize "
                                    'face 'my/agent-prompt-header))
            (use-local-map (make-sparse-keymap))
            (set-keymap-parent (current-local-map) text-mode-map)
            (define-key (current-local-map) (kbd "C-c C-c")
                        (lambda ()
                          (interactive)
                          (let ((text (buffer-string)))
                            (when (window-live-p (selected-window))
                              (delete-window (selected-window)))
                            (when (get-buffer "*agent-prompt*")
                              (kill-buffer "*agent-prompt*"))
                            (when (and (window-live-p agent-win) (buffer-live-p orig-buf))
                              (select-window agent-win)
                              (with-current-buffer orig-buf
                                (when (and text (not (string-blank-p text)))
                                  (ghostel-paste-string (string-trim text))
                                  (ghostel--send-encoded "enter" "")))))))
            (define-key (current-local-map) (kbd "C-c C-k")
                        (lambda ()
                          (interactive)
                          (when (window-live-p (selected-window))
                            (delete-window (selected-window)))
                          (when (get-buffer "*agent-prompt*")
                            (kill-buffer "*agent-prompt*"))
                          (when (and (window-live-p agent-win) (buffer-live-p orig-buf))
                            (select-window agent-win)))))
          (set-window-buffer prompt-win prompt-buf)
          (select-window prompt-win)
          (when (fboundp 'evil-insert-state)
            (evil-insert-state 1)))))))

(defvar my/agent-claude-quota-data nil
  "Alist of Claude quota data: ((5h-util . N) (5h-reset . S) (7d-util . N) (7d-reset . S)).")

(defvar my/agent-antigravity-quota-data nil
  "Alist of Antigravity quota data for Gemini and 3P models.")

(defvar my/agent-usage-timer nil
  "Timer that refreshes agent usage every minute.")

(defun my/agent-buffer-type (&optional buffer)
  "Return agent type symbol for BUFFER ('claude, 'antigravity, etc.)."
  (let* ((buf (or buffer (current-buffer)))
         (name (downcase (buffer-name buf))))
    (with-current-buffer buf
      (or (and (bound-and-true-p my/agent-type) (intern (downcase (format "%s" my/agent-type))))
          (cond
           ((string-match-p "claude" name) 'claude)
           ((string-match-p "antigravity\\|agy" name) 'antigravity)
           ((my/agent-related-buffer-p buf) 'generic)
           (t nil))))))


(defun my/agent--live-buffer-p (type)
  "Return non-nil if an agent buffer of TYPE ('claude, 'antigravity) is open with a live process."
  (cl-some (lambda (b)
             (when (eq (my/agent-buffer-type b) type)
               (and (buffer-live-p b)
                    (or (get-buffer-process b)
                        (with-current-buffer b
                          (or (and (boundp 'ghostel--process)
                                   (process-live-p ghostel--process))
                              (derived-mode-p 'agent-shell-mode)))))))
           (buffer-list)))

(defun my/agent--get-claude-token ()
  "Extract current OAuth accessToken from ~/.claude/.credentials.json."
  (let ((cred-file (expand-file-name "~/.claude/.credentials.json")))
    (when (file-readable-p cred-file)
      (ignore-errors
        (let* ((json (json-parse-string (with-temp-buffer
                                          (insert-file-contents cred-file)
                                          (buffer-string))
                                        :object-type 'alist))
               (oauth (alist-get 'claudeAiOauth json)))
          (alist-get 'accessToken oauth))))))

(defun my/agent-claude-update-usage-async ()
  "Asynchronously fetch 5h and weekly usage from official Anthropic API."
  (when (and (my/agent--live-buffer-p 'claude)
             (not (process-live-p (get-process "agent-claude-usage-fetch"))))
    (let ((token (my/agent--get-claude-token)))
      (when token
        (make-process
         :name "agent-claude-usage-fetch"
         :buffer (generate-new-buffer " *agent-claude-usage-temp*")
         :command (list "curl" "-s" "-m" "5"
                        "-H" (format "Authorization: Bearer %s" token)
                        "-H" "User-Agent: claude-code"
                        "https://api.anthropic.com/api/oauth/usage")
         :sentinel (lambda (proc _event)
                     (when (eq (process-status proc) 'exit)
                       (unwind-protect
                           (when (= (process-exit-status proc) 0)
                             (with-current-buffer (process-buffer proc)
                               (goto-char (point-min))
                               (ignore-errors
                                 (let* ((json (json-parse-buffer :object-type 'alist :array-type 'list))
                                        (fh (alist-get 'five_hour json))
                                        (sd (alist-get 'seven_day json))
                                        (u5 (and fh (alist-get 'utilization fh)))
                                        (r5 (and fh (alist-get 'resets_at fh)))
                                        (u7 (and sd (alist-get 'utilization sd)))
                                        (r7 (and sd (alist-get 'resets_at sd))))
                                   (when (and u5 u7)
                                     (setq my/agent-claude-quota-data
                                           `((5h-util . ,(round u5))
                                             (5h-reset . ,r5)
                                             (7d-util . ,(round u7))
                                             (7d-reset . ,r7)))
                                     (force-mode-line-update t))))))
                         (when (buffer-live-p (process-buffer proc))
                           (kill-buffer (process-buffer proc)))))))))))

(defun my/agent-update-usage-async ()
  "Dispatch usage update for active agent types if any agent buffer is open."
  (when (my/agent--live-buffer-p 'claude)
    (my/agent-claude-update-usage-async)))

(unless my/agent-usage-timer
  (setq my/agent-usage-timer
        (run-with-timer 0 60 #'my/agent-update-usage-async)))

(defvar my/agent--last-focus-update-time 0
  "Timestamp of the last focus-triggered quota update to prevent flooding.")

(defun my/agent--on-focus-change (&optional frame-or-window)
  "Trigger instant single-shot quota refresh when focusing an agent buffer."
  (let* ((win (if (windowp frame-or-window) frame-or-window (selected-window)))
         (buf (and (window-live-p win) (window-buffer win)))
         (type (and buf (my/agent-buffer-type buf)))
         (now (float-time)))
    (when (and (eq type 'claude)
               (eq win (selected-window))
               (> (- now my/agent--last-focus-update-time) 2.0))
      (setq my/agent--last-focus-update-time now)
      (my/agent-claude-update-usage-async))))

(add-hook 'window-selection-change-functions #'my/agent--on-focus-change)

;;; ACP integration
(declare-function agent-shell-buffers "agent-shell")
(declare-function agent-shell-cwd "agent-shell-project")
(declare-function agent-shell-get-config "agent-shell")
(declare-function agent-shell-quote-region "agent-shell")
(declare-function agent-shell--start "agent-shell")
(declare-function agent-shell-antigravity-make-agent-config "agent-shell-antigravity")
(declare-function agent-shell-anthropic-make-claude-code-config "agent-shell-anthropic")
(declare-function shell-maker-point-at-last-prompt-p "shell-maker")

(defun my/agent-shell--buffer-p (buffer-or-name _action)
  "Return non-nil if BUFFER-OR-NAME belongs to `agent-shell'."
  (when-let* ((buf (get-buffer buffer-or-name)))
    (with-current-buffer buf
      (derived-mode-p 'agent-shell-mode
                      'agent-shell-viewport-view-mode
                      'agent-shell-viewport-edit-mode
                      'agent-shell-diff-mode))))

;; route every agent-shell buffer into my right split
(add-to-list 'display-buffer-alist
             '(my/agent-shell--buffer-p
               (my/agent-shell--display-action)))

(defun my/agent-shell--display-action (buffer _alist)
  "Display `agent-shell' BUFFER in the dedicated right-hand agent split."
  (let ((win (my/agent-get-or-create-window)))
    (my/agent--show win buffer)
    win))

(defun my/agent-shell--on-kill-buffer ()
  "Close the agent split window when an `agent-shell' buffer is killed."
  (my/agent-cleanup-on-exit (current-buffer) nil))

(defun my/agent-shell--setup-buffer ()
  "Configure `agent-shell-mode' buffer to integrate with agent split and modeline."
  (setq-local my/agent-buffer-p t)
  (setq-local agent-shell-buffer-name-format 'fixed)
  (setq-local shell-maker-prompt-before-killing-buffer nil)
  (setq-local display-line-numbers nil)
  (display-line-numbers-mode -1)
  (setq-local global-hl-line-mode nil)
  (setq-local scroll-margin 0)
  (add-hook 'kill-buffer-hook #'my/agent-shell--on-kill-buffer nil t)
  (when (fboundp 'agent-shell-get-config)
    (let ((id (map-elt (agent-shell-get-config (current-buffer)) :identifier)))
      (setq-local my/agent-type
                  (pcase id
                    ('antigravity "antigravity")
                    ('claude-code "claude")
                    (_ "generic"))))))

(defun my/agent-shell--goto-prompt-if-outside (&optional beg-of-prompt)
  "Jump to the live prompt if point is currently in read-only history.
When BEG-OF-PROMPT is non-nil, land at the start of the prompt input."
  (when (and (derived-mode-p 'agent-shell-mode)
             (not (shell-maker-point-at-last-prompt-p)))
    (goto-char (point-max))
    (when beg-of-prompt
      (comint-bol))))

(defun my/agent-shell-insert-dwim ()
  "Enter Evil insert state; jump to the live prompt if outside it."
  (interactive)
  (my/agent-shell--goto-prompt-if-outside)
  (evil-insert-state 1))

(defun my/agent-shell-append-dwim ()
  "Append in Evil insert state; jump to the live prompt if outside it."
  (interactive)
  (if (and (derived-mode-p 'agent-shell-mode)
           (not (shell-maker-point-at-last-prompt-p)))
      (progn
        (goto-char (point-max))
        (evil-insert-state 1))
    (call-interactively #'evil-append)))

(defun my/agent-shell-insert-line-dwim ()
  "Insert at start of prompt input; jump to the live prompt if outside it."
  (interactive)
  (my/agent-shell--goto-prompt-if-outside t)
  (call-interactively #'evil-insert-line))

(defun my/agent-shell-append-line-dwim ()
  "Append at end of prompt input; jump to the live prompt if outside it."
  (interactive)
  (my/agent-shell--goto-prompt-if-outside)
  (call-interactively #'evil-append-line))

(defun my/agent-shell-visual-quote ()
  "Quote active visual selection into prompt and enter insert state.
When already inside the live prompt, fall back to `evil-replace'."
  (interactive)
  (if (and (derived-mode-p 'agent-shell-mode)
           (not (shell-maker-point-at-last-prompt-p)))
      (progn
        (call-interactively #'agent-shell-quote-region)
        (when (evil-visual-state-p)
          (evil-exit-visual-state))
        (evil-insert-state 1))
    (call-interactively #'evil-replace)))

(use-package agent-shell
  :ensure t
  :defer t
  :custom
  (agent-shell-cwd-function #'my/project-root-dwim)
  (agent-shell-display-action (list #'my/agent-shell--display-action))
  (agent-shell-file-display-action
   '((display-buffer-reuse-window display-buffer-use-some-window)
     (inhibit-same-window . t)))
  (agent-shell-header-style 'text)
  (agent-shell-buffer-name-format 'fixed)
  (agent-shell-highlight-blocks t)
  (agent-shell-show-session-id nil)
  (agent-shell-show-welcome-message nil)
  (agent-shell-user-message-expand-by-default t)
  (agent-shell-session-restore-verbosity 'full)
  (agent-shell-transcript-file-path-function nil)
  :config
  (add-hook 'agent-shell-mode-hook #'my/agent-shell--setup-buffer)

  ;; Evil integration
  (with-eval-after-load 'evil
    (evil-define-key* '(insert normal visual motion emacs) agent-shell-mode-map
      (kbd "C-w")     evil-window-map
      (kbd "C-c C-k") #'my/agent-acp-kill)
    (evil-define-key* 'insert agent-shell-mode-map
      (kbd "RET")        #'agent-shell-submit
      (kbd "<return>")   #'agent-shell-submit
      (kbd "S-<return>") #'newline
      (kbd "C-<return>") #'newline
      (kbd "M-RET")      #'newline
      (kbd "M-<return>") #'newline)
    (evil-define-key* 'normal agent-shell-mode-map
      [remap evil-insert]      #'my/agent-shell-insert-dwim
      [remap evil-append]      #'my/agent-shell-append-dwim
      [remap evil-insert-line] #'my/agent-shell-insert-line-dwim
      [remap evil-append-line] #'my/agent-shell-append-line-dwim
      "i"                      #'my/agent-shell-insert-dwim
      "a"                      #'my/agent-shell-append-dwim
      "I"                      #'my/agent-shell-insert-line-dwim
      "A"                      #'my/agent-shell-append-line-dwim)
    (evil-define-key* 'visual agent-shell-mode-map
      "r" #'my/agent-shell-visual-quote)

    (with-eval-after-load 'agent-shell-diff
      (evil-define-key* '(normal motion emacs) agent-shell-diff-mode-map
        (kbd "C-w") evil-window-map))

    (with-eval-after-load 'agent-shell-viewport
      (evil-define-key* '(insert normal visual motion emacs) agent-shell-viewport-edit-mode-map
        (kbd "C-w") evil-window-map)
      (evil-define-key* '(insert normal visual motion emacs) agent-shell-viewport-view-mode-map
        (kbd "C-w") evil-window-map))))

(defun my/agent-acp--buffer-name (name)
  "Return dedicated buffer name for `agent-shell' NAME in current perspective.
Uses the same `*agent-<name><proj>*' convention as Ghostel, falling back
to `*agent-<name>-acp<proj>*' only if a live Ghostel buffer owns that name."
  (let ((primary (my/agent-buffer-name name)))
    (if-let* ((existing (get-buffer primary))
              ((with-current-buffer existing (derived-mode-p 'ghostel-mode))))
        (my/agent-buffer-name (concat name "-acp"))
      primary)))

(defun my/agent-acp--find-buffer (identifier dir)
  "Return existing `agent-shell' buffer for IDENTIFIER in DIR, or nil."
  (let ((target (file-truename (expand-file-name dir))))
    (cl-find-if
     (lambda (buf)
       (and (buffer-live-p buf)
            (with-current-buffer buf
              (and (derived-mode-p 'agent-shell-mode)
                   (eq (map-elt (agent-shell-get-config buf) :identifier) identifier)
                   (string= (file-truename (expand-file-name (agent-shell-cwd)))
                            target)))))
     (agent-shell-buffers))))

(defun my/agent-acp--kill-buffer-quietly (buf)
  "Kill `agent-shell' buffer BUF without process exit prompts."
  (when (and buf (buffer-live-p buf))
    (with-current-buffer buf
      (setq-local shell-maker-prompt-before-killing-buffer nil))
    (when-let* ((proc (get-buffer-process buf)))
      (set-process-query-on-exit-flag proc nil))
    (let ((kill-buffer-query-functions
           (remq 'agent-shell--prompt-queue-confirm-kill-buffer
                 kill-buffer-query-functions)))
      (kill-buffer buf))))

(defun my/agent-acp--open (active-name base-name identifier config-fn &optional new-session)
  "Open or reuse the single `agent-shell' buffer for IDENTIFIER in the right split.
ACTIVE-NAME updates `my/agent-active-name'.  BASE-NAME names the buffer
(`*agent-BASE-NAME<persp>*').  CONFIG-FN builds the agent config.
With non-nil NEW-SESSION, replace the existing buffer with a fresh session."
  (require 'agent-shell)
  (setq my/agent-active-name active-name)
  (let* ((target-dir (my/project-root-dwim default-directory))
         (buf-name (my/agent-acp--buffer-name base-name))
         (existing (or (when-let* ((b (get-buffer buf-name)))
                         (and (with-current-buffer b (derived-mode-p 'agent-shell-mode))
                              b))
                       (my/agent-acp--find-buffer identifier target-dir))))
    (when (and new-session existing)
      (my/agent-acp--kill-buffer-quietly existing)
      (setq existing nil))
    (when (and (not new-session) existing (not (string= (buffer-name existing) buf-name)))
      (with-current-buffer existing
        (setq-local agent-shell-buffer-name-format 'fixed)
        (rename-buffer buf-name t)))
    (let* ((buf (or existing
                    (let ((default-directory target-dir))
                      (agent-shell--start :config (funcall config-fn)
                                          :cwd target-dir
                                          :buffer-name buf-name
                                          :fixed-buffer-name t
                                          :no-focus t
                                          :new-session t))))
           (right-win (my/agent-get-or-create-window)))
      (select-window right-win)
      (my/agent--show right-win buf)
      (my/agent-update-usage-async)
      buf)))

(defun my/agent-acp-antigravity (&optional arg)
  "Open or switch to Antigravity in `agent-shell' (right split).
With prefix argument ARG, start a fresh session in the same buffer."
  (interactive "P")
  (require 'agent-shell-antigravity)
  (my/agent-acp--open "Antigravity-ACP"
                      "Antigravity"
                      'antigravity
                      #'agent-shell-antigravity-make-agent-config
                      arg))

(defun my/agent-acp-claude (&optional arg)
  "Open or switch to Claude Code in `agent-shell' (right split).
With prefix argument ARG, start a fresh session in the same buffer."
  (interactive "P")
  (require 'agent-shell-anthropic)
  (my/agent-acp--open "Claude-ACP"
                      "Claude"
                      'claude-code
                      #'agent-shell-anthropic-make-claude-code-config
                      arg))

(defun my/agent-acp-new-session ()
  "Start a fresh `agent-shell' session in the dedicated agent buffer."
  (interactive)
  (let* ((choices '("Antigravity" "Claude Code"))
         (choice (completing-read "New agent-shell session: " choices nil t)))
    (pcase choice
      ("Antigravity" (my/agent-acp-antigravity t))
      ("Claude Code" (my/agent-acp-claude t)))))

(defun my/agent-acp-toggle ()
  "Toggle the `agent-shell' split window."
  (interactive)
  (unless (member my/agent-active-name '("Antigravity-ACP" "Claude-ACP"))
    (setq my/agent-active-name "Antigravity-ACP"))
  (my/agent-shell-toggle))

(defun my/agent-acp-kill ()
  "Kill the active `agent-shell' session buffer and close its split window."
  (interactive)
  (require 'agent-shell)
  (let* ((target-dir (my/project-root-dwim default-directory))
         (buf (cond
               ((derived-mode-p 'agent-shell-mode) (current-buffer))
               ((string= my/agent-active-name "Claude-ACP")
                (my/agent-acp--find-buffer 'claude-code target-dir))
               ((string= my/agent-active-name "Antigravity-ACP")
                (my/agent-acp--find-buffer 'antigravity target-dir))
               (t (or (my/agent-acp--find-buffer 'antigravity target-dir)
                      (my/agent-acp--find-buffer 'claude-code target-dir)
                      (car (agent-shell-buffers)))))))
    (if (and buf (buffer-live-p buf))
        (progn
          (when-let* ((proc (get-buffer-process buf)))
            (set-process-query-on-exit-flag proc nil))
          (kill-buffer buf)
          (message "Closed agent-shell session"))
      (user-error "No active agent-shell session to close"))))

(require 'agent-keys)

(provide 'agent-mod)
