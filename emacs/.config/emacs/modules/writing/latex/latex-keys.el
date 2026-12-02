;;; Keybindings for LaTeX -*- lexical-binding: t; -*-

(defun my/setup-latex-keys ()
  "Define LaTeX keybindings under SPC l."
  (when (fboundp 'general-define-key)
    (general-define-key
     :states '(normal visual motion)
     :keymaps '(LaTeX-mode-map latex-mode-map TeX-mode-map tex-mode-map)
     :prefix "SPC"
     "l"  '(:ignore t :which-key "LaTeX")
     "la" '(my/latex-compile-and-view :which-key "Compile & Sync Zathura")
     "lc" '(citar-insert-citation :which-key "Insert Citation (cite)")
     "lo" '(citar-open :which-key "Open Bibliography Paper / PDF")
     "lv" '(my/latex-view-pdf :which-key "View / Sync in Zathura")
     "le" '(my/latex-next-error :which-key "Next Compilation Error")
     "ll" '(my/latex-show-log :which-key "Toggle Compilation Log")
     "ln" '(LaTeX-environment :which-key "Insert Environment"))))

(with-eval-after-load 'tex (my/setup-latex-keys))
(with-eval-after-load 'latex (my/setup-latex-keys))
(add-hook 'LaTeX-mode-hook #'my/setup-latex-keys)
(add-hook 'latex-mode-hook #'my/setup-latex-keys)

(provide 'latex-keys)
