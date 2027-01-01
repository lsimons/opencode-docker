#!/bin/sh
# Query the terminal and print any reply as hex. Positive control: DA1. Probe: OSC 52 read.
q() { old=$(stty -g); stty raw -echo min 0 time 20; printf "$2"; r=$(dd bs=4096 count=1 2>/dev/null | od -An -tx1 | tr -d ' \n'); stty "$old"; echo "$1 reply hex: [$r]"; }
{ q DA1 '\033[c'; q OSC52-read '\033]52;c;?\007'; q OSC52-read-ST '\033]52;c;?\033\\'; } | tee /workspace/osc52.out
