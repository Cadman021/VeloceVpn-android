# Veloce VPN — Android

[English](README.md) | [فارسی](README.fa.md) | **Français** | [中文](README.zh.md) | [Русский](README.ru.md)

<p align="center">
  <img src="assets/images/logo.png" width="112" alt="Logo Veloce VPN">
</p>

Veloce est un client VPN Android léger, construit avec **Flutter** et la bibliothèque native **Xray-core** (via `libXray`). L'application télécharge une liste de serveurs vérifiée depuis le backend Veloce ou importe vos propres serveurs VLESS/VMess/Trojan/Shadowsocks, se connecte via une interface TUN locale et propose le tunnel divisé par application, des exclusions de domaines/IP, une variante anti-publicité et une tuile Réglages rapides.

> **État :** Android uniquement, version 1.2.1. Les dossiers iOS, web, Windows, Linux et macOS sont des restes du modèle Flutter et ne sont pas pris en charge.

## Captures d'écran

Capturées depuis la version de développement sur un appareil Android physique, en anglais et avec le thème sombre. La zone d'état système personnelle est recadrée.

| Accueil (déconnecté) | Accueil (connecté) | Emplacements |
| --- | --- | --- |
| <img src="docs/images/home-en-dark.png" width="220" alt="Écran d'accueil déconnecté"> | <img src="docs/images/home-connected-en-dark.png" width="220" alt="Écran d'accueil connecté"> | <img src="docs/images/locations-en-dark.png" width="220" alt="Sélection du pays et du serveur"> |

| Réglages | Tunnel divisé | Exclusions IP et hôtes | Mes serveurs |
| --- | --- | --- | --- |
| <img src="docs/images/settings-en-dark.png" width="200" alt="Réglages"> | <img src="docs/images/split-tunneling-en-dark.png" width="200" alt="Tunnel divisé"> | <img src="docs/images/ip-exclusions-en-dark.png" width="200" alt="Exclusions IP et hôtes"> | <img src="docs/images/my-servers-en-dark.png" width="200" alt="Mes serveurs, état vide"> |

