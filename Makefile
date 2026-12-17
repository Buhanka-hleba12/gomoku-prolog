SWIPL  ?= swipl
PANDOC ?= pandoc

.PHONY: all run play demo web test test_core test_web bench report clean

all: test

run:
	$(SWIPL) gomoku.pl

play:
	$(SWIPL) -q -g play -t halt gomoku.pl

demo:
	$(SWIPL) -q -g demo -t halt gomoku.pl

# Браузерная версия: локальный сервер на http://localhost:8080/
# Остановка — Ctrl+C. Порт: GOMOKU_PORT=8090 make web
web:
	$(SWIPL) -q web/server.pl

test: test_core test_web

test_core:
	$(SWIPL) -f tests.pl -g run_tests -t halt

test_web:
	$(SWIPL) -f web/tests_web.pl -g run_tests -t halt

bench:
	$(SWIPL) -f bench.pl -g bench -t halt

report:
	$(PANDOC) docs/REPORT.md -o docs/REPORT.docx

clean:
	rm -f docs/REPORT.docx
