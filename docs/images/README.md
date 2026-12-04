# Product screenshots

These images show the actual development build on a physical Android 16 device (2312FPCA6G), captured on 2026-12-04. The app uses Persian, RTL layout and the dark theme.

- `home-fa-dark.png`: connection controls and live traffic counters.
- `locations-fa-dark.png`: country groups and individual server selection.
- `settings-fa-dark.png`: routing, auto-connect, language and theme settings.

Only the personal system status area was cropped; images were resized to 720 pixels wide. App state and traffic numbers were not fabricated or edited. A connected tunnel in a screenshot is not evidence of server availability or a performance benchmark.

To replace an image, open the corresponding screen on a device, capture it with `adb exec-out screencap -p` using binary-safe output, remove personal system UI, check for sensitive server details, and save under the same name. Both READMEs reference these files.
