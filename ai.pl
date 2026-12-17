/*  ai.pl — искусственный интеллект для Гомоку.

    Основа: негамакс (minimax с отрицанием) + альфа-бета отсечение,
    эвристическая оценка позиции по всем «окнам» длины 5,
    генерация и упорядочивание ходов-кандидатов.

    Уровни сложности:
      1 — жадная оценка хода + тактические проверки (выигрыш/блок);
      2 — поиск на 2 полухода;
      3 — поиск на 3 полухода с расширенной шириной обзора.
*/

:- module(ai, [
    choose_move/4,
    choose_move/3,
    evaluate/3,
    move_priority/6,
    level_params/3,
    level_name/2,
    reset_nodes/0,
    nodes_used/1
]).

:- use_module(board).

%!  level_params(+Level, -Depth, -RootWidth) is det.
level_params(1, 1, 10).
level_params(2, 2, 12).
level_params(3, 3, 16).

level_name(1, 'новичок').
level_name(2, 'средний').
level_name(3, 'сложный').

%!  choose_move(+Board, +Player, +Level, -Move) is semidet.
%   Выбирает ход R-C за игрока Player.
choose_move(Board, Player, Level, Move) :-
    level_params(Level, Depth, RootWidth),
    opponent(Player, Opp),
    candidate_moves(Board, Cands),
    order_moves(Board, Player, Cands, Ordered),
    (   immediate_win(Board, Player, Ordered, Move)
    ->  true
    ;   immediate_win(Board, Opp, Ordered, Move)
    ->  true
    ;   Depth =:= 0
    ->  Ordered = [Move|_]
    ;   take(RootWidth, Ordered, RootMoves),
        RootMoves \== [],
        search_root(Board, Player, Depth, RootMoves, Move)
    ).

choose_move(Board, Player, Move) :-
    choose_move(Board, Player, 2, Move).

%!  immediate_win(+Board, +Player, +Moves, -Move) is semidet.
%   Находит ход, сразу дающий игроку линию из 5.
immediate_win(Board, Player, Moves, R-C) :-
    member(R-C, Moves),
    set_cell(Board, R, C, Player, B1),
    wins_with_move(B1, R, C, Player), !.

% ---------------------------------------------------------------------------
%  Упорядочивание ходов
% ---------------------------------------------------------------------------

order_moves(Board, Player, Moves, Ordered) :-
    opponent(Player, Opp),
    findall(Score-M,
            ( member(M, Moves), M = R-C,
              move_priority(Board, Player, Opp, R, C, Score) ),
            Pairs),
    keysort(Pairs, Sorted),
    reverse(Sorted, Rev),
    pairs_vals(Rev, Ordered).

pairs_vals([], []).
pairs_vals([_-V|T], [V|Vs]) :- pairs_vals(T, Vs).

%!  move_priority(+Board, +Player, +Opponent, +R, +C, -Score) is det.
%   Статическая оценка хода: свой потенциал + потенциал блокировки + бонус центра.
move_priority(Board, Player, Opp, R, C, Score) :-
    board_length(Board, N),
    cell_potential(Board, N, R, C, Player, Own),
    cell_potential(Board, N, R, C, Opp, Def),
    center_bonus(N, R, C, Bonus),
    Score is Own + (Def * 9) // 10 + Bonus.

cell_potential(Board, N, R, C, Player, Value) :-
    findall(V,
            ( member(DR-DC, [1-0, 0-1, 1-1, 1-(-1)]),
              dir_potential(Board, N, R, C, DR, DC, Player, V) ),
            Vs),
    sum_list(Vs, Value).

% Потенциал направления: длина своей линии через клетку + открытые концы.
dir_potential(Board, N, R, C, DR, DC, Player, Value) :-
    count_dir(Board, N, R, C, DR, DC, Player, A),
    NDR is -DR, NDC is -DC,
    count_dir(Board, N, R, C, NDR, NDC, Player, B),
    Total is A + B + 1,
    R1 is R + (A + 1) * DR, C1 is C + (A + 1) * DC,
    R2 is R - (B + 1) * DR, C2 is C - (B + 1) * DC,
    open_end(Board, N, R1, C1, Open1),
    open_end(Board, N, R2, C2, Open2),
    Opens is Open1 + Open2,
    pattern_value(Total, Opens, Value).

