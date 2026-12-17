/*  web/tests_web.pl — интеграционные тесты браузерной версии (plunit).

    Проверяют HTTP-сервер и JSON API «по-настоящему»: поднимают сервер на
    свободном порту, дёргают эндпоинты /api/... и статику через HTTP-клиент
    SWI-Prolog.

    Запуск:  swipl -f web/tests_web.pl -g run_tests -t halt
    или:     make test
*/

:- set_prolog_flag(gomoku_no_autorun, true).
:- set_prolog_flag(gomoku_web_no_autorun, true).

:- use_module(library(plunit)).
:- use_module(library(http/http_client)).
:- use_module(library(http/http_json)).
:- use_module(server).

:- dynamic test_port_/1.

% ---------------------------------------------------------------------------
%  Запуск/остановка тестового сервера
% ---------------------------------------------------------------------------

start_test_server :-
    (   catch(getenv('GOMOKU_TEST_PORT', Env), _, fail),
        atom_number(Env, EnvPort),
        integer(EnvPort),
        EnvPort > 0,
        EnvPort < 65536
    ->  web_server:start_server(EnvPort),
        Port = EnvPort
    ;   current_prolog_flag(pid, Pid),
        Base is 18000 + (Pid mod 3000),
        (   between(0, 200, Offset),
            Candidate is Base + Offset,
            Candidate < 65536,
            catch(web_server:start_server(Candidate), _, fail),
            !
        ->  Port = Candidate
        ;   throw(error(cannot_start_test_server, _))
        )
    ),
    assertz(test_port_(Port)).

stop_test_server :-
    (   retract(test_port_(Port))
    ->  catch(web_server:stop_server(Port), _, true)
    ;   true
    ).

% ---------------------------------------------------------------------------
%  Вспомогательные предикаты
% ---------------------------------------------------------------------------

test_url(Path, URL) :-
    test_port_(Port),
    format(atom(URL), 'http://localhost:~d~w', [Port, Path]).

api_get(Path, Status, Reply) :-
    test_url(Path, URL),
    http_get(URL, Reply, [json_object(dict), status_code(Status), timeout(15)]).

api_post(Path, Body, Status, Reply) :-
    test_url(Path, URL),
    http_post(URL, json(Body), Reply,
              [json_object(dict), status_code(Status), timeout(20)]).

new_game(Size, Level, Mode) :-
    api_post('/api/new', _{size: Size, level: Level, mode: Mode}, 200, Json),
    assertion(get_dict(size, Json, Size)),
    assertion(get_dict(level, Json, Level)),
    atom_string(Mode, ModeStr),
    assertion(get_dict(mode, Json, ModeStr)),
    assertion(get_dict(status, Json, "playing")),
    assertion(get_dict(stones, Json, 0)),
    assertion(get_dict(undoable, Json, false)),
    assertion(get_dict(ai, Json, null)),
    assertion(get_dict(winner, Json, "")),
    assertion(get_dict(last, Json, [])),
    assertion(get_dict(moves, Json, [])),
    get_dict(board, Json, Board),
    length(Board, Size),
    forall(member(Row, Board), (
        length(Row, Size),
        forall(member(Cell, Row), Cell == ".")
    )).

move(R, C, Status, Reply) :-
    api_post('/api/move', _{r: R, c: C}, Status, Reply).

fetch_text(Path, Status, Body) :-
    test_url(Path, URL),
    http_get(URL, Body, [status_code(Status), timeout(10)]).

% Текст может прийти атомом (HTML/CSS/JS) или списком кодов.
text_string(Text, Str) :-
    (   string(Text)
    ->  Str = Text
    ;   atom(Text)
    ->  atom_string(Text, Str)
    ;   is_list(Text)
    ->  string_codes(Str, Text)
    ;   format(string(Str), "~w", [Text])
    ).

contains(Text, Part) :-
    text_string(Text, Str),
    once(sub_string(Str, _, _, _, Part)).

% Проверка текста ошибки в JSON-ответе (400/404).
error_like(Reply, Part) :-
    is_dict(Reply),
    get_dict(error, Reply, Msg),
    string(Msg),
    once(sub_string(Msg, _, _, _, Part)).

% ---------------------------------------------------------------------------
%  Тесты
% ---------------------------------------------------------------------------

