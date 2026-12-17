-- Drives the Skins / Windows menus of ONE process, addressed by unix id. Verbs:
--   mode <pid> <submenu>          click that submenu's "Switch to ..." item if present
--   skin <pid> <submenu> <item>   select a skin; switches into that family when another is on screen
--   list <pid> <submenu>          the submenu's item names, one per line
--   current <pid> <submenu>       the checked (loaded) skin in that submenu, or empty
--                                 (list, current and skin read a family's A-Z submenus in place,
--                                 e.g. Audion Faces: `familyItems`)
--   family <pid>                  the checked Skins submenu, i.e. the family on screen
--   load <pid> <submenu> <path>   press that submenu's Load ... Skin... and open <path> in its panel
--   closeaux <pid>                toggle off every checked window except Main Window (window toggles only:
--                                 never Window Shadows, Compact Mode or Always On Top)
--   windowitems <pid>             one line per window-toggle item: index|name|enabled|checked
--   toggle <pid> <index> <name>   click Windows item <index>, refusing if its name is not <name>
--
-- `windowitems` (and `closeaux`) read every window block of the Windows menu, up to the separator
-- before Compact Mode / Always On Top, minus Main Window, Debug Console and Recreate Windows
-- (Debug) (a modal alert); a `.wal` skin's own windows are the last such block. `index`
-- is the item's position in the menu as read; the menu is rebuilt on every open, so `toggle`
-- re-checks the name.
--
-- The pid is required and there is no name fallback. `process "NullPlayer"` is ambiguous
-- whenever the installed /Applications build is also running, and resolving it by name is
-- how the installed app gets driven by accident. Pass the pid of the debug build you
-- launched: see `app-control` Rule zero.
-- **Menus are closed through Accessibility, never with Escape.** A menu opened by an AX click on
-- a background app stays open until that app is told to cancel it; `key code 53` goes to the
-- *frontmost* app (the terminal), so the menu stayed up, held the app in menu tracking, and every
-- later toggle silently did nothing (2026-09-27, alongside a hung Finder and Dock). And any
-- error half-way through a verb — a skin or submenu name that is not there — left its menu open
-- the same way, so the verb runs inside `try` and closes every menu before re-raising.
on closeMenus(targetPid)
  tell application "System Events"
    tell (first process whose unix id is targetPid)
      repeat with mbi in menu bar items of menu bar 1
        try
          perform action "AXCancel" of menu 1 of mbi
        end try
      end repeat
    end tell
  end tell
end closeMenus

-- A family submenu's items, each one-letter A-Z submenu (`groupedAlphabetically`) read in its
-- letter's place; other submenus (Views, Color Themes) stay one item. Returns {names, marks,
-- places}: a place is {i} for item i of `sm`, {i, j} for item j of letter i's submenu.
on familyItems(sm)
  tell application "System Events"
    set nms to name of every menu item of sm
    set mks to value of attribute "AXMenuItemMarkChar" of every menu item of sm
    set outNames to {}
    set outMarks to {}
    set outPlaces to {}
    repeat with i from 1 to count of nms
      set nm to item i of nms
      if nm is not missing value and (count of nm) is 1 and (exists menu 1 of menu item i of sm) then
        set lm to menu 1 of menu item i of sm
        set outNames to outNames & (name of every menu item of lm)
        set outMarks to outMarks & (value of attribute "AXMenuItemMarkChar" of every menu item of lm)
        repeat with j from 1 to count of menu items of lm
          set end of outPlaces to {i, j}
        end repeat
      else
        set end of outNames to nm
        set end of outMarks to item i of mks
        set end of outPlaces to {i}
      end if
    end repeat
    return {outNames, outMarks, outPlaces}
  end tell
end familyItems

on itemAt(sm, place)
  tell application "System Events"
    if (count of place) is 1 then return menu item (item 1 of place) of sm
    return menu item (item 2 of place) of menu 1 of menu item (item 1 of place) of sm
  end tell
end itemAt

on run argv
  if (count of argv) < 2 then
    error "menu.applescript: a target pid is required (app-control Rule zero: drive the debug build you launched, never `process \"NullPlayer\"` by name)" number 1
  end if
  set targetPid to (item 2 of argv) as integer
  -- A busy main thread (an app painting every window, a hang) answers no Accessibility call, and
  -- each one otherwise waits AppleScript's default 120 s — the script sat silent for minutes. Ten
  -- seconds per call fails it with -1712 instead.
  with timeout of 10 seconds
    try
      return drive(argv, targetPid)
    on error msg number n
      try
        closeMenus(targetPid)
      end try
      error msg number n
    end try
  end timeout
