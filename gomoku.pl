/*  gomoku.pl — Гомоку (5 в ряд) с компьютерным соперником на SWI-Prolog.

    Запуск:
        swipl gomoku.pl
        ?- main.

    Быстрый старт без меню:  ?- play.   (игра с компьютером, 15x15, уровень 2)
    Демо (AI против AI):     ?- demo.
*/

:- module(gomoku, [
    main/0,
    play/0,
    demo/0,
    new_game/4,
    make_move/4,
    undo_move/2,
    game_loop/1
]).

:- use_module(board, [new_board/2, set_cell/5, cell/4, opponent/2,
                      wins_with_move/4, full_board/1, rebuild_board/3]).
:- use_module(ai, [choose_move/4, level_name/2, reset_nodes/0, nodes_used/1]).
:- use_module(ui, [banner/0, print_board/2, print_help/0, parse_move/3,
                   col_letter/2, parse_int/2, stone_name/2]).

:- initialization(run_if_main, main).

% При запуске `swipl gomoku.pl` сразу открываем меню; при загрузке из тестов
% (флаг gomoku_no_autorun) — не запускаем.
run_if_main :-
    (   current_prolog_flag(gomoku_no_autorun, true)
    ->  true
    ;   main
    ).

% ---------------------------------------------------------------------------
%  Точки входа
% ---------------------------------------------------------------------------

%!  main is det.
%   Показывает меню и запускает игру.
main :-
    banner,
    menu.

%!  play is det.
%   Быстрый старт: человек (X) против компьютера, доска 15x15, уровень 2.
play :-
    new_game(15, human_vs_ai, 2, G),
    game_loop(G).

%!  demo is det.
%   Демонстрация: компьютер против компьютера.
demo :-
    new_game(15, ai_vs_ai, 2, G),
    game_loop(G).

% ---------------------------------------------------------------------------
%  Меню и настройки
% ---------------------------------------------------------------------------

menu :-
    format("Выберите режим:~n"),
    format("  1 — игра с компьютером (вы играете X)~n"),
    format("  2 — компьютер против компьютера (демо)~n"),
    format("  3 — два игрока за одним компьютером~n"),
    format("  4 — выход~n"),
    read_choice("Ваш выбор [1]: ", "1", ModeChoice),
    (   ModeChoice =:= 4
    ->  format("До встречи!~n")
    ;   mode_by_choice(ModeChoice, Mode),
        choose_size(Size),
        choose_level(Level),
        new_game(Size, Mode, Level, G),
        game_loop(G)
    ).

mode_by_choice(1, human_vs_ai).
mode_by_choice(2, ai_vs_ai).
mode_by_choice(3, human_human).

choose_size(Size) :-
    read_choice("Размер доски: 9, 11, 13 или 15 [15]: ", "15", Size),
    (   allowed_size(Size)
    ->  true
    ;   format("Недопустимый размер.~n"),
        choose_size(Size)
    ).

allowed_size(9).
allowed_size(11).
allowed_size(13).
allowed_size(15).

choose_level(Level) :-
    read_choice("Уровень сложности 1-3 [2]: ", "2", Level),
    (   between(1, 3, Level)
    ->  level_name(Level, Name),
        format("Уровень ~w (~s).~n", [Level, Name])
    ;   format("Нужно число от 1 до 3.~n"),
        choose_level(Level)
    ).

read_choice(Prompt, Default, Value) :-
    format("~s", [Prompt]),
    flush_output,
    read_line_to_string(user_input, Line),
    (   Line == end_of_file
    ->  format("~n"), halt
    ;   normalize_space(string(Trim), Line),
        (   Trim == ""
        ->  parse_int(Default, Value)
        ;   catch(parse_int(Trim, Value0), _, fail)
        ->  Value = Value0
        ;   format("Введите число.~n"),
            read_choice(Prompt, Default, Value)
        )
    ).

% ---------------------------------------------------------------------------
%  Состояние игры
% ---------------------------------------------------------------------------

%!  new_game(+Size, +Mode, +Level, -Game) is det.
%   Game = game(Board, Size, Turn, Mode, Level, History, LastMove, Status).
%   Mode: human_vs_ai | ai_vs_ai | human_human.
%   Status: playing | win(Player) | draw.
new_game(Size, Mode, Level, game(Board, Size, x, Mode, Level, [], none, playing)) :-
    new_board(Size, Board).

