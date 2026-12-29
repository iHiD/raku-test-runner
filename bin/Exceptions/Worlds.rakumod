# Sends an error that nothing catches to the calls pipe as data. Rakudo hands
# such an error to Exceptions::<name> when RAKU_EXCEPTIONS_HANDLER names it and
# the class is loaded, which bin/build-program.sh and bin/run-program.sh do with
# -MExceptions::Worlds. `process` returns True, so Rakudo then prints the error
# as it always does. The Dockerfile precompiles this file where it is, in bin.
unit class Exceptions::Worlds;

sub escape($text --> Str) {
    (~$text).trans(["\\", "\t", "\n", "\r"] => ["\\\\", "\\t", "\\n", "\\r"])
}

sub in-main($file --> Bool) { so ($file // '') ~~ / [ ^ | '/' ] 'main.raku' $ / }

method process($e) {
    try self.send($e);
    True
}

method send($e) {
    # The build removes INTEROP_CALLS, so it passes the path in WORLDS_ERRORS_TO.
    my $path = %*ENV<INTEROP_CALLS> // %*ENV<WORLDS_ERRORS_TO> // return;
    my $calls = open $path, :a;
    # Rakudo names main.raku by its full path in a compile error.
    my $raw = $e.gist.chomp.subst($*CWD.Str ~ '/', '', :g);
    if $e ~~ X::Comp {
        for ($e ~~ X::Comp::Group ?? ($e.panic, |$e.sorrows).grep(*.defined) !! ($e,)) -> $error {
            my $line = (try $error.line) // ($error.message ~~ / 'used at line' \s+ (\d+) / ?? +$0 !! Nil);
            my $kind = $error ~~ X::Syntax ?? 'syntax' !! 'compile';
            $calls.say: ('@error_raised', $kind, $line // '', $error.^name, $error.message.chomp,
                         'file', 'main.raku', 'raw', $raw).map(&escape).join("\t");
        }
    }
    else {
        my @frames = $e.backtrace.list.grep({ in-main(.file) });
        $calls.say: ('@error_raised', 'runtime', @frames ?? @frames[0].line !! '', $e.^name, $e.message.chomp,
                     |(@frames ?? ('file', 'main.raku') !! ()), 'raw', $raw).map(&escape).join("\t");
        for @frames -> $frame {
            my $name = $frame.subname eq '<unit>' ?? '' !! $frame.subname;
            $calls.say: ('@error_frame_added', $frame.line, 'main.raku', $name).map(&escape).join("\t");
        }
    }
    $calls.close;
}
