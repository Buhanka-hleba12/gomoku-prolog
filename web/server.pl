/*  web/server.pl — локальный HTTP-сервер и JSON API для браузерной версии.

    Запуск:
        swipl web/server.pl          (откроется http://localhost:8080)
        GOMOKU_NO_OPEN=1 swipl web/server.pl   (не открывать браузер)
        GOMOKU_PORT=8090 swipl web/server.pl   (другой порт)

    Сервер отдаёт статические файлы из каталога web/ и JSON API:
        GET  /api/state    — текущее состояние партии
        POST /api/new      — новая партия {size, level, mode}
        POST /api/move     — ход человека {r, c}; в human_vs_ai за ним сразу ходит AI
        POST /api/ai_move  — один ход компьютера (для ai_vs_ai)
        POST /api/undo     — отмена последнего хода (в human_vs_ai — пары ходов)
        POST /api/hint     — подсказка хода от AI
        POST /api/level    — смена уровня сложности {level}

    Состояние партии хранится в динамических фактах и защищено мьютексом.
*/

:- module(web_server, [
    start/0,
    start/1,
    start_server/1,
    stop_server/1,
    default_port/1
]).

:- set_prolog_flag(gomoku_no_autorun, true).

:- use_module(library(http/thread_httpd)).
:- use_module(library(http/http_dispatch)).
:- use_module(library(http/http_json)).
:- use_module(library(www_browser)).
:- use_module(library(apply)).
:- use_module(library(lists)).

:- use_module('../board').
:- use_module('../ai').
:- use_module('../gomoku').

:- dynamic current_game/1.
:- dynamic last_ai/1.
:- dynamic web_dir_/1.

% Каталог web/ запоминаем при загрузке модуля.
:- retractall(web_dir_(_)),
   prolog_load_context(directory, WebDir),
   assertz(web_dir_(WebDir)).

% ---------------------------------------------------------------------------
%  Маршруты HTTP
% ---------------------------------------------------------------------------

:- http_handler(root(.), serve_index, []).
:- http_handler(root(static/File), serve_static(File), [priority(10)]).

:- http_handler(root(api/state), api_state, [methods([get])]).
:- http_handler(root(api/new), api_new, [methods([post])]).
:- http_handler(root(api/move), api_move, [methods([post])]).
:- http_handler(root(api/ai_move), api_ai_move, [methods([post])]).
:- http_handler(root(api/undo), api_undo, [methods([post])]).
:- http_handler(root(api/hint), api_hint, [methods([post])]).
:- http_handler(root(api/level), api_level, [methods([post])]).

% ---------------------------------------------------------------------------
%  Запуск и остановка
% ---------------------------------------------------------------------------

%!  default_port(-Port) is det.
%   Порт из переменной окружения GOMOKU_PORT или 8080 по умолчанию.
default_port(Port) :-
    (   catch(getenv('GOMOKU_PORT', Text), _, fail),
        atom_number(Text, N),
        integer(N), N > 0, N < 65536
    ->  Port = N
    ;   Port = 8080
    ).

%!  start is det.
start :-
    default_port(Port),
    start(Port).

%!  start(+Port) is det.
%   Запускает сервер, печатает адрес и (если не запрещено) открывает браузер.
start(Port) :-
    start_server(Port),
    format(atom(URL), "http://localhost:~w/", [Port]),
    format("~n  Гомоку запущена в браузере: ~w~n", [URL]),
    format("  Сервер работает. Для остановки нажмите Ctrl+C.~n~n"),
    flush_output,
    (   open_browser_enabled
    ->  catch(www_open_url(URL), E, print_message(warning, E))
    ;   true
    ),
    wait_forever.

% Ждём в главном потоке; по Ctrl+C (SIGINT) аккуратно завершаем процесс.
wait_forever :-
    on_signal(int, _, handle_interrupt),
    repeat,
    sleep(3600),
    fail.

handle_interrupt(_Signal) :-
    format("~nСервер остановлен.~n"),
    flush_output,
    halt(0).

open_browser_enabled :-
    \+ ( catch(getenv('GOMOKU_NO_OPEN', V), _, fail), V \== '' ),
    current_prolog_flag(argv, Args),
    \+ member('--no-open', Args).