end run

on drive(argv, targetPid)
  set act to item 1 of argv
  tell application "System Events"
    tell (first process whose unix id is targetPid)
      if act is "closeaux" then
        set closed to ""
        repeat 25 times
          click menu bar item "Windows" of menu bar 1
          delay 0.35
          set mm to menu 1 of menu bar item "Windows" of menu bar 1
          set nms to name of every menu item of mm
          set mks to value of attribute "AXMenuItemMarkChar" of every menu item of mm
          set ens to enabled of every menu item of mm
          set hit to 0
          -- A checked but disabled toggle is a window the skin pins open (its own EQ): clicking it
          -- does nothing and leaves the menu up over the screen, so skip it.
          -- Only the window toggles: block 1, then a `.wal` skin's own block when one follows
          -- (`windowitems` reads the same blocks). Everything after is a setting, not a window --
          -- Window Shadows, Compact Mode, Always On Top -- and clicking it changes the app under
          -- test; closeaux turned Window Shadows off mid-sweep that way (2026-10-11).
          -- The window list has its own separators (EQ, vis, misc blocks), so only the block that
          -- opens with Compact Mode / Always On Top ends it (2026-11-16: stopping at block 2 left
          -- Visualizations, Spectrum, Art, etc. open).
          set n to count of nms
          repeat with i from 1 to n
            set nm to item i of nms
            set mk to item i of mks
            if nm is missing value or nm is "" then
              if i = n then exit repeat
              set nx to item (i + 1) of nms
              if nx is "Compact Mode" or nx is "Always On Top" then exit repeat
            else if nm is not "Main Window" and nm is not "Debug Console" and nm is not "Recreate Windows (Debug)" then
              if mk is not missing value and mk is not "" and (item i of ens) then
                set hit to i
                exit repeat
              end if
            end if
          end repeat
          if hit is 0 then
            my closeMenus(targetPid)
            return closed
          end if
          set closed to closed & (item hit of nms) & ","
          click menu item hit of mm
          delay 0.7
        end repeat
        -- Some skins declare windows that cannot be closed (fixed EQ/playlist).
        -- Give up rather than loop: the main window shot is still valid.
        my closeMenus(targetPid)
        return closed & "(gave-up)"

      else if act is "windowitems" then
        click menu bar item "Windows" of menu bar 1
        delay 0.35
        set mm to menu 1 of menu bar item "Windows" of menu bar 1
        set nms to name of every menu item of mm
        set ens to enabled of every menu item of mm
        set mks to value of attribute "AXMenuItemMarkChar" of every menu item of mm
        my closeMenus(targetPid)
        set out to {}
        set n to count of nms
        set i to 1
        repeat while i ≤ n
          set nm to item i of nms
          if nm is missing value or nm is "" then
            -- Window blocks run until the settings block (Compact Mode / Always On Top).
            if i = n then exit repeat
            set nx to item (i + 1) of nms
            if nx is "Compact Mode" or nx is "Always On Top" then exit repeat
          else if nm is not "Main Window" and nm is not "Recreate Windows (Debug)" and nm is not "Debug Console" then
            set mk to item i of mks
            if mk is missing value or mk is "" then
              set ck to "0"
            else
              set ck to "1"
            end if
            if item i of ens then
              set en to "1"
            else
              set en to "0"
            end if
            set end of out to (i as text) & "|" & nm & "|" & en & "|" & ck
          end if
          set i to i + 1
        end repeat
        set AppleScript's text item delimiters to linefeed
        return out as text

      else if act is "toggle" then
        set idx to (item 3 of argv) as integer
        set want to item 4 of argv
        -- AXPress on the item with the menu closed. Opening the menu and `click`ing the item left
        -- the menu up with nothing run (2026-09-28): the item fired only when pressed unopened.
        set mm to menu 1 of menu bar item "Windows" of menu bar 1
        set nm to name of menu item idx of mm
        if nm is not want then
          error "menu.applescript toggle: Windows item " & idx & " is '" & nm & "', not '" & want & "'" number 2
        end if
        perform action "AXPress" of menu item idx of mm
        return "ok"

      -- The Skins verbs read and press the submenus unopened, as `toggle` does: opening the menu
      -- and `click`ing a skin left the menu up with the selection highlighted and nothing run
      -- (2026-10-02), while `AXPress` on the unopened item fires it.
      else if act is "mode" then
        set subName to item 3 of argv
        set sm to menu 1 of menu item subName of menu 1 of menu bar item "Skins" of menu bar 1
        set nms to name of every menu item of sm
        repeat with i from 1 to count of nms
          set nm to item i of nms
          if nm is not missing value then
            if nm starts with "Switch to" then
              perform action "AXPress" of menu item i of sm
              return "switched:" & nm
            end if
          end if
        end repeat
        return "already"

      else if act is "list" then
        set subName to item 3 of argv
        set sm to menu 1 of menu item subName of menu 1 of menu bar item "Skins" of menu bar 1
        -- One name per line: a list comes back joined by ", ", which splits a name holding a comma.
        set out to {}
        repeat with nm in item 1 of my familyItems(sm)
          if contents of nm is not missing value then set end of out to contents of nm
        end repeat
        set AppleScript's text item delimiters to linefeed
        return out as text

      else if act is "current" then
        -- The checked skin in a submenu: which skin a mode switch landed on. Every family submenu
        -- lists its skins after the divider that follows "Group Skins Alphabetically"
        -- (`buildSkinFamilyMenu`), in one or more sections (Original's, then Metal's), so only
        -- those are read: options above them are checked too, such as "Reimport ClassicPro Engine...".
        set subName to item 3 of argv
        set sm to menu 1 of menu item subName of menu 1 of menu bar item "Skins" of menu bar 1
        set {nms, mks, places} to my familyItems(sm)
        set found to ""
        set afterToggle to false
        set inSkins to false
        repeat with i from 1 to count of nms
          set nm to item i of nms
          if nm is missing value or nm is "" then
            if afterToggle then set inSkins to true
          else
            if nm is "Group Skins Alphabetically" then set afterToggle to true
            set mk to item i of mks
            if inSkins and mk is not missing value and mk is not "" then set found to nm
          end if
        end repeat
        return found

      else if act is "family" then
        -- The checked Skins submenu: the family on screen.
        set m to menu 1 of menu bar item "Skins" of menu bar 1
        set nms to name of every menu item of m
        set mks to value of attribute "AXMenuItemMarkChar" of every menu item of m
        repeat with i from 1 to count of nms
          set mk to item i of mks
          if mk is not missing value and mk is not "" then return item i of nms
        end repeat
        return ""

      else if act is "load" then
        -- Press the submenu's "Load ... Skin..." item and answer its open panel with <path>. The
        -- panel is modal, so the press is sent without waiting for a reply; the path goes in
        -- through the panel's Go To field, which needs the build frontmost to receive keystrokes.
        set subName to item 3 of argv
        set filePath to item 4 of argv
        set sm to menu 1 of menu item subName of menu 1 of menu bar item "Skins" of menu bar 1
        set nms to name of every menu item of sm
        set hit to 0
        repeat with i from 1 to count of nms
          set nm to item i of nms
          if nm is not missing value then
            if nm starts with "Load" then
              set hit to i
              exit repeat
            end if
          end if
        end repeat
        if hit is 0 then error "menu.applescript load: no Load item in " & subName number 2
        ignoring application responses
          perform action "AXPress" of menu item hit of sm
        end ignoring
        set panelUp to false
        repeat 40 times
          delay 0.25
          if exists (first window whose role description is "dialog") then
            set panelUp to true
            exit repeat
          end if
        end repeat
        if not panelUp then error "menu.applescript load: no open panel appeared" number 3
        set frontmost to true
        delay 0.4
        if not frontmost then error "menu.applescript load: build is not frontmost; refusing to type" number 4
        keystroke "g" using {command down, shift down}
        delay 0.8
        keystroke filePath
        delay 0.5
        -- The first Return goes to the path, the second presses Open once the Go To sheet has gone.
        set dlg to first window whose role description is "dialog"
        key code 36
        repeat 20 times
          if not (exists sheet 1 of dlg) then exit repeat
          delay 0.1
        end repeat
        if exists sheet 1 of dlg then error "menu.applescript load: the Go To sheet did not close" number 5
        key code 36
        repeat 40 times
          if not (exists (first window whose role description is "dialog")) then return "ok"
          delay 0.25
        end repeat
        error "menu.applescript load: the open panel did not close" number 6

      else if act is "skin" then
        set subName to item 3 of argv
        set skinName to item 4 of argv
        set sm to menu 1 of menu item subName of menu 1 of menu bar item "Skins" of menu bar 1
        set {nms, mks, places} to my familyItems(sm)
        repeat with i from 1 to count of nms
          considering case
            set hit to (item i of nms is skinName)
          end considering
          if hit then
            set mi to my itemAt(sm, item i of places)
            perform action "AXPress" of mi
            return "ok"
          end if
        end repeat
        error "menu.applescript skin: no '" & skinName & "' in " & subName number 7
      end if
    end tell
  end tell
end drive
