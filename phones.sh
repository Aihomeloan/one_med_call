#!/bin/bash
# Install 1MedCall (release build) on a test phone.
#   ./phones.sh 17     iPhone 17 (GC)
#   ./phones.sh 13     iPhone 13
#   ./phones.sh a17    Samsung A17
# When the app opens on the phone, press q here to stop. The app stays installed.
cd "$(dirname "$0")"
case "$1" in
  17)  ID=00008150-001E20891188401C ;;
  13)  ID=00008110-00140D5914C2801E ;;
  a17|A17) ID=R5GL56AD29P ;;
  *) echo "Which phone?  ./phones.sh 17  |  ./phones.sh 13  |  ./phones.sh a17"; exit 1 ;;
esac
flutter run --release -d "$ID" --dart-define-from-file=dart_defines.json