%!  start_server(+Port) is det.
%   Поднимает HTTP-сервер и создаёт начальную партию (15x15, уровень 2).
start_server(Port) :-
    http_server(http_dispatch, [port(Port)]),
    reset_state.

%!  stop_server(+Port) is det.
stop_server(Port) :-
    catch(http_stop_server(Port, []), _, true).

reset_state :-
    with_mutex(gomoku_state, (
        retractall(current_game(_)),
        retractall(last_ai(_)),
        new_game_state(15, human_vs_ai, 2)
    )).

:- initialization(start_if_main, main).

start_if_main :-
    (   current_prolog_flag(gomoku_web_no_autorun, true)
    ->  true
    ;   start
    ).

% ---------------------------------------------------------------------------
%  Статическое содержимое (web/index.html, web/style.css, web/app.js)
% ---------------------------------------------------------------------------

web_dir(Dir) :-
    web_dir_(Dir).

serve_index(Request) :-
    web_dir(Dir),
    atomic_list_concat([Dir, '/index.html'], Path),
    (   exists_file(Path)
    ->  http_reply_file(Path, [unsafe(true), cache(false)], Request)
    ;   reply_not_found
    ).

serve_static(File, Request) :-
    (   safe_static_name(File),
        web_dir(Dir),
        atomic_list_concat([Dir, '/', File], Path),
        exists_file(Path)
    ->  http_reply_file(Path, [unsafe(true), cache(false)], Request)
    ;   reply_not_found
    ).

safe_static_name(File) :-
    atom(File),
    atom_codes(File, Codes),
    Codes = [First|_],
    First =\= 0'.,
    maplist(safe_file_code, Codes),
    \+ append(_, [0'., 0'.|_], Codes),
    file_name_extension(_, Ext, File),
    static_extension(Ext).

static_extension(css).
static_extension(js).
static_extension(mjs).
static_extension(svg).
static_extension(png).
static_extension(jpg).
static_extension(jpeg).
static_extension(ico).
static_extension(html).
static_extension(woff).
static_extension(woff2).

