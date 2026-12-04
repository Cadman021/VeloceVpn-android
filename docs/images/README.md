# Product screenshots

These images show the actual development build on a physical Android 16 device (2312FPCA6G), captured on 2026-12-04. Both sets use the dark theme: English with LTR layout for the main `README.md`, and Persian with RTL layout for `README.fa.md`.

| Screen | English (`README.md`) | Persian (`README.fa.md`) |
| --- | --- | --- |
| Connection controls and traffic counters | `home-en-dark.png` | `home-fa-dark.png` |
| Country groups and individual server selection | `locations-en-dark.png` | `locations-fa-dark.png` |
| Routing, auto-connect, language and theme settings | `settings-en-dark.png` | `settings-fa-dark.png` |

Only the personal system status area was cropped; images were resized to 720 pixels wide. App state, traffic numbers and latency values were not fabricated or edited. The English home screen shows a disconnected tunnel. A connected tunnel or a latency value in a screenshot is not evidence of current server availability or a performance benchmark.

To replace an image, set the app to the matching language and dark theme, open the corresponding screen on a device, capture it with `adb exec-out screencap -p` using binary-safe output, remove personal system UI, check for sensitive server details, and save under the same name. Keep the main English README linked to `*-en-dark.png` and the Persian README linked to `*-fa-dark.png`.