:- begin_tests(web, [setup(start_test_server), cleanup(stop_test_server)]).

test(new_game_defaults) :-
    api_post('/api/new', _{}, 200, Json),
    assertion(get_dict(size, Json, 15)),
    assertion(get_dict(mode, Json, "human_vs_ai")),
    assertion(get_dict(level, Json, 2)),
    assertion(get_dict(status, Json, "playing")),
    assertion(get_dict(turn, Json, "x")),
    assertion(get_dict(winner, Json, "")),
    assertion(get_dict(stones, Json, 0)),
    assertion(get_dict(undoable, Json, false)),
    assertion(get_dict(last, Json, [])),
    assertion(get_dict(ai, Json, null)),
    assertion(get_dict(moves, Json, [])),
    get_dict(board, Json, Board),
    length(Board, 15),
    forall(member(Row, Board), (
        length(Row, 15),
        forall(member(Cell, Row), Cell == ".")
    )).

test(new_game_explicit_params) :-
    new_game(9, 1, human_human),
    api_get('/api/state', 200, S),
    assertion(get_dict(size, S, 9)),
    assertion(get_dict(level, S, 1)),
    assertion(get_dict(mode, S, "human_human")),
    assertion(get_dict(status, S, "playing")).

test(human_move_gets_ai_reply) :-
    new_game(9, 1, human_vs_ai),
    move(5, 5, 200, Json),
    assertion(get_dict(stones, Json, 2)),
    assertion(get_dict(turn, Json, "x")),
    assertion(get_dict(status, Json, "playing")),
    assertion(get_dict(undoable, Json, true)),
    get_dict(ai, Json, AI),
    assertion(is_dict(AI)),
    assertion(get_dict(player, AI, "o")),
    get_dict(r, AI, AIR),
    get_dict(c, AI, AIC),
    get_dict(ms, AI, Ms),
    get_dict(nodes, AI, Nodes),
    assertion(integer(Ms)), Ms >= 0,
    assertion(integer(Nodes)), Nodes > 0,
    assertion(AIR >= 1), assertion(AIR =< 9),
    assertion(AIC >= 1), assertion(AIC =< 9),
    assertion((AIR =\= 5 ; AIC =\= 5)),
    get_dict(last, Json, [AIR, AIC]),
    get_dict(moves, Json, Moves),
    Moves = [M1, M2],
    assertion(get_dict(player, M1, "x")),
    assertion(get_dict(r, M1, 5)),
    assertion(get_dict(c, M1, 5)),
    assertion(get_dict(player, M2, "o")),
    assertion(get_dict(r, M2, AIR)),
    assertion(get_dict(c, M2, AIC)),
    get_dict(board, Json, Board),
    nth1(5, Board, Row5), nth1(5, Row5, "x"),
    nth1(AIR, Board, RowA), nth1(AIC, RowA, "o").

test(state_reflects_last_move) :-
    new_game(11, 1, human_vs_ai),
    move(3, 4, 200, J),
    get_dict(ai, J, AI), get_dict(r, AI, R), get_dict(c, AI, C),
    api_get('/api/state', 200, S),
    assertion(get_dict(stones, S, 2)),
    assertion(get_dict(last, S, [R, C])),
    get_dict(moves, S, [M1, M2]),
    assertion(get_dict(player, M1, "x")),
    assertion(get_dict(r, M1, 3)),
    assertion(get_dict(c, M1, 4)),
    assertion(get_dict(player, M2, "o")),
    assertion(get_dict(r, M2, R)),
    assertion(get_dict(c, M2, C)),
    get_dict(ai, S, AI2),
    assertion(get_dict(r, AI2, R)),
    assertion(get_dict(c, AI2, C)).

test(move_errors) :-
    new_game(9, 1, human_vs_ai),
    move(5, 5, 200, _),
    move(5, 5, 400, E1), error_like(E1, "Клетка уже занята."),
    move(0, 1, 400, E2), error_like(E2, "Координаты вне доски."),
    move(10, 1, 400, E3), error_like(E3, "Координаты вне доски."),
    api_post('/api/move', _{r: "abc", c: 1}, 400, E4),
    error_like(E4, "Некорректные координаты."),
    api_post('/api/move', _{}, 400, E5),
    error_like(E5, "Координаты вне доски.").