safe_file_code(C) :- code_type(C, alnum).
safe_file_code(0'_).
safe_file_code(0'-).
safe_file_code(0'.).

reply_not_found :-
    reply_json_dict(_{error: "Файл не найден."}, [status(404)]).

% ---------------------------------------------------------------------------
%  Вспомогательные предикаты состояния
% ---------------------------------------------------------------------------

new_game_state(Size, Mode, Level) :-
    gomoku:new_game(Size, Mode, Level, G),
    replace_game(G),
    set_last_ai(none).

replace_game(G) :-
    retractall(current_game(_)),
    assertz(current_game(G)).

set_last_ai(Info) :-
    retractall(last_ai(_)),
    assertz(last_ai(Info)).

ensure_game :-
    (   current_game(_)
    ->  true
    ;   new_game_state(15, human_vs_ai, 2)
    ).

allowed_size(9).
allowed_size(11).
allowed_size(13).
allowed_size(15).

% ---------------------------------------------------------------------------
%  Преобразование состояния в JSON
% ---------------------------------------------------------------------------

%!  state_json(+Extra, -Json) is det.
%   Собирает ответ API: поля партии плюс дополнительные поля Extra.
state_json(Extra, Json) :-
    current_game(G),
    last_ai(AI),
    game_json(G, AI, Extra, Json).

game_json(game(Board, Size, Turn, Mode, Level, History, Last, Status), AI, Extra, Json) :-
    status_json(Status, StatusText, Winner),
    last_json(Last, LastJson),
    moves_json(History, Moves),
    length(History, Stones),
    (   History == []
    ->  Undoable = false
    ;   Undoable = true
    ),
    ai_json(AI, AIJson),
    Json0 = Extra.put(board, Board),
    Json1 = Json0.put(size, Size),
    Json2 = Json1.put(turn, Turn),
    Json3 = Json2.put(mode, Mode),
    Json4 = Json3.put(level, Level),
    Json5 = Json4.put(status, StatusText),
    Json6 = Json5.put(winner, Winner),
    Json7 = Json6.put(last, LastJson),
    Json8 = Json7.put(stones, Stones),
    Json9 = Json8.put(moves, Moves),
    Json10 = Json9.put(ai, AIJson),
    Json = Json10.put(undoable, Undoable).

status_json(playing, "playing", "").
status_json(draw, "draw", "").
status_json(win(P), "win", P).

last_json(none, []).
last_json(R-C, [R, C]).

% История хранится от новых ходов к старым — для клиента разворачиваем.
moves_json(History, Moves) :-
    reverse(History, Chrono),
    maplist(history_item, Chrono, Moves).

history_item((R-C)-P, _{player: P, r: R, c: C}).

ai_json(none, null) :- !.
ai_json(Info, Info).

% ---------------------------------------------------------------------------
%  Ходы AI с замером времени и числа узлов
% ---------------------------------------------------------------------------

%!  ai_play(+Game0, -Game1, -Info) is det.
%   Делает ход текущего игрока (AI). Info = _{r, c, ms, nodes, player} или none.
ai_play(G0, G1, Info) :-
    G0 = game(Board, _, Turn, _, Level, _, _, playing),
    statistics(runtime, [T0|_]),
    ai:reset_nodes,
    (   ai:choose_move(Board, Turn, Level, R-C)
    ->  statistics(runtime, [T1|_]),
        ai:nodes_used(Nodes),
        Ms is T1 - T0,
        gomoku:make_move(G0, R, C, G1),
        Info = _{r: R, c: C, ms: Ms, nodes: Nodes, player: Turn}
    ;   G1 = G0,
        Info = none
    ).

% ---------------------------------------------------------------------------
%  Обработка запросов
% ---------------------------------------------------------------------------

request_dict(Request, Dict) :-
    (   catch(http_read_json_dict(Request, D), _, fail)
    ->  Dict = D
    ;   Dict = _{}
    ).

field(Body, Key, Default, Value) :-
    (   get_dict(Key, Body, V)
    ->  Value = V
    ;   Value = Default
    ).

int_value(Value, Int) :-
    (   integer(Value)
    ->  Int = Value
    ;   float(Value)
    ->  Int is round(Value)
    ;   atom(Value)
    ->  catch(atom_number(Value, Int), _, fail)
    ;   string(Value)
    ->  catch(number_string(Int, Value), _, fail)
    ).

atom_value(Value, Atom) :-
    (   atom(Value)
    ->  Atom = Value
    ;   string(Value)
    ->  atom_string(Atom, Value)
    ).

send_result(ok(Json)) :-
    reply_json_dict(Json).
send_result(err(Msg)) :-
    reply_json_dict(_{error: Msg}, [status(400)]).

% --- GET /api/state ---------------------------------------------------------

api_state(_Request) :-
    with_mutex(gomoku_state, (
        ensure_game,
        state_json(_{}, Json)
    )),
    reply_json_dict(Json).

% --- POST /api/new ----------------------------------------------------------

api_new(Request) :-
    request_dict(Request, Body),
    field(Body, size, 15, SizeV),
    field(Body, level, 2, LevelV),
    field(Body, mode, "human_vs_ai", ModeV),
    (   valid_new(SizeV, LevelV, ModeV, Size, Level, Mode)
    ->  with_mutex(gomoku_state, (
            new_game_state(Size, Mode, Level),
            set_last_ai(none),
            state_json(_{}, Json)
        )),
        reply_json_dict(Json)
    ;   send_result(err("Недопустимые параметры новой игры."))
    ).

valid_new(SizeV, LevelV, ModeV, Size, Level, Mode) :-
    int_value(SizeV, Size),
    allowed_size(Size),
    int_value(LevelV, Level),
    between(1, 3, Level),
    atom_value(ModeV, Mode),
    memberchk(Mode, [human_vs_ai, human_human, ai_vs_ai]).

% --- POST /api/move ---------------------------------------------------------

api_move(Request) :-
    request_dict(Request, Body),
    field(Body, r, 0, RV),
    field(Body, c, 0, CV),
    (   int_value(RV, R), int_value(CV, C)
    ->  with_mutex(gomoku_state, (
            ensure_game,
            move_locked(R, C, Result)
        )),
        send_result(Result)
    ;   send_result(err("Некорректные координаты."))
    ).

move_locked(R, C, Result) :-
    current_game(G0),
    G0 = game(Board, Size, Turn, Mode, _, _, _, Status),
    (   Status \== playing
    ->  Result = err("Партия уже завершена. Начните новую игру.")
    ;   ( R < 1 ; R > Size ; C < 1 ; C > Size )
    ->  Result = err("Координаты вне доски.")
    ;   cell(Board, R, C, V), V \== '.'
    ->  Result = err("Клетка уже занята.")
    ;   Mode == ai_vs_ai
    ->  Result = err("В режиме «компьютер против компьютера» ходы делает компьютер.")
    ;   Mode == human_vs_ai, Turn == o
    ->  Result = err("Сейчас ходит компьютер.")
    ;   gomoku:make_move(G0, R, C, G1),
        G1 = game(_, _, _, _, _, _, _, Status1),
        (   Mode == human_vs_ai, Status1 == playing
        ->  ai_play(G1, G2, AIInfo),
            set_last_ai(AIInfo),
            replace_game(G2)
        ;   set_last_ai(none),
            replace_game(G1)
        ),
        state_json(_{}, Json),
        Result = ok(Json)
    ).

% --- POST /api/ai_move ------------------------------------------------------

api_ai_move(_Request) :-
    with_mutex(gomoku_state, (
        ensure_game,
        ai_move_locked(Result)
    )),
    send_result(Result).

ai_move_locked(Result) :-
    current_game(G0),
    G0 = game(_, _, Turn, Mode, _, _, _, Status),
    (   Status \== playing
    ->  Result = err("Партия уже завершена. Начните новую игру.")
    ;   Mode == human_human
    ->  Result = err("В режиме двух игроков компьютер не ходит.")
    ;   Mode == human_vs_ai, Turn == x
    ->  Result = err("Сейчас ваш ход.")
    ;   ai_play(G0, G1, Info),
        (   Info == none
        ->  Result = err("Ходов больше нет.")
        ;   set_last_ai(Info),
            replace_game(G1),
            state_json(_{}, Json),
            Result = ok(Json)
        )
    ).

% --- POST /api/undo ---------------------------------------------------------

api_undo(_Request) :-
    with_mutex(gomoku_state, (
        ensure_game,
        undo_locked(Result)
    )),
    send_result(Result).

undo_locked(Result) :-
    current_game(G0),
    G0 = game(_, _, _, _, _, History, _, _),
    (   History == []
    ->  Result = err("Отменять нечего.")
    ;   gomoku:undo_move(G0, G1),
        set_last_ai(none),
        replace_game(G1),
        state_json(_{}, Json),
        Result = ok(Json)
    ).

% --- POST /api/hint ---------------------------------------------------------

api_hint(_Request) :-
    with_mutex(gomoku_state, (
        ensure_game,
        hint_locked(Result)
    )),
    send_result(Result).

hint_locked(Result) :-
    current_game(G0),
    G0 = game(Board, _, Turn, Mode, Level, _, _, Status),
    (   Status \== playing
    ->  Result = err("Партия уже завершена. Начните новую игру.")
    ;   Mode == ai_vs_ai
    ->  Result = err("В режиме «компьютер против компьютера» подсказка не нужна.")
    ;   Mode == human_vs_ai, Turn == o
    ->  Result = err("Сейчас ходит компьютер.")
    ;   statistics(runtime, [T0|_]),
        ai:reset_nodes,
        (   ai:choose_move(Board, Turn, Level, R-C)
        ->  statistics(runtime, [T1|_]),
            ai:nodes_used(Nodes),
            Ms is T1 - T0,
            Hint = _{r: R, c: C, ms: Ms, nodes: Nodes, player: Turn},
            state_json(_{hint: Hint}, Json),
            Result = ok(Json)
        ;   Result = err("Подсказки нет: ходов не осталось.")
        )
    ).

% --- POST /api/level --------------------------------------------------------

api_level(Request) :-
    request_dict(Request, Body),
    field(Body, level, 0, LV),
    (   int_value(LV, Level), between(1, 3, Level)
    ->  with_mutex(gomoku_state, (
            ensure_game,
            level_locked(Level, Result)
        )),
        send_result(Result)
    ;   send_result(err("Уровень должен быть 1, 2 или 3."))
    ).

level_locked(Level, Result) :-
    current_game(game(B, S, T, M, _, H, L, St)),
    replace_game(game(B, S, T, M, Level, H, L, St)),
    state_json(_{}, Json),
    Result = ok(Json).
