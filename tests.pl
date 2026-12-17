/*  tests.pl — модульные и интеграционные тесты (plunit).

    Запуск:  swipl -f tests.pl -t halt
    или:     make test
*/

:- set_prolog_flag(gomoku_no_autorun, true).

:- use_module(board).
:- use_module(ai).
:- use_module(gomoku).
:- use_module(ui).

% ---------------------------------------------------------------------------
%  Вспомогательные предикаты для тестов
% ---------------------------------------------------------------------------

% Поставить несколько камней: place(Board0, [R-C-P, ...], Board).
place(Board, [], Board).
place(Board0, [(R-C)-P|Rest], Board) :-
    set_cell(Board0, R, C, P, Board1),
    place(Board1, Rest, Board).

% Сыграть партию до конца на заданном уровне (для теста завершаемости).
play_out(Game, Level, Result) :-
    (   ai_pick(Game, Level, R-C)
    ->  gomoku:make_move(Game, R, C, G1),
        G1 = game(_, _, _, _, _, _, _, Status),
        (   Status == playing
        ->  play_out(G1, Level, Result)
        ;   Result = Status
        )
    ;   Result = no_move
    ).

%% Выбор хода AI по состоянию игры
ai_pick(Game, Level, R-C) :-
    Game = game(Board, _, Turn, _, _, _, _, playing),
    ai:choose_move(Board, Turn, Level, R-C).

% ---------------------------------------------------------------------------
%  board.pl
% ---------------------------------------------------------------------------

:- begin_tests(board).

test(new_board_size, [forall(member(N, [9, 11, 13, 15]))]) :-
    new_board(N, B),
    length(B, N),
    forall(member(Row, B), (length(Row, N), maplist(==('.'), Row))).

test(set_and_get) :-
    new_board(9, B0),
    set_cell(B0, 3, 4, x, B1),
    cell(B1, 3, 4, x),
    cell(B1, 3, 5, '.'),
    cell(B0, 3, 4, '.').           % исходная доска не изменилась

test(win_horizontal) :-
    new_board(9, B0),
    place(B0, [(5-2)-x, (5-3)-x, (5-4)-x, (5-5)-x], B1),
    \+ wins_with_move(B1, 5, 4, x),  % пока только 4 в ряд
    set_cell(B1, 5, 6, x, B2),
    wins_with_move(B2, 5, 6, x).

test(win_vertical) :-
    new_board(9, B0),
    place(B0, [(2-7)-o, (3-7)-o, (4-7)-o, (5-7)-o, (6-7)-o], B),
    wins_with_move(B, 4, 7, o),
    winner(B, o),
    \+ winner(B, x).

test(win_diagonal_down) :-
    new_board(9, B0),
    place(B0, [(1-1)-x, (2-2)-x, (3-3)-x, (4-4)-x, (5-5)-x], B),
    winner(B, x).

test(win_diagonal_up) :-
    new_board(9, B0),
    place(B0, [(5-1)-o, (4-2)-o, (3-3)-o, (2-4)-o, (1-5)-o], B),
    wins_with_move(B, 3, 3, o).

test(overline_is_win) :-
    new_board(9, B0),
    place(B0, [(7-1)-x, (7-2)-x, (7-3)-x, (7-4)-x, (7-5)-x, (7-6)-x], B),
    wins_with_move(B, 7, 4, x).

test(blocked_by_wall_not_win) :-
    new_board(9, B0),
    place(B0, [(1-1)-x, (1-2)-x, (1-3)-x, (1-4)-x], B),
    \+ wins_with_move(B, 1, 2, x).

test(no_win_through_opponent) :-
    new_board(9, B0),
    place(B0, [(4-1)-x, (4-2)-x, (4-3)-o, (4-4)-x, (4-5)-x, (4-6)-x], B),
    \+ wins_with_move(B, 4, 6, x).

test(empty_board_candidate_is_center) :-
    new_board(9, B),
    candidate_moves(B, Ms),
    Ms == [5-5].

test(candidates_near_stones) :-
    new_board(9, B0),
    set_cell(B0, 1, 1, x, B),
    candidate_moves(B, Ms),
    sort(Ms, Sorted),
    Ms == Sorted,
    \+ member(1-1, Ms),            % занятая клетка не предлагается
    \+ member(9-9, Ms),            % далёкая клетка не предлагается
    member(2-2, Ms),
    member(1-2, Ms),
    member(3-2, Ms),
    \+ member(1-4, Ms), !.         % расстояние 3 — уже далеко

test(full_board) :-
    new_board(5, B0),
    place(B0, [1-1-x, 1-2-o, 1-3-x, 1-4-o, 1-5-x,
               2-1-o, 2-2-x, 2-3-o, 2-4-x, 2-5-o,
               3-1-x, 3-2-o, 3-3-x, 3-4-o, 3-5-x,
               4-1-o, 4-2-x, 4-3-o, 4-4-x, 4-5-o,
               5-1-x, 5-2-o, 5-3-x, 5-4-o], B1),
    \+ full_board(B1),
    set_cell(B1, 5, 5, x, B2),
    full_board(B2).

