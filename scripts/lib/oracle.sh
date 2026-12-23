# Helpers shared by the Wine oracles (scripts/aimp_oracle.sh, scripts/sonique_oracle_capture.sh).
# Source it; it defines no state of its own.

# nap <seconds>: sleep for a fraction of a second.
nap() { perl -e 'select(undef,undef,undef,$ARGV[0])' "$1"; }

# Both oracles run sonique_winewins.swift (Sonique's Wine window lister) as their `winewins` helper;
# the AIMP oracle borrows it from the Sonique family.
