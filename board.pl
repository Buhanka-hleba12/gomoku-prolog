/*  board.pl — представление доски Гомоку (5 в ряд) и базовые операции.

    Доска — список строк, каждая строка — список клеток.
    Клетка — один из атомов: 'x' (крестик/чёрные), 'o' (нолик/белые), '.' (пусто).
    Координаты: строка R и столбец C, нумерация с 1 (1..N).
*/

:- module(board, [
    new_board/2,
    board_length/2,
    set_cell/5,
    cell/4,
    in_bounds/3,
    opponent/2,
    wins_with_move/4,
    count_dir/8,
    winner/2,
    full_board/1,
    candidate_moves/2,
    near_empty_cells/5,
    all_lines_cells/2,
    windows5/2,
    rebuild_board/3,
    count_stones/3
]).

%!  opponent(+Player, -Other) is det.
opponent(x, o).
opponent(o, x).

%!  new_board(+N, -Board) is det.
%   Создаёт пустую доску N x N.
new_board(N, Board) :-
    integer(N), N >= 5,
    length(Row, N),
    maplist(=('.'), Row),
    length(Board, N),
    maplist(=(Row), Board).

%!  board_length(+Board, -N) is det.
board_length(Board, N) :-
    length(Board, N).

%!  set_cell(+Board0, +R, +C, +Val, -Board) is det.
%   Возвращает новую доску, в которой клетка (R, C) равна Val.
set_cell(Board0, R, C, Val, Board) :-
    nth1(R, Board0, Row0),
    replace_nth(C, Row0, Val, Row),
    replace_nth(R, Board0, Row, Board).

% Замена K-го элемента списка (нумерация с 1) без изменения исходного списка.
replace_nth(1, [_|T], X, [X|T]) :- !.
replace_nth(K, [H|T], X, [H|R]) :-
    K > 1,
    K1 is K - 1,
    replace_nth(K1, T, X, R).

%!  cell(+Board, +R, +C, -Val) is semidet.
cell(Board, R, C, Val) :-
    nth1(R, Board, Row),
    nth1(C, Row, Val).

in_bounds(N, R, C) :-
    between(1, N, R),
    between(1, N, C).

directions([1-0, 0-1, 1-1, 1-(-1)]).

%!  wins_with_move(+Board, +R, +C, +Player) is semidet.
%   Проверяет, образует ли камень игрока Player в клетке (R, C) линию из 5+.
wins_with_move(Board, R, C, Player) :-
    cell(Board, R, C, Player),
    board_length(Board, N),
    directions(Dirs),
    member(DR-DC, Dirs),
    count_dir(Board, N, R, C, DR, DC, Player, A),
    NDR is -DR, NDC is -DC,
    count_dir(Board, N, R, C, NDR, NDC, Player, B),
    A + B + 1 >= 5,
    !.

%!  count_dir(+Board, +N, +R, +C, +DR, +DC, +Player, -Count) is det.
%   Число подряд идущих камней Player в направлении (DR, DC) от (R, C), не считая (R, C).
count_dir(Board, N, R, C, DR, DC, Player, Count) :-
    R1 is R + DR,
    C1 is C + DC,
    (   in_bounds(N, R1, C1),
        cell(Board, R1, C1, Player)
    ->  count_dir(Board, N, R1, C1, DR, DC, Player, K),
        Count is K + 1
    ;   Count = 0
    ).

%!  winner(+Board, -Player) is semidet.
%   Возвращает игрока, у которого на доске есть линия из 5+ камней.
winner(Board, Player) :-
    board_length(Board, N),
    member(Player, [x, o]),
    between(1, N, R),
    between(1, N, C),
    cell(Board, R, C, Player),
    wins_with_move(Board, R, C, Player), !.

%!  full_board(+Board) is semidet.
full_board(Board) :-
    board_length(Board, N),
    \+ ( between(1, N, R), between(1, N, C), cell(Board, R, C, '.') ).

