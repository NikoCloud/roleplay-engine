# The app

One Flutter app for Windows and Android. Engine code goes in `../packages/engine`, which never imports Flutter.

```
flutter run -d windows
flutter analyze
flutter test
```

Windows 600 wide or more get a side rail. Narrower ones get the phone layout, so making the window narrow shows how the phone will look.