open_end(Board, N, R, C, 1) :-
    in_bounds(N, R, C),
    cell(Board, R, C, '.'), !.
open_end(_, _, _, _, 0).

pattern_value(Total, Opens, Value) :-
    (   Total >= 5 -> Value = 1000000
    ;   Total =:= 4 ->
        ( Opens =:= 2 -> Value = 100000
        ; Opens =:= 1 -> Value = 10000
        ;               Value = 1000 )
    ;   Total =:= 3 ->
        ( Opens =:= 2 -> Value = 5000
        ; Opens =:= 1 -> Value = 500
        ;               Value = 50 )
    ;   Total =:= 2 ->
        ( Opens =:= 2 -> Value = 200
        ; Opens =:= 1 -> Value = 50
        ;               Value = 10 )
    ;   Total =:= 1 ->
        ( Opens =:= 2 -> Value = 10
        ; Opens =:= 1 -> Value = 2
        ;               Value = 0 )
    ;   Value = 0
    ).

center_bonus(N, R, C, Bonus) :-
    Mid is (N + 1) / 2,
    Dist is abs(R - Mid) + abs(C - Mid),
    Bonus is max(0, N - truncate(Dist)).

% ---------------------------------------------------------------------------
%  Статическая оценка позиции
% ---------------------------------------------------------------------------

win_base(100000000).

%!  evaluate(+Board, +Player, -Score) is det.
%   Оценка позиции с точки зрения Player (нуль-суммная: evaluate(B,o,S) = -evaluate(B,x,S)).
%   Учитывает:
%     * окна длины 5 по всем линиям (свои минус чужие);
%     * немедленный выигрыш Player (окно 4 своих + 1 пустая) — почти победа;
%     * двойную угрозу соперника (>= 2 различных выигрывающих клетки) — поражение.
evaluate(Board, Player, Score) :-
    opponent(Player, Opp),
    all_lines_cells(Board, Lines),
    eval_lines(Lines, Player, Opp, 0, Own, 0, Def, [], WinP, [], WinO),
    (   WinP \== []
    ->  win_base(Base), Score is Base + 1000
    ;   length(WinO, NWinO), NWinO >= 2
    ->  win_base(Base), Score is -(Base + 2000)
    ;   Score is Own - Def
    ).

eval_lines([], _, _, Own, Own, Def, Def, WP, WP, WO, WO).
eval_lines([Line|Lines], P, Opp, O0, Own, D0, Def, WP0, WP, WO0, WO) :-
    windows5(Line, Windows),
    eval_windows(Windows, P, Opp, OS, DS, WPm, WOm),
    O1 is O0 + OS,
    D1 is D0 + DS,
    append(WP0, WPm, WP1),
    append(WO0, WOm, WO1),
    eval_lines(Lines, P, Opp, O1, Own, D1, Def, WP1, WP, WO1, WO).

eval_windows([], _, _, 0, 0, [], []).
eval_windows([W|Ws], P, Opp, Own, Def, WP, WO) :-
    window_eval(W, P, Opp, OS, DS, WP0, WO0),
    eval_windows(Ws, P, Opp, O1, D1, WP1, WO1),
    Own is OS + O1,
    Def is DS + D1,
    append(WP0, WP1, WP),
    append(WO0, WO1, WO).

window_eval(Window, P, Opp, PlayerScore, OppScore, WinP, WinO) :-
    window_counts(Window, P, Opp, NP, NO, NE, Empty),
    (   NO =:= 0 -> weight(NP, PlayerScore) ; PlayerScore = 0 ),
    (   NP =:= 0 -> weight(NO, OppScore) ; OppScore = 0 ),
    (   NP =:= 4, NE =:= 1 -> WinP = Empty ; WinP = [] ),
    (   NO =:= 4, NE =:= 1 -> WinO = Empty ; WinO = [] ).

