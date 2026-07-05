#!/usr/bin/env bash
# Brave macOS Policy Manager
# Applies Brave Browser enterprise policies on macOS using Managed Preferences,
# or generates a persistent .mobileconfig profile for installation.

set -euo pipefail

PLIST="/Library/Managed Preferences/com.brave.Browser.plist"
BUNDLE_NAME="Brave Browser"
SCRIPT_NAME="$(basename "$0")"
DEFAULT_PROFILE_OUTPUT="./brave-policy.mobileconfig"

DRY_RUN=0
RESTART_BRAVE=1
MODE="default"
ACTION="apply"
PROFILE_OUTPUT="$DEFAULT_PROFILE_OUTPUT"
POLICY_FILE="$(mktemp "${TMPDIR:-/tmp}/brave-policy.XXXXXX")"

cleanup() {
  rm -f "$POLICY_FILE"
}

trap cleanup EXIT

usage() {
  cat <<EOF
Brave macOS Policy Manager

Usage:
  ./${SCRIPT_NAME}                         Apply default full policy set
  ./${SCRIPT_NAME} --default               Apply default full policy set
  ./${SCRIPT_NAME} --interactive           Choose policy groups interactively
  ./${SCRIPT_NAME} --restore               Remove all policies managed by this script
  ./${SCRIPT_NAME} --mobileconfig          Generate a persistent mobileconfig profile
  ./${SCRIPT_NAME} --mobileconfig --output ./brave-policy.mobileconfig
  ./${SCRIPT_NAME} --dry-run               Preview actions without changing plist
  ./${SCRIPT_NAME} --no-restart            Do not restart Brave after applying
  ./${SCRIPT_NAME} --help                  Show help

Examples:
  ./${SCRIPT_NAME}
  ./${SCRIPT_NAME} --interactive
  ./${SCRIPT_NAME} --mobileconfig
  ./${SCRIPT_NAME} --interactive --mobileconfig --output ./custom.mobileconfig
  ./${SCRIPT_NAME} --restore

After applying plist mode:
  Open brave://policy and click "Reload policies".

After generating mobileconfig mode:
  Install the generated profile in System Settings > General > Device Management.

Note:
  Brave may show "Managed by your organization". This is expected when
  enterprise policies are applied locally.
EOF
}

log() {
  printf '%s\n' "$*"
}

require_macos() {
  if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "Error: This script is intended for macOS only." >&2
    exit 1
  fi
}

ensure_plist() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    log "[dry-run] Would create: $PLIST"
    return
  fi

  sudo mkdir -p "$(dirname "$PLIST")"
  sudo chown root:wheel "$(dirname "$PLIST")"
  sudo chmod 755 "$(dirname "$PLIST")"

  if [[ ! -f "$PLIST" ]]; then
    sudo tee "$PLIST" >/dev/null <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
 "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
</dict>
</plist>
EOF
  fi

  sudo chmod 644 "$PLIST"
  sudo chown root:wheel "$PLIST"
}

backup_plist() {
  if [[ -f "$PLIST" && "$DRY_RUN" -eq 0 ]]; then
    local backup="${PLIST}.backup.$(date +%Y%m%d-%H%M%S)"
    sudo cp "$PLIST" "$backup"
    log "Backup created: $backup"
  elif [[ "$DRY_RUN" -eq 1 ]]; then
    log "[dry-run] Would back up plist if it exists."
  fi
}

append_policy() {
  printf '%s\t%s\t%s\n' "$1" "$2" "$3" >>"$POLICY_FILE"
}

