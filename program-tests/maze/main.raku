use Maze;

move;
if can-move() {
    turn-left;
}
else {
    turn-right;
}
say 'finished';
exit 3;
