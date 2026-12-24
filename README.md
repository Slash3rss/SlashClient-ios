# SlashClient na iPhone'a (próba)

Launcher Minecraft Java z modem SlashClient na iOS 17.4–27. **Gra jeszcze się nie uruchamia**: Java 25 jest dopiero w próbach, a bibliotek natywnych gry (grafika, dźwięk, okno) jeszcze brakuje.
Na razie aplikacja loguje przez Microsoft, pobiera grę z modem i pokazuje, czy telefon ma włączony JIT i ile pamięci dostanie gra. Przycisk „Sprawdź JIT” uruchamia przez StikDebug mały kawałek własnego kodu, tak jak robiłaby to Java.
Bez kodu z innych launcherów.

- `core/core.js` – logowanie Microsoft i lista plików gry; działa w silniku JavaScript, który jest w iOS, a testy w Node
- `App/` – aplikacja w SwiftUI: `Core.swift` uruchamia `core.js`, `Install.swift` pobiera grę, `Phone.swift` to konto, JIT i pamięć, `JIT.c` test JIT, `Java.c` uruchamia Javę w aplikacji
- `java/` – `build.sh` buduje Javę 25 na iPhone'a, `Proba.java` to pierwszy program, który ona uruchamia
- `AppTests/` – testy w symulatorze iPhone'a
- `project.yml` – z niego XcodeGen robi projekt Xcode

Testy na każdym systemie: `node --test` (z `LIVE=1` także z prawdziwymi serwerami, pobiera około 250 MB).

Java powstaje na GitHubie (`.github/workflows/java.yml`) ze źródeł [OpenJDK](https://github.com/openjdk/jdk25u) i poprawek [AngelAuraMC](https://github.com/AngelAuraMC/angelauramc-openjdk-build); dokładne wersje są w `java/build.sh`. Licencja Javy: GPLv2 z wyjątkiem Classpath, jej teksty są w aplikacji w `java/legal`.

Na macOS: jary moda (`slashclient-hud-26.3.jar`, `slashclient-hud-26.4.1.jar`) do `mods/`, Java do `build/java`, potem `xcodegen` i Xcode.
Bez Maca robi to `.github/workflows/build.yml` (Xcode 27): testy, zrzut z symulatora z iOS 27 i niepodpisany `.ipa`.

Pliku `.ipa` nie da się zainstalować bez podpisu: AltStore lub SideStore podpisuje go kontem Apple gracza.
W App Store takiej aplikacji nie będzie, bo Apple zabrania pobierania i uruchamiania kodu, a gra i mody to pobrany kod.

Projekt nie jest powiązany z Mojang, Microsoftem ani Apple. Plików Minecrafta tu nie ma, launcher pobiera je od Mojanga.