%!  make_move(+Game, +R, +C, -Game1) is semidet.
%   Ставит камень текущего игрока в (R, C), если клетка свободна.
make_move(game(Board, Size, Turn, Mode, Level, History, _, playing),
          R, C, Game1) :-
    cell(Board, R, C, '.'),
    set_cell(Board, R, C, Turn, Board1),
    (   wins_with_move(Board1, R, C, Turn)
    ->  Status = win(Turn)
    ;   full_board(Board1)
    ->  Status = draw
    ;   Status = playing
    ),
    opponent(Turn, Next),
    Game1 = game(Board1, Size, Next, Mode, Level,
                 [(R-C)-Turn|History], R-C, Status).

%!  undo_move(+Game, -Game1) is det.
%   Отменяет последний ход (в игре с компьютером — последние два хода).
undo_move(G0, G1) :-
    G0 = game(_, Size, _, Mode, Level, History, _, _),
    undo_count(Mode, History, K),
    (   K =:= 0
    ->  format("Отменять нечего.~n"),
        G1 = G0
    ;   drop(K, History, History1),
        rebuild_board(Size, History1, Board1),
        turn_from_history(History1, Turn1),
        (   History1 == []
        ->  Last1 = none
        ;   History1 = [Last1-_|_]
        ),
        G1 = game(Board1, Size, Turn1, Mode, Level, History1, Last1, playing)
    ).

% В партии с компьютером отменяем пару ходов; если последним ходил человек
% и партия завершилась его победой (нечётная история) — отменяем один ход,
% чтобы очередь снова была за человеком (X).
undo_count(human_vs_ai, History, K) :-
    length(History, L),
    L >= 1,
    (   L mod 2 =:= 1
    ->  K = 1
    ;   K = 2
    ),
    !.
undo_count(human_vs_ai, _, 0).
undo_count(ai_vs_ai, History, 1) :-
    History \== [], !.
undo_count(ai_vs_ai, _, 0).
undo_count(human_human, History, 1) :- History \== [], !.
undo_count(_, _, 0).

drop(K, List, Rest) :-
    length(Prefix, K),
    append(Prefix, Rest, List), !.
drop(_, _, []).

turn_from_history(History, Turn) :-
    length(History, L),
    (   L mod 2 =:= 0
    ->  Turn = x
    ;   Turn = o
    ).

% ---------------------------------------------------------------------------
%  Игровой цикл
% ---------------------------------------------------------------------------

game_loop(G) :-
    nl,
    show_board(G),
    G = game(_, _, Turn, Mode, _, _, _, Status),
    (   Status = win(Winner)
    ->  print_result(Winner),
        after_game(G)
    ;   Status = draw
    ->  format("~nНичья! Доска заполнена.~n"),
        after_game(G)
    ;   turn_is_ai(Mode, Turn)
    ->  ai_turn(G, G1),
        game_loop(G1)
    ;   human_turn(G, G1),
        game_loop(G1)
    ).

turn_is_ai(ai_vs_ai, _) :- !.
turn_is_ai(human_vs_ai, o) :- !.

show_board(game(Board, _, Turn, Mode, Level, History, Last, _)) :-
    print_board(Board, Last),
    length(History, Stones),
    level_name(Level, LevelName),
    mode_name(Mode, ModeName),
    stone_name(Turn, TurnName),
    format("Камней: ~w | Ход: ~w | Уровень: ~w (~s) | Режим: ~s~n",
           [Stones, TurnName, Level, LevelName, ModeName]).

mode_name(human_vs_ai, "человек против компьютера").
mode_name(ai_vs_ai, "компьютер против компьютера").
mode_name(human_human, "два игрока").

print_result(Winner) :-
    stone_name(Winner, Name),
    format("~nПобеда: ~s — линия из 5!~n", [Name]).

after_game(G) :-
    G = game(_, Size, _, Mode, Level, _, _, _),
    format("~nEnter — новая игра с теми же настройками, q — выход: "),
    flush_output,
    read_line_to_string(user_input, Line),
    (   Line == end_of_file
    ->  format("~n")
    ;   normalize_space(string(Trim), Line),
        (   Trim == "q" ; Trim == "quit" ; Trim == "exit"
        ->  format("До встречи!~n")
        ;   new_game(Size, Mode, Level, G1),
            game_loop(G1)
        )
    ).

