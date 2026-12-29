# You can test the session on a fake phone

`DOCS-morning-session.md` tells you how the session works.

**You can test both walks, and you do not have to walk.** One command does it all:

```sh
phone_app/scripts/emu_walk.sh            # you test the ring and all legs in about 1.5 minutes
phone_app/scripts/emu_walk.sh --legs 1   # you test the ring and the first leg
```

The script builds the app and starts a fake phone.
The fake phone cannot count steps, so `VirtualWalker.java` sends them.
The app then counts the steps as it does on your phone.
The ring gets 24 steps, and its walk must not end.
Then the ring gets one more step, and the walk must end.
Each leg gets 99 steps, and the leg must not end.
Then the leg gets one more step, and the leg must end.
The script tells you which walk went wrong.
It adds 8 minutes to the clock of the fake phone.
The script thus skips the shower.
The script does not test the step chip in your phone.
You test that chip each day, as the ring needs 25 real steps.
The walk button reads the same chip with the same code.

**You can test the camera on a fake phone.** The probe saves `desk` as the desk code.
You show the fake phone a QR code of that word:

```sh
qrencode -o /tmp/qr.png -s 24 desk
emulator -avd pixel6a_api36 -read-only -camera-back virtualscene \
  -virtualscene-poster table=/tmp/qr.png
adb emu automation play $ANDROID_HOME/emulator/resources/macros/Walk_to_image_room
```
