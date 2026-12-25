# SlashClient na iPhone'a (próba)

Launcher Minecraft Java z modem SlashClient na iOS 17.4–27. **To wersja próbna**: gra działa na iPhonie 17 z iOS 27.4, innych telefonów nikt jeszcze nie sprawdził.
Aplikacja loguje przez Microsoft, pobiera grę z modem, włącza ją i pokazuje, czy telefon ma JIT i ile pamięci dostanie gra. JIT włącza „Graj”: nasz pomocnik (drugi proces w aplikacji) robi to biblioteką StikJIT, a potrzebuje pliku parowania i włączonego VPN; aplikacja StikDebug zostaje jako zapas. Przycisk „Sprawdź JIT” uruchamia mały kawałek własnego kodu, tak jak robiłaby to Java.
Bez kodu z innych launcherów.

- `core/core.js` – logowanie Microsoft i lista plików gry; działa w silniku JavaScript, który jest w iOS, a testy w Node
- `App/` – aplikacja w SwiftUI: `Core.swift` uruchamia `core.js`, `Install.swift` pobiera grę, `Look.swift` to wygląd (jak na komputerze i Androidzie), `Launcher.swift` stan aplikacji, `Profiles.swift` to profile (foldery w „Pliki”), `Mods.swift` mody i paczki z Modrinth, `Modpacks.swift` paczki modów, `Worlds.swift` kopie światów, `Gallery.swift` zrzuty i klipy z gry, `Skins.swift` skiny i peleryny, `ServerPages.swift` lista serwerów, `Social.swift`, `ChatKeys.swift` i `ChatCrypto.swift` znajomi i szyfrowany czat, `Buttons.swift` przyciski i ich edytor, `PlayTime.swift` czas gry, `Phone.swift` to konto, JIT i pamięć, `JIT.c` test JIT, `Java.c` uruchamia Javę w aplikacji, `Game.swift` włącza w niej Minecrafta, `TouchControls.swift` to przyciski na ekranie gry (przez `Input.c` do SDL)
- `java/` – `build.sh` buduje Javę 25 na iPhone'a, `Proba.java` to pierwszy program, który ona uruchamia
- `native/build.sh` – biblioteki gry: SDL3 (z dopisanym `native/input.c` dla przycisków), OpenAL Soft i FreeType ze źródeł, reszta z gotowych wersji na Maca przestawionych na iOS
- `boot/` – `Main.java` uruchamia się przed grą i o adresy serwerów pyta iOS (`App/Dns.c`); reszta to klasy Javy zamiast tych, które działają tylko na Macu
- `Helper/` – pomocnik, który włącza JIT; `jit/build.sh` pobiera do niego StikJIT
- `AppTests/` – testy w symulatorze iPhone'a
- `project.yml` – z niego XcodeGen robi projekt Xcode

Testy na każdym systemie: `node --test` (z `LIVE=1` także z prawdziwymi serwerami, pobiera około 250 MB).

Java powstaje na GitHubie (`.github/workflows/java.yml`) ze źródeł [OpenJDK](https://github.com/openjdk/jdk25u) i poprawek [AngelAuraMC](https://github.com/AngelAuraMC/angelauramc-openjdk-build); dokładne wersje są w `java/build.sh`. Licencja Javy: GPLv2 z wyjątkiem Classpath, jej teksty są w aplikacji w `java/legal`.

Na macOS: jary moda (`slashclient-hud-26.3.jar`, `slashclient-hud-26.4.1.jar`) do `mods/`, Java do `build/java`, `bash native/build.sh`, `bash jit/build.sh` i `boot.jar` jak w `build.yml`, potem `xcodegen` i Xcode.
Bez Maca robi to `.github/workflows/build.yml` (Xcode 27): testy, zrzut z symulatora z iOS 27 i niepodpisany `.ipa`.

Pliku `.ipa` nie da się zainstalować bez podpisu: AltStore lub SideStore podpisuje go kontem Apple gracza.
W App Store takiej aplikacji nie będzie, bo Apple zabrania pobierania i uruchamiania kodu, a gra i mody to pobrany kod.

Projekt nie jest powiązany z Mojang, Microsoftem ani Apple. Plików Minecrafta tu nie ma, launcher pobiera je od Mojanga.

## Licencja

[LICENSE.md](LICENSE.md): kod na GPL-3.0, nazwa, logo i grafiki SlashClient zastrzeżone. Cudze części: [THIRD-PARTY.md](THIRD-PARTY.md).
