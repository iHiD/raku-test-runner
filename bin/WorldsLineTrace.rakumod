# The subs that main.raku calls as it runs, once bin/trace-lines.raku has put
# the calls in. bin/build-program.sh copies this file into the program's folder.
unit module WorldsLineTrace;

my constant LINE-LIMIT = 10_000;
my constant VALUE-LIMIT = 100;

my $calls;
my $opened = False;
my $lines = 0;
my $last-line = 0;
my $stopped = False;
my $lock = Lock.new;

sub escape(Str $text --> Str) {
    $text.trans(["\\", "\t", "\n", "\r"] => ["\\\\", "\\t", "\\n", "\\r"])
}

sub send(*@fields) {
    unless $opened {
        $opened = True;
        $calls = open %*ENV<INTEROP_CALLS>, :a with %*ENV<INTEROP_CALLS>;
    }
    return unless $calls;
    $calls.print: @fields.join("\t") ~ "\n";
    $calls.flush;
}

sub start-line(Int $line, Bool $entering) {
    $lock.protect: {
        unless $stopped {
            $lines++;
            if $lines > LINE-LIMIT {
                $stopped = True;
                send '@lines_stopped', $line;
            }
            elsif !$entering || $line != $last-line {
                $last-line = $line;
                send '@line_started', $line;
            }
        }
    }
}

sub text(Mu \value --> Str) {
    my $printed = (try value.raku) // '?';
    $printed.chars > VALUE-LIMIT ?? $printed.substr(0, VALUE-LIMIT) !! $printed
}

sub changed(Int $line, Str $name, Mu \value) {
    return if $stopped || value ~~ Code;
    send '@variable_changed', $line, escape($name), escape(text(value));
}

# Sends that a line is about to run.
our sub line(Int $line) { start-line($line, False) }

# Sends that a function or a loop's body has started on its line, unless that
# is already the last line sent, then sends each parameter's value. Every call
# counts towards the limit, so a loop written on one line stops too.
our sub enter(Int $line, **@parameters) {
    start-line($line, True);
    for @parameters -> $name, \value { changed($line, $name, value) }
}

# Sends that a line gave a variable this value, and returns the value.
our sub var(Int $line, Str $name, Mu \value) is raw {
    changed($line, $name, value);
    value
}
