# Brave Privacy Profile for macOS

A profile-first hardening revision of [Johnny-Kao/brave-free-origin-macos](https://github.com/Johnny-Kao/brave-free-origin-macos), based on upstream commit `f7a793751bea2f6c86b3861b51249b2f39c61964` (MIT license retained). Unofficial; not Brave Origin.

## Install on macOS (Stable channel)

Choose **one** profile. Both use the same fixed identifier so variants are intended as replacements, not independent profiles.

- `profiles/baseline.mobileconfig`: privacy baseline; DNS and password manager are not forced.
- `profiles/local-dns.mobileconfig`: additionally disables browser DNS-over-HTTPS and built-in password saving/autofill. Use only if your system DNS path is trusted and your external password manager is working.

No script execution is needed to install a pre-generated profile.

```sh
plutil -lint profiles/local-dns.mobileconfig
open profiles/local-dns.mobileconfig
```

Review the downloaded profile in System Settings > General > Device Management, then install it manually. It targets only Brave Stable (`com.brave.Browser`); mandatory policies may affect multiple Brave profiles/users depending on the installation scope. Before installing, check for existing organization-managed policies; do not install on a managed work device without approval. Use recent Brave Stable (Chromium 142 or newer for the newest included Brave-specific policies). Quit/reopen Brave normally. Open `brave://policy`, reload policies, and check errors, source and values. Recheck after a macOS reboot.

For removal, remove this profile from Device Management and restart Brave normally. This releases its policies; it does not delete browser data, restore prior user preferences that may have changed, or remove unrelated profiles. If migrating from the upstream script, its existing system plist is separate. Review and restore from your original backup first; this project never deletes unmanaged keys or changes that file.

## Generate a profile (optional)

Uses Bash and standard system commands only; no sudo, network, installer, browser restart or third-party package. Compatible in design with macOS /bin/bash. Generates deterministic output; no changes unless you explicitly request an output file.

```sh
bash brave-macos-policy.sh --system-dns --external-password-manager --dry-run
bash brave-macos-policy.sh --system-dns --external-password-manager --output brave-privacy.mobileconfig
```

Without flags the script prints the baseline XML to stdout. `--output` creates a new file without overwriting an existing file or symlink. `--dry-run` always displays the entire profile and ignores output paths. Legacy `--apply`, `--restore` and `--interactive` are intentionally rejected. Never run this script with sudo.

## Policy choices

Baseline disables analytics/usage ping, Web Discovery, optional commercial features (Leo, Rewards, Wallet, VPN, News, Talk), Wayback integration, search suggestions, cloud spell checking and network prefetching. Standard fingerprinting protection and referrer/query/bounce/language protections are enforced. GPC and GPU acceleration remain enabled. This is not an anonymity guarantee.

Not forced:
- Chrome/Brave feature variations: can deliver critical fixes; leave defaults.
- Safe Browsing, download scanning and password leak checks: preserve existing protection. Verify Safe Browsing Standard or stronger manually.
- Cache, battery saver, memory saver, QUIC and Chrome-specific generative AI policies: leave defaults, avoid unproven performance effects.
- Adblock default policy: only supports allow/block, not explicit Aggressive. Set Aggressive manually.
- Tor, accessibility and translation: not silently removed.
- Browser updates, extensions, macOS settings, firewall, DNS server settings: untouched.

### Manual completion checklist

1. At `brave://settings/shields`: set trackers/ads to Aggressive, block third-party cookies, enable fingerprint protection and HTTPS upgrades (Strict if available and compatible); don't block all scripts or cookies. Disable individual protections only when you have diagnosed a site issue.
2. At `brave://settings/privacy`: verify Safe Browsing is enabled and unwanted reports/push messaging are disabled if not needed. WebRTC non-proxied UDP blocking is optional; it can impair calls/voice. Keep operational features you need.
3. Verify external password manager, ChatGPT sign-in, a long chat, uploads and voice if used. If local DNS is selected, verify the OS actually uses the trusted resolver at home and while away.
4. Verify automatic browser/component updates remain enabled. Keep the ChatGPT tab exempt from Memory Saver if you observe unnecessary reloads.

## Offline audit (optional)

From `brave://policy`, use Export to JSON after reload. Keep the exported report private: it may contain device, organization or other policy details. If Python 3 is already available:

```sh
python3 audit.py profiles/local-dns.mobileconfig /path/to/policies.json
```

The audit compares types, names, expected values, mandatory platform source and warnings/conflicts/ignored policies in the supported Chromium JSON schema. It exits 0 on matches, 1 on mismatches and 2 on unreadable/unsupported input. It never prints policy values or uploads the report. An unfamiliar schema fails closed; inspect the browser UI manually. This does not prove live policy effectiveness, DNS traffic, security or the absence of unrelated policies.

## Development with mise (optional)

[mise](https://mise.jdx.dev/) is the only additional development tool needed. It manages the pinned Python version; the scripts use only Python's standard library and Bash. No package manager, virtual environment, or additional linter is needed.

After reviewing `mise.toml`, run from the repository root:

```sh
mise trust
mise install
mise run check
```

Optional tasks:

```sh
mise run profile --system-dns --external-password-manager --dry-run
mise run profile --system-dns --external-password-manager --output brave-privacy.mobileconfig
mise run audit profiles/local-dns.mobileconfig /path/to/policies.json
```

The Python version is pinned in `mise.toml`; there is no generated artifact lockfile. Installing a pre-generated profile does not require mise or Python. All original commands work independently of mise.

## Test Brave in nono on Apple Silicon (optional)

With current mise and Brave Stable installed, review the project configuration
and run from this repository:

```sh
mise trust
mise run brave-test
```

After trusting the config once, use `mise run brave-test` for each launch.
Quit Brave with Command-Q before testing. The task installs the pinned nono
release from `nolabs-ai/nono` as needed and requires GitHub attestation on
download. It resolves that specific installation via mise and verifies the
binary's Developer ID and Gatekeeper status.

The project policy in `profiles/brave-nono.json` limits inherited environment
variables and blocks networking. The launcher grants read access to the Brave
app and write access to the fresh browser data directory. Before opening Brave,
it checks that this directory is writable, a harmless file outside it is denied,
an inherited test variable is filtered, and a loopback TCP connection is denied
with a permission error. Any failed or inconclusive check stops the launch.

In the new window, confirm the **Profile Path** under `brave://version` is inside
the directory printed in the terminal. Move the test directory to the Trash
after Brave closes if you no longer need it. Installed macOS configuration
profiles can still apply. The self-test samples the policy from a separate
process before launching Brave with the same rules. Check browser behavior on
the Mac as well.

## Verification

Without mise:

```sh
bash -n brave-macos-policy.sh
python3 -m unittest discover -s tests -v
```

Tests run in a Linux workspace: deterministic profiles, parsed plist shape, policy types/values, unsafe policy omissions, output collision handling, dry-run, removed modes and synthetic audit success/failures. Native macOS installation, reboot, Brave UI behavior and a real export audit are **not yet tested**.

Brave-specific policy names and declared Chromium version support were inspected in the official [policy definitions](https://github.com/brave/brave-core/tree/master/components/policy/resources/templates/policy_definitions/BraveSoftware) on 2026-12-28. Chromium-derived policies still need runtime confirmation in your Brave version. Official references: [Brave policies](https://support.brave.app/hc/en-us/articles/360039248271-Group-Policy), [Chromium policy list](https://chromeenterprise.google/policies/), [Apple configuration profiles](https://support.apple.com/guide/mac-help/configuration-profiles-standardize-settings-mh35561/mac), [Brave Griffin](https://github.com/brave/brave-browser/wiki/Brave-Variations-%28Griffin%29).

## License

MIT, see LICENSE. Attribution and copyright notice from upstream retained.
