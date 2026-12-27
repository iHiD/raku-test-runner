use Maze;

sub greet($name) {
    print "Hello, ";
    say $name;
}

greet("maze");
move;
put "a\tb";
printf "%d moves\n", 2;
$*OUT.say: 42;
.print for 1, 2;
say [1, 2];