plist_set() {
  local key="$1"
  local type="$2"
  local value="$3"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log "[dry-run] Set $key ($type) = $value"
    return
  fi

  case "$type" in
    bool)
      if [[ "$value" != "true" && "$value" != "false" ]]; then
        echo "Invalid bool value for $key: $value" >&2
        exit 1
      fi
      sudo /usr/libexec/PlistBuddy -c "Add :$key bool $value" "$PLIST" 2>/dev/null || \
      sudo /usr/libexec/PlistBuddy -c "Set :$key $value" "$PLIST"
      ;;
    integer)
      sudo /usr/libexec/PlistBuddy -c "Add :$key integer $value" "$PLIST" 2>/dev/null || \
      sudo /usr/libexec/PlistBuddy -c "Set :$key $value" "$PLIST"
      ;;
    string)
      sudo /usr/libexec/PlistBuddy -c "Add :$key string $value" "$PLIST" 2>/dev/null || \
      sudo /usr/libexec/PlistBuddy -c "Set :$key $value" "$PLIST"
      ;;
    *)
      echo "Unsupported plist type: $type" >&2
      exit 1
      ;;
  esac
}

policy_set() {
  local key="$1"
  local type="$2"
  local value="$3"

  if [[ "$ACTION" == "mobileconfig" ]]; then
    append_policy "$key" "$type" "$value"
  else
    plist_set "$key" "$type" "$value"
  fi
}

plist_delete() {
  local key="$1"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    log "[dry-run] Delete $key"
    return
  fi
  sudo /usr/libexec/PlistBuddy -c "Delete :$key" "$PLIST" 2>/dev/null || true
}

xml_value() {
  local type="$1"
  local value="$2"

  case "$type" in
    bool)
      if [[ "$value" == "true" ]]; then
        printf '                                <true/>\n'
      else
        printf '                                <false/>\n'
      fi
      ;;
    integer)
      printf '                                <integer>%s</integer>\n' "$value"
      ;;
    string)
      printf '                                <string>%s</string>\n' "$value"
      ;;
    *)
      echo "Unsupported mobileconfig type: $type" >&2
      exit 1
      ;;
  esac
}

generate_uuid() {
  uuidgen 2>/dev/null || python3 - <<'PY'
import uuid
print(uuid.uuid4())
PY
}

write_mobileconfig() {
  local payload_uuid profile_uuid
  payload_uuid="$(generate_uuid)"
  profile_uuid="$(generate_uuid)"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log "[dry-run] Would generate mobileconfig: $PROFILE_OUTPUT"
    log "[dry-run] Selected policies:"
    cut -f1 "$POLICY_FILE"
    return
  fi

  cat >"$PROFILE_OUTPUT" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>PayloadContent</key>
    <array>
        <dict>
            <key>PayloadContent</key>
            <dict>
                <key>com.brave.Browser</key>
                <dict>
                    <key>Forced</key>
                    <array>
                        <dict>
                            <key>mcx_preference_settings</key>
                            <dict>
EOF

  while IFS=$'\t' read -r key type value; do
    [[ -z "$key" ]] && continue
    printf '                                <key>%s</key>\n' "$key" >>"$PROFILE_OUTPUT"
    xml_value "$type" "$value" >>"$PROFILE_OUTPUT"
  done <"$POLICY_FILE"

  cat >>"$PROFILE_OUTPUT" <<EOF
                            </dict>
                        </dict>
                    </array>
                </dict>
            </dict>
            <key>PayloadDescription</key>
            <string>Persistent Brave Browser managed policies for macOS.</string>
            <key>PayloadDisplayName</key>
            <string>Brave Browser Policies</string>
            <key>PayloadEnabled</key>
            <true/>
            <key>PayloadIdentifier</key>
            <string>com.jk.brave.policy.payload</string>
            <key>PayloadType</key>
            <string>com.apple.ManagedClient.preferences</string>
            <key>PayloadUUID</key>
            <string>${payload_uuid}</string>
            <key>PayloadVersion</key>
            <integer>1</integer>
        </dict>
    </array>
    <key>PayloadDescription</key>
    <string>Installs persistent managed preferences for Brave Browser on macOS.</string>
    <key>PayloadDisplayName</key>
    <string>Brave Browser Policy Profile</string>
    <key>PayloadIdentifier</key>
    <string>com.jk.brave.policy.profile</string>
    <key>PayloadRemovalDisallowed</key>
    <false/>
    <key>PayloadType</key>
    <string>Configuration</string>
    <key>PayloadUUID</key>
    <string>${profile_uuid}</string>
    <key>PayloadVersion</key>
    <integer>1</integer>
</dict>
</plist>
EOF

  plutil -lint "$PROFILE_OUTPUT" >/dev/null
  log ""
  log "Done."
  log "Generated mobileconfig: $PROFILE_OUTPUT"
  log "Install it in System Settings > General > Device Management."
  log "Then open brave://policy and click \"Reload policies\"."
}

