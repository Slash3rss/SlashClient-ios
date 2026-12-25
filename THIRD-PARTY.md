# Third-party parts of SlashClient for iPhone and iPad

These parts are not SlashClient's own. They keep their own licences, whatever [LICENSE.md](LICENSE.md) says about the rest.
The licence texts are in the app (its „Licencje” / "Licences" page); the build scripts take them from the sources themselves.

| Part | Where | Licence |
|---|---|---|
| SDL 3 | built by `native/build.sh`, with `native/input.c` added | Zlib |
| LWJGL 3.4.3, 3.4.1 and 3.3.3 | native libraries; its classes with ours from `lwjgl2/` added | BSD-3-Clause |
| libffi | inside LWJGL | MIT |
| MoltenVK 1.4.2, SPIRV-Cross | drawing with Metal | Apache-2.0 |
| shaderc, with glslang and SPIRV-Tools | inside LWJGL's library | Apache-2.0, BSD-3-Clause and others |
| Mesa 25.1.9 | `libslashgl.dylib` (Zink), changed by `native/gl/mesa.patch` | MIT |
| OpenAL Soft | a separate library that can be replaced | LGPL-2.0-or-later |
| FreeType | a separate library | FTL |
| JNA 5.17.0 | a separate library | Apache-2.0 or LGPL-2.1-or-later |
| OpenJDK 25 for iOS | built by `java/build.sh` | GPL-2.0 with the Classpath exception |
| StikJIT 2.0.1, unchanged | the helper that turns JIT on | MPL-2.0 |
| idevice | inside StikJIT | MIT |
| Fabric Loader, Fabric API | downloaded by the phone | Apache-2.0 |
| Outfit | `App/Fonts/Outfit-*.ttf` | OFL-1.1 |
| Font Awesome Free | `App/Fonts/icons.ttf`, `brands.ttf` | OFL-1.1 |

The mod inside the app comes from [Slash3rss/SlashClient](https://github.com/Slash3rss/SlashClient), with its own
[list](https://github.com/Slash3rss/SlashClient/blob/main/THIRD-PARTY.md).

## Sources

The build scripts download the exact source of every library built here. Parts whose licence asks for the source:

- **OpenAL Soft**: https://github.com/kcat/openal-soft/tree/dc7d7054a5b4f3bec1dc23a42fd616a0847af948, built by `native/build.sh`
- **OpenJDK**: https://github.com/openjdk/jdk25u/tree/jdk-25.0.5.1-ga with the patches of
  https://github.com/AngelAuraMC/angelauramc-openjdk-build/tree/8d994fa9cd158189106dd9e5bb27a0a556561204, built by `java/build.sh`
- **StikJIT**: https://github.com/StikDebug/StikJIT/tree/2.0.1

## Game pictures

`App/Assets.xcassets/block_*` and `grass` show blocks of Minecraft, © Mojang AB. They are not under
SlashClient's licence. Minecraft is a trademark of Microsoft; other names and logos belong to their owners.
The game's own files are not here: the phone downloads them from Mojang.
