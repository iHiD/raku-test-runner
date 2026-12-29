# Writes main.raku with calls to WorldsLineTrace put in, as bin/WorldsTraceLines.rakumod
# says, then compiles the copy without running it, as raku -c does. It exits
# with an error, and writes nothing, if either step fails. Doing both in one
# process saves starting Raku and loading the program's modules a second time.
#
# Usage, in the program's folder: raku -I<folder> -I<bin> trace-lines.raku main.raku .trace/main.raku
use WorldsTraceLines;

my $traced = trace-lines(slurp @*ARGS[0]);
# CORE:: gives the copy only Raku's own names, as in a file of its own.
EVAL $traced, :check, :context(CORE::);
spurt @*ARGS[1], $traced;
