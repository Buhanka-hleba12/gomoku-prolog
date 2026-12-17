SWIPL  ?= swipl
PANDOC ?= pandoc

.PHONY: all run play demo test bench report clean

all: test

run:
	$(SWIPL) gomoku.pl

play:
	$(SWIPL) -q -g play -t halt gomoku.pl

demo:
	$(SWIPL) -q -g demo -t halt gomoku.pl

test:
	$(SWIPL) -f tests.pl -g run_tests -t halt

bench:
	$(SWIPL) -f bench.pl -g bench -t halt

report:
	$(PANDOC) docs/REPORT.md -o docs/REPORT.docx

clean:
	rm -f docs/REPORT.docx
