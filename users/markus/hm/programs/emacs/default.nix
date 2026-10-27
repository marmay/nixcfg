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
        epkgs.agent-shell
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
        ;; Emacs loads this file (default.el) with `inhibit-startup-screen'
        ;; let-bound to nil, so a plain setq here is discarded; set it once
        ;; init is over, before the startup screen is decided.
        (add-hook 'after-init-hook (lambda () (setq inhibit-startup-screen t)))

        ;; Customize writes to this file instead of creating ~/.emacs; keep it
        ;; empty and put anything that should stay into this Nix file.
        (setq custom-file (locate-user-emacs-file "custom.el"))
        (load custom-file 'noerror 'nomessage)

        (load-theme 'leuven t)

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
        (use-package agent-shell
          :ensure t
          :config
            (setq agent-shell-mistral-authentication
                  (agent-shell-mistral-make-authentication
                   :api-key (lambda ()
                              (string-trim
                               (shell-command-to-string "source ~/.vibe/.env; echo $MISTRAL_API_KEY")))))
          )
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
            (setq pdf-misc-print-program-executable "/run/current-system/sw/bin/lpr")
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
          :custom (helm-minibuffer-history-key "M-p")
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
            ;; The variable is automatically buffer-local, so add-to-list would
            ;; only touch the buffer current at init: set the default instead.
            (setq-default flycheck-disabled-checkers '(org-lint))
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
              ;; ~/org is not there in the agent sandbox (agent-project run --x11 -- emacs)
              (when (file-directory-p "/home/markus/org")
                (setq org-agenda-files
                   (find-lisp-find-files "/home/markus/org" "\.org$")))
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
          ;; Bewertungsblätter und Klassenlisten (Schülernamen) bleiben aus der Datenbank
          (setq org-roam-file-exclude-regexp (list "data/" "\\.eval\\.org\\'" "klassen/"))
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
          ;; One capture template for every note of the tree (Markus 2026-10-20: "provide
          ;; a path and everything gets derived"): C-c n c, title, then ONE prompt, the
          ;; path below roam (completion over the tree, .org optional). The path says
          ;; what the note is, the stub follows – see `markus/roam-note-parse' for the
          ;; kinds (plan, aufgabe, sequenz, pool, konzept, sop, it, termin, sonstiges)
          ;; and `markus/roam-note-head' for the stubs. Blueprints:
          ;;   plan     mathe/4/02-pythagoras/refl/2627_4a/2026-10-20.org (title
          ;;            JJJJ-MM-TT/FACH/KLASSE/EINHEIT: Thema is a contract with roam-server)
          ;;   aufgabe  mathe/4/02-pythagoras/aufgaben/s-06-im-deltoid.org (GRID from the siblings)
          ;;   sequenz  mathe/4/02-pythagoras/sequenzen/gruppenarbeit-im-deltoid.org (FORMAT from the prefix)
          ;;   pool     mathe/4/02-pythagoras/pools/allgemein.org
          ;; Literature stays with "r" (citar), dailies with C-c n d.
          (defvar markus/roam-faecher
            '(("mathe" "mathe" "M")
              ("geometrie" "geom" "GEOM")
              ("informatik" "inf" "INF")
              ("diggb" "diggb" "DIGGB"))
            "Subject folder -> (tag kürzel).")
          (defvar markus/roam-kapitel-kuerzel
            '(("teilbarkeit" . "Tb")
              ("grundlagen" . "Gr")
              ("pythagoras" . "Py")
              ("reelle-zahlen" . "Re")
              ("sql" . "Sql")
              ("netzwerk" . "Netzwerk")
              ("linux" . "Linux")
              ("word-projekt" . "Wp")
              ("word" . "Word"))
            "Chapter folder without its number prefix -> Kürzel; fallback is the capitalised folder name.")
          (defvar markus/roam-sequenz-formate
            '(("gruppenarbeit" "Gruppenarbeit" "gruppenarbeit")
              ("projekt" "Projekt" "projekt")
              ("übungsblatt" "Übungsblatt" "übungsblatt")
              ("übungsstunde" "Übungsblatt" "übungsblatt")
              ("erarbeitung" "Übungsblatt" "übungsblatt")
              ("kann-ich-das" "Kann ich das?" "übungsblatt")
              ("konsolidierung" "Ressource" "ressource"))
            "File-name prefix of a sequence -> (FORMAT of its top section, tag).")
          (defun markus/roam-note-parse (rel)
            "Classify REL, a path relative to `org-roam-directory' (.org optional):
             a plist with :kind, :path (the file to create) and the fields the stub
             needs, or nil. Kinds: plan (FACH/JAHR/KAPITEL/refl/KLASSE[/DATUM]), aufgabe
             (…/aufgaben/[s-|q-]SLUG), sequenz (…/sequenzen/SLUG), pool (…/pools/SLUG),
             konzept (FACH/konzepte/SLUG), sop (it/sop/SLUG), it (it/…/SLUG), termin
             (vorträge|besprechungen/[DATUM-]SLUG), sonstiges (anything else)."
            (let* ((rel (replace-regexp-in-string "\\.org\\'" "" (directory-file-name rel)))
                   (m (lambda (i) (match-string i rel)))
                   (kap "\\`\\([^/]+\\)/\\([0-9]+\\)/\\([^/]+\\)/"))
              (cond
               ((string-match (concat kap "refl/\\([0-9]\\{4\\}_[^/]+\\)\\(?:/\\([0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}\\)\\)?\\'") rel)
                (let ((datum (or (funcall m 5) (format-time-string "%Y-%m-%d"))))
                  (list :kind 'plan :fach (funcall m 1) :jahr (funcall m 2) :kapitel (funcall m 3) :klasse (funcall m 4) :datum datum
                        :path (format "%s/%s/%s/refl/%s/%s.org" (funcall m 1) (funcall m 2) (funcall m 3) (funcall m 4) datum))))
               ((string-match (concat kap "aufgaben/\\(s-\\|q-\\)?\\([^/]+\\)\\'") rel)
                (list :kind 'aufgabe :fach (funcall m 1) :jahr (funcall m 2) :kapitel (funcall m 3) :praefix (or (funcall m 4) "") :slug (funcall m 5) :path (concat rel ".org")))
               ((string-match (concat kap "sequenzen/\\([^/]+\\)\\'") rel)
                (list :kind 'sequenz :fach (funcall m 1) :jahr (funcall m 2) :kapitel (funcall m 3) :slug (funcall m 4) :path (concat rel ".org")))
               ((string-match (concat kap "pools/\\([^/]+\\)\\'") rel)
                (list :kind 'pool :fach (funcall m 1) :jahr (funcall m 2) :kapitel (funcall m 3) :slug (funcall m 4) :path (concat rel ".org")))
               ((string-match "\\`\\([^/]+\\)/konzepte/\\([^/]+\\)\\'" rel)
                (list :kind 'konzept :fach (funcall m 1) :slug (funcall m 2) :path (concat rel ".org")))
               ((string-match "\\`it/sop/\\([^/]+\\)\\'" rel)
                (list :kind 'sop :slug (funcall m 1) :path (concat rel ".org")))
               ((string-match "\\`it/\\(?:.*/\\)?\\([^/]+\\)\\'" rel)
                (list :kind 'it :slug (funcall m 1) :path (concat rel ".org")))
               ((string-match "\\`\\(vorträge\\|besprechungen\\)/\\(?:\\([0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}\\)-\\)?\\([^/]+\\)\\'" rel)
                (let ((datum (or (funcall m 2) (format-time-string "%Y-%m-%d"))))
                  (list :kind 'termin :art (funcall m 1) :datum datum :slug (funcall m 3)
                        :path (format "%s/%s-%s.org" (funcall m 1) datum (funcall m 3)))))
               ((string-match "\\`\\(?:\\([^/]+\\)/\\)?\\(?:.*/\\)?\\([^/]+\\)\\'" rel)
                (list :kind 'sonstiges :top (funcall m 1) :slug (funcall m 2) :path (concat rel ".org"))))))
          (defun markus/roam-note (&optional _node)
            "The note being captured: asked once as a path, cached in `org-roam-capture--info'."
            (or (plist-get org-roam-capture--info :note)
                (let* ((abs (read-file-name "Neue Notiz (Pfad unter roam): " (file-name-as-directory org-roam-directory)))
                       (rel (directory-file-name (file-relative-name abs org-roam-directory)))
                       (p (markus/roam-note-parse rel)))
                  (when (string-match-p "\\`\\(refs\\|daily\\|klassen\\|library\\|data\\|hs-support\\|tex\\)/" rel)
                    (user-error "%s: dafür gibt es eine eigene Vorlage (r Literatur, C-c n d Tagebuch) oder keine Notiz" rel))
                  (unless p (user-error "Kein Pfad unter roam: %s" rel))
                  (when (file-exists-p (expand-file-name (plist-get p :path) org-roam-directory))
                    (user-error "%s gibt es schon" (plist-get p :path)))
                  (setq org-roam-capture--info (plist-put org-roam-capture--info :note p))
                  p)))
          (defun markus/roam-note-path (&optional _node) (plist-get (markus/roam-note) :path))
          (defun markus/roam-fach-tag (fach)
            (or (nth 1 (assoc fach markus/roam-faecher)) fach))
          (defun markus/roam-note-grid (p)
            "The competence grid of a task: the GRID the sibling tasks name (the most
             common one), else asked once."
            (or (plist-get p :grid)
                (let* ((dir (expand-file-name (format "%s/%s/%s/aufgaben" (plist-get p :fach) (plist-get p :jahr) (plist-get p :kapitel)) org-roam-directory))
                       (grids (when (file-directory-p dir)
                                (delq nil (mapcar (lambda (f)
                                                    (with-temp-buffer
                                                      (insert-file-contents f nil 0 4000)
                                                      (when (re-search-forward "^:GRID:[ \t]+\\(.+?\\)[ \t]*$" nil t) (match-string 1))))
                                                  (directory-files dir t "\\.org\\'")))))
                       (best (car (car (sort (seq-group-by #'identity grids) (lambda (a b) (> (length (cdr a)) (length (cdr b))))))))
                       (g (or best (read-string "Kompetenzraster (GRID): "))))
                  (setq org-roam-capture--info (plist-put org-roam-capture--info :note (plist-put p :grid g)))
                  g)))
          (defun markus/roam-note-format (p)
            "The FORMAT of a sequence: from the file-name prefix, else asked once."
            (or (plist-get p :format)
                (let* ((hit (seq-find (lambda (e) (string-prefix-p (car e) (plist-get p :slug))) markus/roam-sequenz-formate))
                       (f (or (nth 1 hit) (completing-read "FORMAT: " (delete-dups (mapcar #'cadr markus/roam-sequenz-formate)) nil nil))))
                  (setq org-roam-capture--info (plist-put org-roam-capture--info :note (plist-put (plist-put p :format f) :format-tag (or (nth 2 hit) "sequenz"))))
                  f)))
          (defun markus/roam-note-head (&optional node)
            "The head of the new note: properties, title, tags and the stub sections, by kind."
            (let* ((p (markus/roam-note))
                   (title (org-roam-node-title (or node org-roam-capture--node)))
                   (kind (plist-get p :kind))
                   (fach (plist-get p :fach))
                   (ftag (markus/roam-fach-tag fach))
                   (todo (lambda (&rest secs) (mapconcat (lambda (s) (format "* %s :todo:\n\n" s)) secs ""))))
              (pcase kind
                ('plan
                 (let* ((kap (replace-regexp-in-string "\\`[0-9]+-" "" (plist-get p :kapitel)))
                        (klasse (replace-regexp-in-string "\\`[0-9]\\{4\\}_" "" (plist-get p :klasse)))
                        (kuerzel (format "%s/%s/%s" (or (nth 2 (assoc fach markus/roam-faecher)) (upcase fach)) klasse
                                         (or (cdr (assoc kap markus/roam-kapitel-kuerzel)) (capitalize kap)))))
                   (format ":PROPERTIES:\n:DATE:     %s\n:END:\n#+title: %s/%s: %s\n#+filetags: :%s:refl:\n\n* Themen\n\n* Stundenplanung\n\n* Stundenablauf :todo:\n* Reflexion :todo:\n* Auswirkungen :todo:\n"
                           (plist-get p :datum) (plist-get p :datum) kuerzel title ftag)))
                ('aufgabe
                 (let ((grid (markus/roam-note-grid p))
                       (role (pcase (plist-get p :praefix) ("s-" ":standard") ("q-" ":querschnitt") (_ ""))))
                   (concat (format ":PROPERTIES:\n:GRID:     %s\n:ROW:      %s\n:END:\n#+title: %s: %s\n#+filetags: :%s:aufgabe%s:\n\n" grid title grid title ftag role)
                           (funcall todo "Typisches Aufgabenformat" "Varianten" "Erweiterungen" "Lehrplanbezug" "Voraussetzungen" "Fehlerbilder" "Merksätze")
                           "* Level\n\n** Wesentlich\n\n** Mittelstufe\n\n** Fortgeschritten\n\n"
                           (funcall todo "Sachanwendungen" "Folgeaufgaben")
                           "* Aufgaben\n\n** Thin-Sliced\n\n| Ref |   | Level |\n|-----+---+-------|\n|     |   |       |\n")))
                ('sequenz
                 (let* ((fmt (markus/roam-note-format p))
                        (ftag2 (plist-get (markus/roam-note) :format-tag))
                        (first (pcase fmt
                                 ((or "Gruppenarbeit" "Projekt") "** M1 \n:PROPERTIES:\n:MEILENSTEIN: M1\n:TASKS:    \n:END:\n\n")
                                 ((or "Übungsblatt" "Kann ich das?") "** \n:PROPERTIES:\n:REF:      \n:TASKS:    \n:END:\n\n")
                                 (_ ""))))
                   (format "#+title: %s: %s\n#+filetags: :%s:%s:\n\n* %s: %s\n:PROPERTIES:\n:FORMAT:   %s\n:END:\n\n%s" fmt title ftag ftag2 fmt title fmt first)))
                ('pool
                 (format "#+title: Aufgabenpool: %s\n#+filetags: :%s:aufgabenpool:\n\n* Aufgabenpool %s\n:PROPERTIES:\n:FORMAT:   Aufgabenpool\n:END:\n\n" title ftag title))
                ('konzept (format "#+title: %s\n#+filetags: :%s:konzept:\n\n" title ftag))
                ('sop (format "#+title: %s\n#+filetags: :sop:\n\n" title))
                ('it (format "#+title: %s\n#+filetags: :it:\n\n" title))
                ('termin
                 (let* ((d (plist-get p :datum))
                        (shown (format "%s.%s.%s" (substring d 8 10) (substring d 5 7) (substring d 0 4)))
                        (tag (if (equal (plist-get p :art) "vorträge") "vortrag" "besprechung")))
                   (format ":PROPERTIES:\n:DATE:     %s\n:END:\n#+title: %s (%s)\n#+filetags: :%s:\n\n%s" d title shown tag
                           (if (equal tag "besprechung") "* Agenda\n\n" ""))))
                (_ (format "#+title: %s\n%s\n" title (if (plist-get p :top) (format "#+filetags: :%s:\n" (plist-get p :top)) ""))))))
          (add-to-list 'org-roam-capture-templates
             '("n" "neu (Pfad unter roam)" plain "%?"
              :target (file+head "''${markus/roam-note-path}" "''${markus/roam-note-head}")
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
                (roam-mode 1)
                (lsp-deferred)))
          :init (setq lsp-keymap-prefix "C-c l")
          :hook (haskell-mode . lsp-deferred)
                (haskell-literate-mode . lsp-deferred)
                (org-mode . markus/roam-lsp-maybe)
          :commands (lsp lsp-deferred)
          :config
              (setq read-process-output-max (* 1024 1024))
              (setq gc-cons-threshold 100000000)
              (add-to-list 'lsp-language-id-configuration '(org-mode . "org"))
              ;; roam-server.el ist schon geladen (siehe unten); die Tasten (C-c g/b/e/r/t/p/u) liegen in roam-mode, siehe C-h m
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
        ;; Emacs-Seite des roam-servers: Geometrie-Vorschau, Bewertungsassistent, Druck,
        ;; Veröffentlichen (roam-mode in org-Puffern unter ~/roam) und die Abfragen auf C-c q
        ;; (roam-global-mode, aus jedem Puffer, mit aktiver Klasse/Fach/Kapitel; C-c q k wählt).
        ;; Beim Start geladen, damit C-c q ohne roam-Puffer geht; lsp-mode kommt erst mit dem
        ;; ersten org-Puffer unter ~/roam.
        (load "/home/markus/roam/hs-support/server/emacs/roam-server.el")
        ;; Klassendateien per C-c u an die competences-lite-Instanzen, Abgaben zurück
        (setq roam-sync-target "markus@s.bghorn.ac.at:/var/lib/competences-lite/")
        (roam-global-mode 1)
        ;; aktive Klasse, Fach und Kapitel (roam-klasse, roam-fach, roam-kapitel-alist) über Neustarts hinweg
        (savehist-mode 1)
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

