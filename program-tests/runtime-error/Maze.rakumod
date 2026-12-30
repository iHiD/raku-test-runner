unit module Maze;

use Interop;

sub move(--> Nil) is export {
    Interop::exec('move')
}

sub turn-left(--> Nil) is export {
    Interop::exec('turn_left')
}

sub turn-right(--> Nil) is export {
    Interop::exec('turn_right')
}

sub can-move(--> Bool) is export {
    Interop::exec('can_move') eq 'true'
}
