# Returns main.raku with calls to WorldsLineTrace put in, so that as it runs it
# sends each line that starts and each variable that a line sets. Rakudo has
# no hook that is called on each line, so this parses the file with RakuAST to
# find where each statement starts and ends, and puts a call in front of the
# statement, and one after it when it sets a variable. Nothing it puts in has a
# new line, so every line keeps its number. bin/trace-lines.raku calls it, and
# the Dockerfile precompiles it, so a build doesn't compile it each time.
unit module WorldsTraceLines;
use experimental :rakuast;

our sub trace-lines(Str $source --> Str) is export {
    my $ast = $source.AST;

    my @line-starts = 0, |$source.indices("\n").map(* + 1);
    sub line-of(Int $offset --> Int) {
        my $low = 0;
        my $high = @line-starts.end;
        while $low < $high {
            my $middle = ($low + $high + 1) div 2;
            if @line-starts[$middle] <= $offset { $low = $middle } else { $high = $middle - 1 }
        }
        $low + 1
    }

    # Each piece of text to put in, as an offset, an order among the pieces at that
    # offset, and the text.
    my @insertions;
    sub insert(Int $offset, Int $order, Str $text) { @insertions.push: ($offset, $order, $text) }

    sub quoted(Str $name --> Str) { "'" ~ $name.subst("\\", "\\\\", :g).subst("'", "\\'", :g) ~ "'" }

    # The variable that a statement sets, if it is a declaration with a value, an
    # assignment or an increment of a plain variable, and has no `if` or `for` after it.
    sub variable-set($statement) {
        return Nil unless $statement ~~ RakuAST::Statement::Expression;
        return Nil if (try $statement.condition-modifier) || (try $statement.loop-modifier);
        my $expression = $statement.expression;
        given $expression {
            when RakuAST::VarDeclaration::Simple {
                return $expression.initializer ?? $expression.name !! Nil;
            }
            when RakuAST::ApplyInfix {
                my $infix = $expression.infix;
                my $assigns = $infix ~~ RakuAST::MetaInfix::Assign
                    || ($infix ~~ RakuAST::Infix && $infix.operator eq '=');
                my $target = $expression.args.args[0];
                return $assigns && $target ~~ RakuAST::Var::Lexical ?? $target.name !! Nil;
            }
            when RakuAST::ApplyPostfix | RakuAST::ApplyPrefix {
                my $operator = try ($expression ~~ RakuAST::ApplyPostfix ?? $expression.postfix !! $expression.prefix).operator;
                my $operand = $expression.operand;
                return ($operator // '') eq '++' | '--' && $operand ~~ RakuAST::Var::Lexical ?? $operand.name !! Nil;
            }
        }
        Nil
    }

    sub parameter-names($signature --> List) {
        return () unless $signature;
        $signature.parameters.map({ (try .target.name) // Empty }).grep(*.defined).list
    }

    # A statement list in a body. `$entry` is the line of the function or loop
    # that the body belongs to, if each run of the body starts with it, with the
    # names of its parameters.
    sub statements($list, :$entry, :@parameters) {
        # `use v6.d` must stay the first statement, and a pod block must start its
        # own line, so neither gets a call in front of it.
        my @statements = $list.statements.grep({
            .origin && $_ !~~ RakuAST::Statement::Use | RakuAST::Statement::Need
                | RakuAST::Statement::Import | RakuAST::Statement::Require | RakuAST::Statement::Empty
                | RakuAST::Statement::LanguageVersion | RakuAST::Doc
        });
        my $before = $entry;
        for @statements.kv -> $index, $statement {
            my $line = line-of($statement.origin.from);
            if $index == 0 && $entry {
                insert $statement.origin.from, 0,
                    'WorldsLineTrace::enter(' ~ ($entry, |@parameters.map({ quoted($_) ~ ', ' ~ $_ })).join(', ') ~ ');';
            }
            insert $statement.origin.from, 1, "WorldsLineTrace::line($line);" if $line != ($before // 0);
            with variable-set($statement) -> $name {
                insert $statement.origin.to, 0, ";WorldsLineTrace::var($line, {quoted($name)}, $name)";
            }
            $before = $line;
            walk($statement);
        }
    }

    sub body-list($node) {
        my $blockoid = (try $node.body) // $node;
        (try $blockoid.statement-list) // Nil
    }

    sub walk($node) {
        given $node {
            # A module's body runs in its place in the program, as `unit module` does
            # for the rest of the file, so it is traced like the program's own lines.
            when RakuAST::Module { $node.visit-children(&walk) }
            # The body of a class, role or grammar declares its parts, and a BEGIN
            # block runs while the program compiles.
            when RakuAST::Package | RakuAST::StatementPrefix::Phaser::Begin | RakuAST::StatementPrefix::Phaser::Check {
                $node.visit-children(-> $child { walk-inside-package($child) });
            }
            when RakuAST::Routine | RakuAST::PointyBlock {
                with body-list($node) -> $list {
                    statements $list, :entry(line-of($node.origin.from)), :parameters(parameter-names(try $node.signature));
                }
            }
            when RakuAST::Statement::For | RakuAST::Statement::Loop {
                my $line = line-of($node.origin.from);
                $node.visit-children(-> $child {
                    if $child ~~ RakuAST::Block && $child !~~ RakuAST::PointyBlock {
                        with body-list($child) -> $list { statements $list, :entry($line) }
                    }
                    else { walk($child) }
                });
            }
            # The statements inside brackets, such as `[1, 2]` or `@a[0]`, are parts
            # of an expression, so a call put in front of them would change its value.
            when RakuAST::SemiList { $node.visit-children(&walk) }
            when RakuAST::Doc { }
            when RakuAST::StatementList { statements $node }
            default { $node.visit-children(&walk) }
        }
    }

    # Inside a class, role or grammar only the routines are traced, because they run when they're called.
    sub walk-inside-package($node) {
        if $node ~~ RakuAST::Routine { walk($node) }
        else { $node.visit-children(&walk-inside-package) }
    }

    walk($ast);

    # The module goes first, after a `use v6` if the file starts with one.
    my $first = $ast.statements.first(*.origin);
    my $use-at = $first ~~ RakuAST::Statement::LanguageVersion
        ?? ($source.index(';', $first.origin.to) // $first.origin.to - 1) + 1
        !! 0;
    insert $use-at, -1, 'use WorldsLineTrace;';

    my $traced = $source;
    for @insertions.sort({ ($^b[0] <=> $^a[0]) || ($^b[1] <=> $^a[1]) }) -> ($offset, $, $text) {
        $traced = $traced.substr(0, $offset) ~ $text ~ $traced.substr($offset);
    }
    $traced
}