test(rebuild_board) :-
    new_board(9, B0),
    set_cell(B0, 2, 3, x, B1),
    set_cell(B1, 5, 5, o, B2),
    rebuild_board(9, [5-5-o, 2-3-x], R),
    R == B2.

:- end_tests(board).

% ---------------------------------------------------------------------------
%  ai.pl
% ---------------------------------------------------------------------------

:- begin_tests(ai).

test(evaluate_antisymmetry) :-
    new_board(9, B0),
    place(B0, [(5-5)-x, (5-6)-x, (5-7)-o, (4-6)-o], B),
    evaluate(B, x, Sx),
    evaluate(B, o, So),
    Sx =:= -So.

test(evaluate_prefers_own_threats) :-
    new_board(9, B0),
    place(B0, [(5-4)-x, (5-5)-x, (5-6)-x], B),
    evaluate(B, x, Sx),
    evaluate(B, o, So),
    Sx > 0,
    So < 0.

test(evaluate_detects_immediate_win) :-
    new_board(9, B0),
    place(B0, [(5-3)-x, (5-4)-x, (5-5)-x, (5-6)-x, (1-1)-o], B),
    evaluate(B, x, S),
    S > 50000000.

test(evaluate_detects_double_threat_against) :-
    new_board(9, B0),
    place(B0, [(5-4)-o, (5-5)-o, (5-6)-o, (5-7)-o, (1-1)-x], B),
    evaluate(B, x, S),
    S < -50000000.

test(all_lines_cells_count) :-
    new_board(15, B),
    all_lines_cells(B, Lines),
    length(Lines, 72),
    maplist([L]>>(length(L, Len), Len >= 5), Lines).

test(ai_takes_win) :-
    new_board(9, B0),
    place(B0, [(5-3)-x, (5-4)-x, (5-5)-x, (5-6)-x, (1-1)-o], B),
    ai_pick(game(B, 9, x, human_vs_ai, 2, [], 1-1, playing), 2, R-C),
    set_cell(B, R, C, x, B1),
    wins_with_move(B1, R, C, x).

test(ai_blocks_four) :-
    new_board(9, B0),
    place(B0, [(5-3)-o, (5-4)-o, (5-5)-o, (5-6)-o, (1-1)-x], B),
    ai_pick(game(B, 9, x, human_vs_ai, 2, [], 1-1, playing), 2, R-C),
    ( R-C == 5-2 ; R-C == 5-7 ).

test(ai_blocks_open_three) :-
    new_board(9, B0),
    place(B0, [(5-4)-o, (5-5)-o, (5-6)-o, (1-1)-x], B),
    ai_pick(game(B, 9, x, human_vs_ai, 2, [], 1-1, playing), 2, R-C),
    ( R-C == 5-3 ; R-C == 5-7 ).

test(ai_first_move_center) :-
    new_board(9, B),
    ai_pick(game(B, 9, x, human_vs_ai, 2, [], none, playing), 2, 5-5).

test(ai_move_is_legal, [forall(member(L, [1, 2, 3]))]) :-
    new_board(9, B0),
    place(B0, [(5-5)-x, (5-6)-o, (4-5)-x, (4-6)-o], B),
    ai_pick(game(B, 9, o, human_vs_ai, L, [], 4-6, playing), L, R-C),
    cell(B, R, C, '.').

test(easy_ai_takes_win) :-
    new_board(9, B0),
    place(B0, [(5-3)-x, (5-4)-x, (5-5)-x, (5-6)-x, (1-1)-o], B),
    ai_pick(game(B, 9, x, human_vs_ai, 1, [], 1-1, playing), 1, R-C),
    set_cell(B, R, C, x, B1),
    wins_with_move(B1, R, C, x).

test(hard_ai_blocks_open_three) :-
    % У ноликов открытая тройка; X обязан мешать.
    new_board(9, B0),
    place(B0, [(3-3)-o, (3-4)-o, (3-5)-o, (7-7)-x], B),
    ai_pick(game(B, 9, x, human_vs_ai, 3, [], 7-7, playing), 3, R-C),
    ( R-C == 3-2 ; R-C == 3-6 ).

:- end_tests(ai).

% ---------------------------------------------------------------------------
%  gomoku.pl — игровая логика
% ---------------------------------------------------------------------------

:- begin_tests(game).

test(new_game_state) :-
    gomoku:new_game(9, human_vs_ai, 2, G),
    G = game(Board, 9, x, human_vs_ai, 2, [], none, playing),
    length(Board, 9).

