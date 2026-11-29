;;; LaTeX compilation and in-Emacs PDF viewer -*- lexical-binding: t; -*-

(use-package doc-view
  :ensure nil
  :defer t
  :config
  (setq doc-view-resolution 180)
  (setq doc-view-continuous t))

(use-package pdf-tools
  :ensure t
  :defer t
  :init
  (pdf-loader-install t)
  :config
  (setq-default pdf-view-display-size 'fit-width)
  (setq pdf-sync-forward-display-action
        '((display-buffer-reuse-window display-buffer-in-direction)
          (direction . right)
          (window-width . 0.5))))


(defun my/latex--master-p (file)
  "Return non-nil if FILE contains a \\begin{document} line."
  (with-temp-buffer
    (insert-file-contents file)
    (goto-char (point-min))
    (re-search-forward "^[ \t]*\\\\begin{document}" nil t)))

(defun my/latex-master-file ()
  "Return the absolute path of the master .tex file for current buffer.
A file with \\begin{document} is its own master; a string `TeX-master'
wins next; otherwise the nearest parent directory holding a .tex file
with \\begin{document} (main.tex first) provides it."
  (let ((file (buffer-file-name)))
    (unless file
      (user-error "Current buffer is not visiting a file"))
    (setq file (expand-file-name file))
    (cond
     ((my/latex--master-p file) file)
     ((and (boundp 'TeX-master) (stringp TeX-master))
      (expand-file-name
       (if (string-suffix-p ".tex" TeX-master) TeX-master
         (concat TeX-master ".tex"))
       (file-name-directory file)))
     (t
      (let ((dir (file-name-directory file)) master)
        (while (and dir (not master))
          (let ((cands (directory-files dir t "\\.tex\\'")))
            (setq master
                  (seq-find #'my/latex--master-p
                            (append (seq-filter
                                     (lambda (f)
                                       (string= (file-name-nondirectory f)
                                                "main.tex"))
                                     cands)
                                    cands))))
          (let ((up (file-name-directory (directory-file-name dir))))
            (setq dir (unless (equal up dir) up))))
        (or master file))))))

(defun my/latex-get-pdf-file ()
  "Return path to the PDF built from the master file of current buffer."
  (concat (file-name-sans-extension (my/latex-master-file)) ".pdf"))

(defvar my/latex-error-last-pos nil
  "Last searched position in *latexmk-output* buffer.")

(defun my/latex-compile (&optional callback)
  "Compile current LaTeX file asynchronously via latexmk in background."
  (interactive)
  (let ((tex-file (my/latex-master-file)))
    (save-some-buffers t (lambda ()
                           (and buffer-file-name
                                (derived-mode-p 'tex-mode 'bibtex-mode))))
    (my/latex-compile-file tex-file callback)))

(defun my/latex-compile-file (tex-file &optional callback)
  "Compile TEX-FILE asynchronously via latexmk, then call CALLBACK."
  (setq my/latex-error-last-pos nil)
  (message "Compiling %s in background..." (file-name-nondirectory tex-file))
  (let* ((default-directory (file-name-directory tex-file))
         (out-buf (get-buffer-create "*latexmk-output*"))
         (cb callback)
         (proc (progn
                 (with-current-buffer out-buf
                   (let ((inhibit-read-only t))
                     (erase-buffer)
                     (compilation-mode)))
                 (start-process "latexmk-async" out-buf
                                "latexmk" "-pdf" "-interaction=nonstopmode" "-file-line-error" "-synctex=1"
                                tex-file))))
    (set-process-sentinel
     proc
     (lambda (_p event)
       (cond
        ((string-prefix-p "finished" event)
         (message "LaTeX compilation successful: %s"
                  (file-name-nondirectory (concat (file-name-sans-extension tex-file) ".pdf")))
         (when (and cb (functionp cb))
           (funcall cb)))
        ((string-prefix-p "exited abnormally" event)
         (message "LaTeX compilation failed. Press SPC l e to jump to error or SPC l l to view log.")))))))

(defun my/latex-show-log ()
  "Toggle display of the compilation output log buffer."
  (interactive)
  (let ((buf (get-buffer "*latexmk-output*")))
    (if (not buf)
        (message "No compilation log found.")
      (let ((win (get-buffer-window buf)))
        (if win
            (delete-window win)
          (pop-to-buffer buf))))))

(defvar my/latex-error-index 0
  "Index of the error shown last by `my/latex-next-error'.")

(defun my/latex-get-log-file ()
  "Return path to the compilation .log file for current buffer."
  (concat (file-name-sans-extension (my/latex-master-file)) ".log"))

(defun my/latex-parse-errors ()
  "Parse compilation errors from the .log file as (FILE LINE . MSG)."
  (let ((errors nil)
        (log-file (my/latex-get-log-file))
        (master-dir (file-name-directory (my/latex-master-file))))
    (when (and log-file (file-exists-p log-file))
      (with-temp-buffer
        (insert-file-contents log-file)
        ;; file-line-error:
        ;; /path/to/file.tex:<line>: <msg>
        ;; or file.tex:<line>: <msg>
        (goto-char (point-min))
        (while (re-search-forward "^\\([^:\n\r\t ]+\\.tex\\):\\([0-9]+\\): *\\([^\n\r]+\\)" nil t)
          (let ((file (expand-file-name (match-string 1) master-dir))
                (line (string-to-number (match-string 2)))
                (msg (string-trim (match-string 3))))
            (push (cons file (cons line msg)) errors)))
        ;; standard TeX: ! <msg> \n l.<line>
        (goto-char (point-min))
        (while (re-search-forward "^! *\\([^\n\r]+\\)\n+l\\.\\([0-9]+\\)" nil t)
          (let ((msg (string-trim (match-string 1)))
                (line (string-to-number (match-string 2))))
            (push (cons nil (cons line msg)) errors)))))
    (seq-uniq (nreverse errors)
              (lambda (a b) (and (equal (car a) (car b))
                                 (= (cadr a) (cadr b)))))))

(defun my/latex-next-error ()
  "Jump to the next compilation error in the current LaTeX buffer."
  (interactive)
  (let ((errors (my/latex-parse-errors)))
    (if (null errors)
        (message "✅ No LaTeX errors found in log.")
      (let* ((count (length errors))
             (idx (if (or (null my/latex-error-index) (>= my/latex-error-index count))
                      0
                    my/latex-error-index))
             (item (nth idx errors))
             (file (car item))
             (line (cadr item))
             (msg (cddr item)))
        (setq my/latex-error-index (1+ idx))
        (when (and file (file-exists-p file))
          (find-file file))
        (goto-char (point-min))
        (forward-line (1- line))
        (ignore-errors (recenter))
        (message "❌ [%d/%d] Line %d: %s" (1+ idx) count line msg)))))

(defun my/latex-view-pdf ()
  "Open or focus the compiled PDF in a right split window inside Emacs."
  (interactive)
  (let ((pdf-file (my/latex-get-pdf-file)))
    (if (not (and pdf-file (file-exists-p pdf-file)))
        (message "No PDF found. Compile first with SPC l a")
      (my/latex-view-pdf-file pdf-file))))

(defun my/latex-view-pdf-file (pdf-file)
  "Open or focus PDF-FILE in a right split window inside Emacs."
  (let* ((pdf-buffer (or (find-buffer-visiting pdf-file)
                         (find-file-noselect pdf-file)))
         (win (get-buffer-window pdf-buffer)))
    (with-current-buffer pdf-buffer
      (unless (derived-mode-p 'pdf-view-mode)
        (pdf-view-mode))
      (auto-revert-mode 1))
    (if win
        (select-window win)
      (let ((new-win (split-window-right)))
        (set-window-buffer new-win pdf-buffer)
        (select-window new-win)))))

(defun my/latex-compile-and-view ()
  "Compile document and open PDF in right split once compilation finishes."
  (interactive)
  (my/latex-compile #'my/latex-view-pdf))

(defun my/latex-quit-pdf ()
  "Close PDF viewer and delete the split window if multiple windows exist."
  (interactive)
  (if (> (count-windows) 1)
      (delete-window)
    (kill-current-buffer)))

(require 'latex-keys)

(provide 'latex-mod)
