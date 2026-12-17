/*  bench.pl — замеры скорости и силы AI (для отчёта и проверки).

    Запуск:
        swipl -f bench.pl -g bench -t halt

    Печатает:
      *self-play*: партии AI против AI одного уровня на досках 9x9 и 15x15;
      *matches*:  партии между разными уровнями (X — первый игрок).
*/

:- set_prolog_flag(gomoku_no_autorun, true).

:- use_module(board, [new_board/2, set_cell/5, opponent/2,
                      wins_with_move/4, full_board/1, winner/2]).
:- use_module(ai, [choose_move/4, reset_nodes/0, nodes_used/1, level_name/2]).

%!  game(+LevelX, +LevelO, +Size, -Result, -Plies, -TotalMs, -AvgMs, -MaxMs, -AvgNodes) is det.
%   Сыграть партию до конца и собрать статистику по времени и числу узлов.
game(LevelX, LevelO, Size, Result, Plies, TotalMs, AvgMs, MaxMs, AvgNodes) :-
    new_board(Size, B0),
    game_loop(B0, x, LevelX, LevelO, 0, 0, 0, 0,
              Result, Plies, TotalMs, MaxMs, TotalNodes),
    AvgMs is round(TotalMs / max(1, Plies)),
    AvgNodes is round(TotalNodes / max(1, Plies)).

game_loop(Board, _, _, _, N, Total, Max, Nodes,
          Result, N, Total, Max, Nodes) :-
    (   winner(Board, P)
    ->  Result = win(P)
    ;   full_board(Board),
        Result = draw
    ), !.
game_loop(Board, Turn, LevelX, LevelO, N, Total0, Max0, Nodes0,
          Result, Plies, TotalMs, MaxMs, TotalNodes) :-
    (   Turn == x -> Level = LevelX ; Level = LevelO ),
    reset_nodes,
    get_time(T0),
    choose_move(Board, Turn, Level, R-C),
    get_time(T1),
    nodes_used(Nodes),
    Ms is round((T1 - T0) * 1000),
    Total1 is Total0 + Ms,
    Max1 is max(Max0, Ms),
    Nodes1 is Nodes0 + Nodes,
    N1 is N + 1,
    set_cell(Board, R, C, Turn, Board1),
    opponent(Turn, Next),
    (   wins_with_move(Board1, R, C, Turn)
    ->  Result = win(Turn), Plies = N1, TotalMs = Total1,
        MaxMs = Max1, TotalNodes = Nodes1
    ;   full_board(Board1)
    ->  Result = draw, Plies = N1, TotalMs = Total1,
        MaxMs = Max1, TotalNodes = Nodes1
    ;   game_loop(Board1, Next, LevelX, LevelO, N1, Total1, Max1, Nodes1,
                  Result, Plies, TotalMs, MaxMs, TotalNodes)
    ).

result_text(win(x), "победа X").
result_text(win(o), "победа O").
result_text(draw, "ничья").

pad_right(Value, Width, Padded) :-
    format(string(S), "~w", [Value]),
    string_length(S, Len),
    Pad is max(0, Width - Len),
    length(Codes, Pad),
    maplist(=(0' ), Codes),
    string_codes(PadStr, Codes),
    string_concat(S, PadStr, Padded).

print_row(Caption, Size, RText, Plies, TotalMs, AvgMs, MaxMs, AvgNodes) :-
    pad_right(Caption, 44, C1),
    pad_right(Size, 6, C2),
    pad_right(RText, 12, C3),
    pad_right(Plies, 7, C4),
    pad_right(TotalMs, 9, C5),
    pad_right(AvgMs, 8, C6),
    pad_right(MaxMs, 8, C7),
    pad_right(AvgNodes, 10, C8),
    format("~s~s~s~s~s~s~s~s~n", [C1, C2, C3, C4, C5, C6, C7, C8]).

print_game(Caption, LevelX, LevelO, Size) :-
    game(LevelX, LevelO, Size,
         Result, Plies, TotalMs, AvgMs, MaxMs, AvgNodes),
    result_text(Result, RText),
    print_row(Caption, Size, RText, Plies, TotalMs, AvgMs, MaxMs, AvgNodes).

%!  bench is det.
bench :-
    format("Самопроверка AI (время — настенные мс, узлы — просмотренные позиции)~n~n"),
    print_row("Партия", "Доска", "Итог", "Ходов", "Всего мс", "Ср. мс", "Макс мс", "Ср. узлов"),
    format("~`-t~104|~n"),
    forall(member(L, [1, 2, 3]),
           ( level_name(L, Name),
             format(string(Cap), "уровень ~w (~w) сам с собой", [L, Name]),
             print_game(Cap, L, L, 9) )),
    forall(member(L, [1, 2, 3]),
           ( level_name(L, Name),
             format(string(Cap), "уровень ~w (~w) сам с собой", [L, Name]),
             print_game(Cap, L, L, 15) )),
    format("~nМатчи между уровнями (доска 15x15):~n"),
    print_game("ур. 2 (X) против ур. 1 (O)", 2, 1, 15),
    print_game("ур. 1 (X) против ур. 2 (O)", 1, 2, 15),
    print_game("ур. 3 (X) против ур. 2 (O)", 3, 2, 15),
    print_game("ур. 2 (X) против ур. 3 (O)", 2, 3, 15),
    print_game("ур. 3 (X) против ур. 3 (O)", 3, 3, 15).
