{ config, lib, pkgs, ... }:
{
  config.programs.firefox = {
    configPath = "${config.xdg.configHome}/mozilla/firefox";
    profiles.default = {
      settings = {
        "media.gmp-widevinecdm.enabled" = "true";
        "intl.accept_languages" = "de_AT,de,en_US,en";
        "intl.locale.requested" = "de,en-US";
        # Needed for userChrome.css to be read at all.
        "toolkit.legacyUserProfileCustomizations.stylesheets" = true;
      };
      # Hide the tab strip while a window holds a single tab (one window per
      # page instead of tabs). Adapted from MrOtherGuy's firefox-csshacks,
      # chrome/hide_tabs_with_one_tab.css (MPL 2.0), checked against Firefox
      # 157: the old first-visible-tab/last-visible-tab attributes are gone
      # since Firefox 110, this version keys on the tab container's children.
      userChrome = ''
        @media -moz-pref("sidebar.verticalTabs") {
          :where(#sidebar-container):has(#pinned-tabs-container:empty ~ #tabbrowser-arrowscrollbox > .tabbrowser-tab:first-child + hbox),
          :where(#sidebar-container):has(#tabbrowser-arrowscrollbox > #tabbrowser-arrowscrollbox-periphery:first-child) {
            width: 0.1px !important;
          }
          #sidebar-container:has(> sidebar-main > #vertical-tabs > #tabbrowser-tabs > #pinned-tabs-container > .tabbrowser-tab + .tabbrowser-tab) {
            width: revert !important;
          }
        }
        @media not -moz-pref("sidebar.verticalTabs") {
          :where(#TabsToolbar):has(#pinned-tabs-container:empty ~ #tabbrowser-arrowscrollbox > .tabbrowser-tab:first-child + hbox),
          :where(#TabsToolbar):has(#tabbrowser-arrowscrollbox > #tabbrowser-arrowscrollbox-periphery:first-child) {
            height: 0.1px;
            contain: size;
            visibility: hidden;
            + #nav-bar {
              --uc-navbar-window-controls-display: flex;
            }
          }
          #TabsToolbar:has(#tabbrowser-tabs > #pinned-tabs-container > .tabbrowser-tab + .tabbrowser-tab) {
            height: initial;
            contain: initial;
            visibility: visible;
            + #nav-bar {
              --uc-navbar-window-controls-display: none;
            }
          }
          #nav-bar,
          #toolbar-menubar#toolbar-menubar#toolbar-menubar:not([autohide],[collapsed]) ~ #nav-bar {
            --uc-navbar-window-controls-display: none;
          }
          /* With the tab strip gone, the window controls move to the nav bar. */
          :root[customtitlebar] #nav-bar > .titlebar-buttonbox-container {
            display: var(--uc-navbar-window-controls-display) !important;
          }
        }
      '';
    };
  };
}
