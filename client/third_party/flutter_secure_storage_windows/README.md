Stands in for the pub.dev package of the same name (see `dependency_overrides`
in the app's `pubspec.yaml`). That one needs Visual Studio's optional ATL
component to build. This one is our own code, talks to Windows Credential
Manager directly, and has only what the app uses.
