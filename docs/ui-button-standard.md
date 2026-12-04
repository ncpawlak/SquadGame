# UI button placement standard

One rule per kind of button, in the same screen position everywhere, so the player always knows where to look.

| Kind | Position | Examples | Helper |
|---|---|---|---|
| **Leave** (without finishing) | **Top-left**, first item of the header row, `< Back` | Back, Cancel, Home, Close | `UiKit.back_button(cb, label := "< Back")` |
| **Forward** (the one main action) | **Bottom-right**, rightmost in the footer, accent colour | Continue, Next, Confirm, Done, Play, Sign | `UiKit.nav_footer(primary, [secondary...])` |
| **Secondary footer action** | Bottom row, immediately **left** of the primary | Skip to my pick, Auto, View player, Cancel in a confirm | second argument of `nav_footer` |
| **Dialog / popup** | Same footer rule inside the dialog: Cancel left, confirm right | Settings accept, Release confirm | `nav_footer` |

Rules
- Back is never at the bottom. Continue is never at the top or left.
- One primary action per screen. Its label says what happens ("Continue", "Confirm plan"), not "OK".
- Esc / B always triggers the top-left button; the button's tooltip says so.
- Hub pages (`hub.open(...)`) get Back for free from the page frame. Do not add another one in the page body.
- A hub page pins its footer outside the scroll area with `UiKit.dock_footer(body, UiKit.nav_footer(...))`, so the primary button stays at the bottom-right however long the page is.
- Full-screen (front-end) screens put `UiKit.nav_footer(...)` as the last child of the page's VBox.
- Sizes are fixed by `UiKit.NAV_BACK_SIZE`, `NAV_PRIMARY_SIZE`, `NAV_SECONDARY_SIZE`; do not hand-size nav buttons.

Known exceptions (deliberate)
- Title / Mode / Settings menus use big text menu items (`MenuText`) and their quiet `< Back` is still top-left.
- Data Edit keeps Save in its header (it is an editor tool with a Save & Exit prompt on Back).
- Match result cards and the in-match FPS pause menu are centred modal cards.

Enforcement
- `tests/nav_audit.gd` opens the front-end screens, every hub tab and sub-tab, about 40 hub pages, the camp screens and the career-mode flow, and fails if a Back / Cancel / Close button is outside top-left (or the bottom-right footer) or a Continue / Confirm / Play / Start button is outside bottom-right, or off the bottom of the screen.
- Run it with `godot --headless --path . --script res://tests/nav_audit.gd` (`NAV_VERBOSE=1` lists every button it checked).
- Add a deliberate exception to `ALLOW` in the script, with a reason.
- Limits: it matches buttons by label, and only covers the screens it opens. A new screen should be added to it.
