# Product screenshots

These images show the actual development build on a physical Android 16 device (2312FPCA6G), captured on 2026-12-17 with the Veloce Carbon design. All sets use the dark theme.

| Screen | English | Persian (`README.fa.md`) |
| --- | --- | --- |
| Home, disconnected | `home-en-dark.png` | `home-fa-dark.png` |
| Home, connected | `home-connected-en-dark.png` | — |
| Locations, expanded country with latency | `locations-en-dark.png` | `locations-fa-dark.png` |
| Settings | `settings-en-dark.png` | `settings-fa-dark.png` |
| Split tunneling | `split-tunneling-en-dark.png` | — |
| IP & Hostname Exclusions | `ip-exclusions-en-dark.png` | — |
| My Servers (empty state) | `my-servers-en-dark.png` | — |

The English set is linked from `README.md` and the French, Chinese and Russian READMEs. The French, Chinese and Russian READMEs reference the same English screenshots because the UI language is independent of the documentation language.

Only the personal system status area was cropped; images were resized to 720 pixels wide. App state, traffic numbers and latency values were not fabricated or edited. A connected tunnel or a latency value in a screenshot is not evidence of current server availability or a performance benchmark.

To replace an image, set the app to the matching language and dark theme, open the corresponding screen on a device, capture it with `adb exec-out screencap -p` using binary-safe output, remove personal system UI, check for sensitive server details, and save under the same name.
