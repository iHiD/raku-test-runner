unit module Interop;

my $calls;
my $replies;
my $lock = Lock.new;

sub caller-line(--> Int) {
    for Backtrace.new.list -> $frame {
        return $frame.line if $frame.file ~~ / [ ^ | '/' ] 'main.raku' $ /;
    }
    0
}

sub text($value --> Str) {
    $value ~~ Bool ?? ($value ?? 'true' !! 'false') !! $value.Str
}

sub pipe(Str $name --> Str) {
    %*ENV{$name} // die "A world's functions only work while a scenario is running.";
}

sub send(Str $name, Int $line, @args --> Str) {
    $calls.say: ($name, $line, |@args.map(&text)).join("\t");
    $calls.flush;

    my ($status, $value) = ($replies.get // '').split("\t", 2);
    exit 0 if $status eq 'done';
    exit 1 if $status ne 'ok';
    $value // ''
}

# The pipes open on the first call. Raku loads this file while it compiles
# main.raku, and a build compiles main.raku with no pipes to open.
our sub exec(Str $name, *@args --> Str) {
    my $line = caller-line;
    $lock.protect: {
        without $calls {
            $calls = open pipe('INTEROP_CALLS'), :w;
            $replies = open pipe('INTEROP_REPLIES'), :r;
            send 'program_started', 0, [];
        }
        send $name, $line, @args;
    }
}
