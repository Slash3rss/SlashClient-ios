#!/bin/bash
# Starts games in the simulator, one after another, to see how far each gets: tools/games.sh "26.3 neoforge" "1.21.4" ...
# A picture and a log of each land in build/. The app has to be installed; it downloads a game that it lacks.
app=$(xcrun simctl get_app_container "$SIM" pl.slashclient.launcher data)/Documents
mkdir -p "$app"
# the simulator sometimes never answers, which must not take the time of the other games
sim() { perl -e 'alarm shift; exec @ARGV' 60 xcrun simctl "$@"; }
for one in "$@"; do
  read -r version loader more <<< "$one"
  [ "$loader" = quicktest ] && loader= more=quicktest
  name="gra-$version-${loader:-fabric}$more" folder="Minecraft proba-$version-$loader"
  mkdir -p "$app/$folder"
  echo "{\"name\":\"Proba\",\"version\":\"$version\",\"loader\":\"$loader\"}" > "$app/$folder/profile.json"
  rm -f "$app/java.log"
  # on a busy machine the simulator itself sometimes goes off
  perl -e 'alarm shift; exec @ARGV' 240 xcrun simctl bootstatus "$SIM" -b > /dev/null
  echo "===== $name"
  begin=$SECONDS good=
  # a simulator that has just been turned on may not answer the first time
  for again in 1 2; do
    sim launch --terminate-running-process "$SIM" pl.slashclient.launcher -AppleLanguages '(pl)' -calm YES -summary NO -profile "$folder" -play YES ${more:+-quicktest YES} && break
  done
  # the quick test says its result itself and closes the game
  seen='Created: .*(blocks|gui)|Sound engine started|SoundSystem'
  [ -n "$more" ] && seen='quick test ends'
  while [ $((SECONDS - begin)) -lt "${LIMIT:-420}" ]; do
    sleep 10
    # the game has made its window and read its pictures and sounds
    grep -qsE "$seen" "$app/java.log" "$app/$folder/logs/latest.log" && { good=1; [ -n "$more" ] || sleep 25; break; }
    [ $((SECONDS - begin)) -gt 40 ] && ! sim spawn "$SIM" launchctl list | grep -q pl.slashclient.launcher && { echo "The app is closed"; break; }
  done
  # one that closes right after it has loaded has not started
  [ -z "$more" ] && ! sim spawn "$SIM" launchctl list | grep -q pl.slashclient.launcher && { echo "The app is closed"; good=; }
  sim io "$SIM" screenshot "build/$name.png"
  sim terminate "$SIM" pl.slashclient.launcher
  cat "$app/java.log" "$app/$folder"/crash-reports/* > "build/$name.log" 2> /dev/null
  grep -vE '^\s*(VK_|at )|mvk-' "build/$name.log" | cut -c1-300 | tail -60
  echo "RESULT $name $([ -n "$good" ] && echo started || echo NO) after $((SECONDS - begin)) s"
done
