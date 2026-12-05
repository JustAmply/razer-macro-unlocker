# Razer Macro Unlocker

Use your Razer macro keys on Windows x64 without Synapse. Keep their native F13–F24 output or assign shortcuts, virtual desktops, apps, files, folders, and websites.

## Install

1. Download `RazerMacroUnlocker-App-<version>-windows-x64.zip` from [Releases](https://github.com/JustAmply/razer-macro-unlocker/releases).
2. Extract the entire ZIP into a permanent folder and keep the files together.
3. Run `RazerMacroUnlocker.exe`. The app ZIP includes the keyboard helper and the .NET runtime.
4. To use the defaults, press an M key in your target app's keyboard-binding settings. The first five assignments map M1–M5 to F13–F17. Device layouts vary.

## Assign keys and manage startup

On **Keys**, select a key, choose its action and target, then click **Save**. **Test** runs the draft once. **Add key** adds an assignment for another physical key on compatible hardware. An identical input and output keeps the original hardware key event.

In **Settings**, enable **Launch at login** to start saved assignments in the background. Closing the editor keeps the background app running. Open the executable again to edit settings. If you move the app, open the new copy and save the startup setting again.

To uninstall, turn off **Launch at login**, save, choose **Stop background app**, then remove the extracted folder. Keep `%LOCALAPPDATA%\Razer Macro Unlocker\settings.json` if you want to reuse your assignments.

## Troubleshooting

- **An M key does nothing.** Close Synapse if it changes the keyboard mode. Reconnect the keyboard, then choose **Settings → Reconnect keyboard**. Verify the key in the target app. Device detection alone cannot confirm key output.
- **A virtual desktop action fails.** Create the desktop in Windows first. Positions follow the Windows desktop overview. Windows updates can affect the bundled desktop adapter.
- **The target ignores a shortcut.** Release held modifiers and try the shortcut in the target app. Elevated apps and some games restrict simulated input. Check the game's rules before using custom shortcuts.
- **Login startup fails.** Open the editor to see assignment errors. Fatal startup errors go to `%LOCALAPPDATA%\Razer Macro Unlocker\background-error.txt`.

## Build from source

Build on Windows x64 with the .NET 10 SDK and the Python version in the repository. [Python version](https://github.com/JustAmply/razer-macro-unlocker/blob/main/.python-version)

```powershell
python -m pip install -r scripts/requirements-build.txt
./scripts/build-razer-app.ps1
```

The app is built in `dist/RazerMacroUnlocker`. The default build uses the installed .NET Desktop Runtime. Pass `-SelfContained` to bundle it. The CI workflow lists the local checks. [CI workflow](https://github.com/JustAmply/razer-macro-unlocker/blob/main/.github/workflows/tests.yml)

## Legacy command line

The separate executable on the Releases page is the legacy keyboard helper. Run it or `razer_unlocker.pyw` with `--help` for commands and `--list-devices` for known device IDs and reported layouts. Use `--test` for the interactive key display and Escape to exit.
