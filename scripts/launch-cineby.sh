#!/bin/bash
# Launch Firefox-ESR in TV-friendly mode pointed at cineby.gd (or any URL passed).
# Uses a dedicated profile so settings/cookies persist independently of casual browsing.
URL="${1:-https://cineby.gd}"
PROFILE_DIR="$HOME/.mozilla/firefox-cineby"

if [ ! -d "$PROFILE_DIR" ]; then
    mkdir -p "$PROFILE_DIR"
    cat > "$PROFILE_DIR/user.js" <<'EOF'
// TV-friendly Firefox tweaks
user_pref("browser.startup.homepage", "https://cineby.gd");
user_pref("browser.newtabpage.enabled", false);
user_pref("browser.aboutConfig.showWarning", false);
user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);
// Software decode is slow; prefer 1080p ceiling for HTML5 video
user_pref("media.mediasource.webm.enabled", true);
user_pref("media.eme.enabled", true);
// Reduce CPU: disable smooth scroll + animations
user_pref("general.smoothScroll", false);
user_pref("toolkit.cosmeticAnimations.enabled", false);
// Don't restore session crashes mid-stream
user_pref("browser.sessionstore.resume_from_crash", false);
EOF
fi

exec firefox-esr --profile "$PROFILE_DIR" --new-window "$URL"