% ---------------------------------------------------------------------------
%  Ход компьютера
% ---------------------------------------------------------------------------

ai_turn(G, G1) :-
    G = game(Board, _, Turn, Mode, Level, _, _, playing),
    format("Компьютер (~w) думает...~n", [Turn]),
    flush_output,
    statistics(runtime, [T0|_]),
    reset_nodes,
    (   choose_move(Board, Turn, Level, Move)
    ->  true
    ;   Move = none
    ),
    statistics(runtime, [T1|_]),
    nodes_used(Nodes),
    Ms is T1 - T0,
    (   Move == none
    ->  format("Ходов больше нет.~n"),
        G1 = G
    ;   Move = R-C,
        col_letter(C, Col),
        format("Компьютер (~w): ~c~w  [~w мс, ~w узлов]~n", [Turn, Col, R, Ms, Nodes]),
        make_move(G, R, C, G1),
        (   Mode == ai_vs_ai
        ->  sleep(0.5)
        ;   true
        )
    ).

% ---------------------------------------------------------------------------
%  Ход человека и команды
% ---------------------------------------------------------------------------

human_turn(G, G1) :-
    G = game(_, _, Turn, _, _, _, _, playing),
    stone_name(Turn, Name),
    format("Ход: ~s. Координаты (например, H8) или help: ", [Name]),
    flush_output,
    read_line_to_string(user_input, Line),
    (   Line == end_of_file
    ->  format("~nДо встречи!~n"), halt
    ;   normalize_space(string(Trim), Line),
        dispatch(Trim, G, G1)
    ).

dispatch("", G, G1) :- !,
    human_turn(G, G1).

dispatch(Trim, G, G1) :-
    G = game(Board, N, Turn, Mode, Level, History, Last, Status),
    split_string(Trim, " \t", " \t", [Word|Args]),
    string_lower(Word, W),
    (   ( W == "help" ; W == "h" ; W == "?" )
    ->  print_help,
        human_turn(G, G1)
    ;   ( W == "quit" ; W == "q" ; W == "exit" )
    ->  format("До встречи!~n"), halt
    ;   ( W == "board" ; W == "b" )
    ->  print_board(Board, Last),
        human_turn(G, G1)
    ;   ( W == "undo" ; W == "u" )
    ->  undo_move(G, G2),
        human_turn(G2, G1)
    ;   W == "hint"
    ->  hint(G),
        human_turn(G, G1)
    ;   ( W == "new" ; W == "n" )
    ->  format("Новая игра.~n"),
        new_game(N, Mode, Level, G1)
    ;   W == "level"
    ->  (   Args = [Arg|_],
            catch(parse_int(Arg, Lv), _, fail),
            integer(Lv),
            between(1, 3, Lv)
        ->  level_name(Lv, LvName),
            format("Уровень сложности: ~w (~s).~n", [Lv, LvName]),
            G2 = game(Board, N, Turn, Mode, Lv, History, Last, Status),
            human_turn(G2, G1)
        ;   format("Формат: level 1|2|3~n"),
            human_turn(G, G1)
        )
    ;   W == "size"
    ->  (   Args = [Arg|_],
            catch(parse_int(Arg, Sz), _, fail),
            allowed_size(Sz)
        ->  format("Новая игра на доске ~wx~w.~n", [Sz, Sz]),
            new_game(Sz, Mode, Level, G1)
        ;   format("Допустимые размеры: 9, 11, 13, 15~n"),
            human_turn(G, G1)
        )
    ;   catch(parse_move(Trim, N, R-C), _, fail)
    ->  (   cell(Board, R, C, '.')
        ->  make_move(G, R, C, G1)
        ;   col_letter(C, Col),
            format("Клетка ~c~w уже занята!~n", [Col, R]),
            human_turn(G, G1)
        )
    ;   format("Не понял команду. Введите help для справки.~n"),
        human_turn(G, G1)
    ).

%!  hint(+Game) is det.
%   Показывает рекомендуемый ход для текущего игрока.
hint(game(Board, _, Turn, _, Level, _, _, _)) :-
    reset_nodes,
    (   choose_move(Board, Turn, Level, R-C)
    ->  nodes_used(Nodes),
        col_letter(C, Col),
        format("Подсказка (~w, сложность ~w): ~c~w  [~w узлов]~n",
               [Turn, Level, Col, R, Nodes])
    ;   format("Подсказки нет: ходов не осталось.~n")
    ).
