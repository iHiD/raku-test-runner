use Maze;

sub walk($steps) {
    for ^$steps -> $i {
        move;
        move;
    }
    my $moved = $steps * 2;
    $moved
}

my $total = walk(1);
my $label = "done\there";
$total += 2;
if can-move() {
    turn-left;
}
