{ ... }:

{
  homebrew = {
    brews = [
      "btop"
      "macmon"
      "displayplacer"
      "gemini-cli"
      "anomalyco/tap/opencode"
      "mobile-dev-inc/tap/maestro"
      # Tart runs the macOS/Linux VMs used by local isolation workflows.
      "cirruslabs/cli/tart"
      {
        name = "ollama";
        # Keep the local Ollama server available at login.
        start_service = true;
      }
      "openjdk@17"
      "pipx"
      "worktrunk"
    ];

    casks = [
      "google-chrome"
      "firefox"
      "nikitabobko/tap/aerospace"
      "karabiner-elements"
      "raycast"
      # Local cask pins upstream Handy with Metal-backed GGUF transcription.
      "machine/local/handy"
      "spotify"
      "vlc"
      "transmission"
      "whatsapp"
      "minecraft"
      "modrinth"
      "grok-bot"
      # Current Codex desktop ships in ChatGPT.app; the old codex-app cask is
      # discontinued upstream. Keep chatgpt so fresh machines install Codex's
      # supported desktop app, and install the terminal Codex CLI separately.
      "chatgpt"
      # Atlas was discontinued; the pinned cask is disabled as of 2026-08-26.
      "claude"
      "claude-code@latest"
      # Grok Build still installs the cursor launcher and uses ~/.cursor.
      "grok-build-app"
      "lm-studio"
      "visual-studio-code"
      "iterm2"
      "docker-desktop"
      "codex"
      {
        name = "steipete/tap/codexbar";
        # Brew 6.0's mixed install batches lose the cask/formula distinction.
        # An explicit app destination keeps this on Bundle's --cask path.
        args.appdir = "/Applications";
      }
      "antigravity"
      "machine/local/antigravity-cli"
      "antigravity-ide"
      "zoom"
      "machine/local/thaw"
      "monitorcontrol"
      "stats"
    ];

    # Mac App Store apps that can be installed with `mas install <id>` belong in
    # `masApps`; the integer is the App Store ID (find via `mas search <name>` or
    # the `/id<NNN>` segment of an App Store URL). Xcode is intentionally handled
    # by scripts/setup-xcode.sh instead, because new Apple IDs need `mas get`
    # (get-and-install) rather than `mas install` (previously gotten apps only).
    masApps = {
      "Apple Developer" = 640199958; # App Store ID for Apple's WWDC and developer news app.
    };
  };
}
