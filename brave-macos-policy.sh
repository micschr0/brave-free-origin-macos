#!/bin/bash
# MIT; based on Johnny-Kao/brave-free-origin-macos (upstream copyright 2026).
# Profile generator only: never installs software or changes system preferences.
set -euo pipefail

usage() {
  cat <<'HELP'
Usage: bash brave-macos-policy.sh [--mobileconfig] [--system-dns]
       [--external-password-manager] [--output FILE] [--dry-run]
       bash brave-macos-policy.sh --help

Default: print a removable, privacy-focused profile to stdout.
--system-dns                 Use the system resolver (disable browser DoH).
--external-password-manager  Disable built-in password saving and autofill.
--output FILE                Write a new file, refusing to overwrite.
--dry-run                    Print the full proposed profile; never write a file.
--mobileconfig               Compatibility alias; generation only.
No sudo, system changes, browser restart or network access.
Install/remove the profile manually in System Settings > General > Device Management.
HELP
}

system_dns=false
external_password_manager=false
dry_run=false
output=''
while [[ $# -gt 0 ]]; do
  case "$1" in
    --mobileconfig|--default|--no-restart) shift ;;
    --system-dns) system_dns=true; shift ;;
    --external-password-manager) external_password_manager=true; shift ;;
    --dry-run) dry_run=true; shift ;;
    --output)
      if [[ $# -lt 2 || -z "$2" || "$2" == --* ]]; then
        printf '%s\n' 'Error: --output requires a path.' >&2; exit 2
      fi
      output="$2"; shift 2 ;;
    --help|-h) usage; exit 0 ;;
    --restore|--apply|--interactive)
      printf '%s\n' 'Direct mutation and legacy restore have been removed. See README.' >&2
      exit 2 ;;
    *) printf 'Unknown argument: %s\n' "$1" >&2; exit 2 ;;
  esac
done

# All keys/types/values are literal allowlisted data, never interpolated from input.
# Fixed UUIDs and identifiers allow predictable replacement, not stackable variants.
render() {
  cat <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>PayloadType</key><string>Configuration</string>
  <key>PayloadVersion</key><integer>1</integer>
  <key>PayloadIdentifier</key><string>org.brave-privacy.local.profile</string>
  <key>PayloadUUID</key><string>EA6D1F8F-0E44-4E53-A217-7516E5B1D886</string>
  <key>PayloadDisplayName</key><string>Brave Privacy Baseline</string>
  <key>PayloadDescription</key><string>Local Brave Stable preferences. Review before installing. Not affiliated with Brave Software.</string>
  <key>PayloadRemovalDisallowed</key><false/>
  <key>PayloadContent</key>
  <array><dict>
    <key>PayloadType</key><string>com.apple.ManagedClient.preferences</string>
    <key>PayloadVersion</key><integer>1</integer>
    <key>PayloadIdentifier</key><string>org.brave-privacy.local.profile.preferences</string>
    <key>PayloadUUID</key><string>42D7F3BE-669C-4AD4-8E0B-9948491CD353</string>
    <key>PayloadDisplayName</key><string>Brave Stable Policies</string>
    <key>PayloadContent</key><dict>
      <key>com.brave.Browser</key><dict>
        <key>Forced</key><array><dict>
          <key>mcx_preference_settings</key><dict>
            <key>BraveAIChatEnabled</key><false/>
            <key>BraveRewardsDisabled</key><true/>
            <key>BraveWalletDisabled</key><true/>
            <key>BraveVPNDisabled</key><true/>
            <key>BraveNewsDisabled</key><true/>
            <key>BraveTalkDisabled</key><true/>
            <key>BraveP3AEnabled</key><false/>
            <key>BraveStatsPingEnabled</key><false/>
            <key>BraveWebDiscoveryEnabled</key><false/>
            <key>BraveWaybackMachineEnabled</key><false/>
            <key>DefaultBraveFingerprintingV2Setting</key><integer>3</integer>
            <key>DefaultBraveReferrersSetting</key><integer>2</integer>
            <key>BraveTrackingQueryParametersFilteringEnabled</key><true/>
            <key>BraveDeAmpEnabled</key><true/>
            <key>BraveDebouncingEnabled</key><true/>
            <key>BraveGlobalPrivacyControlEnabled</key><true/>
            <key>BraveReduceLanguageEnabled</key><true/>
            <key>MetricsReportingEnabled</key><false/>
            <key>UrlKeyedAnonymizedDataCollectionEnabled</key><false/>
            <key>SearchSuggestEnabled</key><false/>
            <key>SpellCheckServiceEnabled</key><false/>
            <key>NetworkPredictionOptions</key><integer>2</integer>
            <key>HardwareAccelerationModeEnabled</key><true/>
XML
  if [[ "$system_dns" == true ]]; then
    printf '%s\n' '            <key>DnsOverHttpsMode</key><string>off</string>'
  fi
  if [[ "$external_password_manager" == true ]]; then
    cat <<'XML'
            <key>PasswordManagerEnabled</key><false/>
            <key>AutofillAddressEnabled</key><false/>
            <key>AutofillCreditCardEnabled</key><false/>
XML
  fi
  cat <<'XML'
          </dict>
        </dict></array>
      </dict>
    </dict>
  </dict></array>
</dict>
</plist>
XML
}

if [[ "$dry_run" == true || -z "$output" ]]; then
  render
else
  # Refuse even a dangling symlink or existing directory.
  if [[ -e "$output" || -L "$output" ]]; then
    printf 'Refusing to overwrite: %s\n' "$output" >&2
    exit 2
  fi
  (umask 077; set -o noclobber; render > "$output")
  printf 'Generated %s (not installed).\n' "$output" >&2
fi
