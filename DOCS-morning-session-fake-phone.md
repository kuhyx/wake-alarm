# You can test the session on a fake phone

`DOCS-morning-session.md` tells you how the session works.

**You can test the walk button, and you do not have to walk.** One command does it all:

```sh
phone_app/scripts/emu_walk.sh            # you test all legs in 2 minutes
phone_app/scripts/emu_walk.sh --legs 1   # you test just the first leg
```

The script builds the app and starts a fake phone.
The fake phone cannot count steps, so `VirtualWalker.java` sends them.
The app then counts the steps as it does on your phone.
The script sends 99 steps, and the leg must not end.
Then the script sends one more step, and the leg must end.
The script tells you which leg went wrong.
It adds 8 minutes to the clock of the fake phone.
The script thus skips the shower.
You still need your own phone to test its step chip.
The script does not test the walk in the ring.

**You can test the camera on a fake phone.** The probe saves `desk` as the desk code.
You show the fake phone a QR code of that word:

```sh
qrencode -o /tmp/qr.png -s 24 desk
emulator -avd pixel6a_api36 -read-only -camera-back virtualscene \
  -virtualscene-poster table=/tmp/qr.png
adb emu automation play $ANDROID_HOME/emulator/resources/macros/Walk_to_image_room
```
