# Windows Store preparation

The Windows workflow launches the signed-out native application and checks that its window responds and closes. It builds and validates packages on the ephemeral runner without uploading them. Local packaging produces an unsigned test MSIX and a separate unsigned Inno Setup installer. Neither is a Store submission. The example identity is reserved for package checks. Do not install test certificates or change sideloading policy.

From the Flutter project directory on Windows, build the x64 release using the SDK revision pinned in the Windows workflow. Run the following commands in PowerShell for an internal package check.

```powershell
flutter build windows --release --no-pub
./packaging/build-msix.ps1
python packaging/verify-msix.py build/Hanasand-Desktop-x64.msix --test-identity
```

For a Store candidate, supply the app's exact identity name, publisher distinguished name and publisher display name from Partner Center. Set the corresponding three environment variables in the packaging session. The check rejects the example identity by default.

```powershell
./packaging/build-msix.ps1 -Identity $env:STORE_NAME -Publisher $env:STORE_PUBLISHER -PublisherDisplayName $env:STORE_DISPLAY
python packaging/verify-msix.py build/Hanasand-Desktop-x64.msix --identity $env:STORE_NAME --publisher $env:STORE_PUBLISHER --publisher-display-name $env:STORE_DISPLAY
Get-FileHash build/Hanasand-Desktop-x64.msix -Algorithm SHA256
```

The local check compares package identity, version, x64 binaries, required assets and file blocks against the embedded SHA-256 block map. It cannot authenticate an unsigned package. Keep the build hash separately. Device testing, feature parity, Store identity assignment, certification and submission remain separate release checks. None of the commands publish an app.
