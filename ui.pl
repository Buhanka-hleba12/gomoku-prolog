/*  ui.pl — консольный интерфейс: вывод доски, разбор команд и координат. */

:- module(ui, [
    banner/0,
    print_board/2,
    print_help/0,
    parse_move/3,
    col_letter/2,
    parse_int/2,
    clear_screen/0,
    stone_name/2
]).

:- use_module(board).

banner :-
    format("~n"),
    format("  ╔══════════════════════════════════════════╗~n"),
    format("  ║            ГОМОКУ  (5 в ряд)             ║~n"),
    format("  ║        игровой бот на SWI-Prolog         ║~n"),
    format("  ╚══════════════════════════════════════════╝~n~n").

clear_screen :-
    (   current_prolog_flag(windows, true)
    ->  write('\e[2J\e[H')
    ;   write('\e[2J\e[H')
    ),
    flush_output.

%!  print_board(+Board, +LastMove) is det.
%   Печатает доску с буквенной нумерацией столбцов и подсветкой последнего хода.
print_board(Board, Last) :-
    board_length(Board, N),
    format("     "),
    forall(between(1, N, C),
           ( col_letter(C, L), format("~c ", [L]) )),
    nl,
    format("   ┌"),
    forall(between(1, N, _), format("──")),
    format("┐~n"),
    forall(between(1, N, R),
           (   row_prefix(R, Prefix),
               format("~s│", [Prefix]),
               forall(between(1, N, C),
                      ( cell(Board, R, C, Val),
                        ( Last == R-C -> IsLast = true ; IsLast = false ),
                        cell_repr(Val, IsLast, Str),
                        format("~s ", [Str]) )),
               format("│~n")
           )),
    format("   └"),
    forall(between(1, N, _), format("──")),
    format("┘~n").

row_prefix(R, S) :-
    (   R < 10
    ->  format(string(S), " ~w ", [R])
    ;   format(string(S), "~w ", [R])
    ).

cell_repr('.', _, "\e[90m·\e[0m") :- !.
cell_repr(Val, IsLast, Str) :-
    stone_code(Val, Base),
    (   IsLast == true
    ->  string_concat("\e[7m", Base, T),
        string_concat(T, "\e[0m", Str)
    ;   Str = Base
    ).

stone_code(x, "\e[1;34mX\e[0m").
stone_code(o, "\e[1;31mO\e[0m").

stone_name(x, "X (крестики)").
stone_name(o, "O (нолики)").

%!  parse_move(+String, +N, -R-C) is semidet.
%   Разбирает ход вида "h8", "H8", " h8 ".
parse_move(Str, N, R-C) :-
    normalize_space(string(Trimmed), Str),
    string_lower(Trimmed, Lower),
    string_chars(Lower, [ColCh|NumChars]),
    NumChars \== [],
    char_code(ColCh, Code),
    Code >= 0'a, Code =< 0'z,
    Col is Code - 0'a + 1,
    C = Col,
    C =< N,
    catch(number_chars(R, NumChars), _, fail),
    integer(R),
    R >= 1, R =< N.

%!  parse_int(+String, -Int) is semidet.
parse_int(Str, Int) :-
    normalize_space(string(Trimmed), Str),
    Trimmed \== "",
    string_chars(Trimmed, Chars),
    catch(number_chars(Int, Chars), _, fail),
    integer(Int).

col_letter(C, L) :-
    L is 0'A + C - 1.

print_help :-
    format("~nКоманды:~n"),
    format("  H8, h8        — поставить камень в столбец H, строка 8~n"),
    format("  board, b      — показать доску~n"),
    format("  undo, u       — отменить ход (в игре с компьютером — два хода)~n"),
    format("  hint          — подсказка компьютера~n"),
    format("  level 1|2|3   — уровень сложности (1 — новичок, 3 — сложный)~n"),
    format("  new, n        — начать новую игру~n"),
    format("  size 9|11|13|15 — новая игра на доске другого размера~n"),
    format("  help, h, ?    — эта справка~n"),
    format("  quit, q       — выход~n~n").