finish_apply() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    log "[dry-run] No changes were written."
    return
  fi

  sudo chmod 644 "$PLIST"
  sudo chown root:wheel "$PLIST"
  killall cfprefsd 2>/dev/null || true

  if [[ "$RESTART_BRAVE" -eq 1 ]]; then
    killall "$BUNDLE_NAME" 2>/dev/null || true
    open -a "$BUNDLE_NAME" 2>/dev/null || true
  fi

  log ""
  log "Done."
  log "Open brave://policy and click \"Reload policies\"."
}

finish() {
  if [[ "$ACTION" == "mobileconfig" ]]; then
    write_mobileconfig
  else
    finish_apply
  fi
}

apply_brave_features() {
  log "Applying: Brave feature debloat"
  policy_set "BraveAIChatEnabled" "bool" "false"
  policy_set "BraveRewardsDisabled" "bool" "true"
  policy_set "BraveWalletDisabled" "bool" "true"
  policy_set "BraveVPNDisabled" "bool" "true"
  policy_set "BraveNewsDisabled" "bool" "true"
  policy_set "BraveTalkDisabled" "bool" "true"
  policy_set "TorDisabled" "bool" "true"
}

apply_telemetry() {
  log "Applying: telemetry and reporting shutdown"
  policy_set "BraveP3AEnabled" "bool" "false"
  policy_set "BraveStatsPingEnabled" "bool" "false"
  policy_set "MetricsReportingEnabled" "bool" "false"
  policy_set "BraveWebDiscoveryEnabled" "bool" "false"
  policy_set "UrlKeyedAnonymizedDataCollectionEnabled" "bool" "false"
  policy_set "UserFeedbackAllowed" "bool" "false"
  policy_set "WebRtcEventLogCollectionAllowed" "bool" "false"
}

apply_shields_privacy() {
  log "Applying: Brave Shields and privacy protections"
  policy_set "DefaultBraveAdblockSetting" "integer" "2"
  policy_set "DefaultBraveFingerprintingV2Setting" "integer" "3"
  policy_set "DefaultBraveReferrersSetting" "integer" "2"
  policy_set "BraveTrackingQueryParametersFilteringEnabled" "bool" "true"
  policy_set "BraveDeAmpEnabled" "bool" "true"
  policy_set "BraveDebouncingEnabled" "bool" "true"
  policy_set "BraveGlobalPrivacyControlEnabled" "bool" "true"
  policy_set "BraveReduceLanguageEnabled" "bool" "true"
}

apply_passwords_autofill_payments() {
  log "Applying: password manager, autofill, and payments shutdown"
  policy_set "PasswordManagerEnabled" "bool" "false"
  policy_set "PasswordLeakDetectionEnabled" "bool" "false"
  policy_set "AutofillAddressEnabled" "bool" "false"
  policy_set "AutofillCreditCardEnabled" "bool" "false"
  policy_set "PaymentMethodQueryEnabled" "bool" "false"
  policy_set "ImportSavedPasswords" "bool" "false"
  policy_set "ImportAutofillFormData" "bool" "false"
  policy_set "ImportHistory" "bool" "false"
}

apply_search_language() {
  log "Applying: search suggestions, spelling, error pages, and translation shutdown"
  policy_set "SearchSuggestEnabled" "bool" "false"
  policy_set "SpellCheckServiceEnabled" "bool" "false"
  policy_set "AlternateErrorPagesEnabled" "bool" "false"
  policy_set "TranslateEnabled" "bool" "false"
}

