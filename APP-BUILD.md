# Building the iPhone and Android apps

The web game is wrapped as a native app with [Capacitor](https://capacitorjs.com).
GitHub builds both apps for you. You don't need a Mac.

- **iPhone (.ipa):** built on GitHub's macOS runner with Xcode.
- **Android (.apk):** built on GitHub's Linux runner with the latest Android SDK.

## Getting the files

1. Open the **Actions** tab on GitHub and pick the latest **Build apps** run.
   It runs on every push to `main`, and you can also press **Run workflow**.
2. At the bottom of the run, under **Artifacts**, download `ios-signed-ipa`
   (or `ios-unsigned-ipa`) and `android-apk`. Each download is a .zip with the app inside.

## iPhone signing: the 3 secrets to add

Without these secrets the workflow still runs, but the .ipa is unsigned.

Go to **Settings > Secrets and variables > Actions > New repository secret** and add:

| Secret name | What goes in it |
| --- | --- |
| `IOS_CERTIFICATE_P12_BASE64` | Your signing certificate exported as a `.p12` file, converted to base64 text |
| `IOS_CERTIFICATE_PASSWORD` | The password you set when you exported the `.p12` |
| `IOS_PROVISIONING_PROFILE_BASE64` | Your `.mobileprovision` file, converted to base64 text |

The workflow reads the **team ID, bundle ID and install type** from the
provisioning profile, so you don't enter those anywhere.

- **Development or Ad Hoc profile:** installs straight onto the iPhones listed in the profile.
- **App Store profile:** makes an .ipa for TestFlight or App Store upload.
- **Wildcard profile (`*`):** uses the bundle ID `com.jeskco.lastescape` from `capacitor.config.json`.

The certificate has to match the profile. Use an Apple Development certificate
with a Development profile, and an Apple Distribution certificate with an Ad Hoc
or App Store profile.

### Making the base64 text

On a Mac (it copies the text to the clipboard):

```
base64 -i certificate.p12 | pbcopy
base64 -i profile.mobileprovision | pbcopy
```

On Windows PowerShell:

```
[Convert]::ToBase64String([IO.File]::ReadAllBytes("certificate.p12")) | Set-Clipboard
```

If you made your certificate with `openssl` instead of Keychain, create the
`.p12` with `openssl pkcs12 -export -legacy -inkey key.pem -in cert.pem -out certificate.p12`.

## Changing the game files

Edit the files in the repo root (`index.html`, `game.swf`, and so on) as before.
`npm run build` copies them into `www/`, and the workflow puts that folder into the apps.
`index 2.html` is not included.

## Costs

GitHub Actions is free on public repos. If the repo is made private, macOS
minutes cost $0.062 each after the free allowance, and one iPhone build takes
about 5 to 15 minutes.