%!  candidate_moves(+Board, -Moves) is det.
%   Список возможных ходов R-C: пустые клетки в радиусе 2 от любого камня.
%   Для пустой доски — только центральная клетка.
candidate_moves(Board, Moves) :-
    board_length(Board, N),
    findall(R-C, ( between(1, N, R), between(1, N, C),
                   cell(Board, R, C, Val), Val \== '.' ), Stones),
    (   Stones == []
    ->  Mid is (N + 1) // 2,
        Moves = [Mid-Mid]
    ;   findall(R2-C2,
                ( member(SR-SC, Stones),
                  near_empty_cells(Board, N, SR, SC, Nb),
                  member(R2-C2, Nb) ),
                Raw),
        sort(Raw, Moves)
    ).

%!  near_empty_cells(+Board, +N, +R, +C, -Cells) is det.
%   Пустые клетки в квадрате 5x5 вокруг (R, C), кроме самой (R, C).
near_empty_cells(Board, N, R, C, Cells) :-
    findall(R2-C2,
            ( between(-2, 2, DR), between(-2, 2, DC),
              (DR =\= 0 ; DC =\= 0),
              R2 is R + DR, C2 is C + DC,
              in_bounds(N, R2, C2),
              cell(Board, R2, C2, '.') ),
            Cells).

%!  rebuild_board(+N, +History, -Board) is det.
%   Восстанавливает доску по истории ходов [(R-C)-Player, ...] (новые в начале).
rebuild_board(N, History, Board) :-
    new_board(N, Empty),
    reverse(History, Chrono),
    foldl(apply_move, Chrono, Empty, Board).

apply_move((R-C)-P, B0, B) :-
    set_cell(B0, R, C, P, B).

%!  count_stones(+Board, +Player, -Count) is det.
count_stones(Board, Player, Count) :-
    board_length(Board, N),
    aggregate_all(count,
                  ( between(1, N, R), between(1, N, C),
                    cell(Board, R, C, Player) ),
                  Count).

% ---------------------------------------------------------------------------
%  Линии и окна длины 5 — используются эвристикой оценки в ai.pl
% ---------------------------------------------------------------------------

%!  all_lines_cells(+Board, -Lines) is det.
%   Все горизонтали, вертикали и диагонали длины >= 5.
%   Клетки представлены термами R-C-Val (нужны AI для поиска
%   клеток, немедленно выигрывающих окно из 5).
all_lines_cells(Board, Lines) :-
    board_length(Board, N),
    findall(Row,
            ( between(1, N, R), row_cells(Board, N, R, Row) ),
            Rows),
    findall(Col,
            ( between(1, N, C), col_cells(Board, N, C, Col) ),
            Cols),
    findall(Diag,
            ( diag_start(N, R0, C0, DR, DC),
              diag_cells(Board, N, R0, C0, DR, DC, Diag),
              length(Diag, Len), Len >= 5 ),
            Diags),
    append([Rows, Cols, Diags], Lines).

row_cells(Board, N, R, Cells) :-
    nth1(R, Board, Row),
    length(Row, N),
    findall(R-C-V, nth1(C, Row, V), Cells).

col_cells(Board, N, C, Cells) :-
    findall(R-C-V, (between(1, N, R), cell(Board, R, C, V)), Cells).

% Начальные клетки диагоналей направлений (1,1) и (1,-1).
diag_start(N, 1, C, 1, 1) :- between(1, N, C).
diag_start(N, R, 1, 1, 1) :- between(2, N, R).
diag_start(N, 1, C, 1, -1) :- between(1, N, C).
diag_start(N, R, N, 1, -1) :- between(2, N, R).

diag_cells(Board, N, R, C, DR, DC, [R-C-V|Rest]) :-
    cell(Board, R, C, V),
    R1 is R + DR, C1 is C + DC,
    (   in_bounds(N, R1, C1)
    ->  diag_cells(Board, N, R1, C1, DR, DC, Rest)
    ;   Rest = []
    ).

%!  windows5(+List, -Windows) is det.
%   Все непрерывные подсписки длины 5.
windows5(List, Windows) :-
    windows5_(List, Windows).

windows5_([A,B,C,D,E|T], [[A,B,C,D,E]|Ws]) :- !,
    windows5_([B,C,D,E|T], Ws).
windows5_(_, []).