apply_safe_browsing_standard() {
  log "Applying: Safe Browsing standard protection with extra reporting disabled"
  policy_set "SafeBrowsingProtectionLevel" "integer" "1"
  policy_set "SafeBrowsingExtendedReportingEnabled" "bool" "false"
  policy_set "SafeBrowsingDeepScanningEnabled" "bool" "false"
  policy_set "SafeBrowsingSurveysEnabled" "bool" "false"
}

apply_network_dns() {
  log "Applying: DNS and network behavior"
  policy_set "DnsOverHttpsMode" "string" "automatic"
  policy_set "NetworkPredictionOptions" "integer" "2"
  policy_set "QuicAllowed" "bool" "true"
}

apply_performance_ui() {
  log "Applying: performance and UI cleanup"
  policy_set "HighEfficiencyModeEnabled" "bool" "true"
  policy_set "BatterySaverModeAvailability" "integer" "2"
  policy_set "HardwareAccelerationModeEnabled" "bool" "true"
  policy_set "DiskCacheSize" "integer" "262144000"
  policy_set "BrowserLabsEnabled" "bool" "false"
  policy_set "LiveCaptionEnabled" "bool" "false"
  policy_set "AccessibilityImageLabelsEnabled" "bool" "false"
  policy_set "NTPCustomBackgroundEnabled" "bool" "false"
  policy_set "DefaultBrowserSettingEnabled" "bool" "false"
}

apply_genai() {
  log "Applying: Chromium/Chrome GenAI shutdown"
  policy_set "CreateThemesSettings" "integer" "2"
  policy_set "DevToolsGenAiSettings" "integer" "2"
  policy_set "HelpMeWriteSettings" "integer" "2"
  policy_set "HistorySearchSettings" "integer" "2"
}

apply_variations() {
  log "Applying: Chrome Variations restriction"
  policy_set "ChromeVariations" "integer" "2"
}

apply_default() {
  log "Applying default full policy set..."
  apply_brave_features
  apply_telemetry
  apply_shields_privacy
  apply_passwords_autofill_payments
  apply_search_language
  apply_safe_browsing_standard
  apply_network_dns
  apply_performance_ui
  apply_genai
  apply_variations
}

print_interactive_menu() {
  cat <<'EOF'

Choose policy groups to apply.
Enter numbers separated by spaces, or type "all".

  1) Brave feature debloat
     Disable Leo AI, Rewards, Wallet, VPN, News, Talk, Tor.

  2) Telemetry and reporting shutdown
     Disable P3A, usage ping, metrics, Web Discovery, URL keyed data, feedback.

  3) Brave Shields and privacy protections
     Enable adblock, fingerprinting protection, referrer protection, De-AMP,
     debouncing, GPC, language fingerprinting reduction.

  4) Password manager, autofill, and payments shutdown
     Disable Brave password manager, leak detection, address autofill,
     credit-card autofill, payment method queries, and related imports.

  5) Search suggestions, spelling, error pages, and translation shutdown
     Disable search suggestions, cloud spellcheck, alternate error pages,
     and translation.

  6) Safe Browsing standard mode
     Keep Standard protection and disable extended reporting, deep scanning,
     and surveys.

  7) DNS and network behavior
     Set Secure DNS mode to automatic, disable network prediction, allow QUIC.

  8) Performance and UI cleanup
     Enable memory saver and hardware acceleration; disable Browser Labs,
     Live Caption, image labels, NTP custom background, default browser prompt.

  9) Chromium/Chrome GenAI shutdown
     Disable Create Themes, DevTools GenAI, Help Me Write, AI History Search.

 10) Chrome Variations restriction
     Restrict Chrome Variations / field trials.

  0) Cancel

EOF
}

