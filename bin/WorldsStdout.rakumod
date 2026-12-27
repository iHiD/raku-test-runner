# Puts a handle in place of the program's output that sends each print to the
# calls pipe as @stdout_written, with the line of main.raku that printed it.
# bin/run-program.sh loads this module with -MWorldsStdout before main.raku,
# and bin/build-program.sh copies it into the program's folder.
unit module WorldsStdout;

sub escape(Str $text --> Str) {
    $text.trans(["\\", "\t", "\n", "\r"] => ["\\\\", "\\t", "\\n", "\\r"])
}

# The innermost frame in main.raku, so a print inside a sub names the line in
# the sub, and one from another file names the line of main.raku that led there.
sub caller-line(--> Str) {
    for Backtrace.new.list -> $frame {
        return ~$frame.line if $frame.file ~~ / [ ^ | '/' ] 'main.raku' $ /;
    }
    ''
}

my class Stdout is IO::Handle {
    has $.calls;
    has $!lock = Lock.new;

    method !send(Str $text) {
        return True unless $text;
        my $line = caller-line;
        $!lock.protect: {
            $!calls.print: "@stdout_written\t$line\t{escape($text)}\n";
            $!calls.flush;
        }
        True
    }

    # Each of these is one print, and is sent as one event.
    method print(*@text --> True) { self!send(@text.join) }
    method put(*@text --> True) { self!send(@text.join ~ "\n") }
    method say(*@text --> True) { self!send(@text.map(*.gist).join ~ "\n") }
    method printf($format, *@args --> True) { self!send(sprintf($format, |@args)) }
    method print-nl(--> True) { self!send("\n") }
    method WRITE(Blob:D $bytes --> True) { self!send($bytes.decode) }
    method flush(--> True) { }
    method opened(--> True) { }
    method t(--> False) { }
}

with %*ENV<INTEROP_CALLS> -> $path {
    PROCESS::<$OUT> = Stdout.new(calls => open($path, :a));
}