window_counts([], _, _, 0, 0, 0, []).
window_counts([R-C-V|T], P, Opp, NP, NO, NE, Empty) :-
    window_counts(T, P, Opp, NP1, NO1, NE1, E1),
    (   V == P
    ->  NP is NP1 + 1, NO = NO1, NE = NE1, Empty = E1
    ;   V == Opp
    ->  NP = NP1, NO is NO1 + 1, NE = NE1, Empty = E1
    ;   NP = NP1, NO = NO1, NE is NE1 + 1, Empty = [R-C|E1]
    ).

weight(5, 1000000).
weight(4, 10000).
weight(3, 1000).
weight(2, 100).
weight(1, 10).
weight(0, 0).

% ---------------------------------------------------------------------------
%  Поиск: негамакс с альфа-бета отсечением
% ---------------------------------------------------------------------------

win_score(Depth, Score) :-
    win_base(Base),
    Score is Base + Depth * 1000.

%!  search_root(+Board, +Player, +Depth, +Moves, -Best) is semidet.
search_root(Board, Player, Depth, Moves, Best) :-
    opponent(Player, Opp),
    negamax_root(Moves, Board, Depth, -1000000000, 1000000000,
                 Player, Opp, none, -1000000000, Best, _).

negamax_root([], _, _, _, _, _, _, Best, Score, Best, Score).
negamax_root([M|Ms], Board, Depth, Alpha, Beta, Player, Opp,
             Best0, Score0, Best, Score) :-
    move_value(Board, M, Depth, Alpha, Beta, Player, Opp, V),
    (   V > Score0
    ->  (   V >= Beta
        ->  Best = M, Score = V
        ;   negamax_root(Ms, Board, Depth, V, Beta, Player, Opp,
                         M, V, Best, Score)
        )
    ;   negamax_root(Ms, Board, Depth, Alpha, Beta, Player, Opp,
                     Best0, Score0, Best, Score)
    ).

%!  negamax(+Board, +Depth, +Alpha, +Beta, +Player, -Score) is det.
negamax(Board, Depth, Alpha, Beta, Player, Score) :-
    count_node,
    (   Depth =< 0
    ->  evaluate(Board, Player, Score)
    ;   candidate_moves(Board, Cands0),
        order_moves(Board, Player, Cands0, Cands),
        width(Depth, W),
        take(W, Cands, Moves),
        (   Moves == []
        ->  evaluate(Board, Player, Score)
        ;   opponent(Player, Opp),
            negamax_moves(Moves, Board, Depth, Alpha, Beta, Player, Opp, Score)
        )
    ).

negamax_moves([], _, _, Alpha, _, _, _, Alpha).
negamax_moves([M|Ms], Board, Depth, Alpha, Beta, Player, Opp, Score) :-
    move_value(Board, M, Depth, Alpha, Beta, Player, Opp, V),
    (   V >= Beta
    ->  Score = V
    ;   V > Alpha
    ->  negamax_moves(Ms, Board, Depth, V, Beta, Player, Opp, Score)
    ;   negamax_moves(Ms, Board, Depth, Alpha, Beta, Player, Opp, Score)
    ).

%!  move_value(+Board, +Move, +Depth, +Alpha, +Beta, +Player, +Opp, -Value) is det.
move_value(Board, R-C, Depth, Alpha, Beta, Player, Opp, Value) :-
    count_node,
    set_cell(Board, R, C, Player, B1),
    (   wins_with_move(B1, R, C, Player)
    ->  win_score(Depth, Value)
    ;   D1 is Depth - 1,
        negamax(B1, D1, -Beta, -Alpha, Opp, ChildScore),
        Value is -ChildScore
    ).

width(Depth, W) :-
    ( Depth >= 2 -> W = 8
    ; W = 6
    ).

take(N, List, Prefix) :-
    length(Prefix, N),
    append(Prefix, _, List), !.
take(_, List, List).

% ---------------------------------------------------------------------------
%  Счётчик просмотренных узлов (для отчёта и статистики в интерфейсе)
% ---------------------------------------------------------------------------

reset_nodes :- flag(gomoku_nodes, _, 0).

count_node :- flag(gomoku_nodes, N, N + 1).

nodes_used(N) :- flag(gomoku_nodes, N, N).
