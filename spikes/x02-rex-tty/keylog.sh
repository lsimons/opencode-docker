#!/bin/sh
# Print raw bytes of each key read, plus size on SIGWINCH. Ctrl+D (0x04) exits.
trap 'echo "WINCH $(stty size)"' WINCH
echo "size $(stty size) TERM=$TERM"
old=$(stty -g); stty raw -echo
trap 'stty "$old"' EXIT
while :; do
  b=$(dd bs=16 count=1 2>/dev/null | od -An -tx1 | tr -d '\n')
  printf 'key:%s\r\n' "$b"
  [ "$(echo $b)" = "04" ] && break
done
