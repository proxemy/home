{
  pkgs,
  lib,
  home-manager,
  config,
  host,
  secrets,
  ...
}:
let
  _preferences = builtins.toJSON (
    {
      enable_do_not_track = true;
      enable_a_ping = false;
      enable_referrers = false;

      net.network_prediction_options = 2;
      privacy_sandbox.first_party_sets_enabled = false;

      profile = {
        default_content_setting_values = {
          automatic_downloads = 2;
          bluetooth_guard = 2;
          camera = 2;
          clipboard = 2;
          geolocation = 2;
          javascript_optimizer = 2;
          media_stream = 2;
          microphone = 2;
          midi_sysex = 2;
          notifications = 2;
          popups = 2;
          sensors = 2;
          serial_guard = 2;
          usb_guard = 2;
        };
        cookie_controls_mode = 1;
      };

      session = {
        restore_on_startup = 5;
        startup_urls = [ ];
      };

      signin.allowed = false;
    }
    // {
      profile.content_settings.exceptions.cookies = lib.genAttrs' secrets.bookmarks.allowed_cookies (
        url:
        (lib.nameValuePair "*,${url}" {
          last_modified = 0;
          setting = 1;
        })
      );
    }
  );

  preferences = builtins.toFile "chromium_preferences" _preferences;

  privacy = builtins.toJSON {
    BrowserSignin = 0;
    SyncDisabled = true;

    DefaultGeolocationSetting = 2;
    DefaultMediaStreamSetting = 2;
    DefaultNotificationsSetting = 2;

    AlternateErrorPagesEnabled = false;
    AutofillAddressEnabled = false;
    AutofillCreditCardEnabled = false;
    BackgroundModeEnabled = false;
    BlockThirdPartyCookies = true;
    DnsPrefetchingEnabled = false;
    MetricsReportingEnabled = false;
    PasswordManagerEnabled = false;
    SearchSuggestEnabled = false;
    TranslateEnabled = false;
  };

in
{
  home-manager.users.${secrets.username} = {
    programs.chromium = {
      enable = true;
      package = (pkgs.chromium.override { enableWideVine = true; });

      commandLineArgs = [
        "--block-new-web-contents"
        "--disable-background-mode"
        "--disable-background-networking"
        "--disable-client-side-phishing-detection"
        "--disable-component-update"
        "--disable-default-apps"
        "--disable-domain-reliability"
        #"--disable-features=Prerender2"
        "--disable-file-system"
        #"--incognito"
        "--isolation-by-default"
        "--no-pings"
        "--process-per-site"
        "--site-per-process"
      ]
      ++ lib.optionals host.debug [
        "--enable-logging=stderr"
        "--v=2"
      ];
    };

    home =
      let
        xdg = config.home-manager.users.${secrets.username}.xdg;
      in
      {
        file."${xdg.configHome}/chromium/policies/managed/privacy.json".text = privacy;

        activation.chromium_prefs = home-manager.lib.hm.dag.entryAfter [ "writeBoudnary" ] ''
          run install -m=0600 "${preferences}" "${xdg.configHome}/chromium/Default/Preferences"
        '';
      };
  };

  nixpkgs.config.allowUnfreePackages = [
    "chromium"
    "chromium-unwrapped"
    "widevine-cdm"
  ];
}
