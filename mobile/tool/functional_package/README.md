# SuvdDent Functional Windows package

Separate from the offline Academic release. The runtime is local-only HTTPS.
The package includes no secrets, SQLite data, keys, or certificates. It reads
the owner's existing .NET User Secrets through DentalApi's preexisting user
secrets ID; nothing is copied into the archive. See the packaged Mongolian
launcher instructions. Nothing is sent by the packager.

Build the functional-only Flutter entry with `flutter build web --release
--no-pub --no-web-resources-cdn --target lib/functional_main.dart`. Use isolated
framework-dependent Release publish folders for DentalApi and this launcher:

```powershell
dotnet publish backend/DentalApi -c Release --no-self-contained -p:UseAppHost=false -o $api
dotnet publish mobile/tool/functional_package/SuvdDent.FunctionalLauncher.csproj -c Release --no-self-contained -p:UseAppHost=false -o $launcher
python mobile/tool/functional_package/package-functional-windows.py --web mobile/build/web --runtime $api --launcher-runtime $launcher --revision $revision --out $outputZip
```

Run extracted `START_FUNCTIONAL.cmd`. `-Port 7236` changes the loopback
HTTPS port; `-NoBrowser` disables automatic browser opening. `-DemoCatalog`
must be explicitly selected to use the clearly labelled synthetic catalog in
the separate `data-sample` profile, leaving ordinary functional data untouched.
For CI only, `-NoBrowser -DataDirectory <absolute empty direct child of the
system temp directory>` allows an isolated synthetic data folder. Trust a
localhost development certificate only with explicit user approval. Python is
needed to build the ZIP, not to launch the package.