apply_interactive() {
  local selection item

  print_interactive_menu
  read -r -p "Selection: " selection

  if [[ "$selection" == "0" ]]; then
    log "Cancelled."
    exit 0
  fi

  if [[ "$selection" == "all" || "$selection" == "ALL" ]]; then
    apply_default
    return
  fi

  for item in $selection; do
    case "$item" in
      1) apply_brave_features ;;
      2) apply_telemetry ;;
      3) apply_shields_privacy ;;
      4) apply_passwords_autofill_payments ;;
      5) apply_search_language ;;
      6) apply_safe_browsing_standard ;;
      7) apply_network_dns ;;
      8) apply_performance_ui ;;
      9) apply_genai ;;
      10) apply_variations ;;
      *) log "Skipping unknown selection: $item" ;;
    esac
  done
}

managed_keys() {
  cat <<'EOF'
AccessibilityImageLabelsEnabled
AlternateErrorPagesEnabled
AutofillAddressEnabled
AutofillCreditCardEnabled
BatterySaverModeAvailability
BraveAIChatEnabled
BraveDeAmpEnabled
BraveDebouncingEnabled
BraveGlobalPrivacyControlEnabled
BraveNewsDisabled
BraveP3AEnabled
BraveReduceLanguageEnabled
BraveRewardsDisabled
BraveStatsPingEnabled
BraveTalkDisabled
BraveTrackingQueryParametersFilteringEnabled
BraveVPNDisabled
BraveWalletDisabled
BraveWebDiscoveryEnabled
BrowserLabsEnabled
ChromeVariations
CreateThemesSettings
DefaultBraveAdblockSetting
DefaultBraveFingerprintingV2Setting
DefaultBraveReferrersSetting
DefaultBrowserSettingEnabled
DevToolsGenAiSettings
DiskCacheSize
DnsOverHttpsMode
HardwareAccelerationModeEnabled
HelpMeWriteSettings
HighEfficiencyModeEnabled
HistorySearchSettings
ImportAutofillFormData
ImportHistory
ImportSavedPasswords
LiveCaptionEnabled
MetricsReportingEnabled
NTPCustomBackgroundEnabled
NetworkPredictionOptions
PasswordLeakDetectionEnabled
PasswordManagerEnabled
PaymentMethodQueryEnabled
QuicAllowed
SafeBrowsingDeepScanningEnabled
SafeBrowsingExtendedReportingEnabled
SafeBrowsingProtectionLevel
SafeBrowsingSurveysEnabled
SearchSuggestEnabled
SpellCheckServiceEnabled
TorDisabled
TranslateEnabled
UrlKeyedAnonymizedDataCollectionEnabled
UserFeedbackAllowed
WebRtcEventLogCollectionAllowed
EOF
}

restore_policies() {
  log "Removing policies managed by this script..."
  while IFS= read -r key; do
    [[ -z "$key" ]] && continue
    plist_delete "$key"
  done < <(managed_keys)
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --default)
      MODE="default"
      shift
      ;;
    --interactive|-i)
      MODE="interactive"
      shift
      ;;
    --restore)
      MODE="restore"
      shift
      ;;
    --mobileconfig)
      ACTION="mobileconfig"
      shift
      ;;
    --output)
      ACTION="mobileconfig"
      if [[ $# -lt 2 ]]; then
        echo "Error: --output requires a path." >&2
        exit 1
      fi
      PROFILE_OUTPUT="$2"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --no-restart)
      RESTART_BRAVE=0
      shift
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage
      exit 1
      ;;
  esac
done

require_macos

if [[ "$MODE" == "restore" && "$ACTION" == "mobileconfig" ]]; then
  echo "Error: --restore only supports plist mode. Remove the installed profile in System Settings instead." >&2
  exit 1
fi

if [[ "$ACTION" == "apply" ]]; then
  ensure_plist
  backup_plist
fi

case "$MODE" in
  default)
    apply_default
    ;;
  interactive)
    apply_interactive
    ;;
  restore)
    restore_policies
    ;;
  *)
    echo "Unknown mode: $MODE" >&2
    exit 1
    ;;
esac

finish
