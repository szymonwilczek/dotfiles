;;; LaTeX compilation and SyncTeX integration -*- lexical-binding: t; -*-

(require 'dbus nil t)

(defun my/latex--buffer-file ()
  "Return the visited file path of the current buffer or its base buffer."
  (buffer-file-name (or (buffer-base-buffer) (current-buffer))))

(defun my/latex--master-p (file)
  "Return non-nil if readable FILE contains a \\begin{document} line."
  (when (and file (file-regular-p file) (file-readable-p file))
    (with-temp-buffer
      (insert-file-contents file)
      (goto-char (point-min))
      (re-search-forward "^[ \t]*\\\\begin{document}" nil t))))

(defun my/latex-master-file ()
  "Return the absolute path of the master .tex file for current buffer.
A file with \\begin{document} is its own master; an existing string
`TeX-master' wins next; otherwise the nearest parent directory holding
a .tex file with \\begin{document} (main.tex first) provides it."
  (let ((file (my/latex--buffer-file)))
    (unless file
      (user-error "Current buffer is not visiting a file"))
    (setq file (expand-file-name file))
    (let ((tex-master-path
           (and (boundp 'TeX-master)
                (stringp TeX-master)
                (expand-file-name
                 (if (string-suffix-p ".tex" TeX-master) TeX-master
                   (concat TeX-master ".tex"))
                 (file-name-directory file)))))
      (cond
       ((my/latex--master-p file) file)
       ((and tex-master-path (file-exists-p tex-master-path)) tex-master-path)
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
          (or master file)))))))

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
                                (derived-mode-p 'LaTeX-mode 'TeX-latex-mode
                                                'latex-mode 'tex-mode
                                                'TeX-mode 'bibtex-mode))))
    (my/latex-compile-file tex-file callback)))

(defun my/latex-compile-file (tex-file &optional callback)
  "Compile TEX-FILE asynchronously via latexmk, then call CALLBACK."
  (unless (executable-find "latexmk")
    (user-error "latexmk executable not found in PATH"))
  (unless (and tex-file (file-exists-p tex-file))
    (user-error "LaTeX file does not exist: %s" tex-file))
  (let ((out-buf (get-buffer-create "*latexmk-output*")))
    (when-let* ((active (get-buffer-process out-buf)))
      (when (process-live-p active)
        (user-error "LaTeX compilation already in progress (SPC l l to view log)")))
    (setq my/latex-error-last-pos nil
          my/latex-error-index 0)
    (message "Compiling %s in background..." (file-name-nondirectory tex-file))
    (let* ((default-directory (file-name-directory (expand-file-name tex-file)))
           (cb callback))
      (with-current-buffer out-buf
        (let ((inhibit-read-only t))
          (erase-buffer)
          (compilation-mode)))
      (make-process
       :name "latexmk-async"
       :buffer out-buf
       :command (list "latexmk" "-pdf" "-interaction=nonstopmode"
                      "-file-line-error" "-synctex=1"
                      (expand-file-name tex-file))
       :noquery t
       :sentinel
       (lambda (p _event)
         (when (memq (process-status p) '(exit signal))
           (if (and (eq (process-status p) 'exit)
                    (zerop (process-exit-status p)))
               (progn
                 (message "LaTeX compilation successful: %s"
                          (file-name-nondirectory
                           (concat (file-name-sans-extension tex-file) ".pdf")))
                 (when (and cb (functionp cb))
                   (funcall cb)))
             (message "LaTeX compilation failed. Press SPC l e to jump to error or SPC l l to view log."))))))))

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

(defun my/latex--synctex-file (pdf-file)
  "Return path to existing SyncTeX data file for PDF-FILE, or nil."
  (let ((base (file-name-sans-extension pdf-file)))
    (seq-find #'file-exists-p
              (list (concat base ".synctex.gz")
                    (concat base ".synctex")))))

(defun my/latex--zathura-instance (pdf-file)
  "Return (PID . OPEN-PATH) for a running Zathura showing PDF-FILE, or nil."
  (when (featurep 'dbus)
    (let ((target (file-truename (expand-file-name pdf-file))))
      (ignore-errors
        (seq-some
         (lambda (name)
           (when (string-match "\\`org\\.pwmt\\.zathura\\.PID-\\([0-9]+\\)\\'" name)
             (let ((pid (match-string 1 name))
                   (open-file (dbus-get-property :session name
                                                 "/org/pwmt/zathura"
                                                 "org.pwmt.zathura"
                                                 "filename")))
               (when (and (stringp open-file)
                          (not (string-empty-p open-file))
                          (file-exists-p open-file)
                          (string= (file-truename open-file) target))
                 (cons pid open-file)))))
         (sort (copy-sequence (dbus-list-names :session)) #'string<))))))

(defun my/latex--sync-context ()
  "Capture current PDF path and source position for asynchronous SyncTeX."
  (let ((pdf (my/latex-get-pdf-file))
        (src (my/latex--buffer-file)))
    (list :pdf (expand-file-name pdf)
          :source (when src (expand-file-name src))
          :line (save-restriction (widen) (line-number-at-pos))
          :col (1+ (current-column)))))

(defun my/latex--zathura-forward-sync (ctx)
  "Open or forward-sync Zathura using captured context plist CTX."
  (unless (executable-find "zathura")
    (user-error "zathura executable not found in PATH"))
  (let* ((pdf (plist-get ctx :pdf))
         (src (plist-get ctx :source))
         (line (or (plist-get ctx :line) 1))
         (col (or (plist-get ctx :col) 1)))
    (unless (and pdf (file-exists-p pdf))
      (user-error "No PDF found (%s). Compile first with SPC l a" pdf))
    (let* ((canonical-pdf (file-truename pdf))
           (instance (my/latex--zathura-instance canonical-pdf))
           (target-pdf (or (cdr instance) canonical-pdf))
           (can-sync (and src
                          (string-match-p "\\.tex\\'" src)
                          (file-exists-p src)
                          (my/latex--synctex-file canonical-pdf)))
           (args (cond
                  ((and instance can-sync)
                   (list "--synctex-pid" (car instance)
                         "--synctex-forward"
                         (format "%d:%d:%s" line col (file-truename src))
                         target-pdf))
                  (can-sync
                   (list "--fork"
                         "--synctex-forward"
                         (format "%d:%d:%s" line col (file-truename src))
                         target-pdf))
                  (instance nil)
                  (t (list "--fork" target-pdf)))))
      (if (null args)
          (message "Zathura is already displaying %s"
                   (file-name-nondirectory target-pdf))
        (make-process
         :name "zathura-sync"
         :buffer nil
         :command (cons "zathura" args)
         :connection-type 'pipe
         :noquery t
         :sentinel
         (lambda (p _event)
           (when (and (eq (process-status p) 'exit)
                      (not (zerop (process-exit-status p))))
             (message "Zathura exited with status %d"
                      (process-exit-status p)))))))))

(defun my/latex-view-pdf ()
  "Open or forward-sync the compiled PDF in Zathura."
  (interactive)
  (my/latex--zathura-forward-sync (my/latex--sync-context)))

(defun my/latex-compile-and-view ()
  "Compile document in background and forward-sync Zathura on success."
  (interactive)
  (let ((ctx (my/latex--sync-context)))
    (my/latex-compile (lambda () (my/latex--zathura-forward-sync ctx)))))

(require 'latex-keys)

(provide 'latex-mod)
