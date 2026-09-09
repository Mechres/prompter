#!/usr/bin/env bash
# Emergency kill for prompter if overlay gets stuck (layer-shell can't be closed by WM)
if pkill -f "python3? .*[/]prompter/main\.py"; then
  echo "prompter killed"
else
  echo "nothing running"
fi
