# Geworfenheit

Press **⌘ Space** to see what you want to keep in view. Geworfenheit is a native macOS panel for thoughts you choose to keep about work, home, yourself, and Søren. At the top is *Sehnsucht*, a line in your own words answering “What are you reaching toward?” Below it, **In view** shows the most recently added thought from each area. **All thoughts** opens the full list.

## Run it

1. Open `Geworfenheit.xcodeproj` in Xcode, choose the **Geworfenheit** scheme and **My Mac**, then press **⌘R**. The app targets macOS 14 or later.
2. Click the crosshair in the menu bar and choose **Open Geworfenheit** to try the panel.
3. To use **⌘ Space**, go to **System Settings → Keyboard → Keyboard Shortcuts → Spotlight** and turn off **Show Spotlight search**. Release the same shortcut in any other launcher, then choose **Retry Shortcut** from the crosshair menu.

## Use it

- **Set your Sehnsucht.** Select the line at the top, write your own, and press **⌘S**.
- **Capture a thought.** Press **⌘N** in the overview, type, then press **Tab** to reach Area. Use **← / →** to choose Work, House, Me, or Søren. Press **⌘S** to save.
- **Find something.** Type in the search field to find a thought or application. After two characters, search also looks for filenames in Spotlight’s index. Use **↑ / ↓** and **Return** to edit a thought or open an app or file.
- **Move around.** **Tab / Shift-Tab** moves between controls. **Esc** hides the panel. An unfinished draft stays available while the app is running.

Saved thoughts and your Sehnsucht live on this Mac in `~/Library/Application Support/Geworfenheit/Journal.json`.

## Status and plan

The manual prototype builds in Release. Local save and reload, application search, and clearing stale search results passed smoke checks.

Next is a hands-on pass on the Mac. Check keyboard navigation through capture and editing, file results with Spotlight enabled, and focus return after dismissing the panel over a full-screen app. The performance target is a warm open under **100 ms** with the first keystroke captured. That target still needs measurement.

After the manual flow feels right, we may explore suggestions from selected sources that you can choose to keep. The [prototype checklist](MISSION.md) defines the current finish line.
