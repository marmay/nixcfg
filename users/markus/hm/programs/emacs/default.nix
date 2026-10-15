{ config, lib, pkgs, ... }:
{
  config = {
    fonts.fontconfig.enable = true;

    home.packages = with pkgs; [
      fira-code
      fira-code-symbols
    ];

    services.emacs = {
      enable = true;
      startWithUserSession = "graphical";
      client.enable = true;
      defaultEditor = true;
    };

    programs.emacs = {
      package = pkgs.emacs;

      extraPackages = epkgs: [
        epkgs.bind-key
        epkgs.company
        epkgs.epresent
        epkgs.evil
        epkgs.evil-org
        epkgs.evil-collection
        epkgs.fira-code-mode
        epkgs.flycheck
        epkgs.haskell-mode
        epkgs.helm
        epkgs.lsp-ui
        epkgs.lsp-mode
        epkgs.lsp-haskell
        epkgs.lsp-treemacs
        epkgs.magit
        epkgs.org
        epkgs.org-roam
        epkgs.org-roam-ui
	epkgs.pdf-tools
        epkgs.quelpa
        epkgs.quelpa-use-package
	epkgs.tempel
        epkgs.treemacs
        epkgs.treemacs-evil
        epkgs.use-package
	epkgs.citar
	epkgs.citar-org-roam
	(epkgs.callPackage ./minuet-ai.el.nix {})
      ];
      extraConfig = ''
        (setq inhibit-startup-message 1)

        (scroll-bar-mode -1)
        (tool-bar-mode -1)
        (tooltip-mode -1)
        (set-fringe-mode 10)

        (menu-bar-mode -1)

        (eval-when-compile
          (require 'use-package))
        (use-package bind-key
          :ensure t
          :config
            (add-to-list 'same-window-buffer-names "*Personal Keybindings*"))
        (use-package quelpa
          :ensure t
          :config
          (setq quelpa-update-melpa-p nil))
        (use-package quelpa-use-package
          :ensure t)
        (use-package pdf-tools
          :ensure t
	  :after evil-collection
          :magic ("%PDF" . pdf-view-mode)
	  :config
            (pdf-tools-install)
            (setq pdf-view-display-size 'fit-page)
            (add-hook 'pdf-view-mode-hook (lambda () (auto-revert-mode 1)))
            ;; Ensure Evil window management keybindings work in pdf-view-mode
            (with-eval-after-load 'evil
              (evil-set-initial-state 'pdf-view-mode 'normal)
              (evil-define-key* 'normal pdf-view-mode-map
                (kbd "C-w h") #'evil-window-left
                (kbd "C-w l") #'evil-window-right
                (kbd "C-w j") #'evil-window-down
                (kbd "C-w k") #'evil-window-up
                (kbd "C-w w") #'evil-window-next
                (kbd "C-w o") #'delete-other-windows)))
        (use-package helm
          :bind  ("M-x" . helm-M-x)
                 ("M-y" . helm-show-kill-ring)
                 ("C-x b" . helm-mini))
        (use-package helm-files
          :bind ("C-x C-f" . helm-find-files))
        (use-package flycheck
          :ensure t
          :init (global-flycheck-mode)
          :config
            ;; flycheck's org-lint checker crashes with org 9.8 (wrong-type-argument);
            ;; roam buffers get their diagnostics through flymake anyway.
            (add-to-list 'flycheck-disabled-checkers 'org-lint)
            (add-to-list 'display-buffer-alist
             `(,(rx bos "*Flycheck errors*" eos)
              (display-buffer-reuse-window
               display-buffer-in-side-window)
              (side            . bottom)
              (reusable-frames . visible)
              (window-height   . 0.15))))
        (use-package company
          :after lsp-mode
          :hook (prog-mode . company-mode)
                (org-mode . company-mode)
          :bind (:map company-active-map
                 ("C-n" . company-select-next)
                 ("C-p" . company-select-previous))
          :config
            (setq company-idle-delay 0.3)
            (global-company-mode t))
        (use-package org
          :mode (("org$" . org-mode))
          :ensure org-mode
          :bind (("C-c l" . org-store-link))
          :config
            (add-hook 'org-mode-hook 'display-line-numbers-mode)
            ;; Links to org headlines (e.g. from roam dailies) use id: links and
            ;; create the ID on demand, also inside capture templates (%a).
            (require (quote org-id))
            (setq org-id-link-to-org-use-id t)
            (progn
              (load-library "find-lisp")
              (setq org-agenda-files
                 (find-lisp-find-files "/home/markus/org" "\.org$"))
              (setq org-agenda-skip-deadline-prewarning-if-scheduled t)
              (setq org-agenda-skip-function '(org-agenda-skip-entry-if 'todo '("GEPLANT" "GEHALTEN" "DONE")))
	      (setq org-enforce-todo-dependencies t)
	      (setq org-agenda-dim-blocked-tasks t)
              (setq org-agenda-custom-commands
                    `(;; match those tagged with :inbox:, are not scheduled, are not DONE.
                      ("ii" "unscheduled tasks" tags "-SCHEDULED={.+}-DEADLINE={.+}/!+TODO|+STARTED|+WAITING")))
	    )
            (org-babel-do-load-languages
             'org-babel-load-languages
             '((haskell . t) (shell . t) (emacs-lisp . t)))
            (with-eval-after-load 'ob-haskell
              (defun org-babel-load-session:haskell (session body params)
                "Load BODY into SESSION by sending :load to GHCi.
                 Replaces the stock version, which calls `inferior-haskell-load-file',
                 a function current haskell-mode no longer provides."
                (save-window-excursion
                  (org-babel-prep-session:haskell session params)
                  (let ((buffer (org-babel-haskell-initiate-session session params))
                        (load-file (concat (org-babel-temp-file "haskell-load-") ".hs")))
                    (with-temp-file load-file (insert body))
                    (org-babel-comint-in-buffer buffer
                      (goto-char (process-mark (get-buffer-process buffer)))
                      (insert (format ":load \"%s\"" load-file))
                      (comint-send-input nil t))
                    buffer))))
            (setq haskell-process-args-cabal-repl
                  '("--ghc-option=-ferror-spans"
                    "--repl-options=-Wwarn -Wno-missing-home-modules"))
          )
        (use-package org-roam
          :ensure t
	  :demand t
          :custom
          (org-roam-directory (file-truename "~/roam/"))
          :bind (("C-c n l" . org-roam-buffer-toggle)
                 ("C-c n f" . org-roam-node-find)
                 ("C-c n g" . org-roam-graph)
                 ("C-c n i" . org-roam-node-insert)
                 ("C-c n c" . org-roam-capture)
                 ;; Dailies
                 ("C-c n j" . org-roam-dailies-capture-today))
          :config
          ;; If you're using a vertical completion framework, you might want a more informative completion interface
          (setq org-roam-database-connector 'sqlite-builtin)
          (org-roam-db-autosync-mode)
          (add-to-list 'org-roam-capture-templates
            '("d" "default" plain "%?"
              :target (file+head "%<%Y%m%d%H%M%S>-''${slug}.org"
                                 "#+title: ''${title}\n")
              :unnarrowed t))
          (add-to-list 'org-roam-capture-templates
             '("r" "reference" plain "%?"
              :target (file+head "refs/''${citar-citekey}.org"
                                 ":PROPERTIES:\n:AUTHORS: ''${citar-author}\n:YEAR: ''${citar-date}\n:END:\n#+title: ''${citar-title}\n#+filetags: :lit:\n\n* Zusammenfassung\n\n* Offene Fragen\n")
              :unnarrowed t))
          (add-to-list 'org-roam-capture-templates
             '("c" "concept" plain "%?"
              :target (file+head "concepts/''${slug}.org"
                                 "#+title: ''${title}\n#+filetags: :konzept:\n\n")
              :unnarrowed t))
          ;; Standard task ("Aufgabe"): one testable row of the competence grid.
          ;; Blueprint: mathe/4/pythagoras/aufgaben/s-01-direkte-anwendung.org
          ;; Layout: <fach>/<jahr>/<kapitel>/aufgaben/{s-,q-,}<slug>.org
          (add-to-list 'org-roam-capture-templates
             '("a" "aufgabe" plain "%?"
              :target (file+head "%^{Kapitel (z. B. mathe/4/pythagoras)}/aufgaben/%^{Präfix (s- Standard, q- Querschnitt, leer)|s-|q-|}''${slug}.org"
                                 "#+title: ''${title}\n#+filetags: :%^{Fach|mathe|informatik|dgb}:aufgabe:\n\n* Typisches Aufgabenformat\n\n* Varianten\n\n* Erweiterungen\n\n* Lehrplanbezug\n\n* Voraussetzungen\n\n* Level\n\n** Wesentlich\n\n** Mittelstufe\n\n** Fortgeschritten\n\n* Thin-Sliced\n\n| # |   |   |   |\n|---+---+---+---|\n| 1 |   |   |   |\n\n* Sachanwendungen\n\n* Folgeaufgaben\n")
              :unnarrowed t))
          ;; Lesson plan and reflection ("Stundenplanung"): planned before, reflected after the lesson.
          ;; Blueprint: geometrie/3/grundlagen/refl/2026-10-12.org
          ;; Layout: <fach>/<jahr>/<kapitel>/refl/[<klasse>/]YYYY-MM-DD.org
          ;; Asked once each: Fach, Jahr, Kapitel (completion over the existing folders),
          ;; Klasse (empty for a single class), Datum (org calendar). Tag and Kürzel
          ;; (e.g. M/2a/Tb) are derived from these; the chapter abbreviation comes
          ;; from `markus/roam-kapitel-kuerzel', otherwise the capitalised folder name.
          (defvar markus/roam-faecher
            '(("mathe" "mathe" "M")
              ("geometrie" "geom" "GEOM")
              ("informatik" "inf" "INF")
              ("diggb" "diggb" "DIGGB"))
            "Subject folder -> (tag kürzel).")
          (defvar markus/roam-kapitel-kuerzel
            '(("teilbarkeit" . "Tb")
              ("grundlagen" . "Gr")
              ("pythagoras" . "Py"))
            "Chapter folder -> Kürzel; fallback is the capitalised folder name.")
          (defun markus/roam-ask (key prompt collection &optional default)
            "Ask once per capture for KEY, caching the answer in `org-roam-capture--info'.
             With COLLECTION, offer completion without requiring a match."
            (let ((ksym (intern (concat ":" key))))
              (or (plist-get org-roam-capture--info ksym)
                  (let ((v (if collection
                               (completing-read prompt collection nil nil nil nil default)
                             (read-string prompt default))))
                    (setq org-roam-capture--info (plist-put org-roam-capture--info ksym v))
                    v))))
          (defun markus/roam-subdirs (dir &optional regexp)
            "Subfolders of DIR below `org-roam-directory', optionally matching REGEXP."
            (let ((full (expand-file-name dir org-roam-directory)))
              (when (file-directory-p full)
                (seq-filter (lambda (d) (and (not (string-prefix-p "." d))
                                             (or (null regexp) (string-match-p regexp d))
                                             (file-directory-p (expand-file-name d full))))
                            (directory-files full)))))
          (defun markus/roam-fach (&optional _node)
            (markus/roam-ask "fach" "Fach: " (mapcar #'car markus/roam-faecher)))
          (defun markus/roam-jahr (&optional _node)
            (markus/roam-ask "jahr" "Jahr: " (markus/roam-subdirs (markus/roam-fach) "\\`[0-9]+\\'")))
          (defun markus/roam-kapitel (&optional _node)
            (markus/roam-ask "kapitel" "Kapitel: "
                             (markus/roam-subdirs (concat (markus/roam-fach) "/" (markus/roam-jahr)))))
          (defun markus/roam-klasse (&optional _node)
            (markus/roam-ask "klasse" "Klasse (leer, wenn einzige): " nil))
          (defun markus/roam-klasse-dir (&optional _node)
            (let ((k (markus/roam-klasse)))
              (if (string-empty-p k) "" (concat k "/"))))
          (defun markus/roam-datum (&optional _node)
            (or (plist-get org-roam-capture--info :datum)
                (let ((d (org-read-date nil nil nil "Datum: ")))
                  (setq org-roam-capture--info (plist-put org-roam-capture--info :datum d))
                  d)))
          (defun markus/roam-fach-tag (&optional _node)
            (or (nth 1 (assoc (markus/roam-fach) markus/roam-faecher)) (markus/roam-fach)))
          (defun markus/roam-kuerzel (&optional _node)
            (let ((kap (markus/roam-kapitel)))
              (format "%s/%s%s/%s"
                      (or (nth 2 (assoc (markus/roam-fach) markus/roam-faecher)) (upcase (markus/roam-fach)))
                      (markus/roam-jahr) (markus/roam-klasse)
                      (or (cdr (assoc kap markus/roam-kapitel-kuerzel)) (capitalize kap)))))
          (add-to-list 'org-roam-capture-templates
             '("s" "stundenplanung" plain "%?\n\n* Stundenplanung\n\n* Stundenablauf :todo:\n* Reflexion :todo:\n* Auswirkungen :todo:\n"
              :target (file+head "''${markus/roam-fach}/''${markus/roam-jahr}/''${markus/roam-kapitel}/refl/''${markus/roam-klasse-dir}''${markus/roam-datum}.org"
                                 ":PROPERTIES:\n:DATE:     ''${markus/roam-datum}\n:END:\n#+title: ''${markus/roam-datum}/''${markus/roam-kuerzel}: ''${title}\n#+filetags: :''${markus/roam-fach-tag}:refl:\n\n* Themen\n\n")
              :unnarrowed t))
          ;; org-roam.el does not load org-roam-dailies; only its commands are autoloaded,
          ;; so the keymap has to be required before it can be bound.
          (require (quote org-roam-dailies))
          (define-key global-map (kbd "C-c n d") org-roam-dailies-map)
          ;; Dailies: daily/YYYY-MM-DD.org with DATE property, :daily: tag and the
          ;; agreed sections. The Tagesplan is pre-filled from the org agenda files:
          ;; lessons (entries with a SUBJECT property) and other dated entries of
          ;; the day as id: links, plus the unchecked items under "Nicht geschafft"
          ;; of the previous daily as Übertrag. Structure lives in the head, so
          ;; capturing into an existing daily appends nothing.
          (defun markus/roam-capture-time ()
            "The day being captured: the dailies' override, else the capture default, else now."
            (or (org-roam-capture--get :override-default-time)
                (org-capture-get :default-time)
                (current-time)))
          (defun markus/roam-daily-entries (day)
            "Entries of the agenda files dated DAY (YYYY-MM-DD) as (time lesson-p id heading)."
            (let ((rx (concat "<" (regexp-quote day))) items)
              (dolist (file (org-agenda-files))
                (with-current-buffer (find-file-noselect file)
                  (let ((was-modified (buffer-modified-p)))
                    (org-with-wide-buffer
                     (org-map-entries
                      (lambda ()
                        (let ((ts (or (org-entry-get nil "DEADLINE")
                                      (org-entry-get nil "SCHEDULED")
                                      (org-entry-get nil "TIMESTAMP"))))
                          (when (and ts (string-match-p rx ts)
                                     (not (member (org-get-todo-state) org-done-keywords)))
                            (push (list (if (string-match "\\([0-9][0-9]:[0-9][0-9]\\)" ts) (match-string 1 ts) "")
                                        (and (org-entry-get nil "SUBJECT") t)
                                        (org-id-get-create)
                                        (org-get-heading t t t t))
                                  items))))))
                    (when (and (not was-modified) (buffer-modified-p))
                      (save-buffer)))))
              (sort items (lambda (a b) (string< (car a) (car b))))))
          (defun markus/roam-daily-items (entries)
            (mapconcat (lambda (e)
                         (format "- [ ] %s[[id:%s][%s]]"
                                 (if (string-empty-p (nth 0 e)) "" (concat (nth 0 e) " "))
                                 (nth 2 e) (nth 3 e)))
                       entries "\n"))
          (defun markus/roam-daily-previous (day)
            "The latest daily before DAY as (date id items), ITEMS being the unchecked
             lines under its \"Nicht geschafft\" heading, or nil."
            (let* ((dir (expand-file-name org-roam-dailies-directory org-roam-directory))
                   (files (seq-filter (lambda (f) (string< f day))
                                      (mapcar #'file-name-base
                                              (directory-files dir nil "\\`[0-9]\\{4\\}-[0-9][0-9]-[0-9][0-9]\\.org\\'"))))
                   (prev (car (last (sort files #'string<)))))
              (when prev
                (with-temp-buffer
                  (insert-file-contents (expand-file-name (concat prev ".org") dir))
                  (let ((id (and (re-search-forward "^:ID: +\\(\\S-+\\)" nil t) (match-string 1)))
                        items)
                    (goto-char (point-min))
                    (when (re-search-forward "^\\* Nicht geschafft" nil t)
                      (forward-line 1)
                      (let ((end (save-excursion (or (re-search-forward "^\\* " nil t) (point-max)))))
                        (while (re-search-forward "^- \\[ \\] .*\\(\n  .*\\)*" end t)
                          (push (match-string 0) items))))
                    (list prev id (nreverse items)))))))
          (defun markus/roam-daily-plan (&optional _node)
            "Pre-filled Tagesplan subsections for the captured day."
            (let* ((day (format-time-string "%Y-%m-%d" (markus/roam-capture-time)))
                   (entries (markus/roam-daily-entries day))
                   (lessons (seq-filter (lambda (e) (nth 1 e)) entries))
                   (others (seq-remove (lambda (e) (nth 1 e)) entries))
                   (prev (markus/roam-daily-previous day))
                   (sections
                    (append
                     (when lessons (list (concat "** Stunden\n\n" (markus/roam-daily-items lessons))))
                     (when others (list (concat "** Termine\n\n" (markus/roam-daily-items others))))
                     (when (and prev (nth 2 prev))
                       (list (format "** Übertrag von %s\n\n%s"
                                     (if (nth 1 prev) (format "[[id:%s][%s]]" (nth 1 prev) (nth 0 prev)) (nth 0 prev))
                                     (mapconcat #'identity (nth 2 prev) "\n"))))
                     (list "** Sonstiges\n"))))
              (mapconcat #'identity sections "\n\n")))
          (setq org-roam-dailies-capture-templates
                '(("d" "default" plain "%?"
                   :target (file+head "%<%Y-%m-%d>.org"
                                      ":PROPERTIES:\n:DATE:     %<%Y-%m-%d>\n:END:\n#+title: %<%Y-%m-%d>\n#+filetags: :daily:\n\n* Tagesplan\n\n''${markus/roam-daily-plan}\n* Neues und Außerplanmäßiges\n\n* Nicht geschafft\n\n* Reflexion\n\n")
                   :unnarrowed t)))
          ;; If using org-roam-protocol
          (require 'org-roam-protocol))
        (use-package org-roam-ui
          :straight
            (:host github :repo "org-roam/org-roam-ui" :branch "main" :files ("*.el" "out"))
            :after org-roam
        ;;         normally we'd recommend hooking orui after org-roam, but since org-roam does not have
        ;;         a hookable mode anymore, you're advised to pick something yourself
        ;;         if you don't care about startup time, use this:
            :hook (after-init . org-roam-ui-mode)
            :config
            (setq org-roam-ui-sync-theme t
                  org-roam-ui-follow t
                  org-roam-ui-update-on-save t
                  org-roam-ui-open-on-start t))
        (use-package citar
          :custom
	    (citar-bibliography '("~/roam/references.bib"))
	    (citar-library-paths '("~/roam/library/")))
        (use-package citar-org-roam
          :after (citar org-roam)
          :config
          (setq citar-org-roam-capture-template-key "r")
          (citar-org-roam-mode))
        (use-package evil-org
          :ensure t
          :after org
	  :after evil-collection
          :hook (org-mode . evil-org-mode)
          :config
            (require 'evil-org-agenda)
            (evil-org-agenda-set-keys)
          )
        (use-package epresent
          )
        (use-package haskell-mode
          :ensure t
          :config
              (add-hook 'haskell-mode-hook 'turn-on-haskell-doc-mode)
              (add-hook 'haskell-mode-hook 'turn-on-haskell-indent)
              (add-hook 'haskell-mode-hook 'interactive-haskell-mode)
              (add-hook 'haskell-mode-hook 'display-line-numbers-mode)
              (setq haskell-process-args-cabal-new-repl
                '("--ghc-options=-ferror-spans -fshow-loaded-modules"))
              (setq haskell-process-type 'cabal-new-repl)
              (setq haskell-stylish-on-save 't)
              (setq haskell-tags-on-save 't)
              (define-key haskell-mode-map (kbd "C-c m") 'haskell-process-reload-devel-main)
        )
        (use-package lsp-mode
          :preface
            (defun markus/roam-lsp-maybe ()
              "Start the roam server in org buffers below ~/roam."
              (when (and buffer-file-name
                         (string-prefix-p (expand-file-name "~/roam/") buffer-file-name))
                (setq-local
		    trusted-content :all
		    lsp-diagnostics-provider :flymake
                    lsp-ui-sideline-show-hover nil
                    lsp-ui-doc-show-with-cursor nil
                    lsp-lens-enable nil
                    lsp-headerline-breadcrumb-enable nil
                    lsp-modeline-code-actions-enable nil
                    lsp-signature-auto-activate nil)
                (lsp-deferred)))
            (defvar markus/roam-geometry-buffer "*Geometrie*"
              "Buffer that shows the SVG preview of the geometry block at point.")
            (defvar-local markus/roam-geometry--timer nil)
            (defun markus/roam-geometry--show (resp)
              "Render RESP (the roam/geometry result) into the preview buffer."
              (let ((svg (lsp-get resp :svg))
                    (err (lsp-get resp :error)))
                (with-current-buffer (get-buffer-create markus/roam-geometry-buffer)
                  (let ((inhibit-read-only t))
                    (if err
                        (progn (goto-char (point-min))
                               (unless (looking-at-p "Geometrie:") (insert "Geometrie: " err "\n")))
                      (erase-buffer)
                      (insert-image (create-image (encode-coding-string svg 'utf-8) 'svg t :scale 2.0))
                      (insert "\n")))
                  (unless (derived-mode-p 'special-mode) (special-mode)))))
            (defun markus/roam-geometry-refresh ()
              "Refresh the preview if it is visible and point is still in a geometry block."
              (setq markus/roam-geometry--timer nil)
              (when (and (bound-and-true-p lsp-mode)
                         (get-buffer-window markus/roam-geometry-buffer))
                (lsp-request-async "roam/geometry" (lsp--text-document-position-params)
                                   #'markus/roam-geometry--show
                                   :mode 'current :cancel-token :roam-geometry)))
            (defun markus/roam-geometry--schedule (&rest _)
              (when (and (not markus/roam-geometry--timer)
                         (get-buffer-window markus/roam-geometry-buffer))
                (setq markus/roam-geometry--timer
                      (run-with-idle-timer 0.6 nil
                                           (lambda (buf) (when (buffer-live-p buf)
                                                           (with-current-buffer buf (markus/roam-geometry-refresh))))
                                           (current-buffer)))))
            (defun markus/roam-geometry-preview ()
              "Show the geometry block at point as SVG in a side window.
             While the window stays open, the preview follows edits in this buffer."
              (interactive)
              (markus/roam-geometry--show (lsp-request "roam/geometry" (lsp--text-document-position-params)))
              (display-buffer markus/roam-geometry-buffer
                              '((display-buffer-reuse-window display-buffer-in-side-window)
                                (side . right) (window-width . 0.4)))
              (add-hook 'after-change-functions #'markus/roam-geometry--schedule nil t))
          :init (setq lsp-keymap-prefix "C-c l")
          :hook (haskell-mode . lsp-deferred)
                (haskell-literate-mode . lsp-deferred)
		(org-mode . markus/roam-lsp-maybe)
          :commands (lsp lsp-deferred)
          :config
              (setq read-process-output-max (* 1024 1024))
              (setq gc-cons-threshold 100000000)
              (add-to-list 'lsp-language-id-configuration '(org-mode . "org"))
              (with-eval-after-load 'org
                (define-key org-mode-map (kbd "C-c g") #'markus/roam-geometry-preview))
              (lsp-register-client
               (make-lsp-client
                :new-connection (lsp-stdio-connection
                                 '("/home/markus/roam/hs-support/dist-newstyle/build/x86_64-linux/ghc-9.10.3/hs-support-0.1.0.0/x/roam-server/build/roam-server/roam-server" "lsp"))
                ;; nur für org-Dateien unter ~/roam
                :activation-fn (lambda (file-name _mode)
                                 (and (derived-mode-p 'org-mode)
                                      (string-prefix-p (expand-file-name "~/roam/") file-name)))
                :server-id 'roam
                :priority 1))
        )
        (use-package lsp-ui
          :hook (lsp-mode . lsp-ui-mode)
          :commands lsp-ui-mode
          :config
            (setq lsp-ui-doc-enable t)
            (setq lsp-ui-doc-show-with-cursor t)
            (setq lsp-ui-sideline-enable t)
            (setq lsp-ui-sideline-show-hover t)
            (setq lsp-ui-sideline-show-diagnostics t))
        (use-package lsp-haskell
          :config
	    (setf lsp-haskell-plugin-stan-global-on nil)
            (setf lsp-haskell-formatting-provider "fourmolu")
            (setf lsp-haskell-server-path "haskell-language-server"))
        (use-package fira-code-mode
          :custom (fira-code-mode-disabled-ligatures '("x"))  ; ligatures you don't want
          :config
            (set-face-attribute 'default nil :family "Fira Code" :weight 'medium :height 80)
          :hook prog-mode)
        (use-package minuet
          :bind
            (("M-y" . #'minuet-complete-with-minibuffer) ;; use minibuffer for completion
             ("M-i" . #'minuet-show-suggestion) ;; use overlay for completion

             :map minuet-active-mode-map
             ;; These keymaps activate only when a minuet suggestion is displayed in the current buffer
             ("M-p" . #'minuet-previous-suggestion) ;; invoke completion or cycle to next completion
             ("M-n" . #'minuet-next-suggestion) ;; invoke completion or cycle to previous completion
             ("M-A" . #'minuet-accept-suggestion) ;; accept whole completion
             ;; Accept the first line of completion, or N lines with a numeric-prefix:
             ;; e.g. C-u 2 M-a will accepts 2 lines of completion.
             ("M-a" . #'minuet-accept-suggestion-line)
             ("M-e" . #'minuet-dismiss-suggestion))

          :after evil-collection
          :init
            ;; if you want to enable auto suggestion.
            ;; Note that you can manually invoke completions without enable minuet-auto-suggestion-mode
            ;; (add-hook 'prog-mode-hook #'minuet-auto-suggestion-mode)

          :config
            (setq minuet-provider 'codestral)

            ;; Required when defining minuet-ative-mode-map in insert/normal states.
            ;; Not required when defining minuet-active-mode-map without evil state.
            (add-hook 'minuet-active-mode-hook #'evil-normalize-keymaps)

            (minuet-set-optional-options minuet-openai-fim-compatible-options :max_tokens 256))

        (use-package treemacs-evil
          :ensure t
	  :after evil-collection)
        (use-package treemacs
          :ensure t
          :defer t
          :init
          (with-eval-after-load 'winum
            (define-key winum-keymap (kbd "M-0") #'treemacs-select-window))
          :config
          (progn
            (setq treemacs-collapse-dirs                   (if treemacs-python-executable 3 0)
                  treemacs-deferred-git-apply-delay        0.5
                  treemacs-directory-name-transformer      #'identity
                  treemacs-display-in-side-window          t
                  treemacs-eldoc-display                   'simple
                  treemacs-file-event-delay                2000
                  treemacs-file-extension-regex            treemacs-last-period-regex-value
                  treemacs-file-follow-delay               0.2
                  treemacs-file-name-transformer           #'identity
                  treemacs-follow-after-init               t
                  treemacs-expand-after-init               t
                  treemacs-find-workspace-method           'find-for-file-or-pick-first
                  treemacs-git-command-pipe                ""
                  treemacs-goto-tag-strategy               'refetch-index
                  treemacs-header-scroll-indicators        '(nil . "^^^^^^")
                  treemacs-hide-dot-git-directory          t
                  treemacs-indentation                     2
                  treemacs-indentation-string              " "
                  treemacs-is-never-other-window           nil
                  treemacs-max-git-entries                 5000
                  treemacs-missing-project-action          'ask
                  treemacs-move-forward-on-expand          nil
                  treemacs-no-png-images                   nil
                  treemacs-no-delete-other-windows         t
                  treemacs-project-follow-cleanup          nil
                  treemacs-persist-file                    (expand-file-name ".cache/treemacs-persist" user-emacs-directory)
                  treemacs-position                        'left
                  treemacs-read-string-input               'from-child-frame
                  treemacs-recenter-distance               0.1
                  treemacs-recenter-after-file-follow      nil
                  treemacs-recenter-after-tag-follow       nil
                  treemacs-recenter-after-project-jump     'always
                  treemacs-recenter-after-project-expand   'on-distance
                  treemacs-litter-directories              '("/node_modules" "/.venv" "/.cask")
                  treemacs-project-follow-into-home        nil
                  treemacs-show-cursor                     nil
                  treemacs-show-hidden-files               t
                  treemacs-silent-filewatch                nil
                  treemacs-silent-refresh                  nil
                  treemacs-sorting                         'alphabetic-asc
                  treemacs-select-when-already-in-treemacs 'move-back
                  treemacs-space-between-root-nodes        t
                  treemacs-tag-follow-cleanup              t
                  treemacs-tag-follow-delay                1.5
                  treemacs-text-scale                      nil
                  treemacs-user-mode-line-format           nil
                  treemacs-user-header-line-format         nil
                  treemacs-wide-toggle-width               70
                  treemacs-width                           35
                  treemacs-width-increment                 1
                  treemacs-width-is-initially-locked       t
                  treemacs-workspace-switch-cleanup        nil)

            ;; The default width and height of the icons is 22 pixels. If you are
            ;; using a Hi-DPI display, uncomment this to double the icon size.
            ;;(treemacs-resize-icons 44)

            (treemacs-follow-mode t)
            (treemacs-filewatch-mode t)
            (treemacs-fringe-indicator-mode 'always)
            (when treemacs-python-executable
              (treemacs-git-commit-diff-mode t))

            (pcase (cons (not (null (executable-find "git")))
                         (not (null treemacs-python-executable)))
              (`(t . t)
               (treemacs-git-mode 'deferred))
              (`(t . _)
               (treemacs-git-mode 'simple)))

            (treemacs-hide-gitignored-files-mode nil))
          :bind
          (:map global-map
                ("M-0"       . treemacs-select-window)
                ("C-x t 1"   . treemacs-delete-other-windows)
                ("C-x t t"   . treemacs)
                ("C-x t d"   . treemacs-select-directory)
                ("C-x t B"   . treemacs-bookmark)
                ("C-x t C-t" . treemacs-find-file)
                ("C-x t M-t" . treemacs-find-tag)))
        (use-package evil
          :ensure t ;; install the evil package if not installed
          :init ;; tweak evil's configuration before loading it
            (setq evil-search-module 'evil-search)
            (setq evil-ex-complete-emacs-commands nil)
            (setq evil-vsplit-window-right t)
            (setq evil-split-window-below t)
            (setq evil-shift-round nil)
            (setq evil-want-C-u-scroll t)
            (setq evil-want-keybinding nil)
          :config ;; tweak evil after loading it
            (evil-mode)

          ;; example how to map a command in normal mode (called 'normal state' in evil)
          (define-key evil-normal-state-map (kbd ", w") 'evil-window-vsplit))
	(use-package evil-collection
          :ensure t
          :after evil
          :config
            (evil-collection-init))
        (setq display-line-numbers-type 'relative)

        ;; Configure Tempel
        (use-package tempel
          ;; Require trigger prefix before template name when completing.
          ;; :custom
          ;; (tempel-trigger-prefix "<")

          :bind (("M-+" . tempel-complete) ;; Alternative tempel-expand
                 ("M-*" . tempel-insert))

          :init

          ;; Setup completion at point
          (defun tempel-setup-capf ()
            ;; Add the Tempel Capf to `completion-at-point-functions'.
            ;; `tempel-expand' only triggers on exact matches. Alternatively use
            ;; `tempel-complete' if you want to see all matches, but then you
            ;; should also configure `tempel-trigger-prefix', such that Tempel
            ;; does not trigger too often when you don't expect it. NOTE: We add
            ;; `tempel-expand' *before* the main programming mode Capf, such
            ;; that it will be tried first.
            (setq-local completion-at-point-functions
                        (cons #'tempel-expand
                              completion-at-point-functions)))

          (add-hook 'conf-mode-hook 'tempel-setup-capf)
          (add-hook 'prog-mode-hook 'tempel-setup-capf)
          (add-hook 'text-mode-hook 'tempel-setup-capf)

          ;; Optionally make the Tempel templates available to Abbrev,
          ;; either locally or globally. `expand-abbrev' is bound to C-x '.
          ;; (add-hook 'prog-mode-hook #'tempel-abbrev-mode)
          ;; (global-tempel-abbrev-mode)
        )
      '';
    };

    home.file.".emacs.d/templates".source = ./tempel-templates;
  };
}

