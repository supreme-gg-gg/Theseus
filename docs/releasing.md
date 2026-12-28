# Releasing

A version tag builds both apps on GitHub and publishes them as a GitHub Release
(`.github/workflows/release.yml`):

```bash
git tag v0.6.0 && git push origin v0.6.0
```

- **Mac:** `Theseus-0.6.0-mac.dmg`, built by `tools/package-mac.sh` (the same steps as `make app`, in release mode, with the version from the tag). `make dmg` does the same on your Mac.
- **iPhone:** `Theseus-0.6.0-iphone-unsigned.ipa`, for sideloading with AltStore, SideStore or Sideloadly.
- **Notes:** taken from `docs/release-v0.6.0.md` (or `docs/release-v0.6.md`) when it exists, followed by install steps and GitHub's list of merged PRs.
- You can also make the release by hand on GitHub (**Releases → Draft a new release**, with a new tag): publishing it pushes the tag, and the workflow then adds the files and install steps to that release and keeps your title and text.
- A tag with a dash, such as `v1.0.0-beta.1`, is published as a pre-release. **Actions → Release → Run workflow** builds without publishing; the files are in the run's artifacts.
- **The version in the apps is the tag.** There is no number to edit before a release, and the workflow stops if either app shows another version than its tag. See DEVELOPER.md, "Versions".
- `swift test` (tier 0) runs first. Run the release tiers from DEVELOPER.md before tagging.

## Signing the Mac app

Without secrets the app has an ad-hoc signature: it runs, but macOS blocks the first launch until the person clicks
**Open Anyway** in System Settings → Privacy & Security (the release notes say so). With a paid Apple Developer
account the workflow signs it with a Developer ID and has Apple notarize it, and it opens like any downloaded app.

Add these under **Settings → Secrets and variables → Actions**:

| Secret | What it is |
|---|---|
| `MACOS_CERT_P12` | A **Developer ID Application** certificate with its private key, exported from Keychain Access as `.p12`, then `base64 -i cert.p12 \| pbcopy` |
| `MACOS_CERT_PASSWORD` | The password you gave the `.p12` |
| `NOTARY_KEY_P8` | An App Store Connect API key (Users and Access → Integrations → App Store Connect API, role Developer): `base64 -i AuthKey_XXXX.p8 \| pbcopy` |
| `NOTARY_KEY_ID` | That key's ID |
| `NOTARY_ISSUER` | The Issuer ID shown above the keys |

The signed build uses the hardened runtime with `Resources/Theseus.entitlements` (microphone access).