test(make_move_switches_turn) :-
    gomoku:new_game(9, human_vs_ai, 2, G0),
    gomoku:make_move(G0, 5, 5, G1),
    G1 = game(_, _, o, _, _, [(5-5)-x], 5-5, playing),
    gomoku:make_move(G1, 5, 6, G2),
    G2 = game(_, _, x, _, _, [(5-6)-o, (5-5)-x], 5-6, playing).

test(make_move_rejects_occupied) :-
    gomoku:new_game(9, human_vs_ai, 2, G0),
    gomoku:make_move(G0, 5, 5, G1),
    \+ gomoku:make_move(G1, 5, 5, _).

test(make_move_detects_win) :-
    gomoku:new_game(9, human_human, 2, G0),
    apply_move_seq([(5-2)-x, (4-2)-o, (5-3)-x, (4-3)-o,
                    (5-4)-x, (4-4)-o, (5-5)-x, (1-1)-o, (5-6)-x], G0, G),
    G = game(_, _, _, _, _, _, _, win(x)).

test(undo_removes_two_moves_vs_ai) :-
    gomoku:new_game(9, human_vs_ai, 2, G0),
    gomoku:make_move(G0, 5, 5, G1),
    gomoku:make_move(G1, 5, 6, G2),
    gomoku:undo_move(G2, G3),
    G3 = game(Board, 9, x, human_vs_ai, 2, [], none, playing),
    cell(Board, 5, 5, '.'),
    % Если партия закончилась победным ходом человека (нечётная история),
    % отменяется только этот ход — очередь снова за X.
    gomoku:new_game(9, human_vs_ai, 2, H0),
    gomoku:make_move(H0, 1, 1, H1), gomoku:make_move(H1, 2, 1, H2),
    gomoku:make_move(H2, 1, 2, H3), gomoku:make_move(H3, 2, 2, H4),
    gomoku:make_move(H4, 1, 3, H5), gomoku:make_move(H5, 2, 3, H6),
    gomoku:make_move(H6, 1, 4, H7), gomoku:make_move(H7, 2, 4, H8),
    gomoku:make_move(H8, 1, 5, H9),
    H9 = game(_, _, _, _, _, _, _, win(x)),
    gomoku:undo_move(H9, H10),
    H10 = game(B10, 9, x, human_vs_ai, 2, Hist10, 2-4, playing),
    length(Hist10, 8),
    cell(B10, 1, 5, '.').

test(undo_on_empty_board_does_nothing) :-
    gomoku:new_game(9, human_vs_ai, 2, G),
    gomoku:undo_move(G, G1),
    G1 == G, !.

test(selfplay_finishes, [timeout(120)]) :-
    gomoku:new_game(9, ai_vs_ai, 2, G),
    play_out(G, 1, Result),
    ( Result = win(x) ; Result = win(o) ; Result = draw ), !.

:- end_tests(game).

apply_move_seq([], G, G).
apply_move_seq([(R-C)-P|Rest], G0, G) :-
    G0 = game(Board0, Size, Turn, Mode, Level, Hist, _, _),
    set_cell(Board0, R, C, P, Board1),
    (   wins_with_move(Board1, R, C, P) -> Status = win(P)
    ;   full_board(Board1) -> Status = draw
    ;   Status = playing
    ),
    opponent(P, Next),
    Turn = P,
    G1 = game(Board1, Size, Next, Mode, Level, [(R-C)-P|Hist], R-C, Status),
    apply_move_seq(Rest, G1, G).

% ---------------------------------------------------------------------------
%  ui.pl — разбор ввода
% ---------------------------------------------------------------------------

:- begin_tests(ui).

test(parse_move_lower) :-
    parse_move("h8", 15, 8-8).

test(parse_move_upper_spaces) :-
    parse_move("  H8  ", 15, 8-8).

test(parse_move_rejects_bad) :-
    \+ parse_move("z99", 15, _),
    \+ parse_move("55", 15, _),
    \+ parse_move("", 15, _),
    \+ parse_move("a0", 15, _).

test(parse_move_respects_size) :-
    \+ parse_move("j1", 9, _),
    parse_move("i9", 9, 9-9).

test(parse_int_ok) :-
    parse_int(" 15 ", 15),
    parse_int("3", 3).

test(parse_int_rejects) :-
    \+ parse_int("abc", _),
    \+ parse_int("", _).

test(col_letter) :-
    col_letter(1, 0'A),
    col_letter(8, 0'H),
    col_letter(15, 0'O).

:- end_tests(ui).

% ---------------------------------------------------------------------------
%  Быстрый smoke-тест: печать доски не должна падать
% ---------------------------------------------------------------------------

:- begin_tests(output).

test(print_board_smoke) :-
    new_board(9, B0),
    set_cell(B0, 5, 5, x, B),
    with_output_to(string(Out), print_board(B, 5-5)),
    sub_string(Out, _, _, _, "X"),
    sub_string(Out, _, _, _, "A"), !.

:- end_tests(output).
