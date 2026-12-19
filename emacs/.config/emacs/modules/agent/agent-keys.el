;;; Keybindings for AI Agents -*- lexical-binding: t; -*-

(with-eval-after-load 'evil-keys
  (when (fboundp 'my/leader-def)
    (my/leader-def
      "a"  '(:ignore t :which-key "AI Agents")
      "ag"  '(my/agent-shell-gemini :which-key "Antigravity")
      "ac"  '(my/agent-shell-claude :which-key "Claude Code")
      "at"  '(my/agent-shell-toggle :which-key "Toggle Agent Split")
      "ae"  '(my/agent-edit-prompt :which-key "Edit Prompt in Buffer")
      "as"  '(:ignore t :which-key "agent-shell (ACP)")
      "asg" '(my/agent-acp-antigravity :which-key "Antigravity (agent-shell)")
      "asc" '(my/agent-acp-claude :which-key "Claude Code (agent-shell)")
      "ast" '(my/agent-acp-toggle :which-key "Toggle agent-shell Split")
      "ask" '(my/agent-acp-kill :which-key "Kill agent-shell Session")
      "asn" '(my/agent-acp-new-session :which-key "New agent-shell Session")
      "asb" '(agent-shell-buffers :which-key "agent-shell Buffers")
      "asp" '(agent-shell-prompt-compose :which-key "Compose Prompt (viewport)"))))

(provide 'agent-keys)
