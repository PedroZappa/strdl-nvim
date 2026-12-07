#!/bin/sh
# Select a usable Chromium/Chrome executable for the hidden runtime.
# A PATH entry can exist but be a broken wrapper, so validate with --version.
chromium_is_usable() {
  path=$1
  [ -n "$path" ] && [ -x "$path" ] && "$path" --version >/dev/null 2>&1
}

if ! chromium_is_usable "${CHROMIUM_PATH:-}"; then
  for candidate in \
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' \
    '/Applications/Chromium.app/Contents/MacOS/Chromium' \
    '/usr/bin/google-chrome' \
    '/usr/bin/chromium'
  do
    if chromium_is_usable "$candidate"; then
      CHROMIUM_PATH=$candidate
      export CHROMIUM_PATH
      break
    fi
  done
  if ! chromium_is_usable "${CHROMIUM_PATH:-}"; then
    for candidate in google-chrome google-chrome-stable chromium chromium-browser; do
      path=$(command -v "$candidate" 2>/dev/null || true)
      if chromium_is_usable "$path"; then
        CHROMIUM_PATH=$path
        export CHROMIUM_PATH
        break
      fi
    done
  fi
fi
