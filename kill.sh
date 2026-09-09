#!/usr/bin/env bash
# Emergency kill for prompter if overlay gets stuck (layer-shell can't be closed by WM)
DIR="$(cd "$(dirname "$0")" && pwd)"
found=false

for process_dir in /proc/[0-9]*; do
  process_cwd="$(readlink "$process_dir/cwd" 2>/dev/null)" || continue
  [[ "$process_cwd" == "$DIR" ]] || continue
  process_command="$(tr '\0' ' ' < "$process_dir/cmdline" 2>/dev/null)"
  [[ "$process_command" == *main.py* ]] || continue
  kill "${process_dir##*/}" 2>/dev/null || continue
  found=true
done

if "$found"; then
  echo "prompter killed"
else
  echo "nothing running"
fi