test(undo_vs_ai_removes_pair) :-
    new_game(9, 1, human_vs_ai),
    move(5, 5, 200, _),
    api_post('/api/undo', _{}, 200, Json),
    assertion(get_dict(stones, Json, 0)),
    assertion(get_dict(moves, Json, [])),
    assertion(get_dict(last, Json, [])),
    assertion(get_dict(ai, Json, null)),
    assertion(get_dict(turn, Json, "x")),
    assertion(get_dict(status, Json, "playing")),
    assertion(get_dict(undoable, Json, false)),
    get_dict(board, Json, Board),
    nth1(5, Board, Row5), nth1(5, Row5, "."),
    api_post('/api/undo', _{}, 400, E),
    error_like(E, "Отменять нечего.").

test(human_human_win_and_single_undo) :-
    new_game(9, 1, human_human),
    move(1, 1, 200, _), move(2, 1, 200, _),
    move(1, 2, 200, _), move(2, 2, 200, _),
    move(1, 3, 200, _), move(2, 3, 200, _),
    move(1, 4, 200, _), move(2, 4, 200, _),
    move(1, 5, 200, Won),
    assertion(get_dict(status, Won, "win")),
    assertion(get_dict(winner, Won, "x")),
    assertion(get_dict(stones, Won, 9)),
    assertion(get_dict(last, Won, [1, 5])),
    get_dict(board, Won, B),
    nth1(1, B, Row1),
    assertion(Row1 == ["x", "x", "x", "x", "x", ".", ".", ".", "."]),
    % После победы ходы, подсказка и ход компьютера запрещены.
    move(3, 3, 400, E1), error_like(E1, "Партия уже завершена."),
    api_post('/api/ai_move', _{}, 400, E2), error_like(E2, "Партия уже завершена."),
    api_post('/api/hint', _{}, 400, E3), error_like(E3, "Партия уже завершена."),
    % Отмена последнего хода возвращает игру.
    api_post('/api/undo', _{}, 200, U),
    assertion(get_dict(status, U, "playing")),
    assertion(get_dict(winner, U, "")),
    assertion(get_dict(turn, U, "x")),
    assertion(get_dict(stones, U, 8)),
    assertion(get_dict(last, U, [2, 4])),
    get_dict(moves, U, Moves), length(Moves, 8),
    assertion(get_dict(undoable, U, true)).

test(ai_vs_ai_moves_and_undo) :-
    new_game(9, 1, ai_vs_ai),
    api_post('/api/ai_move', _{}, 200, J1),
    assertion(get_dict(stones, J1, 1)),
    assertion(get_dict(turn, J1, "o")),
    get_dict(ai, J1, AI1),
    assertion(get_dict(player, AI1, "x")),
    get_dict(r, AI1, R1), get_dict(c, AI1, C1),
    assertion(get_dict(last, J1, [R1, C1])),
    get_dict(moves, J1, [M1]),
    assertion(get_dict(player, M1, "x")),
    api_post('/api/ai_move', _{}, 200, J2),
    assertion(get_dict(stones, J2, 2)),
    assertion(get_dict(turn, J2, "x")),
    get_dict(ai, J2, AI2),
    assertion(get_dict(player, AI2, "o")),
    % В ai_vs_ai отменяется ровно один ход.
    api_post('/api/undo', _{}, 200, U),
    assertion(get_dict(stones, U, 1)),
    assertion(get_dict(turn, U, "o")),
    assertion(get_dict(ai, U, null)),
    assertion(get_dict(last, U, [R1, C1])),
    get_dict(moves, U, [Only]),
    assertion(get_dict(player, Only, "x")),
    % Человек в ai_vs_ai ходить не может.
    move(1, 1, 400, E1), error_like(E1, "ходы делает компьютер"),
    api_post('/api/hint', _{}, 400, E2), error_like(E2, "подсказка не нужна").

