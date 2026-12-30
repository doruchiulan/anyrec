# GitHub releases

Push a new `vX.Y.Z` tag to run `.github/workflows/release.yml`. The tag must match
the version in `Sources/anyrec/AnyRec.swift`. The workflow tests the tagged code,
builds universal Apple Silicon and Intel binaries, signs with Developer ID,
notarizes both products, verifies the extracted downloads, and publishes:

- `AnyRec-X.Y.Z.dmg` contains AnyRec and an Applications shortcut. Both the app and disk image carry a notarization ticket.
- `anyrec-X.Y.Z-universal.tar.gz`: CLI and its embedded Whisper framework.
- `SHA256SUMS`: checksums of both downloads.
- `appcast.xml` points Sparkle at the signed DMG.

The workflow uses GitHub's `macos-26` runner and its default Xcode. See the
[runner image inventory](https://github.com/actions/runner-images) for available tools.

## Parallel builds

Tests and the two release builds run on separate Macs. Each build compiles both
executables for one architecture. The jobs use read-only repository access.
They pass unsigned binaries to the packaging job in tar archives so framework
links and file modes survive the transfer. The Apple Silicon archive also carries
the universal Whisper and Sparkle frameworks and Sparkle's signing tool.

The packaging job waits for all three jobs. Before importing signing credentials
it checks that the builds and tests used the same commit, Xcode version and
`Package.resolved`. It joins each pair of binaries with `lipo` and verifies both
architectures. Only this job can publish. If the unsigned artifacts have expired
after a day, rerun all jobs for the tag.

A local `scripts/release.sh` still builds both architectures in one SwiftPM
invocation. Both paths reuse the compiled app when creating the bundle.

## One-time setup

Add these repository secrets under **Settings → Secrets and variables → Actions**:

| Secret | Value |
|---|---|
| `ANYREC_CERTIFICATE_BASE64` | Base64 of a Developer ID Application certificate exported with its private key as a password-protected `.p12`. |
| `ANYREC_CERTIFICATE_PASSWORD` | Password protecting that `.p12`. |
| `ANYREC_NOTARY_KEY` | Contents of an App Store Connect **team API key** `.p8` authorized for notarization. |
| `ANYREC_NOTARY_KEY_ID` | That API key's ID. |
| `ANYREC_NOTARY_ISSUER_ID` | That API key's issuer ID. |

The signing identity defaults to `Developer ID Application: Doru Chiulan (D33CLM268G)`.
Set the repository variable `ANYREC_SIGN_IDENTITY` if the imported certificate has
a different identity. The workflow requires a valid Developer ID identity and
never falls back to ad-hoc signing.

Use GitHub's secret editor or `gh secret set` with file/stdin input. Do not paste
private keys or passwords into source, command arguments, or chat. The temporary
runner keychain and imported files are removed even after a failed release.
The workflow uses `GITHUB_TOKEN`; a separate GitHub PAT is not required.

Certificate import follows GitHub's
[macOS signing guidance](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications).
No provisioning profile is needed for this Developer ID distribution.

## Publish a version

1. Update `version:` in `Sources/anyrec/AnyRec.swift` and commit the intended app
   changes, workflow, scripts, and required resources. A tag contains committed
   files only; untracked local files cannot be built on GitHub.
2. Write `release-notes/X.Y.Z.md`: what changed, for the people installing it, in
   headings and bullets (see the earlier files there), ending with the Downloads
   section. The workflow publishes it as the release's notes and refuses to start
   without it, so commit it with the version bump.
3. Push that commit, then create and push its matching version tag:

   ```bash
   git tag -a v0.4.0 -m 'AnyRec 0.4.0'
   git push origin v0.4.0
   ```

4. Follow **Actions → Release**. Publication happens only after tests, signing,
   notarization, archive checks, and artifact upload succeed.
5. Update the Homebrew formula and cask version/checksums separately if distributing
   through the tap. For the first DMG release, change the cask URL suffix from `.zip` to `.dmg` alongside its version and checksum. The workflow does not edit those files.

6. After the release is public, update the three DMG links in `website/index.html` to the published asset URL. Check the download and deploy the website.

Use a new version for each release; the commands above illustrate `v0.4.0`.
Only numeric stable tags are supported. Existing releases are never overwritten.

To retry a failed build for an existing tag, use **Actions → Release → Run workflow**
and enter the tag. Manual dispatch becomes available once the workflow is on the
default branch. If publication failed after creating a draft release, inspect its
assets and either finish that draft manually or remove the draft before retrying.
Published release tags must not be moved or reused.

## Build the installer

With Python 3.11 or later available as `python3`, run:

```bash
scripts/bundle-app.sh release
scripts/package-app.sh dist/AnyRec.app dist/AnyRec-preview.dmg
```

The packaging script installs the pinned disk-image tools into a project-local virtual environment. Finder reads the icon positions and background from the image on first open. The editable artwork is in `Resources/Installer/`.

## Local verification

```bash
swift test
python3 scripts/tests/test-release.py
python3 scripts/tests/test-release-slices.py
for script in scripts/{ci-signing,release-tag,release-slices,verify-release}.sh; do bash -n "$script" || exit 1; done
ANYREC_REQUIRE_NOTARIZATION=1 scripts/release.sh 0.4.0
ANYREC_REQUIRE_NOTARIZATION=1 bash scripts/verify-release.sh 0.4.0
```

Use the source version in the last two commands. Local notarization uses the
`anyrec-notary` keychain profile unless `ANYREC_NOTARY_PROFILE` overrides it.
Set `ANYREC_NOTARY_KEYCHAIN` if that profile is in a separate keychain.
Without strict mode, local builds may still produce ad-hoc or unnotarized artifacts;
the GitHub release workflow always enables strict mode.

## Rules to keep

- The bundle records the build SDK in `LC_BUILD_VERSION` and retains the macOS 15.2
  deployment target. AppKit places the recording actions, inspector toggle and tabs
  in the native window toolbar. The inspector is attached to the `NavigationSplitView`,
  not to the recording page: only there is it a full-height column with its own section
  of the toolbar (its tabs centred, the toggle at the trailing edge). Inside the detail
  it shared one toolbar strip with the page, the page's buttons ran over it, and keeping
  them apart took measured spacer items (`ToolbarStrip`, removed). Its toolbar items are
  declared only while it is shown — a collapsed inspector still contributes them — and
  the toggle moves to the page's toolbar while it is closed. `.searchable` goes on the
  split view *inside* `.inspector`: outside it, the field was placed twice.
- The cask's token is `anyrec-app`, not `anyrec`. A cask and a formula sharing one
  token in a tap conflict: with the cask installed, a formula install completes but
  links nothing, and `anyrec` quietly leaves `PATH`.
- The formula re-signs the CLI and whisper.framework ad hoc in `post_install`. Homebrew
  rewrites the framework's install name to a path in the keg and signs it ad hoc; the
  binary, signed with a Team ID and the hardened runtime, then refused to load it ("different
  Team IDs"), so the Homebrew CLI did not start from 0.5.0 until this was found in 0.7.0.
  Formulae are not quarantined, so nothing there needs notarization. `post_install` prints
  a deprecation warning on Homebrew 7; `post_install_steps` would break older Homebrews.
- The app updates itself with Sparkle (2.10.1, app only; the CLI stays on Homebrew).
  The feed is `appcast.xml`, uploaded with every release, read from
  `releases/latest/download/appcast.xml` (`SUFeedURL`); each download is EdDSA-signed and
  checked against `SUPublicEDKey`. CI fails a release without `SPARKLE_PRIVATE_KEY`.
  Automatic checks need the owner's yes (Sparkle's second-launch question, Settings ›
  General); Check for Updates… is always explicit. An update never interrupts a call: a
  scheduled check's window is withheld while recording, during a call or background
  work, and offered as a row in the menu bar panel; an accepted update's relaunch waits
  until nothing is recorded or saved. The cask must not say `auto_updates true` until the
  release after the first one with Sparkle: with it, `brew upgrade` skips the app, and
  0.7.0, which has no updater, would never reach one.
- The app has to be notarised, and a cask does not get you out of it. Casks apply
  the quarantine flag — `--no-quarantine` is the opt-out — so an unnotarised
  bundle installs and then refuses to open: `spctl` says `rejected: Unnotarized
  Developer ID`, and clearing the attribute by hand is the only way in. Formulae
  are the ones that install unquarantined, which is why the CLI never needed any
  of this, and why reading across from `Formula/anyrec.rb` gets it wrong.
- The public app download is a signed DMG. The packaging script uses a private `ditto` archive to notarize the app before placing it in the disk image.
