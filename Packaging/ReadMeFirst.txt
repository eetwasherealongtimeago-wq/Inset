INSTALLING INSET
================

1. Drag Inset onto the Applications folder in this window.

2. This copy of Inset isn't signed by Apple (that needs a paid developer
   account), so macOS will warn the first time you open it. Pick ONE:

   A) Quickest: open the Terminal app and paste this line, then press Return:

        xattr -dr com.apple.quarantine /Applications/Inset.app && open /Applications/Inset.app

   B) Or: double-click Inset in Applications, click "Done" when macOS
      warns you, then open System Settings > Privacy & Security, scroll
      down and click "Open Anyway". (macOS 13-14: right-click Inset > Open.)

   You only need to do this once.

3. Press Command-Shift-Space any time to show or hide Inset.


EASIEST WAY TO INSTALL OR UPDATE
================================

Skip the disk image entirely. Paste this into Terminal:

    curl -fsSL https://github.com/eetwasherealongtimeago-wq/inset/releases/latest/download/install.sh | bash

It downloads the latest Inset, puts it in Applications, and opens it -
no security prompts. Run it again later to update; your settings are kept.