test(hint_does_not_change_board) :-
    new_game(11, 2, human_vs_ai),
    api_post('/api/hint', _{}, 200, J),
    get_dict(hint, J, Hint),
    assertion(get_dict(player, Hint, "x")),
    get_dict(r, Hint, R), get_dict(c, Hint, C),
    assertion(integer(R)), assertion(R >= 1), assertion(R =< 11),
    assertion(integer(C)), assertion(C >= 1), assertion(C =< 11),
    get_dict(nodes, Hint, Nodes),
    assertion(integer(Nodes)), Nodes > 0,
    get_dict(ms, Hint, Ms),
    assertion(integer(Ms)), Ms >= 0,
    % Подсказка не ставит камень и не меняет состояние.
    assertion(get_dict(stones, J, 0)),
    assertion(get_dict(moves, J, [])),
    assertion(get_dict(last, J, [])),
    assertion(get_dict(ai, J, null)),
    get_dict(board, J, Board),
    nth1(R, Board, Row), nth1(C, Row, "."),
    % После хода человека подсказка снова для X.
    move(6, 6, 200, _),
    api_post('/api/hint', _{}, 200, J2),
    get_dict(hint, J2, H2),
    assertion(get_dict(player, H2, "x")),
    assertion(get_dict(stones, J2, 2)).

test(ai_move_errors_and_level) :-
    new_game(13, 1, human_human),
    api_post('/api/ai_move', _{}, 400, E1),
    error_like(E1, "двух игроков"),
    move(7, 7, 200, _),
    move(7, 8, 200, _),
    % Смена уровня сохраняет партию.
    api_post('/api/level', _{level: 3}, 200, J3),
    assertion(get_dict(level, J3, 3)),
    assertion(get_dict(mode, J3, "human_human")),
    assertion(get_dict(size, J3, 13)),
    assertion(get_dict(stones, J3, 2)),
    assertion(get_dict(last, J3, [7, 8])),
    assertion(get_dict(turn, J3, "x")),
    get_dict(moves, J3, Moves), length(Moves, 2),
    api_post('/api/level', _{level: 0}, 400, E2), error_like(E2, "Уровень"),
    api_post('/api/level', _{level: 4}, 400, E3), error_like(E3, "Уровень"),
    api_post('/api/level', _{level: "abc"}, 400, E4), error_like(E4, "Уровень"),
    % В human_vs_ai, пока ход человека, компьютер сам не ходит.
    new_game(9, 1, human_vs_ai),
    api_post('/api/ai_move', _{}, 400, E5), error_like(E5, "ваш ход"),
    move(5, 5, 200, _),
    api_post('/api/level', _{level: 2}, 200, J4),
    assertion(get_dict(level, J4, 2)),
    assertion(get_dict(stones, J4, 2)),
    assertion(get_dict(mode, J4, "human_vs_ai")).

test(new_game_validation) :-
    new_game(9, 1, human_vs_ai),
    api_post('/api/new', _{size: 10}, 400, E1),
    error_like(E1, "Недопустимые параметры"),
    api_post('/api/new', _{size: 9, level: 4}, 400, E2),
    error_like(E2, "Недопустимые параметры"),
    api_post('/api/new', _{size: 9, mode: "nope"}, 400, E3),
    error_like(E3, "Недопустимые параметры"),
    % После ошибок текущая партия не изменилась.
    api_get('/api/state', 200, S),
    assertion(get_dict(size, S, 9)),
    assertion(get_dict(level, S, 1)),
    assertion(get_dict(mode, S, "human_vs_ai")),
    assertion(get_dict(stones, S, 0)).

test(serves_index_html) :-
    fetch_text('/', 200, Html),
    contains(Html, "Гомоку"),
    contains(Html, "/static/app.js"),
    contains(Html, "/static/style.css").

test(serves_static_assets) :-
    fetch_text('/static/app.js', 200, JS),
    contains(JS, "apiPost"),
    contains(JS, "human_vs_ai"),
    fetch_text('/static/style.css', 200, CSS),
    contains(CSS, ".board"),
    contains(CSS, "@media").

test(missing_static_is_404_json) :-
    api_get('/static/nope.js', 404, E1),
    error_like(E1, "Файл не найден"),
    % Исходники сервера наружу не отдаются.
    api_get('/static/server.pl', 404, E2),
    error_like(E2, "Файл не найден"),
    % Неизвестный маршрут обрабатывает сам http_dispatch (404 Not Found).
    fetch_text('/nope', 404, NotFound),
    contains(NotFound, "Not Found").

test(static_traversal_rejected) :-
    api_get('/static/..%2Ftests_web.pl', 404, E1),
    error_like(E1, "Файл не найден"),
    api_get('/static/%2e%2e%2ftests.pl', 404, E2),
    error_like(E2, "Файл не найден").

:- end_tests(web).