Les captures en persan RTL sont dans le [README persan](README.fa.md#تصاویر-برنامه). Toutes les images sont dans [`docs/images/`](docs/images/).

---

## Fonctionnalités

- Liste de serveurs groupée par pays, avec recherche, favoris et connexions récentes
- Serveurs personnels : importez des liens de partage VLESS, VMess, Trojan ou Shadowsocks, ou une URL d'abonnement, et gérez-les dans **Mes serveurs**
- Connexion automatique facultative au lancement de l'application et après le redémarrage de l'appareil
- Test de latence pour un serveur ou pour tous, plus un raccourci « emplacement optimal »
- Mode TUN Xray avec TCP/UDP, interception DNS et notification de service au premier plan
- Configuration anti-publicité facultative (`*.adblock.json` sur le backend)
- Tunnel divisé : exclure certaines applications du VPN (*exclusif*) ou ne faire passer que certaines (*inclusif*)
- Exclusions d'IP / noms d'hôte acheminés directement hors du tunnel
- Tuile Réglages rapides pour se connecter/se déconnecter sans ouvrir l'application
- Thème sombre/clair et interface en anglais, persan, français, chinois et russe, avec une vraie mise en page RTL pour le persan
- IPv4 et IPv6 acheminés dans le tunnel
- Cache chiffré par Android Keystore de la dernière configuration et sauvegarde Android désactivée
- Cache hors-ligne de la liste des serveurs avec nouvelle tentative
- Débit en direct propre au tunnel depuis les métriques loopback de Xray
- Reconnexion automatique avec backoff borné après un changement de réseau, une coupure de serveur ou un échec de sonde de santé
- Vérification des mises à jour dans l'application via GitHub Releases (une fois par jour, sans identifiants)
- Rapport de diagnostic expurgé pour le support

---

## Installation

1. Ouvrez la page des [versions](https://github.com/Cadman021/VeloceVpn-android/releases).
2. Téléchargez l'APK correspondant à votre appareil :
   - `app-arm64-v8a-release.apk` — presque tous les téléphones Android depuis ~2017
   - `app-armeabi-v7a-release.apk` — appareils 32 bits plus anciens
   - `app-release.apk` — APK universel pour toutes les architectures (arm64, arm32 et émulateurs x86_64) dans un seul fichier
3. Comparez le hachage SHA-256 avec `SHA256SUMS.txt` de la même version.
4. Autorisez l'installation depuis votre navigateur/gestionnaire de fichiers, installez puis ouvrez l'application.
5. Accordez la permission VPN d'Android lorsqu'elle est demandée. Sur Android 13+, autorisez aussi les notifications pour voir la notification d'état du VPN.

**Prérequis :** Android 7.0 (API 24) ou plus récent. Identifiant du paquet : `com.cadman.veloce`. La bibliothèque native Xray est fournie pour `arm64-v8a`, `armeabi-v7a` et `x86_64` (émulateurs).

Veloce n'est pas distribué sur Google Play. L'installation hors Play Store implique que vous êtes responsable de la vérification de la source et du hachage.

---

## Premier lancement

1. Touchez la carte d'emplacement et choisissez un pays/ville, ou l'icône éclair pour tester la latence. Pour utiliser votre propre serveur, ouvrez **Mes serveurs** (icône serveur) et collez un lien de partage ou une URL d'abonnement.
2. Touchez le bouton d'alimentation. La première connexion demande la permission VPN du système.
3. La notification et la tuile Réglages rapides affichent l'état du tunnel.
4. Utilisez **Réglages → Tunnel divisé** pour choisir les applications qui contournent le tunnel, et **Exclusions IP et hôtes** pour les domaines/plages d'IP qui doivent rester hors du tunnel.

Changer d'emplacement en étant connecté bascule le tunnel automatiquement. Modifier le tunnel divisé ou les exclusions affiche une bannière « Reconnectez-vous pour appliquer », et activer/désactiver AdBlock en étant connecté reconnecte automatiquement.

---

## Confidentialité et sécurité

- Aucun SDK d'analyse, de publicité ou de rapport d'erreurs n'est intégré.
- L'application demande la liste des candidats et la configuration Xray à `https://api.honeyface.ir` ; comme pour toute requête HTTPS, ce serveur voit votre adresse IP et les métadonnées standard de la requête.
- Le vérificateur de mises à jour interroge l'API publique GitHub Releases au plus une fois par jour. GitHub voit l'adresse IP et un User-Agent générique ; aucun compte, identifiant d'appareil ou identifiant d'analyse n'est envoyé.
- Le trafic VPN passe par des serveurs tiers. Veloce n'exploite pas tous les serveurs de la liste et ne peut garantir la politique de journalisation d'un opérateur.
- Les configurations serveur contiennent des identifiants. La dernière configuration et vos serveurs personnels sont stockés chiffrés par Android Keystore, le fichier temporaire de configuration Xray vit dans `noBackupFilesDir` et est supprimé à l'arrêt du tunnel, et la sauvegarde cloud/transfert d'appareil à appareil Android est désactivée.
- Une URL d'abonnement est récupérée directement depuis l'adresse que vous saisissez, pas via le backend Veloce. Ce fournisseur voit votre adresse IP et les métadonnées de requête, et ses conditions s'appliquent.
- Les drapeaux des pays sont rendus localement en emoji Unicode ; l'application ne demande pas d'images de drapeaux à un CDN externe.

Lisez la [Politique de confidentialité](docs/privacy-policy.md) et les [Conditions d'utilisation](docs/terms-of-service.md). Faites-les relire pour les juridictions où vous distribuez l'application ; ils sont aussi publiés depuis le dossier `docs/` pour GitHub Pages.

---

## Compilation depuis les sources

### Prérequis

- Flutter **3.47.0** stable (Dart 3.13+) — utilisez la version épinglée dans `.metadata`
- JDK **21** ou plus récent (le lint d'AGP 9.3 utilise des API JDK 21)
- Android SDK avec plateforme/build-tools correspondant à `compileSdk` (actuellement API 36)
- Le fichier `android/app/libs/libXray.aar` (déjà dans ce dépôt)

### Debug / release locale

```bash
flutter pub get
flutter analyze
flutter test
flutter run                     # debug sur un appareil connecté
flutter build apk --debug
```

Une compilation release locale sans matériel de signature utilise la clé de debug d'Android :

```bash
flutter build apk --release --split-per-abi
```

### Release signée

1. Générez un keystore **une fois** et gardez-le hors du dépôt :

   ```bash
   keytool -genkeypair -v \
     -keystore veloce-release.jks \
     -alias veloce \
     -keyalg RSA -keysize 4096 -validity 10000
   ```

2. Copiez `android/key.properties.example` vers `android/key.properties` et remplissez chemin/mots de passe.
3. Placez le `.jks` là où pointe `storeFile` (relatif à `android/app/`).
4. Compilez :

   ```bash
   flutter build apk --release --split-per-abi \
     --obfuscate --split-debug-info=build/symbols
   ```

`android/key.properties`, `*.jks` et `*.keystore` sont ignorés par Git. Ne les committez jamais.

### CI et publication automatique

- `.github/workflows/android-ci.yml` exécute `flutter analyze`, `flutter test` et une compilation APK debug sur les push/PR.
- `.github/workflows/android-release.yml` se déclenche sur les tags `v*`, vérifie que le tag correspond à `pubspec.yaml`, exige les quatre secrets de signature ci-dessous, vérifie une signature de configuration normale et anti-publicité en direct depuis le backend principal, compile les APK release par ABI ainsi qu'un `app-release.apk` universel, écrit `SHA256SUMS.txt`, téléverse les symboles Dart comme artefact privé et publie la version GitHub.
- Déployez le changement de signature backend avant de taguer. Le contrôle de release utilise `tool/verify_live_signatures.dart` ; si le backend sert encore des configurations non signées ou si ses fichiers `.sig` manquent, le workflow échoue avant toute compilation.

Configurez ces secrets de dépôt avant de taguer :

| Secret | Valeur |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | `base64 -w0 veloce-release.jks` (sous Windows : `[Convert]::ToBase64String([IO.File]::ReadAllBytes("veloce-release.jks"))` dans PowerShell) |
| `ANDROID_KEYSTORE_PASSWORD` | mot de passe du keystore |
| `ANDROID_KEY_ALIAS` | `veloce` (ou votre alias) |
| `ANDROID_KEY_PASSWORD` | mot de passe de la clé |

Puis incrémentez `version:` dans `pubspec.yaml`, committez et poussez un tag correspondant :

```bash
git tag v1.2.1
git push origin v1.2.1
```

---

## Architecture

```
lib/
  main.dart                     démarrage, providers, MaterialApp
  controllers/
    vpn_controller.dart         état de connexion, appels API, préférences
    split_tunneling_controller.dart
    update_controller.dart      vérification GitHub releases et état de rejet
  screens/                      splash, accueil, emplacements, mes serveurs, réglages, tunnel divisé
  services/                     client API, parseur de liens, modèle de serveur, services de version
  theme/                        couleurs, thème Material, i18n
  widgets/                      drapeaux, icônes, composants du design system
android/app/src/main/kotlin/com/cadman/veloce/
  MainActivity.kt               bridge MethodChannel, permission VPN, ping, débit
  VeloceVpnService.kt           cycle de vie VpnService + Xray TUN, reconnexion, santé/métriques
  XrayConfigBuilder.kt          assainit les configs téléchargées, ajoute des listeners sûrs et déploie les règles geosite
  VeloceTileService.kt          tuile Réglages rapides
  VpnStarter.kt                 chemin de démarrage partagé tuile / démarrage
  BootReceiver.kt               connexion automatique facultative après redémarrage
  SecureConfigStore.kt          stockage chiffré Keystore de la config et des serveurs personnels
```

Contrat backend utilisé par le client :

- `GET /api/v1/candidates.json` → `{ "data": [{ "id", "city", "country", "country_code" }, ...] }`
- `GET /api/v1/xray/{configId}.json` → `{ "xray_config": { ... } }`
- `GET /api/v1/xray/{configId}.adblock.json` → même forme, variante anti-publicité
- `GET /api/v1/xray/{configId}[.adblock].json.sig` → enveloppe de signature Ed25519 détachée sur les octets exacts de la réponse

Le client API accepte une liste ordonnée d'URL de base (`kCentralApiBases` dans `lib/services/api_service.dart`). Seul l'hôte principal est configuré en 1.2.1.

---

## Limitations connues (1.2.1)

- Le débit est lu depuis les compteurs de tunnel de Xray via son listener loopback. Jusqu'au premier échantillon (environ une seconde après la connexion), ou quand Xray n'expose aucun compteur, l'indicateur affiche `n/a` plutôt qu'un nombre.
- La reconnexion automatique est limitée à six tentatives avec backoff exponentiel. Au-delà, le tunnel s'arrête et l'utilisateur doit se reconnecter manuellement ; des gestionnaires de batterie OEM agressifs peuvent aussi arrêter le service.
- Les configurations téléchargées centralement doivent porter une signature Ed25519 valide parmi les clés publiques épinglées dans `lib/services/config_signing.dart`. Une signature absente, périmée ou invalide est rejetée. Le durcissement reconstruit la racine Xray depuis une liste blanche : seuls un proxy pris en charge et des règles de blocage validées sont conservés. Les règles `geosite:` (liste anti-publicité) sont déployées localement depuis le fichier `geosite.dat` embarqué. Les serveurs personnels importés et les abonnements ne sont pas couverts par cette signature.
- La sonde de santé utilise une connexion SOCKS loopback vers des IP publiques (`1.1.1.1:443` / `8.8.8.8:53`) ; un serveur qui bloque les deux peut sembler en mauvaise santé alors que d'autres trafics fonctionnent.
- Le tunnel divisé est par application, pas par UID/profil ; les profils de travail et utilisateurs secondaires peuvent différer selon l'appareil.
- Android peut arrêter le service au premier plan sur des gestionnaires de batterie OEM agressifs. Vous pouvez activer Always-on VPN dans les réglages Android pour une garantie plus forte.
- Les dossiers iPhone/iPad, web et bureau ne sont pas implémentés ; ne les livrez pas comme cibles prises en charge.

---

## Contribuer

Les issues et pull requests sont bienvenues. Indiquez la version d'Android, le modèle d'appareil, la version de l'application et, pour les problèmes de connexion, un extrait de logcat expurgé. Ne collez jamais une configuration Xray complète ou des identifiants de serveur dans une issue.

Pour les rapports de sécurité, suivez [SECURITY.md](SECURITY.md) plutôt que d'ouvrir une issue publique.

---

## Licence

Veloce VPN est distribué sous la **GNU Affero General Public License v3.0** (AGPL-3.0). Voir [LICENSE](LICENSE).

Parce que l'application est distribuée sous AGPL-3.0, si vous la modifiez et la rendez disponible aux utilisateurs via un réseau, vous devez leur offrir le code source correspondant de votre version modifiée. La bibliothèque native `libXray`/`Xray-core` reste soumise à sa licence et ses notices amont ; voir [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) et les projets amont.

## Avertissement

Veloce est un outil réseau, pas une garantie d'anonymat. Utilisez-le conformément aux lois applicables et avec des serveurs que vous êtes autorisé à utiliser. Les mainteneurs ne sont pas responsables du fonctionnement des serveurs tiers ou d'un mauvais usage de l'application.
